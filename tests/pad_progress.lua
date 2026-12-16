-- The Progress page with the pad (UI/Progress/ProgressPad.lua): the picker and
-- the milestone ledger walked; A on the picker opens the pad's own menu; down
-- to the lines, which are a recap, so A does nothing on them; B returns to the
-- picker; and the mouse hands the look back.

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

-- A road with a couple of profession milestones (the page is trades now).
local j = ns.db.journey[ns.ownGUID]
if type(j) ~= "table" then j = {}; ns.db.journey[ns.ownGUID] = j end
j.skillCaps = {
    { t = mock.now - 2000, level = 10, skillLine = 129, name = "First Aid", rank = 75 },
    { t = mock.now - 500, level = 12, skillLine = 186, name = "Mining", rank = 150 },
}

ns.UI.ShowJournal()
ns.UI.SetJournalView("progress")
local book = ns.UI.JournalFrame()
ShowAll(book)
local PP = ns.UI.ProgressPage
Check(PP, "the progress page was not built")
Check(#PP.list.data >= 2, "the milestones were not listed")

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
local function Scope() return Pad.Scope("progress") end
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
Section("the pad in hand lands on the picker; A opens the pad's own menu")

Eq(Pad.Top() and Pad.Top().key, "progress", "the top scope")
Eq(At().kind, "pick", "the pad not on the character picker first")
Eq(Legend().PAD1, "Choose", "A's prompt on the picker")
mock.contextMenu = nil
Press("PAD1")
Eq(mock.contextMenu, nil, "A on the picker opened Blizzard's menu")
Eq(Pad.Top() and Pad.Top().key, "menu", "A on the picker opened no menu of the pad's")
Press("PAD2")
Eq(Pad.Top() and Pad.Top().key, "progress", "the pad not back after the menu")

--------------------------------------------------------------------------
Section("down to the milestones: A opens the plate a line sits on")

Press("PADDDOWN")
Eq(At().kind, "line", "down from the picker not a milestone line")
Check(Red(At().words), "the line's words not red")
Eq(Legend().PAD1, "Open the plate", "A's prompt on a milestone line")
Eq(Legend().PAD2, "Back to the milestones", "B's prompt on a line")
Check(J.Progress and J.Progress.Open, "a line has no way to open its plate")
Press("PAD2")
Eq(At().kind, "pick", "B from a line did not return to the picker")

--------------------------------------------------------------------------
Section("the mouse taking over puts the look away")

local parts = Pad.Look.parts[book]
Check(parts.pen:IsShown(), "the picker not boxed")
mock.fire("GLOBAL_MOUSE_DOWN", "LeftButton")
Check(not Pad.Input.Active(), "the mouse did not take over")
Check(not parts.pen:IsShown(), "the box left up")
