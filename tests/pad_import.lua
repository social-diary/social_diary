-- Settings → Memory → Import with the pad and the mouse (UI/Settings/
-- Sections/Import.lua; the hint `rt60Import` in UI/Journal/Hints.lua;
-- .claude/features/rt60-import.md, "The flow"). Road to Sixty and the
-- import store are stubbed here (ns.RT60, ns.Import): the page only ever
-- calls them, and tests/rt60_import.lua tests them for real.
--
-- The page's pad keys: import:1 the choice, import:2 Import..., import:3
-- Stop, import:4..11 the runs' Remove... links.

local T = ...
local mock = T.mock
local Section, Check, Eq = T.Section, T.Check, T.Eq

mock.now = 1794040000
local ns = T.Boot()
local SELF = ns.ownGUID
local Pad = ns.UI.Pad
local L = ns.L

--------------------------------------------------------------------------
-- The stubs: what the page may ask of Road to Sixty and the store
--------------------------------------------------------------------------

local TESTA = "Player-0000-0000AAAA"
local CORVIN = "Player-0000-0000BBBB"

local function Char(guid, name, class, level, current)
    return { guid = guid, name = name, class = class, level = level, events = 23, people = 3,
        journeyId = guid .. ":0", current = current or nil }
end

local rt = { available = true, running = false, started = {}, cancelled = 0 }
rt.chars = { Char(TESTA, "Testa Brightwell", "WARRIOR", 12), Char(SELF, "Ulverston Nye", "WARRIOR", 12, true) }

