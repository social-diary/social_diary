-- A stranger's glimpse (the stranger-glimpse proposal, 5 Nov 2026): what
-- the diary has pencilled in about someone who is not in it, read for the
-- People page's right page (UI/Journal/Glimpse.lua), where their page will
-- be written once they are added.
--
-- A first sighting in hindsight (JRN-23) puts a stranger on a Your Diary
-- plate once they mattered later, and their margin strip names them; a
-- witness card and a free card's strip can name one too. A click on any
-- of them used to turn to an empty People page, as SelectPerson found no
-- diary entry. The glimpse is the answer to "who was that, and why are they
-- on my plate?": where you first saw them, what made them matter (the
-- hinge, Recap.Hinge: the very row the plate's gate reads), the few things
-- that happened after, how often they were seen, and how long the pencil
-- lasts.
--
-- Nothing is stored and nothing is cached here: everything is read from the
-- stores the buffer prunes (interactions, sightings, the record), so the
-- page and the plate never disagree about whether someone qualifies or
-- what their hinge was, and a glimpse whose record went is simply nil.
-- No frames.

local addonName, ns = ...

local Glimpse = {}
ns.Glimpse = Glimpse

-- What the glimpse gathers of the rows after the hinge: at most `after`
-- of them, newest first (the page's ledger lines, UI/Journal/Glimpse.lua's
-- GLIMPSE.ledger), the rest counted as `more`.
local LOOK = { after = 3 }
Glimpse.LOOK = LOOK

