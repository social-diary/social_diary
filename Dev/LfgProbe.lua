-- A probe for issue #88: can the diary lay a slip of paper on the rows of
-- the game's group finder ("Looking for Group", the Browse tab), saying what
-- it knows of the people listed?
--
-- What the UI source says (Gethe/wow-ui-source, branch `forever`, e52e9b1,
-- 1.60.1.71309), to be held against the client here:
--   - Forever (game type "camelot") loads Blizzard_GroupFinder_VanillaStyle,
--     on demand: LFGParentFrame, its tabs, LFGBrowseFrame and its ScrollBox.
--   - A row is a LFGBrowseSearchEntryTemplate button (312 x 52, nested
--     312 x 72) with `resultID`; the global LFGBrowseSearchEntry_Update(row)
--     fills it, every time it is shown or recycled.
--   - C_LFGList.GetSearchResultInfo(id).leaderName and
--     GetSearchResultPlayerInfo(id, i).name are names only (no GUID but the
--     party's), and are documented secret in a chat lockdown.
--
-- Off until /sd lfgprobe on (saved per character). While on:
--   survey  which of those frames and functions this client has, their
--           sizes, whether the list clips its rows
--   rows    a hook after LFGBrowseSearchEntry_Update: per row, whether the
--           names read plain, their shape (a space, a dash), whether a
--           diary entry has that name, and a plain slip laid on the row's
--           right end saying so (not the real strip: only whether one can
--           lie there, survive scrolling and leave the row's clicks alone)
--   self    the user's own listing (hasSelf): whether a listed name is
--           the user's own as the diary reads it, which proves the matching
--           without anyone else ("self_match" / "self_differs")
--   dungeon each listed activity's mapID, and whether the diary has a run
--           whose instanceID is that number ("activity_ranBefore")
--   taint   every ADDON_ACTION_BLOCKED / _FORBIDDEN that names this addon
-- Nothing is written on Blizzard's frames: the slips are the probe's own
-- frames, kept by row in a weak table. Counts and shapes go to
-- SocialDiaryCharDB.lfgprobe, never a name. /sd lfgprobe clear empties it.
-- Dev only: the TOC's Dev/ block.

local addonName, ns = ...

local BLIZZARD = "Blizzard_GroupFinder_VanillaStyle"
local FRAMES = { "LFGParentFrame", "LFGBrowseFrame", "LFGListingFrame", "LFGBrowseSearchEntryTooltip",
    "WhoFrame", "LFGListFrame", "PVEFrame", "LFGParentFrameTab1", "LFGParentFrameTab2", "LFGParentFrameTab3" }
local FUNCTIONS = { "LFGBrowseSearchEntry_Update", "LFGBrowseSearchEntry_Init",
    "LFGBrowseSearchEntryTooltip_UpdateAndShow", "LFGParentFrame_SearchActiveEntry" }
local MAX_BLOCKED = 50

local function Store()
    if type(SocialDiaryCharDB) ~= "table" then return nil end
    local p = SocialDiaryCharDB.lfgprobe
    if type(p) ~= "table" then
        p = { on = false }
        SocialDiaryCharDB.lfgprobe = p
    end
    p.counts = p.counts or {}
    p.blocked = p.blocked or {}
    return p
end

-- Read without making the store, so a character who never turned it on has
-- no lfgprobe in their save.
local function On()
    local p = type(SocialDiaryCharDB) == "table" and SocialDiaryCharDB.lfgprobe
    return type(p) == "table" and p.on == true
end

local function Count(key, by)
    local p = Store()
    if p then p.counts[key] = (p.counts[key] or 0) + (by or 1) end
end

local function Loaded()
    return C_AddOns and C_AddOns.IsAddOnLoaded and C_AddOns.IsAddOnLoaded(BLIZZARD) or false
end

--------------------------------------------------------------------------
-- The diary's names
--------------------------------------------------------------------------

-- Diary entries by lower-case name, whole ("first surname") and first only:
-- the count of entries of that name. Built when a search comes in, so a row
-- costs a lookup. Strangers are left out on purpose: asking for them by
-- name unpacks them (Characters.FindByName), which a probe must not do.
local names

local function BuildNames()
    names = { full = {}, first = {} }
    for guid in ns.Diary.Each() do
        local first, surname = ns.Characters.Name(guid)
        if type(first) == "string" then
            local f = first:lower()
            names.first[f] = (names.first[f] or 0) + 1
            if type(surname) == "string" and surname ~= "" then
                local whole = f .. " " .. surname:lower()
                names.full[whole] = (names.full[whole] or 0) + 1
            end
        end
    end
end

-- What a listed name is to the diary: "secret", "none", "full" (one entry
-- of that whole name), "first" (one of that first name), "many". With its
-- shape counted: a space (a surname), a dash (a realm).
local function Judge(name)
    if name == nil then return "nil" end
    if ns.IsSecret(name) then return "secret" end
    if type(name) ~= "string" then return type(name) end
    if name:find(" ", 1, true) then Count("nameWithSpace") end
    if name:find("-", 1, true) then Count("nameWithDash") end
    if not names then BuildNames() end
    local lower = name:lower()
    local bare = lower:match("^([^%-]+)") or lower
    local n = names.full[bare]
    if n == 1 then return "full" elseif n then return "many" end
    n = names.first[bare:match("^(%S+)") or bare]
    if n == 1 then return "first" elseif n then return "many" end
    return "none"
end

-- The matching, proved on the one person always at hand: the user's own
-- listing (a row with hasSelf). Its names are held against the user's own
-- as the diary reads a unit's (ns.NameFromUnit), compared as Judge does.
-- "self_match": one of them is the user's whole name; "self_differs":
-- none is, and the shapes are kept (lengths and spaces, no name).
local function Self(names)
    local mine = ns.JoinName(ns.NameFromUnit("player"))
    if type(mine) ~= "string" then return Count("self_unread") end
    mine = mine:lower()
    local shapes = {}
    for i = 1, #names do
        local name = names[i]
        if type(name) == "string" and not ns.IsSecret(name) then
            if name:lower() == mine then return Count("self_match") end
            shapes[#shapes + 1] = ("%d chars, %d spaces"):format(#name, select(2, name:gsub(" ", "")))
        end
    end
    Count("self_differs")
    local p = Store()
    p.selfShapes = { mine = ("%d chars, %d spaces"):format(#mine, select(2, mine:gsub(" ", ""))), listed = shapes }
end

-- Which dungeon a listing is for: its activities' mapID, held against the
-- instanceID of the runs the diary keeps (db.instances). Kept per activity,
-- once: { mapID, name, run = the diary's name for a run of that instanceID,
-- or false }. Dungeon names only, nobody's.
local ranByInstance

local function Activities(info)
    local ids = info.activityIDs
    if type(ids) ~= "table" or ns.IsSecret(ids) then return Count("activities_unread") end
    local p = Store()
    p.activities = p.activities or {}
    if not ranByInstance then
        ranByInstance = {}
        for _, visit in ipairs(ns.Instances.All()) do
            if visit.instanceID then ranByInstance[visit.instanceID] = visit.name or true end
        end
    end
    for i = 1, #ids do
        local id = ids[i]
        if type(id) == "number" and not ns.IsSecret(id) and p.activities[id] == nil then
            local a = C_LFGList.GetActivityInfoTable(id)
            local mapID = a and ns.Plain(a.mapID)
            p.activities[id] = { mapID = mapID or false, name = a and ns.Plain(a.fullName) or false,
                run = mapID and ranByInstance[mapID] or false }
            Count(mapID and ranByInstance[mapID] and "activity_ranBefore" or "activity_neverRan")
        end
    end
end

--------------------------------------------------------------------------
-- The slip
--------------------------------------------------------------------------

-- The probe's own frame per row. Weak, so a row the client drops takes its
-- slip along, and nothing is written on the row itself.
local slips = setmetatable({}, { __mode = "k" })

local INK = { full = { 0.24, 0.16, 0.07 }, first = { 0.24, 0.16, 0.07 }, many = { 0.45, 0.30, 0.12 },
    none = { 0.55, 0.47, 0.34 }, secret = { 0.60, 0.15, 0.10 } }

local function Slip(row)
    local slip = slips[row]
    if slip then return slip end
    slip = CreateFrame("Frame", nil, row)
    slip:SetSize(74, 18)
    slip:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", -6, 4)
    slip:SetFrameLevel(row:GetFrameLevel() + 2)
    -- The row's clicks, its tooltip and its selection stay the row's.
    slip:EnableMouse(false)
    slip.shadow = slip:CreateTexture(nil, "BACKGROUND", nil, 0)
    slip.shadow:SetColorTexture(0, 0, 0, 0.35)
    slip.shadow:SetPoint("TOPLEFT", 1, -2)
    slip.shadow:SetPoint("BOTTOMRIGHT", 2, -2)
    slip.paper = slip:CreateTexture(nil, "BACKGROUND", nil, 1)
    slip.paper:SetColorTexture(0.93, 0.87, 0.72, 1)
    slip.paper:SetAllPoints()
    slip.text = slip:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
    slip.text:SetPoint("CENTER")
    slips[row] = slip
    Count("slipsMade")
    return slip
end

local WORDS = { self = "you", full = "in diary", first = "first name", many = "several", none = "unknown", secret = "secret" }

local function Lay(row, verdict, members)
    local slip = Slip(row)
    local ink = INK[verdict] or INK.none
    slip.text:SetTextColor(ink[1], ink[2], ink[3])
    slip.text:SetText((WORDS[verdict] or verdict) .. (members > 0 and (" +" .. members) or ""))
    slip:Show()
end

--------------------------------------------------------------------------
-- The rows
--------------------------------------------------------------------------

local surveyedRow = false

-- After LFGBrowseSearchEntry_Update(row). In a pcall: a probe that throws
-- in Blizzard's list would be the finding, so it is counted and kept.
local function Row(row)
    local id = row.resultID
    if id == nil then return end
    Count("rowUpdates")
    if InCombatLockdown and InCombatLockdown() then Count("rowUpdatesInCombat") end

    local info = C_LFGList.GetSearchResultInfo(id)
    if not info then
        if slips[row] then slips[row]:Hide() end
        return
    end

    local verdict = Judge(info.leaderName)
    Count("leader_" .. verdict)
    Activities(info)

    -- The rest of the group: how many of them the diary has by name.
    local known = 0
    local listed = { info.leaderName }
    local n = ns.Plain(info.numMembers, 0) or 0
    if n > 1 and n <= 10 then
        for i = 1, n do
            local member = C_LFGList.GetSearchResultPlayerInfo(id, i)
            if member and not ns.Plain(member.isLeader, false) then
                local v = Judge(member.name)
                Count("member_" .. v)
                if v == "full" or v == "first" then known = known + 1 end
                listed[#listed + 1] = member.name
            end
        end
    end

    local own = ns.Plain(info.hasSelf, false) == true
    if own then Self(listed) end

    Lay(row, own and "self" or verdict, known)

    if not surveyedRow then
        surveyedRow = true
        local p = Store()
        p.row = { width = row:GetWidth(), height = row:GetHeight(), level = row:GetFrameLevel(),
            strata = row:GetFrameStrata(), type = row:GetObjectType(), protected = row:IsProtected() and true or false,
            forbidden = row.IsForbidden and row:IsForbidden() and true or false }
    end
end

local hooked = false

local function Hook()
    if hooked or not Loaded() then return hooked end
    if type(_G.LFGBrowseSearchEntry_Update) ~= "function" then return false end
    hooksecurefunc("LFGBrowseSearchEntry_Update", function(row)
        if not On() then
            if slips[row] then slips[row]:Hide() end
            return
        end
        local ok, err = pcall(Row, row)
        if not ok then
            Count("rowErrors")
            local p = Store()
            p.lastError = ns.IsSecret(err) and "<secret>" or tostring(err)
        end
    end)
    hooked = true
    return true
end

--------------------------------------------------------------------------
-- The survey
--------------------------------------------------------------------------

local function Shape(frame)
    if type(frame) ~= "table" or type(frame.GetObjectType) ~= "function" then return type(frame) end
    local ok, out = pcall(function()
        return { type = frame:GetObjectType(), width = frame:GetWidth(), height = frame:GetHeight(),
            shown = frame:IsShown() and true or false, strata = frame:GetFrameStrata(),
            level = frame:GetFrameLevel(), protected = frame:IsProtected() and true or false,
            clips = frame.DoesClipChildren and frame:DoesClipChildren() and true or false }
    end)
    return ok and out or "unreadable"
end

local function Survey()
    local p = Store()
    if not p then return end
    local s = { loaded = Loaded(), hooked = hooked, frames = {}, functions = {} }
    local build, _, _, toc = GetBuildInfo()
    s.build, s.toc = build, toc
    for _, name in ipairs(FRAMES) do
        if _G[name] ~= nil then s.frames[name] = Shape(_G[name]) end
    end
    for _, name in ipairs(FUNCTIONS) do s.functions[name] = type(_G[name]) end
    local browse = _G.LFGBrowseFrame
    if type(browse) == "table" then
        s.scrollBox = Shape(browse.ScrollBox)
        s.scrollBar = Shape(browse.ScrollBar)
    end
    p.survey = s

    local have, lack = {}, {}
    for _, name in ipairs(FRAMES) do
        local list = s.frames[name] and have or lack
        list[#list + 1] = name
    end
    ns.Print("lfgprobe survey: %s %s, hook %s", BLIZZARD, s.loaded and "loaded" or "not loaded (open the group finder)",
        hooked and "set" or "not set")
    ns.Print("lfgprobe survey: frames %s; missing %s", #have > 0 and table.concat(have, " ") or "-",
        #lack > 0 and table.concat(lack, " ") or "-")
    if type(s.scrollBox) == "table" then
        ns.Print("lfgprobe survey: list %d x %d, clips its rows %s", s.scrollBox.width, s.scrollBox.height,
            tostring(s.scrollBox.clips))
    end
end

local function Report()
    local p = Store()
    if not p then return end
    local keys = {}
    for key in pairs(p.counts) do keys[#keys + 1] = key end
    table.sort(keys)
    local parts = {}
    for _, key in ipairs(keys) do parts[#parts + 1] = key .. " " .. p.counts[key] end
    ns.Print("lfgprobe: %s", #parts > 0 and table.concat(parts, ", ") or "nothing counted yet")
    if p.row then
        ns.Print("lfgprobe: a row is %d x %d, %s, level %s, protected %s", p.row.width, p.row.height,
            tostring(p.row.type), tostring(p.row.level), tostring(p.row.protected))
    end
    if p.lastError then ns.Print("lfgprobe: last error |cffff4040%s|r", p.lastError) end
    ns.Print("lfgprobe: %d blocked or forbidden actions naming this addon", #p.blocked)
end

--------------------------------------------------------------------------
-- Events
--------------------------------------------------------------------------

ns.On("ADDON_LOADED", function(_, name)
    if name == BLIZZARD and On() then Hook() end
end)

ns.On("PLAYER_LOGIN", function()
    if On() then Hook() end
end)

-- A search came in: the names anew (someone may have been added since),
-- and a line once the rows are filled.
ns.On("LFG_LIST_SEARCH_RESULTS_RECEIVED", function()
    if not On() then return end
    Hook()
    names = nil
    Count("searches")
    if C_Timer and C_Timer.After then C_Timer.After(1, function() if On() then Report() end end) end
end)

local function Blocked(event, addon, what)
    if addon ~= addonName then return end
    local p = Store()
    if not p then return end
    if #p.blocked < MAX_BLOCKED then
        p.blocked[#p.blocked + 1] = { event = event, what = ns.IsSecret(what) and "<secret>" or tostring(what),
            combat = InCombatLockdown and InCombatLockdown() and true or false, time = ns.Now(), probe = On() }
    end
    ns.Print("lfgprobe: |cffff4040%s|r %s", event, tostring(p.blocked[#p.blocked] and p.blocked[#p.blocked].what))
end

ns.On("ADDON_ACTION_BLOCKED", Blocked)

-- The real strips' last error (UI/Blizzard/GroupFinder.lua keeps it in
-- memory and says it only with debug on): written to the save at logout or
-- /reload, so a round without debug still leaves it behind. Whether the
-- probe is on or not; nil when there was none.
ns.On("PLAYER_LOGOUT", function()
    local GF = ns.UI and ns.UI.GroupFinder
    local err = GF and GF.lastError
    local p = type(SocialDiaryCharDB) == "table" and SocialDiaryCharDB.lfgprobe
    if type(p) ~= "table" then
        if err == nil then return end
        p = Store()
    end
    p.stripError = err ~= nil and (ns.IsSecret(err) and "<secret>" or tostring(err)) or nil
    p.stripErrorAt = err ~= nil and ns.Now() or nil
end)
ns.On("ADDON_ACTION_FORBIDDEN", Blocked)

--------------------------------------------------------------------------
-- Sample strips
--------------------------------------------------------------------------

-- /sd lfgprobe sample: the real strips (UI/Blizzard/GroupFinder.lua) on
-- listings of people the diary does not know, to look at them without
-- waiting for someone from the diary to be listed. The first names the
-- group finder asks after are each lent a real diary entry (a foe and
-- someone to avoid first, then whoever ran the most dungeons with the
-- user), so every strip is the real code's, with a real entry's tags and
-- runs, under a stranger's listing. Nothing is saved; off, or a /reload,
-- ends it.
local SAMPLES = 12
local sample

local function SampleEntries()
    local list = {}
    for guid, entry in ns.Diary.Each() do
        local warn = 0
        for _, tag in ipairs(type(entry) == "table" and entry.tags or {}) do
            if tag == "foe" or tag == "avoid" then warn = 1 end
        end
        list[#list + 1] = { guid = guid, warn = warn, runs = ns.Instances.Shared(guid).total,
            tags = type(entry) == "table" and entry.tags and #entry.tags or 0 }
    end
    table.sort(list, function(a, b)
        if a.warn ~= b.warn then return a.warn > b.warn end
        if a.runs ~= b.runs then return a.runs > b.runs end
        if a.tags ~= b.tags then return a.tags > b.tags end
        return a.guid < b.guid
    end)
    -- Two warned at most, so the rest shows the usual strip.
    local out, warned = {}, 0
    for _, e in ipairs(list) do
        if e.warn == 0 or warned < 2 then
            out[#out + 1] = e.guid
            warned = warned + e.warn
        end
        if #out >= SAMPLES then break end
    end
    return out
end

local function Sample(on)
    local GF = ns.UI.GroupFinder
    if sample then
        ns.Names.Find = sample.find
        sample = nil
    end
    if on then
        local entries = SampleEntries()
        if #entries == 0 then return ns.Print("lfgprobe sample: the diary has nobody to lend.") end
        sample = { find = ns.Names.Find, lent = {}, next = 1 }
        local mine = ns.JoinName(ns.NameFromUnit("player"))
        ns.Names.Find = function(name)
            local guid, hits = sample.find(name)
            if guid or ns.IsSecret(name) or type(name) ~= "string" or name == "" or name == mine then
                return guid, hits
            end
            local lent = sample.lent[name]
            if lent == nil then
                lent = entries[sample.next] or false
                sample.lent[name] = lent
                if lent then sample.next = sample.next + 1 end
            end
            if lent then return lent, 1 end
            return nil, 0
        end
        ns.Print("lfgprobe sample on: the first %d names listed are lent a diary entry each. Search again to deal them anew; /sd lfgprobe sample off ends it.", #entries)
    else
        ns.Print("lfgprobe sample off.")
    end
    if GF then
        if GF.Hook then GF.Hook() end
        if GF.Reset then GF.Reset() end
        if GF.Refresh then GF.Refresh() end
    end
end

-- A new search deals the entries anew, so the top of the list has strips.
ns.On("LFG_LIST_SEARCH_RESULTS_RECEIVED", function()
    if sample then sample.lent, sample.next = {}, 1 end
end)

--------------------------------------------------------------------------
-- /sd lfgprobe
--------------------------------------------------------------------------

local function Command(rest)
    local p = Store()
    if not p then return end
    if rest == "on" or rest == "off" then
        p.on = rest == "on"
        if p.on then Hook() end
        ns.Print("lfgprobe %s%s.", rest, p.on and not hooked and "; the hook is set once the group finder is opened" or "")
        if not p.on then
            for _, slip in pairs(slips) do slip:Hide() end
        end
    elseif rest == "sample" or rest == "sample on" or rest == "sample off" then
        Sample(rest ~= "sample off" and not (rest == "sample" and sample ~= nil))
    elseif rest == "survey" then
        Hook()
        Survey()
    elseif rest == "clear" then
        p.counts, p.blocked, p.row, p.survey, p.lastError, p.selfShapes, p.activities = {}, {}, nil, nil, nil, nil, nil
        surveyedRow = false
        ns.Print("lfgprobe cleared.")
    else
        ns.Print("lfgprobe: %s; /sd lfgprobe on | off | survey | sample [off] | clear, /reload to save.", p.on and "on" or "off")
        Report()
    end
end

ns.Slash.Register("lfgprobe", Command, "group finder probe (#88): |cffffd100/sd lfgprobe [on | off | survey | sample | clear]|r",
    { dev = true })
