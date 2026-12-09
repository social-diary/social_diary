-- Group finder slips, the UI half (dossier: group-finder-slips,
-- "Interfaces"; proposal: group-finder-slips-ui, "Chosen: the real margin
-- strip on the row" and its "For the test engineer").
--
-- Written from the design, not from the code. Everything is driven the way
-- the client drives it: Blizzard's (stand-in) LFGBrowseSearchEntry_Update
-- and LFGBrowseSearchEntryTooltip_UpdateAndShow are called, and what the
-- addon hooked onto them is read back through the hooks the proposal names
-- for the tests (ns.UI.GroupFinder.Strip / Holder / Leaf / Settle). A check
-- here fails where the hook is not set, so none of it passes by calling the
-- addon's own functions directly.
--
-- The two lookups under it (ns.Names.Find, ns.Instances.Shared) have their
-- own file, tests/group_finder_core.lua.
--
-- The words are the content engineer's: no check here reads an English
-- sentence. They ask which facts stand on the slip (a dungeon's name as the
-- visit has it, a count, a tag's label).
--
-- The client's side is made here, not in tests/wowmock.lua (it is this
-- feature's alone):
--   hooksecurefunc      the original first, then the hook, as the client's.
--                       Stricter than the client in one thing: an error in
--                       a hook is raised to the caller, so a hook that does
--                       not guard itself fails the "never breaks the list"
--                       checks.
--   C_LFGList           GetSearchResultInfo, GetSearchResultPlayerInfo,
--                       GetActivityInfoTable, reading this file's tables
--                       (shapes: the API docs of branch `forever`; the
--                       probe's rounds, 8 Dec 2026).
--   the row             a button 445 by 72 (or 52), with resultID and the
--                       template's regions Name, Level, ClassIcon,
--                       ActivityName, PlaystyleLabel (proposal, section 0).
--                       A field it does not have reads nil, as a frame's
--                       does in the client.
--   the hover frame     a frame of its own (not GameTooltip).
--   LFGBrowseFrame      its ScrollBox:ForEachFrame, over the frames a test
--                       says are showing (rows, and headings without a
--                       resultID).
--
-- The mock measures every string at 6 px a byte, colour codes aside.

local T = ...
local mock, F = T.mock, T.F
local Section, Check, Eq = T.Section, T.Check, T.Eq
local DAY = T.DAY

local BLIZZARD = "Blizzard_GroupFinder_VanillaStyle"
local ROW_UPDATE, HOVER_SHOW = "LFGBrowseSearchEntry_Update", "LFGBrowseSearchEntryTooltip_UpdateAndShow"
local SEARCH = "LFG_LIST_SEARCH_RESULTS_RECEIVED"

--------------------------------------------------------------------------
-- The client's side
--------------------------------------------------------------------------

-- This world's client: its listings, what was hooked, how often Blizzard's
-- own two functions ran. Made anew after every mock.Reset (which takes the
-- globals below away again).
local client

local function Client()
    local c = {
        listings = {}, players = {}, activities = {},
        hooked = {}, wrappers = {}, blizzard = {},
        filled = 0, hovered = 0,
        -- The frames of the open list, as LFGBrowseFrame.ScrollBox hands
        -- them out: rows, and headings (which have no resultID).
        visible = {},
        -- A test's override of an API, for the break-it rounds: a function
        -- called instead of reading the tables.
        info = nil, player = nil, activity = nil,
    }
    client = c

    _G.hooksecurefunc = function(a, b, d)
        local host, name, fn = _G, a, b
        if type(a) == "table" then host, name, fn = a, b, d end
        local before = host[name]
        assert(type(before) == "function", "hooksecurefunc: no function named " .. tostring(name))
        assert(type(fn) == "function", "hooksecurefunc: the hook is no function")
        -- Counted: the group finder's. The addon hooks other client
        -- functions where the mock has them (mail, duels); not this file's.
        if type(name) == "string" and name:find("^LFG") then c.hooked[name] = (c.hooked[name] or 0) + 1 end
        local function Pack(...) return { n = select("#", ...), ... } end
        local function wrapper(...)
            local r = Pack(before(...))
            fn(...)
            return unpack(r, 1, r.n)
        end
        host[name] = wrapper
        c.wrappers[name] = wrapper
    end

    local api = {}
    function api.GetSearchResultInfo(id)
        if c.info then return c.info(id) end
        return c.listings[id]
    end
    function api.GetSearchResultPlayerInfo(id, i)
        if c.player then return c.player(id, i) end
        local list = c.players[id]
        return list and list[i] or nil
    end
    function api.GetActivityInfoTable(id)
        -- A secret argument: the client's call throws.
        if issecretvalue(id) then error("GetActivityInfoTable: a secret activity id", 2) end
        if c.activity then return c.activity(id) end
        return c.activities[id]
    end
    _G.C_LFGList = api
    c.api, c.apiFunctions = api, {}
    for name, fn in pairs(api) do c.apiFunctions[name] = fn end
    return c
end

-- Blizzard_GroupFinder_VanillaStyle, loaded: the two functions the design
-- hooks, and two it must leave alone (stand-ins for the rest of the panel).
local function LoadPanel()
    local c = client
    _G[ROW_UPDATE] = function(row)
        c.filled = c.filled + 1
        return "filled"
    end
    _G[HOVER_SHOW] = function(tip, id)
        c.hovered = c.hovered + 1
        if type(tip) == "table" and type(tip.Show) == "function" then tip:Show() end
    end
    _G.LFGBrowseSearchEntry_OnEnter = function() end
    _G.LFGBrowseSearchEntry_OnClick = function() end
    -- The list itself, as far as walking its frames (read only).
    local box = {}
    function box:ForEachFrame(fn)
        for _, frame in ipairs(c.visible) do fn(frame) end
    end
    _G.LFGBrowseFrame = { ScrollBox = box }
    c.box, c.forEach = box, box.ForEachFrame
    for _, name in ipairs({ ROW_UPDATE, HOVER_SHOW, "LFGBrowseSearchEntry_OnEnter", "LFGBrowseSearchEntry_OnClick",
        "LFGBrowseFrame" }) do
        c.blizzard[name] = _G[name]
    end
end

-- A listing: its leader and members by name, the activities it is for.
-- `more` overrides or adds fields of the search result (hasSelf, isDelisted).
local function List(id, leader, members, activities, more)
    local c = client
    local players = { { name = leader, isLeader = true, level = 30, classFilename = "WARRIOR" } }
    for _, name in ipairs(members or {}) do
        players[#players + 1] = { name = name, isLeader = false, level = 30, classFilename = "MAGE" }
    end
    local info = { searchResultID = id, leaderName = leader, numMembers = #players, activityIDs = activities or {},
        hasSelf = false, isDelisted = false }
    for key, value in pairs(more or {}) do info[key] = value end
    c.listings[id], c.players[id] = info, players
    return id
end

-- A row of Blizzard's list. In the row's own coordinates the words end
-- where the proposal's section 0 has them at their shortest, so the gap
-- beside them is wide: 200 on the tall row (its most), 98 on the short.
local function NewRow(height)
    height = height or 72
    local row = mock.NewWidget("Button", nil, UIParent)
    -- A frame's unknown field is nil in the client; the mock's widgets
    -- raise on one, which is right for the addon's own frames only.
    setmetatable(row, nil)
    row.width, row.height, row.left, row.shown = 445, height, 120, true
    row.resultID = 0
    local function Region(kind, right)
        local region = mock.NewWidget(kind, nil, row)
        region.shown, region.right = true, row.left + right
        return region
    end
    row.Name = Region("FontString", 120)
    row.Level = Region("FontString", 140)
    row.ClassIcon = Region("Texture", 160)
    row.ActivityName = Region("FontString", 50)
    if height >= 60 then row.PlaystyleLabel = Region("FontString", 44) end
    return row
end

local function NewHover()
    local tip = mock.NewWidget("Frame", nil, UIParent)
    setmetatable(tip, nil)
    tip.at, tip.left, tip.right, tip.bottom = { 400, 500 }, 300, 500, 380
    return tip
end

--------------------------------------------------------------------------
-- Reading what was laid
--------------------------------------------------------------------------

local ns, GF

local function Guid(i) return ("Player-4620-0F%06X"):format(i) end

-- Someone written into the diary, with their tags in that order.
local function Entry(guid, first, surname, tags)
    ns.Characters.Observe(guid, { first = first, surname = surname, level = 30, faction = "Horde" })
    local entry, added = ns.Diary.Add(guid, { source = "test", quiet = true, tags = tags })
    Check(entry ~= nil and added, "the test could not add " .. first .. " to the diary")
    Eq(#entry.tags, #(tags or {}), "the test's tags for " .. first .. " did not take")
    return guid
end

local function Run(instanceID, name, daysAgo, wing, ...)
    local members = {}
    for i = 1, select("#", ...) do members[i] = { guid = (select(i, ...)) } end
    local at = mock.now - daysAgo * DAY
    return ns.Instances.New({ instanceID = instanceID, name = name, wing = wing, startedAt = at, endedAt = at + 2400,
        members = members })
end

local function Meeting(guid, daysAgo)
    local at = mock.now - daysAgo * DAY
    ns.Sessions.New({ source = "nearby", startedAt = at, endedAt = at + 600, zones = { "Mulgore" },
        participants = { [guid] = { since = at, last = at + 600, seconds = 600 } } })
end

-- A search's results came: who was resolved is forgotten (proposal: "Each
-- name is resolved once per search ... LFG_LIST_SEARCH_RESULTS_RECEIVED
-- forgets"). Fired wherever this file changes the diary under the list.
local function NewSearch()
    ns.Touch()
    mock.fire(SEARCH)
end

local function Has(text, piece) return tostring(text):find(tostring(piece), 1, true) ~= nil end

-- Text without its colour codes (a tag is written in its own ink).
local function Plain(text)
    return (tostring(text or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end

-- What the addon kept of an error it swallowed, for a failure's message.
local function Kept()
    local err = GF and GF.lastError
    return err and (" (swallowed: " .. tostring(err) .. ")") or ""
end

-- Blizzard fills `row` for listing `id`; the hook runs after it.
local function Update(row, id, what)
    row.resultID = id
    local before = client.filled
    local ok, err = pcall(_G[ROW_UPDATE], row)
    Check(ok, (what or "a row's update") .. " raised " .. tostring(err))
    Eq(client.filled, before + 1, (what or "a row's update") .. ": Blizzard's own function did not run once")
end

-- Blizzard fills and shows its hover for listing `id`; the leaf's place is
-- picked now, not on the next frame.
local function Hover(tip, id, what)
    local before = client.hovered
    local ok, err = pcall(_G[HOVER_SHOW], tip, id)
    Check(ok, (what or "the hover") .. " raised " .. tostring(err))
    Eq(client.hovered, before + 1, (what or "the hover") .. ": Blizzard's own function did not run once")
    GF.Settle()
end

-- The row's strip, which must be there.
local function Laid(row, what)
    local strip = GF.Strip(row)
    Check(strip ~= nil, what .. ": no strip on the row" .. Kept())
    return strip
end

local function Bare(row, what)
    Eq(GF.Strip(row), nil, what .. ": a strip on the row")
end

-- The strip's two lines as read: the hand, and the small hand under it.
local function Says(strip)
    return Plain(strip.name:GetText()), Plain(strip:What())
end

-- The hand alone (one value, for use inside a call).
local function Hand(strip)
    return (Says(strip))
end

local function MouseOn(frame)
    local mouse = frame.recorded.calls.EnableMouse
    return mouse ~= nil and mouse[1] == true
end

-- Everything under `root` a mouse could land on: a frame shown (with all
-- above it, up to `root`) that is a button or has the mouse on.
local function Landable(root)
    local found = {}
    local function Walk(frame, visible)
        for _, child in ipairs(frame.children or {}) do
            local shown = visible and child:IsShown()
            if shown and (child.frameType == "Button" or MouseOn(child)) then found[#found + 1] = child end
            Walk(child, shown)
        end
    end
    Walk(root, root:IsShown())
    return #found
end

-- The warning's rule as drawn: the strip's own textures, shown, in the
-- rubric at the rule's alpha (proposal: "the reunion toast's red double
-- rule ... the same ink", WARN.alpha 0.85). Two boxes of four sides.
local function Rules(strip)
    local R, alpha, n = ns.Style.RUBRIC, GF.WARN.alpha, 0
    for _, w in ipairs(mock.frames) do
        if w.frameType == "Texture" and w.parent == strip and w:IsShown() then
            local c = w.recorded.calls.SetColorTexture
            if c and c[1] == R[1] and c[2] == R[2] and c[3] == R[3] and c[4] == alpha then n = n + 1 end
        end
    end
    return n
end

local function Warned(row, what)
    local strip = Laid(row, what)
    Eq(strip.warned, true, what .. ": strip.warned")
    Check(Rules(strip) >= 8, what .. ": the red double rule is not drawn (" .. Rules(strip) .. " of 8 sides)")
end

local function Unwarned(row, what)
    local strip = Laid(row, what)
    Check(strip.warned ~= true, what .. ": strip.warned on someone without foe or avoid")
    Eq(Rules(strip), 0, what .. ": a red rule round someone without foe or avoid")
end

local function Under(w, root)
    for _ = 1, 24 do
        if w == nil then return false end
        if w == root then return true end
        w = w.parent
    end
    return false
end

-- Every line of text shown on `root`.
local function Written(root)
    local texts = {}
    for _, w in ipairs(mock.frames) do
        if w.frameType == "FontString" and w:IsShown() and Under(w, root) then
            local text = Plain(w:GetText())
            if text ~= "" then texts[#texts + 1] = text end
        end
    end
    return texts
end

-- Which of `names` are written on `root`: a set, and how many.
local function NamesOn(root, names)
    local found, n = {}, 0
    for _, text in ipairs(Written(root)) do
        for _, name in ipairs(names) do
            if not found[name] and Has(text, name) then
                found[name] = true
                n = n + 1
            end
        end
    end
    return found, n
end

-- A Blizzard frame as it is now, and that nothing of ours was put on it
-- since: no new field (the mock's own `children`, which CreateFrame keeps
-- for a parent, aside), no method replaced, no widget call made on it, no
-- script set or hooked, no anchor changed.
local function Snapshot(w)
    local s = { keys = {}, calls = {}, scripts = {}, points = #w.recorded.points }
    for key, value in pairs(w) do s.keys[key] = value end
    for key, value in pairs(w.recorded.calls) do s.calls[key] = value end
    for key, value in pairs(w.scripts) do s.scripts[key] = value end
    return s
end

local function Untouched(w, s, what)
    for key, value in pairs(w) do
        if s.keys[key] == nil then
            Check(key == "children", what .. ": a new field on Blizzard's frame, '" .. tostring(key) .. "'")
        elseif type(value) == "function" then
            Check(value == s.keys[key], what .. ": Blizzard's " .. tostring(key) .. " was replaced")
        end
    end
    for key, value in pairs(w.recorded.calls) do
        Check(s.calls[key] == value, what .. ": " .. tostring(key) .. " was called on Blizzard's frame")
    end
    for key, value in pairs(w.scripts) do
        Check(s.scripts[key] == value, what .. ": the script " .. tostring(key) .. " was set or hooked on Blizzard's frame")
    end
    Eq(#w.recorded.points, s.points, what .. ": Blizzard's frame was anchored anew")
end

--------------------------------------------------------------------------
Section("the hooks: set when Blizzard's panel loads")

Client()
ns = T.Boot()
T.BlankDiary()
GF = ns.UI.GroupFinder

Check(type(GF) == "table", "ns.UI.GroupFinder is not there (UI/Blizzard/GroupFinder.lua)")
for _, name in ipairs({ "Strip", "Holder", "Leaf", "Settle", "Refresh", "Reset", "Hook" }) do
    Check(type(GF[name]) == "function", "ns.UI.GroupFinder." .. name .. " is not there (the proposal names it for the tests)")
end
Check(type(ns.UI.GroupFinderText) == "table" and type(ns.UI.GroupFinderText.Row) == "function"
    and type(ns.UI.GroupFinderText.Person) == "function", "ns.UI.GroupFinderText.Row / Person are not there")
Eq(ns.Setting("groupFinder"), true, "the setting `groupFinder` is not on by default")

-- The panel loads on demand: at login there is nothing to hook, and
-- nothing is.
Eq(next(client.hooked), nil, "something was hooked before the panel was loaded")
mock.fire("ADDON_LOADED", "Blizzard_SomethingElse")
Eq(next(client.hooked), nil, "another addon's load set a hook")

LoadPanel()
mock.fire("ADDON_LOADED", BLIZZARD)
Eq(client.hooked[ROW_UPDATE], 1, "LFGBrowseSearchEntry_Update is not hooked at the panel's ADDON_LOADED")
Eq(client.hooked[HOVER_SHOW], 1, "LFGBrowseSearchEntryTooltip_UpdateAndShow is not hooked at the panel's ADDON_LOADED")

-- Once: a second load event, or asking again, hooks nothing twice.
mock.fire("ADDON_LOADED", BLIZZARD)
GF.Hook()
Eq(client.hooked[ROW_UPDATE], 1, "the row's update was hooked twice")
Eq(client.hooked[HOVER_SHOW], 1, "the hover was hooked twice")

--------------------------------------------------------------------------
-- The diary, and what the list shows
--------------------------------------------------------------------------

local TAMSIN = Entry(Guid(1), "Tamsin", "Reed", { "friend" })
local ODRIC = Entry(Guid(2), "Odric", "Vane", { "helper", "foe" })
local MAREN = Entry(Guid(3), "Maren", "Holt")
local PERRIN = Entry(Guid(4), "Perrin", "Ashdown", { "avoid" })
local BREDA = Entry(Guid(5), "Breda", "Quill", { "guildmate" })
local HOLLIS = Entry(Guid(6), "Hollis", "Wren")
local IVES = Entry(Guid(7), "Ives", "Tarn")
local JUNIA = Entry(Guid(8), "Junia", "Pell")
local KESTER = Entry(Guid(9), "Kester", "Lowe")

local FRIEND, HELPER, FOE, AVOID = ns.Diary.TagLabel("friend"), ns.Diary.TagLabel("helper"),
    ns.Diary.TagLabel("foe"), ns.Diary.TagLabel("avoid")

-- With Tamsin: Uldaman 3 times, Gnomeregan 5 times (the more run).
local ULDAMAN, GNOMEREGAN, MONASTERY = 70, 90, 189
Run(ULDAMAN, "Uldaman", 30, nil, TAMSIN)
Run(ULDAMAN, "Uldaman", 29, nil, TAMSIN, BREDA)
Run(ULDAMAN, "Uldaman", 28, nil, TAMSIN)
for i = 1, 5 do Run(GNOMEREGAN, "Gnomeregan", 20 - i, nil, TAMSIN) end
-- With Maren: Scarlet Monastery 3 times, a wing each, and Gnomeregan 4 times.
Run(MONASTERY, "Scarlet Monastery", 12, "Library", MAREN)
Run(MONASTERY, "Scarlet Monastery", 11, "Armory", MAREN)
Run(MONASTERY, "Scarlet Monastery", 10, "Cathedral", MAREN)
for i = 1, 4 do Run(GNOMEREGAN, "Gnomeregan", 40 - i, nil, MAREN) end
-- With Odric: no run. Met on four days.
for i = 1, 4 do Meeting(ODRIC, 3 * i) end
ns.Touch()

Eq(ns.Instances.Shared(TAMSIN).total, 8, "the test's runs with Tamsin")
Eq(ns.Instances.Shared(MAREN).total, 7, "the test's runs with Maren")
Eq(ns.Instances.Shared(ODRIC).total, 0, "the test's Odric has a run")
local MET = ns.People.Stats(ODRIC).timesMet
Check(MET >= 3, "the test's meetings with Odric did not count (" .. tostring(MET) .. ")")

-- Activities: a number each, a map each. Scarlet Monastery's four wings
-- are four activities with one map (probe, second round).
client.activities[701] = { mapID = ULDAMAN, fullName = "Uldaman" }
client.activities[702] = { mapID = GNOMEREGAN, fullName = "Gnomeregan" }
client.activities[801] = { mapID = MONASTERY, fullName = "Scarlet Monastery - Graveyard" }
client.activities[802] = { mapID = MONASTERY, fullName = "Scarlet Monastery - Library" }
client.activities[803] = { mapID = MONASTERY, fullName = "Scarlet Monastery - Armory" }
client.activities[804] = { mapID = MONASTERY, fullName = "Scarlet Monastery - Cathedral" }
client.activities[900] = { mapID = 1, fullName = "Somewhere never run" }

local L_TAMSIN = List(1, "Tamsin Reed", nil, { 701 })
local L_NOBODY = List(2, "Alder Voss", { "Stranger Passing" }, { 701 })
local L_OWN = List(3, "Tamsin Reed", nil, { 701 }, { hasSelf = true })
local L_COUNT = List(4, "Corwin Ashby", { "Tamsin Reed", "Stranger Passing", "Breda Quill" }, { 702 })
local L_ODRIC = List(5, "Odric Vane", nil, { 701 })
local L_MAREN = List(6, "Maren Holt", nil, { 801, 802, 803, 804 })
local L_PERRIN = List(7, "Perrin Ashdown", nil, { 701 })
local L_BREDA = List(8, "Breda Quill", nil, { 900 })
local L_AMONG = List(9, "Edda Marsh", { "Stranger Passing", "Perrin Ashdown" }, { 702 })
local L_GONE = List(10, "Tamsin Reed", nil, { 701 }, { isDelisted = true })
local L_BIG = List(11, "Tamsin Reed", { "Odric Vane", "Maren Holt", "Stranger Passing", "Breda Quill", "Hollis Wren",
    "Ives Tarn", "Junia Pell", "Kester Lowe" }, { 702 })
local L_GNOMER = List(12, "Tamsin Reed", nil, { 702 })
local L_ELSEWHERE = List(13, "Tamsin Reed", nil, { 900 })
local L_SOLO_NOBODY = List(14, "Alder Voss", nil, { 701 })

NewSearch()

local row = NewRow(72)
local tip = NewHover()
local rowWas, tipWas = Snapshot(row), Snapshot(tip)
local regionsWas = {}
for _, key in ipairs({ "Name", "Level", "ClassIcon", "ActivityName", "PlaystyleLabel" }) do
    regionsWas[key] = Snapshot(row[key])
end

--------------------------------------------------------------------------
Section("a row: who gets a strip")

-- The leader is in the diary.
Update(row, L_TAMSIN)
local strip = Laid(row, "a listing led by a diary entry")
Eq(GF.lastError, nil, "an error was swallowed laying a plain strip")

-- Nobody of the listing is in the diary.
Update(row, L_NOBODY)
Bare(row, "a listing of strangers")
Update(row, L_SOLO_NOBODY)
Bare(row, "a stranger's solo listing")

-- The user's own listing, even where its leader's name is a diary entry's.
Update(row, L_OWN)
Bare(row, "the user's own listing (hasSelf)")

-- The leader is unknown, two of the group are known: the count.
Update(row, L_COUNT)
strip = Laid(row, "an unknown leader with known members")
local hand = Says(strip)
Check(Has(hand, "2"), "two known members of an unknown leader: the hand does not say 2 ('" .. hand .. "')")
Check(not Has(hand, FRIEND), "an unknown leader's strip carries a member's tag in the hand ('" .. hand .. "')")
Unwarned(row, "an unknown leader with two harmless members")
Eq(GF.lastError, nil, "an error was swallowed laying the count")

--------------------------------------------------------------------------
Section("a row: where the strip lies")

-- Proposal, "For the test engineer": on a 72 row the strip's box ends at
-- x rowWidth - 181 and y 72 - 4, inside the row, at most 200 wide.
Update(row, L_TAMSIN)
strip = Laid(row, "the tall row")
local box = strip.box
Check(type(box) == "table" and #box == 4, "the strip has no box")
Check(math.abs(box[1] + box[3] - (445 - 181)) < 0.01,
    "the strip's right end is at x " .. tostring(box[1] + box[3]) .. ", not 264")
Check(math.abs(box[2] + box[4] - (72 - 4)) < 0.01,
    "the strip's foot is at y " .. tostring(box[2] + box[4]) .. ", not 68")
Check(box[1] >= 0 and box[2] >= 0, "the strip stands out of the row (x " .. box[1] .. ", y " .. box[2] .. ")")
Check(box[3] <= 200.01, "the strip is wider than 200 (" .. box[3] .. ")")

-- Its holder is a plain frame of ours on the row.
local holder = GF.Holder(row)
Check(holder ~= nil, "the row has no holder")
Eq(holder.frameType, "Frame", "the holder's frame type")
Eq(holder:GetParent(), row, "the holder is not the row's child (it has to scroll and be clipped with it)")

-- The short row has room for the hand only.
local short = NewRow(52)
Update(short, L_TAMSIN)
strip = Laid(short, "the short row")
local shortHand, shortUnder = Says(strip)
Eq(shortUnder, "", "the short row's strip has a line under the hand")
Check(Has(shortHand, FRIEND), "the short row's hand does not show the tag ('" .. shortHand .. "')")
box = strip.box
Check(math.abs(box[1] + box[3] - (445 - 181)) < 0.01, "the short row's strip does not end at x 264")
Check(box[2] >= 0 and box[2] + box[4] <= 52, "the short row's strip stands out of the row")

--------------------------------------------------------------------------
Section("the strip's words: tags")

-- A tag stands in the hand.
Update(row, L_TAMSIN)
hand = Says(Laid(row, "a friend"))
Check(Has(hand, FRIEND), "the tag 'friend' is not in the hand ('" .. hand .. "')")

-- The player's own tag as they wrote it.
Update(row, L_BREDA)
hand = Says(Laid(row, "someone with a tag of the player's own"))
Check(Has(hand, "guildmate"), "the player's own tag is not in the hand ('" .. hand .. "')")
Check(not Has(hand, FRIEND), "another listing's tag is in the hand ('" .. hand .. "')")

-- Both of two tags where there is room, the warning first (the diary has
-- them as helper, foe).
Update(row, L_ODRIC)
hand = Says(Laid(row, "a helper who is a foe"))
Check(Has(hand, FOE) and Has(hand, HELPER), "not both tags in the hand ('" .. hand .. "')")
Check(hand:find(FOE, 1, true) < hand:find(HELPER, 1, true), "foe does not come first ('" .. hand .. "')")

--------------------------------------------------------------------------
Section("the strip's words: the runs, the listing's dungeon first")

local under

-- Listed for Uldaman: Uldaman and its 3, though Gnomeregan was run 5 times.
Update(row, L_TAMSIN)
hand, under = Says(Laid(row, "listed for Uldaman"))
Check(Has(under, "Uldaman"), "the listing's dungeon is not named ('" .. under .. "')")
Check(Has(under, "3"), "the runs of the listing's dungeon are not counted ('" .. under .. "')")
if Has(under, "Gnomeregan") then
    Check(under:find("Uldaman", 1, true) < under:find("Gnomeregan", 1, true),
        "a more-run dungeon comes before the listing's ('" .. under .. "')")
end

-- The same person listed for Gnomeregan: Gnomeregan and its 5.
Update(row, L_GNOMER)
hand, under = Says(Laid(row, "listed for Gnomeregan"))
Check(Has(under, "Gnomeregan") and Has(under, "5"), "listed for Gnomeregan ('" .. under .. "')")
Check(not Has(under, "Uldaman") or under:find("Gnomeregan", 1, true) < under:find("Uldaman", 1, true),
    "the row kept the last listing's dungeon ('" .. under .. "')")

-- Listed for a dungeon never run with them: the most run one.
Update(row, L_ELSEWHERE)
hand, under = Says(Laid(row, "listed for a dungeon never run together"))
Check(Has(under, "Gnomeregan") and Has(under, "5"), "without a run of the listing's dungeon, the most run ('" .. under .. "')")

-- Four activities of one map: Scarlet Monastery once, whole, with all 3
-- runs of it; not a wing's one, and not Gnomeregan's 4.
Update(row, L_MAREN)
hand, under = Says(Laid(row, "listed for four wings"))
Check(Has(under, "Scarlet Monastery"), "the wings' dungeon is not named ('" .. under .. "')")
Check(Has(under, "3"), "the dungeon is not counted whole, 3 runs ('" .. under .. "')")
local _, times = under:gsub("Scarlet Monastery", "")
Eq(times, 1, "the dungeon is named once for its four activities ('" .. under .. "')")
Eq(GF.lastError, nil, "an error was swallowed laying the wings")

-- ... and what the words were given says so too: one map for the four.
do
    local Words = ns.UI.GroupFinderText
    local real, seen = Words.Row, nil
    Words.Row = function(listing, ...)
        seen = listing
        return real(listing, ...)
    end
    NewSearch()
    local other = NewRow(72)
    Update(other, L_MAREN)
    Words.Row = real
    Laid(other, "the wings, on a second row")
    Check(type(seen) == "table" and type(seen.maps) == "table", "the words were given no listing with its maps")
    Eq(ns.CountKeys(seen.maps), 1, "four activities of one map are not one dungeon to the words")
    Check(seen.maps[MONASTERY] ~= nil, "the listing's map is not the visits' instanceID")
end

--------------------------------------------------------------------------
Section("the strip's words: without a shared run, how often you met")

Update(row, L_ODRIC)
hand, under = Says(Laid(row, "met, never ran a dungeon"))
Check(Has(under, tostring(MET)), "how often they met (" .. MET .. ") is not said ('" .. under .. "')")
Check(not Has(under, "Uldaman") and not Has(under, "Gnomeregan"),
    "a dungeon is named for someone never run with ('" .. under .. "')")

--------------------------------------------------------------------------
Section("the red rule: a foe or someone to avoid, and nobody else")

Update(row, L_ODRIC)
Warned(row, "a foe")
Update(row, L_PERRIN)
Warned(row, "someone to avoid")
hand = Says(Laid(row, "someone to avoid"))
Check(Has(hand, AVOID), "never colour alone: 'avoid' is not in the hand ('" .. hand .. "')")

-- A member to avoid under an unknown leader (proposal: "the leader, or any
-- member the diary knows").
Update(row, L_AMONG)
Warned(row, "a member to avoid")
hand = Says(Laid(row, "a member to avoid"))
Check(Has(hand, "1"), "one known member: the hand does not say 1 ('" .. hand .. "')")

-- The same row for someone harmless: the rule goes.
Update(row, L_BREDA)
Unwarned(row, "a guildmate, after someone to avoid on the same row")
Update(row, L_TAMSIN)
Unwarned(row, "a friend")
Update(row, L_MAREN)
Unwarned(row, "someone without a tag")

--------------------------------------------------------------------------
Section("a delisted listing: at half")

Update(row, L_GONE)
Laid(row, "a delisted listing")
Eq(GF.Holder(row):GetAlpha(), 0.5, "a delisted listing's strip is not at half")
-- Listed again.
client.listings[L_GONE].isDelisted = false
Update(row, L_GONE)
Eq(GF.Holder(row):GetAlpha(), 1, "listed again, the strip is still dimmed")
client.listings[L_GONE].isDelisted = true
Update(row, L_GONE)
Eq(GF.Holder(row):GetAlpha(), 0.5, "delisted a second time")
-- The row reused for a listing that stands.
Update(row, L_TAMSIN)
Laid(row, "a listed listing, after a delisted one on the same row")
Eq(GF.Holder(row):GetAlpha(), 1, "the row kept the delisted listing's dimming")

--------------------------------------------------------------------------
Section("names: not there yet, secret, shared by two")

do
    -- Not loaded: nil now, there at the row's next update (no new search
    -- in between: the client just updates the row).
    local L_LATE = List(20, "Tamsin Reed", nil, { 701 })
    client.listings[L_LATE].leaderName = nil
    local late = NewRow(72)
    Update(late, L_LATE, "a leader's name not loaded")
    Bare(late, "a leader's name not loaded")
    Eq(GF.lastError, nil, "a nil name raised inside the hook: " .. tostring(GF.lastError))
    client.listings[L_LATE].leaderName = "Tamsin Reed"
    Update(late, L_LATE)
    hand = Says(Laid(late, "the name loaded by the next update"))
    Check(Has(hand, FRIEND), "the late name's strip is not theirs ('" .. hand .. "')")

    -- The same for members' names under an unknown leader.
    local L_LATE_MEMBERS = List(21, "Edda Marsh", { "Tamsin Reed", "Breda Quill" }, { 701 })
    client.players[L_LATE_MEMBERS][2].name, client.players[L_LATE_MEMBERS][3].name = nil, nil
    Update(late, L_LATE_MEMBERS, "members' names not loaded")
    Bare(late, "members' names not loaded")
    client.players[L_LATE_MEMBERS][2].name = "Tamsin Reed"
    Update(late, L_LATE_MEMBERS)
    hand = Says(Laid(late, "one member's name loaded"))
    Check(Has(hand, "1"), "one member's name loaded: the hand does not say 1 ('" .. hand .. "')")
    client.players[L_LATE_MEMBERS][3].name = "Breda Quill"
    Update(late, L_LATE_MEMBERS)
    hand = Says(Laid(late, "both members' names loaded"))
    Check(Has(hand, "2"), "both members' names loaded: the hand does not say 2 ('" .. hand .. "')")

    -- Secret (a chat lockdown): nothing, and nothing raised, not even
    -- inside the hook.
    local L_SECRET = List(22, "Tamsin Reed", nil, { 701 })
    client.listings[L_SECRET].leaderName = mock.secret("Tamsin Reed")
    Check(ns.IsSecret(client.listings[L_SECRET].leaderName), "the test's secret is not one")
    local hidden = NewRow(72)
    Update(hidden, L_TAMSIN)
    Laid(hidden, "before the lockdown")
    GF.lastError = nil
    Update(hidden, L_SECRET, "a secret leader name")
    Bare(hidden, "a secret leader name")
    Eq(GF.lastError, nil, "a secret name raised inside the hook: " .. tostring(GF.lastError))

    local L_SECRET_MEMBERS = List(23, "Edda Marsh", { "Tamsin Reed", "Breda Quill" }, { 701 })
    client.players[L_SECRET_MEMBERS][2].name = mock.secret("Tamsin Reed")
    client.players[L_SECRET_MEMBERS][3].name = mock.secret("Breda Quill")
    Update(hidden, L_SECRET_MEMBERS, "secret member names")
    Bare(hidden, "secret member names")
    Eq(GF.lastError, nil, "a secret member name raised inside the hook: " .. tostring(GF.lastError))

    -- Everything about the listing secret.
    local L_LOCKED = List(24, "Tamsin Reed", { "Breda Quill" }, { 701 })
    local locked = client.listings[L_LOCKED]
    locked.leaderName, locked.numMembers = mock.secret("Tamsin Reed"), mock.secret(2)
    locked.activityIDs, locked.isDelisted = mock.secret({ 701 }), mock.secret(false)
    Update(hidden, L_LOCKED, "a listing all secret")
    Bare(hidden, "a listing all secret")
    Eq(GF.lastError, nil, "a secret listing raised inside the hook: " .. tostring(GF.lastError))

    -- Whether it is the user's own cannot be read: none (proposal, States:
    -- "hasSelf, or unreadable").
    local L_UNREADABLE = List(25, "Tamsin Reed", nil, { 701 }, { hasSelf = mock.secret(false) })
    Update(hidden, L_UNREADABLE, "a secret hasSelf")
    Bare(hidden, "a listing that will not say whether it is the user's own")
    Eq(GF.lastError, nil, "a secret hasSelf raised inside the hook: " .. tostring(GF.lastError))

    -- The lockdown over: the name reads, the strip comes.
    client.listings[L_SECRET].leaderName = "Tamsin Reed"
    Update(hidden, L_SECRET)
    Laid(hidden, "the name plain again by the next update")

    -- Two diary entries of one whole name: nothing rather than a guess.
    local L_TWIN = List(26, "Rowan Thistle", nil, { 701 })
    local ROWAN = Entry(Guid(20), "Rowan", "Thistle", { "friend" })
    NewSearch()
    local twin = NewRow(72)
    Update(twin, L_TWIN)
    Laid(twin, "one Rowan Thistle")
    local NAMESAKE = Entry(Guid(21), "Rowan", "Thistle", { "foe" })
    NewSearch()
    Update(twin, L_TWIN, "two entries of one name")
    Bare(twin, "two diary entries of one whole name")
    Eq(GF.lastError, nil, "two entries of one name raised inside the hook: " .. tostring(GF.lastError))
    -- ... as a member too: not counted.
    local L_TWIN_MEMBER = List(27, "Edda Marsh", { "Rowan Thistle" }, { 701 })
    Update(twin, L_TWIN_MEMBER)
    Bare(twin, "a member whose name two diary entries share")
    -- One of the two gone: the other is theirs again.
    ns.Diary.Remove(NAMESAKE)
    NewSearch()
    Update(twin, L_TWIN)
    hand = Says(Laid(twin, "one of the two removed"))
    Check(Has(hand, FRIEND), "the remaining Rowan's strip is not theirs ('" .. hand .. "')")
    ns.Diary.Remove(ROWAN)
    NewSearch()
    Update(twin, L_TWIN)
    Bare(twin, "someone removed from the diary")
end

--------------------------------------------------------------------------
Section("a recycled row: the listing it has now, never the last one's")

do
    local reused = NewRow(72)
    Update(reused, L_PERRIN)
    hand = Says(Laid(reused, "the first listing"))
    Check(Has(hand, AVOID), "the first listing's tag ('" .. hand .. "')")
    local first = GF.Holder(reused)

    Update(reused, L_TAMSIN)
    hand, under = Says(Laid(reused, "the second listing"))
    Check(Has(hand, FRIEND) and not Has(hand, AVOID), "the row kept the last listing's hand ('" .. hand .. "')")
    Check(Has(under, "Uldaman"), "the row does not say the second listing's runs ('" .. under .. "')")
    Unwarned(reused, "the second listing, after someone to avoid")
    Eq(GF.Holder(reused), first, "a second holder was made for the same row")

    Update(reused, L_NOBODY)
    Bare(reused, "the row reused for strangers")
    Update(reused, L_OWN)
    Bare(reused, "the row reused for the user's own listing")

    Update(reused, L_ODRIC)
    hand, under = Says(Laid(reused, "the row reused again"))
    Check(Has(hand, FOE) and not Has(hand, FRIEND), "the row shows an earlier listing's hand ('" .. hand .. "')")
    Check(not Has(under, "Uldaman"), "the row shows an earlier listing's runs ('" .. under .. "')")
    Eq(GF.Holder(reused), first, "a new holder after the row was bare")

    -- Two rows, two listings: each its own.
    local second = NewRow(72)
    Update(second, L_BREDA)
    Check(Has(Hand(Laid(second, "a second row")), "guildmate"), "the second row's own strip")
    Check(Has(Hand(Laid(reused, "the first row, after the second was filled")), FOE), "the first row lost its strip to the second")
    Check(GF.Holder(second) ~= GF.Holder(reused), "two rows share a holder")
end

--------------------------------------------------------------------------
Section("a recycled row: another leader with the same words")

do
    -- Two people the diary says the same of (no tag, no run, never met):
    -- the row handed from one to the other is theirs, not the first one's
    -- slip left lying (the slip is the person's own: its turn, its cut).
    local L_HOLLIS = List(45, "Hollis Wren", nil, { 900 })
    local L_IVES = List(46, "Ives Tarn", nil, { 900 })
    local reused = NewRow(72)
    Update(reused, L_HOLLIS)
    strip = Laid(reused, "the first of two alike")
    local handWas, underWas = Says(strip)
    local seedWas = strip.note and strip.note.seed
    Check(seedWas ~= nil, "the strip's note has no seed to tell two people's slips apart")
    Update(reused, L_IVES)
    strip = Laid(reused, "the second of two alike")
    local handNow, underNow = Says(strip)
    Eq(handNow .. "/" .. underNow, handWas .. "/" .. underWas, "the test's two people do not read alike")
    Check(strip.note.seed ~= seedWas, "the row kept the first person's slip for the second")
    Update(reused, L_HOLLIS)
    Eq(Laid(reused, "the first again").note.seed, seedWas, "the same person does not get the same slip each time")
end

--------------------------------------------------------------------------
Section("one result changed: LFG_LIST_SEARCH_RESULT_UPDATED")

do
    local CHANGED = "LFG_LIST_SEARCH_RESULT_UPDATED"
    local L_GROWS = List(50, "Alder Voss", { "Stranger Passing" }, { 701 })
    local L_STAYS = List(51, "Edda Marsh", { "Stranger Passing" }, { 701 })
    local heading = mock.NewWidget("Frame", nil, UIParent)
    setmetatable(heading, nil)
    local grows, stays = NewRow(72), NewRow(72)
    client.visible = { heading, grows, stays }
    Update(grows, L_GROWS)
    Update(stays, L_STAYS)
    Bare(grows, "a group of strangers")
    Bare(stays, "another group of strangers")

    -- Someone the diary knows joins the first group. Blizzard's row hears
    -- the event and fills itself again, before us or after: both ways the
    -- row has its strip once both have run.
    List(50, "Alder Voss", { "Stranger Passing", "Tamsin Reed" }, { 701 })
    Update(grows, L_GROWS, "Blizzard's refill before our handler")
    mock.fire(CHANGED, L_GROWS)
    hand = Says(Laid(grows, "a known member joined (Blizzard's refill first)"))
    Check(Has(hand, "1"), "the joined member is not counted ('" .. hand .. "')")
    Bare(stays, "a row of another result, after the first one changed")
    Eq(GF.Holder(heading), nil, "a heading of the list got a holder")
    Eq(GF.lastError, nil, "the event raised inside the addon: " .. tostring(GF.lastError))

    -- A second one joins; this time our handler first, then Blizzard's.
    List(50, "Alder Voss", { "Stranger Passing", "Tamsin Reed", "Breda Quill" }, { 701 })
    mock.fire(CHANGED, L_GROWS)
    Update(grows, L_GROWS, "Blizzard's refill after our handler")
    hand = Says(Laid(grows, "a second known member joined (our handler first)"))
    Check(Has(hand, "2"), "the second joined member is not counted ('" .. hand .. "')")

    -- Both leave again: the strip goes.
    List(50, "Alder Voss", { "Stranger Passing" }, { 701 })
    mock.fire(CHANGED, L_GROWS)
    Update(grows, L_GROWS)
    Bare(grows, "the known members left")

    -- The event with nothing to go by raises nothing.
    for _, id in ipairs({ 4711, "x", mock.secret(L_GROWS) }) do
        local ok, err = pcall(mock.fire, CHANGED, id)
        Check(ok, "LFG_LIST_SEARCH_RESULT_UPDATED with " .. tostring(id) .. " raised " .. tostring(err))
    end
    local ok, err = pcall(mock.fire, CHANGED)
    Check(ok, "LFG_LIST_SEARCH_RESULT_UPDATED without an id raised " .. tostring(err))
    client.visible = {}
end

--------------------------------------------------------------------------
Section("the diary changed under the list")

do
    -- Someone listed is written into the diary while the list is open: no
    -- new search, the row's next update has their strip.
    local L_NEW = List(52, "Wystan Oake", nil, { 701 })
    local r = NewRow(72)
    Update(r, L_NEW)
    Bare(r, "before they were in the diary")
    Update(r, L_NEW)
    Bare(r, "before they were in the diary, a second update")
    local WYSTAN = Entry(Guid(30), "Wystan", "Oake", { "helper" })
    Update(r, L_NEW)
    hand = Says(Laid(r, "added to the diary with the list open"))
    Check(Has(hand, HELPER), "the new entry's strip is not theirs ('" .. hand .. "')")
    -- A tag given meanwhile shows too.
    Check(ns.Diary.AddTag(WYSTAN, "foe"), "the test could not tag Wystan")
    Update(r, L_NEW)
    Warned(r, "tagged a foe with the list open")
    -- ... and taken out again, the strip goes.
    ns.Diary.Remove(WYSTAN)
    Update(r, L_NEW)
    Bare(r, "removed from the diary with the list open")
end

--------------------------------------------------------------------------
Section("the strip takes no mouse")

do
    Update(row, L_TAMSIN)
    strip = Laid(row, "a strip to click through")
    holder = GF.Holder(row)
    Check(not MouseOn(holder), "the holder takes the mouse: the row loses its clicks")
    Check(type(strip.link) == "table", "the strip has no button to check")
    Check(not strip.link:IsShown(), "the strip's button is shown (not `still`)")
    Check(not MouseOn(strip.link), "the strip's button takes the mouse (not `still`)")
    Eq(Landable(holder), 0, "something on the row's strip can be landed on")

    -- The same for a warned one and for the count.
    Update(row, L_PERRIN)
    Laid(row, "a warned strip")
    Eq(Landable(GF.Holder(row)), 0, "something on a warned strip can be landed on")
    Update(row, L_COUNT)
    Laid(row, "the count")
    Eq(Landable(GF.Holder(row)), 0, "something on the count's strip can be landed on")
end

--------------------------------------------------------------------------
Section("the hover: a leaf for everyone known, the leader first")

local KNOWN = { "Tamsin Reed", "Odric Vane", "Maren Holt", "Breda Quill", "Hollis Wren", "Ives Tarn", "Junia Pell",
    "Kester Lowe", "Perrin Ashdown" }

do
    local Words = ns.UI.GroupFinderText
    local real, asked = Words.Person, {}
    Words.Person = function(person, ...)
        asked[#asked + 1] = type(person) == "table" and person.name or "?"
        return real(person, ...)
    end
    local function Leaf() return GF.Leaf() end
    local function Shown() return Leaf() ~= nil and Leaf():IsShown() end

    -- Nobody known: no leaf, before there ever was one.
    Hover(tip, L_NOBODY, "the hover of strangers")
    Check(not Shown(), "a leaf for a listing of strangers")

    -- A solo listing has one too.
    asked = {}
    Hover(tip, L_TAMSIN, "a solo listing's hover")
    Check(Shown(), "no leaf for a solo listing of someone known" .. Kept())
    Eq(GF.lastError, nil, "an error was swallowed writing the leaf")
    local leaf = Leaf()
    Eq(leaf:GetParent(), tip, "the leaf is not a child of Blizzard's hover frame (it has to come and go with it)")
    Eq(#asked, 1, "a solo listing: people worded")
    Eq(asked[1], "Tamsin Reed", "a solo listing: who was worded")
    local found, n = NamesOn(leaf, KNOWN)
    Eq(n, 1, "a solo listing: names on the leaf")
    Check(found["Tamsin Reed"], "the solo lister's name is not on the leaf")
    local dungeon = false
    for _, text in ipairs(Written(leaf)) do dungeon = dungeon or Has(text, "Uldaman") end
    Check(dungeon, "the leaf does not name the listing's dungeon for someone run with")

    -- A group: nine listed, eight of them known. The leader first, five at
    -- most.
    asked = {}
    Hover(tip, L_BIG, "a group's hover")
    Check(Shown(), "no leaf for a group with known people")
    Eq(asked[1], "Tamsin Reed", "the leader is not the first on the leaf")
    Eq(#asked, 5, "more or fewer than five people worded for a group of eight known")
    found, n = NamesOn(Leaf(), KNOWN)
    Eq(n, 5, "names on the leaf for a group of eight known")
    Check(found["Tamsin Reed"], "the leader's name is not on the leaf")
    for i = 1, 5 do Check(found[asked[i]], asked[i] .. " was worded and is not on the leaf") end
    Check(not found["Stranger Passing"], "a stranger is named on the leaf")
    Eq(GF.lastError, nil, "an error was swallowed writing a group's leaf")

    -- An unknown leader: the known members, each a line; the leader not.
    asked = {}
    Hover(tip, L_COUNT, "the hover of an unknown leader's group")
    Check(Shown(), "no leaf where only members are known")
    Eq(#asked, 2, "the two known members worded")
    found, n = NamesOn(Leaf(), KNOWN)
    Eq(n, 2, "names on the leaf where only members are known (a smaller leaf keeps none of the last one's)")
    Check(found["Tamsin Reed"] and found["Breda Quill"], "the known members are not both on the leaf")
    local stranger = false
    for _, text in ipairs(Written(Leaf())) do stranger = stranger or Has(text, "Corwin Ashby") end
    Check(not stranger, "the unknown leader is named on the leaf")

    -- It takes no mouse.
    Check(not MouseOn(Leaf()), "the leaf takes the mouse")
    Eq(Landable(Leaf()), 0, "something on the leaf can be landed on")

    -- Nobody known, after a leaf was up: gone.
    Hover(tip, L_NOBODY, "strangers, after a leaf")
    Check(not Shown(), "the last listing's leaf stays for a listing of strangers")
    Hover(tip, L_TAMSIN)
    Check(Shown(), "the leaf does not come back")
    -- The user's own listing: none.
    Hover(tip, L_OWN, "the user's own listing's hover")
    Check(not Shown(), "a leaf for the user's own listing")

    -- A secret name on it: nothing of theirs, nothing raised.
    local L_HALF = List(30, "Tamsin Reed", { "Breda Quill" }, { 701 })
    client.listings[L_HALF].leaderName = mock.secret("Tamsin Reed")
    client.players[L_HALF][1].name = mock.secret("Tamsin Reed")
    GF.lastError = nil
    asked = {}
    Hover(tip, L_HALF, "a hover with a secret leader name")
    Eq(GF.lastError, nil, "a secret name raised inside the hover's hook: " .. tostring(GF.lastError))
    Eq(#asked, 1, "a secret leader and a known member: people worded")
    Eq(asked[1], "Breda Quill", "a secret leader and a known member: who was worded")

    Words.Person = real
end

--------------------------------------------------------------------------
Section("cost: a name is resolved once per search")

do
    local Names, Instances, People = ns.Names, ns.Instances, ns.People
    local realFind, realShared, realStats = Names.Find, Instances.Shared, People.Stats
    local find, shared, stats = {}, {}, 0
    Names.Find = function(name, ...)
        if type(name) == "string" then find[name] = (find[name] or 0) + 1 end
        return realFind(name, ...)
    end
    Instances.Shared = function(guid, ...)
        if type(guid) == "string" then shared[guid] = (shared[guid] or 0) + 1 end
        return realShared(guid, ...)
    end
    People.Stats = function(...)
        stats = stats + 1
        return realStats(...)
    end

    local members = {}
    client.player = function(id, i)
        members[id] = (members[id] or 0) + 1
        return client.players[id] and client.players[id][i] or nil
    end

    NewSearch()
    local a, b = NewRow(72), NewRow(72)
    Update(a, L_COUNT)
    Laid(a, "the first update of a search")
    Eq(members[L_COUNT], 4, "GetSearchResultPlayerInfo calls for a group of four at the first update")
    -- Seen by the wrappers at all (else the checks below prove nothing).
    Eq(find["Tamsin Reed"], 1, "a known member: Names.Find calls at the first update")
    Eq(find["Breda Quill"], 1, "a second known member: Names.Find calls at the first update")
    Eq(find["Corwin Ashby"], 1, "an unknown leader: Names.Find calls at the first update")
    Eq(shared[TAMSIN], 1, "Instances.Shared calls for a known member at the first update")
    Eq(shared[BREDA], 1, "Instances.Shared calls for the second known member")
    Eq(shared[Guid(999)], nil, "the test's counter")
    local statsOnce = stats

    -- The same row again; another row with the same listing; the same
    -- person leading another listing; the hover.
    Update(a, L_COUNT)
    Update(a, L_COUNT)
    Update(b, L_COUNT)
    Update(b, L_TAMSIN)
    Update(a, L_BREDA)
    Hover(tip, L_COUNT)
    Hover(tip, L_TAMSIN)
    Laid(b, "the same person on another row")
    Eq(find["Tamsin Reed"], 1, "Names.Find was asked again for the same person within one search")
    Eq(find["Breda Quill"], 1, "Names.Find was asked again for the second person within one search")
    Eq(find["Corwin Ashby"], 1, "Names.Find was asked again for a name the diary does not have")
    Eq(find["Stranger Passing"], 1, "Names.Find was asked again for a stranger among the members")
    Eq(shared[TAMSIN], 1, "Instances.Shared was asked again for the same person within one search")
    Eq(shared[BREDA], 1, "Instances.Shared was asked again for the second person within one search")
    Eq(stats, statsOnce, "People.Stats was asked again within one search")
    Eq(members[L_COUNT], 4, "the members of a listing were read again within one search")

    -- The next search's results: asked anew.
    mock.fire(SEARCH)
    Update(a, L_COUNT)
    Laid(a, "after the next search")
    Eq(find["Tamsin Reed"], 2, "a new search did not resolve the name anew")
    Eq(shared[TAMSIN], 2, "a new search did not read the runs anew")
    Update(a, L_COUNT)
    Eq(find["Tamsin Reed"], 2, "asked again within the second search")

    Names.Find, Instances.Shared, People.Stats = realFind, realShared, realStats
    client.player = nil
end

--------------------------------------------------------------------------
Section("the setting: off puts everything away, on lays it again")

do
    NewSearch()
    local a, b = NewRow(72), NewRow(72)
    Update(a, L_TAMSIN)
    Update(b, L_ODRIC)
    Laid(a, "before the setting is switched off")
    Laid(b, "before the setting is switched off")
    Hover(tip, L_TAMSIN)
    Check(GF.Leaf() ~= nil and GF.Leaf():IsShown(), "no leaf before the setting is switched off")

    ns.SetSetting("groupFinder", false)
    Bare(a, "the setting switched off")
    Bare(b, "the setting switched off (a second row)")
    Check(not GF.Leaf():IsShown(), "the leaf stays with the setting off")

    -- Off: Blizzard's list goes on, nothing is laid.
    Update(a, L_TAMSIN, "a row's update with the setting off")
    Bare(a, "a row updated with the setting off")
    Update(b, L_BREDA, "a row's update with the setting off")
    Bare(b, "a row updated with the setting off (another listing)")
    Hover(tip, L_TAMSIN, "the hover with the setting off")
    Check(not GF.Leaf():IsShown(), "a leaf with the setting off")

    -- On again: laid again, each row what it lists now.
    ns.SetSetting("groupFinder", true)
    hand = Says(Laid(a, "the setting switched on again"))
    Check(Has(hand, FRIEND), "on again, the first row's strip is not its listing's ('" .. hand .. "')")
    hand = Says(Laid(b, "the setting switched on again (a second row)"))
    Check(Has(hand, "guildmate"), "on again, the second row shows the listing it had before it was off ('" .. hand .. "')")
    Update(a, L_PERRIN)
    Warned(a, "a row updated after the setting came back")
    Hover(tip, L_TAMSIN)
    Check(GF.Leaf():IsShown(), "no leaf after the setting came back")

    Eq(client.hooked[ROW_UPDATE], 1, "switching the setting hooked the row's update again")
    Eq(client.hooked[HOVER_SHOW], 1, "switching the setting hooked the hover again")
end

--------------------------------------------------------------------------
Section("nothing of ours on Blizzard's frames")

-- The first row and the hover frame have carried strips and leaves through
-- every section above.
Update(row, L_PERRIN)
Laid(row, "the row the snapshot was taken of")
Hover(tip, L_BIG)
Check(GF.Leaf():IsShown(), "the hover frame the snapshot was taken of has no leaf")
row.resultID = 0
Untouched(row, rowWas, "the row")
Untouched(tip, tipWas, "the hover frame")
for key, was in pairs(regionsWas) do Untouched(row[key], was, "the row's " .. key) end

-- No Blizzard function replaced: the two hooked ones are what
-- hooksecurefunc made of them, the others what Blizzard set, and
-- C_LFGList is as it was.
local function GlobalsAsTheyWere(what)
    for name, fn in pairs(client.blizzard) do
        if client.wrappers[name] then
            Check(_G[name] == client.wrappers[name], what .. ": " .. name .. " was replaced, not hooked")
        else
            Check(_G[name] == fn, what .. ": " .. name .. " was replaced")
        end
    end
    Eq(ns.CountKeys(client.hooked), 2, what .. ": the number of functions hooked")
    Check(_G.C_LFGList == client.api, what .. ": C_LFGList was replaced")
    for name, fn in pairs(client.apiFunctions) do
        Check(_G.C_LFGList[name] == fn, what .. ": C_LFGList." .. name .. " was replaced")
    end
    for name in pairs(_G.C_LFGList) do
        Check(client.apiFunctions[name] ~= nil, what .. ": C_LFGList." .. tostring(name) .. " was added")
    end
    Check(_G.LFGBrowseFrame.ScrollBox == client.box, what .. ": the list's ScrollBox was replaced")
    Check(client.box.ForEachFrame == client.forEach, what .. ": the ScrollBox's ForEachFrame was replaced")
    Eq(ns.CountKeys(_G.LFGBrowseFrame), 1, what .. ": fields on LFGBrowseFrame")
    Eq(ns.CountKeys(client.box), 1, what .. ": fields on the list's ScrollBox")
    for name in pairs(_G) do
        if type(name) == "string" and name:find("^LFG") then
            Check(client.blizzard[name] ~= nil, what .. ": a new global in Blizzard's names, " .. name)
        end
    end
end
GlobalsAsTheyWere("after every strip and leaf")

--------------------------------------------------------------------------
Section("break it: garbage and errors never reach the list")

do
    local bad = NewRow(72)
    local garbage = 6000

    -- A good strip first each time, so a stale one would show.
    local function Fresh()
        client.info, client.player, client.activity = nil, nil, nil
        Update(bad, L_TAMSIN)
        Laid(bad, "before a break-it round")
    end

    -- Blizzard's update of `bad` completes, nothing is raised, no strip.
    local function Survives(what, bare)
        local before = client.filled
        local ok, err = pcall(_G[ROW_UPDATE], bad)
        Check(ok, what .. ": raised into Blizzard's list: " .. tostring(err))
        Eq(client.filled, before + 1, what .. ": Blizzard's own update did not complete")
        if bare ~= false then Bare(bad, what) end
    end

    -- The row has no result, or not one.
    for _, case in ipairs({
        { "no resultID", nil },
        { "a resultID nobody listed", 4711 },
        { "a string for a resultID", "x" },
        { "a table for a resultID", {} },
        { "a boolean for a resultID", true },
        { "a secret resultID", mock.secret(L_TAMSIN) },
    }) do
        Fresh()
        bad.resultID = case[2]
        Survives(case[1])
    end

    -- GetSearchResultInfo answers nothing, or not a table, or half of one.
    for _, case in ipairs({
        { "GetSearchResultInfo nil", function() return nil end },
        { "GetSearchResultInfo a string", function() return "garbage" end },
        { "GetSearchResultInfo a number", function() return 7 end },
        { "GetSearchResultInfo true", function() return true end },
        { "GetSearchResultInfo a secret", function() return mock.secret({ leaderName = "Tamsin Reed" }) end },
        { "GetSearchResultInfo an empty table", function() return {} end },
        { "GetSearchResultInfo raising", function() error("boom: search result") end },
        { "a number for a leader's name", function() return { leaderName = 42, numMembers = 1, hasSelf = false } end },
        { "a table for a leader's name", function() return { leaderName = {}, numMembers = 1, hasSelf = false } end },
        { "a string for numMembers", function()
            return { leaderName = "Alder Voss", numMembers = "many", hasSelf = false }
        end },
        { "a raid's numMembers", function()
            return { leaderName = "Alder Voss", numMembers = 40, hasSelf = false }
        end },
    }) do
        -- A result nobody resolved yet (one the addon has judged is kept
        -- for the search, and the client does not change it unsaid).
        garbage = garbage + 1
        Fresh()
        client.info = case[2]
        bad.resultID = garbage
        Survives(case[1])
    end

    -- GetSearchResultPlayerInfo answers nothing, or not a table: an
    -- unknown leader's group has nobody to count.
    for _, case in ipairs({
        { "GetSearchResultPlayerInfo nil", function() return nil end },
        { "GetSearchResultPlayerInfo a string", function() return "Tamsin Reed" end },
        { "GetSearchResultPlayerInfo a secret", function() return mock.secret({ name = "Tamsin Reed" }) end },
        { "GetSearchResultPlayerInfo an empty table", function() return {} end },
        { "GetSearchResultPlayerInfo raising", function() error("boom: player info") end },
    }) do
        Fresh()
        NewSearch()
        client.player = case[2]
        bad.resultID = L_COUNT
        Survives(case[1])
    end

    -- The activities are garbage: nothing raised. (Whether the leader's
    -- strip is laid without its dungeon is the code's to say.)
    for _, case in ipairs({
        { "GetActivityInfoTable nil", function() return nil end },
        { "GetActivityInfoTable a string", function() return "Uldaman" end },
        { "GetActivityInfoTable a secret", function() return mock.secret({ mapID = ULDAMAN }) end },
        { "GetActivityInfoTable a secret map", function() return { mapID = mock.secret(ULDAMAN) } end },
        { "GetActivityInfoTable raising", function() error("boom: activity") end },
    }) do
        Fresh()
        NewSearch()
        client.activity = case[2]
        bad.resultID = L_GNOMER
        Survives(case[1], false)
    end
    for _, case in ipairs({
        { "a number for activityIDs", 7 },
        { "a string for activityIDs", "701" },
        { "no activityIDs", nil },
    }) do
        Fresh()
        local L_ODD = List(40, "Tamsin Reed", nil, { 701 })
        client.listings[L_ODD].activityIDs = case[2]
        bad.resultID = L_ODD
        Survives(case[1], false)
    end
    -- No activity to go by: the strip is there, with the most run dungeon.
    hand, under = Says(Laid(bad, "a listing without activities"))
    Check(Has(under, "Gnomeregan"), "without activities, the most run dungeon ('" .. under .. "')")

    -- A secret activity among plain ones is passed over (asking the client
    -- about it would throw): the strip is laid, by the ones that read.
    Fresh()
    local L_HALF_SECRET = List(41, "Maren Holt", nil, { mock.secret(702), 801 })
    GF.lastError = nil
    bad.resultID = L_HALF_SECRET
    Survives("a secret activity id", false)
    hand, under = Says(Laid(bad, "a secret activity id beside a plain one"))
    Check(Has(under, "Scarlet Monastery"), "the plain activity's dungeon is not preferred ('" .. under .. "')")
    Eq(GF.lastError, nil, "a secret activity id raised inside the hook: " .. tostring(GF.lastError))

    -- A core function made to throw. A new search first: someone already
    -- resolved would not be asked for.
    Fresh()
    local realFind = ns.Names.Find
    ns.Names.Find = function() error("boom: Names.Find") end
    NewSearch()
    bad.resultID = L_ODRIC
    GF.lastError = nil
    Survives("Names.Find raising")
    ns.Names.Find = realFind
    -- Kept for whoever debugs it, not raised.
    Check(Has(GF.lastError, "boom: Names.Find"), "the swallowed error was not kept (" .. tostring(GF.lastError) .. ")")
    -- ... and it is over with the error: the next update lays the strip.
    NewSearch()
    Update(bad, L_ODRIC)
    Check(Has(Hand(Laid(bad, "after Names.Find raised")), FOE), "the strip after an error is not the listing's")

    Fresh()
    local realShared = ns.Instances.Shared
    ns.Instances.Shared = function() error("boom: Instances.Shared") end
    NewSearch()
    bad.resultID = L_MAREN
    Survives("Instances.Shared raising")
    ns.Instances.Shared = realShared
    NewSearch()

    Fresh()
    local Words = ns.UI.GroupFinderText
    local realRow = Words.Row
    Words.Row = function() error("boom: the words") end
    -- A new search: a listing's words are said once and kept.
    NewSearch()
    bad.resultID = L_PERRIN
    Survives("the words raising")
    Words.Row = realRow
    Update(bad, L_PERRIN)
    Warned(bad, "after the words raised")

    -- A row that will not say how big it is.
    Fresh()
    local realWidth, realHeight = bad.GetWidth, bad.GetHeight
    bad.GetWidth = function() error("boom: GetWidth") end
    bad.resultID = L_ODRIC
    Survives("a row whose GetWidth raises")
    bad.GetWidth = realWidth
    Fresh()
    bad.GetHeight = function() return nil end
    bad.resultID = L_ODRIC
    Survives("a row whose GetHeight answers nil")
    bad.GetHeight = realHeight
    -- A row whose words will not say where they end still gets its strip
    -- (proposal: "Where that cannot be read, the words are taken to end
    -- at x 150").
    Fresh()
    local realRight = bad.ActivityName.GetRight
    bad.ActivityName.GetRight = function() error("boom: GetRight") end
    bad.resultID = L_ODRIC
    Survives("a row whose words will not say where they end", false)
    Laid(bad, "a row whose words will not say where they end")
    bad.ActivityName.GetRight = realRight

    -- The hover.
    client.info, client.player, client.activity = nil, nil, nil
    local function HoverSurvives(what, frame, id)
        local before = client.hovered
        local ok, err = pcall(_G[HOVER_SHOW], frame, id)
        Check(ok, what .. ": raised into Blizzard's hover: " .. tostring(err))
        Eq(client.hovered, before + 1, what .. ": Blizzard's own hover did not complete")
        local ok2, err2 = pcall(GF.Settle)
        Check(ok2, what .. ": Settle raised " .. tostring(err2))
        local leaf = GF.Leaf()
        Check(leaf == nil or not leaf:IsShown(), what .. ": a leaf is shown")
    end
    local function LeafUp()
        client.info, client.player, client.activity = nil, nil, nil
        Hover(tip, L_TAMSIN)
        Check(GF.Leaf():IsShown(), "no leaf before a break-it round")
    end
    LeafUp(); HoverSurvives("the hover with no resultID", tip, nil)
    LeafUp(); HoverSurvives("the hover with a resultID nobody listed", tip, 4711)
    LeafUp(); HoverSurvives("the hover with a table for a resultID", tip, {})
    LeafUp(); HoverSurvives("the hover with a secret resultID", tip, mock.secret(L_TAMSIN))
    LeafUp(); HoverSurvives("the hover with no frame", nil, L_TAMSIN)
    LeafUp(); HoverSurvives("the hover with a string for a frame", "tip", L_TAMSIN)
    for _, case in ipairs({
        { "the hover, GetSearchResultInfo nil", function() return nil end },
        { "the hover, GetSearchResultInfo a string", function() return "garbage" end },
        { "the hover, GetSearchResultInfo a secret", function() return mock.secret({}) end },
        { "the hover, GetSearchResultInfo raising", function() error("boom: search result") end },
    }) do
        LeafUp()
        client.info = case[2]
        HoverSurvives(case[1], tip, L_TAMSIN)
    end
    LeafUp()
    local realPerson = Words.Person
    Words.Person = function() error("boom: the leaf's words") end
    HoverSurvives("the leaf's words raising", tip, L_TAMSIN)
    Words.Person = realPerson
    LeafUp()

    client.info, client.player, client.activity = nil, nil, nil
    GlobalsAsTheyWere("after the break-it rounds")
end

--------------------------------------------------------------------------
Section("the paper strip's `still`")

do
    local host = CreateFrame("Frame")
    local Open, Right = function() end, function() end
    local function Tip() return { "a line" } end

    -- Without it, as a strip always was: the button there; the mouse on
    -- where the note has a page, a tooltip or a right click, else off.
    local plain = ns.UI.PaperStrip(host)
    plain:SetNote({ name = "Tamsin Reed", what = "Uldaman 3 times", guid = TAMSIN, onClick = Open, seed = "still:1" })
    plain:Layout(0, 0, 160)
    Check(plain.link:IsShown(), "a strip without `still`: its button is hidden")
    Check(MouseOn(plain.link), "a strip without `still`, with a page to open: the mouse is off")
    plain:SetNote({ name = "Tamsin Reed", what = "Uldaman 3 times", tip = Tip, seed = "still:1" })
    plain:Layout(0, 0, 160)
    Check(plain.link:IsShown() and MouseOn(plain.link), "a strip without `still`, with a tooltip: no button or no mouse")
    plain:SetNote({ name = "Tamsin Reed", what = "Uldaman 3 times", seed = "still:1" })
    plain:Layout(0, 0, 160)
    Check(plain.link:IsShown(), "a strip without `still` and nothing to open: its button is hidden")
    Check(not MouseOn(plain.link), "a strip without `still` and nothing to open: the mouse is on")
    plain:SetNote({ name = "Tamsin Reed", what = "Uldaman 3 times", still = false, guid = TAMSIN, seed = "still:1" })
    Check(plain.link:IsShown() and MouseOn(plain.link), "`still = false` is not as without it")

    -- With it: hidden and mouse off, whatever else the note says.
    local still = ns.UI.PaperStrip(host)
    still:SetNote({ name = "Tamsin Reed", what = "Uldaman 3 times", guid = TAMSIN, onClick = Open, tip = Tip,
        still = true, seed = "still:2" })
    still:Layout(0, 0, 160)
    Check(still:IsShown(), "a still strip is not laid")
    Check(not still.link:IsShown(), "a still strip's button is shown")
    Check(not MouseOn(still.link), "a still strip's button takes the mouse")
    Eq(still.link.recorded.calls.EnableMouse[1], false, "a still strip's mouse was not switched off")
    Eq(Hand(still), "Tamsin Reed", "a still strip does not write its name")

    -- A pooled strip that had a right click from its last use: its note
    -- alone, with `still`, still switches the mouse off.
    still:SetNote({ name = "Tamsin Reed", what = "Uldaman 3 times", guid = TAMSIN, seed = "still:2" })
    still:SetRight(Right)
    Check(still.link:IsShown() and MouseOn(still.link), "the strip, used without `still`, has no button")
    still:SetNote({ name = "Tamsin Reed", what = "Uldaman 3 times", guid = TAMSIN, tip = Tip, still = true,
        seed = "still:2" })
    still:Layout(0, 0, 160)
    Check(not still.link:IsShown(), "still, after a use with a right click: the button is shown")
    Check(not MouseOn(still.link), "still, after a use with a right click: the mouse is on")

    -- ... and used without it once more, it is a strip as ever.
    still:SetRight(nil)
    still:SetNote({ name = "Tamsin Reed", what = "Uldaman 3 times", guid = TAMSIN, onClick = Open, seed = "still:2" })
    still:Layout(0, 0, 160)
    Check(still.link:IsShown() and MouseOn(still.link), "a strip stays still after a note without it")
end

--------------------------------------------------------------------------
Section("the hooks: the panel loaded before the diary")

do
    mock.Reset()
    Client()
    LoadPanel()
    ns = T.Boot()
    T.BlankDiary()
    GF = ns.UI.GroupFinder

    -- At once: no ADDON_LOADED of the panel will come.
    Eq(client.hooked[ROW_UPDATE], 1, "the row's update is not hooked when the panel was loaded already")
    Eq(client.hooked[HOVER_SHOW], 1, "the hover is not hooked when the panel was loaded already")
    -- The event after all (another addon loading it again by name): once.
    mock.fire("ADDON_LOADED", BLIZZARD)
    Eq(client.hooked[ROW_UPDATE], 1, "hooked twice")

    Entry(Guid(1), "Tamsin", "Reed", { "friend" })
    local id = List(1, "Tamsin Reed", nil, {})
    NewSearch()
    local r = NewRow(72)
    Update(r, id)
    Check(Has(Hand(Laid(r, "the panel loaded first")), ns.Diary.TagLabel("friend")), "the strip of the panel loaded first")
end

--------------------------------------------------------------------------
Section("the setting off at login: no hook, nothing laid")

do
    mock.Reset()
    Client()
    LoadPanel()
    ns = T.Load()
    mock.SetUnit("player", F.SELF)
    mock.fire("ADDON_LOADED", ns.addonName)
    ns.db.settings.introSeen = true
    ns.db.settings.groupFinder = false
    mock.fire("PLAYER_LOGIN")
    T.BlankDiary()
    GF = ns.UI.GroupFinder
    mock.fire("ADDON_LOADED", BLIZZARD)

    Eq(next(client.hooked), nil, "a hook was set with the setting off")
    for name, fn in pairs(client.blizzard) do
        Check(_G[name] == fn, name .. " was touched with the setting off")
    end

    Entry(Guid(1), "Tamsin", "Reed", { "friend" })
    local id = List(1, "Tamsin Reed", { "Stranger Passing" }, {})
    NewSearch()
    local r, hover = NewRow(72), NewHover()
    Update(r, id, "a row's update with the setting off since login")
    Bare(r, "the setting off since login")
    Eq(GF.Holder(r), nil, "a holder was made with the setting off")
    Hover(hover, id, "the hover with the setting off since login")
    Check(GF.Leaf() == nil or not GF.Leaf():IsShown(), "a leaf with the setting off since login")

    -- The list is open, its rows filled by Blizzard: a heading, the row
    -- above, a row of strangers, a row that will not say what it lists.
    local heading = mock.NewWidget("Frame", nil, UIParent)
    setmetatable(heading, nil)
    local strangers, sealed = NewRow(72), NewRow(72)
    local nobody = List(2, "Alder Voss", nil, {})
    Update(strangers, nobody)
    sealed.resultID = mock.secret(id)
    client.visible = { heading, r, strangers, sealed }

    -- Switched on: hooked now, and the rows showing get their strips at
    -- once, without a scroll or a new search.
    local ok, err = pcall(ns.SetSetting, "groupFinder", true)
    Check(ok, "switching the setting on with the list open raised " .. tostring(err))
    Eq(client.hooked[ROW_UPDATE], 1, "switching the setting on did not hook the row's update")
    Eq(client.hooked[HOVER_SHOW], 1, "switching the setting on did not hook the hover")
    Check(Has(Hand(Laid(r, "the setting switched on with the row showing")), ns.Diary.TagLabel("friend")),
        "the showing row's strip is not its listing's")
    Bare(strangers, "a showing row of strangers, the setting switched on")
    Bare(sealed, "a showing row with a secret resultID, the setting switched on")
    Eq(GF.Holder(heading), nil, "a heading of the list got a holder")
    Eq(GF.lastError, nil, "switching the setting on raised inside the addon: " .. tostring(GF.lastError))
    client.visible = {}
    Update(r, id)
    Check(Has(Hand(Laid(r, "the setting switched on after login")), ns.Diary.TagLabel("friend")),
        "the strip after the setting was switched on")
    Hover(hover, id)
    Check(GF.Leaf() ~= nil and GF.Leaf():IsShown(), "no leaf after the setting was switched on")

    -- Off again: put away at once.
    ns.SetSetting("groupFinder", false)
    Bare(r, "the setting switched off again")
    Check(not GF.Leaf():IsShown(), "the leaf stays after the setting was switched off again")
    Eq(client.hooked[ROW_UPDATE], 1, "the row's update was hooked a second time")
end

--------------------------------------------------------------------------
-- Stage 2: people who are not in the diary (dossier, "Stage 2: people who
-- are not in the diary"; proposal, "Stage 2" and its "For the test
-- engineer (stage 2)").
--
-- A world of its own: run mates known only as members of recorded runs
-- (no character record at all), people with a dealing in the buffer, two
-- diary entries beside them. The two core lookups under it
-- (Names.Find(name, true), Interactions.Dealings) are tests/
-- group_finder_core.lua's.
--------------------------------------------------------------------------

do
    mock.Reset()
    Client()
    LoadPanel()
    ns = T.Boot()
    T.BlankDiary()
    GF = ns.UI.GroupFinder
    local Words = ns.UI.GroupFinderText
    local INK, STRONG = ns.Style.INK, ns.Style.INK_STRONG
    local ME = ns.ownGUID

    local function Guid2(i) return ("Player-4620-0D%06X"):format(i) end
    local function M(guid, first, surname) return { guid = guid, first = first, surname = surname } end
    -- A run with names on its members, as a recorded run has them.
    local function RunOf(instanceID, name, daysAgo, ...)
        local at = mock.now - daysAgo * DAY
        return ns.Instances.New({ instanceID = instanceID, name = name, startedAt = at, endedAt = at + 2400,
            members = { ... } })
    end
    -- Someone dealt with: a record (the buffer's people are asked their
    -- name by GUID) and rows in the buffer, written after the fact.
    local function Dealt(guid, first, surname, ...)
        ns.Characters.Observe(guid, { first = first, surname = surname, level = 30, faction = "Horde" })
        for i = 1, select("#", ...), 2 do
            local kind, daysAgo = select(i, ...)
            Check(ns.Interactions.Add(guid, kind, { time = mock.now - daysAgo * DAY, session = false }) ~= nil,
                "the test could not write a " .. kind .. " row")
        end
        return guid
    end
    local function IsInk(ink, r, g, b) return r == ink[1] and g == ink[2] and b == ink[3] end
    local function Lower(text) return tostring(text):lower() end

    Eq(ns.Setting("groupFinderStrangers"), true, "the setting `groupFinderStrangers` is not on by default")
    Eq(client.hooked[ROW_UPDATE], 1, "the row's update is not hooked in the stage 2 world")

    ----------------------------------------------------------------------
    -- Who there is
    ----------------------------------------------------------------------

    local ULDAMAN, GNOMEREGAN = 70, 90
    client.activities[701] = { mapID = ULDAMAN, fullName = "Uldaman" }
    client.activities[702] = { mapID = GNOMEREGAN, fullName = "Gnomeregan" }
    client.activities[900] = { mapID = 1, fullName = "Somewhere never run" }

    -- The diary: a friend (Gnomeregan 5 times), a foe, a guildmate.
    local TAMSIN = Entry(Guid2(1), "Tamsin", "Reed", { "friend" })
    local ODRIC = Entry(Guid2(2), "Odric", "Vane", { "foe" })
    local BREDA = Entry(Guid2(3), "Breda", "Quill", { "guildmate" })
    local FRIEND, FOE = ns.Diary.TagLabel("friend"), ns.Diary.TagLabel("foe")

    -- Run mates, in no diary and with no record: Wilmot (Uldaman 3 times,
    -- Gnomeregan 4 times), Sibyl (Uldaman once, and once on the user's
    -- other character).
    local WILMOT, SIBYL = Guid2(10), Guid2(11)
    local ALT = Guid2(12)
    local me, wilmot, sibyl = M(ME, "Ulverston", "Nye"), M(WILMOT, "Wilmot", "Crane"), M(SIBYL, "Sibyl", "Marsh")
    RunOf(ULDAMAN, "Uldaman", 30, me, wilmot, sibyl)
    RunOf(ULDAMAN, "Uldaman", 29, me, wilmot)
    RunOf(ULDAMAN, "Uldaman", 28, me, wilmot)
    for i = 1, 4 do RunOf(GNOMEREGAN, "Gnomeregan", 20 - i, me, wilmot) end
    for i = 1, 5 do RunOf(GNOMEREGAN, "Gnomeregan", 50 - i, me, M(TAMSIN, "Tamsin", "Reed")) end
    local other = RunOf(GNOMEREGAN, "Gnomeregan", 60, M(ALT, "Yarrow", "Pike"), sibyl)
    other.me = ALT

    -- Dealt with, never run with. The kinds' own words are read off their
    -- registrations now, whatever the content engineer makes of them.
    local KILLED_YOU, DUELLED = ns.Rows.Get("pvp_death").reason, ns.Rows.Get("duel_series").reason
    Check(type(KILLED_YOU) == "string" and type(DUELLED) == "string",
        "the test's two kinds with a `reason` (pvp_death, duel_series) have none")
    Check(ns.Rows.Get("trade").reason == nil and ns.Rows.Get("trade").dealt ~= nil,
        "the test's kind with a `dealt` mark and no `reason` (trade) is not one")
    local WORDLESS = "group_finder_test_wordless"
    Check(ns.Rows.Get(WORDLESS).reason == nil and ns.Rows.Get(WORDLESS).dealt == nil,
        "the test's kind without words has some")
    local SORREL = Dealt(Guid2(20), "Sorrel", "Finch", "trade", 3)
    local GARTH = Dealt(Guid2(21), "Garth", "Rook", "pvp_death", 2)
    local HESPER = Dealt(Guid2(22), "Hesper", "Vale", "pvp_death", 1, "duel_series", 5)
    local IONE = Dealt(Guid2(23), "Ione", "Sedge", "trade", 2, "trade", 4, "whisper_in", 6, "group_join", 8)
    local LORCAN = Dealt(Guid2(24), "Lorcan", "Pye", WORDLESS, 2, WORDLESS, 3)
    -- No dealing at all (Interactions.IsDealing): Nessa's one row is of a
    -- kind the timeline hides (a group left); Pippa only said something
    -- in earshot, twice (`chat` and `proximity`: a bystander). Tobin said
    -- something in earshot twice and traded once: one dealing, the trade.
    local NESSA = Dealt(Guid2(25), "Nessa", "Brook", "group_leave", 2)
    local PIPPA = Dealt(Guid2(26), "Pippa", "Lark", "say", 1, "yell", 2)
    local TOBIN = Dealt(Guid2(27), "Tobin", "Hale", "say", 1, "trade", 4, "say", 6)
    Check(ns.Rows.Get("say").chat == true and ns.Rows.Get("say").proximity == true,
        "the test's bystander kind (say) is not `chat` and `proximity`")

    -- One whole name, a diary entry and a different run mate.
    local ROWAN = Entry(Guid2(30), "Rowan", "Thistle", { "friend" })
    RunOf(ULDAMAN, "Uldaman", 70, me, M(Guid2(31), "Rowan", "Thistle"))

    ns.Touch()

    -- The fixtures are what the sections below take them for.
    Check(not ns.Diary.IsDiary(WILMOT) and not ns.Diary.IsDiary(SORREL), "the test's strangers are in the diary")
    Eq(rawget(ns.db.characters, WILMOT), nil, "the test's run mate has a character record")
    Eq(ns.Instances.Shared(WILMOT).total, 7, "the test's runs with Wilmot")
    Eq(ns.Instances.Shared(SORREL).total, 0, "the test's Sorrel has a run")
    Eq(ns.Interactions.Dealings(SORREL).total, 1, "the test's dealings with Sorrel")
    Eq(#ns.Interactions.Dealings(HESPER).kinds, 2, "the test's kinds of dealing with Hesper")
    Eq(#ns.Interactions.Dealings(IONE).kinds, 3, "the test's kinds of dealing with Ione")
    Eq(ns.Interactions.Dealings(IONE).total, 4, "the test's dealings with Ione")
    Eq(ns.Interactions.Dealings(LORCAN).total, 2, "the test's dealings with Lorcan")
    Eq(ns.Interactions.Dealings(NESSA).total, 0, "the test's Nessa has a dealing")
    Eq((ns.Names.Find("Nessa Brook", true)), nil, "the test's Nessa, with a hidden row alone, is found wide")
    Eq(ns.Interactions.Dealings(PIPPA).total, 0, "the test's Pippa has a dealing")
    Eq((ns.Names.Find("Pippa Lark", true)), nil, "the test's Pippa, a bystander, is found wide")
    Eq(ns.Interactions.Dealings(TOBIN).total, 1, "the test's dealings with Tobin")
    Eq((ns.Names.Find("Tobin Hale", true)), TOBIN, "the test's Tobin is not found wide")
    Eq((ns.Names.Find("Wilmot Crane", true)), WILMOT, "the test's Wilmot is not found wide")
    Eq((ns.Names.Find("Wilmot Crane")), nil, "the test's Wilmot is found as stage 1 asks")

    local S_WILMOT = List(101, "Wilmot Crane", nil, { 701 })
    local S_WILMOT_GNOMER = List(102, "Wilmot Crane", nil, { 702 })
    local S_SORREL = List(103, "Sorrel Finch", nil, { 701 })
    local S_GARTH = List(104, "Garth Rook", nil, { 701 })
    local S_HESPER = List(105, "Hesper Vale", nil, { 701 })
    local S_IONE = List(106, "Ione Sedge", nil, { 701 })
    local S_LORCAN = List(107, "Lorcan Pye", nil, { 701 })
    local S_NESSA = List(108, "Nessa Brook", nil, { 701 })
    local S_NESSA_MEMBER = List(109, "Alder Voss", { "Nessa Brook", "Pippa Lark" }, { 701 })
    local S_PIPPA = List(125, "Pippa Lark", nil, { 701 })
    local S_PIPPA_WITH_FRIEND = List(126, "Tamsin Reed", { "Pippa Lark", "Nessa Brook" }, { 900 })
    local S_TOBIN = List(127, "Tobin Hale", nil, { 701 })
    local S_TAMSIN = List(110, "Tamsin Reed", nil, { 900 })
    local S_TAMSIN_AND_MATE = List(111, "Tamsin Reed", { "Stranger Passing", "Wilmot Crane" }, { 900 })
    local S_TWO_MATES = List(112, "Wilmot Crane", { "Sibyl Marsh", "Stranger Passing" }, { 701 })
    local S_UNKNOWN_BOTH = List(113, "Alder Voss", { "Wilmot Crane", "Tamsin Reed" }, { 701 })
    local S_UNKNOWN_MATES = List(114, "Alder Voss", { "Wilmot Crane", "Sibyl Marsh" }, { 701 })
    local S_MATE_AND_FRIEND = List(115, "Wilmot Crane", { "Stranger Passing", "Tamsin Reed" }, { 701 })
    local S_MATE_AND_FOE = List(116, "Wilmot Crane", { "Odric Vane" }, { 701 })
    local S_BIG = List(117, "Wilmot Crane", { "Sibyl Marsh", "Sorrel Finch", "Tamsin Reed", "Garth Rook", "Odric Vane",
        "Stranger Passing" }, { 701 })
    local S_DIARY_THREE = List(118, "Tamsin Reed", { "Odric Vane", "Breda Quill" }, { 900 })
    local S_OWN_LEADS = List(119, "Ulverston Nye", nil, { 701 })
    local S_OWN_MEMBER = List(120, "Alder Voss", { "Ulverston Nye", "Yarrow Pike" }, { 701 })
    local S_OWN_WITH_FRIEND = List(121, "Tamsin Reed", { "Ulverston Nye", "Yarrow Pike" }, { 900 })
    local S_MATE_HAS_SELF = List(122, "Wilmot Crane", nil, { 701 }, { hasSelf = true })
    local S_ROWAN = List(123, "Rowan Thistle", nil, { 701 })
    local S_NOBODY = List(124, "Alder Voss", { "Stranger Passing" }, { 701 })

    -- What the words were given for a listing and what they answered, as
    -- the slip's own first laying of it has them (a new search each time,
    -- so they are said again).
    local realRow, given = Words.Row, nil
    Words.Row = function(listing, tall, ...)
        local out = realRow(listing, tall, ...)
        given = { listing = listing, tall = tall, out = out }
        return out
    end
    local probe = NewRow(72)
    local function Said(id, what)
        given = nil
        NewSearch()
        Update(probe, id)
        Check(given ~= nil and type(given.out) == "table" and type(given.out.whats) == "table",
            what .. ": the words were not asked for" .. Kept())
        return given.out, given.listing
    end
    -- Every form of the line under the hand, in one string, lower case.
    local function Forms(out) return Lower(table.concat(out.whats, " | ")) end
    -- The strip says one of the forms the words gave.
    local function OneOf(under, out, what)
        local found = false
        for _, form in ipairs(out.whats) do found = found or Plain(form) == under end
        Check(found, what .. ": the line under the hand is none of the words' forms ('" .. under .. "')")
    end
    -- The hand's ink, as the strip was given it and as it is written.
    local function PlainInk(strip, what)
        Check(strip.note ~= nil and strip.note.strong ~= true, what .. ": the note was laid `strong`")
        Check(IsInk(INK, strip.name:GetTextColor()), what .. ": the hand is not in the plainer ink")
    end
    local function StrongInk(strip, what)
        Check(IsInk(STRONG, strip.name:GetTextColor()), what .. ": the hand is not in the strong ink")
    end

    NewSearch()
    local row, tip = NewRow(72), NewHover()
    local rowWas, tipWas = Snapshot(row), Snapshot(tip)
    local hand, under, strip, out, listing

    ----------------------------------------------------------------------
    Section("stage 2: a run mate who is not in the diary")

    Update(row, S_WILMOT)
    strip = Laid(row, "a run mate leading a listing")
    Eq(GF.lastError, nil, "an error was swallowed laying a run mate's strip")
    PlainInk(strip, "a run mate")
    hand, under = Says(strip)
    Check(not tostring(strip.name:GetText()):find("|c", 1, true), "a stranger's hand carries a tag's ink ('" .. hand .. "')")
    Check(not Has(hand, FRIEND) and not Has(hand, FOE), "a stranger's hand carries a tag ('" .. hand .. "')")
    Check(hand ~= "", "a run mate's hand says nothing")
    Unwarned(row, "a run mate")
    -- The runs line as a diary entry's: the listing's dungeon and its 3,
    -- though Gnomeregan was run 4 times.
    Check(Has(under, "Uldaman") and Has(under, "3"), "the listing's dungeon and its runs ('" .. under .. "')")
    if Has(under, "Gnomeregan") then
        Check(under:find("Uldaman", 1, true) < under:find("Gnomeregan", 1, true),
            "a more-run dungeon comes before the listing's ('" .. under .. "')")
    end
    Update(row, S_WILMOT_GNOMER)
    hand, under = Says(Laid(row, "a run mate listed for Gnomeregan"))
    Check(Has(under, "Gnomeregan") and Has(under, "4"), "listed for Gnomeregan ('" .. under .. "')")

    -- Where it lies is where a diary entry's does.
    Update(row, S_WILMOT)
    local box = Laid(row, "a run mate, its place").box
    Check(math.abs(box[1] + box[3] - 264) < 0.01 and math.abs(box[2] + box[4] - 68) < 0.01,
        "a stranger's strip does not lie where a diary entry's does")

    -- The short row: the hand only, the shortest fact (their 7 runs).
    local short = NewRow(52)
    Update(short, S_WILMOT)
    strip = Laid(short, "a run mate on the short row")
    hand, under = Says(strip)
    Eq(under, "", "the short row's strip has a line under the hand")
    Check(Has(hand, "7"), "the short row does not say the runs together ('" .. hand .. "')")
    PlainInk(strip, "a run mate on the short row")

    -- What the words were handed: a stranger, with runs, and say `plain`.
    out, listing = Said(S_WILMOT, "a run mate")
    Check(listing.leader ~= nil and listing.leader.stranger == true, "the words' leader is not marked a stranger")
    Eq(listing.leader.guid, WILMOT, "the words' leader")
    Eq(out.plain, true, "the words do not say the hand is a stranger's (`plain`)")
    Eq(out.warning, nil, "the words warn of a stranger")

    ----------------------------------------------------------------------
    Section("stage 2: a dealing spelled out by its kind")

    -- One kind with a `reason`, once: its own words.
    out = Said(S_GARTH, "killed by them once")
    Update(row, S_GARTH)
    strip = Laid(row, "someone who killed you")
    PlainInk(strip, "someone dealt with")
    Unwarned(row, "someone dealt with")
    hand, under = Says(strip)
    Check(Has(Lower(under), Lower(KILLED_YOU)), "the kind's own words are not on the strip ('" .. under .. "')")
    OneOf(under, out, "killed by them once")
    Check(#out.whats >= 2, "one kind of dealing has no shorter form")
    Check(Has(out.whats[#out.whats], "1"), "the shortest form is not the count, 1 ('" .. out.whats[#out.whats] .. "')")
    Check(not Has(Lower(out.whats[#out.whats]), Lower(KILLED_YOU)), "the count form spells the kind out")

    -- One kind with a `dealt` mark and no `reason` (a trade): spelled out
    -- too, by the words' own for the mark. Not the count.
    out, listing = Said(S_SORREL, "traded once")
    Eq(listing.leader.dealings.kinds[1].type, "trade", "the words' kind of dealing")
    Update(row, S_SORREL)
    hand, under = Says(Laid(row, "someone traded with"))
    OneOf(under, out, "traded once")
    Check(#out.whats >= 2, "a trade has no spelled-out form beside the count")
    Check(under ~= Plain(out.whats[#out.whats]), "a trade is counted where there is room to spell it out ('" .. under .. "')")
    Check(not Has(out.whats[1], "1 "), "a trade's longest form is the count ('" .. out.whats[1] .. "')")

    -- Two kinds, both with words: both in the longest form.
    out = Said(S_HESPER, "two kinds of dealing")
    Check(Has(Lower(out.whats[1]), Lower(KILLED_YOU)) and Has(Lower(out.whats[1]), Lower(DUELLED)),
        "two kinds with words are not both spelled out ('" .. out.whats[1] .. "')")
    Check(Lower(out.whats[1]):find(Lower(KILLED_YOU), 1, true) < Lower(out.whats[1]):find(Lower(DUELLED), 1, true),
        "the more recent kind does not come first ('" .. out.whats[1] .. "')")
    Check(Has(out.whats[#out.whats], "2"), "two dealings: the shortest form is not the count, 2")
    Update(row, S_HESPER)
    hand, under = Says(Laid(row, "two kinds of dealing"))
    OneOf(under, out, "two kinds of dealing")

    -- Three kinds: the count, in every form. Four rows.
    out = Said(S_IONE, "three kinds of dealing")
    for i, form in ipairs(out.whats) do
        Check(Has(form, "4"), "three kinds: form " .. i .. " does not count the 4 dealings ('" .. form .. "')")
    end
    Update(row, S_IONE)
    hand, under = Says(Laid(row, "three kinds of dealing"))
    Check(Has(under, "4"), "three kinds: the strip does not count the 4 dealings ('" .. under .. "')")
    OneOf(under, out, "three kinds of dealing")

    -- A kind without words (neither `reason` nor `dealt`): the count.
    out = Said(S_LORCAN, "a kind without words")
    for i, form in ipairs(out.whats) do
        Check(Has(form, "2"), "a kind without words: form " .. i .. " does not count the 2 dealings ('" .. form .. "')")
        Check(not Has(form, WORDLESS), "a kind without words: its type is written out ('" .. form .. "')")
    end
    Update(row, S_LORCAN)
    hand, under = Says(Laid(row, "a kind without words"))
    Check(Has(under, "2"), "a kind without words: the strip does not count the 2 dealings ('" .. under .. "')")
    Eq(GF.lastError, nil, "an error was swallowed laying a dealing: " .. tostring(GF.lastError))

    ----------------------------------------------------------------------
    Section("stage 2: no dealing, no strip")

    -- (That someone is found wide and then has neither a run nor a dealing
    -- cannot be made from saved rows any more: the wide lookup and the
    -- dealings share one rule. "stage 2: break it" has it with Dealings
    -- answering nothing.)
    NewSearch()
    -- Only a row the timeline hides.
    Update(row, S_NESSA)
    Bare(row, "someone with a hidden row alone")
    -- Only talk heard in earshot: a bystander, not someone dealt with.
    Update(row, S_PIPPA)
    Bare(row, "someone who only said something in earshot")
    Eq(GF.lastError, nil, "someone with no dealing raised inside the hook")
    -- ... and neither is counted as a member.
    Update(row, S_NESSA_MEMBER)
    Bare(row, "members with no dealing under an unknown leader")
    out, listing = Said(S_PIPPA_WITH_FRIEND, "members with no dealing beside a friend")
    Eq(#listing.people, 1, "members with no dealing are counted among the known")
    Hover(tip, S_PIPPA)
    Check(GF.Leaf() == nil or not GF.Leaf():IsShown(), "a leaf for a bystander")

    -- Talk in earshot beside a trade: the trade is the one dealing, and
    -- the talk is not counted with it.
    out, listing = Said(S_TOBIN, "a trade and talk in earshot")
    Eq(listing.leader.dealings.total, 1, "talk in earshot is handed to the words as a dealing")
    Check(Has(out.whats[#out.whats], "1"), "the count is not the one trade ('" .. out.whats[#out.whats] .. "')")
    for i, form in ipairs(out.whats) do
        Check(not Has(form, "3"), "talk in earshot is counted, form " .. i .. " ('" .. form .. "')")
    end
    Update(row, S_TOBIN)
    PlainInk(Laid(row, "a trade and talk in earshot"), "a trade and talk in earshot")

    ----------------------------------------------------------------------
    Section("stage 2: the user's own characters")

    -- Their names are on every run: never a strip for them, leading a
    -- listing or as members of one, on this character or another.
    Update(row, S_OWN_LEADS)
    Bare(row, "the user's own name leading a listing")
    Update(row, S_OWN_MEMBER)
    Bare(row, "the user's own characters among the members")
    Update(row, S_MATE_HAS_SELF)
    Bare(row, "the user's own listing, led by a run mate (hasSelf)")
    out, listing = Said(S_OWN_WITH_FRIEND, "the user's own characters beside a friend")
    Eq(#listing.people, 1, "the user's own characters are counted among the known")
    for i, form in ipairs(out.whats) do
        Check(not Has(form, "2"), "the user's own characters are counted on the strip ('" .. form .. "')")
    end

    ----------------------------------------------------------------------
    Section("stage 2: mixed listings, the count counts both")

    -- A diary entry leads, a run mate among the members: the strip is the
    -- diary entry's, strong, and its longest line counts one more known.
    out, listing = Said(S_TAMSIN_AND_MATE, "a friend leading, a run mate with them")
    Eq(#listing.people, 2, "a friend and a run mate: the known")
    Eq(listing.people[1].guid, TAMSIN, "the diary entry is not first of the known")
    Eq(listing.people[2].guid, WILMOT, "the run mate is not second of the known")
    Eq(out.plain ~= true, true, "a diary entry's hand is called a stranger's")
    Check(Has(out.whats[1], "1"), "the run mate is not counted after the leader's line ('" .. out.whats[1] .. "')")
    Update(row, S_TAMSIN_AND_MATE)
    strip = Laid(row, "a friend leading, a run mate with them")
    StrongInk(strip, "a friend leading")
    Check(Has(Hand(strip), FRIEND), "the diary entry's tag is not in the hand")
    -- The same friend alone: no such count.
    out = Said(S_TAMSIN, "the friend alone")
    Check(not Has(out.whats[1], "1"), "the test's count of one more is in the friend's own line ('" .. out.whats[1] .. "')")

    -- A run mate leads, another run mate with them, nobody of the diary:
    -- the leader's strip, plain, and one more known.
    out, listing = Said(S_TWO_MATES, "two run mates")
    Eq(out.plain, true, "two run mates: the hand is not a stranger's")
    Eq(#listing.people, 2, "two run mates: the known")
    Eq(listing.people[1].guid, WILMOT, "the leader is not first among strangers")
    Check(Has(out.whats[1], "1"), "the second run mate is not counted ('" .. out.whats[1] .. "')")
    Update(row, S_TWO_MATES)
    strip = Laid(row, "two run mates")
    PlainInk(strip, "two run mates")
    Check(Has(select(2, Says(strip)), "Uldaman"), "two run mates: the leader's runs are not said")

    -- An unknown leader; a run mate and a diary entry among the members:
    -- the count, both counted, in strong ink.
    Update(row, S_UNKNOWN_BOTH)
    strip = Laid(row, "an unknown leader, a run mate and a friend")
    Check(Has(Hand(strip), "2"), "a run mate and a diary entry are not both counted ('" .. Hand(strip) .. "')")
    StrongInk(strip, "the count")
    Unwarned(row, "the count of a run mate and a friend")
    -- ... and two run mates alone.
    Update(row, S_UNKNOWN_MATES)
    strip = Laid(row, "an unknown leader, two run mates")
    Check(Has(Hand(strip), "2"), "two run mates are not counted ('" .. Hand(strip) .. "')")
    Unwarned(row, "the count of two run mates")

    ----------------------------------------------------------------------
    -- NOT YET CONFIRMED BY THE USER (the UI engineer's reading, proposal
    -- "Who the strip speaks for", third row). To flip it, change this
    -- section alone.
    Section("stage 2: a stranger leads, a diary entry among the members (the UI engineer's reading)")

    -- The diary's people come first and the strip cannot name a member:
    -- it does not speak for the stranger but counts, the leader included,
    -- in strong ink.
    out = Said(S_MATE_AND_FRIEND, "a run mate leading a friend")
    Eq(out.plain ~= true, true, "a run mate leading a friend: the hand is a stranger's")
    Update(row, S_MATE_AND_FRIEND)
    strip = Laid(row, "a run mate leading a friend")
    hand, under = Says(strip)
    Check(Has(hand, "2"), "the count does not include the leader ('" .. hand .. "')")
    Check(not Has(under, "Uldaman"), "the strip speaks for the stranger's runs ('" .. under .. "')")
    StrongInk(strip, "a run mate leading a friend")
    Unwarned(row, "a run mate leading a friend")
    -- That member a foe: the red rule, and its words under the count.
    Update(row, S_MATE_AND_FOE)
    Warned(row, "a run mate leading a foe")
    strip = Laid(row, "a run mate leading a foe")
    hand, under = Says(strip)
    Check(Has(hand, "2"), "a run mate leading a foe: the count ('" .. hand .. "')")
    Check(under ~= "", "never colour alone: no words for the foe among them")
    StrongInk(strip, "a run mate leading a foe")
    -- The row handed back to the stranger alone: plain again, no rule.
    Update(row, S_WILMOT)
    PlainInk(Laid(row, "the run mate alone, after a foe's group"), "the run mate alone, after a foe's group")
    Unwarned(row, "the run mate alone, after a foe's group")

    ----------------------------------------------------------------------
    Section("stage 2: the hover, diary entries before strangers")

    do
        local realPerson, asked, plains = Words.Person, {}, {}
        Words.Person = function(person, ...)
            local said = realPerson(person, ...)
            asked[#asked + 1] = type(person) == "table" and person.name or "?"
            plains[#plains + 1] = type(said) == "table" and said.plain == true
            return said
        end
        -- A name as written on the leaf: its ink, and the line it is on.
        local function NameInk(name)
            local leaf = GF.Leaf()
            for _, w in ipairs(mock.frames) do
                if w.frameType == "FontString" and w:IsShown() and Under(w, leaf) and Plain(w:GetText()) == name then
                    local r, g, b = w:GetTextColor()
                    return r, g, b, w
                end
            end
        end
        local ALL = { "Wilmot Crane", "Sibyl Marsh", "Sorrel Finch", "Tamsin Reed", "Garth Rook", "Odric Vane",
            "Breda Quill" }

        -- Seven listed, six known: two of the diary deep in the listing,
        -- a stranger leading. The diary's two first, then the strangers,
        -- the leader first of them; five in all.
        NewSearch()
        asked, plains = {}, {}
        Hover(tip, S_BIG, "a mixed group's hover")
        Check(GF.Leaf() ~= nil and GF.Leaf():IsShown(), "no leaf for a mixed group" .. Kept())
        Eq(GF.lastError, nil, "an error was swallowed writing a mixed leaf")
        Eq(table.concat(asked, ", "), "Tamsin Reed, Odric Vane, Wilmot Crane, Sibyl Marsh, Sorrel Finch",
            "who is on the leaf, in its order")
        Eq(plains[1] or plains[2], false, "a diary entry is worded as a stranger")
        Check(plains[3] and plains[4] and plains[5], "a stranger is not worded `plain`")
        local found, n = NamesOn(GF.Leaf(), ALL)
        Eq(n, 5, "names on a mixed leaf of six known")
        Check(not found["Garth Rook"], "the sixth known is named on the leaf")
        Check(IsInk(STRONG, NameInk("Tamsin Reed")), "a diary entry's name on the leaf is not in strong ink")
        Check(IsInk(STRONG, NameInk("Odric Vane")), "the second diary entry's name is not in strong ink")
        Check(IsInk(INK, NameInk("Wilmot Crane")), "a stranger's name on the leaf is not in the plainer ink")
        Check(IsInk(INK, NameInk("Sibyl Marsh")), "the second stranger's name is not in the plainer ink")
        local _, _, _, third = NameInk("Wilmot Crane")
        Check(not MouseOn(GF.Leaf()), "the mixed leaf takes the mouse")
        Eq(Landable(GF.Leaf()), 0, "something on the mixed leaf can be landed on")

        -- Three of the diary next: the line that was a stranger's is a
        -- diary entry's now, in strong ink again.
        asked = {}
        Hover(tip, S_DIARY_THREE, "three diary entries' hover")
        Eq(table.concat(asked, ", "), "Tamsin Reed, Odric Vane, Breda Quill", "three diary entries on the leaf")
        local r, g, b, line = NameInk("Breda Quill")
        Check(IsInk(STRONG, r, g, b), "a diary entry on a line a stranger had is not in strong ink")
        Eq(line, third, "the test's third line was not reused (its ink check proves less)")

        -- ... and a stranger alone on the first line, plain.
        asked = {}
        Hover(tip, S_WILMOT, "a run mate's solo hover")
        Check(GF.Leaf():IsShown(), "no leaf for a run mate's solo listing")
        Eq(table.concat(asked, ", "), "Wilmot Crane", "a run mate alone on the leaf")
        Check(IsInk(INK, NameInk("Wilmot Crane")), "a stranger on a line a diary entry had is not in the plainer ink")
        local dungeon = false
        for _, text in ipairs(Written(GF.Leaf())) do dungeon = dungeon or Has(text, "Uldaman") end
        Check(dungeon, "the leaf does not name the listing's dungeon for a run mate")

        -- Someone dealt with: their kind's words on the leaf.
        Hover(tip, S_GARTH, "the hover of someone dealt with")
        Check(GF.Leaf():IsShown(), "no leaf for someone dealt with")
        local spelled = false
        for _, text in ipairs(Written(GF.Leaf())) do spelled = spelled or Has(Lower(text), Lower(KILLED_YOU)) end
        Check(spelled, "the leaf does not spell the dealing out")

        -- Nobody known: gone.
        Hover(tip, S_NOBODY, "strangers the diary knows nothing of")
        Check(not GF.Leaf():IsShown(), "a leaf for people the diary knows nothing of")
        Hover(tip, S_MATE_HAS_SELF, "the user's own listing")
        Check(not GF.Leaf():IsShown(), "a leaf for the user's own listing")

        Words.Person = realPerson
    end

    ----------------------------------------------------------------------
    Section("stage 2: stage 1's guarantees, with a stranger on the row")

    do
        -- A name not loaded, then there; secret, then plain.
        local L_LATE = List(130, "Wilmot Crane", nil, { 701 })
        client.listings[L_LATE].leaderName = nil
        local late = NewRow(72)
        Update(late, L_LATE)
        Bare(late, "a run mate's name not loaded")
        client.listings[L_LATE].leaderName = mock.secret("Wilmot Crane")
        GF.lastError = nil
        Update(late, L_LATE, "a run mate's secret name")
        Bare(late, "a run mate's secret name")
        Eq(GF.lastError, nil, "a secret name raised inside the hook: " .. tostring(GF.lastError))
        client.listings[L_LATE].leaderName = "Wilmot Crane"
        Update(late, L_LATE)
        PlainInk(Laid(late, "the run mate's name loaded by the next update"), "the run mate's name loaded")

        -- A recycled row: stranger, diary entry, stranger, nobody.
        local reused = NewRow(72)
        Update(reused, S_WILMOT)
        PlainInk(Laid(reused, "a run mate first"), "a run mate first")
        Update(reused, S_TAMSIN)
        strip = Laid(reused, "a friend on the run mate's row")
        StrongInk(strip, "a friend on the run mate's row")
        Check(Has(Hand(strip), FRIEND), "the row kept the stranger's hand")
        Update(reused, S_GARTH)
        strip = Laid(reused, "someone dealt with on the friend's row")
        PlainInk(strip, "someone dealt with on the friend's row")
        Check(not Has(Hand(strip), FRIEND), "the row kept the friend's tag for a stranger")
        Check(not Has(select(2, Says(strip)), "Gnomeregan"), "the row kept the friend's runs for a stranger")
        Update(reused, S_NOBODY)
        Bare(reused, "the stranger's row reused for nobody known")

        -- No mouse.
        Update(reused, S_WILMOT)
        strip = Laid(reused, "a stranger's strip to click through")
        Check(not MouseOn(GF.Holder(reused)), "a stranger's holder takes the mouse")
        Check(not strip.link:IsShown() and not MouseOn(strip.link), "a stranger's strip has its button")
        Eq(Landable(GF.Holder(reused)), 0, "something on a stranger's strip can be landed on")

        -- Delisted: at half.
        client.listings[S_WILMOT].isDelisted = true
        Update(reused, S_WILMOT)
        Eq(GF.Holder(reused):GetAlpha(), 0.5, "a stranger's delisted listing is not at half")
        client.listings[S_WILMOT].isDelisted = false
        Update(reused, S_WILMOT)
        Eq(GF.Holder(reused):GetAlpha(), 1, "a stranger's listing, listed again")
    end

    ----------------------------------------------------------------------
    Section("stage 2: one result changed, the room is measured again")

    do
        local CHANGED = "LFG_LIST_SEARCH_RESULT_UPDATED"
        -- Where the row's words end, px along it; the strip may begin
        -- 6 px after (proposal: STRIP.clear).
        local function Words_end_at(r, px) r.ActivityName.right = r.left + px end

        -- Our handler runs before Blizzard's refill: it judges the row
        -- with Blizzard's old words still on it. When Blizzard then fills
        -- the row with longer words, the hook must measure the room again
        -- and not take the row for unchanged.
        local L_MOVES = List(140, "Wilmot Crane", nil, { 701 })
        local moves = NewRow(72)
        client.visible = { moves }
        NewSearch()
        Update(moves, L_MOVES)
        local before = Laid(moves, "before the result changed").box
        Check(before[1] < 126, "the test's strip is not wide enough to be in the way of longer words (x " .. before[1] .. ")")
        mock.fire(CHANGED, L_MOVES)
        Laid(moves, "after the event, before Blizzard's refill")
        Words_end_at(moves, 120)
        Update(moves, L_MOVES, "Blizzard's refill with longer words")
        local after = Laid(moves, "after Blizzard's refill with longer words").box
        Check(after[1] >= 126 - 0.01,
            "the strip lies over Blizzard's new words: it begins at x " .. after[1] .. ", the words end at 120")
        Check(math.abs(after[1] + after[3] - 264) < 0.01, "the strip's right end moved")
        Eq(GF.lastError, nil, "the changed result raised inside the addon: " .. tostring(GF.lastError))
        -- ... and back: shorter words, the wider strip again.
        mock.fire(CHANGED, L_MOVES)
        Words_end_at(moves, 50)
        Update(moves, L_MOVES)
        Check(Laid(moves, "shorter words again").box[1] < 126, "the strip did not take the room that came back")

        -- The leader's name not loaded at the event, there at Blizzard's
        -- next update, the row's words longer by then: laid in the new
        -- room.
        client.listings[L_MOVES].leaderName = nil
        mock.fire(CHANGED, L_MOVES)
        Bare(moves, "the leader's name gone at the event")
        client.listings[L_MOVES].leaderName = "Wilmot Crane"
        Words_end_at(moves, 120)
        Update(moves, L_MOVES)
        after = Laid(moves, "the name arrived with Blizzard's next update").box
        Check(after[1] >= 126 - 0.01, "the late name's strip lies over Blizzard's words (x " .. after[1] .. ")")
        PlainInk(Laid(moves, "the late name's strip"), "the late name's strip")

        -- The same with Blizzard's refill first and our handler after: the
        -- handler itself measures.
        Words_end_at(moves, 50)
        mock.fire(CHANGED, L_MOVES)
        Update(moves, L_MOVES)
        Check(Laid(moves, "wide again").box[1] < 126, "the test's row is not wide again")
        Words_end_at(moves, 120)
        Update(moves, L_MOVES, "Blizzard's refill before our handler")
        mock.fire(CHANGED, L_MOVES)
        Check(Laid(moves, "our handler after Blizzard's refill").box[1] >= 126 - 0.01,
            "our handler after Blizzard's refill left the strip over the new words")
        client.visible = {}
    end

    ----------------------------------------------------------------------
    Section("stage 2: nobody is unpacked, and each is asked once per search")

    do
        local People, Diary, Characters, Instances, Interactions = ns.People, ns.Diary, ns.Characters, ns.Instances,
            ns.Interactions
        local real = { Stats = People.Stats, DiaryGet = Diary.Get, Get = Characters.Get, Name = Characters.Name,
            Shared = Instances.Shared, Dealings = Interactions.Dealings }
        local asked = { Stats = {}, DiaryGet = {}, Get = {}, Name = {}, Shared = {}, Dealings = {} }
        local function Counting(key)
            return function(guid, ...)
                if type(guid) == "string" then asked[key][guid] = (asked[key][guid] or 0) + 1 end
                return real[key](guid, ...)
            end
        end
        People.Stats, Diary.Get = Counting("Stats"), Counting("DiaryGet")
        Characters.Get, Characters.Name = Counting("Get"), Counting("Name")
        Instances.Shared, Interactions.Dealings = Counting("Shared"), Counting("Dealings")

        NewSearch()
        local a, b = NewRow(72), NewRow(72)
        Update(a, S_WILMOT)
        Laid(a, "a run mate, counted")
        -- Seen by the wrappers at all.
        Eq(asked.Shared[WILMOT], 1, "Instances.Shared calls for a run mate at the first update")
        Eq(asked.Dealings[WILMOT], 1, "Interactions.Dealings calls for a run mate at the first update")
        -- Known only from a run: never asked for as a diary entry's
        -- stats or by their record, which could unpack a packed stranger.
        -- (Diary.Get is not held against them: Diary.IsDiary, which the
        -- dossier names for telling the two apart, reads db.diary through
        -- it and opens nobody. It is counted for the next check only.)
        Update(a, S_TWO_MATES)
        Update(b, S_UNKNOWN_BOTH)
        Hover(tip, S_BIG)
        Hover(tip, S_WILMOT)
        Laid(b, "a run mate counted beside a friend")
        for _, guid in ipairs({ WILMOT, SIBYL }) do
            Eq(asked.Stats[guid], nil, "People.Stats was asked for a run mate")
            Eq(asked.Get[guid], nil, "Characters.Get was asked for a run mate")
            Eq(asked.Name[guid], nil, "Characters.Name was asked for a run mate")
            Eq(rawget(ns.db.characters, guid), nil, "a run mate got a character record")
        end
        Eq(asked.Stats[TAMSIN], 1, "the test's counter does not see a diary entry's People.Stats")
        -- Nothing was written for them either: no record, no buffer rows.
        Eq(ns.db.interactions[WILMOT], nil, "a run mate got a list in the buffer")
        Eq(ns.db.diary[WILMOT], nil, "a run mate got into the diary")

        -- Once per search, on every row and the hover.
        Update(a, S_WILMOT)
        Update(b, S_WILMOT_GNOMER)
        Update(a, S_GARTH)
        Update(b, S_GARTH)
        Hover(tip, S_GARTH)
        Eq(asked.Shared[WILMOT], 1, "Instances.Shared was asked again for a run mate within one search")
        Eq(asked.Dealings[WILMOT], 1, "Interactions.Dealings was asked again for a run mate within one search")
        Eq(asked.Shared[GARTH], 1, "Instances.Shared calls for someone dealt with")
        Eq(asked.Dealings[GARTH], 1, "Interactions.Dealings was asked again for someone dealt with")
        Eq(asked.Stats[GARTH], nil, "People.Stats was asked for someone dealt with")

        -- The next search: anew.
        mock.fire(SEARCH)
        Update(a, S_WILMOT)
        Laid(a, "a run mate after the next search")
        Eq(asked.Shared[WILMOT], 2, "a new search did not read a run mate's runs anew")
        Eq(asked.Dealings[WILMOT], 2, "a new search did not read a run mate's dealings anew")

        People.Stats, Diary.Get = real.Stats, real.DiaryGet
        Characters.Get, Characters.Name = real.Get, real.Name
        Instances.Shared, Interactions.Dealings = real.Shared, real.Dealings
    end

    ----------------------------------------------------------------------
    Section("stage 2: the second switch")

    do
        local Names = ns.Names
        local realFind, wideOf = Names.Find, {}
        Names.Find = function(name, wide, ...)
            if type(name) == "string" then wideOf[name] = wide end
            return realFind(name, wide, ...)
        end

        -- On (the default): names are asked wide.
        NewSearch()
        local mate, friend, dealt = NewRow(72), NewRow(72), NewRow(72)
        Update(mate, S_WILMOT)
        Update(friend, S_TAMSIN)
        Update(dealt, S_GARTH)
        Laid(mate, "a run mate, the switch on")
        Laid(friend, "a friend, the switch on")
        Laid(dealt, "someone dealt with, the switch on")
        Eq(wideOf["Wilmot Crane"], true, "the switch on: a name is not asked wide")
        Eq(wideOf["Tamsin Reed"], true, "the switch on: a diary entry's name is not asked wide")
        Hover(tip, S_WILMOT)
        Check(GF.Leaf():IsShown(), "no leaf for a run mate before the switch is off")

        -- Off with the rows showing: the strangers' strips go at once, the
        -- diary entry's stays.
        wideOf = {}
        ns.SetSetting("groupFinderStrangers", false)
        Bare(mate, "a run mate, the switch off")
        Bare(dealt, "someone dealt with, the switch off")
        strip = Laid(friend, "a friend, the switch off")
        Check(Has(Hand(strip), FRIEND), "the switch off: the diary entry's strip is not theirs")
        StrongInk(strip, "a friend, the switch off")
        Check(wideOf["Tamsin Reed"] ~= true, "the switch off: a name is still asked wide")
        Check(wideOf["Wilmot Crane"] ~= true, "the switch off: a stranger's name is still asked wide")

        -- Off is stage 1: no strip at an update, no leaf, not counted.
        Update(mate, S_WILMOT, "a run mate's row, the switch off")
        Bare(mate, "a run mate's row updated, the switch off")
        Update(dealt, S_SORREL, "a dealt-with person's row, the switch off")
        Bare(dealt, "a dealt-with person's row updated, the switch off")
        Hover(tip, S_WILMOT, "a run mate's hover, the switch off")
        Check(not GF.Leaf():IsShown(), "a leaf for a run mate, the switch off")
        Update(dealt, S_UNKNOWN_MATES)
        Bare(dealt, "an unknown leader's run mates, the switch off")
        Update(dealt, S_UNKNOWN_BOTH)
        Check(Has(Hand(Laid(dealt, "a run mate and a friend, the switch off")), "1"),
            "the switch off: a run mate is counted beside the friend")
        Update(dealt, S_MATE_AND_FRIEND)
        Check(Has(Hand(Laid(dealt, "a run mate leading a friend, the switch off")), "1"),
            "the switch off: a stranger leader is counted with the friend")
        local _, off = Said(S_TAMSIN_AND_MATE, "a friend and a run mate, the switch off")
        Eq(#off.members, 0, "the switch off: a run mate is a known member")
        Eq(GF.lastError, nil, "the switch off raised inside the hook: " .. tostring(GF.lastError))

        -- A whole name a diary entry and a different run mate share: off,
        -- the diary entry's strip.
        local shared = NewRow(72)
        Update(shared, S_ROWAN)
        strip = Laid(shared, "a name shared with a run mate, the switch off")
        Check(Has(Hand(strip), FRIEND), "the switch off: the shared name's strip is not the diary entry's")

        -- On again with the rows showing: the strangers' strips at once.
        Update(dealt, S_GARTH)
        Bare(dealt, "someone dealt with, before the switch is on again")
        wideOf = {}
        ns.SetSetting("groupFinderStrangers", true)
        PlainInk(Laid(mate, "a run mate, the switch on again"), "a run mate, the switch on again")
        PlainInk(Laid(dealt, "someone dealt with, the switch on again"), "someone dealt with, the switch on again")
        Check(Has(Hand(Laid(friend, "a friend, the switch on again")), FRIEND), "the friend's strip after the switch")
        Eq(wideOf["Wilmot Crane"], true, "the switch on again: a name is not asked wide")
        -- ... and the shared name says nothing: never a guess.
        Bare(shared, "a name a diary entry and a run mate share, the switch on")
        Update(shared, S_ROWAN)
        Bare(shared, "a name a diary entry and a run mate share, the switch on, updated")
        Hover(tip, S_ROWAN)
        Check(not GF.Leaf():IsShown(), "a leaf for a name two people share")
        Eq(GF.lastError, nil, "a shared name raised inside the hook: " .. tostring(GF.lastError))

        -- The first switch off: the second on lays nothing.
        ns.SetSetting("groupFinder", false)
        Bare(mate, "the first switch off")
        ns.SetSetting("groupFinderStrangers", false)
        ns.SetSetting("groupFinderStrangers", true)
        Bare(mate, "the second switch changed with the first off")
        Bare(friend, "the second switch changed with the first off (a friend)")
        ns.SetSetting("groupFinder", true)
        Laid(mate, "both switches on again")

        Eq(client.hooked[ROW_UPDATE], 1, "the second switch hooked the row's update again")
        Names.Find = realFind
    end

    ----------------------------------------------------------------------
    Section("stage 2: break it")

    do
        local bad = NewRow(72)
        local function Survives(what, bare)
            local before = client.filled
            local ok, err = pcall(_G[ROW_UPDATE], bad)
            Check(ok, what .. ": raised into Blizzard's list: " .. tostring(err))
            Eq(client.filled, before + 1, what .. ": Blizzard's own update did not complete")
            if bare ~= false then Bare(bad, what) end
        end
        local Interactions = ns.Interactions
        local realDealings = Interactions.Dealings

        -- Dealings raising: swallowed and kept, no strip, the list goes on.
        NewSearch()
        Update(bad, S_TAMSIN)
        Laid(bad, "before Dealings raises")
        Interactions.Dealings = function() error("boom: Dealings") end
        NewSearch()
        GF.lastError = nil
        bad.resultID = S_GARTH
        Survives("Interactions.Dealings raising")
        Check(Has(GF.lastError, "boom: Dealings"), "the swallowed error was not kept (" .. tostring(GF.lastError) .. ")")
        local hovered = client.hovered
        local ok, err = pcall(_G[HOVER_SHOW], tip, S_GARTH)
        Check(ok, "Interactions.Dealings raising: raised into Blizzard's hover: " .. tostring(err))
        Eq(client.hovered, hovered + 1, "Interactions.Dealings raising: Blizzard's own hover did not complete")
        GF.Settle()
        Check(GF.Leaf() == nil or not GF.Leaf():IsShown(), "a leaf though Dealings raised")
        -- A diary entry does not need it.
        bad.resultID = S_TAMSIN
        Survives("a diary entry while Dealings raises", false)
        Laid(bad, "a diary entry while Dealings raises")

        -- Garbage for dealings: as none. A run mate keeps their strip (the
        -- runs), someone only dealt with has nothing to show.
        for _, case in ipairs({
            { "Dealings nil", function() return nil end },
            { "Dealings a string", function() return "garbage" end },
            { "Dealings without kinds", function() return { total = 3 } end },
        }) do
            Interactions.Dealings = case[2]
            NewSearch()
            bad.resultID = S_WILMOT
            Survives(case[1] .. ", a run mate", false)
            Check(Has(select(2, Says(Laid(bad, case[1] .. ", a run mate"))), "Uldaman"), case[1] .. ": the run mate's runs")
        end
        Interactions.Dealings = function() return nil end
        NewSearch()
        bad.resultID = S_GARTH
        Survives("Dealings nil, someone only dealt with")

        -- Absent (an older core): as no dealings.
        Interactions.Dealings = nil
        NewSearch()
        GF.lastError = nil
        bad.resultID = S_WILMOT
        Survives("no Interactions.Dealings, a run mate", false)
        Laid(bad, "no Interactions.Dealings, a run mate")
        bad.resultID = S_GARTH
        Survives("no Interactions.Dealings, someone only dealt with")
        Eq(GF.lastError, nil, "a core without Dealings raised inside the hook: " .. tostring(GF.lastError))

        -- Over with the error: the next search lays the strip.
        Interactions.Dealings = realDealings
        NewSearch()
        Update(bad, S_GARTH)
        PlainInk(Laid(bad, "after Dealings raised"), "after Dealings raised")

        -- The words raising for a stranger.
        local saying = Words.Row
        Words.Row = function() error("boom: a stranger's words") end
        NewSearch()
        bad.resultID = S_SORREL
        Survives("the words raising for a stranger")
        Words.Row = saying
        NewSearch()
        Update(bad, S_SORREL)
        Laid(bad, "after the words raised for a stranger")
    end

    ----------------------------------------------------------------------
    Section("stage 2: nothing of ours on Blizzard's frames")

    Words.Row = realRow
    NewSearch()
    Update(row, S_WILMOT)
    Laid(row, "the row the stage 2 snapshot was taken of")
    Hover(tip, S_BIG)
    Check(GF.Leaf():IsShown(), "the stage 2 hover frame has no leaf")
    row.resultID = 0
    Untouched(row, rowWas, "the row (stage 2)")
    Untouched(tip, tipWas, "the hover frame (stage 2)")
    GlobalsAsTheyWere("stage 2")
end