-- Whether `kind` (an interaction row's type) is one that makes a person
-- matter (Core/Rows.lua's `matters`): grouping, trading, a whisper, a /say.
local function Matters(row)
    return ns.Rows.Get(row.type).matters == true
end

-- The match moment `t` of character `me` belongs to (Matches.Around: from
-- its raid forming to its end), where `guid` joined your group in it, or
-- nil. Entering a battleground, the client puts you in its raid while it
-- still says the place you queued in: a teammate met in Arathi Basin was
-- "first seen in Orgrimmar" and "raided together" there (Jan's round, 30
-- Nov 2026). Read here, so the rows already saved read right.
local function MatchOf(guid, t, me)
    local Matches = ns.Matches
    local m = Matches and Matches.Around and Matches.Around(t, me)
    if not m then return nil end
    -- (on its board: an enemy never joins your group, Jan's round, 30 Nov
    -- 2026: "first seen in Orgrimmar")
    if Matches.OnBoard(m, guid) then return m end
    for _, row in ipairs(ns.Interactions.For(guid) or {}) do
        if row.type == "group_join" and Matches.Around(row.time, row.me) == m then return m end
    end
    return nil
end
Glimpse.MatchOf = MatchOf

-- Where they were first seen: the hindsight gate's own sighting where it
-- passes (Recap.FirstSightingOf), else, ungated, the record's firstSeen
-- placed on whichever road was there (Recap.OnRoads), else the time alone.
-- { t, me, mapID, x, y, subZone, level (yours), theirLevel } or nil.
-- Their level then only where the oldest raw sighting row is that first
-- sighting: the summary's levelMin is not "then". Seen as a battleground's
-- raid formed (MatchOf): in the battleground, `match` the match, with no
-- spot (none is kept inside one, as in a dungeon) and no subzone.
local function First(guid, record, now)
    local first = ns.JourneyRecap.FirstSightingOf(guid, now)
    if not first and record.firstSeen then
        local t = record.firstSeen
        local me, j, map, x, y, seg = ns.JourneyRecap.OnRoads(t)
        if me then
            first = { guid = guid, me = me, t = t, mapID = map, x = x, y = y,
                subZone = seg.kind == "stop" and seg.subZone or nil, level = ns.JourneyRecap.LevelAt(j, t) }
        else
            first = { guid = guid, t = t }
        end
    end
    if not first then return nil end
    local rows = ns.Sightings.For(guid)
    if rows[1] and rows[1].time == first.t then first.theirLevel = rows[1].level end
    local m = MatchOf(guid, first.t, first.me)
    if m then
        -- (a copy: the recap's own sighting may be one it keeps)
        local copy = {}
        for k, v in pairs(first) do copy[k] = v end
        first = copy
        first.match, first.zone, first.instanceID = m, m.mapName, m.map
        first.mapID, first.x, first.y, first.subZone = nil, nil, nil, nil
    end
    return first
end

-- The latest thing the buffer still holds of them: their last interaction
-- row, their last raw sighting (its zone-hour's end), and the record's
-- lastSeen.
local function Latest(guid, record)
    local latest = record.lastSeen or record.firstSeen or 0
    for _, row in ipairs(ns.Interactions.For(guid) or {}) do
        if row.time and row.time > latest then latest = row.time end
    end
    for _, row in ipairs(ns.Sightings.For(guid)) do
        local t = math.max(row.time or 0, row.last or 0)
        if t > latest then latest = t end
    end
    return latest
end

-- When the pencil runs out for `guid`: the latest thing the buffer holds
-- of them plus bufferDays. The record goes at the next login after it at
-- the latest (pruning runs at login), so it is a day to say "until", not a
-- time. Nil without a record, and nil for someone an import keeps
-- (Core/Import/Store.lua's KeepsPerson): their record is never pruned, so
-- the pencil does not run out (Glimpse.Of says `kept`).
function Glimpse.Until(guid)
    local record = ns.db.characters[guid]
    if not record then return nil end
    if ns.Import and ns.Import.KeepsPerson(guid) then return nil end
    return Latest(guid, record) + ns.BufferDays() * ns.DAY
end

-- What imports keep of `guid` (.claude/features/rt60-import.md, the
-- user's decision on the empty glimpse), or nil where none does: the
-- other addon's own tallies (Import.Person's summary per journey, summed
-- over the journeys: each is one of the user's characters), and the
-- imported sessions and dungeon visits they are in (tagged `imported`),
-- `met` the oldest of those sessions (where adding them says they were
-- met, Glimpse.Where). An import writes no interaction rows, so without
-- this their glimpse had no hinge and stood empty.
--   groups, seconds, raids, raidSeconds, dungeons, raidRuns   summed
--   first, last   the earliest and latest the tallies know of
--   sessions, visits   how many imported sessions and visits hold them
--   met           the oldest imported session, or nil
local SUMMED = { "groups", "seconds", "raids", "raidSeconds", "dungeons", "raidRuns" }

local function Imported(guid)
    local Import = ns.Import
    local kept = Import and Import.Person and Import.Person(guid, "rt60")
    if type(kept) ~= "table" or next(kept) == nil then return nil end
    local out = { sessions = 0, visits = 0 }
    for _, key in ipairs(SUMMED) do out[key] = 0 end
    for _, summary in pairs(kept) do
        if type(summary) == "table" then
            for _, key in ipairs(SUMMED) do out[key] = out[key] + (tonumber(summary[key]) or 0) end
            if type(summary.first) == "number" and (not out.first or summary.first < out.first) then out.first = summary.first end
            if type(summary.last) == "number" and (not out.last or summary.last > out.last) then out.last = summary.last end
        end
    end
    -- (Sessions.For is newest first: the oldest imported one is the last)
    for _, session in ipairs(ns.Sessions.For(guid)) do
        if session.imported then
            out.sessions = out.sessions + 1
            out.met = session
        end
    end
    for _, visit in ipairs(ns.Instances.For(guid)) do
        if visit.imported then out.visits = out.visits + 1 end
    end
    return out
end

-- The glimpse of `guid`, read now; nil for a diary entry (they have a
-- page), one of the user's own characters, or someone with no record:
--   guid, name    their full name as the record has it last
--   record        the character record (level, race, class, faction, seen)
--   first         where they were first seen (First, above), or nil
--   hinge         the first interaction row that `matters`, or nil (a thin
--                 glimpse: opened from a witness card or a free card's strip)
--   after         the rows that matter after the hinge, newest first, at
--                 most LOOK.after; `more` how many past those
--   seen          { days, since, count } from the sightings' summary, or
--                 nil where they were never sighted
--   ["until"]     Glimpse.Until's time; nil when `kept`
--   kept          true: an import keeps them (Core/Import/Store.lua), so
--                 they stay until forgotten or removed with the import.
--                 The foot strip says so instead of a date
--                 (UI/Words/Person.lua's GlimpseFoot)
--   imported      what imports keep of them (Imported, above), or nil: the
--                 page's note in the hinge's place where there is no hinge
function Glimpse.Of(guid, now)
    guid = ns.SafeGUID(guid)
    if not guid or ns.Diary.Get(guid) then return nil end
    local record = ns.db.characters[guid]
    if not record or record.isSelf or ns.OwnCharacters()[guid] then return nil end
    now = now or ns.Now()

    local g = { guid = guid, record = record, now = now,
        name = ns.Characters.FullName(guid) or ns.Characters.Name(guid) or "" }
    g.first = First(guid, record, now)

    -- The hinge, through the plate's own reader (they are not in the
    -- diary, so it is a row or nothing); then what came after it.
    local ctx = { diary = ns.db.diary, interactions = ns.db.interactions, characters = ns.db.characters }
    local hinge, _, how = ns.JourneyRecap.Hinge(guid, ctx)
    if how == "row" then g.hinge = hinge end
    if not g.hinge then
        -- No firstSeen to gate on: the first row that matters all the same.
        for _, row in ipairs(ns.Interactions.For(guid) or {}) do
            if Matters(row) then
                g.hinge = row
                break
            end
        end
    end
    local later = {}
    local past = false
    for _, row in ipairs(ns.Interactions.For(guid) or {}) do
        if row == g.hinge then
            past = true
        elseif past and Matters(row) then
            later[#later + 1] = row
        end
    end
    g.after, g.more = {}, 0
    for i = #later, 1, -1 do
        if #g.after < LOOK.after then g.after[#g.after + 1] = later[i] else g.more = g.more + 1 end
    end

    local summary = ns.Sightings.Summary(guid)
    if summary then g.seen = { days = summary.days or 1, since = summary.first, count = summary.count } end
    g.kept = ns.Import ~= nil and ns.Import.KeepsPerson(guid) or nil
    g["until"] = Glimpse.Until(guid)
    g.imported = Imported(guid)
    return g
end

-- Where adding them from the glimpse says they were met (the user's
-- decision 2, and the proposal's data check, 5 Nov 2026): the hinge row's
-- own place, the user's own position when it was written (zone, mapID, x,
-- y, instanceID; rows keep no subzone). Its coordinates are optional: none
-- inside an instance (zone only, by design), none outdoors where the
-- position was secret, and no zone through a loading screen. So, in order:
-- the row's place, its spot filled from the user's route at the row's time
-- (Recap.WhereAt, as the person plate's Spot does) where the row has none
-- and was not inside; the route alone where the row has no place at all;
-- and nil, so Diary.Add takes ns.Where() as adding always has.
-- Without a hinge, someone an import keeps was met where their oldest
-- imported session began (ImportedWhere): not where the player stands as
-- they add them.
local function ImportedWhere(g)
    local session = g and g.imported and g.imported.met
    if not (session and session.startedAt) then return nil end
    local zone = session.zones and session.zones[1]
    local j = session.me and ns.Journey.For(session.me)
    local map, x, y
    if j then map, x, y = ns.JourneyRecap.WhereAt(j, session.startedAt) end
    if not (zone or map) then return nil end
    -- (the zone the spot is on where there is one, so the two agree)
    return { zone = map and ns.MapName(map) or zone, mapID = map, x = x, y = y }
end

function Glimpse.Where(g)
    local row = g and g.hinge
    if not row then return ImportedWhere(g) end
    -- (met as a battleground's raid formed: in the battleground, zone only,
    -- as a row inside an instance is)
    local m = row.time and MatchOf(g.guid, row.time, row.me)
    if m and m.mapName then return { zone = m.mapName, instanceID = m.map } end
    local j = row.me and ns.Journey.For(row.me)
    local map, x, y
    if j and row.time and not row.instanceID and not row.x then
        map, x, y = ns.JourneyRecap.WhereAt(j, row.time)
    end
    if row.zone or row.mapID then
        local where = { zone = row.zone, mapID = row.mapID, x = row.x, y = row.y, instanceID = row.instanceID }
        if x and not where.x and (not where.mapID or where.mapID == map) then
            where.mapID, where.x, where.y = map, x, y
        end
        return where
    end
    if x then return { zone = ns.MapName(map), mapID = map, x = x, y = y } end
    return nil
end

-- Adds them from the glimpse (its foot strip's link): one click, as
-- Recently nearby's "+ Add" is, at the place they were met (Glimpse.Where).
-- `source` "journey" is a new value of the existing free addedContext.source
-- (no schema step: nothing is reinterpreted). Returns Diary.Add's entry and
-- whether it was new.
function Glimpse.Add(guid)
    local g = Glimpse.Of(guid)
    if not g then return ns.Diary.Get(guid), false end
    return ns.Diary.Add(g.guid, { source = "journey", where = Glimpse.Where(g) })
end
