-- Settings: Memory (UI/Settings/Page.lua lists the sections; the controls
-- are UI/Settings/Kit.lua's): how long it keeps people, your data and where
-- it is, how full the save file is (UI/Settings/Room.lua), and deleting.
-- Its room, size and data lines are read again with the page.

local addonName, ns = ...

local L, Fmt = ns.L, ns.Fmt

local Style = ns.Style
local FONT = Style.FONT
local BOOK = ns.UI.Journal.BOOK
local SettingsUI = ns.UI.Settings
local Kit = SettingsUI.Kit
local Number = Kit.Number

-- The sessions the addon recorded itself: one imported from another addon
-- (`imported`, UI/Settings/Sections/Import.lua) is counted on the Import
-- page, with what else it brought, not here.
local function OwnSessions()
    local n = 0
    for _, session in pairs(ns.db.sessions or {}) do
        if not (type(session) == "table" and session.imported) then n = n + 1 end
    end
    return n
end

local function SizeText(bytes)
    local rows = ns.Interactions.Totals()

    local P = ns.Plural
    return Fmt(L["%1$d in the diary, %2$s, %3$s, %4$s and %5$s.  About %6$d KB on disk."],
        ns.Diary.Count(), P(ns.Characters.Count(), L["%d character known|%d characters known##plural"]),
        P(OwnSessions(), L["%d session|%d sessions##plural"]),
        P(rows, L["%d interaction|%d interactions##plural"]),
        P(select(2, ns.Sightings.Count()), L["%d sighting|%d sightings##plural"]), math.ceil(bytes / 1024))
end

-- Past ns.SIZE_WARNING: what it costs, and what to turn down. Empty below.
local function SizeWarning(bytes)
    if bytes <= ns.SIZE_WARNING then return "" end
    return Fmt(L["Over %d MB: a lot to read at every login and /reload. Your diary keeps its history for good, so lowering the maximum chat lines (Recording) or deleting sightings is what brings it down."],
        ns.SIZE_WARNING / (1024 * 1024))
end

-- DAT-1: which diary is in use, and so which file it is in, read from the
-- mode loaded this session (ns.diaryShared), not from the choice saved for
-- the next load.
local DIARY_FILE = {
    shared = "WTF\\Account\\<account>\\SavedVariables\\social_diary.lua",
    own = "WTF\\Account\\<account>\\<realm>\\<character>\\SavedVariables\\social_diary.lua",
}

-- PRV-1: said plainly, where the user will look for it.
local function DataText()
    if ns.diaryShared then
        return Fmt(L["The shared diary is stored only on this computer, in %s. Nothing is sent to other players or to any server."],
            DIARY_FILE.shared)
    end
    return Fmt(L["This character's diary is stored only on this computer, in %s. Nothing is sent to other players or to any server."],
        DIARY_FILE.own)
end

-- PRV-3: "delete everything" is the diary in use, so it says whose.
local function WipeText()
    if ns.diaryShared then
        return L["Delete the shared diary?\n\nEvery diary entry, note, session and interaction your characters wrote in it goes, and every character's road in it. Your settings, and any diary a character keeps of its own, are kept. This cannot be undone."]
    end
    return L["Delete this character's diary?\n\nEvery diary entry, note, session and interaction it recorded goes, and its road. Your settings, and your other characters' diaries, are kept. This cannot be undone."]
end

-- The switch's question, asked before the interface reloads: what the
-- character will see after it, and that nothing moves.
local function ShareText(on)
    if on then
        return L["Share one diary between all your characters?\n\nThe interface reloads, and every character then uses the shared diary (empty if they never shared one). Nothing is copied or deleted: each character's own diary stays as it is, for if you switch back."]
    end
    return L["Give every character its own diary again?\n\nThe interface reloads, and this character then uses its own diary, empty if it never had one. Nothing is copied or deleted: the shared diary stays as it is, for if you share again."]
end

-- Entry.Close announces SD_DIARY_CHANGED, which refreshes the journal and
-- this page with it.
local function AfterDelete()
    ns.UI.Entry.Close()
end

-- A prune just ran from this page: what it forgot leaves the file now,
-- without SD_DIARY_CHANGED, so the save room is told (ns.SaveParts.Changed:
-- its count goes stale, and one under way starts over) and counts again.
local function Pruned(page)
    if ns.SaveParts and ns.SaveParts.Changed then ns.SaveParts.Changed() end
    if page.room then page.room:Refresh() end
end

local function BuildMemory(pane, c)
    local page = SettingsUI.page

    c:Heading(L["Forgetting"])
    page.bufferDays = Number(c, L["Forget people outside the diary after"], L["days"], "bufferDays", 1, 365,
        function()
            -- A shorter window applies now, to both. (Only the characters'
            -- prune says how many went; the buffer and the sightings' rollup
            -- may have changed the file all the same, so the room recounts.)
            ns.Interactions.Prune()
            ns.Sightings.Rollup()
            ns.Characters.Prune()
            Pruned(page)
        end)
    -- The other bound (ns.Strangers.Limit, run by the prune): a lower number
    -- applies now. No unit: "strangers" overflows its 34 px, as "matches"
    -- does (Sections/Battlegrounds.lua), and the room goes to the line, which
    -- holds six figures here and keeps its right edge in the column. At most
    -- 200,000 (7 Dec 2026): paged strangers (Core/Strangers.lua) cost about
    -- one save-file constant a thousand, and a 200,000 file loads, reloads
    -- and exits fine in the client (.claude/features/paged-strangers.md).
    local WIDER = 16
    page.strangerLimit = Number(c, L["Keep at most this many strangers"], "", "strangerLimit", 100, 200000,
        function()
            local dropped = ns.Characters.Prune()
            -- (a higher limit forgets nobody: the count kept stands)
            if type(dropped) ~= "number" or dropped > 0 then Pruned(page) end
        end)
    page.strangerLimit.box:SetMaxLetters(6)
    page.strangerLimit.box:SetWidth(page.strangerLimit.box:GetWidth() + WIDER)
    page.strangerLimit.label:SetWidth(page.strangerLimit.label:GetWidth() - WIDER)
    c:Hint(L["People outside the diary stay pencilled in for a while, so their history is there if you add them later. Strangers you only ever saw also go once there are more than this many, whichever comes first. A lower number forgets those seen longest ago at once. People in your diary are kept for good."])

    c:Heading(L["Your data"])
    -- DAT-1: the page's one account setting, so it says so. Ticked is the
    -- diary loaded this session: a click puts the box back and asks, and
    -- only Reload saves the choice, which a load must read (ns.ShareDiary).
    page.shareDiary = c:Checkbox(L["Share one diary between all my characters"],
        function() return ns.diaryShared end,
        function()
            local on = not ns.diaryShared
            page.shareDiary:SetChecked(ns.diaryShared)
            ns.UI.Dialog.Confirm(ShareText(on), function()
                ns.ShareDiary(on)
                if ReloadUI then ReloadUI() end
            end, L["Reload"])
        end, nil, L["Switching requires a reload."])
    page.controls[#page.controls + 1] = page.shareDiary

    -- Its text is the mode's; the mode stays until the next load.
    page.dataHint = c:Hint(DataText())

    -- How full the save file is (UI/Settings/Room.lua), its room kept
    -- whole so nothing below moves as the count comes in; the counts and
    -- the size on disk under it, as its foot.
    page.room = SettingsUI.Room(pane, BOOK.RIGHT_W)
    page.room.group = c.group  -- (the pad reddens "Your data" with it)
    c:Place(page.room, page.room.height, 0, 6)

    page.size = Style.Text(pane, FONT.small)
    page.size:SetWidth(BOOK.RIGHT_W)
    c:Place(page.size, 28, 0, 8)  -- two lines, whatever the numbers

    local ACCENT = Style.ACCENT
    page.sizeWarning = Style.Text(pane, FONT.small)
    page.sizeWarning:SetWidth(BOOK.RIGHT_W)
    page.sizeWarning:SetTextColor(ACCENT[1], ACCENT[2], ACCENT[3])
    c:Place(page.sizeWarning, 28, 0, 8)  -- room kept, so nothing below moves

    c:Heading(L["Deleting"])
    c:Hint(Fmt(L["One person: Remove on their page, or type |cff%s/sd forget <name>|r for anyone else."],
        Style.HEX.strong))

    page.wipeSightings = Style.Link(pane, FONT.body, function()
        ns.UI.Dialog.Confirm(L["Delete all sightings?\n\nDiary entries, sessions and interactions are kept."], function()
            ns.Sightings.DeleteAll()
            ns.Print(L["all sightings deleted."])
            AfterDelete()
        end)
    end)
    page.wipeSightings:SetText(L["Delete all sightings..."])
    page.wipeSightings:SetColor(ACCENT[1], ACCENT[2], ACCENT[3])
    c:Place(page.wipeSightings, 18)

    page.wipeAll = Style.Link(pane, FONT.body, function()
        local shared = ns.diaryShared
        ns.UI.Dialog.Confirm(WipeText(), function()
            ns.WipeData()
            ns.Print(shared and L["the shared diary deleted."] or L["this character's diary deleted."])
            AfterDelete()
        end)
    end)
    page.wipeAll:SetText(L["Delete everything..."])
    page.wipeAll:SetColor(ACCENT[1], ACCENT[2], ACCENT[3])
    page.wipeAll:SetPoint("LEFT", page.wipeSightings, "RIGHT", 18, 0)

    -- PRV-7: this character's road alone. Kept on, it begins again from
    -- here, with a prologue at today's level.
    page.wipeRoute = Style.Link(pane, FONT.body, function()
        ns.UI.Dialog.Confirm(L["Delete this character's road?\n\nEvery stop, road, flight and level Your Diary kept for them goes, with every card you changed or wrote on its maps. Diary entries, notes and sessions are kept.\n\nThis cannot be undone."], function()
            ns.Journey.Delete(ns.ownGUID)
            if ns.JourneyCapture.On() then ns.JourneyCapture.SetEnabled(true) end
            ns.Print(L["this character's road deleted."])
            AfterDelete()
        end)
    end)
    page.wipeRoute:SetText(L["Delete this character's road..."])
    page.wipeRoute:SetColor(ACCENT[1], ACCENT[2], ACCENT[3])
    c:Place(page.wipeRoute, 18, 0, 8)
end

-- The size and where the diary is kept, read again with the page
-- (UI/Settings/Page.lua's RefreshPage).
SettingsUI.SizeText, SettingsUI.SizeWarning, SettingsUI.DataText = SizeText, SizeWarning, DataText

SettingsUI.RegisterSection("memory", { order = 50, label = L["Memory"],
    build = BuildMemory })
