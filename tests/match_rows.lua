-- A battleground as the rest of the diary reads it, the 30 Nov 2026 round
-- (.claude/features/battlegrounds.md; Jan's round): a group joined as a
-- match's raid formed reads as the battleground's, not a raid in the queue's
-- city (UI/Words/Timeline.lua's Battleground, Matches.Around), and a
-- glimpse's first sighting there moves into the battleground only for
-- someone who joined you in it (Core/Glimpse.lua's MatchOf); opening the
-- book inside a battleground opens on its match (UI/Journal/Book.lua's
-- OpenJournal), a name opened on still opens the person; on a match's
-- board, a name the diary has a record of opens their glimpse, whether the
-- record is a table or a packed stranger's line, and drawing the board
-- unpacks no one (UI/Journey/Match.lua). Invented names only.

local T = ...
local mock, F = T.mock, T.F
local Section, Check, Eq = T.Section, T.Check, T.Eq
local ns = T.Boot()
local Matches = ns.Matches
local DAY = T.DAY

T.BlankDiary()
mock.now = 1794069000
local T0 = mock.now - 2 * DAY   -- the match opened (startedAt)
local arathi = Matches.New({ map = 529, mapName = "Arathi Basin", faction = 0, startedAt = T0,
    endedAt = T0 + 1500, duration = 1500, state = "complete" })

local function Join(guid, t)
    ns.Interactions.Add(guid, "group_join", { time = t, context = { raid = true },
        where = { zone = "Orgrimmar", mapID = 1454, x = 0.5, y = 0.5 } })
    local rows = ns.Interactions.For(guid)
    for _, r in ipairs(rows) do if r.type == "group_join" and r.time == t then return r end end
end
local function Says(row, guid) return ns.Rows.Get("group_join").text(row, guid) end

--------------------------------------------------------------------------
Section("a group joined as the match's raid formed: the battleground's words")

do
    local A = "Player-4620-00E0E001"
    ns.Characters.Observe(A, { first = "Ketlin", surname = "Brightwater", faction = "Horde", time = T0 - 200 })
    local inside = Join(A, T0 + 60)
    Check(inside, "setup: the join row not written")
    Eq(Says(inside, A), "Fought together in Arathi Basin", "a join inside the match")
    -- As you enter, the client still says the city you queued in: the raid
    -- forms up to Matches.JOIN (90 s) before the record opens.
    local edge = Join(A, T0 - 30)
    Eq(Says(edge, A), "Fought together in Arathi Basin", "a join as the match's raid formed")
    local before = Join(A, T0 - 120)
    Eq(Says(before, A), "Raided together", "a raid two minutes before the match")
    local after = Join(A, T0 + 1500 + 600)
    Eq(Says(after, A), "Raided together", "a raid after the match ended")
end

--------------------------------------------------------------------------
Section("a glimpse's first sighting: in the battleground only with a join inside it")

do
    local function Stranger(guid, first, surname)
        ns.Characters.Observe(guid, { first = first, surname = surname, faction = "Horde", time = T0 - 30 })
        rawset(ns.db.sightings, guid, { { time = T0 - 30, me = ns.ownGUID, zone = "Orgrimmar", mapID = 1454,
            x = 0.51, y = 0.62 } })
    end
    local B, C = "Player-4620-00E0E002", "Player-4620-00E0E003"
    Stranger(B, "Magdis", "Larkspur")
    Stranger(C, "Ravard", "Nettlefold")
    local g = ns.Glimpse.Of(B)
    Check(g and g.first, "setup: no first sighting on the glimpse")
    Eq(g.first.match, nil, "moved into the battleground with no join there")
    Eq(ns.Glimpse.MatchOf(B, T0 - 30, ns.ownGUID), nil, "MatchOf with no join")
    Join(B, T0 - 20)
    g = ns.Glimpse.Of(B)
    Eq(g.first.match, arathi, "a teammate met as the raid formed not first seen in the battleground")
    Eq(g.first.zone, "Arathi Basin", "the first sighting's zone")
    Check(g.first.mapID == nil and g.first.x == nil and g.first.subZone == nil, "a spot inside a battleground")
    Eq(ns.Glimpse.MatchOf(B, T0 - 30, ns.ownGUID), arathi, "MatchOf with a join inside")
    -- A join, but in another match's time (here: none): the queue's city stays.
    Join(C, T0 + 1500 + 3 * 3600)
    g = ns.Glimpse.Of(C)
    Eq(g and g.first and g.first.match, nil, "moved into a battleground by a join outside it")
    -- An enemy never joins your group: on the match's board is enough
    -- (Matches.OnBoard, Jan's round 30 Nov 2026: "first seen in Orgrimmar").
    local E = "Player-4620-00E0E004"
    Stranger(E, "Ulvard", "Hartwell")
    g = ns.Glimpse.Of(E)
    Eq(g and g.first and g.first.match, nil, "setup: an enemy off the board moved into the battleground")
    arathi.players[#arathi.players + 1] = Matches.Pack({ guid = E, name = "Ulvard Hartwell", side = 1, class = "MAGE" })
    Check(Matches.OnBoard(arathi, E), "setup: the enemy not on the board")
    g = ns.Glimpse.Of(E)
    Eq(g and g.first and g.first.match, arathi, "an enemy on the board not first seen in the battleground")
    Eq(g and g.first and g.first.zone, "Arathi Basin", "the enemy's first sighting reads the queue's city")
    Eq(ns.Glimpse.MatchOf(E, T0 - 30, ns.ownGUID), arathi, "MatchOf for someone on the board")
    Eq(ns.Glimpse.MatchOf(C, T0 - 30, ns.ownGUID), nil, "MatchOf for someone neither on the board nor joined")
end

--------------------------------------------------------------------------
Section("opening the book inside a battleground opens its match")

do
    mock.SetUnit("target", F.GARRICK)
    ns.Diary.Add(F.GARRICK.guid, { source = "test" })
    mock.SetUnit("target", nil)
    local YD = ns.UI.YourDiary
    local opened
    local was = YD.OpenMatch
    YD.OpenMatch = function(id, ...)
        opened = id
        return was(id, ...)
    end
    local live = Matches.Enter({ map = 489, mapName = "Warsong Gulch", faction = 0 }, mock.now)
    Eq(Matches.Current(), live, "setup: no open match")

    -- Inside it.
    mock.inInstance, mock.instanceType, mock.instanceName, mock.instanceID = true, "pvp", "Warsong Gulch", 489
    ns.UI.OpenJournal()
    Eq(opened, live.id, "the book not opened on the match you are in")
    Eq(ns.UI.JournalView(), "journey", "not on Your Diary")
    ns.UI.CloseJournal()

    -- On a name, inside it: their page.
    opened = nil
    ns.UI.ShowJournal(F.GARRICK.guid)
    Eq(opened, nil, "a name opened on turned to the match")
    Eq(ns.UI.JournalView(), "people", "a name opened on not on the People page")
    ns.UI.CloseJournal()

    -- The match open, but out of the instance (a disconnect left it open).
    mock.inInstance, mock.instanceType = false, "party"
    opened = nil
    ns.UI.OpenJournal()
    Eq(opened, nil, "a match left open opened outside its battleground")
    ns.UI.CloseJournal()

    -- Inside, the match over.
    Matches.Close(live, "complete")
    mock.inInstance, mock.instanceType = true, "pvp"
    opened = nil
    ns.UI.OpenJournal()
    Eq(opened, nil, "a match that ended opened")
    ns.UI.CloseJournal()
    mock.inInstance, mock.instanceType = false, "party"
    YD.OpenMatch = was
    Matches.Remove(live.id)
end

--------------------------------------------------------------------------
Section("the board: a name the diary has a record of opens their glimpse")

SlashCmdList.SOCIALDIARY("testdata")
local m
for _, x in ipairs(Matches.All(ns.ownGUID)) do
    if x.test and x.map == 489 and x.t0 == nil and x.board then m = x end
end
Check(m, "setup: no untold Warsong with a board in the test data")
local them = {}
for _, p in ipairs(Matches.Players(m)) do
    if p.guid and p.guid ~= ns.ownGUID and p.side == 1 and p.name
        and rawget(ns.db.characters, p.guid) == nil and not ns.Strangers.Packed(p.guid) and not ns.db.diary[p.guid] then
        them[#them + 1] = p
    end
end
Check(#them >= 3, "setup: three of the board with no record")
local raw, packed, none = them[1], them[2], them[3]
local function Observe(p)
    local first, surname = ns.NormalizeName(p.name)
    ns.Characters.Observe(p.guid, { first = first, surname = surname, faction = "Alliance", class = p.class,
        time = mock.now - DAY })
end
-- Packed first: Pack packs every stranger who can be.
Observe(packed)
ns.Strangers.Pack()
Check(ns.Strangers.Packed(packed.guid) and rawget(ns.db.characters, packed.guid) == nil, "setup: the stranger not packed")
Observe(raw)
Check(type(rawget(ns.db.characters, raw.guid)) == "table", "setup: the record not a table")

ns.UI.ShowJournal()
ns.UI.SetJournalView("people")
ns.UI.SetJournalView("journey")
local page = ns.UI.JourneyPage()
local YD = ns.UI.YourDiary
YD.OpenMatch(m.id)
Eq(page.mode .. ":" .. tostring(page.matchId), "match:" .. m.id, "setup: the match not open")
if page.bg.story then YD.OpenMatchBoard(true) end

-- Drawing the board unpacked no one.
Check(ns.Strangers.Packed(packed.guid), "drawing the board unpacked a stranger")
Eq(rawget(ns.db.characters, packed.guid), nil, "drawing the board unpacked a stranger's record")

local rows = {}
for _, part in ipairs(YD.MatchParts()) do
    if part.pad.kind == "row" then rows[part.pad.key] = part end
end
Check(rows["row:" .. raw.guid], "a name with a record (a table) not a stop")
Check(rows["row:" .. packed.guid], "a name with a record (packed) not a stop")
Eq(rows["row:" .. none.guid], nil, "a name with no record a stop")
-- Every row with a record (the diary's, a table, a packed line) a stop;
-- nobody else.
local known = 0
for _, p in ipairs(Matches.Players(m)) do
    if p.guid and p.guid ~= ns.ownGUID and (ns.db.diary[p.guid] or type(rawget(ns.db.characters, p.guid)) == "table"
        or ns.Strangers.Packed(p.guid)) then
        known = known + 1
    end
end
Check(known >= 2, "setup: the two records not counted")
local n = 0
for _ in pairs(rows) do n = n + 1 end
Eq(n, known, "rows reached: those with a record, nobody else")
for _, part in pairs(rows) do Check(part.pad.kept, "a row with a record not kept") end
-- (and the rest open nothing: no hit of the board but a stop has a click)
for i = 1, page.bg.used.hit.n do
    local hit = page.bg.used.hit[i]
    if hit:IsShown() and hit.pad == nil then
        Check(hit.scripts.OnClick == nil, "a name with no record opens something")
    end
end

local went
local was = YD.ToPerson
YD.ToPerson = function(guid) went = guid end
rows["row:" .. raw.guid].frame:Click("LeftButton")
Eq(went, raw.guid, "a name with a record does not open them")
Eq(ns.UI.Journal.Route(raw.guid), "glimpse", "a name with a record not routed to the glimpse")
went = nil
rows["row:" .. packed.guid].frame:Click("LeftButton")
Eq(went, packed.guid, "a packed stranger's name does not open them")
Eq(ns.UI.Journal.Route(packed.guid), "glimpse", "a packed stranger not routed to the glimpse")
YD.ToPerson = was
