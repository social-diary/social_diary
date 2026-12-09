-- A stranger's glimpse (the stranger-glimpse proposal, 5 Nov 2026): what
-- the diary has pencilled in about someone not in it (Core/Glimpse.lua),
-- the loose print on their page (Core/PersonPlate.lua's Glimpse), the page
-- itself on the People page's right page (UI/Journal/Glimpse.lua), the
-- routing every name goes through (SelectPerson, ToPerson), the way on
-- (adding them inks the page where it lies), and the strips that lead
-- there. On the Numa fixture of tests/journey_ui.lua, with Numa left out
-- of the diary and a group join at t0 + 5000. Construction and logic only:
-- how it looks is for the client.

local T = ...
local mock, F = T.mock, T.F
local Section, Check, Eq = T.Section, T.Check, T.Eq
local DAY = T.DAY
local ns = T.Boot()
local SELF = F.SELF

mock.now = 1791000000
local now = mock.now
SELF.level = 12
mock.SetUnit("player", SELF)

local function Any(list, pattern)
    for _, text in ipairs(list) do
        if text:find(pattern) then return true end
    end
    return false
end

-- A tooltip list's first fields, joined with "|".
local function Joined(list)
    local parts = {}
    for _, line in ipairs(list or {}) do parts[#parts + 1] = line[1] end
    return table.concat(parts, "|")
end

--------------------------------------------------------------------------
-- The fixture: Your Diary's road of journey_ui.lua, Numa never added.

local t0 = now - 3 * DAY
local N = F.FRIEND.guid
ns.Characters.Observe(N, { first = "Numa", surname = "Pompilius", level = 12, class = "DRUID", race = "Tauren",
    faction = "Horde" })
ns.db.characters[N].firstSeen = t0 + 300
ns.db.characters[N].lastSeen = t0 + 9000
-- Their first raw sighting is the first sighting itself, at level 10.
ns.db.sightings[N] = { { time = t0 + 300, last = t0 + 600, level = 10, mapID = 1412, x = 0.40, y = 0.60,
    subZone = "Red Rocks", me = SELF.guid } }

ns.db.journey[SELF.guid] = nil
local j = ns.Journey.Begin(SELF.guid, t0, 10, 1412)
local function Seg(seg) j.segments[#j.segments + 1] = seg end
Seg({ kind = "stop", from = t0, to = t0 + 1800, mapID = 1412, x = 0.40, y = 0.60, r = 50, seconds = 1800,
    act = { combat = 900 }, subZone = "Red Rocks", levelFrom = 10, levelTo = 10 })
Seg({ kind = "road", from = t0 + 1800, to = t0 + 2400, mapID = 1412, levelFrom = 10, levelTo = 11,
    pts = { 0.40, 0.60, 0.45, 0.55, 0.50, 0.50, 0.55, 0.52, 0.60, 0.45 } })
j.levels[11] = { at = t0 + 2100, mapID = 1412, x = 0.50, y = 0.50 }
Seg({ kind = "stop", from = t0 + 2400, to = t0 + 6000, mapID = 1412, x = 0.60, y = 0.45, r = 30, seconds = 3600,
    act = { resting = 1500 }, subZone = "Bloodhoof Village", levelFrom = 11, levelTo = 11 })
Seg({ kind = "flight", from = t0 + 6000, to = t0 + 6300, mapID1 = 1412, x1 = 0.60, y1 = 0.45,
    mapID2 = 1413, x2 = 0.50, y2 = 0.30, levelFrom = 11, levelTo = 11 })
Seg({ kind = "stop", from = t0 + 6300, to = t0 + 9900, mapID = 1413, x = 0.50, y = 0.30, r = 40, seconds = 3600,
    subZone = "The Crossroads", levelFrom = 11, levelTo = 12 })
ns.Journey.Touch()

-- What they did: grouped in Bloodhoof at t0 + 5000 (the hinge, 4,700 s on),
-- then a whisper, a trade, a word said and a whisper back, and an observed
-- level-up, which does not matter.
local rows = {
    { type = "group_join", time = t0 + 5000, me = SELF.guid, myLevel = 11, theirLevel = 11,
        zone = "Mulgore", mapID = 1412, x = 0.45, y = 0.55 },
    { type = "level_up", time = t0 + 5500, me = SELF.guid, context = { level = 12 } },
    { type = "whisper_in", time = t0 + 6500, me = SELF.guid, excerpt = "ty! inviting", zone = "The Barrens" },
    { type = "trade", time = t0 + 7000, me = SELF.guid, zone = "The Barrens", mapID = 1413, x = 0.5, y = 0.3,
        context = { gave = {}, got = {} } },
    { type = "say", time = t0 + 8000, me = SELF.guid, excerpt = "hello", zone = "The Barrens", mapID = 1413 },
    { type = "whisper_out", time = t0 + 9000, me = SELF.guid, excerpt = "see you", zone = "The Barrens" },
}
ns.db.interactions[N] = rows
ns.TouchSeen()

--------------------------------------------------------------------------
Section("Recap.Hinge: what made them matter, and Matters reads through it")

local R = ns.JourneyRecap
local ctx = { diary = ns.db.diary, interactions = ns.db.interactions, characters = ns.db.characters }
local hinge, at, how = R.Hinge(N, ctx)
Eq(hinge, rows[1], "the hinge is not the group join")
Eq(at, t0 + 5000, "the hinge's time")
Eq(how, "row", "the hinge is not a row")
Eq(R.Matters(N, ctx), at, "Matters does not read through Hinge")
local first = R.FirstSightingOf(N, now)
Check(first and first.t == t0 + 300 and first.subZone == "Red Rocks", "the plate's first sighting is not Numa's")

--------------------------------------------------------------------------
Section("Glimpse.Of: first seen, the hinge, after that, seen, until")

local G = ns.Glimpse
local g = G.Of(N, now)
Check(g ~= nil, "Numa has no glimpse")
Eq(g.name, "Numa Pompilius", "the glimpse's name")
Eq(g.first.t, t0 + 300, "first seen")
Eq(g.first.subZone, "Red Rocks", "first seen at Red Rocks")
Eq(g.first.mapID, 1412, "first seen in Mulgore")
Eq(g.first.level, 10, "your level at the first sighting")
Eq(g.first.theirLevel, 10, "their level at the first sighting (the first raw row)")
Eq(g.hinge, rows[1], "the glimpse's hinge is not the group join")
Eq(g.hinge.time - g.first.t, 4700, "the hinge is not 4,700 s on")
Check(g.featured and g.featured.kind == "row" and g.featured.row == rows[1], "featured does not wrap the hinge row")
Eq(#g.after, 3, "after that: three lines at most")
Check(g.after[1] and g.after[1].kind == "row" and g.after[1].row == rows[6], "after that is not newest first")
Check(g.after[3] and g.after[3].kind == "row" and g.after[3].row == rows[4], "after that's third line")
Eq(g.afterAllLater, true, "everyday hinge: after items are not all later")
Eq(g.more, 1, "the rest is not counted")
for _, item in ipairs(g.after) do Check(item.kind ~= "row" or item.row.type ~= "level_up", "an observed row is in after that") end
Check(g.seen and g.seen.days == 1 and g.seen.since == t0 + 300, "the sightings' summary")
Check(g.lastSeen and g.lastSeen.time == t0 + 600 and g.lastSeen.mapID == 1412 and g.lastSeen.subZone == "Red Rocks",
    "g.lastSeen did not fall back to Sightings.Latest")
-- Newest wins between record.seen and Sightings.Latest.
ns.db.characters[N].seen = { time = t0 + 7500, zone = "The Barrens", mapID = 1413, x = 0.50, y = 0.30 }
Eq(G.Of(N, now).lastSeen.time, t0 + 7500, "newer record.seen did not beat Sightings.Latest")
ns.db.characters[N].seen = { time = t0 + 400, zone = "Mulgore", mapID = 1412, x = 0.40, y = 0.60 }
Eq(G.Of(N, now).lastSeen.time, t0 + 600, "newer Sightings.Latest did not beat older record.seen")
ns.db.characters[N].seen = nil
Eq(g["until"], t0 + 9000 + ns.BufferDays() * DAY, "until is not the latest row or sighting plus the buffer")
Eq(G.Until(N), g["until"], "Glimpse.Until")
-- A sighting later than every row moves it.
ns.db.sightings[N][2] = { time = t0 + 9500, last = t0 + 9800, mapID = 1413, me = SELF.guid }
Eq(G.Until(N), t0 + 9800 + ns.BufferDays() * DAY, "a later sighting does not move until")
table.remove(ns.db.sightings[N], 2)

-- Nobody's glimpse: your own character, a diary entry, no record.
Eq(G.Of(SELF.guid), nil, "your own character has a glimpse")
Eq(G.Of("Player-0000-NOBODY01"), nil, "no record has a glimpse")
local B = F.STRANGER.guid
ns.Characters.Observe(B, { first = "Bram", surname = "Redfen", level = 11, faction = "Horde" })
ns.Diary.Add(B, { source = "test" })
Eq(G.Of(B), nil, "a diary entry has a glimpse")
ns.Diary.Remove(B, "keep")
Check(G.Of(B) ~= nil, "someone removed with their history kept has no glimpse")
Eq(G.Of(B).hinge, nil, "a thin glimpse has a hinge")

-- Trimmed past MAX_ROWS from the front (Interactions.Add drops a
-- stranger's oldest): the hinge moves to the next row that matters.
local trimmed = table.remove(ns.db.interactions[N], 1)
local moved = G.Of(N)
Eq(moved.hinge, rows[2], "trimmed, the hinge did not move on")
Eq(moved.hinge.type, "whisper_in", "trimmed, the hinge is not the whisper")
table.insert(ns.db.interactions[N], 1, trimmed)
Eq(G.Of(N).hinge, rows[1], "the group join is not the hinge again")

--------------------------------------------------------------------------
Section("where adding them says they were met (decision 2)")

local where = G.Where(g)
Eq(where.zone, "Mulgore", "the hinge row's zone")
Eq(where.mapID, 1412, "the hinge row's map")
Eq(where.x, 0.45, "the hinge row's x")
-- A row with a zone but no spot: placed by the route at its time.
local loose = { type = "say", time = t0 + 7000, me = SELF.guid, zone = "The Barrens" }
local w2 = G.Where({ hinge = loose })
Eq(w2.zone, "The Barrens", "a zone-only row keeps its zone")
Eq(w2.mapID, 1413, "a zone-only row is not placed by the route")
Eq(w2.x, 0.50, "a zone-only row's x from the route")
-- Inside an instance: the zone alone, never the route.
local inside = G.Where({ hinge = { type = "say", time = t0 + 7000, me = SELF.guid, zone = "Wailing Caverns",
    instanceID = 43 } })
Eq(inside.zone, "Wailing Caverns", "an instance's zone")
Eq(inside.x, nil, "an instance row was placed")
-- No place at all, through a loading screen: the route; off it, nothing
-- (Diary.Add takes ns.Where()).
local w3 = G.Where({ hinge = { type = "say", time = t0 + 300, me = SELF.guid } })
Eq(w3.mapID, 1412, "a placeless row is not placed by the route")
Eq(G.Where({ hinge = { type = "say", time = now + DAY, me = SELF.guid } }), nil, "a row off every road was placed")
Eq(G.Where({}), nil, "no hinge has a place")

--------------------------------------------------------------------------
Section("PersonPlate.Glimpse: the print")

local pick = ns.PersonPlate.Glimpse(N, g)
Check(pick ~= nil, "Numa's glimpse has no print")
Eq(pick.mapID, 1412, "the print is not of Mulgore")
Eq(pick.x, 0.40, "the print is not centred on the first sighting")
Eq(pick.t, t0 + 300, "the print's time")
Check(pick.firstSpot and pick.firstSpot.mapID == 1412 and pick.firstSpot.x == 0.40, "firstSpot is not on the print")
Check(pick.featured and pick.featured.kind == "row" and pick.featured.row == rows[1], "featured is not on the print")
Check(pick.hinge and pick.hinge.mapID == 1412 and pick.hinge.x == 0.45, "the hinge is not among its marks")
Check(pick.road and pick.road.from == t0 + 300 and pick.road.to == t0 + 5000 and pick.road.me == SELF.guid,
    "the road's times")
Eq(ns.PersonPlate.Glimpse(N, g), pick, "the print is not cached")
-- First seen where no road was: no print.
local O = "Player-0000-OFFROAD1"
ns.Characters.Observe(O, { first = "Ferro", surname = "Vane", level = 20, faction = "Horde" })
ns.db.characters[O].firstSeen = now + 2 * DAY
Eq(ns.PersonPlate.GlimpsePick(O, G.Of(O)), nil, "a sighting off every road has a print")

--------------------------------------------------------------------------
Section("the words")

local PT = ns.UI.PersonText
local GW = PT.GLIMPSE
local h1, l1, s1 = PT.GlimpseFirst(g.first, now)
Eq(h1, "First seen", "note 1's heading")
Eq(l1, "Red Rocks, Mulgore", "note 1's line")
Check(s1:find("^on %d+ %a+ at %d%d:%d%d$"), "note 1's sub line: " .. tostring(s1))
Eq(GW.mine, "you at level %d", "GW.mine should clarify whose level")
Eq(GW.theirs, "they at level %d", "GW.theirs should clarify whose level")
local _, _, sFirstMine = PT.GlimpseFirst({ t = t0 + 300, level = 10 }, now)
Eq(sFirstMine, "you at level 10", "GlimpseFirst without a place uses GW.mine")
local h2, l2, s2, long2 = PT.GlimpseHinge(g.hinge, g.first, true, now, N)
Eq(h2, "1 h 18 min later", "note 2's heading")
Eq(l2, "Grouped", "note 2's line is not the row's own words")
Eq(s2, "you at level 11, they at 11", "note 2's sub line on the print")
Eq(long2, nil, "on the print, no place joined")
local _, _, sMine = PT.GlimpseHinge({ type = "group_join", time = t0 + 5000, me = SELF.guid, myLevel = 11 },
    g.first, true, now, N)
Eq(sMine, "you at level 11", "GlimpseHinge with only myLevel")
local _, _, sTheirs = PT.GlimpseHinge({ type = "group_join", time = t0 + 5000, me = SELF.guid, theirLevel = 14 },
    g.first, true, now, N)
Eq(sTheirs, "they at level 14", "GlimpseHinge with only theirLevel")
local _, _, s3, long3 = PT.GlimpseHinge(rows[3], g.first, false, now, N)
Eq(s3, "you were in The Barrens", "a whisper off the print places only you")
Eq(long3, nil, "a whisper with no levels has levels joined")
local _, _, s4 = PT.GlimpseHinge(rows[4], g.first, false, now, N)
Eq(s4, "in The Barrens", "a trade off the print was not beside you")
Eq(PT.GlimpseAfter(t0, t0 + 30, now), "Moments later", "within a minute")
Eq(PT.GlimpseAfter(t0 + 5000, t0, now), "1 h 23 min earlier", "the hinge first is not mirrored")
Eq(PT.GlimpseAfter(ns.DayStart(t0) + 3600, ns.DayStart(t0) + DAY + 20 * 3600, now), "The next day", "the next day")
Eq(PT.GlimpseAfter(ns.DayStart(t0), ns.DayStart(t0) + 5 * DAY, now), "5 days later", "days later")
Eq(PT.GlimpseMore(6), "and 6 more", "the ledger's more")
local seenNuma = PT.GlimpseSeen(g, now)
Check(seenNuma:find("^Last seen ") and seenNuma:find("Red Rocks, Mulgore%.$"),
    "Numa's seen line did not fall back to Sightings.Latest: " .. tostring(seenNuma))
Eq(PT.GlimpseSeen(G.Of(O, now), now), "Not seen nearby yet.",
    "never seen nearby (no record.seen and no sightings)")
local fname, _, fwords, flink = PT.GlimpseFoot(g, "Numa", "30 days", now)
Check(fname:find("^Pencilled in until %d+ %a+"), "the foot strip's name: " .. fname)
Eq(fwords, "Strangers are forgotten after 30 days. Once in your diary, all of this is kept for good.",
    "the foot strip's words")
Eq(flink, "Add Numa to your diary", "the foot strip's link")
-- Someone an import keeps (Glimpse.Of's `kept`, no `until`): kept, not
-- pencilled in until a day; no short form; the kept words; the same link.
local kg = {}
for k, v in pairs(g) do kg[k] = v end
kg.kept, kg["until"] = true, nil
local kname, kshort, kwords, klink = PT.GlimpseFoot(kg, "Numa", "30 days", now)
Eq(kname, GW.kept, "a kept person's foot strip name")
Eq(kshort, nil, "a kept person's foot strip has a short form")
Eq(kwords, GW.keptWords, "a kept person's foot strip words")
Eq(klink, flink, "a kept person's foot strip link")
-- Without `kept`, as before.
local again = { PT.GlimpseFoot(g, "Numa", "30 days", now) }
Eq(again[1], fname, "the foot strip's name changed without kept")
Eq(again[3], fwords, "the foot strip's words changed without kept")
Eq(Joined(PT.GlimpseTip("Numa Pompilius")), "Numa Pompilius|" .. GW.notYet .. "|" .. GW.click, "the strip's tooltip")

--------------------------------------------------------------------------
Section("Your Diary: a stranger's strip and hindsight line lead to the glimpse")

ns.UI.ShowJournal()
ns.UI.SetJournalView("people")
ns.UI.SetJournalView("journey")
local J = ns.UI.Journal
local book = _G.SocialDiaryJournalFrame
local glimpse = book.glimpse
Check(glimpse and glimpse.frame, "the People page has no glimpse")
Eq(ns.Diary.Count(), 0, "setup: the diary is not empty")
local page = ns.UI.JourneyPage()
local function RowFor(test)
    for _, row in ipairs(page.entries.rows) do
        if row:IsShown() and row.item and test(row.item) then return row end
    end
    return nil
end
for i, e in ipairs(page.recap.entries) do
    if e.level == 10 then
        page.entries:SetOffset(page.rubrics[i] - 1)
        RowFor(function(item) return item.title and item.entry == i end):Click()
    end
end
-- The hindsight line: its words as they were, the name a link to her.
local later
for _, item in ipairs(page.items) do
    if item.later and item.later.guid == N then later = item end
end
Check(later ~= nil, "Numa's hindsight line is not on level 10")
Check(later.text:find("^You first saw Numa in Mulgore%."), "the hindsight line's words: " .. later.text)
Check(later.linked and later.linked:find("|Hsdperson:" .. N .. "|h", 1, true), "the hindsight name is not a link")
-- Her strip in the margin: plain ink, a link, the stranger's tooltip.
local numa
for i = 1, page.notePool.used do
    local note = page.notePool[i]
    if note:IsShown() and note.guid == N then numa = note end
end
Check(numa ~= nil, "Numa has no strip in the margin")
Check(numa.note.plain, "a stranger's margin strip is not in plain ink")
Eq(numa.name.recorded.calls.SetTextColor[1], ns.Style.INK[1], "a stranger's margin name is not in plain ink")
Eq(Joined(numa.tip()), "Numa Pompilius|" .. ns.UI.PersonText.GLIMPSE.notYet .. "|"
    .. ns.UI.PersonText.GLIMPSE.click, "a stranger's margin strip's tooltip")
numa.link.scripts.OnClick(numa.link)
Eq(J.glimpse, N, "her strip's click did not open her glimpse")
Eq(ns.UI.JournalView(), "people", "her strip's click did not turn to People")

--------------------------------------------------------------------------
Section("an empty diary: the welcome's left page, the glimpse on the right")

ns.UI.SetJournalView("journey")
Eq(J.glimpse, nil, "Your Diary kept the glimpse")
ns.UI.YourDiary.ToPerson(N)
Eq(ns.UI.JournalView(), "people", "Numa's name did not turn to People")
Eq(J.selected, nil, "a stranger is selected")
Eq(J.glimpse, N, "Numa's glimpse is not open")
Check(glimpse:IsShown(), "the glimpse is not shown")
Check(not book.profile:IsShown(), "the profile shows for a stranger")
Check(not book.emptyProfile:IsShown(), "Choose someone shows under the glimpse")
Check(book.welcome:IsShown(), "the welcome's left page is gone")
Check(not book.welcome.strip:IsShown(), "the welcome's right strip shows under the glimpse")

--------------------------------------------------------------------------
Section("the page, pencilled in")

Eq(glimpse.name:GetText(), "Numa Pompilius", "the name in pencil")
Eq(glimpse.nameFont, "pencilName", "a short name stepped down")
Check(glimpse.who:GetText():find("Level 12") and glimpse.who:GetText():find("Tauren"), "the who line: "
    .. glimpse.who:GetText())
Check(not glimpse.who:GetText():find("Horde"), "your own faction is on the who line")
Check(glimpse.plated, "the print is not laid")
Eq(glimpse.print.slot, ns.UI.PersonPlate.LOOSE, "the print is not lying loose")
Eq(glimpse.print.counts.corners, 0, "the loose print has photo corners")
Eq(glimpse.print.counts.glue, 0, "the loose print is glued")
Check(glimpse.print.counts.shadow > 0, "the loose print casts no shadow")
Eq(glimpse.print.leans, nil, "the loose print leans in")
Eq(glimpse.print.onClick, nil, "the loose print opens something")
Eq(glimpse.first.heading:GetText(), "FIRST SEEN", "note 1's heading in capitals")
Eq(glimpse.first.line:GetText(), "Red Rocks, Mulgore", "note 1's line")
Eq(glimpse.hinge.heading:GetText(), "1 H 18 MIN LATER", "note 2's heading")
Eq(glimpse.hinge.line:GetText(), "Grouped", "note 2's line")
Check(glimpse.print:MarkOf("first") ~= nil, "the first sighting has no mark on the print")
Check(glimpse.print.links.first.drawn > 0, "note 1 has no leader")
Check(glimpse.print:MarkOf("hinge") ~= nil and glimpse.print.links.hinge.drawn > 0, "note 2 has no leader")
Eq(glimpse.ledgerHeading:GetText(), "AFTER THAT", "the ledger's heading")
Check(glimpse.ledgerHeading:IsShown(), "the ledger is not shown")
Check(glimpse.rows[1].words:GetText():find("^You whispered"), "the ledger's first line: "
    .. glimpse.rows[1].words:GetText())
Eq(glimpse.rows[1].day:GetText(), glimpse.rows[1].day:GetText():upper(), "the ledger's day is not in capitals")
Check(glimpse.more:IsShown() and glimpse.more:GetText():find("^and %d more$"), "the ledger's more")
Check(glimpse.seen:GetText():find("%.$"), "the seen line is not a sentence")
Check(not glimpse.seen:GetText():find("Not seen nearby yet", 1, true),
    "Numa's seen line contradicted her sighting: " .. tostring(glimpse.seen:GetText()))
local strip = glimpse.strip
Check(strip:IsShown(), "the foot strip is not taped on")
Check(strip.note.name:find("^Pencilled in until "), "the foot strip's name")
Eq(strip.note.foot.text, "Add Numa to your diary", "the foot strip's link")
Check(strip.note.foot.arrow, "the foot strip's link has no arrow")
Eq(strip.note.seed, "glimpse:" .. N, "the foot strip is not seeded per person")
local sx, sy, sw, sh = unpack(strip.box)
Check(sx + sw <= 452.5, "the foot strip runs past its right edge: " .. (sx + sw))
Check(sy >= 400, "the foot strip stands above the page's last line")
Check(sy + sh <= J.BOOK.RIGHT_H, "the foot strip runs off the page: " .. (sy + sh))
-- The hinge's line keeps all of itself in its tooltip.
Check(glimpse.hinge.hover:IsShown() and Joined(glimpse.hinge.hover.tip()) == "Grouped", "note 2's tooltip")
-- Nothing on it is a link but the strip's: the print and the notes open
-- nothing.
Check(not glimpse.print.clip:IsMouseClickEnabled(), "the print takes the mouse")

--------------------------------------------------------------------------
Section("the page, for someone an import keeps")

-- Core/Glimpse.lua asks the import store (ns.Import.KeepsPerson) as it
-- reads; stubbed here for Numa alone, then put back.
Check(ns.Import and ns.Import.KeepsPerson, "setup: the import store")
local keeps = ns.Import.KeepsPerson
ns.Import.KeepsPerson = function(guid) return guid == N or keeps(guid) end
Eq(G.Until(N), nil, "Glimpse.Until for someone an import keeps")
Check(G.Of(N, now).kept, "Glimpse.Of does not say kept")
ns.UI.RefreshJournal()
Eq(glimpse.strip.note.name, GW.kept, "the foot strip of someone kept does not say kept")
ns.Import.KeepsPerson = keeps
ns.UI.RefreshJournal()
Check(glimpse.strip.note.name:find("^Pencilled in until "), "the foot strip not pencilled again once not kept")

--------------------------------------------------------------------------
Section("the leaf and its life")

-- The leaf: a glimpse takes none (decision 1, the simplest that breaks
-- nothing): People's own, nobody's page given out for it.
Eq(J.Page("people").leaves(), nil, "a glimpse took a leaf")
ns.UI.SetJournalView("journey")
Eq(J.glimpse, nil, "turning to Your Diary kept the glimpse")
Check(not glimpse:IsShown() or not book.views.people:IsShown(), "the glimpse shows on another page")
ns.UI.SetJournalView("people")
Eq(J.glimpse, nil, "turning back reopened the glimpse")
Check(not glimpse:IsShown(), "the glimpse is still shown without J.glimpse")
ns.UI.SetJournalView("journey")
ns.UI.YourDiary.ToPerson(N)
Eq(J.glimpse, N, "the glimpse did not open again")
book:Hide()
Eq(J.glimpse, nil, "closing the book kept the glimpse")
ns.UI.ShowJournal()
ns.UI.SetJournalView("journey")
-- A GUID with no record turns nothing.
ns.UI.YourDiary.ToPerson("Player-0000-NOBODY01")
Eq(ns.UI.JournalView(), "journey", "a name with nothing behind it turned the book")
Eq(J.Route("Player-0000-NOBODY01"), nil, "a GUID with no record has a route")
Eq(J.Route(N), "glimpse", "a stranger's route")
Eq(ns.UI.SelectPerson("Player-0000-NOBODY01"), nil, "SelectPerson routed nobody")
-- ShowJournal on a stranger opens their glimpse.
ns.UI.ShowJournal(N)
Eq(J.glimpse, N, "ShowJournal on a stranger did not open their glimpse")
Eq(J.selected, nil, "ShowJournal selected a stranger")

--------------------------------------------------------------------------
Section("the way on: the foot link adds them, and the page becomes theirs")

strip.foot:Click()
local entry = ns.Diary.Get(N)
Check(entry ~= nil, "the foot link did not add Numa")
Eq(entry.addedContext.source, "journey", "the add's source")
Eq(entry.addedContext.zone, "Mulgore", "the add is not at the hinge's place")
Eq(entry.addedContext.mapID, 1412, "the add's map")
Eq(entry.addedContext.x, 0.45, "the add's x")
Eq(J.selected, N, "Numa is not selected once added")
Eq(J.glimpse, nil, "the glimpse stayed open once added")
Check(book.profile:IsShown(), "her page is not shown")
Check(not glimpse:IsShown(), "the glimpse still shows over her page")
Check(not book.welcome:IsShown(), "the welcome still shows with someone in the diary")
local listed = false
for _, row in ipairs(book.people.rows) do
    if row:IsShown() and row.item and row.item.guid == N then listed = row.selected:IsShown() end
end
Check(listed, "her row on the list is not selected")

--------------------------------------------------------------------------
Section("removed with the history kept: back to the glimpse (decision 3)")

ns.Diary.Remove(N, "keep")
ns.UI.RefreshJournal()
Eq(J.selected, nil, "removed, she is still selected")
Eq(J.glimpse, N, "removed, her page did not fall back to the glimpse")
Check(glimpse:IsShown() and not book.profile:IsShown(), "removed, the glimpse does not show")
-- Added through the entry sheet's Done (any path that fires
-- SD_DIARY_CHANGED) while the glimpse lies open: the same promotion.
ns.Diary.Add(N, { source = "test" })
ns.Fire("SD_DIARY_CHANGED")
Eq(J.selected, N, "added elsewhere, the glimpse did not become her page")
Check(book.profile:IsShown() and not glimpse:IsShown(), "added elsewhere, her page is not shown")
-- Deleted outright: nobody, "Choose someone" (the diary not empty).
ns.Characters.Observe(B, { first = "Bram", surname = "Redfen", level = 11, faction = "Horde" })
ns.Diary.Add(B, { source = "test" })
ns.Diary.Remove(N, "purge")
ns.UI.RefreshJournal()
Eq(J.glimpse, nil, "deleted, a glimpse is open")
Eq(G.Of(N), nil, "deleted, a glimpse is read")
Check(book.emptyProfile:IsShown(), "deleted, the page is not Choose someone")
ns.UI.YourDiary.ToPerson(N)
Check(book.emptyProfile:IsShown() and not glimpse:IsShown(), "a forgotten name opened something")

--------------------------------------------------------------------------
Section("the strips: plain ink to a glimpse, strong ink to a page")

local parent = CreateFrame("Frame", nil, UIParent)
local s1s = ns.UI.PaperStrip(parent)
s1s:SetNote({ name = "with Ferro", guid = O, plain = true, onClick = function() end })
local INK, STRONG = ns.Style.INK, ns.Style.INK_STRONG
Eq(s1s.name.recorded.calls.SetTextColor[1], INK[1], "a stranger's name is not in plain ink")
Check(s1s.link:IsMouseClickEnabled(), "a stranger's strip does not take the mouse")
s1s.link.scripts.OnEnter(s1s.link)
Check(s1s.underline:IsShown(), "a stranger's strip does not underline under the mouse")
s1s.link.scripts.OnLeave(s1s.link)
local s2s = ns.UI.PaperStrip(parent)
s2s:SetNote({ name = "with Bram", guid = B, onClick = function() end })
Eq(s2s.name.recorded.calls.SetTextColor[1], STRONG[1], "a diary person's name is not in strong ink")

-- The witness card's line for a stranger, and for a diary person.
local card = ns.Witnesses.Card.New(parent)
local w = { kind = "helped", type = "tried_to_help", guid = O, t = now - 600, others = 0,
    creature = { npcID = 448, name = "Hogger", rank = "rare" }, mark = { 100, 100 }, death = { t = now - 600 } }
card:SetWitness(w, "test", now, O, function() end)
local said = card.tip()
Eq(said[#said][1], GW.click, "the witness card's line for a stranger")
w.guid = B
card:SetWitness(w, "test", now, B, function() end)
said = card.tip()
Eq(said[#said][1], "Click to open their page in the diary", "the witness card's line for a diary person")

--------------------------------------------------------------------------
Section("Flat paper only: the print straight and unshadowed, the strip square")

ns.SetSetting("flatSheets", true)
ns.UI.SetJournalView("journey")
ns.UI.YourDiary.ToPerson(O)
Eq(J.glimpse, O, "Ferro's glimpse did not open")
Check(not glimpse.plated, "a glimpse off every road has a print")
Check(glimpse.first.heading:IsShown(), "a thin glimpse's first note is gone")
Check(strip:IsShown() and strip.flat, "laid flat, the strip is not flat")
ns.UI.YourDiary.ToPerson(nil)
ns.Characters.Observe(N, { first = "Numa", surname = "Pompilius", level = 12, class = "DRUID", faction = "Horde" })
ns.db.characters[N].firstSeen = t0 + 300
ns.db.interactions[N] = { rows[1] }
ns.TouchSeen()
ns.UI.SetJournalView("journey")
ns.UI.YourDiary.ToPerson(N)
Eq(J.glimpse, N, "Numa's glimpse did not open laid flat")
Check(glimpse.plated, "laid flat, the print is gone")
Eq(glimpse.print.turn, 0, "laid flat, the print is turned")
Eq(glimpse.print.counts.shadow, 0, "laid flat, the print casts a shadow")
Eq(glimpse.ledgerHeading:IsShown(), false, "nothing after the hinge, and a ledger")
ns.SetSetting("flatSheets", false)

--------------------------------------------------------------------------
Section("v2: dungeon visit on a stranger, doorway leader, headline priority, imported")

do
    local tD = t0 + DAY
    local dur = 53 * 60
    -- Extend SELF's journey: Mulgore stop, Wailing Caverns run (The Barrens
    -- door), and a stop outside the entrance afterwards.
    Seg({ kind = "stop", from = tD, to = tD + 600, mapID = 1412, x = 0.42, y = 0.58, r = 40, seconds = 600,
        subZone = "Bloodhoof Village", levelFrom = 12, levelTo = 12 })
    Seg({ kind = "dungeon", from = tD + 1200, to = tD + 1200 + dur, mapID = 1413, x = 0.46, y = 0.36,
        name = "Wailing Caverns", instanceID = 43, instanceType = "party", seconds = dur,
        levelFrom = 12, levelTo = 12 })
    Seg({ kind = "stop", from = tD + 1200 + dur, to = tD + 1200 + dur + 600, mapID = 1413, x = 0.47, y = 0.37,
        r = 40, seconds = 600, subZone = "Lushwater Oasis", levelFrom = 12, levelTo = 12 })
    ns.Journey.Touch()

    local D = "Player-0000-DUNG0001"
    ns.Characters.Observe(D, { first = "Soren", surname = "Alder", level = 18, class = "WARRIOR",
        race = "Tauren", faction = "Horde" })
    ns.db.characters[D].firstSeen = tD + 100
    ns.db.characters[D].lastSeen = tD + 1200 + dur + 120
    ns.db.characters[D].seen = nil
    ns.db.sightings[D] = {
        { time = tD + 100, last = tD + 200, level = 18, mapID = 1412, x = 0.42, y = 0.58,
            subZone = "Bloodhoof Village", me = SELF.guid },
        { time = tD + 1200 + dur + 60, last = tD + 1200 + dur + 120, level = 18, mapID = 1413, x = 0.47, y = 0.37,
            subZone = "Lushwater Oasis", me = SELF.guid },
    }
    local joinD = { type = "group_join", time = tD + 140, me = SELF.guid, myLevel = 12, theirLevel = 18,
        zone = "Mulgore", mapID = 1412, x = 0.42, y = 0.58 }
    ns.db.interactions[D] = { joinD }

    local v1 = ns.Instances.New({
        me = SELF.guid, instanceID = 43, name = "Wailing Caverns", instanceType = "party",
        startedAt = tD + 1200, endedAt = tD + 1200 + dur,
        members = { { guid = D, first = "Soren", surname = "Alder", class = "WARRIOR", level = 18 } },
        bossesKilled = { "Lady Anacondra", "Lord Cobrahn", "Lord Pythas", "Lord Serpentis",
            "Verdan the Everliving", "Mutanus the Devourer" },
        bossTotal = 8, deaths = 1, wipes = 0,
    })
    ns.TouchSeen()

    -- Core: Glimpse.Of picks the visit as featured, puts group_join in after,
    -- marks afterAllLater false, and resolves lastSeen from Sightings.Latest.
    local gd = G.Of(D, now)
    Check(gd ~= nil, "dungeon stranger has no glimpse")
    Check(gd.featured and gd.featured.kind == "visit" and gd.featured.visit == v1,
        "Glimpse.Of did not pick the live dungeon visit as featured")
    Eq(gd.hinge, joinD, "hinge is not still the first matters row")
    Eq(#gd.after, 1, "earlier group_join is not in g.after")
    Check(gd.after[1] and gd.after[1].kind == "row" and gd.after[1].row == joinD,
        "g.after[1] is not the group_join item")
    Eq(gd.afterAllLater, false, "earlier group_join did not set afterAllLater to false")
    Check(gd.lastSeen and gd.lastSeen.time == tD + 1200 + dur + 120 and gd.lastSeen.mapID == 1413
        and gd.lastSeen.subZone == "Lushwater Oasis", "g.lastSeen did not resolve from Sightings.Latest")

    -- Plate: centered on the dungeon entrance, firstSpot nil (first seen on another map).
    local pickD = ns.PersonPlate.GlimpsePick(D, gd)
    Check(pickD ~= nil, "dungeon stranger has no plate pick")
    Eq(pickD.key, "visit", "plate pick key is not visit")
    Eq(pickD.mapID, 1413, "plate is not centered on The Barrens")
    Eq(pickD.x, 0.46, "plate is not centered on the dungeon entrance x")
    Eq(pickD.y, 0.36, "plate is not centered on the dungeon entrance y")
    Check(pickD.featured and pickD.featured.kind == "visit" and pickD.featured.visit == v1,
        "pick.featured is not the visit")
    Eq(pickD.firstSpot, nil, "firstSpot was set even though first seen on another map")

    -- UI: Note 2 shows dungeon name and summary, doorway mark + leader drawn,
    -- seen line shows last seen, ledger heading uses GW.also.
    ns.UI.SetJournalView("journey")
    ns.UI.YourDiary.ToPerson(D)
    Eq(J.glimpse, D, "dungeon stranger's glimpse did not open")
    Check(glimpse.plated, "dungeon stranger has no print")
    local lineD = glimpse.hinge.line:GetText() or ""
    local subD = glimpse.hinge.sub:GetText() or ""
    Check(lineD:find("Wailing Caverns", 1, true), "Note 2 does not show the dungeon name: " .. lineD)
    Check(subD:find("53 min", 1, true), "Note 2 summary missing duration: " .. subD)
    Check(subD:find("6", 1, true) and subD:find("boss", 1, true), "Note 2 summary missing bosses: " .. subD)
    Check(subD:find("1 death", 1, true), "Note 2 summary missing death count: " .. subD)
    Check(glimpse.hinge.hover:IsShown() and Joined(glimpse.hinge.hover.tip()):find("Wailing Caverns", 1, true),
        "Note 2 hover tooltip missing visit details")
    Eq(glimpse.print:MarkOf("first"), nil, "off-map first sighting has a mark on the print")
    Check(glimpse.print:MarkOf("hinge") ~= nil, "doorway mark is missing from MarkOf('hinge')")
    Check(glimpse.print.links.hinge.drawn > 0, "leader was not drawn to the dungeon doorway mark")
    local seenLineD = glimpse.seen:GetText() or ""
    Check(seenLineD:find("^Last seen ") and seenLineD:find("Lushwater Oasis, The Barrens%.$"),
        "seen line does not show last seen outside entrance: " .. seenLineD)
    Check(not seenLineD:find("Not seen nearby yet", 1, true), "seen line said Not seen nearby yet")
    Check(type(GW.also) == "string" and GW.also ~= "" and GW.also ~= GW.after, "GW.also is not a distinct heading")
    Eq(glimpse.ledgerHeading:GetText(), ns.Style.Upper(GW.also), "ledger heading does not use GW.also")
    Check(glimpse.ledgerHeading:GetText() ~= "AFTER THAT", "mixed-order ledger heading still says AFTER THAT")
    Check((glimpse.rows[1].words:GetText() or ""):find("Grouped", 1, true),
        "ledger row 1 is not the group_join: " .. tostring(glimpse.rows[1].words:GetText()))

    -- Headline priority: a second dungeon run is never buried by 4 later whispers.
    local v2 = ns.Instances.New({
        me = SELF.guid, instanceID = 389, name = "Ragefire Chasm", instanceType = "party",
        startedAt = tD + 6000, endedAt = tD + 7800,
        members = { { guid = D, first = "Soren", surname = "Alder", class = "WARRIOR", level = 18 } },
        bossesKilled = { "Taragaman the Hungerer" }, bossTotal = 4, deaths = 0, wipes = 0,
    })
    for k = 1, 4 do
        ns.db.interactions[D][#ns.db.interactions[D] + 1] = {
            type = "whisper_in", time = tD + 8000 + k * 100, me = SELF.guid,
            excerpt = "whisper " .. k, zone = "The Barrens",
        }
    end
    ns.TouchSeen()
    local gd2 = G.Of(D, now)
    Check(gd2.featured and gd2.featured.kind == "visit" and gd2.featured.visit == v2,
        "newer dungeon visit did not win featured on rank tie")
    Eq(#gd2.after, 3, "g.after not capped at 3")
    Eq(gd2.more, 3, "remaining 3 items not counted in g.more")
    local v1Item
    for _, item in ipairs(gd2.after) do
        if item.kind == "visit" and item.visit == v1 then v1Item = item end
    end
    Check(v1Item ~= nil, "earlier dungeon run was buried by 4 later whispers")
    Check(gd2.after[1].time >= gd2.after[2].time and gd2.after[2].time >= gd2.after[3].time,
        "g.after items are not sorted newest-first")
    local v1Line = PT.GlimpseItem(v1Item, D, now) or ""
    Check(v1Line:find("Wailing Caverns", 1, true) and v1Line:find("53 min", 1, true),
        "GlimpseItem for a visit missing dungeon or duration: " .. v1Line)

    -- Glimpse.Where for a stranger with only a live visit (no hinge row).
    local D2 = "Player-0000-DUNG0002"
    ns.Characters.Observe(D2, { first = "Tamsin", surname = "Oakhart", level = 19, class = "SHAMAN", faction = "Horde" })
    local vOnly = ns.Instances.New({
        me = SELF.guid, instanceID = 43, name = "Wailing Caverns", instanceType = "party",
        startedAt = tD + 1200, endedAt = tD + 1200 + dur,
        members = { { guid = D2, first = "Tamsin", surname = "Oakhart", class = "SHAMAN", level = 19 } },
    })
    local wVisit = G.Where(G.Of(D2, now))
    Check(wVisit and wVisit.zone == "Wailing Caverns" and wVisit.instanceID == 43,
        "Glimpse.Where did not resolve a visit-only stranger's place")

    -- Imported visits (visit.imported = true) are NOT turned into live featured
    -- visits: g.imported behavior stays intact.
    local I = "Player-0000-IMP00001"
    ns.Characters.Observe(I, { first = "Orin", surname = "Halstead", level = 19, class = "MAGE", faction = "Horde" })
    ns.db.characters[I].firstSeen = tD + 100
    ns.Instances.New({
        me = SELF.guid, instanceID = 43, name = "Wailing Caverns", instanceType = "party",
        startedAt = tD + 1200, endedAt = tD + 3000, imported = true,
        members = { { guid = I, first = "Orin", surname = "Halstead", class = "MAGE", level = 19 } },
    })
    local origPerson = ns.Import.Person
    ns.Import.Person = function(guid, source)
        if guid == I and source == "rt60" then
            return { [SELF.guid] = { groups = 2, seconds = 3600, dungeons = 1, first = tD, last = tD + 3000 } }
        end
        return origPerson(guid, source)
    end
    local gi = G.Of(I, now)
    Eq(gi.featured, nil, "imported visit was turned into a live featured visit")
    Eq(#gi.after, 0, "imported visit appeared in g.after")
    Check(gi.imported and gi.imported.visits == 1, "g.imported did not count the imported visit")
    ns.UI.SetJournalView("journey")
    ns.UI.YourDiary.ToPerson(I)
    Eq(glimpse.hinge.heading:GetText(), ns.Style.Upper(GW.importHeading),
        "imported-only stranger did not fall back to g.imported in Note 2")
    ns.Import.Person = origPerson

    -- Clean up the standalone visit-only record so later tests stay tidy.
    ns.Instances.Remove(vOnly.id)
end

--------------------------------------------------------------------------
Section("v2: battleground match on a stranger (enemy and teammate)")

do
    local tBG = t0 + DAY + 12000
    local ab = ns.Matches.New({
        me = SELF.guid, map = 529, mapName = "Arathi Basin", faction = 0, winner = 0,
        startedAt = tBG, endedAt = tBG + 18 * 60, duration = 18 * 60, state = "complete",
    })

    -- Enemy on the scoreboard with no group_join at all.
    local E = "Player-0000-BGEN0001"
    ns.Characters.Observe(E, { first = "Kaelen", surname = "Frostbrook", level = 29, class = "MAGE",
        race = "Human", faction = "Alliance" })
    ns.db.characters[E].firstSeen = tBG - 10
    ns.db.sightings[E] = { { time = tBG - 10, me = SELF.guid, zone = "Orgrimmar", mapID = 1454, x = 0.50, y = 0.50 } }
    ab.players[#ab.players + 1] = ns.Matches.Pack({
        guid = E, name = "Kaelen Frostbrook", side = 1, class = "MAGE", kb = 3, hk = 12, deaths = 2,
    })
    ns.TouchSeen()

    local ge = G.Of(E, now)
    Check(ge ~= nil, "BG enemy has no glimpse")
    Check(ge.featured and ge.featured.kind == "match" and ge.featured.match == ab and ge.featured.side == "against",
        "BG enemy did not get featured match with side 'against'")
    Eq(ge.hinge, nil, "BG enemy with no interactions should have no hinge")
    Eq(#ge.after, 0, "BG enemy has unexpected items in g.after")
    local we = G.Where(ge)
    Check(we and we.zone == "Arathi Basin" and we.instanceID == 529, "Glimpse.Where did not resolve BG match")
    Eq(ns.PersonPlate.GlimpsePick(E, ge), nil, "BG-only enemy should have no map print")

    ns.UI.SetJournalView("journey")
    ns.UI.YourDiary.ToPerson(E)
    Eq(J.glimpse, E, "BG enemy's glimpse did not open")
    Eq(glimpse.plated, false, "BG enemy should not be plated")
    local lineE = glimpse.hinge.line:GetText() or ""
    local subE = glimpse.hinge.sub:GetText() or ""
    Check(lineE:find("Arathi Basin", 1, true) and lineE:find("against you", 1, true),
        "BG enemy Note 2 missing map or 'against you': " .. lineE)
    Check(subE:find("18 min", 1, true), "BG enemy Note 2 sub missing duration: " .. subE)
    Check(subE:lower():find("won", 1, true), "BG enemy Note 2 sub missing result: " .. subE)
    Check(glimpse.first.box and glimpse.hinge.box, "BG enemy notes were not laid")
    Eq(glimpse.first.box[2], glimpse.hinge.box[2], "without a print, Note 1 and Note 2 are not side by side")
    Check(glimpse.hinge.box[1] > glimpse.first.box[1], "Note 2 is not to the right of Note 1")

    -- Teammate with both a group_join inside the match and the match itself:
    -- group_join must NOT be duplicated in g.after.
    local M = "Player-0000-BGFR0001"
    ns.Characters.Observe(M, { first = "Maren", surname = "Ashwood", level = 29, class = "PRIEST",
        race = "Troll", faction = "Horde" })
    ns.db.characters[M].firstSeen = tBG - 20
    ns.db.sightings[M] = { { time = tBG - 20, me = SELF.guid, zone = "Orgrimmar", mapID = 1454, x = 0.50, y = 0.50 } }
    ns.db.interactions[M] = {
        { type = "group_join", time = tBG + 30, me = SELF.guid, context = { raid = true },
            zone = "Orgrimmar", mapID = 1454, x = 0.50, y = 0.50 },
    }
    ab.players[#ab.players + 1] = ns.Matches.Pack({
        guid = M, name = "Maren Ashwood", side = 0, class = "PRIEST", kb = 1, hk = 14, deaths = 1,
    })
    ns.TouchSeen()

    local gm = G.Of(M, now)
    Check(gm.featured and gm.featured.kind == "match" and gm.featured.match == ab and gm.featured.side == "with",
        "BG teammate did not get featured match with side 'with'")
    Eq(#gm.after, 0, "group_join inside the match was duplicated in g.after")
    local matchItemLine = PT.GlimpseItem(gm.featured, M, now) or ""
    Check(matchItemLine:find("Arathi Basin", 1, true) and matchItemLine:find("on your side", 1, true)
        and matchItemLine:find("18 min", 1, true), "GlimpseItem for match: " .. matchItemLine)

    -- A whisper outside the match still shows in g.after while the match's
    -- group_join stays skipped.
    ns.db.interactions[M][2] = { type = "whisper_in", time = tBG + 2400, me = SELF.guid,
        excerpt = "good game", zone = "Orgrimmar" }
    local gm2 = G.Of(M, now)
    Eq(#gm2.after, 1, "post-match whisper missing from g.after (or BG group_join duplicated)")
    Check(gm2.after[1].kind == "row" and gm2.after[1].row.type == "whisper_in",
        "only the post-match whisper should be in g.after")

    -- BG first-seen + outdoor World PvP featured: Fill must not short-circuit
    -- on first.match when PersonPlate.Glimpse finds a placed featured event.
    local BGW = "Player-0000-BGWP0001"
    ns.Characters.Observe(BGW, { first = "Varek", surname = "Stonehelm", level = 29, class = "WARRIOR",
        race = "Human", faction = "Alliance" })
    ns.db.characters[BGW].firstSeen = tBG - 10
    ns.db.sightings[BGW] = { { time = tBG - 10, me = SELF.guid, zone = "Orgrimmar", mapID = 1454, x = 0.50, y = 0.50 } }
    ab.players[#ab.players + 1] = ns.Matches.Pack({
        guid = BGW, name = "Varek Stonehelm", side = 1, class = "WARRIOR", kb = 2, hk = 8, deaths = 3,
    })
    ns.db.interactions[BGW] = {
        { type = "pvp_kill", time = tBG + 3600, me = SELF.guid, zone = "The Barrens", mapID = 1413, x = 0.48, y = 0.33 },
    }
    ns.TouchSeen()
    local gbw = G.Of(BGW, now)
    Check(gbw.first and gbw.first.match == ab, "setup: BGW not first seen in the match")
    Check(gbw.featured and gbw.featured.kind == "row" and gbw.featured.row.type == "pvp_kill",
        "rank-1 outdoor pvp_kill did not beat rank-5 BG match")
    Check(#gbw.after == 1 and gbw.after[1].kind == "match" and gbw.after[1].match == ab,
        "BG match did not move into g.after")
    ns.UI.SetJournalView("journey")
    ns.UI.YourDiary.ToPerson(BGW)
    Check(glimpse.plated, "BG first-seen + outdoor featured fight did not get a map print")
end

--------------------------------------------------------------------------
Section("v2: non-matters notable rows (witness, World PvP, duel, campfire) and never observed")

do
    -- Witness rescue (saved_you): no matters row, plus an observed level_up.
    local W = "Player-0000-WITN0001"
    ns.Characters.Observe(W, { first = "Lyra", surname = "Meadowbrook", level = 15, class = "PRIEST",
        race = "Tauren", faction = "Horde" })
    ns.db.characters[W].firstSeen = t0 + 400
    local savedRow = { type = "saved_you", time = t0 + 7200, me = SELF.guid, zone = "The Barrens",
        mapID = 1413, x = 0.52, y = 0.34, context = { pct = 7, name = "Savannah Highmane", npcID = 3415 } }
    ns.db.interactions[W] = {
        savedRow,
        { type = "level_up", time = t0 + 7500, me = SELF.guid, context = { level = 16 } },
    }
    ns.TouchSeen()

    local gw = G.Of(W, now)
    Eq(gw.hinge, nil, "witness with no matters row should have no hinge")
    Check(gw.featured and gw.featured.kind == "row" and gw.featured.row == savedRow and gw.featured.rank <= 6,
        "saved_you did not become g.featured with headline rank")
    Eq(#gw.after, 0, "observed level_up leaked into g.after")
    local pickW = ns.PersonPlate.GlimpsePick(W, gw)
    Check(pickW and pickW.key == "saved_you" and pickW.mapID == 1413 and pickW.x == 0.52 and pickW.y == 0.34,
        "plate did not center on saved_you")
    Eq(pickW.firstSpot, nil, "firstSpot should be nil when first seen on Mulgore and rescue was in The Barrens")
    Check(pickW.featured and pickW.featured.kind == "row" and pickW.featured.row == savedRow
        and pickW.hinge == pickW.featured, "pick.featured / pick.hinge mismatch for row")
    local whereW = G.Where(gw)
    Check(whereW and whereW.zone == "The Barrens" and whereW.mapID == 1413 and whereW.x == 0.52,
        "Glimpse.Where did not resolve saved_you place on Add")
    ns.UI.SetJournalView("journey")
    ns.UI.YourDiary.ToPerson(W)
    Check(glimpse.plated, "witness rescuer has no map print")
    Check((glimpse.hinge.line:GetText() or ""):find("saved you", 1, true),
        "Note 2 missing rescue words: " .. tostring(glimpse.hinge.line:GetText()))
    Check(glimpse.print:MarkOf("hinge") ~= nil and glimpse.print.links.hinge.drawn > 0,
        "rescue mark has no leader on the print")

    -- World PvP death (pvp_death): no matters row, first seen on the same map
    -- so both firstSpot and road appear alongside the centered fight.
    local P = "Player-0000-WPVP0001"
    ns.Characters.Observe(P, { first = "Corvus", surname = "Redblade", level = 22, class = "ROGUE",
        race = "Night Elf", faction = "Alliance" })
    ns.db.characters[P].firstSeen = t0 + 7000
    local fightRow = { type = "pvp_death", time = t0 + 7400, me = SELF.guid, zone = "The Barrens",
        mapID = 1413, x = 0.55, y = 0.35, context = { spell = "Ambush" } }
    ns.db.interactions[P] = { fightRow }
    ns.TouchSeen()

    local gp = G.Of(P, now)
    Eq(gp.hinge, nil, "World PvP foe with no matters row should have no hinge")
    Check(gp.featured and gp.featured.kind == "row" and gp.featured.row == fightRow and gp.featured.rank == 1,
        "pvp_death did not become rank-1 g.featured")
    local pickP = ns.PersonPlate.GlimpsePick(P, gp)
    Check(pickP and pickP.key == "pvp_death" and pickP.mapID == 1413 and pickP.x == 0.55 and pickP.y == 0.35,
        "plate did not center on pvp_death")
    Check(pickP.firstSpot and pickP.firstSpot.mapID == 1413 and pickP.firstSpot.x == 0.50,
        "same-map firstSpot was dropped when centering on pvp_death")
    Check(pickP.road and pickP.road.mapID == 1413 and pickP.road.from == t0 + 7000 and pickP.road.to == t0 + 7400,
        "road between same-map first sighting and pvp_death missing")
    local whereP = G.Where(gp)
    Check(whereP and whereP.zone == "The Barrens" and whereP.mapID == 1413 and whereP.x == 0.55,
        "Glimpse.Where did not resolve pvp_death place on Add")
    local momentsP = ns.UI.PersonPlate.GlimpseMoments(pickP, gp)
    local hasFirstP, hasFightP = false, false
    for _, m in ipairs(momentsP) do
        if m.glimpse == "first" and m.kind == "first" then hasFirstP = true end
        if m.glimpse == "hinge" and m.kind == "fight" then hasFightP = true end
    end
    Check(hasFirstP and hasFightP, "same-map pvp_death print missing first or fight moment")

    -- Duel (duel_series) and Campfire (campfire): both rank 6 <= HEADLINE_RANK.
    local DL = "Player-0000-DUEL0001"
    ns.Characters.Observe(DL, { first = "Tavin", surname = "Ironfoot", level = 15, class = "WARRIOR", faction = "Horde" })
    ns.db.interactions[DL] = {
        { type = "duel_series", time = t0 + 8100, me = SELF.guid, zone = "The Barrens",
            mapID = 1413, x = 0.51, y = 0.31, context = { won = 1, last = "won", ended = t0 + 8160 } },
    }
    local gdl = G.Of(DL, now)
    Check(gdl.featured and gdl.featured.kind == "row" and gdl.featured.row.type == "duel_series"
        and gdl.featured.rank <= 6, "duel_series did not become headline featured")
    Check(ns.PersonPlate.GlimpsePick(DL, gdl) ~= nil, "duel_series stranger has no plate pick")

    local CF = "Player-0000-CAMP0001"
    ns.Characters.Observe(CF, { first = "Elara", surname = "Pinecrest", level = 15, class = "HUNTER", faction = "Horde" })
    ns.db.interactions[CF] = {
        { type = "campfire", time = t0 + 8200, me = SELF.guid, zone = "The Barrens",
            mapID = 1413, x = 0.52, y = 0.32, context = { subZone = "The Crossroads" } },
    }
    local gcf = G.Of(CF, now)
    Check(gcf.featured and gcf.featured.kind == "row" and gcf.featured.row.type == "campfire"
        and gcf.featured.rank <= 6, "campfire did not become headline featured")
    Check(ns.PersonPlate.GlimpsePick(CF, gcf) ~= nil, "campfire stranger has no plate pick")

    -- Observed rows (level_up) alone never appear in g.featured or g.after.
    local LV = "Player-0000-OBS00001"
    ns.Characters.Observe(LV, { first = "Alden", surname = "Brooks", level = 15, class = "DRUID", faction = "Horde" })
    ns.db.interactions[LV] = {
        { type = "level_up", time = t0 + 8300, me = SELF.guid, context = { level = 15 } },
    }
    local glv = G.Of(LV, now)
    Eq(glv.featured, nil, "observed level_up alone became g.featured")
    Eq(#glv.after, 0, "observed level_up alone appeared in g.after")
end

--------------------------------------------------------------------------
Section("v2: last-seen X on the plate from Sightings.Latest when record.seen is nil")

do
    local S = "Player-0000-SEEN0001"
    ns.Characters.Observe(S, { first = "Gideon", surname = "Briar", level = 12, class = "HUNTER",
        race = "Orc", faction = "Horde" })
    ns.db.characters[S].firstSeen = t0 + 300
    ns.db.characters[S].seen = nil
    ns.db.sightings[S] = {
        { time = t0 + 300, last = t0 + 400, level = 12, mapID = 1412, x = 0.40, y = 0.60,
            subZone = "Red Rocks", me = SELF.guid },
        { time = t0 + 4200, last = t0 + 4500, level = 12, mapID = 1412, x = 0.58, y = 0.46,
            subZone = "Bloodhoof Village", me = SELF.guid },
    }
    ns.TouchSeen()

    local gs = G.Of(S, now)
    Eq(ns.db.characters[S].seen, nil, "setup: record.seen should be nil")
    Check(gs.lastSeen and gs.lastSeen.time == t0 + 4500 and gs.lastSeen.mapID == 1412
        and gs.lastSeen.x == 0.58 and gs.lastSeen.y == 0.46,
        "g.lastSeen did not come from Sightings.Latest")
    local pickS = ns.PersonPlate.GlimpsePick(S, gs)
    Check(pickS and pickS.mapID == 1412, "print is not on Mulgore")
    local momentsS = ns.UI.PersonPlate.GlimpseMoments(pickS, gs)
    local seenM
    for _, m in ipairs(momentsS) do
        if m.kind == "seen" then seenM = m end
    end
    Check(seenM ~= nil, "last-seen X moment missing when record.seen is nil and Sightings.Latest is on the print's map")
    Eq(seenM.mapID, 1412, "last-seen X mapID")
    Eq(seenM.x, 0.58, "last-seen X x")
    Eq(seenM.y, 0.46, "last-seen X y")
    Eq(seenM.t, t0 + 4500, "last-seen X time")

    -- A newer sighting on a different map must not place an X on Mulgore's print.
    ns.db.sightings[S][3] = { time = t0 + 8000, last = t0 + 8100, level = 12, mapID = 1413, x = 0.50, y = 0.30,
        subZone = "The Crossroads", me = SELF.guid }
    local gsOther = G.Of(S, now)
    local momentsOther = ns.UI.PersonPlate.GlimpseMoments(ns.PersonPlate.GlimpsePick(S, gsOther), gsOther)
    local hasSeenOther = false
    for _, m in ipairs(momentsOther) do if m.kind == "seen" then hasSeenOther = true end end
    Eq(hasSeenOther, false, "sighting on another map placed a last-seen X on Mulgore's print")
end

--------------------------------------------------------------------------
Section("v2: incomplete records and off-print zone dedup")

do
    -- Missing timestamp on a row alongside firstSeen: never crashes After,
    -- GlimpseDay, or RowTip, and never prints epoch 1970.
    local U = "Player-0000-INCM0001"
    ns.Characters.Observe(U, { first = "Torin", surname = "Wick", level = 22, class = "ROGUE",
        race = "Undead", faction = "Horde" })
    ns.db.characters[U].firstSeen = t0 + 300
    ns.db.interactions[U] = {
        { type = "whisper_in", me = SELF.guid, excerpt = "hello there", zone = "The Barrens" },
    }
    local gu = G.Of(U, now)
    Check(gu and gu.featured and gu.featured.kind == "row", "timeless row not featured")
    local hU, lU = PT.GlimpseFeatured(gu.featured, gu.first, false, now, U)
    Eq(hU, "", "missing row.time should yield empty heading, not crash or 1970")
    Check(lU:find("hello there", 1, true), "timeless whisper line: " .. tostring(lU))
    Eq(PT.GlimpseDay(0, now), "", "zero timestamp in GlimpseDay should be empty")
    Eq(PT.GlimpseDay(nil, now), "", "nil timestamp in GlimpseDay should be empty")
    local _, tipU = PT.RowTip({ type = "pvp_kill", me = SELF.guid, mapID = 1413, x = 0.5, y = 0.3 }, U, now)
    Eq(#tipU, 0, "timeless RowTip should not append a clock line")

    -- Off-print World PvP kill: Note 2's line omits the zone so it is not
    -- duplicated by the sub line's place.
    local pvpOff = { type = "pvp_kill", time = t0 + 4000, me = SELF.guid, zone = "The Barrens", myLevel = 22 }
    local _, lineOff, subOff = PT.GlimpseHinge(pvpOff, gu.first, false, now, U)
    Check(not lineOff:find("The Barrens", 1, true), "off-print pvp_kill line duplicated the zone: " .. tostring(lineOff))
    Check(subOff and subOff:find("The Barrens", 1, true), "off-print pvp_kill sub line missing zone: " .. tostring(subOff))

    -- Incomplete visit (no name, empty difficulty, no endedAt, no bossTotal)
    -- and incomplete match (empty mapName, open state, no endedAt): nil-safe,
    -- no empty parens, no empty zone in Glimpse.Where.
    local V = "Player-0000-INCM0002"
    ns.Characters.Observe(V, { first = "Vesper", surname = "Glen", level = 24, class = "WARLOCK",
        race = "Undead", faction = "Horde" })
    local vOpen = ns.Instances.New({
        me = SELF.guid, instanceID = 999, name = "", difficulty = "",
        startedAt = now - 600,
        members = { { guid = V, first = "Vesper", surname = "Glen", class = "WARLOCK", level = 24 } },
    })
    local gv = G.Of(V, now)
    Eq(G.Where(gv), nil, "empty visit.name must not yield empty addedContext.zone")
    local _, vLine, vSub = PT.GlimpseFeatured(gv.featured, nil, false, now, V)
    Eq(vLine, "An instance", "empty visit name + empty difficulty should fall back cleanly: " .. tostring(vLine))
    Check(vSub and vSub:find("10 min", 1, true), "open visit duration from now: " .. tostring(vSub))
    ns.Instances.Remove(vOpen.id)

    local M2 = "Player-0000-INCM0003"
    ns.Characters.Observe(M2, { first = "Sable", surname = "Rowe", level = 24, class = "SHAMAN",
        race = "Tauren", faction = "Horde" })
    local mOpen = ns.Matches.New({
        me = SELF.guid, map = 9999, mapName = "", faction = 0,
        startedAt = now - 300, state = "open",
        players = { ns.Matches.Pack({ guid = M2, name = "Sable Rowe", side = 0, class = "SHAMAN" }) },
    })
    local gm2 = G.Of(M2, now)
    Eq(G.Where(gm2), nil, "empty match.mapName must not yield empty addedContext.zone")
    local _, mLine, mSub = PT.GlimpseFeatured(gm2.featured, nil, false, now, M2)
    Check(mLine:find("A battleground", 1, true), "empty match.mapName fallback: " .. tostring(mLine))
    Check(mSub and mSub:find("still going", 1, true), "open match sub line: " .. tostring(mSub))
    ns.db.matches[mOpen.id] = nil
end
