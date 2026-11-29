-- A note made a card (the user, 28 Nov 2026): a dated note about people
-- (Core/Notes.lua, the Remember this key's and the profile's "Add a note")
-- turned into a free card, which takes its place. The card names the same
-- people, so it is still on each of their pages, as the card's slip
-- (Features/Note/Timeline.lua); the note goes once the card is saved.
--
-- The card form (UI/Journey/CardSheet.lua) opens filled from the note; Save
-- there writes the card and takes the note out, Cancel leaves the note as it
-- was. Only a note that goes into a card whole is offered:
--
--   Convert.Plan(id)        what the card would be, or nil and why not:
--                           { note, fields = { text, people }, zone = { mapID,
--                           x, y, t } | run = { visit, t } }
--   Convert.Save(id, fields) the card written from `fields` (the form's), at
--                           the note's place and time, and the note gone;
--                           returns the card, or nil and why not
--
-- Why not (Convert.WHY, the words the greyed-out choice explains itself with):
--   "other"   written by another of the user's characters: a card goes on
--             one character's road, and is written by that character
--   "long"    longer than the card's words hold (Custom.TextFits)
--   "people"  about more people than a card names (its field's `count`)
--   "place"   nowhere to put it: no spot of its own on a zone map, the road
--             not kept then, and no run of the character's at the time
--
-- Where it goes: a note written in a dungeon on a run of the character's goes
-- on that run's map, on the way, placed from its time as a death on the way is
-- (Core/RunNotes.lua's InsertOnWay; moved, it breaks out). Anything else goes
-- on the road's zone plate: at the note's own spot where it kept one on a
-- zone's map, else where the road was at its time (as the plates already
-- place a note, Core/JourneyRecap.lua). Either way the card's time is the
-- note's, never one read off the spot.

local addonName, ns = ...

local L = ns.L
local Note = ns.Note

local Convert = {}
Note.Convert = Convert

Convert.WHY = {
    other = L["Another of your characters wrote this note. Only they can move it to their map."],
    long = L["Too long for a card on your map. Shorten the note first."],
    people = L["A card on your map names four people at most. Unlink some of them first."],
    place = L["There is nowhere on your map to put this note."],
}

local function PeopleField()
    local spec = ns.Custom.Spec(Note.KIND)
    for _, field in ipairs(spec and spec.fields or {}) do
        if field.type == "people" then return field end
    end
    return nil
end

-- Where a note goes on the zone plates: { mapID, x, y, t }, or nil.
local function ZoneSpot(note, j)
    local t = note.time
    if note.mapID and note.x and note.y and ns.ZoneOf and ns.ZoneOf(note.mapID) == note.mapID then
        return { mapID = note.mapID, x = note.x, y = note.y, t = t }
    end
    local seg, mapID, x, y = ns.Journey.At(j, t)
    if seg and mapID and x and y and ns.ZoneOf and ns.ZoneOf(mapID) == mapID then
        return { mapID = mapID, x = x, y = y, t = t }
    end
    return nil
end

function Convert.Plan(id)
    local note = ns.Notes.Get(id)
    if not note then return nil, "missing" end
    if note.me ~= ns.ownGUID then return nil, "other" end
    if not ns.Custom.TextFits(Note.KIND, "text", note.text) then return nil, "long" end

    local field = PeopleField()
    local guids = {}
    for guid in pairs(note.about or {}) do guids[#guids + 1] = guid end
    if #guids > ((field and field.count) or ns.Custom.PEOPLE_MOST) then return nil, "people" end
    local people = {}
    for _, guid in ipairs(guids) do
        people[#people + 1] = { name = ns.Characters.FullName(guid) or ns.Characters.Name(guid), guid = guid }
    end
    local function Name(p) return (p.name or p.guid):lower() end
    table.sort(people, function(a, b) return Name(a) < Name(b) end)

    local plan = { note = note, fields = { text = note.text, people = people } }
    local visit = note.instanceID and ns.RunNotes.RunAt(note.time, note.instanceID)
    if visit then
        plan.run = { visit = visit, t = note.time }
        return plan
    end
    local j = ns.Journey.Mine()
    plan.zone = j and ZoneSpot(note, j) or nil
    if not plan.zone then return nil, "place" end
    return plan
end

-- Whether note `id` may be made a card now, and the words why not.
function Convert.May(id)
    local plan, why = Convert.Plan(id)
    if plan then return true end
    return false, Convert.WHY[why]
end

function Convert.Save(id, fields)
    local plan, why = Convert.Plan(id)
    if not plan then return nil, why end
    local rec
    if plan.run then
        rec = ns.RunNotes.InsertOnWay(plan.run.visit, Note.KIND, fields, plan.run.t)
    else
        local z = plan.zone
        -- (a page one second long: Custom.Insert's time is then the note's)
        rec = ns.Custom.Insert(Note.KIND, fields, { mapID = z.mapID, x = z.x, y = z.y, from = z.t, to = z.t + 1 })
    end
    if not rec then return nil, "place" end
    ns.Notes.Delete(id)
    return rec
end

--------------------------------------------------------------------------
-- The choice on a note (UI/Paper/NoteSheet.lua's RegisterChoice): a link on
-- the note's sheet and a line of its menu on the timeline
--------------------------------------------------------------------------

-- The card form (UI/Journey/CardSheet.lua's OpenWith) filled from the plan,
-- laid on the book over the person's page; Save writes the card and takes
-- the note out (Save above), Cancel leaves the note as it was. A dungeon's
-- note leaves out what a run's card does (RunNotes.KINDS: the caption).
local function Choose(note, back, host)
    local plan = Convert.Plan(note.id)
    local CardSheet = ns.UI.YourDiary.CardSheet
    if not plan then return back(false) end
    local run = plan.run and ns.RunNotes.KINDS[Note.KIND]
    CardSheet.OpenWith(Note.KIND, {
        values = plan.fields, t = note.time, skip = run and run.skip or nil, hideWith = host,
        store = { Insert = function(_, fields) return Convert.Save(note.id, fields) end },
        onClose = back,
    })
end

ns.UI.NoteSheet.RegisterChoice("card", {
    label = L["Move it to your map"],
    tip = L["A card on your map replaces the note, where and when you wrote it."],
    may = function(note) return Convert.May(note.id) end,
    choose = Choose,
})
