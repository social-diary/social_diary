-- What another addon's save brought in (.claude/features/rt60-import.md):
-- the store an import is committed to, taken back out of, and asked about.
--
-- A reader of another addon's save (Core/Bridges/<Name>/) turns it into a
-- bundle already in Social Diary's own shapes, and hands it to Commit. Only
-- this file writes it into the diary, and only this file takes it out:
--
--   bundle = {
--     source = "rt60", journeyId, from = srcGUID, me = targetGUID,
--     fromName, fromClass, fromLevel, addon, cutoff, through,
--     people   = { [guid] = { record = { names = { { first, surname,
--                firstSeen, lastSeen } }, class, race, sex, level, guild,
--                firstSeen, lastSeen }, summary = { first, last, groups,
--                seconds, raids, raidSeconds, dungeons, raidRuns, name } } },
--     sessions = { <Core/Sessions.lua's record, closed, no id> },
--     visits   = { <Core/Instances.lua's record, closed, no id; `sessionRefs`
--                = { i, ... } places in `sessions`, becoming sessionIds> },
--     route    = { startedAt, startLevel, startMapID (optional: where the
--                imported road begins), segments = { segment tables or
--                lines }, levels = { [n] = { at, mapID, x, y } },
--                sittings = { "from;to" }, and any route list by its name
--                (deaths, duels, skillCaps, ...) = { { t, ... } } },
--   }
--
-- What it is saved as, in the diary in use (DIARY.imports, Core/DB.lua):
--
--   imports[source] = {
--     runs = { [journeyId] = { at, addon, from, fromName, fromClass,
--              fromLevel, me, cutoff, through, counts,
--              segments = { [line] = true }, sittings = { [line] = true }
--              (the lines it added: a line has no room for a tag),
--              before = { startedAt, startLevel, startMapID, now } (what
--              the road began with, where the import moved its start back;
--              false for nil), created (true: the import made the road) } },
--     people = { [guid] = { [journeyId] = { first, last, groups, seconds,
--                raids, raidSeconds, dungeons, raidRuns, name,
--                before = { [field] = { old or false, new } } } } },
--   }
--
-- The rules (the mapping study, 29 Nov 2026):
--   * Never through Characters.Observe: it sets lastSeen to the time it is
--     handed, which would move a record's last sighting back. A record is
--     merged fill-only: firstSeen the earlier, lastSeen the later, a name
--     only where it has none, class and the rest only where it has none or
--     the import saw them later than anything here did.
--   * Idempotent by journeyId: Commit takes out everything a run of that
--     journey brought first, so importing again rebuilds, never adds.
--   * Everything brought in carries `imported = "<source>:<journeyId>"`:
--     sessions, visits, levels and the route lists' records. Segments and
--     sittings are lines, which have no room for it, so the run keeps the
--     lines it added instead.
--   * Remove puts a record's fields back where they still say what the
--     import wrote, and lets go of who it kept: an imported person no
--     longer kept falls to the usual retention (Characters.Prune).
--   * Retention: everyone in imports[*].people stays a table and is never
--     pruned (KeepsPerson; Core/Strangers.lua's Stays reads the store
--     itself, as it runs on a diary as saved).
--
-- Nothing here walks db.characters or db.sightings: a person is asked for
-- by GUID, which unpacks a packed stranger (Core/Strangers.lua).

local addonName, ns = ...

local Import = {}
ns.Import = Import

-- Fields of a record the import fills where it can (fill-only).
local FILLED = { "class", "race", "sex", "level", "guild" }
-- A summary's own fields: copied, nothing else.
local SUMMARY = { "first", "last", "groups", "seconds", "raids", "raidSeconds", "dungeons", "raidRuns", "name" }

--------------------------------------------------------------------------
-- The store
--------------------------------------------------------------------------

local function Imports()
    local d = ns.db
    if not d then return nil end
    if type(d.imports) ~= "table" then d.imports = {} end
    return d.imports
end

local function Source(name, make)
    local imports = Imports()
    if not imports then return nil end
    local s = imports[name]
    if type(s) ~= "table" then
        if not make then return nil end
        s = {}
        imports[name] = s
    end
    if type(s.runs) ~= "table" then s.runs = {} end
    if type(s.people) ~= "table" then s.people = {} end
    return s
end

-- The source a run of `journeyId` is under, and the run.
local function Find(journeyId)
    local imports = Imports()
    if not imports or journeyId == nil then return nil end
    for name, s in pairs(imports) do
        if type(s) == "table" and type(s.runs) == "table" and type(s.runs[journeyId]) == "table" then
            return name, s.runs[journeyId]
        end
    end
    return nil
end

local function Tag(source, journeyId)
    return tostring(source) .. ":" .. tostring(journeyId)
end

local function Number(v) return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge end

-- A table and the tables in it, copied: what is saved is never the
-- bundle's own (Commit may be handed the same bundle again).
local function Copy(t)
    if type(t) ~= "table" then return t end
    local out = {}
    for key, value in pairs(t) do out[key] = Copy(value) end
    return out
end

--------------------------------------------------------------------------
-- Records, fill-only
--------------------------------------------------------------------------

-- `rec` (the bundle's record) merged into the diary's record for `guid`,
-- made if there is none. Returns what it changed, { [field] = { old or
-- false, new } }, so Remove can put each back.
--
-- `carry` (Import again): the `before` of the earlier run of this journey,
-- whose writing the record still holds (Take left it). The record is put
-- back from it first -- each field still the import's goes back to what
-- it was, the names it gave go, a record it made is made again -- and the
-- merge then runs as on the record before any import of the journey, so
-- the same bundle writes the same `before` (the lead's decision, 29 Nov
-- 2026, rt60_import's "importing the same journey twice").
--
-- As in Unmerge, a record seen since the earlier run (lastSeen past `at`,
-- its time) keeps its class, level and the rest, and its names: the diary's
-- own word now (a live read updates the newest name in place). A time
-- the record no longer holds as the import wrote it (another run moved it
-- on since) keeps the earlier run's pair, so the chain of hand-offs
-- between runs (Unmerge's `others`) still leads back to the diary's own.
local function Merge(guid, rec, carry, at)
    local record = ns.db.characters[guid]
    local before = {}
    local first, last = rec.firstSeen, rec.lastSeen
    if not Number(first) then first = last end
    if not Number(last) then last = first end

    local made, kept = false, {}
    if type(carry) == "table" and type(record) == "table" then
        local seenSince = Number(at) and Number(record.lastSeen) and record.lastSeen > at
        for key, pair in pairs(carry) do
            local timed = key == "firstSeen" or key == "lastSeen"
            if type(pair) == "table" and key ~= "names" and key ~= "created" then
                if record[key] == pair[2] and (timed or not seenSince) then
                    if pair[1] == false then record[key] = nil else record[key] = pair[1] end
                elseif timed then
                    kept[key] = pair
                end
            end
        end
        local names = carry.names
        if type(names) == "table" and type(record.names) == "table" and #record.names == names[2]
            and not seenSince then
            record.names = {}
        end
        made = carry.created ~= nil
    end

    if type(record) ~= "table" then
        record = { guid = guid, names = {} }
        ns.db.characters[guid] = record
        made = true
    end
    if made then before.created = { false, true } end
    if type(record.names) ~= "table" then record.names = {} end

    -- Who saw them later, this diary or the import: their class, level and
    -- guild are that one's word.
    local newer = Number(last) and last > (record.lastSeen or record.firstSeen or 0)

    if Number(first) and (record.firstSeen == nil or first < record.firstSeen) then
        before.firstSeen = { record.firstSeen or false, first }
        record.firstSeen = first
    end
    if Number(last) and (record.lastSeen == nil or last > record.lastSeen) then
        before.lastSeen = { record.lastSeen or false, last }
        record.lastSeen = last
    end

    -- A name only where the record has none: a rename is history this
    -- diary keeps in order (DIA-9), and the import cannot say where in it
    -- its name belongs.
    if #record.names == 0 and type(rec.names) == "table" then
        for _, n in ipairs(rec.names) do
            if type(n) == "table" and type(n.first) == "string" and n.first ~= "" then
                record.names[#record.names + 1] = { first = n.first, surname = n.surname,
                    firstSeen = n.firstSeen or first, lastSeen = n.lastSeen or last }
            end
        end
        if #record.names > 0 then before.names = { false, #record.names } end
    end

    for _, key in ipairs(FILLED) do
        local value = rec[key]
        if value ~= nil and value ~= record[key] and (record[key] == nil or newer) then
            before[key] = { record[key] == nil and false or record[key], value }
            record[key] = value
        end
    end
    for key, pair in pairs(kept) do
        if before[key] == nil then before[key] = pair end
    end
    if ns.OwnCharacters and (ns.OwnCharacters() or {})[guid] then record.isSelf = true end
    return before
end

-- `before` put back where the record still says what the import wrote.
--
-- A record the import made goes, unless something else holds it now: the
-- diary, the buffer, a sighting, another import, or a sighting of its own
-- since (lastSeen no longer the import's). Held, it is left whole, to the
-- usual retention: blanked, it would show a bare GUID, and a record without
-- firstSeen never packs. Names are never taken back from a record that
-- stays: given only to a nameless one, and a name is never wrong. Asked
-- once the run's summary of them is gone, so KeepsPerson means others.
--
-- `at` is when the run was committed: a record seen since (lastSeen past
-- it, which only a live observation moves there) keeps its class, level
-- and the rest, as the diary's own word now. `others` are the summaries
-- other runs still hold of them ({ [journeyId] = summary }): firstSeen
-- never goes back later than the earliest of their `first`, nor lastSeen
-- earlier than the latest of their `last`.
local function Unmerge(guid, before, at, others)
    if type(before) ~= "table" then return end
    local record = ns.db.characters[guid]
    if type(record) ~= "table" then return end
    if before.created then
        local last = before.lastSeen and before.lastSeen[2]
        local held = ns.Diary.IsDiary(guid) or ns.db.interactions[guid] ~= nil or ns.db.sightings[guid] ~= nil
            or Import.KeepsPerson(guid) or guid == ns.ownGUID or record.isSelf or record.lastSeen ~= last
        if not held then ns.db.characters[guid] = nil end
        return
    end
    local seenSince = Number(at) and Number(record.lastSeen) and record.lastSeen > at
    for key, pair in pairs(before) do
        local timed = key == "firstSeen" or key == "lastSeen"
        if type(pair) == "table" and key ~= "names" and record[key] == pair[2] and (timed or not seenSince) then
            if pair[1] == false then record[key] = nil else record[key] = pair[1] end
        end
    end
    -- Clamped to another run, that run now holds the change: it is handed
    -- what the record had before (this run's `before`, as the road's start
    -- is handed on), so removing it in turn goes back to the diary's own.
    local earliest, latest
    for _, summary in pairs(type(others) == "table" and others or {}) do
        if type(summary) == "table" then
            if Number(summary.first) and (earliest == nil or summary.first < earliest.first) then earliest = summary end
            if Number(summary.last) and (latest == nil or summary.last > latest.last) then latest = summary end
        end
    end
    local function Hand(summary, key, value)
        if type(summary.before) ~= "table" then summary.before = {} end
        summary.before[key] = { record[key] == nil and false or record[key], value }
        record[key] = value
    end
    if earliest and (record.firstSeen == nil or earliest.first < record.firstSeen) then
        Hand(earliest, "firstSeen", earliest.first)
    end
    if latest and (record.lastSeen == nil or latest.last > record.lastSeen) then
        Hand(latest, "lastSeen", latest.last)
    end
end

--------------------------------------------------------------------------
-- The route
--------------------------------------------------------------------------

local SPECIAL = { startedAt = true, startLevel = true, startMapID = true, segments = true, levels = true,
    sittings = true }

local function SittingFrom(line)
    local from = type(line) == "string" and line:match("^(%d+);")
    return from and tonumber(from)
end

-- The open stop a merge may still join (Core/Journey.lua's Merge) points at
-- its segment by place: after the list is rebuilt, the same segment's new
-- place, or none.
local function Rehold(j, raw, old)
    local held = type(j.open) == "table" and j.open.held
    if type(held) ~= "table" then return end
    local item = held.index and old[held.index]
    held.index = nil
    if item == nil then
        j.open.held = nil
        return
    end
    for i = #raw, 1, -1 do
        if raw[i] == item then
            held.index = i
            return
        end
    end
    j.open.held = nil
end

-- Each saved segment's start, by its place in j.segments. Read here rather
-- than through Journey.Segments, whose list skips a line it cannot read and
-- so would not line up: such a line keeps the start before it, and its place.
local function Starts(j)
    local starts, last = {}, 0
    for i, item in ipairs(j.segments or {}) do
        local seg = type(item) == "table" and item or (type(item) == "string" and ns.Journey.Unpack(item))
        if type(seg) == "table" and Number(seg.from) then last = seg.from end
        starts[i] = { from = last }
    end
    return starts
end

-- `items` (segment tables, or lines) into j.segments, packed, in time
-- order, own ones first where two start at the same second. Returns the
-- lines added, as a set (the run keeps it for Remove).
local function AddSegments(j, items)
    local Journey = ns.Journey
    local old = j.segments or {}
    -- A line the road already has is the character's own (or another
    -- run's): not added again, so it is never in this run's set, and
    -- Remove can never take it.
    local merged, have = {}, {}
    for i, s in ipairs(Starts(j)) do
        merged[#merged + 1] = { from = s.from, raw = old[i], order = i }
        if type(old[i]) == "string" then have[old[i]] = true end
    end
    local n, lines, added = #merged, {}, 0
    for _, item in ipairs(items) do
        local seg, line
        if type(item) == "string" then
            line, seg = item, Journey.Unpack(item)
        elseif type(item) == "table" then
            seg = item
            local ok, packed = pcall(Journey.Pack, item)
            line = ok and packed or nil
        end
        if type(seg) == "table" and line and Number(seg.from) and not lines[line] and not have[line] then
            n = n + 1
            merged[n] = { from = seg.from, raw = line, order = n }
            lines[line] = true
            added = added + 1
        end
    end
    if added == 0 then return nil, 0 end
    table.sort(merged, function(a, b)
        if a.from ~= b.from then return a.from < b.from end
        return a.order < b.order
    end)
    local raw = {}
    for i, m in ipairs(merged) do raw[i] = m.raw end
    j.segments = raw
    Rehold(j, raw, old)
    return lines, added
end

-- The segments whose lines are in `lines` taken out.
local function DropSegments(j, lines)
    if type(j.segments) ~= "table" or type(lines) ~= "table" or next(lines) == nil then return end
    local old = j.segments
    local raw = {}
    for _, item in ipairs(old) do
        if not (type(item) == "string" and lines[item]) then raw[#raw + 1] = item end
    end
    j.segments = raw
    Rehold(j, raw, old)
end

-- `lines` ("from;to") into j.sittings, in time order. Returns the lines
-- added, as a set.
local function AddSittings(j, lines, again)
    if j.sittings == nil and ns.Sittings then
        -- Filled from the road as it is before the import, as Sittings.Note
        -- would on its first tick; after, the list is kept and not refilled.
        j.sittings = ns.Sittings.Lines(ns.Sittings.FromRoute(j))
    end
    j.sittings = type(j.sittings) == "table" and j.sittings or {}
    local have, all, set, added = {}, {}, {}, 0
    for i, line in ipairs(j.sittings) do
        have[line] = true
        all[#all + 1] = { from = SittingFrom(line) or 0, line = line, order = i }
    end
    -- Sittings.Note carries the last line on when a tick comes within the
    -- hour of its end: an imported sitting that ended less than that ago
    -- (another character's evening, just logged off) would take this
    -- character's evening into it. Left out; it is minutes of the past.
    -- `again`: lines put back by Undo, which passed this when first written.
    local recent = again and math.huge or ns.Now() - (ns.Sittings and ns.Sittings.GAP or 3600)
    for _, line in ipairs(lines) do
        local from = SittingFrom(line)
        local to = type(line) == "string" and tonumber(line:match(";(%d+)$") or "")
        if from and to and to < recent and not have[line] then
            have[line], set[line] = true, true
            all[#all + 1] = { from = from, line = line, order = #all + 1 }
            added = added + 1
        end
    end
    if added == 0 then return nil, 0 end
    table.sort(all, function(a, b)
        if a.from ~= b.from then return a.from < b.from end
        return a.order < b.order
    end)
    local list = {}
    for i, s in ipairs(all) do list[i] = s.line end
    j.sittings = list
    return set, added
end

local function DropSittings(j, lines)
    if type(j.sittings) ~= "table" or type(lines) ~= "table" or next(lines) == nil then return end
    local list = {}
    for _, line in ipairs(j.sittings) do
        if not lines[line] then list[#list + 1] = line end
    end
    j.sittings = list
end

-- A route list's records (each with `t`) into j[name], in time order.
local function AddList(j, name, records, tag)
    local list = type(j[name]) == "table" and j[name] or {}
    local added = 0
    for _, rec in ipairs(records) do
        if type(rec) == "table" and Number(rec.t) then
            rec = Copy(rec)
            rec.imported = tag
            list[#list + 1] = rec
            added = added + 1
        end
    end
    if added == 0 then return 0 end
    -- Stable by time: what was there keeps its order among equals.
    local order = {}
    for i, rec in ipairs(list) do order[rec] = i end
    table.sort(list, function(a, b)
        local ta, tb = type(a) == "table" and a.t or 0, type(b) == "table" and b.t or 0
        if ta ~= tb then return ta < tb end
        return order[a] < order[b]
    end)
    j[name] = list
    return added
end

-- A route table keyed by something of its own rather than a list
-- (route.chainStarts: { [firstQuestID] = { t, mapID, x, y, level } }): a
-- table with entries and no [1]. Its records are matched by key.
local function Keyed(t)
    return type(t) == "table" and t[1] == nil and next(t) ~= nil
end

-- Whether `k` is a place in `t`'s list part (the rest is keyed).
local function Listed(t, k)
    return type(k) == "number" and k >= 1 and k <= #t and k % 1 == 0
end

-- A keyed table's records into j[name], fill-only: a key the road already
-- has (the character's own, or another run's) keeps its record.
local function AddKeyed(j, name, records, tag)
    local t = type(j[name]) == "table" and j[name] or {}
    local added = 0
    for key, rec in pairs(records) do
        if type(rec) == "table" and t[key] == nil then
            rec = Copy(rec)
            rec.imported = tag
            t[key] = rec
            added = added + 1
        end
    end
    if added > 0 then j[name] = t end
    return added
end

local function CommitRoute(run, bundle, tag, counts)
    local route = bundle.route
    if type(route) ~= "table" or not ns.SafeGUID(bundle.me) then return end
    local Journey = ns.Journey
    local j = ns.db.journey[bundle.me]
    if type(j) ~= "table" then
        j = { levels = {}, segments = {}, marks = {} }
        ns.db.journey[bundle.me] = j
        run.created = true
    end
    j.levels, j.segments, j.marks = j.levels or {}, j.segments or {}, j.marks or {}

    -- Where the road begins, if the import's begins earlier. Unsaid, its
    -- first segment says when.
    local start = route.startedAt
    if not Number(start) then
        start = nil
        for _, seg in ipairs(type(route.segments) == "table" and route.segments or {}) do
            local from = type(seg) == "table" and seg.from
            if Number(from) and (start == nil or from < start) then start = from end
        end
    end
    -- The run's own start, moved or not: a later Remove of another run
    -- may hand the road's start to it.
    if start then run.start = { at = start, level = route.startLevel, mapID = route.startMapID } end
    if start and (j.startedAt == nil or start < j.startedAt) then
        run.before = { startedAt = j.startedAt or false, startLevel = j.startLevel or false,
            startMapID = j.startMapID or false, now = start }
        j.startedAt = start
        j.startLevel = route.startLevel or j.startLevel or 1
        j.startMapID = route.startMapID or j.startMapID
    end

    -- Sittings before segments: a road with no list yet fills it from its
    -- own segments, not the imported ones.
    run.sittings, counts.sittings = AddSittings(j, type(route.sittings) == "table" and route.sittings or {})
    run.segments, counts.segments = AddSegments(j, type(route.segments) == "table" and route.segments or {})

    local levels = 0
    for n, rec in pairs(type(route.levels) == "table" and route.levels or {}) do
        -- A level the character already has is its own.
        if type(n) == "number" and type(rec) == "table" and j.levels[n] == nil then
            rec = Copy(rec)
            rec.imported = tag
            j.levels[n] = rec
            levels = levels + 1
        end
    end
    counts.levels = levels

    for name, records in pairs(route) do
        if not SPECIAL[name] and type(name) == "string" and type(records) == "table" then
            local add = Keyed(records) and AddKeyed or AddList
            counts[name] = (counts[name] or 0) + add(j, name, records, tag)
        end
    end
    Journey.Touch()
end

-- Every other run onto `me`'s road, whatever its source.
local function OtherRuns(me, except)
    local list = {}
    for _, s in pairs(Imports() or {}) do
        if type(s) == "table" and type(s.runs) == "table" then
            for _, other in pairs(s.runs) do
                if type(other) == "table" and other ~= except and other.me == me then list[#list + 1] = other end
            end
        end
    end
    -- In commit order, so the hand-offs do not depend on pairs().
    table.sort(list, function(a, b) return (a.at or 0) < (b.at or 0) end)
    return list
end

local function RemoveRoute(run, tag)
    local j = type(run.me) == "string" and ns.db.journey[run.me]
    if type(j) ~= "table" then return end

    DropSegments(j, run.segments)
    DropSittings(j, run.sittings)
    for n, rec in pairs(j.levels or {}) do
        if type(rec) == "table" and rec.imported == tag then j.levels[n] = nil end
    end
    for name, list in pairs(j) do
        if type(list) == "table" and name ~= "levels" and name ~= "segments" and name ~= "sittings" then
            for i = #list, 1, -1 do
                local rec = list[i]
                if type(rec) == "table" and rec.imported == tag then table.remove(list, i) end
            end
            -- A keyed table's (chainStarts), by key.
            local drop = {}
            for key, rec in pairs(list) do
                if not Listed(list, key) and type(rec) == "table" and rec.imported == tag then drop[#drop + 1] = key end
            end
            for _, key in ipairs(drop) do list[key] = nil end
        end
    end

    -- The road's start, back to what it was before this run moved it. Two
    -- runs onto one road make a chain: each `before` is the start the one
    -- before it left. The start now being this run's, it goes back; being
    -- a later run's, that run's `before` (this run's start) becomes this
    -- run's own, so removing that one later goes back past both.
    local others = OtherRuns(run.me, run)
    local before = run.before
    if type(before) == "table" then
        if j.startedAt == before.now then
            local function Old(v) if v == false then return nil end return v end
            j.startedAt, j.startLevel, j.startMapID = Old(before.startedAt), Old(before.startLevel),
                Old(before.startMapID)
        else
            local next_
            for _, other in ipairs(others) do
                local b = other.before
                if type(b) == "table" and b.startedAt == before.now then next_ = other break end
            end
            if not next_ then
                for _, other in ipairs(others) do
                    local b = other.before
                    if type(b) == "table" and b.now == j.startedAt then next_ = other break end
                end
            end
            if next_ then
                next_.before.startedAt = before.startedAt
                next_.before.startLevel = before.startLevel
                next_.before.startMapID = before.startMapID
            end
        end
    end
    -- Gone back past a run still on the road that begins earlier than
    -- where the start is now (it never moved it: this run's was earlier):
    -- the start is that run's, and its `before` what it replaces.
    local earliest
    for _, other in ipairs(others) do
        local s = other.start
        if type(s) == "table" and Number(s.at) and (j.startedAt == nil or s.at < j.startedAt)
            and (earliest == nil or s.at < earliest.start.at) then
            earliest = other
        end
    end
    if earliest then
        local s = earliest.start
        earliest.before = { startedAt = j.startedAt or false, startLevel = j.startLevel or false,
            startMapID = j.startMapID or false, now = s.at }
        j.startedAt, j.startLevel, j.startMapID = s.at, s.level or j.startLevel or 1, s.mapID or j.startMapID
    end
    -- A road the import made: while another run is on it, that run made it
    -- now; with none left and nothing of the character's own on it, it goes.
    if run.created then
        if #others > 0 then
            others[1].created = true
        elseif #(j.segments or {}) == 0 and next(j.levels or {}) == nil and #(j.marks or {}) == 0
            and j.open == nil and j.startedAt == nil then
            local empty = true
            for key, value in pairs(j) do
                if type(value) == "table" and next(value) ~= nil and key ~= "sittings" then empty = false end
            end
            if empty then ns.db.journey[run.me] = nil end
        end
    end
    ns.Journey.Touch()
end

--------------------------------------------------------------------------
-- Sightings
--------------------------------------------------------------------------
--
-- Imported group members are seen (the user's decision, 29 Nov 2026), so
-- they are on Recently nearby: bundle.sightings = { [guid] = { row, ... } }
-- in Core/Sightings.lua's raw row shape. Each row carries the run's tag, as
-- a session does (a row is a table, and an imported person stays one:
-- Strangers' Stays), and the run keeps which GUIDs it wrote rows for
-- (`sighted`), so Take finds them by GUID and never walks db.sightings.
--
-- They are rows like any: the roll-up (Sightings.Rollup, at login) folds
-- those older than bufferDays into the record's summary and lets them go,
-- as it does live rows -- most imported rows go that way at the first
-- login. Remove takes the raw rows still there; what was already rolled up
-- stays in the summary, as a live sighting's would.

-- `rows` (already copied and tagged) into `guid`'s rows, in time order (the
-- reader takes the last hour as a suffix, Sightings.Record). By GUID: a
-- packed stranger unpacks.
local function AddRows(guid, rows)
    if #rows == 0 then return end
    local list = ns.db.sightings[guid]
    if type(list) ~= "table" then
        list = {}
        ns.db.sightings[guid] = list
    end
    local order = {}
    for i, row in ipairs(list) do order[row] = i end
    local n = #list
    for i, row in ipairs(rows) do
        list[n + i] = row
        order[row] = n + i
    end
    table.sort(list, function(a, b)
        local ta, tb = type(a) == "table" and a.time or 0, type(b) == "table" and b.time or 0
        if ta ~= tb then return ta < tb end
        return order[a] < order[b]
    end)
end

local function WriteSightings(bundle, tag, run, kept, counts)
    local sighted, n = {}, 0
    for guid, rows in pairs(type(bundle.sightings) == "table" and bundle.sightings or {}) do
        guid = ns.SafeGUID(guid)
        -- Only someone the run keeps: a row needs its record to fold into.
        if guid and kept[guid] and type(rows) == "table" then
            -- Rows of this journey the roll-up already folded into the
            -- summary (an earlier run's, Import again): not written raw
            -- again, or the summary would count them twice
            -- (Sightings' Fold keeps summary.rolled[tag]).
            local record = ns.db.characters[guid]
            local summary = type(record) == "table" and record.sightingSummary
            local rolled = type(summary) == "table" and type(summary.rolled) == "table" and summary.rolled[tag]
            local add = {}
            for _, row in ipairs(rows) do
                if type(row) == "table" and Number(row.time) and not (Number(rolled) and row.time <= rolled) then
                    row = Copy(row)
                    row.me = row.me or bundle.me
                    row.imported = tag
                    add[#add + 1] = row
                end
            end
            if #add > 0 then
                AddRows(guid, add)
                sighted[guid] = true
                n = n + #add
            end
        end
    end
    counts.sightings = n
    if n > 0 then
        run.sighted = sighted
        ns.TouchSeen()
    end
end

--------------------------------------------------------------------------
-- Gifts worn
--------------------------------------------------------------------------
--
-- An imported upgrade a diary entry traded you (route.upgrades, from =
-- "trade", its giver resolved to one `guid`) is a `gift_worn` row on their
-- timeline, as Features/Upgrades writes one live: only for people in the
-- diary (the lead's default, 29 Nov 2026; a stranger's row would be pruned
-- with the buffer anyway). Written here, not through Interactions.Add,
-- which would stamp it now and with the logged-in character; tagged like
-- the sightings, the run keeping whom it wrote for (`gifted`).

-- The diary entries the bundle's upgrades name as givers.
local function Givers(bundle)
    local out = {}
    local route = type(bundle.route) == "table" and bundle.route or {}
    for _, rec in ipairs(type(route.upgrades) == "table" and route.upgrades or {}) do
        local guid = type(rec) == "table" and rec.from == "trade" and ns.SafeGUID(rec.guid)
        if guid and ns.Diary.IsDiary(guid) then out[guid] = true end
    end
    return out
end

-- `rows` into `guid`'s interaction rows, in time order.
local function AddInteractions(guid, rows)
    if #rows == 0 then return end
    local list = ns.db.interactions[guid]
    if type(list) ~= "table" then
        list = {}
        ns.db.interactions[guid] = list
    end
    local order, n = {}, #list
    for i, row in ipairs(list) do order[row] = i end
    for i, row in ipairs(rows) do
        list[n + i] = row
        order[row] = n + i
    end
    table.sort(list, function(a, b)
        local ta, tb = type(a) == "table" and a.time or 0, type(b) == "table" and b.time or 0
        if ta ~= tb then return ta < tb end
        return order[a] < order[b]
    end)
end

local function WriteGifts(bundle, tag, run, counts)
    local route = type(bundle.route) == "table" and bundle.route or {}
    local byGuid, n = {}, 0
    for _, rec in ipairs(type(route.upgrades) == "table" and route.upgrades or {}) do
        local guid = type(rec) == "table" and rec.from == "trade" and ns.SafeGUID(rec.guid)
        if guid and Number(rec.t) and ns.Diary.IsDiary(guid) then
            local list = byGuid[guid] or {}
            byGuid[guid] = list
            list[#list + 1] = { type = "gift_worn", time = rec.t, me = bundle.me, mapID = rec.mapID,
                x = rec.x, y = rec.y, context = { link = rec.link }, imported = tag }
            n = n + 1
        end
    end
    counts.gifts = n
    if n == 0 then return end
    local gifted = {}
    for guid, rows in pairs(byGuid) do
        AddInteractions(guid, rows)
        gifted[guid] = true
    end
    run.gifted = gifted
    ns.TouchSeen()
end

-- The run's gift rows taken out of `guid`'s, by its tag.
local function DropGifts(guid, tag)
    local list = ns.db.interactions[guid]
    if type(list) ~= "table" then return end
    for i = #list, 1, -1 do
        local row = list[i]
        if type(row) == "table" and row.imported == tag then table.remove(list, i) end
    end
    if #list == 0 then ns.db.interactions[guid] = nil end
end

-- The run's raw rows taken out of `guid`'s, by its tag.
local function DropRows(guid, tag)
    local list = ns.db.sightings[guid]
    if type(list) ~= "table" then return end
    for i = #list, 1, -1 do
        local row = list[i]
        if type(row) == "table" and row.imported == tag then table.remove(list, i) end
    end
    if #list == 0 then ns.db.sightings[guid] = nil end
end

--------------------------------------------------------------------------
-- Commit and Remove
--------------------------------------------------------------------------

-- What a run of `journeyId` brought, taken out: its sessions and visits,
-- its route items, its people's summaries (each record's fields put back
-- where they still say what it wrote), and the run. Quiet: the callers
-- say so.
--
-- `carry` (Import again, Commit): the run's people are not unmerged. Their
-- records still hold what the run wrote, so a fresh merge would find
-- nothing to fill and forget what the record had before the import (and
-- that the import made it, where it did). Each summary's `before` is
-- handed over in carry.people instead, with the run's time in carry.at:
-- Write puts the record back from it and merges again (Merge's `carry`),
-- and unmerges whoever the new run no longer has.
local function Take(journeyId, carry)
    local source, run = Find(journeyId)
    if not source then return false end
    local tag = Tag(source, journeyId)
    local d = ns.db

    for id, session in pairs(d.sessions) do
        if type(session) == "table" and session.imported == tag then
            d.sessions[id] = nil
            if d.meta.openSession == id then d.meta.openSession = nil end
        end
    end
    local visits = {}
    for id, visit in pairs(d.instances) do
        if type(visit) == "table" and visit.imported == tag then visits[#visits + 1] = id end
    end
    for _, id in ipairs(visits) do ns.Instances.Remove(id) end

    RemoveRoute(run, tag)

    if type(run.gifted) == "table" then
        for guid in pairs(run.gifted) do DropGifts(guid, tag) end
    end

    -- Before the records: a made record with raw rows left counts as held.
    if type(run.sighted) == "table" then
        for guid in pairs(run.sighted) do DropRows(guid, tag) end
        ns.TouchSeen()
    end

    local s = Source(source)
    for guid, per in pairs(s.people) do
        local summary = type(per) == "table" and per[journeyId]
        if summary then
            per[journeyId] = nil
            if next(per) == nil then s.people[guid] = nil end
            if carry then
                carry.people[guid] = summary.before
            else
                Unmerge(guid, summary.before, run.at, per)
            end
        end
    end
    s.runs[journeyId] = nil
    if carry then carry.at = run.at end
    return true
end

local function Check(bundle)
    if type(bundle) ~= "table" then return "no bundle" end
    if type(bundle.source) ~= "string" or bundle.source == "" then return "no source" end
    local id = bundle.journeyId
    if (type(id) ~= "string" or id == "") and type(id) ~= "number" then return "no journeyId" end
    if not ns.SafeGUID(bundle.me) then return "no target" end
    return nil
end

local function Write(bundle, tag, carry)
    local carried = carry and carry.people or {}
    local s = Source(bundle.source, true)
    local counts = { people = 0, sessions = 0, visits = 0 }
    local run = { at = ns.Now(), addon = bundle.addon, from = bundle.from, fromName = bundle.fromName,
        fromClass = bundle.fromClass, fromLevel = bundle.fromLevel, me = bundle.me, cutoff = bundle.cutoff,
        through = bundle.through, counts = counts }
    -- In first, so a failure half-way is taken out by journeyId (Commit).
    s.runs[bundle.journeyId] = run

    local own = ns.OwnCharacters and ns.OwnCharacters() or {}
    local kept = {}
    for guid, person in pairs(type(bundle.people) == "table" and bundle.people or {}) do
        guid = ns.SafeGUID(guid)
        -- The user's own characters are theirs, never an import's person.
        if guid and type(person) == "table" and guid ~= bundle.me and guid ~= ns.ownGUID and not own[guid] then
            local summary = {}
            for _, key in ipairs(SUMMARY) do
                if type(person.summary) == "table" then summary[key] = person.summary[key] end
            end
            summary.before = Merge(guid, type(person.record) == "table" and person.record or {}, carried[guid], carry and carry.at)
            local per = type(s.people[guid]) == "table" and s.people[guid] or {}
            per[bundle.journeyId] = summary
            s.people[guid] = per
            kept[guid] = true
            counts.people = counts.people + 1
        end
    end
    -- Whom the earlier run of this journey had and this one has not: put
    -- back as Remove would.
    for guid, before in pairs(carried) do
        if not kept[guid] then Unmerge(guid, before, carry.at, s.people[guid]) end
    end

    -- Sessions: closed, under ids of their own, everyone in them someone
    -- the store keeps (or the diary already has).
    local ids = {}
    for i, given in ipairs(type(bundle.sessions) == "table" and bundle.sessions or {}) do
        if type(given) == "table" and Number(given.startedAt) and type(given.participants) == "table" then
            -- Copies, the bundle left as it came: committing it again
            -- (Import again) must find it the same.
            local session = Copy(given)
            local participants = {}
            for guid, p in pairs(given.participants) do
                if type(p) == "table" and (kept[guid] or ns.Diary.IsDiary(guid)) then
                    p = Copy(p)
                    p.done, p.noCredit = nil, nil
                    p.since = Number(p.since) and p.since or session.startedAt
                    p.last = Number(p.last) and p.last or p.since
                    p.seconds = Number(p.seconds) and p.seconds or 0
                    participants[guid] = p
                end
            end
            if next(participants) ~= nil then
                session.participants = participants
                session.id = nil
                session.me = bundle.me
                session.zones = type(session.zones) == "table" and session.zones or {}
                session.deaths = type(session.deaths) == "table" and session.deaths or {}
                session.others = Number(session.others) and session.others or 0
                session.source = session.source or "group"
                session.imported = tag
                if not Number(session.endedAt) then
                    local last = session.startedAt
                    for _, p in pairs(participants) do if p.last > last then last = p.last end end
                    session.endedAt = last
                end
                ids[i] = ns.Sessions.New(session).id
                counts.sessions = counts.sessions + 1
            end
        end
    end

    for _, given in ipairs(type(bundle.visits) == "table" and bundle.visits or {}) do
        if type(given) == "table" and Number(given.startedAt) then
            local visit = Copy(given)
            local sessionIds = {}
            for _, at in ipairs(type(given.sessionRefs) == "table" and given.sessionRefs or {}) do
                if ids[at] then sessionIds[#sessionIds + 1] = ids[at] end
            end
            visit.sessionRefs = nil
            visit.sessionIds = #sessionIds > 0 and sessionIds or nil
            visit.id = nil
            visit.me = bundle.me
            visit.members = type(visit.members) == "table" and visit.members or {}
            visit.endedAt = Number(visit.endedAt) and visit.endedAt or visit.startedAt
            visit.imported = tag
            ns.Instances.New(visit)
            counts.visits = counts.visits + 1
        end
    end

    WriteSightings(bundle, tag, run, kept, counts)
    WriteGifts(bundle, tag, run, counts)
    CommitRoute(run, bundle, tag, counts)
    return counts
end

--------------------------------------------------------------------------
-- What the player wrote on imported records, across Import again
--------------------------------------------------------------------------
--
-- A route record or a visit the import brought can carry the player's own
-- writing, `custom` (Core/Custom.lua, Core/RunNotes.lua). Import again
-- takes the old records out and writes new ones: the writing is taken off
-- the old ones first, by what the record is (a list's name and its time; a
-- level's number; a visit's start and instance), and laid on the new one
-- that is the same. Remove takes it with the import (the lead's decision,
-- 29 Nov 2026: the dialog says so).

local function ListKey(name, rec) return name .. ":" .. tostring(rec.t) end
local function VisitKey(visit) return tostring(visit.startedAt) .. ":" .. tostring(visit.instanceID) end

local function SaveWriting(journeyId)
    local source, run = Find(journeyId)
    if not source then return nil end
    local tag = Tag(source, journeyId)
    local saved = { lists = {}, levels = {}, visits = {} }
    local j = type(run.me) == "string" and ns.db.journey[run.me]
    if type(j) == "table" then
        for n, rec in pairs(type(j.levels) == "table" and j.levels or {}) do
            if type(rec) == "table" and rec.imported == tag and rec.custom ~= nil then
                saved.levels[n] = Copy(rec.custom)
            end
        end
        for name, list in pairs(j) do
            if type(list) == "table" and name ~= "levels" and name ~= "segments" and name ~= "sittings" then
                for _, rec in ipairs(list) do
                    if type(rec) == "table" and rec.imported == tag and rec.custom ~= nil and rec.t ~= nil then
                        saved.lists[ListKey(name, rec)] = Copy(rec.custom)
                    end
                end
                for key, rec in pairs(list) do
                    if not Listed(list, key) and type(rec) == "table" and rec.imported == tag and rec.custom ~= nil then
                        saved.lists[name .. "#" .. tostring(key)] = Copy(rec.custom)
                    end
                end
            end
        end
    end
    for _, visit in pairs(ns.db.instances) do
        if type(visit) == "table" and visit.imported == tag and visit.custom ~= nil then
            saved.visits[VisitKey(visit)] = Copy(visit.custom)
        end
    end
    return saved
end

local function LayWriting(saved, tag, me)
    if not saved then return end
    local j = type(me) == "string" and ns.db.journey[me]
    if type(j) == "table" then
        for n, rec in pairs(type(j.levels) == "table" and j.levels or {}) do
            if type(rec) == "table" and rec.imported == tag and rec.custom == nil then rec.custom = saved.levels[n] end
        end
        for name, list in pairs(j) do
            if type(list) == "table" and name ~= "levels" and name ~= "segments" and name ~= "sittings" then
                for _, rec in ipairs(list) do
                    if type(rec) == "table" and rec.imported == tag and rec.custom == nil and rec.t ~= nil then
                        rec.custom = saved.lists[ListKey(name, rec)]
                    end
                end
                for key, rec in pairs(list) do
                    if not Listed(list, key) and type(rec) == "table" and rec.imported == tag and rec.custom == nil then
                        rec.custom = saved.lists[name .. "#" .. tostring(key)]
                    end
                end
            end
        end
    end
    for _, visit in pairs(ns.db.instances) do
        if type(visit) == "table" and visit.imported == tag and visit.custom == nil then
            visit.custom = saved.visits[VisitKey(visit)]
        end
    end
end

-- A route list kept to its cap (Journey.T[name], as Journey.Append keeps
-- it), so the next record the game adds does not push out the player's
-- own: past the cap, this run's oldest go, never the character's own, nor
-- another run's, nor one the player wrote on (which counts against no cap,
-- as in Append). Returns how many went.
local function Cap(j, name, tag)
    local cap = ns.Journey.T[name]
    local list = j[name]
    if type(cap) ~= "number" or type(list) ~= "table" then return 0 end
    local Written = ns.Journey.Written
    local plain = 0
    for _, rec in ipairs(list) do
        if not (type(rec) == "table" and Written(rec)) then plain = plain + 1 end
    end
    local dropped, i = 0, 1
    while plain > cap and i <= #list do
        local rec = list[i]
        if type(rec) == "table" and rec.imported == tag and not Written(rec) then
            table.remove(list, i)
            plain, dropped = plain - 1, dropped + 1
        else
            i = i + 1
        end
    end
    return dropped
end

--------------------------------------------------------------------------
-- All or nothing
--------------------------------------------------------------------------
--
-- What Commit can change, kept before it starts, so a failure anywhere --
-- in taking the old run out or writing the new one -- leaves the diary as
-- it was, the old import whole. The stores Take and Write touch: the
-- sessions and visits (their entries; neither changes a kept one), the ids
-- and open markers in meta, the imports, the roads of both runs' targets,
-- and the records of everyone either run has (each by GUID).

local function Refill(t, from)
    for key in pairs(t) do t[key] = nil end
    for key, value in pairs(from) do t[key] = value end
end

local function Shallow(t)
    local out = {}
    for key, value in pairs(t) do out[key] = value end
    return out
end

-- PRV-3 across a rollback: someone forgotten (or everyone, a wipe) after a
-- snapshot was taken must not come back with it, by Undo or Restore (the
-- lead's decision, 29 Nov 2026: a Forget inside an "All characters" run
-- cancels it, and its rollback put the earlier import back, the forgotten
-- person in it). In memory only: each forget is stamped with a number from
-- the same count the snapshots take theirs from; whoever was forgotten
-- after a snapshot is forgotten again once it is put back, through every
-- store (ns.ForgetEverywhere), and after a wipe nothing is put back at all.
-- Let go of once no import runs and no handle is held (Tidy).
local stamp, forgotten, wipedAt = 0, {}, nil
local handles = setmetatable({}, { __mode = "k" })

local function Stamp()
    stamp = stamp + 1
    return stamp
end

local function Tidy()
    if ns.RT60 and ns.RT60.Running and ns.RT60.Running() then return end
    if next(handles) ~= nil then return end
    wipe(forgotten)
    wipedAt = nil
end

-- Whether a wipe came after `snap`; and everyone forgotten after it,
-- forgotten again (what was just put back of them goes).
local function WipedSince(snap)
    return wipedAt ~= nil and wipedAt > (snap.stamp or 0)
end

local function ForgetSince(snap)
    local again = {}
    for guid, at in pairs(forgotten) do
        if at > (snap.stamp or 0) then again[#again + 1] = guid end
    end
    -- Not calling the import off again (keepImport): this runs inside its
    -- rollback (Run.lua's Fail, then Undo), where a Cancel would start the
    -- rollback over while it is under way.
    for _, guid in ipairs(again) do ns.ForgetEverywhere(guid, { keepImport = true }) end
end

local function Snapshot(bundle)
    local d = ns.db
    local meta = d.meta
    local snap = {
        stamp = Stamp(),
        sessions = Shallow(d.sessions), instances = Shallow(d.instances),
        meta = { nextSessionId = meta.nextSessionId or false, openSession = meta.openSession or false,
            nextVisitId = meta.nextVisitId or false, openVisit = meta.openVisit or false },
        imports = Copy(Imports() or {}), journeys = {}, records = {},
    }
    local _, old = Find(bundle.journeyId)
    for _, me in ipairs({ bundle.me, old and old.me }) do
        if type(me) == "string" and snap.journeys[me] == nil then
            snap.journeys[me] = Copy(ns.db.journey[me]) or false
        end
    end
    local guids = {}
    for guid in pairs(type(bundle.people) == "table" and bundle.people or {}) do
        guid = ns.SafeGUID(guid)
        if guid then guids[guid] = true end
    end
    for _, s in pairs(Imports() or {}) do
        for guid, per in pairs(type(s) == "table" and type(s.people) == "table" and s.people or {}) do
            if type(per) == "table" and per[bundle.journeyId] ~= nil then guids[guid] = true end
        end
    end
    -- Each asked for by GUID (a packed stranger unpacks), never walked:
    -- their record and their raw sighting rows (only a run's people have
    -- rows from it).
    snap.sightings = {}
    for guid in pairs(guids) do
        snap.records[guid] = Copy(ns.db.characters[guid]) or false
        snap.sightings[guid] = Copy(ns.db.sightings[guid]) or false
    end
    -- The interaction rows of whom either run gives a gift row.
    snap.interactions = {}
    local givers = Givers(bundle)
    if old and type(old.gifted) == "table" then
        for guid in pairs(old.gifted) do givers[guid] = true end
    end
    for guid in pairs(givers) do snap.interactions[guid] = Copy(ns.db.interactions[guid]) or false end
    return snap
end

local function Restore(snap)
    if WipedSince(snap) then return end
    local d = ns.db
    Refill(d.sessions, snap.sessions)
    Refill(d.instances, snap.instances)
    -- Sessions back under ids the index never saw join (or gone from it).
    ns.Sessions.Reindex()
    for key, value in pairs(snap.meta) do
        if value == false then d.meta[key] = nil else d.meta[key] = value end
    end
    Refill(Imports(), snap.imports)
    for me, j in pairs(snap.journeys) do
        local now = ns.db.journey[me]
        if j == false then
            ns.db.journey[me] = nil
        elseif type(now) == "table" then
            -- In place: what holds the road (capture's open state) keeps it.
            Refill(now, j)
        else
            ns.db.journey[me] = j
        end
    end
    for guid, record in pairs(snap.records) do
        local now = ns.db.characters[guid]
        if record == false then
            ns.db.characters[guid] = nil
        elseif type(now) == "table" then
            Refill(now, record)
        else
            ns.db.characters[guid] = record
        end
    end
    for guid, rows in pairs(snap.sightings or {}) do
        if rows == false then
            ns.db.sightings[guid] = nil
        else
            ns.db.sightings[guid] = rows
        end
    end
    for guid, rows in pairs(snap.interactions or {}) do
        if rows == false then ns.db.interactions[guid] = nil else ns.db.interactions[guid] = rows end
    end
    ns.TouchSeen()
    ns.Journey.Touch()
    ForgetSince(snap)
end

-- `bundle` into the diary, in one go: whatever an earlier run of the same
-- journey brought is taken out first, so this is the whole of it, and the
-- player's writing on its records is carried over. Returns the counts of
-- what landed (`capped`: records left out to keep a route list within its
-- cap, where any were), or nil and why it did not. All or nothing: should
-- anything fail, the diary is as it was before, the earlier import whole.
function Import.Commit(bundle)
    local problem = Check(bundle)
    if problem then return nil, problem end
    local tag = Tag(bundle.source, bundle.journeyId)
    Tidy()
    local snap = Snapshot(bundle)

    local ok, counts = pcall(function()
        local saved = SaveWriting(bundle.journeyId)
        local carry = { people = {} }
        Take(bundle.journeyId, carry)
        local counts = Write(bundle, tag, carry)
        LayWriting(saved, tag, bundle.me)
        local j = ns.db.journey[bundle.me]
        local capped = 0
        if type(j) == "table" and type(bundle.route) == "table" then
            for name in pairs(bundle.route) do
                if type(name) == "string" and not SPECIAL[name] then
                    local n = Cap(j, name, tag)
                    if n > 0 then
                        capped = capped + n
                        counts[name] = (counts[name] or 0) - n
                    end
                end
            end
        end
        if capped > 0 then counts.capped = capped end
        return counts
    end)
    if not ok then
        Restore(snap)
        return nil, counts
    end
    ns.Touch()
    ns.Fire("SD_IMPORT_CHANGED", bundle.journeyId)
    -- The undo handle (Import.Undo): in memory only, never saved.
    local handle = { journeyId = bundle.journeyId, source = bundle.source, tag = tag, snap = snap }
    handles[handle] = true
    return counts, handle
end

-- What one Commit wrote taken out, and what it replaced put back: the
-- earlier run of that journey with its sessions, visits, route items and
-- the road's start, and its people's summaries with what it wrote on their
-- records. For "All characters", whose later failure rolls back the
-- earlier commits (Core/Bridges/RoadToSixty/Run.lua). A first import's undo
-- is Remove. Only what the two runs hold is touched: what the diary
-- recorded since stays.
function Import.Undo(handle)
    if type(handle) ~= "table" or type(handle.snap) ~= "table" then return false end
    local jid, tag, snap = handle.journeyId, handle.tag, handle.snap
    handles[handle] = nil
    -- After a wipe the diary is fresh: nothing of either run is left to
    -- take out, and nothing may be put back.
    if WipedSince(snap) then return true end
    Take(jid)

    local olds = snap.imports[handle.source]
    local old = type(olds) == "table" and type(olds.runs) == "table" and olds.runs[jid]
    if type(old) == "table" then
        local d = ns.db
        -- Its sessions and visits, the very tables Take let go of.
        for id, session in pairs(snap.sessions) do
            if type(session) == "table" and session.imported == tag and d.sessions[id] == nil then
                d.sessions[id] = session
            end
        end
        for id, visit in pairs(snap.instances) do
            if type(visit) == "table" and visit.imported == tag and d.instances[id] == nil then
                d.instances[id] = visit
            end
        end
        ns.Sessions.Reindex()

        -- The run and its summaries; each record as that run left it.
        local s = Source(handle.source, true)
        s.runs[jid] = Copy(old)
        for guid, per in pairs(type(olds.people) == "table" and olds.people or {}) do
            local summary = type(per) == "table" and per[jid]
            if type(summary) == "table" then
                local mine = type(s.people[guid]) == "table" and s.people[guid] or {}
                mine[jid] = Copy(summary)
                s.people[guid] = mine
                local before = type(summary.before) == "table" and summary.before or {}
                local record = ns.db.characters[guid]
                if type(record) ~= "table" then
                    local was = snap.records[guid]
                    if type(was) == "table" then ns.db.characters[guid] = Copy(was) end
                else
                    for key, pair in pairs(before) do
                        if type(pair) == "table" and key ~= "names" and key ~= "created" then
                            local now = record[key]
                            if now == nil and pair[1] == false or now == pair[1] then record[key] = pair[2] end
                        end
                    end
                end
            end
        end

        -- Its gift rows, likewise.
        if type(old.gifted) == "table" then
            for guid in pairs(old.gifted) do
                local back = {}
                local was = snap.interactions and snap.interactions[guid]
                for _, row in ipairs(type(was) == "table" and was or {}) do
                    if type(row) == "table" and row.imported == tag then back[#back + 1] = Copy(row) end
                end
                AddInteractions(guid, back)
            end
        end

        -- Its raw sighting rows, from the rows as they were: those of its
        -- tag, beside whatever each person has now.
        if type(old.sighted) == "table" then
            for guid in pairs(old.sighted) do
                local back = {}
                local was = snap.sightings and snap.sightings[guid]
                for _, row in ipairs(type(was) == "table" and was or {}) do
                    if type(row) == "table" and row.imported == tag then back[#back + 1] = Copy(row) end
                end
                AddRows(guid, back)
            end
            ns.TouchSeen()
        end

        -- Its route items, from the road as it was.
        local was = type(old.me) == "string" and snap.journeys[old.me]
        if type(was) == "table" then
            local j = ns.db.journey[old.me]
            if type(j) ~= "table" then
                j = { levels = {}, segments = {}, marks = {} }
                ns.db.journey[old.me] = j
            end
            j.levels, j.segments = j.levels or {}, j.segments or {}
            j.startedAt, j.startLevel, j.startMapID = was.startedAt, was.startLevel, was.startMapID
            -- Sittings first, and never filled from the road: a road Take
            -- deleted (made by the import, nothing of its own) comes back
            -- with no list, and AddSittings would fill one from the
            -- segments put back below -- sittings that were never there
            -- (the lead's run, 29 Nov 2026: a sitting at T0+10 before the
            -- one at T0+12000). Its list is what it had that no run owns.
            local sittings, mine = {}, type(old.sittings) == "table" and old.sittings or {}
            if type(j.sittings) ~= "table" then
                j.sittings = {}
                for _, line in ipairs(was.sittings or {}) do
                    if not mine[line] then j.sittings[#j.sittings + 1] = line end
                end
            end
            for _, line in ipairs(was.sittings or {}) do
                if mine[line] then sittings[#sittings + 1] = line end
            end
            AddSittings(j, sittings, true)
            local lines = {}
            for _, item in ipairs(was.segments or {}) do
                if type(item) == "string" and type(old.segments) == "table" and old.segments[item] then
                    lines[#lines + 1] = item
                end
            end
            AddSegments(j, lines)
            for n, rec in pairs(type(was.levels) == "table" and was.levels or {}) do
                if type(rec) == "table" and rec.imported == tag and j.levels[n] == nil then j.levels[n] = rec end
            end
            for name, list in pairs(was) do
                if type(list) == "table" and name ~= "levels" and name ~= "segments" and name ~= "sittings" then
                    local back = {}
                    for _, rec in ipairs(list) do
                        if type(rec) == "table" and rec.imported == tag then back[#back + 1] = rec end
                    end
                    -- AddList copies each whole, the player's writing with it.
                    if #back > 0 then AddList(j, name, back, tag) end
                    local keyed = {}
                    for key, rec in pairs(list) do
                        if not Listed(list, key) and type(rec) == "table" and rec.imported == tag then
                            keyed[key] = rec
                        end
                    end
                    if next(keyed) ~= nil then AddKeyed(j, name, keyed, tag) end
                end
            end
            ns.Journey.Touch()
        end
    end
    ForgetSince(snap)
    ns.Touch()
    ns.Fire("SD_IMPORT_CHANGED", jid)
    return true
end

-- The run of `journeyId` undone. Whether there was one.
function Import.Remove(journeyId)
    local done = Take(journeyId)
    if done then
        ns.Touch()
        ns.Fire("SD_IMPORT_CHANGED", journeyId)
    end
    return done
end

--------------------------------------------------------------------------
-- Reading
--------------------------------------------------------------------------

-- A run as the readers get it, copied. `segments` and `sittings` are the
-- lines it added ({ [line] = true }): a re-import onto another character
-- leaves them out of the road it compares against (Core/Bridges/RoadToSixty/
-- Run.lua), or they would read as the target's own.
local function RunCopy(source, journeyId, run)
    local counts = {}
    for key, n in pairs(type(run.counts) == "table" and run.counts or {}) do counts[key] = n end
    return { journeyId = journeyId, source = source, from = run.from, fromName = run.fromName,
        fromClass = run.fromClass, fromLevel = run.fromLevel, me = run.me, at = run.at, addon = run.addon,
        cutoff = run.cutoff, through = run.through, counts = counts,
        segments = Copy(type(run.segments) == "table" and run.segments or {}),
        sittings = Copy(type(run.sittings) == "table" and run.sittings or {}) }
end

-- The runs from `source` ("rt60"), newest first; every source's without one.
function Import.Runs(source)
    local list = {}
    local imports = Imports()
    if not imports then return list end
    for name, s in pairs(imports) do
        if (source == nil or name == source) and type(s) == "table" and type(s.runs) == "table" then
            for id, run in pairs(s.runs) do
                if type(run) == "table" then list[#list + 1] = RunCopy(name, id, run) end
            end
        end
    end
    table.sort(list, function(a, b)
        if (a.at or 0) ~= (b.at or 0) then return (a.at or 0) > (b.at or 0) end
        return tostring(a.journeyId) < tostring(b.journeyId)
    end)
    return list
end

-- One run, or nil.
function Import.Run(journeyId)
    local source, run = Find(journeyId)
    if not source then return nil end
    return RunCopy(source, journeyId, run)
end

-- What an import keeps of `guid`: { [journeyId] = summary } from `source`,
-- or nil.
function Import.Person(guid, source)
    local s = Source(source or "rt60")
    return s and s.people[guid] or nil
end

-- Whether an import keeps `guid`: a full record, never pruned
-- (Characters.Prune; Strangers' Stays asks the store itself).
function Import.KeepsPerson(guid)
    local imports = ns.db and ns.db.imports
    if type(imports) ~= "table" or guid == nil then return false end
    for _, s in pairs(imports) do
        if type(s) == "table" and type(s.people) == "table" and s.people[guid] ~= nil then return true end
    end
    return false
end

-- PRV-3: a forgotten person's summaries go, and with them the reason to
-- keep their record (Characters' own store drops it). nil is everyone
-- (ns.WipeData: the diary is fresh by then; the runs go too).
--
-- An import still being built would write a forgotten person back when it
-- commits, from the copy of the other addon's save it holds: it is called
-- off, first.
ns.RegisterStore("imports", function(guid, opts)
    local keep = type(opts) == "table" and opts.keepImport
    if not keep and ns.RT60 and ns.RT60.Running and ns.RT60.Running() then ns.RT60.Cancel() end
    -- Noted for Undo and Restore (Stamp, above) before anything else.
    if guid == nil then
        wipedAt = Stamp()
        wipe(forgotten)
    else
        forgotten[guid] = Stamp()
    end
    local imports = ns.db and ns.db.imports
    if type(imports) ~= "table" then return end
    if guid == nil then
        wipe(imports)
        return
    end
    for _, s in pairs(imports) do
        if type(s) == "table" and type(s.people) == "table" then s.people[guid] = nil end
    end
end)
