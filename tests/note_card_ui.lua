-- A note made a card, its UI (Features/Note/Convert.lua's choice, through
-- UI/Paper/NoteSheet.lua's RegisterChoice and UI/Journey/CardSheet.lua's
-- OpenWith): the link on a note's sheet, greyed with its reason where it
-- cannot be taken (and while the sheet holds changes not saved); the card's
-- form filled from the note on the book, no ring, no Delete, no "Choose
-- another"; Cancel back on the note as it was, Save the card written and the
-- note gone; the timeline's right click and its menu, the left click as
-- before; a dungeon's note leaving the caption out; the book shut putting it
-- away; the pad's Y on a note's line (Pad.Menu, a greyed line stood on for its
-- tooltip) and A on the sheet's link.

local T = ...
local mock, F = T.mock, T.F
local Section, Check, Eq = T.Section, T.Check, T.Eq
local ns = T.Boot()
local SELF = F.SELF
local Notes, J = ns.Notes, ns.Journey
local Convert = ns.Note.Convert
local Pad = ns.UI.Pad
local UJ = ns.UI.Journal
local CardSheet = ns.UI.YourDiary.CardSheet
local KIND = "noteCard"

mock.now = 1791000000
local now = mock.now
SELF.level = 19
mock.SetUnit("player", SELF)
ns.TouchOwnCharacter()

local t0 = now - 7200
local MAP = 1412
J.Begin(ns.ownGUID, t0, 18, MAP)
local j = J.Mine()
j.segments = { { kind = "stop", from = t0, to = t0 + 3000, mapID = MAP, x = 0.40, y = 0.60, r = 30, seconds = 3000,
    levelFrom = 18, levelTo = 18 } }
j.open = nil
J.Touch()

local A = F.STRANGER.guid
ns.Characters.Observe(A, { first = "Bram", surname = "Redfen", level = 18, faction = "Horde" })
ns.Diary.Add(A, { source = "test" })

local WHERE = { zone = "Mulgore", mapID = MAP, x = 0.45, y = 0.55 }
local function Note(text, time)
    return Notes.Add({ A }, text, { time = time or t0 + 600, where = WHERE })
end

ns.UI.ShowJournal()
ns.UI.SetJournalView("people")
ns.UI.SelectPerson(A)
local book = ns.UI.JournalFrame()
local p = UJ.journal.profile
local sheet = p.noteSheet

local function Click(button) button:GetScript("OnClick")(button) end
local function Link() return sheet.choices.card end
local function Rows()
    local rows = {}
    for _, row in ipairs(CardSheet.View().rows) do rows[row.field.key] = row end
    return rows
end
local function Played(name)
    for _, s in ipairs(mock.sounds) do
        if s[1] == SOUNDKIT[name] then return true end
    end
    return false
end
local function NoteRow(note)
    for _, row in ipairs(p.timeline.rows) do
        if row:IsShown() and row.item and row.item.note and (not note or row.item.note.id == note.id) then return row end
    end
end
local function Child(node, text)
    for _, c in ipairs(node and node.children or {}) do
        if c.text == text then return c end
    end
end
local LABEL = ns.UI.NoteSheet.Choices()[1].label

--------------------------------------------------------------------------
Section("the link on a note's sheet: only on a saved note, and as it stands")

Check(ns.UI.NoteSheet.Choices()[1] ~= nil and ns.UI.NoteSheet.Choices()[1].key == "card", "the card's choice registered")
UJ.EditNote(nil)
p.tabNote:GetScript("OnClick")(p.tabNote)
Check(sheet:IsShown(), "setup: a new note's sheet")
Check(not (Link() and Link():IsShown()), "a new note offered as a card")
Click(sheet.cancel)

local n = Note("Helped me with the Kodo.")
UJ.EditNote(n)
Check(sheet:IsShown() and sheet.editing == n, "setup: the note's sheet on the note")
Check(Link() and Link():IsShown(), "no link on a saved note")
Eq(Link():GetText(), LABEL, "its words")
Check(not Link().unavailable, "a note that fits offered greyed")
Check(Link().line:IsShown(), "its underline")
local dx = select(4, Link():GetPoint(1)) or 0
Check(Link().padAt and sheet.delete.padAt and Link().padAt[1] > sheet.delete.padAt[1], "not after Delete")
Check(Link().padAt[1] < sheet.cancel.padAt[1], "not before Cancel")
Link():GetScript("OnEnter")(Link())
Eq(GameTooltip.shown, true, "no tooltip")
Eq(GameTooltip.text, LABEL, "the tooltip not titled with the choice")
Link():GetScript("OnLeave")(Link())

