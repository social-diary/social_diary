-- The one plate on a person's page (person-page proposal, variant A; the
-- user's decisions of 20 Oct): a print of the map where something with
-- them happened, as Your Diary prints the places of a level.
--
-- Which place: of the 10 newest things on their timeline that can be put
-- on a map, the one that ranks highest; the newer on a tie. A plain death
-- never counts. Something can be put on a map when it kept a spot of its
-- own on a zone map, or when the user's own route (that character's) says
-- where they were at the time: a rare kill or a session keeps only zone
-- names, the route places it. With nothing to place, the plate shows where
-- they first met, and with no spot for that either, there is no plate.
--
-- The plate names no place, and draws the route of the together session
-- the event happened in, nothing else of the road: only the stretch of it
-- they were near the user (Sessions' `near`, 6 Nov 2026, .claude/bugs.md:
-- a friend grouped from across the map was shown the user's own road as
-- a journey made together). A session they were never near has no place
-- and no road; one from before `near` was kept reads as near throughout.
--
-- Ranks follow Your Diary's (Core/JourneyRecap.lua's RANK, lower first)
-- where the kinds meet: fights and notes first, a dungeon's door below a
-- rare. A row's is its kind's `plate` (Core/Rows.lua), so a feature ranks
-- its own; the timeline's own items rank here. Computed per read, cached
-- until the diary or the route moves; nothing is saved.

local addonName, ns = ...

local PersonPlate = {}
ns.PersonPlate = PersonPlate

-- How many of the newest placed things are weighed.
local LOOK = 10
-- A thing ranks this when nobody said otherwise.
local LAST = 9
-- Ranks at or below this are headline moments (fights, witnesses, visits,
-- matches, duels, campfires) that take Note 2 and centre a glimpse's print.
local HEADLINE_RANK = 6
PersonPlate.LOOK, PersonPlate.LAST, PersonPlate.HEADLINE_RANK = LOOK, LAST, HEADLINE_RANK

