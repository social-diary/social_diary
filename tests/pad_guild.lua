-- The Guild Diary with the pad (UI/Journal/GuildPad.lua): the picker and the
-- guild-mates walked, A on the picker opens the pad's own menu, down to the
-- mates, A on one in the diary opens their page (the pad following to People),
-- a mate not in the diary offers no A, B returns, and the mouse hands the look
-- back.

local T = ...
local mock = T.mock
local Section, Check, Eq = T.Section, T.Check, T.Eq
local ns = T.Boot()

local Pad = ns.UI.Pad
local J = ns.UI.Journal

-- The mock's widgets start hidden; show them so the picker counts as visible.
local function ShowAll(frame)
    frame:Show()
    for _, child in ipairs({ frame:GetChildren() }) do ShowAll(child) end
end

-- My guild, with two members in a roster snapshot (one inked into the diary,
-- one not). The ledger lists both.
_G.GetGuildInfo = function(u) if u == "player" then return "Testers" end end
local M1, M2 = "Player-0000-0C000001", "Player-0000-0C000002"
ns.Characters.Observe(M1, { first = "Mateone", guild = "Testers", class = "MAGE", faction = "Alliance" })
ns.Characters.Observe(M2, { first = "Matetwo", guild = "Testers", class = "PRIEST", faction = "Alliance" })
ns.Diary.Add(M1, { source = "test" })
ns.db.guilds = { Testers = { at = mock.now, members = ns.GuildDiary.PackRoster({
    { guid = M1, name = "Mateone", class = "MAGE", level = 20 },
    { guid = M2, name = "Matetwo", class = "PRIEST", level = 20 } }) } }

ns.UI.ShowJournal()
ns.UI.SetJournalView("guild")
local book = ns.UI.JournalFrame()
ShowAll(book)
local GP = ns.UI.GuildPage
Check(GP, "the guild page was not built")
Eq(#GP.list.data, 2, "the two guild-mates not listed")

local function Red(fs)
    local r, g, b = fs:GetTextColor()
    local R = ns.Style.RUBRIC
    return math.abs(r - R[1]) < 0.01 and math.abs(g - R[2]) < 0.01 and math.abs(b - R[3]) < 0.01
end

mock.pad.ui, mock.pad.enabled, mock.pad.devices = true, true, { 1 }
mock.fire("GAME_PAD_ACTIVE_CHANGED", true)
local catcher = Pad.Catcher(book)
local function Press(key)
    mock.PadPress(catcher, key, true)
    return mock.PadPress(catcher, key, false)
end
local function Scope() return Pad.Scope("guild") end
local function At() return Scope().focus:Current() end
local function Legend()
    local out = {}
    for _, s in ipairs({ Pad.Top(), Pad.Scope("journal") }) do
        for _, e in ipairs(s.legend(s)) do
            local key = type(e[1]) == "table" and e[1][1] or e[1]
            if out[key] == nil then out[key] = e[2] end
        end
    end
    return out
end

--------------------------------------------------------------------------
Section("the pad in hand lands on the picker")

Eq(Pad.Top() and Pad.Top().key, "guild", "the top scope")
Eq(Pad.Top().parent, "journal", "its parent")
Eq(At().kind, "pick", "the pad not on the guild picker first")
Eq(Legend().PAD1, "Choose", "A's prompt on the picker")

--------------------------------------------------------------------------
Section("down to the mates: A on one in the diary opens their page")

Press("PADDDOWN")
Eq(At().kind, "row", "down from the picker not a mate")
Eq(At().guid, M1, "the first mate (by name) not first")
Check(Red(At().words), "the mate's name not red")
Eq(Legend().PAD1, "Open their page", "A's prompt on a mate in the diary")
Press("PAD1")
Eq(J.view, "people", "A did not turn to People")
Eq(J.selected, M1, "not their page")
Eq(Pad.Top() and Pad.Top().key, "people", "People's scope has not the pad")

--------------------------------------------------------------------------
Section("back on the picker, A opens the pad's own menu")

ns.UI.SetJournalView("guild")
Eq(Pad.Top() and Pad.Top().key, "guild", "not back on the Guild Diary")
Check(Scope().focus:Focus("pick", "pick"), "setup: onto the picker")
mock.contextMenu = nil
Press("PAD1")
Eq(mock.contextMenu, nil, "A on the picker opened Blizzard's menu")
Eq(Pad.Top() and Pad.Top().key, "menu", "A on the picker opened no menu of the pad's")
Press("PAD2")
Eq(Pad.Top() and Pad.Top().key, "guild", "the pad not back after the menu")

--------------------------------------------------------------------------
Section("a mate not in the diary offers no A; B returns to the picker")

Check(Scope().focus:Focus("row:" .. M2, "list"), "setup: onto the mate not in the diary")
Eq(Legend().PAD1, nil, "A offered on a mate with no page")
Eq(Legend().PAD2, "Back to the guild-mates", "B's prompt on a mate")
Press("PAD2")
Eq(At().kind, "pick", "B from a mate did not return to the picker")

--------------------------------------------------------------------------
Section("the mouse taking over puts the look away")

local parts = Pad.Look.parts[book]
Check(parts.pen:IsShown(), "the picker not boxed")
mock.fire("GLOBAL_MOUSE_DOWN", "LeftButton")
Check(not Pad.Input.Active(), "the mouse did not take over")
Check(not parts.pen:IsShown(), "the box left up")
Check(not catcher:IsGamePadButtonEnabled(), "the catcher still on")

_G.GetGuildInfo = nil