ns.RT60 = {
    Available = function() return rt.available end,
    Characters = function() return rt.chars end,
    Start = function(choice, callbacks)
        rt.started[#rt.started + 1] = { choice = choice, callbacks = callbacks }
        rt.running = true
        return true
    end,
    Running = function() return rt.running end,
    Cancel = function()
        rt.cancelled = rt.cancelled + 1
        rt.running = false
        local last = rt.started[#rt.started]
        if last then last.callbacks.failed("cancelled") end
    end,
}

local imp = { runs = {}, removed = {} }
local function NewRun(from)
    return { journeyId = from .. ":0", at = mock.now - 3600, addon = "1.20.13", from = from, me = SELF,
        counts = { people = 3, sessions = 1, visits = 1, deaths = 2, duels = 1, levels = 2 } }
end
ns.Import = {
    Runs = function() return imp.runs end,
    Run = function(jid) for _, r in ipairs(imp.runs) do if r.journeyId == jid then return r end end end,
    Remove = function(jid)
        imp.removed[#imp.removed + 1] = jid
        for i = #imp.runs, 1, -1 do
            if imp.runs[i].journeyId == jid then table.remove(imp.runs, i) end
        end
        ns.Fire("SD_IMPORT_CHANGED")
    end,
    KeepsPerson = function() return false end,
}

--------------------------------------------------------------------------
-- The book, the page, the pad
--------------------------------------------------------------------------

imp.runs = { NewRun(SELF) }

ns.UI.ShowJournal()
ns.UI.SetJournalView("settings")
local book = ns.UI.JournalFrame()
local page = ns.UI.SettingsPage()

local function ShowAll(frame)
    frame:Show()
    for _, child in ipairs({ frame:GetChildren() }) do ShowAll(child) end
end
ShowAll(page)
page:ShowSection("import")
page:Refresh()

-- The page's parts: Import.lua hangs them on the page's controls.
local ui
for _, c in ipairs(page.controls) do
    if type(c) == "table" and c.ink and c.said and c.import then ui = c end
end
Check(ui, "the Import page's parts are not among the page's controls")

mock.pad.ui, mock.pad.enabled, mock.pad.devices = true, true, { 1 }
mock.fire("GAME_PAD_ACTIVE_CHANGED", true)
local catcher = Pad.Catcher(book)

local function Press(key)
    mock.PadPress(catcher, key, true)
    return mock.PadPress(catcher, key, false)
end
local function Top() return Pad.Top() and Pad.Top().key end
local function At() return Pad.Top().focus:Current() end

local function Click(frame)
    if frame.Click then frame:Click("LeftButton") else frame.scripts.OnClick(frame, "LeftButton") end
end

-- Onto the Import pane's first reachable control: B back to the sections,
-- right onto the pane (which lands where the pad last was on it), then up
-- as far as it goes. False when nothing on the pane can be reached.
local function PaneTop()
    page:ShowSection("import")
    page:Refresh()
    Pad.Refresh()
    if At().group == "pane" then Press("PAD2") end
    Press("PADDRIGHT")
    if At().group ~= "pane" then return false end
    for _ = 1, 20 do
        local key = At().key
        Press("PADDUP")
        if At().group ~= "pane" then Press("PADDDOWN") break end
        if At().key == key then break end
    end
    return At().group == "pane"
end

-- Every pad key reachable on the Import pane, walked down from its first.
local function Reach()
    local seen = {}
    if not PaneTop() then return seen end
    for _ = 1, 40 do
        local key = At().key
        if seen[key] then break end
        seen[key] = true
        Press("PADDDOWN")
    end
    return seen
end

-- Down the pane until the pad stands on `key`.
local function GoTo(key)
    if not PaneTop() then return false end
    for _ = 1, 40 do
        if At().key == key then return true end
        Press("PADDDOWN")
    end
    return false
end

-- The pad's menu's lines.
local function MenuLines()
    local out = {}
    for _, it in ipairs(Pad.Top().focus.groups.menu.items) do out[#out + 1] = it end
    return out
end
local function MenuHas(text)
    for _, it in ipairs(MenuLines()) do
        if tostring(it.element.text):find(text, 1, true) then return true end
    end
    return false
end
-- The menu opens on the line chosen and does not go round: up to its
-- first line, then down to `text`.
local function MenuWalk(text)
    for _ = 1, 20 do
        local at = At()
        Press("PADDUP")
        if At() == at then break end
    end
    for _ = 1, 20 do
        if tostring(At().element.text):find(text, 1, true) then return true end
        Press("PADDDOWN")
    end
    return false
end

local function Red(fs)
    if not (fs and fs.GetTextColor) then return false end
    local r, g, b = fs:GetTextColor()
    local R = ns.Style.RUBRIC
    return r and math.abs(r - R[1]) < 0.01 and math.abs(g - R[2]) < 0.01 and math.abs(b - R[3]) < 0.01
end

local IMPORT, AGAIN = L["Import..."], L["Import again..."]

--------------------------------------------------------------------------
Section("Road to Sixty not loaded: the quiet line, and the runs still removable")

rt.available = false
local seen = Reach()
Check(not seen["import:1"], "the choice reachable without Road to Sixty")
Check(not seen["import:2"], "Import reachable without Road to Sixty")
Check(not seen["import:3"], "Stop reachable without a run going")
Check(seen["import:4"], "the run's Remove not reachable without Road to Sixty")
Check(ui.quiet:IsShown(), "the quiet line not shown")
Check(not ui.import:IsShown(), "Import shown without Road to Sixty")
rt.available = true

--------------------------------------------------------------------------
Section("the choice: the character logged in first; All characters only shared, with two or more")

seen = Reach()
Check(seen["import:1"], "the choice not reachable")
Check(seen["import:2"], "Import not reachable")
Check(not seen["import:3"], "Stop reachable before a run")
Check(not ui.quiet:IsShown(), "the quiet line shown with Road to Sixty loaded")
-- The current character came in before: its action says so.
Eq(ui.import:GetText(), AGAIN, "the choice did not default to the character logged in (it has a run)")

Check(GoTo("import:1"), "setup: onto the choice")
Eq(At().kind, "choice", "the choice's kind")
mock.contextMenu = nil
Press("PAD1")
Eq(mock.contextMenu, nil, "A opened Blizzard's menu")
Eq(Top(), "menu", "A on the choice did not lay the pad's menu")
Check(MenuHas("Testa Brightwell"), "Testa not among the choices")
Check(MenuHas("Ulverston Nye"), "the character logged in not among the choices")
Check(not MenuHas(L["All characters"]), "All characters offered without the shared diary")
Press("PAD2")
Check(not Pad.Menu.IsOpen(), "B did not put the menu away")
Eq(At().key, "import:1", "B did not come back to the choice")

ns.diaryShared = true
page:Refresh()
Press("PAD1")
Check(MenuHas(L["All characters"]), "All characters not offered with the shared diary and two characters")
Press("PAD2")
rt.chars = { Char(TESTA, "Testa Brightwell", "WARRIOR", 12) }
page:Refresh()
Pad.Refresh()
Press("PAD1")
Check(not MenuHas(L["All characters"]), "All characters offered with one character")
Press("PAD2")
ns.diaryShared = false
rt.chars = { Char(TESTA, "Testa Brightwell", "WARRIOR", 12), Char(SELF, "Ulverston Nye", "WARRIOR", 12, true) }
page:Refresh()

--------------------------------------------------------------------------
Section("a pick on the pad's menu changes the action")

-- (Testa is chosen coming in: the section above left only her on the
-- list a moment, and a choice still on the list is kept.)
Check(GoTo("import:1"), "setup: onto the choice")
Press("PAD1")
Check(Pad.Menu.IsOpen(), "A on the choice laid no menu")
Check(MenuWalk("Ulverston Nye"), "the character logged in not reached on the menu")
Press("PAD1")
Check(not Pad.Menu.IsOpen(), "the pick did not close the menu")
Eq(At().key, "import:1", "the pad not back on the choice after the pick")
Eq(ui.import:GetText(), AGAIN, "the character with a run picked: the action")
Press("PAD1")
Check(Pad.Menu.IsOpen(), "A on the choice laid no menu, the second time")
Check(MenuWalk("Testa Brightwell"), "Testa not reached on the menu")
Press("PAD1")
Check(not Pad.Menu.IsOpen(), "the pick did not close the menu, the second time")
Eq(ui.import:GetText(), IMPORT, "Testa, with no run, picked: the action still says Import again")

--------------------------------------------------------------------------
Section("the one chosen reads by name alone; the menu keeps the whole label")

-- An 18-letter name: whole, the label squeezed the sentence on its left
-- into a wrap past its row (import-ui, 29 Nov 2026).
local LONG = "Ottoline Quernmoor"
Eq(#LONG, 18, "setup: the name's length")
local OTTO = "Player-0000-0000ABAB"
rt.chars[#rt.chars + 1] = Char(OTTO, LONG, "PRIEST", 14)
page:Refresh()
Check(GoTo("import:1"), "setup: onto the choice")
Press("PAD1")
Check(MenuWalk(LONG), "the long name not on the menu")
local full = tostring(At().element.text)
Check(#full > #LONG, "the menu's line is the name alone, not the whole label")
Press("PAD1")
Eq(ui.choice.choice:GetText(), LONG, "the one chosen does not read by its name alone")
Check(GoTo("import:1"), "setup: back on the choice")
Press("PAD1")
Check(MenuHas(full), "the menu lost the whole label after the pick")
Check(MenuWalk("Testa Brightwell"), "Testa not reached on the menu")
Press("PAD1")
Eq(ui.choice.choice:GetText(), "Testa Brightwell", "Testa chosen: the name alone")
table.remove(rt.chars)
page:Refresh()
ns.diaryShared = true
rt.chars[#rt.chars + 1] = Char(CORVIN, "Corvin Ashdale", "MAGE", 2)
page:Refresh()
Check(GoTo("import:1"), "setup: onto the choice, shared")
Press("PAD1")
Check(MenuWalk(L["All characters"]), "All characters not on the menu")
Press("PAD1")
Eq(ui.choice.choice:GetText(), L["All characters"], "All characters chosen does not read as it is")
Press("PAD1")
Check(MenuWalk("Testa Brightwell"), "Testa not reached on the menu")
Press("PAD1")
ns.diaryShared = false
table.remove(rt.chars)
page:Refresh()
Eq(ui.import:GetText(), IMPORT, "setup: Testa chosen again for the import below")

--------------------------------------------------------------------------
Section("Import asks first, the pad steps aside, then it starts and Stop has the pad")

Check(GoTo("import:2"), "setup: onto Import")
local popups = #mock.popups
Press("PAD1")
Eq(#mock.popups, popups + 1, "A on Import asked nothing")
local popup = mock.popups[#mock.popups]
Eq(popup.which, "SOCIAL_DIARY_CONFIRM", "Import's question is not the diary's confirm")
Eq(StaticPopupDialogs.SOCIAL_DIARY_CONFIRM.button1, L["Import"], "Import's question's button")
Eq(#rt.started, 0, "the import started before the answer")
local dialog = StaticPopupDialogs[popup.which]
dialog.OnShow(popup)
Check(Pad.Top() == nil, "a scope kept the pad with the question up")
Check(not catcher:IsGamePadButtonEnabled(), "the catcher took buttons from the question")
mock.AnswerPopup("accept")
dialog.OnHide(popup)
Eq(Top(), "settings", "the pad not back after the question")
Eq(#rt.started, 1, "accepting did not start the import")
Eq(rt.started[1].choice, TESTA, "the import started on another character than the one chosen")
local cb = rt.started[1].callbacks
Check(type(cb.progress) == "function" and type(cb.done) == "function" and type(cb.failed) == "function",
    "the callbacks are not progress, done and failed")
Eq(At().key, "import:3", "the pad not on Stop while it runs")
Check(ui.stop:IsShown(), "Stop not shown while it runs")
Check(not ui.import:IsShown(), "Import still shown while it runs")
seen = Reach()
Check(not seen["import:2"], "Import reachable while it runs")
Check(not seen["import:4"], "Remove reachable while it runs")
Check(seen["import:3"], "Stop not reachable")

GoTo("import:3")
Press("PAD1")
Eq(rt.cancelled, 1, "A on Stop did not cancel")
Check(not ui.stop:IsShown(), "Stop still shown after it stopped")

--------------------------------------------------------------------------
Section("progress, done and failed on the page")

Click(ui.import)
mock.AnswerPopup("accept")
Eq(#rt.started, 2, "setup: started again")
cb = rt.started[2].callbacks
local W = ns.UI.Journal.BOOK.RIGHT_W
cb.progress(0.5, "read")
local reading = ui.said:GetText()
cb.progress(0.5, "convert")
Check(ui.ink:IsShown(), "no ink line while it runs")
Check(math.abs((ui.ink:GetWidth() or 0) - W * 0.5) < 1, "the ink line not half across at 0.5")
local converting = ui.said:GetText()
Check(converting ~= "" and converting ~= reading, "the line does not say the stage")
Check(converting:find("50", 1, true), "the line does not say how far")
cb.progress(1, "commit")
Check(math.abs(ui.ink:GetWidth() - W) < 1, "the ink line not across at 1")

rt.running = false
imp.runs = { NewRun(SELF), NewRun(TESTA) }
cb.done({ people = 244, sessions = 145, visits = 28, deaths = 50, levels = 38 })
local summary = ui.said:GetText()
Check(summary:find("244", 1, true) and summary:find("145", 1, true), "the done summary does not give the counts")
Check(not ui.stop:IsShown(), "Stop shown after done")
Check(At().key ~= "import:3", "the pad still on Stop after done")
Eq(ui.import:GetText(), AGAIN, "Testa came in: the action")
-- People past the strangers' cap (`capped`): a sentence more; none or 0, as before.
cb.done({ people = 244, sessions = 145, visits = 28, deaths = 50, levels = 38, capped = 0 })
Eq(ui.said:GetText(), summary, "capped 0 changed the summary")
cb.done({ people = 244, sessions = 145, visits = 28, deaths = 50, levels = 38, capped = 3 })
local cappedText = ui.said:GetText()
Check(cappedText ~= summary and #cappedText > #summary, "capped 3 added no sentence")
Check(cappedText:find(summary, 1, true), "the capped sentence replaced the counts")
Check(cappedText:find("3", #summary + 1, true), "the capped sentence does not say how many")
cb.done({ people = 244, sessions = 145, visits = 28, deaths = 50, levels = 38 })
Eq(ui.said:GetText(), summary, "the summary without capped changed")

rt.running = false
cb.failed("combat")
local combat = ui.said:GetText()
cb.failed("something else")
Check(combat ~= "" and combat ~= ui.said:GetText(), "a fight is not given as the reason")
local generic = ui.said:GetText()

-- Road to Sixty's pages in a newer layout than the importer reads: a
-- line of its own, inside the status area (two lines of small print under
-- the progress line, Import.lua's LAYOUT.said = 28).
cb.failed("newer")
local newer = ui.said:GetText()
Check(newer ~= "" and newer ~= generic and newer ~= combat, "a newer save is not given as the reason")
Check(ui.said:IsShown(), "the newer line not shown")
local width = ui.said:GetWidth()
Check(type(width) == "number" and width > 0, "the status line has no width to wrap in")
local lines = math.ceil(ui.said:GetStringWidth() / width)
Check(lines * ui.said:GetStringHeight() <= 28, "the newer line runs past the status area: " .. lines .. " lines")

--------------------------------------------------------------------------
Section("in a fight nothing starts or goes, by pad or click")

page:Refresh()
Pad.Refresh()
mock.inCombat = true
mock.fire("PLAYER_REGEN_DISABLED")
Check(not catcher:IsGamePadButtonEnabled(), "the catcher stayed on in a fight")
popups = #mock.popups
local started = #rt.started
Click(ui.import)
Eq(#mock.popups, popups, "Import asked in a fight")
local row1 = ui.rows[1]
Check(row1:IsShown(), "setup: a run's row")
Click(row1.remove)
Eq(#mock.popups, popups, "Remove asked in a fight")
mock.contextMenu = nil
if ui.choice.choice then Click(ui.choice.choice) end
Eq(mock.contextMenu, nil, "the choice opened its menu in a fight")
Eq(#rt.started, started, "an import started in a fight")
mock.inCombat = false
mock.fire("PLAYER_REGEN_ENABLED")
Check(catcher:IsGamePadButtonEnabled(), "the catcher not back after the fight")
Check(not ui.import.unavailable, "Import still faded after the fight")

--------------------------------------------------------------------------
Section("Remove asks, then takes the run out; SD_IMPORT_CHANGED redraws the rows")

seen = Reach()
Check(seen["import:4"] and seen["import:5"], "both runs' Remove not reachable")
Check(GoTo("import:4"), "setup: onto the first Remove")
local target = ui.rows[1].run
popups = #mock.popups
Press("PAD1")
Eq(#mock.popups, popups + 1, "Remove asked nothing")
Eq(StaticPopupDialogs.SOCIAL_DIARY_CONFIRM.button1, L["Remove"], "Remove's question's button does not read Remove")
Eq(#imp.removed, 0, "removed before the answer")
mock.AnswerPopup("accept")
Eq(imp.removed[1], target.journeyId, "Remove did not take out its own run")
Check(ui.rows[1]:IsShown() and not ui.rows[2]:IsShown(), "the rows not redrawn: one run left")

imp.runs[#imp.runs + 1] = NewRun(CORVIN)
ns.Fire("SD_IMPORT_CHANGED")
Check(ui.rows[2]:IsShown(), "SD_IMPORT_CHANGED did not redraw the rows")
imp.runs = {}
ns.Fire("SD_IMPORT_CHANGED")
Check(not ui.rows[1]:IsShown(), "a row left after the last run went")
Eq(ui.import:GetText(), IMPORT, "no runs: the action")

--------------------------------------------------------------------------
Section("the hint: while there is something to import and nothing imported")

local hint = ns.Hints.Get("rt60Import")
Check(hint, "the hint rt60Import is not registered")
local ctx = { view = "journey" }
imp.runs = {}
Check(hint.eligible(ctx), "not eligible with Road to Sixty, characters and no runs")
rt.available = false
Check(not hint.eligible(ctx), "eligible without Road to Sixty")
rt.available = true
local keep = rt.chars
rt.chars = {}
Check(not hint.eligible(ctx), "eligible with no characters to import")
rt.chars = keep
imp.runs = { NewRun(TESTA) }
Check(not hint.eligible(ctx), "eligible with a run")
Check(hint.done and hint.done(), "not retired once there is a run")
imp.runs = {}
Check(not (hint.done and hint.done()), "retired with no run")

local words = hint.words()
Check(type(words.onLink) == "function", "the hint has no link")
page:ShowSection("memory")
Pad.Refresh()
words.onLink()
Eq(page:Section(), "import", "the hint's link did not open Import")
Eq(Top(), "settings", "the settings scope has not the pad")
Eq(At().key, "import:1", "the pad not on the choice after the hint's link")

--------------------------------------------------------------------------
Section("B goes back, the mouse takes over, the Gamepad UI off")

Press("PAD2")
Eq(At().group, "nav", "B on the pane did not go back to the sections")
Press("PADDRIGHT")
GoTo("import:2")
local words2 = At().words or (At().frame and At().frame.label)
Check(Red(words2), "Import's words not red where the pad stands")
mock.fire("GLOBAL_MOUSE_DOWN", "LeftButton")
Check(not Pad.Input.Active(), "setup: the mouse took over")
Check(not catcher:IsGamePadButtonEnabled(), "the catcher stayed on under the mouse")
Check(not Red(words2), "the mouse took over: Import's words still red")

mock.pad.ui = false
mock.fire("GAME_PAD_ACTIVE_CHANGED", false)
Pad.Refresh()
Check(not catcher:IsGamePadButtonEnabled(), "the Gamepad UI off, yet the catcher on")