-- The timeline's own items (Core/Timeline.lua). A session in a group is
-- questing together; one nearby is being around each other. Not here: a
-- death (never counts), "added to the diary" (the meeting's fallback).
local RANK = { note = 1, rare = 4, visit = 5, group = 8, session = LAST, around = LAST, first = LAST }
PersonPlate.RANK = RANK

-- A session may end this long before something of it still counts as in it
-- (a row written as the session closes).
local SLACK = 2 * 60

-- A spot on a zone map for something at `t`: its own when it has one, else
-- the user's character `me`'s route at that time. mapID, x, y or nil.
local function Spot(me, mapID, x, y, t)
    -- (a battleground has no spot: a row in one, or in its raid forming as
    -- you enter, still carries the city you queued in, and the route there
    -- too: Matches.Around, Jan's round, 30 Nov 2026)
    if t and ns.Matches and ns.Matches.Around(t, me) then return nil end
    if mapID and x and ns.ZoneOf(mapID) == mapID then return mapID, x, y end
    local j = me and ns.Journey.For(me)
    if not (j and t) then return nil end
    local map, rx, ry = ns.JourneyRecap.WhereAt(j, t)
    if rx then return map, rx, ry end
    return nil
end

-- A stretch a..b on `me`'s route: where it spent most of it.
local function Stretch(me, a, b)
    local j = me and ns.Journey.For(me)
    if not (j and a) then return nil end
    local map, x, y = ns.JourneyRecap.Settle(j, a, math.max(a, b or a))
    if x then return map, x, y end
    return nil
end

local function SessionEnd(session)
    return session.endedAt or ns.Sessions.LastTogether(session)
end

-- The stretches of `session` while `guid` was near the user
-- (Sessions.NearStretches): nil for one from before `near` was kept
-- (near throughout), {} for someone who never was.
local function Near(session, guid)
    local p = guid and session.participants and session.participants[guid]
    if not p then return nil end
    return ns.Sessions.NearStretches(session, p)
end

-- Where `me`'s route spent most of the stretches `near` (Recap.SettleNear):
-- mapID, x, y and the stretch that won, or nil.
local function StretchNear(me, near)
    local j = me and ns.Journey.For(me)
    if not j then return nil end
    local map, x, y, _, _, won = ns.JourneyRecap.SettleNear(j, near)
    if x then return map, x, y, won end
    return nil
end

-- Of the stretches `near`, the one holding `t`, else the nearest to it in
-- time: a thing done in a session (a trade, a rare) draws the road round
-- it, and a stretch far from it in time lies far from it on the map, cut
-- off by the print. Nil for no stretches.
local function Nearest(near, t)
    local best, dist
    for _, s in ipairs(near) do
        local d = t < s[1] and s[1] - t or t > s[2] and t - s[2] or 0
        if not best or d < dist then best, dist = s, d end
    end
    return best
end

-- Everything on `guid`'s timeline that can count, each { key, rank, t, me,
-- mapID, x, y, item } where it can be placed (a session: `near`, the
-- stretch its spot settled on, where it kept stretches); nested lines
-- included.
local function Gather(items, me, into, guid)
    for _, item in ipairs(items or {}) do
        local kind = item.kind
        local key, rank, t, map, x, y, who, near
        if kind == "row" then
            local row = item.row
            local spec = ns.Rows.Get(row.type)
            if spec.plate ~= false then
                key, rank, t, who = row.type, spec.plate or LAST, row.time, row.me or me
                map, x, y = Spot(who, row.mapID, row.x, row.y, row.time)
            end
        elseif kind == "note" then
            local note = item.note
            key, rank, t, who = "note", RANK.note, note.time, note.me
            map, x, y = Spot(who, note.mapID, note.x, note.y, note.time)
        elseif kind == "session" then
            local session = item.session
            key = session.source == "group" and "group" or "session"
            rank, t, who = RANK[key], session.startedAt, session.me
            local stretches = Near(session, guid)
            if stretches then
                map, x, y, near = StretchNear(who, stretches)
            else
                map, x, y = Stretch(who, session.startedAt, SessionEnd(session))
            end
        elseif kind == "visit" then
            local visit = item.visit
            key, rank, t, who = "visit", RANK.visit, visit.startedAt, visit.me
            map, x, y = Stretch(who, visit.startedAt, visit.endedAt or ns.Now())
        elseif kind == "rare" then
            key, rank, t, who = "rare", RANK.rare, item.time, me
            map, x, y = Spot(who, nil, nil, nil, item.time)
        elseif kind == "around" then
            local stretch = item.around
            key, rank, t, who = "around", RANK.around, stretch.start, stretch.me
            map, x, y = Stretch(who, stretch.start, stretch.last)
        elseif kind == "first" then
            local first = item.first
            key, rank, t, who = "first", RANK.first, first.t, first.me
            map, x, y = first.mapID, first.x, first.y
        end
        if key and map and x then
            into[#into + 1] = { key = key, rank = rank, t = t, me = who, mapID = map, x = x, y = y, item = item,
                near = near }
        end

        -- What happened inside: a session's or a visit's lines and notes, a
        -- climb's level-ups, an exchange's rows.
        local inner = kind == "session" and item.session.me or kind == "visit" and item.visit.me or me
        Gather(item.all, inner, into, guid)
        Gather(item.ups, inner, into, guid)
        Gather(item.deaths, inner, into, guid)
        for _, note in ipairs(item.notes or {}) do
            Gather({ { kind = "note", time = note.time, note = note } }, inner, into, guid)
        end
    end
    return into
end

-- The together session (of theirs) `t` falls in, or nil.
local function SessionAt(guid, t, visit)
    for _, session in ipairs(ns.Sessions.For(guid)) do
        if visit then
            for _, id in ipairs(visit.sessionIds or {}) do
                if session.id == id then return session end
            end
        elseif t >= session.startedAt and t <= SessionEnd(session) + SLACK then
            return session
        end
    end
    return nil
end

-- Where they first met: the earliest placed of their first group join, the
-- spot they were added at, and their first sighting in hindsight.
local function Met(guid, entry)
    local best
    local function Take(key, t, me, mapID, x, y)
        if not t then return end
        local map, sx, sy = Spot(me, mapID, x, y, t)
        if sx and (not best or t < best.t) then
            best = { key = key, rank = LAST, t = t, me = me, mapID = map, x = sx, y = sy }
        end
    end
    for _, row in ipairs(ns.Interactions.For(guid) or {}) do
        if row.type == "group_join" then
            Take("met", row.time, row.me, row.mapID, row.x, row.y)
            break
        end
    end
    local added = entry.addedContext
    if added then Take("met", entry.addedAt, entry.addedBy, added.mapID, added.x, added.y) end
    local first = ns.JourneyRecap.FirstSightingOf(guid)
    if first then Take("met", first.t, first.me, first.mapID, first.x, first.y) end
    return best
end

-- The plate for `guid`, or nil when nothing of them can be placed:
--   mapID, x, y  where it is centred: the event's spot
--   key, rank, t the event: its key (a row's type, or "note", "rare",
--                "visit", "group", "session", "around", "first"; "met" for
--                the fallback), rank and time; `item` its timeline item
--   fallback     true when it is where they first met, nothing else placed
--   road         { me, mapID, from, to }: the together session's stretch of
--                `me`'s route to draw (the ink trail, clipped to the map
--                and the times), or nil when it was in no session. Only
--                while they were near: one stretch of the session's `near`
--                (the UI draws one span), the one the session's own spot
--                settled on, or the one nearest in time to a thing done in
--                it; none where they never were (6 Nov 2026)
--   marks        the other weighed things on the same map, newest first
--                (each as the event), for the UI to keep those that fall
--                inside the print
function PersonPlate.Pick(guid)
    guid = ns.SafeGUID(guid)
    local entry = guid and ns.Diary.Get(guid)
    if not entry then return nil end

    local placed = Gather(ns.Timeline.For(guid), nil, {}, guid)
    table.sort(placed, function(a, b) return a.t > b.t end)
    for i = #placed, LOOK + 1, -1 do placed[i] = nil end

    local pick
    for _, c in ipairs(placed) do
        if not pick or c.rank < pick.rank then pick = c end
    end

    if not pick then
        local met = Met(guid, entry)
        if not met then return nil end
        met.fallback, met.marks = true, {}
        return met
    end

    local marks = {}
    for _, c in ipairs(placed) do
        if c ~= pick and c.mapID == pick.mapID then marks[#marks + 1] = c end
    end
    pick.marks = marks

    local session
    if pick.key == "group" or pick.key == "session" then
        session = pick.item.session
    else
        session = SessionAt(guid, pick.t, pick.key == "visit" and pick.item.visit or nil)
    end
    if session then
        local from, to = session.startedAt, SessionEnd(session)
        local near = Near(session, guid)
        if near then
            local s = pick.near or Nearest(near, pick.t)
            from, to = s and s[1], s and s[2]
        end
        if from then
            pick.road = { me = session.me, mapID = pick.mapID, from = from, to = to }
        end
    end
    return pick
end

-- Cached until the diary, the route or what was seen moves.
local cache = {}

local function Key()
    return ("%d:%d:%d"):format(ns.Journey.version or 0, ns.dataVersion or 0, ns.seenVersion or 0)
end

function PersonPlate.For(guid)
    local key = Key()
    local hit = cache[guid]
    if hit and hit.key == key then return hit.plate end
    local plate = PersonPlate.Pick(guid)
    cache[guid] = { key = key, plate = plate }
    return plate
end

-- The print on a stranger's glimpse (stranger-glimpse-v2, 9 Dec 2026;
-- UI/Journal/Glimpse.lua): places the first sighting (when outdoor) and
-- the featured moment (falling back to g.hinge for callers passing a
-- synthetic glimpse). A placed headline featured item (rank <= 6: a
-- dungeon's door, a fight, a witness, a duel, a campfire) centres the
-- print just as PersonPlate.Pick weighs moments; otherwise the first
-- sighting centres it when placed, else a placed featured item alone,
-- else nil. The other spot appears on the same map, and the road runs
-- from `first` to `featured` when both share the map (or from `first`
-- forward when centred on `first`). `g` is read again where not given.
--   mapID, x, y, t, me   where the print is centred
--   firstSpot            { mapID, x, y, t, me, first } on the print's map, or nil
--   featured             { kind, mapID, x, y, t, me, visit, row } on the print's map, or nil
--   hinge                alias of `featured` when `featured.kind == "row"`, for compatibility
--   road                 { me, mapID, from, to } or nil
--   marks                {} (nothing else is weighed: a stranger has no timeline)
function PersonPlate.GlimpsePick(guid, g)
    g = g or (ns.Glimpse and ns.Glimpse.Of(guid))
    if not g then return nil end

    local first = g.first
    local m1, x1, y1
    if first and first.t and not first.match then
        m1, x1, y1 = Spot(first.me, first.mapID, first.x, first.y, first.t)
    end

    local f = g.featured
    if not f and g.hinge then
        local row = g.hinge
        local spec = ns.Rows.Get(row.type)
        f = { kind = "row", time = row.time or 0,
            rank = type(spec.plate) == "number" and spec.plate or LAST,
            row = row, me = row.me }
    end

    local fm, fx, fy
    if f then
        if f.kind == "visit" and f.visit then
            fm, fx, fy = Stretch(f.me or f.visit.me, f.visit.startedAt, f.visit.endedAt or ns.Now())
        elseif f.kind == "row" and f.row then
            local row = f.row
            fm, fx, fy = Spot(f.me or row.me or (first and first.me), row.mapID, row.x, row.y, row.time)
        end
    end

    local function FirstSpot()
        return { mapID = m1, x = x1, y = y1, t = first.t, me = first.me, first = first }
    end
    local function FeaturedSpot()
        local who = f.me or (f.visit and f.visit.me) or (f.row and f.row.me)
        return { kind = f.kind, mapID = fm, x = fx, y = fy, t = f.time, me = who, visit = f.visit, row = f.row }
    end

    if f and fx and (f.rank or LAST) <= HEADLINE_RANK then
        local feat = FeaturedSpot()
        local pick = { key = f.kind == "visit" and "visit" or f.row.type, rank = f.rank or LAST,
            t = f.time, me = feat.me, mapID = fm, x = fx, y = fy, featured = feat, marks = {} }
        if f.kind == "row" then pick.hinge = feat end
        if x1 and m1 == fm then
            pick.firstSpot = FirstSpot()
            if f.time and f.time > first.t and first.me then
                pick.road = { me = first.me, mapID = fm, from = first.t, to = f.time }
            end
        end
        return pick
    end

    if x1 then
        local pick = { key = "first", rank = LAST, t = first.t, me = first.me,
            mapID = m1, x = x1, y = y1, first = first, firstSpot = FirstSpot(), marks = {} }
        if f then
            if fx and fm == m1 then
                local feat = FeaturedSpot()
                pick.featured = feat
                if f.kind == "row" then pick.hinge = feat end
            end
            if f.time and f.time > first.t and first.me then
                pick.road = { me = first.me, mapID = m1, from = first.t, to = f.time }
            end
        end
        return pick
    end

    if f and fx then
        local feat = FeaturedSpot()
        local pick = { key = f.kind == "visit" and "visit" or f.row.type, rank = f.rank or LAST,
            t = f.time, me = feat.me, mapID = fm, x = fx, y = fy, featured = feat, marks = {} }
        if f.kind == "row" then pick.hinge = feat end
        return pick
    end

    return nil
end

-- Cached as For is, apart from it: the same GUID is a stranger's glimpse
-- one moment and a diary entry's plate the next, and the key moves with
-- the add (ns.dataVersion).
local glimpses = {}

function PersonPlate.Glimpse(guid, g)
    local key = Key()
    local hit = glimpses[guid]
    if hit and hit.key == key then return hit.plate end
    local plate = PersonPlate.GlimpsePick(guid, g)
    glimpses[guid] = { key = key, plate = plate }
    return plate
end
