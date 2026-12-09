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

-- What the glimpse gathers for its ledger: at most `after` items, newest
-- first (the page's ledger lines, UI/Journal/Glimpse.lua's GLIMPSE.ledger),
-- the rest counted as `more`.
local LOOK = { after = 3 }
Glimpse.LOOK = LOOK

-- Ranks at or below this are headline moments (stranger-glimpse-v2, 9 Dec
-- 2026: fights, witnesses, dungeon visits, battleground matches, duels,
-- campfires). Everyday `matters` rows rank 7..9.
local HEADLINE_RANK = ns.PersonPlate and ns.PersonPlate.HEADLINE_RANK or 6
local VISIT_RANK = ns.PersonPlate and ns.PersonPlate.RANK and ns.PersonPlate.RANK.visit or 5
local MATCH_RANK = 5
local LAST = ns.PersonPlate and ns.PersonPlate.LAST or 9
Glimpse.HEADLINE_RANK = HEADLINE_RANK

-- Whether `row`'s kind is one that makes a person matter (Core/Rows.lua's
-- `matters`): grouping, trading, a whisper, a /say.
local function Matters(row)
    return ns.Rows.Get(row.type).matters == true
end

-- Whether `row` belongs on a stranger's glimpse: any non-hidden,
-- non-observed row that either `matters` or marks a timeline `moment`
-- (Core/Rows.lua metadata only; Core names no feature).
local function NotableRow(row)
    local spec = ns.Rows.Get(row.type)
    if spec.hidden or spec.observed then return false end
    if spec.matters == true then return true end
    return type(spec.moment) == "function" and spec.moment(row) == true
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
--   featured      the headline item for Note 2 (best item with rank <= 6,
--                 lowest rank then newest time; else `hinge` wrapped as a
--                 "row" item; else nil). Items are { kind = "row"|"visit"|
--                 "match", time, rank, me, ... }
--   after         up to LOOK.after other collected items (headline items
--                 prioritized over everyday rows, then sorted newest-first
--                 by time); `more` how many unshown candidates remain
--   afterAllLater true when every item in `after` is at or after `featured`
--   lastSeen      newest of record.seen and Sightings.Latest(guid), or nil
--   seen          { days, since, count } from the sightings' summary, or
--                 nil where they were never sighted
--   ["until"]     Glimpse.Until's time; nil when `kept`
--   kept          true: an import keeps them (Core/Import/Store.lua), so
--                 they stay until forgotten or removed with the import.
--                 The foot strip says so instead of a date
--                 (UI/Words/Person.lua's GlimpseFoot)
--   imported      what imports keep of them (Imported, above), or nil: the
--                 page's note in the hinge's place where there is no featured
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
    -- diary, so it is a row or nothing).
    local ctx = { diary = ns.db.diary, interactions = ns.db.interactions, characters = ns.db.characters }
    local hinge, _, how = ns.JourneyRecap.Hinge(guid, ctx)
    if how == "row" then g.hinge = hinge end
    local interactions = ns.Interactions.For(guid) or {}
    if not g.hinge then
        -- No firstSeen to gate on: the first row that matters all the same.
        for _, row in ipairs(interactions) do
            if Matters(row) then
                g.hinge = row
                break
            end
        end
    end

    -- Collect real shared history: live dungeon/raid visits, battleground
    -- matches, and notable interaction rows (skipping any group_join that
    -- belongs to a collected battleground match so a BG is never duplicated).
    local items = {}

    local visits = {}
    for _, visit in ipairs(ns.Instances.For(guid)) do
        if not visit.imported then visits[#visits + 1] = visit end
    end
    table.sort(visits, function(a, b)
        local at, bt = a.startedAt or 0, b.startedAt or 0
        if at ~= bt then return at < bt end
        return (a.id or 0) < (b.id or 0)
    end)
    for _, visit in ipairs(visits) do
        items[#items + 1] = { kind = "visit", time = visit.startedAt or 0, rank = VISIT_RANK,
            visit = visit, me = visit.me }
    end

    local matchSet, hasMatches = {}, false
    if ns.Matches and ns.Matches.For then
        for _, hit in ipairs(ns.Matches.For(guid)) do
            matchSet[hit.match] = true
            hasMatches = true
            items[#items + 1] = { kind = "match", time = hit.match.startedAt or 0, rank = MATCH_RANK,
                match = hit.match, row = hit.row, side = hit.side, me = hit.match.me }
        end
    end

    local pastHinge = false
    local hingeItem
    local afterHinge = {}
    for _, row in ipairs(interactions) do
        local isHinge = row == g.hinge
        if NotableRow(row) then
            local dupBG = hasMatches and row.type == "group_join" and row.time
                and matchSet[MatchOf(guid, row.time, row.me)]
            if not dupBG then
                local spec = ns.Rows.Get(row.type)
                local rank = type(spec.plate) == "number" and spec.plate or LAST
                local item = { kind = "row", time = row.time or 0, rank = rank, row = row, me = row.me }
                items[#items + 1] = item
                if isHinge then
                    hingeItem = item
                elseif pastHinge then
                    afterHinge[item] = true
                end
            end
        end
        if isHinge then pastHinge = true end
    end

    -- Featured item for Note 2: best headline moment (lowest rank, newest
    -- time on tie), else `g.hinge` wrapped as a row item, else nil.
    local best
    for _, item in ipairs(items) do
        if item.rank <= HEADLINE_RANK then
            if not best or item.rank < best.rank or (item.rank == best.rank and item.time > best.time) then
                best = item
            end
        end
    end
    local featuredIsHeadline = best ~= nil
    if best then
        g.featured = best
    elseif g.hinge then
        if hingeItem then
            g.featured = hingeItem
        else
            local spec = ns.Rows.Get(g.hinge.type)
            local rank = type(spec.plate) == "number" and spec.plate or LAST
            g.featured = { kind = "row", time = g.hinge.time or 0, rank = rank, row = g.hinge, me = g.hinge.me }
        end
    end

    -- Ledger candidates: every other item when featured is a headline, else
    -- only the items strictly after `g.hinge` (matching JRN-23 chronological
    -- behaviour). Headlines beat everyday rows when trimming to LOOK.after;
    -- chosen items are ordered newest-first, preserving pick order on ties.
    local candidates = {}
    if featuredIsHeadline then
        for i, item in ipairs(items) do
            if item ~= g.featured then candidates[#candidates + 1] = { item = item, seq = i } end
        end
    elseif g.featured then
        for i, item in ipairs(items) do
            if afterHinge[item] then candidates[#candidates + 1] = { item = item, seq = i } end
        end
    end

    local headlines, everyday = {}, {}
    for _, entry in ipairs(candidates) do
        if entry.item.rank <= HEADLINE_RANK then
            headlines[#headlines + 1] = entry
        else
            everyday[#everyday + 1] = entry
        end
    end
    table.sort(headlines, function(a, b)
        if a.item.time ~= b.item.time then return a.item.time > b.item.time end
        if a.item.rank ~= b.item.rank then return a.item.rank < b.item.rank end
        return a.seq > b.seq
    end)
    table.sort(everyday, function(a, b)
        if a.item.time ~= b.item.time then return a.item.time > b.item.time end
        return a.seq > b.seq
    end)

    local chosen = {}
    for _, entry in ipairs(headlines) do
        if #chosen < LOOK.after then chosen[#chosen + 1] = entry end
    end
    for _, entry in ipairs(everyday) do
        if #chosen < LOOK.after then chosen[#chosen + 1] = entry end
    end
    for i, entry in ipairs(chosen) do entry.pickPos = i end
    table.sort(chosen, function(a, b)
        if a.item.time ~= b.item.time then return a.item.time > b.item.time end
        return a.pickPos < b.pickPos
    end)

    g.after = {}
    for i, entry in ipairs(chosen) do g.after[i] = entry.item end
    g.more = #candidates - #g.after

    local featuredTime = g.featured and g.featured.time or 0
    local allLater = true
    for _, item in ipairs(g.after) do
        if (item.time or 0) < featuredTime then
            allLater = false
            break
        end
    end
    g.afterAllLater = allLater

    local seen = record.seen
    local latest = ns.Sightings.Latest(guid)
    if latest and (not seen or (latest.time or 0) > (seen.time or 0)) then
        seen = latest
    end
    g.lastSeen = seen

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

local function RowWhere(guid, row)
    -- (met as a battleground's raid formed: in the battleground, zone only,
    -- as a row inside an instance is)
    local m = guid and row.time and MatchOf(guid, row.time, row.me)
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

function Glimpse.Where(g)
    if g and g.hinge then return RowWhere(g.guid, g.hinge) end
    local f = g and g.featured
    if f then
        if f.kind == "row" and f.row then return RowWhere(g.guid, f.row) end
        if f.kind == "visit" and f.visit then
            return f.visit.name and f.visit.name ~= ""
                and { zone = f.visit.name, instanceID = f.visit.instanceID } or nil
        end
        if f.kind == "match" and f.match then
            return f.match.mapName and f.match.mapName ~= ""
                and { zone = f.match.mapName, instanceID = f.match.map } or nil
        end
        return nil
    end
    return ImportedWhere(g)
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
