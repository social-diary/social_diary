-- A note made a card (Features/Note/Convert.lua): what is offered and why
-- not, the card written at the note's place and time with the note gone, a
-- dungeon's note on its run's way (Core/RunNotes.lua's InsertOnWay, Way) and
-- breaking out of it when moved.

local T = ...
local mock, F = T.mock, T.F
local Section, Check, Eq = T.Section, T.Check, T.Eq
local ns = T.Boot()
local SELF = F.SELF
local Notes, RunNotes, D, J = ns.Notes, ns.RunNotes, ns.Dungeons, ns.Journey
local Convert = ns.Note.Convert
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

local A, B = "Player-1-0AAAAAAA", "Player-1-0BBBBBBB"
for guid, name in pairs({ [A] = "Brannoc", [B] = "Wenna" }) do
    ns.db.characters[guid] = { guid = guid, names = { { first = name, surname = "" } } }
    ns.db.diary[guid] = { tags = {}, addedAt = now }
end

local function NoteAt(text, guids, opts)
    return Notes.Add(guids, text, opts)
end

--------------------------------------------------------------------------
Section("what is offered, and why not")

do
    local n = NoteAt("Helped me with the Kodo.", { A, B }, { time = t0 + 600,
        where = { zone = "Mulgore", mapID = MAP, x = 0.45, y = 0.55 } })
    local plan = Convert.Plan(n.id)
    Check(plan ~= nil, "a short note at a zone spot is offered")
    Eq(plan.zone.mapID, MAP, "its own map")
    Eq(plan.zone.x, 0.45, "its own spot")
    Eq(plan.zone.t, t0 + 600, "its own time")
    Eq(plan.fields.text, "Helped me with the Kodo.", "the note's words")
    Eq(#plan.fields.people, 2, "everyone it is about")
    Eq(plan.fields.people[1].name, "Brannoc", "by name")
    Eq(plan.fields.people[1].guid, A, "linked")
    Check(Convert.May(n.id), "May says yes")

    local long = NoteAt(string.rep("word ", 40), A, { time = t0 + 600, where = { mapID = MAP, x = 0.4, y = 0.6 } })
    local p, why = Convert.Plan(long.id)
    Eq(p, nil, "a note longer than a card is not offered")
    Eq(why, "long", "and says so")
    local may, said = Convert.May(long.id)
    Check(not may and said == Convert.WHY.long, "with the words for it")

    local mine = NoteAt("Four short\nlines\nof\nwriting.", A, { time = t0 + 600, where = { mapID = MAP, x = 0.4, y = 0.6 } })
    Check(Convert.Plan(mine.id) ~= nil, "more lines than the card's run on, and still fit")

    local theirs = NoteAt("Not mine.", A, { time = t0 + 600, where = { mapID = MAP, x = 0.4, y = 0.6 } })
    theirs.me = "Player-1-0ABCDEF0"
    Eq(select(2, Convert.Plan(theirs.id)), "other", "another character's note is not offered")

    local many = {}
    for i = 1, 5 do
        local g = "Player-1-0C00000" .. i
        ns.db.characters[g] = { guid = g, names = { { first = "P" .. i, surname = "" } } }
        ns.db.diary[g] = { tags = {}, addedAt = now }
        many[i] = g
    end
    local crowd = NoteAt("A big group.", many, { time = t0 + 600, where = { mapID = MAP, x = 0.4, y = 0.6 } })
    Eq(select(2, Convert.Plan(crowd.id)), "people", "more people than a card names is not offered")

    local road = NoteAt("No spot of its own.", A, { time = t0 + 900, where = { zone = "Mulgore" } })
    local rp = Convert.Plan(road.id)
    Check(rp ~= nil and rp.zone.x == 0.40 and rp.zone.y == 0.60, "no spot: where the road was then")

    local lost = NoteAt("Off the road.", A, { time = now - 60, where = { zone = "Mulgore" } })
    Eq(select(2, Convert.Plan(lost.id)), "place", "no spot and no road then: nowhere")

    Eq(select(2, Convert.Plan(99999)), "missing", "no note, nothing")
end

--------------------------------------------------------------------------
Section("saved: the card at the note's place and time, the note gone")

do
    local n = NoteAt("Fished off the pier.", { A }, { time = t0 + 1200,
        where = { zone = "Mulgore", mapID = MAP, x = 0.47, y = 0.52 } })
    local id = n.id
    local plan = Convert.Plan(id)
    local fields = { icon = "heart", text = plan.fields.text, people = plan.fields.people }
    local rec = Convert.Save(id, fields)
    Check(rec ~= nil, "a card is written")
    Eq(rec.kind, KIND, "a free card")
    Eq(rec.t, t0 + 1200, "at the note's time, not one read off the spot")
    Eq(rec.mapID, MAP, "on its map")
    Eq(rec.x, 0.47, "at its spot")
    Eq(rec.icon, "heart", "with the form's icon")
    Eq(rec.text, "Fished off the pier.", "the words")
    Eq(rec.people[1].guid, A, "the people linked")
    Eq(j.custom[#j.custom] == rec or j.custom[1] == rec, true, "on the road's cards")
    Eq(Notes.Get(id), nil, "the note is gone")
    Eq(Convert.Save(id, fields), nil, "and cannot be made twice")
end

--------------------------------------------------------------------------
Section("a dungeon's note: on its run's way, placed from its time")

do
    local bosses = D.Bosses(36)
    local B1, B2 = bosses[1], bosses[2]
    local START = now - 3600
    local visit = ns.Instances.New({ instanceID = 36, name = "The Deadmines", instanceType = "party",
        startedAt = START, endedAt = now - 600, bossesKilled = { B1.name, B2.name },
        members = { { guid = ns.ownGUID, first = "Me", level = 19 }, { guid = A, first = "Brannoc", level = 20 } },
        pulls = { { name = B1.name, start = START + 600, stop = START + 700, killed = true },
            { name = B2.name, start = START + 1500, stop = START + 1620, killed = true } } })

    local n = NoteAt("Pulled two packs at once.", A, { time = START + 1000,
        where = { zone = "The Deadmines", instanceID = 36, instanceType = "party" } })
    local plan = Convert.Plan(n.id)
    Check(plan and plan.run and plan.run.visit == visit, "goes on the run it was written in")
    local rec = Convert.Save(n.id, { text = plan.fields.text, people = plan.fields.people })
    Check(rec ~= nil, "a note on the run")
    Eq(rec.way, true, "on the way")
    Eq(rec.timed, true, "its time its own")
    Eq(rec.f, nil, "no spot")
    Eq(rec.t, START + 1000, "at the note's time")
    Eq(rec.caption, nil, "no caption on a run")
    Eq(rec.level, 19, "the character's level on the run")
    Eq(visit.custom[1], rec, "kept on the visit")
    Eq(Notes.Get(n.id), nil, "the note gone")
    Eq(RunNotes.On(visit, tonumber(B1.floor))[1], nil, "a caller with one floor never has it")
    Eq(#RunNotes.List(visit), 1, "but the map's list has it")

    local notes = ns.DungeonRun.Notes(visit)
    local leg = RunNotes.Way(visit, rec, notes)
    Check(leg and leg.after and leg.before, "between the kills")
    Eq(ns.Dungeons.Norm(leg.after.name), ns.Dungeons.Norm(B1.name), "after the first")
    Eq(ns.Dungeons.Norm(leg.before.name), ns.Dungeons.Norm(B2.name), "before the second")
    Check(leg.frac and leg.frac > 0 and leg.frac < 1, "part way along")

    local fight = NoteAt("Clutch heal on the boss.", A, { time = START + 650,
        where = { instanceID = 36, instanceType = "party" } })
    local frec = Convert.Save(fight.id, { text = "Clutch heal on the boss." })
    local at = RunNotes.Way(visit, frec, notes)
    Eq(at and at.boss and ns.Dungeons.Norm(at.boss), ns.Dungeons.Norm(B1.name), "in a boss's fight: at its face")

    Check(RunNotes.Move(visit, rec, { f = tonumber(B1.floor), x = 0.3, y = 0.4 }), "moved")
    local saved = visit.custom[#visit.custom] == rec and rec or rec
    Eq(saved.way, nil, "breaks out of the way")
    Eq(saved.f, tonumber(B1.floor), "takes its floor")
    Eq(saved.x, 0.3, "and its spot")
    Eq(saved.t, START + 1000, "keeps its own time")
    Eq(RunNotes.Way(visit, saved, notes), nil, "no longer placed from its time")

    local outside = NoteAt("A raid somewhere.", A, { time = START - 600,
        where = { instanceID = 36, instanceType = "party" } })
    local op = Convert.Plan(outside.id)
    Check(op == nil or op.zone ~= nil, "no run then: the road or nowhere, never a run")
end