-- Written in, the note no longer as saved: greyed, and why.
sheet.box:SetText("Helped me with the Kodo, twice.")
sheet.box:GetScript("OnTextChanged")(sheet.box, true)
Check(Link().unavailable, "changes not saved: still offered")
Eq(Link().why, "Save your changes to the note first.", "the reason")
Check(not Link().line:IsShown(), "greyed with its underline")
Click(Link())
Check(sheet:IsShown(), "a greyed link followed")
Check(not (CardSheet.View() and CardSheet.View():IsShown()), "a greyed link opened the form")
sheet.box:SetText("Helped me with the Kodo.")
sheet.box:GetScript("OnTextChanged")(sheet.box, true)
Check(not Link().unavailable, "back as saved: not offered again")
Click(sheet.cancel)

-- Too long for a card: greyed, its reason, never cut.
local long = Note(string.rep("word ", 40))
UJ.EditNote(long)
Check(Link().unavailable, "a note too long offered")
Eq(Link().why, Convert.WHY.long, "the long note's reason")
Click(sheet.cancel)

--------------------------------------------------------------------------
Section("the form filled from the note, on the book; Cancel back on the note")

UJ.EditNote(n)
mock.sounds = {}
Click(Link())
local form = CardSheet.View()
Check(form and form:IsShown(), "the form did not open")
Check(not sheet:IsShown(), "the note's sheet left under the form")
Eq(form:GetParent(), book, "the form not on the book")
Eq(CardSheet.Run(), nil, "the form scoped to a run")
Eq(form.kind, KIND, "not the free card")
local rows = Rows()
Eq(rows.text:Get(), "Helped me with the Kodo.", "the note's words")
Eq(#rows.people.people, 1, "who it is about")
Eq(rows.people.people[1].guid, A, "linked")
Eq(rows.icon:Get(), ns.NoteIcons.KEYS[1], "the icon not the new card's")
Check(rows.caption ~= nil, "a zone's note: the caption row")
Check(not form.remove:IsShown(), "Delete on a card not yet written")
Check(not form.another:IsShown(), "Choose another without a spot")
Eq(form.ringOn, nil, "a ring with no plate")
Check(form.preview:IsShown() and form.preview.rec and form.preview.rec.t == n.time, "the card beside it not at the note's time")
Click(form.cancel)
Check(not form:IsShown(), "Cancel left the form")
Check(sheet:IsShown() and sheet.editing and sheet.editing.id == n.id, "Cancel not back on the note")
Eq(Notes.Get(n.id).text, "Helped me with the Kodo.", "the note changed")
Eq(#(j.custom or {}), 0, "a card written on Cancel")
Eq(UJ.tab, "note", "the page left the note")

--------------------------------------------------------------------------
Section("Save: the card at the note's place and time, the note gone")

Click(Link())
rows = Rows()
rows.icon:Set("heart")
mock.sounds = {}
Click(form.save)
Check(not form:IsShown(), "Save left the form")
Check(Played("IG_WRITE_QUEST"), "no quill on Save")
Eq(Notes.Get(n.id), nil, "the note not gone")
local card = j.custom and j.custom[#j.custom]
Check(card and card.kind == KIND, "no card")
Eq(card.text, "Helped me with the Kodo.", "the card's words")
Eq(card.icon, "heart", "the form's icon")
Eq(card.t, t0 + 600, "not at the note's time")
Eq(card.x, 0.45, "not at the note's spot")
Check(not sheet:IsShown(), "the note's sheet back on a note gone")
Eq(sheet.editing, nil, "the sheet holds the note gone")
Eq(UJ.tab, "timeline", "the page not back on their story")
Eq(NoteRow(n), nil, "the note still on the timeline")
local slip = false
for _, line in ipairs(p.timeline.data or {}) do
    if line.aside and line.aside.of and line.aside.of.rec == card then slip = true end
end
Check(slip, "the card not on their timeline")

--------------------------------------------------------------------------
Section("the timeline: a left click opens the note, a right click its menu")

local m = Note("Fished off the pier.", t0 + 900)
ns.UI.RefreshJournal()
local row = NoteRow(m)
Check(row ~= nil, "setup: the note's line")
row:GetScript("OnMouseUp")(row, "LeftButton")
Check(sheet:IsShown() and sheet.editing == m, "a left click did not open the note")
Click(sheet.cancel)
row = NoteRow(m)
mock.contextMenu = nil
row:GetScript("OnMouseUp")(row, "RightButton")
Check(not sheet:IsShown(), "a right click opened the note")
local menu = mock.contextMenu
Check(Child(menu, "Change the note") ~= nil, "no Change in the menu")
local line = Child(menu, LABEL)
Check(line ~= nil and line.enabled ~= false, "the choice not in the menu, or greyed")
Check(type(line.tooltip) == "function", "the choice has no tooltip")
Check(mock.MenuClick("Change the note") and sheet:IsShown() and sheet.editing == m, "Change did not open the note")
Click(sheet.cancel)
NoteRow(m):GetScript("OnMouseUp")(NoteRow(m), "RightButton")
Check(mock.MenuClick(LABEL), "the choice not picked")
Check(form:IsShown(), "the menu's choice did not open the form")
Eq(Rows().text:Get(), "Fished off the pier.", "not the note's words")
Click(form.cancel)
Check(not sheet:IsShown(), "Cancel from the timeline laid the note's sheet")
Check(Notes.Get(m.id) ~= nil, "Cancel took the note")
NoteRow(m):GetScript("OnMouseUp")(NoteRow(m), "RightButton")
mock.MenuClick(LABEL)
Click(form.save)
Eq(Notes.Get(m.id), nil, "Save from the menu left the note")
Eq(NoteRow(m), nil, "the timeline not drawn again")

-- One that cannot: greyed in the menu, its tooltip saying why.
ns.UI.RefreshJournal()
NoteRow(long):GetScript("OnMouseUp")(NoteRow(long), "RightButton")
line = Child(mock.contextMenu, LABEL)
Eq(line and line.enabled, false, "a note too long not greyed in the menu")
local said = {}
line.tooltip({ SetText = function(_, t) said[#said + 1] = t end, AddLine = function(_, t) said[#said + 1] = t end })
Eq(said[2], Convert.WHY.long, "its tooltip does not say why")
Eq(mock.MenuClick(LABEL), false, "a greyed line picked")
Check(not form:IsShown(), "a greyed line opened the form")

--------------------------------------------------------------------------
Section("a dungeon's note: on the run's form, the caption left out")

local START = now - 3600
local bosses = ns.Dungeons.Bosses(36)
ns.Instances.New({ instanceID = 36, name = "The Deadmines", instanceType = "party",
    startedAt = START, endedAt = now - 600, bossesKilled = { bosses[1].name },
    members = { { guid = ns.ownGUID, first = "Me", level = 19 }, { guid = A, first = "Bram", level = 18 } },
    pulls = { { name = bosses[1].name, start = START + 600, stop = START + 700, killed = true } } })
local d = Notes.Add({ A }, "Pulled two packs at once.", { time = START + 1000,
    where = { zone = "The Deadmines", instanceID = 36, instanceType = "party" } })
ns.UI.RefreshJournal()
UJ.EditNote(d)
Click(Link())
Eq(Rows().caption, nil, "the caption row on a run's note")
Click(form.save)
Eq(Notes.Get(d.id), nil, "the dungeon's note not gone")

--------------------------------------------------------------------------
Section("the book shut with the form up: put away, the note as it was")

local k = Note("Kept as it was.", t0 + 1500)
ns.UI.RefreshJournal()
UJ.EditNote(k)
Click(Link())
Check(form:IsShown(), "setup: the form up")
book:Hide()
Check(not form:IsShown(), "the form outlived the book")
Check(Notes.Get(k.id) ~= nil and Notes.Get(k.id).text == "Kept as it was.", "the note not as it was")
ns.UI.ShowJournal()
ns.UI.SetJournalView("people")
ns.UI.SelectPerson(A)
Check(not form:IsShown(), "the form back with the book")

--------------------------------------------------------------------------
Section("the pad: Y on a note's line is its menu; A on the sheet's link")

mock.pad.ui, mock.pad.enabled, mock.pad.devices = true, true, { 1 }
mock.fire("GAME_PAD_ACTIVE_CHANGED", true)
local catcher = Pad.Catcher(book)
local function Press(key)
    mock.PadPress(catcher, key, true)
    return mock.PadPress(catcher, key, false)
end
local function Top() return Pad.Top() and Pad.Top().key end
local function At() return Pad.Top().focus:Current() end
local function Legend()
    local out = {}
    local s = Pad.Top()
    while s do
        for _, e in ipairs(s.legend and s.legend(s) or {}) do
            local key = type(e[1]) == "table" and e[1][1] or e[1]
            if out[key] == nil then out[key] = e[2] end
        end
        s = s.parent and Pad.Scope(s.parent)
    end
    return out
end
local function Wake(root)
    for _, child in ipairs({ root:GetChildren() }) do
        if child.recorded and child.recorded.toldShown == nil then child.shown = true end
        Wake(child)
    end
    Pad.Refresh()
end

ns.UI.RefreshJournal()
Wake(p)
Eq(Top(), "people", "setup: the People page's scope")
local key
for _, it in ipairs(Pad.Top().focus.groups.page.items) do
    if it.line and it.line.note and it.line.note.id == k.id then key = it.key end
end
Check(key and Pad.Top().focus:Focus(key, "page"), "setup: onto the note's line")
Eq(Legend().PAD1, "Change the note", "A's prompt on a note's line")
Eq(Legend().PAD4, "Open the menu", "Y's prompt on a note's line")
Press("PAD4")
Check(Pad.Menu.IsOpen(), "Y did not open the note's menu")
Eq(Top(), "menu", "the pad's menu has not the pad")
local texts = {}
for _, it in ipairs(Pad.Top().focus.groups.menu.items) do texts[#texts + 1] = it.element.text end
Eq(texts[1], "Change the note", "the menu's first line")
Eq(texts[2], LABEL, "the menu's choice")
Press("PADDDOWN")
Eq(At().element.text, LABEL, "down not onto the choice")
Press("PAD1")
Check(not Pad.Menu.IsOpen(), "the menu left up")
Check(form:IsShown(), "A on the choice did not open the form")
Eq(Top(), "cards", "the form's scope has not the pad")
Press("PAD2")
Check(not form:IsShown(), "B did not put the form away")
Eq(Top(), "people", "the People page's scope not back")
Eq(At().key, key, "the pad not back on the note's line")
Check(Notes.Get(k.id) ~= nil, "B took the note")

-- A greyed line: stood on for its tooltip, nothing for A.
for _, it in ipairs(Pad.Top().focus.groups.page.items) do
    if it.line and it.line.note and it.line.note.id == long.id then key = it.key end
end
Check(Pad.Top().focus:Focus(key, "page"), "setup: onto the long note's line")
Press("PAD4")
Check(Pad.Menu.IsOpen(), "Y did not open the long note's menu")
Press("PADDDOWN")
Eq(At().element.text, LABEL, "the greyed line not stood on")
Eq(Legend().PAD1, nil, "A offered on a greyed line")
Check(GameTooltip.shown, "the greyed line's tooltip not shown")
Press("PAD1")
Check(not form:IsShown(), "A on a greyed line opened the form")
Press("PAD2")
Check(not Pad.Menu.IsOpen(), "B did not put the menu away")

-- The note's sheet: its link found, A follows it; B on the form is Cancel,
-- the note's sheet back on the note.
UJ.EditNote(k)
Wake(sheet.sheet)
Eq(Top(), "note", "setup: the note's scope")
local it
for _, x in ipairs(Pad.Top().focus.groups.sheet.items) do if x.control == Link() then it = x end end
Check(it ~= nil, "the link not found on the sheet")
Check(Pad.Top().focus:Focus(it.key, "sheet"), "setup: onto the link")
Eq(Legend().PAD1, "Choose", "A's prompt on the link")
Press("PAD1")
Check(form:IsShown(), "A on the link did not open the form")
Eq(Top(), "cards", "the form's scope has not the pad")
Press("PAD2")
Check(sheet:IsShown() and sheet.editing and sheet.editing.id == k.id, "B not back on the note's sheet")
Eq(Top(), "note", "the note's scope not back")
-- A greyed link offers no A.
sheet.box:SetText("changed")
sheet.box:GetScript("OnTextChanged")(sheet.box, true)
Check(Pad.Top().focus:Focus(it.key, "sheet"), "setup: onto the greyed link")
Eq(Legend().PAD1, nil, "A offered on a greyed link")
Press("PAD1")
Check(not form:IsShown(), "A on a greyed link opened the form")

--------------------------------------------------------------------------
Section("with the Gamepad UI off, nothing of it is enabled")

mock.fire("GLOBAL_MOUSE_DOWN", "LeftButton")
mock.pad.ui = false
mock.fire("GAME_PAD_ACTIVE_CHANGED", false)
Pad.Refresh()
Check(not catcher:IsGamePadButtonEnabled(), "the catcher on with the Gamepad UI off")
