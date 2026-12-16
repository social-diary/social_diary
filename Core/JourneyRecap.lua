-- Your Diary's recap (JRN-10 to JRN-13, JRN-15): the route crossed with
-- the diary, as entries a page can print.
--
-- The route is time-indexed, so everything is joined by time: a level is
-- the stretch from reaching it to reaching the next; a together session,
-- a fight, a note lands on the segments that were open while it happened.
-- That join is what makes the page more than a map.
--
--   Build(j, ctx)        the whole recap: the prologue, one entry per level
--                        (D8, never merged), one per week after the cap
--                        (D9), and the zone index
--   Sheet(j, mapID, ctx) what one zone plate draws, meetings placed
--   Plates(e, ctx, cover) the places an entry is remembered by (JRN-21)
--   FirstSightings(j, ctx) first sightings, in hindsight (JRN-23)
--   For(guid)            Build for a character of the user's, from the
--                        diary, cached until the route or the diary moves
--
-- Pure over its inputs, no frames and no unit tokens: the words are
-- in UI/Journey/Text/, the drawing UI/Journey/Plate/'s. Like the timeline,
-- nothing here is stored; names and colours come from the diary when a page
-- is drawn, so a rename or a new alt grouping shows everywhere at once.

local addonName, ns = ...

local Journey = ns.Journey

local Recap = {}
ns.JourneyRecap = Recap

-- Whether a session's participant is told of on Your Diary: everyone in a
-- session the addon recorded itself (only diary entries are ever
-- participants there), but in one imported from another addon
-- (`session.imported`, .claude/features/rt60-import.md) only the people in
-- the diary. An import keeps every group member, so their history is there
-- once they are added; until then they are not named, counted, marked or
-- noted (a margin note per stranger, and moment keys curation saves).
-- The meeting's tooltip asks the same (UI/Journey/Text/Tips.lua).
function Recap.Companion(session, guid)
    return not session.imported or ns.Diary.IsDiary(guid)
end

-- The longest stops an entry names, and how long one has to be.
local STOPS = { max = 3 }

-- JRN-23: how far from the route a time may fall and still be placed on it
-- (combat pauses the capture, so a fight's first sighting can sit in a gap),
-- and how close the first sighting and what made them matter may be and
-- still be one encounter, shown already as the meeting itself.
local HINDSIGHT = { slack = 120, encounter = 30 * 60 }

-- JRN-21: at most `max` plates an entry. A window fits its moments when
-- they span no more than `inset` of it, so no mark sits on the plate's
-- edge (`window` stands in when a map's art gives none). Rank decides
-- which places win (Decision 10): people, deaths, the features' own kinds
-- where they rank themselves, a zone new to the road, a dungeon's door, the
-- longest stays (one a zone), the longest road when there was nothing
-- else, and last the level-up spot: a level is reached anyway, so a place
-- is worth a plate for what happened there, not for the ding (12 Oct).
-- Ranks are only ever compared, never counted, so a feature's kind may
-- slot in between two with a fraction, moving nothing else.
local PLATES = { max = 3, inset = 0.8, window = 0.3 }
-- The features' kinds are ranked as they register (RegisterMoment
-- below): those registered from Features/<Name>/ say theirs there.
local RANK = { session = 1, fight = 1, note = 1, first = 1, death = 3, arrive = 4,
    dungeon = 5, stay = 6, road = 7, level = 8 }
Recap.RANK = RANK
-- A plate's weight (plate-weight proposal, 13 Oct): it is light when all it
-- holds is a place, nothing for the margin and a line of words at most, and
-- the right page gives it a small print instead of a full slot
-- (UI/Journey/Look.lua's LAYOUT). A first visit, a dungeon's door, a
-- stay, the road, a level's pin. Anything else is full: a
-- kind that puts a note in the margin (people, a feature's card) or one
-- no one has weighed yet, so a
-- new kind of moment is given a full plate until someone says otherwise.
-- (The features' light kinds say so as they register: `light`.)
local LIGHT = { arrive = true, dungeon = true, stay = true, road = true, level = true }
Recap.LIGHT = LIGHT
-- What a plate may hold besides a dungeon's door and still be only the
-- door (Recap.Plates drops it where the run was recorded).
local DOOR_ONLY = { arrive = true, level = true }
Recap.DOOR_ONLY = DOOR_ONLY

--------------------------------------------------------------------------
-- A feature's moments
--------------------------------------------------------------------------
--
-- What a feature notes on the road reaches the plates as moments of its
-- own kind.
-- Recap.RegisterMoment(kind, spec) declares one:
--
--   order   its place among the features' moments (Moments' order, which
--           the plates' grouping sees)
--   entry   the entry's field its records are gathered into (e[entry])
--   list    the route's list they come from (Core/Journey.lua's
--           RegisterList): those within the entry's time are gathered
--   gather  function(j, a, b, e, ctx), instead of `list`: fills e[entry]
--           (and any other entry it shares a list with: one list may make
--           two kinds, the second's gather doing nothing, its entry filled
--           by the first's, which comes first in `order`) itself
--   field   the moment's field that holds its record (m.call)
--   rank    its RANK (see above); `light` true makes it a light kind
--   rankAs  function(m): the RANK key a moment of it ranks as, where it is
--           not its kind (one that is someone's too may rank with the
--           people: "session")
--   moment  function(j, rec, Own) → moment, mapID, x, y: instead of the
--           record placed at its own spot (Own) as { kind, t, [field] }.
--           A moment that is someone's too (its `guid`: something they
--           gave you) may carry `person` = { tier, say = function(m) →
--           words }: how it stands among that person's own moments on
--           their margin note, once its mark joins their marks (the
--           plate mark's `join`, UI/Journey/Plate/Plate.lua): `tier` the note's
--           (UI/Journey/People.lua's Tier: 1 for something done together),
--           `say` its phrase, first under their name
--           (UI/Journey/Text/Margin.lua's MarginWhat)
--   key     optional function(m) → the `who` of its moments' keys
--           (Recap.Key), where its record's `npcID` or `guid` is not what
--           tells two of them apart at one time. Never a name
--   keyKind optional: the kind its keys are written under, where two kinds
--           read one record and it may go from one to the other as the
--           piece grows (an upgrade a better one turns into a piece, a
--           hunt that reads as luck one day and fortune the next): both
--           give the same, so a choice on it holds. Default its own kind
--
--   custom  what the player may set on a card of this kind, edited or
--           inserted (Core/Custom.lua's header). Without it the kind cannot
--           be custom
--
--   sheet   true: its moments are told on a sheet, not on a map. A sheet is
--           a half-page leaf glued among the plates, which the feature
--           draws itself (UI/Journey/Sheet.lua's RegisterSheet: the kind
--           registers its drawer there too, and needs no mark on the
--           plates; tests/kinds.lua asks for the one in place of the
--           other). Each moment of it opens a plate of its own, whatever
--           its rank: one that takes no other moment in and joins no map
--           plate, carries `sheet` (the kind), has no window to hold
--           (Recap.Holds is true for it) and is weighed `H` on the page
--           (UI/Journey/Look.lua's LAYOUT: the sheet is 444 by 240 on every
--           page that has one). What may stand beside it is the room rule's
--           (Recap.Room): one full plate, or up to two prints, and never a
--           second sheet. Its moment keeps its spot (mapID, x, y, as every
--           moment does): the ticklist lists it under that zone.
--           A sheet's moment may also name the span it tells, `from` and
--           `to` (times), on its own `mapID`: a visit told once. A `stay`
--           moment on that map whose stop overlaps from..to is then the
--           sheet's to tell: it goes into the sheet's plate and opens none
--           of its own while the sheet is on the page (cut for room, the
--           sheet lets it go again, and it is grouped as ever), and the
--           ticklist's row for the sheet stands for both, their keys
--           together, as one dungeon door's trips are (Recap.Choices).
--           Core reads the flag and the span, nothing else of the feature.
--   stands  optional, a sheet's: function(rec, errands) → whether its
--           record is told at all, given the errands offered to it (below;
--           a list, empty where none were). Asked as the entry is gathered
--           (Recap.Gather), once every kind has gathered, so it is where
--           the sheet and its errands are both known: an errand may be
--           kept minutes after the visit ended. A record it refuses leaves
--           the entry (as one its gather left out). Without it, every
--           record gathered is told.
--   errand  optional, any kind's but a sheet's: function(rec) → an errand,
--           or nil: its record offered to a sheet, as one of the errands of
--           the visit the sheet tells. An errand is a table of the kind's
--           own choosing, `kind` a word its reader knows (the drawer of a
--           sheet reads the errands it knows by their `kind` and passes
--           over the rest; neither feature names the other, they share the
--           word); core adds `t`, the moment's time. It is offered to the
--           sheet moment of the same entry whose span (`from`..`to`) holds
--           its moment's time and whose map is its moment's map (each as
--           its `moment` places it), the first such sheet in order. Then,
--           while that sheet is on the page, the moment is the sheet's to
--           tell (Recap.Told): it goes into the sheet's plate as a told
--           stay does, so its own card and mark are on no map plate; cut
--           for room or left out, the sheet lets it go, and it is grouped
--           as ever. Unlike a stay it keeps its own row in the ticklist
--           (Recap.Tells is the stays' alone): left out there, it is off
--           the sheet too; the sheet left out, it is back on its plate.
--           The sheet's moment carries its errands as `errands`, in time
--           order ({ errand, moment } each), for its drawer.
--
-- An entry with any feature's records is kept, as one with people or time
-- on the road is (Recap.Build's weeks).

local MOMENTS, MOMENT = {}, {}
-- Every registered kind, by name (for tests/kinds.lua; read only).
Recap.MOMENTS = MOMENT

function Recap.RegisterMoment(kind, spec)
    spec.kind = kind
    spec.entry = spec.entry or spec.list
    MOMENT[kind] = spec
    MOMENTS[#MOMENTS + 1] = spec
    table.sort(MOMENTS, function(a, b) return (a.order or 0) < (b.order or 0) end)
    RANK[kind] = spec.rank
    LIGHT[kind] = spec.light or nil
    return spec
end

-- Whether `m` is told on a sheet (its kind registered with `sheet`).
local function IsSheet(m)
    local spec = MOMENT[m.kind]
    return spec ~= nil and spec.sheet == true
end
Recap.IsSheet = IsSheet

-- Whether sheet moment `sheet` tells `m`, the same visit: a stay on the
-- sheet's map whose stop overlaps the span the sheet names (its `from` and
-- `to`). A sheet that names no span tells nothing but itself.
local function Tells(sheet, m)
    if m.kind ~= "stay" or m.mapID ~= sheet.mapID then return false end
    local from, to = sheet.from, sheet.to
    if type(from) ~= "number" or type(to) ~= "number" then return false end
    local seg = m.seg
    local a, b = seg and seg.from or m.t, seg and seg.to or m.t
    return a ~= nil and b ~= nil and a <= to and b >= from
end
Recap.Tells = Tells

-- Whether sheet moment `sheet` has `m` to tell on the page: a stay of the
-- same visit (Tells), or an errand offered to it (RegisterMoment's
-- `errand`: Recap.Moments sets `m.errandOf`).
local function Told(sheet, m)
    return m.errandOf == sheet or Tells(sheet, m)
end
Recap.Told = Told

-- Above everything, people included (1): a card the player just wrote or
-- changed has to be on the page, and a plate with a better moment would
-- otherwise push it off (PLATES.max).
local CUSTOM_RANK = 0.5
Recap.CUSTOM_RANK = CUSTOM_RANK

-- A moment's rank: its kind's, or the one its kind says it ranks as; a card
-- custom in any way (Core/Custom.lua), or one the player kept on the page
-- (Core/Chosen.lua: Moments marks it `chosen`), above them all.
local function Rank(m)
    if m.chosen == "keep" then return CUSTOM_RANK end
    local spec = MOMENT[m.kind]
    local rec = spec and spec.field and m[spec.field]
    if rec and rec.customOf then return CUSTOM_RANK end
    return RANK[spec and spec.rankAs and spec.rankAs(m) or m.kind] or 9
end
Recap.Rank = Rank

-- A moment's key (.claude/features/choose-page.md): `<kind>:<t>:<who>`, what
-- a player's choice on the page points at (Core/Chosen.lua). Plates are
-- grouped anew on every draw and the current piece's end keeps moving, so it
-- is made of what does not change: the moment's own time (a segment's
-- `from`, never its `to`, which grows while the piece is current; a
-- together session's start within the entry, not where it settled), and
-- `who`: the person's GUID for people's kinds, `in` or `out` for a level's
-- pin (the same spot ends one level and begins the next), a feature's own
-- (its `key`), or else its record's `npcID` or `guid`, else nothing. Never a
-- name: Mend and the killer's pass rewrite names on records already kept.
-- Two kinds that read one record may share the first part (`keyKind`).
local WHO = {
    session = function(m) return m.guid end,
    fight = function(m) return m.guid end,
    note = function(m) return m.guid end,
    first = function(m) return m.guid end,
    level = function(m) return m.out and "out" or "in" end,
}
local WHEN = {
    session = function(m) return m.since end,
}

-- `m` a moment, or an entry of e.hidden ({ kind, rec }: a card hidden through
-- Core/Custom.lua, which is no moment), keyed as its moment would be.
function Recap.Key(m)
    local spec = MOMENT[m.kind]
    local rec = spec and (spec.field and m[spec.field] or m.rec)
    rec = rec and (rec.customOf or rec)
    local who
    if WHO[m.kind] then
        who = WHO[m.kind](m)
    elseif spec and spec.key then
        who = spec.key(m)
    elseif rec then
        who = rec.npcID or rec.guid
    end
    local t = WHEN[m.kind] and WHEN[m.kind](m) or m.t or rec and rec.t or 0
    return ("%s:%d:%s"):format(spec and spec.keyKind or m.kind, math.floor(t), tostring(who or ""))
end

--------------------------------------------------------------------------
-- Time
--------------------------------------------------------------------------

local function Overlap(from, to, a, b)
    return math.max(0, math.min(to, b) - math.max(from, a))
end

-- Whether `seg` falls in a..b at all (a segment of no length included).
local function Touches(seg, a, b)
    return seg.from < b and seg.to >= a
end

-- The time `seg` spent inside a..b. A stop's and a dungeon's own seconds,
-- shared out over their span; a road's or a flight's span.
local function Inside(seg, a, b)
    local span = Overlap(seg.from, seg.to, a, b)
    if span <= 0 then return 0 end
    local whole = seg.to - seg.from
    if (seg.kind == "stop" or seg.kind == "dungeon") and seg.seconds and whole > 0 then
        return seg.seconds * span / whole
    end
    return span
end

-- The level at `t`, as far as the route knows.
function Recap.LevelAt(j, t)
    local best, at = j.startLevel or 1, -math.huge
    for n, rec in pairs(j.levels or {}) do
        if rec.at <= t and rec.at > at then best, at = n, rec.at end
    end
    return best
end

-- Monday 00:00 local of the week `t` falls in (JRN-12). The half day added
-- and taken off again keeps a DST change from landing it on Sunday 23:00.
local function WeekStart(t)
    local back = (tonumber(date("%w", t)) + 6) % 7
    return ns.DayStart(ns.DayStart(t) - back * ns.DAY + 12 * 3600)
end

local function NextWeek(start)
    return ns.DayStart(start + 7 * ns.DAY + 12 * 3600)
end

--------------------------------------------------------------------------
-- What a stretch of time held
--------------------------------------------------------------------------

-- A stop's main activity, if one stands out: "fighting", "questing" or
-- "resting". Nothing counted, only named (no counters-as-goals).
function Recap.MainActivity(seg)
    local act, seconds = seg.act, seg.seconds or (seg.to - seg.from)
    if not act or seconds <= 0 then return nil end
    if (act.combat or 0) >= 0.25 * seconds then return "fighting" end
    if (act.questsOut or 0) + (act.questsIn or 0) >= 2 then return "questing" end
    if (act.resting or 0) >= 0.5 * seconds then return "resting" end
    if (act.combat or 0) > 0 then return "fighting" end
    return nil
end

-- The INS-1 visit a dungeon segment was, if one was recorded (JRN-8). A
-- visit with no end yet is still going.
local function VisitFor(seg, visits)
    for _, visit in ipairs(visits or {}) do
        if visit.instanceID == seg.instanceID
            and Overlap(visit.startedAt or 0, visit.endedAt or math.huge, seg.from - 60, seg.to + 60) > 0 then
            return visit
        end
    end
    return nil
end

local function ByTime(a, b)
    return a.t < b.t
end

-- The errands offered to the entry's sheets (RegisterMoment's `errand` and
-- `stands`): below, where a moment is placed (Own).
local Offer

-- Everything between a and b: the places in the order visited with the
-- time in each, the longest stops in the order made, dungeons, flights, who you were with,
-- fights and notes.
local function Gather(j, a, b, ctx)
    -- `journey` is the road being read, so a prose paragraph may reach a
    -- journey-wide series that is no moment of its own (Features/Wealth, the
    -- purse: a quiet line, no mark on the map, so nothing is gathered into the
    -- entry for it). Read only; never written back.
    local e = { from = a, to = b, journey = j, places = {}, stops = {}, dungeons = {}, flights = {},
        people = {}, fights = {}, notes = {}, deaths = {}, roads = {}, hidden = {}, seconds = 0 }
    for _, spec in ipairs(MOMENTS) do e[spec.entry] = {} end
    local byMap = {}

    for _, seg in ipairs(Journey.All(j)) do
        if Touches(seg, a, b) then
            local kind = seg.kind
            if kind == "stop" or kind == "road" then
                local seconds = Inside(seg, a, b)
                e.seconds = e.seconds + seconds
                if seg.mapID then
                    local place = byMap[seg.mapID]
                    if not place then
                        place = { mapID = seg.mapID, seconds = 0, first = seg.from }
                        byMap[seg.mapID] = place
                        e.places[#e.places + 1] = place
                    end
                    place.seconds = place.seconds + seconds
                end
                if kind == "stop" and seconds > 0 then
                    e.stops[#e.stops + 1] = { seg = seg, seconds = seconds, main = Recap.MainActivity(seg) }
                elseif kind == "road" and seconds > 0 then
                    e.roads[#e.roads + 1] = { seg = seg, seconds = seconds }
                end
                if seg.act and (seg.act.deaths or 0) > 0 and seg.from >= a then
                    e.deaths[#e.deaths + 1] = seg
                end
            elseif kind == "dungeon" then
                local seconds = Inside(seg, a, b)
                e.seconds = e.seconds + seconds
                local d = { seg = seg, name = seg.name, seconds = seconds, visit = VisitFor(seg, ctx.visits) }
                e.dungeons[#e.dungeons + 1] = d
                e.places[#e.places + 1] = { dungeon = d, name = seg.name, seconds = seconds, first = seg.from }
            elseif kind == "flight" then
                e.flights[#e.flights + 1] = seg
            end
        end
    end

    -- The longest stops kept, then told in the order they came: a diary
    -- goes from then to now.
    table.sort(e.stops, function(x, y) return x.seconds > y.seconds end)
    for i = #e.stops, STOPS.max + 1, -1 do e.stops[i] = nil end
    table.sort(e.stops, function(x, y) return x.seg.from < y.seg.from end)
    table.sort(e.roads, function(x, y) return x.seconds > y.seconds end)
    e.longestRoad = e.roads[1]
    e.roads = nil

    -- Who you were with: each participant's together time, shared out over
    -- the part of the session inside the stretch (an imported session's
    -- strangers left out, Recap.Companion).
    local people, order = {}, {}
    for _, session in ipairs(ctx.sessions or {}) do
        local s1 = session.startedAt
        local s2 = session.endedAt or ns.Sessions.LastTogether(session)
        local span = Overlap(s1, s2, a, b)
        if span > 0 or (s1 >= a and s1 < b) then
            local whole = math.max(s2 - s1, 1)
            for guid, p in pairs(session.participants or {}) do
                if Recap.Companion(session, guid) then
                    local person = people[guid]
                    if not person then
                        person = { guid = guid, seconds = 0, sessions = 0 }
                        people[guid] = person
                        order[#order + 1] = person
                    end
                    person.seconds = person.seconds + (p.seconds or 0) * span / whole
                    person.sessions = person.sessions + 1
                end
            end
        end
    end
    table.sort(order, function(x, y)
        if x.seconds ~= y.seconds then return x.seconds > y.seconds end
        return x.guid < y.guid
    end)
    e.people = order

    for _, mark in ipairs(j.marks or {}) do
        if mark.kind == "fight" and mark.t >= a and mark.t < b then e.fights[#e.fights + 1] = mark end
    end
    table.sort(e.fights, ByTime)

    for _, note in ipairs(ctx.notes or {}) do
        if note.time >= a and note.time < b then e.notes[#e.notes + 1] = note end
    end
    table.sort(e.notes, function(x, y) return x.time < y.time end)

    -- The features' (RegisterMoment): within the entry's time, oldest first.
    for _, spec in ipairs(MOMENTS) do
        if spec.gather then
            spec.gather(j, a, b, e, ctx)
        elseif spec.list then
            local into = e[spec.entry]
            for _, rec in ipairs(Journey.List(j, spec.list)) do
                if rec.t >= a and rec.t < b then
                    -- As the player left it (Core/Custom.lua). One hidden is
                    -- off the page, and listed so it can be brought back.
                    local read = ns.Custom.Read(rec)
                    if read then
                        into[#into + 1] = read
                    else
                        e.hidden[#e.hidden + 1] = { kind = spec.kind, rec = rec }
                    end
                end
            end
        end
        -- The cards of this kind the player inserted, in time among the rest.
        if spec.custom then
            local inserted = ns.Custom.Inserted(j, spec.kind, a, b)
            if inserted[1] then
                local into = e[spec.entry]
                local wrap, timeOf = spec.custom.wrap, spec.custom.timeOf
                for _, rec in ipairs(inserted) do into[#into + 1] = wrap and wrap(rec) or rec end
                table.sort(into, timeOf and function(x, y) return timeOf(x) < timeOf(y) end or ByTime)
            end
        end
    end
    -- Every kind gathered: the errands offered to its sheets, and the
    -- sheets that stand with them.
    Offer(j, e)

    return e
end
Recap.Gather = Gather

-- Where a level was reached, with the dungeon it was reached in, if any.
local function Reached(j, n)
    local rec = j.levels and j.levels[n]
    if not rec then return nil end
    local reached = { at = rec.at, mapID = rec.mapID, x = rec.x, y = rec.y, subZone = rec.subZone }
    if not rec.mapID then
        for _, seg in ipairs(Journey.All(j)) do
            if seg.kind == "dungeon" and seg.from <= rec.at and rec.at <= seg.to then
                reached.dungeon, reached.instanceID = seg.name, seg.instanceID
                break
            end
        end
    end
    return reached
end

--------------------------------------------------------------------------
-- The recap
--------------------------------------------------------------------------

-- Whether an entry has anything to tell.
local function Anything(e)
    if e.seconds > 0 or #e.people > 0 or #e.fights > 0 or #e.notes > 0 or #e.flights > 0 then return true end
    for _, spec in ipairs(MOMENTS) do
        if #e[spec.entry] > 0 then return true end
    end
    return false
end

-- `ctx`: now, level (the character's now), maxLevel, sessions (theirs),
-- notes (theirs), visits (theirs).
function Recap.Build(j, ctx)
    local now = ctx.now or ns.Now()
    local maxLevel = ctx.maxLevel or Journey.MaxLevel()
    local first = j.startLevel or 1
    local top = math.max(first, ctx.level or first)
    -- A level the route holds counts too: an import can bring a road past
    -- the character's level now (another character's, filling this one).
    for n in pairs(j.levels or {}) do
        if type(n) == "number" and n > top then top = n end
    end

    local recap = { entries = {}, zones = {}, maxLevel = maxLevel, startedAt = j.startedAt }

    -- JRN-13: an honest line for a character begun past level 1.
    if first > 1 then
        recap.prologue = { level = first, mapID = j.startMapID, at = j.startedAt }
    end

    -- Where each level began: the route's start, then each level reached.
    local starts = { [first] = j.startedAt }
    for n, rec in pairs(j.levels or {}) do
        if n > first then starts[n] = rec.at end
    end
    -- A level whose reaching was missed (played without the addon, capture
    -- off) begins with the first road walked at it.
    for _, seg in ipairs(Journey.All(j)) do
        local n = seg.levelFrom
        if n and n > first and not (j.levels and j.levels[n]) and (not starts[n] or seg.from < starts[n]) then
            starts[n] = seg.from
        end
    end

    -- D8: one entry per level below the cap, from where the route began.
    -- Nothing is drawn for a level the route holds nothing of (the user,
    -- 1 Nov): no entry for one it never saw begin but the one being played,
    -- none for a start with nothing in it when the road goes on past it.
    -- All worked out from what is kept, so a level filled in later appears.
    -- Each ends where the next level came: `out`, that level reached (not
    -- for a level whose road was not kept).
    for n = first, math.min(top, maxLevel - 1) do
        local to, out = now, nil
        for m = n + 1, math.min(top, maxLevel) do
            if starts[m] then
                to, out = starts[m], m
                break
            end
        end
        local from = starts[n]
        if from or n == top then
            local e = Gather(j, from or to, to, ctx)
            if n == top or n > first or Anything(e) then
                e.kind, e.level, e.known, e.current = "level", n, from ~= nil, n == top
                e.reached = n > first and Reached(j, n) or nil
                e.out = from and out and Reached(j, out) or nil
                if e.out then e.out.level = out end
                e.first = #recap.entries == 0
                recap.entries[#recap.entries + 1] = e
            end
        end
    end
    -- JRN-13 again, where the start went: the diary begins at its first entry.
    local opening = recap.entries[1]
    if opening and opening.level ~= first and opening.level > 1 then
        local place = opening.places[1]
        recap.prologue = { level = opening.level, mapID = place and place.mapID or j.startMapID, at = opening.from }
    end

    -- D9: past the cap, a week at a time (Monday to Monday, local), from
    -- the moment it was reached. Weeks without play have no entry.
    if top >= maxLevel then
        local capAt = starts[maxLevel]
        if not capAt then
            capAt = j.startedAt
            for _, seg in ipairs(Journey.All(j)) do
                if (seg.levelTo or 0) >= maxLevel then
                    capAt = seg.from
                    break
                end
            end
        end
        recap.capAt = capAt
        local week = WeekStart(capAt)
        local guard = 0
        while week <= now and guard < 1000 do
            guard = guard + 1
            local nextWeek = NextWeek(week)
            local a = math.max(week, capAt)
            local e = Gather(j, a, math.min(nextWeek, now + 1), ctx)
            e.kind, e.week = "week", week
            if Anything(e) then
                if a == capAt and first < maxLevel then e.reached, e.level = Reached(j, maxLevel), maxLevel end
                recap.entries[#recap.entries + 1] = e
            end
            week = nextWeek
        end
    end

    recap.zones = Recap.Zones(j)

    -- JRN-22, JRN-23: first sightings in hindsight, on the entry they fell
    -- in, and the faces of each entry.
    local sightings = Recap.FirstSightings(j, ctx)
    for _, e in ipairs(recap.entries) do
        e.hindsight = {}
        for _, f in ipairs(sightings) do
            if f.t >= e.from and f.t < e.to then e.hindsight[#e.hindsight + 1] = f end
        end
        e.faces = Recap.Faces(e, ctx)
    end
    return recap
end

--------------------------------------------------------------------------
-- Pieces: an entry by sitting (.claude/sittings-plan.md)
--------------------------------------------------------------------------
--
-- A late level spans many evenings, more than one right page can hold. So
-- an entry (a level, a week past the cap) is read in pieces, one for each
-- sitting it was played in (Core/Sittings.lua), cut where a sitting
-- begins and nowhere else: a sitting over levels 1 to 9 is a piece under
-- each. A piece is an entry itself (Gather over its time), so the plates
-- draw it as they draw a level.
--
--   Pieces(j, e, ctx)  e.pieces, oldest first, slivers left out, and
--                      e.spliced: true when the entry has one piece and no
--                      run of its own, so the page shows the entry as it
--                      always did and lists no pieces
--
-- A piece carries the entry's kind, level, week, known and first; `current`
-- on the one being played; the entry's `reached` on the first and `out` on
-- the last; `sitting` (Sittings.List's) and `at`, when that sitting began
-- (its label's time, the same under every level it crossed), and `many`
-- when another sitting began the same day; `runs`, the dungeon runs begun
-- in it that earned a page (RunWorthy), oldest first.
--
-- A sliver (under SLIVER of play, nothing worth remembering: a ding just
-- before logging out) is left out; its time still counts in the entry's
-- prose and zone ledger. An entry whose pieces are all slivers keeps its
-- longest. Worked out when a level is opened, not for every level on each
-- build, and kept on the entry, which is rebuilt whenever the recap is.

local SLIVER = 10 * 60
Recap.SLIVER = SLIVER
-- A sitting begun before this hour of the morning belongs to the day
-- before: a night that ran past midnight is still that night.
local DAY_TURNS = 5
Recap.DAY_TURNS = DAY_TURNS

-- A run earns a page of its own with a boss killed, or a kill only its loot
-- told of (the user, 28 Oct). Anything less is the ledger's line and the
-- door's plate.
function Recap.RunWorthy(visit)
    if not visit then return false end
    if visit.bossesKilled and #visit.bossesKilled > 0 then return true end
    return type(visit.inferred) == "table" and next(visit.inferred) ~= nil
end

-- The runs begun in [a, b) that earned a page, oldest first.
function Recap.Runs(ctx, a, b)
    local list = {}
    for _, visit in ipairs(ctx.visits or {}) do
        local t = visit.startedAt or 0
        if t >= a and t < b and Recap.RunWorthy(visit) then list[#list + 1] = visit end
    end
    table.sort(list, function(x, y)
        if x.startedAt ~= y.startedAt then return x.startedAt < y.startedAt end
        return (x.id or 0) < (y.id or 0)
    end)
    return list
end

-- The day a sitting is remembered by: its local midnight, a night past
-- midnight the day before's.
function Recap.SittingDay(t)
    return ns.DayStart(t - DAY_TURNS * 3600)
end

local function Notable(p)
    if #p.people > 0 or #p.fights > 0 or #p.notes > 0 or #p.deaths > 0 or #p.runs > 0
        or #p.hindsight > 0 or #(p.battlegrounds or {}) > 0 then
        return true
    end
    for _, spec in ipairs(MOMENTS) do
        if #p[spec.entry] > 0 then return true end
    end
    return false
end
Recap.Notable = Notable

function Recap.Pieces(j, e, ctx)
    if e.pieces then return e.pieces end
    local pieces = {}
    e.pieces, e.spliced = pieces, true
    local a, b = e.from, e.to
    if not (a and b and b > a) or (e.kind == "level" and not e.known) then return pieces end

    local sittings = ns.Sittings.List(j)
    local perDay = {}
    for _, s in ipairs(sittings) do
        local day = Recap.SittingDay(s.from)
        perDay[day] = (perDay[day] or 0) + 1
    end

    -- The cuts: where a sitting begins inside the entry.
    local cuts = { a }
    for _, s in ipairs(sittings) do
        if s.from > a and s.from < b then cuts[#cuts + 1] = s.from end
    end
    cuts[#cuts + 1] = b

    -- A stretch no sitting touches (a week's days before its first
    -- evening, capture that was off) is no piece of its own: it joins the
    -- next one, or the one before at the end.
    local function Touched(pa, pb)
        for _, s in ipairs(sittings) do
            if s.from < pb and s.to >= pa then return true end
        end
        return false
    end
    local ranges, carry = {}, nil
    for i = 1, #cuts - 1 do
        local pa, pb = carry or cuts[i], cuts[i + 1]
        if pb > pa then
            if Touched(pa, pb) or #sittings == 0 then
                ranges[#ranges + 1] = { pa, pb }
                carry = nil
            else
                carry = pa
            end
        end
    end
    if carry then
        if ranges[#ranges] then ranges[#ranges][2] = b else ranges[1] = { carry, b } end
    end

    local all = {}
    for _, range in ipairs(ranges) do
        local pa, pb = range[1], range[2]
        do
            local p = Gather(j, pa, pb, ctx)
            p.kind, p.level, p.week, p.known, p.first = e.kind, e.level, e.week, e.known, e.first
            p.current = e.current and pb == b or nil
            p.reached = pa == a and e.reached or nil
            p.out = pb == b and e.out or nil
            local s = ns.Sittings.At(j, pa)
            if not s then
                for _, other in ipairs(sittings) do
                    if other.from >= pa and other.from < pb then
                        s = other
                        break
                    end
                end
            end
            p.sitting, p.at = s, s and s.from or pa
            p.many = (perDay[Recap.SittingDay(p.at)] or 0) > 1 or nil
            p.runs = Recap.Runs(ctx, pa, pb)
            -- The battleground sessions begun here (Core/Matches.lua): a
            -- session belongs to the piece it began in, whole (Jan, 9 Nov).
            p.battlegrounds = ctx.me and ns.Matches.Between(ctx.me, pa, pb) or {}
            p.hindsight = {}
            for _, f in ipairs(e.hindsight or {}) do
                if f.t >= pa and f.t < pb then p.hindsight[#p.hindsight + 1] = f end
            end
            p.faces = Recap.Faces(p, ctx)
            all[#all + 1] = p
        end
    end

    local longest
    for _, p in ipairs(all) do
        if p.seconds >= SLIVER or Notable(p) then pieces[#pieces + 1] = p end
        if not longest or p.seconds > longest.seconds then longest = p end
    end
    if #pieces == 0 and longest then pieces[1] = longest end
    -- (a piece with a battleground session is never spliced either, as one
    -- with a run: its line under the sitting is the only way to its pages,
    -- UI/Journey/Left.lua, and an entry drawn whole has no sessions)
    e.spliced = #pieces <= 1 and (not pieces[1] or (#pieces[1].runs == 0 and #pieces[1].battlegrounds == 0))
    return pieces
end

-- JRN-15: every zone map with time on it, by first visit, with its level
-- range and the time spent there.
function Recap.Zones(j)
    local list, byMap = {}, {}
    for _, seg in ipairs(Journey.All(j)) do
        if (seg.kind == "stop" or seg.kind == "road") and seg.mapID then
            local z = byMap[seg.mapID]
            if not z then
                z = { mapID = seg.mapID, first = seg.from, last = seg.to, seconds = 0,
                    levelMin = seg.levelFrom, levelMax = seg.levelTo }
                byMap[seg.mapID] = z
                list[#list + 1] = z
            end
            z.last = math.max(z.last, seg.to)
            z.seconds = z.seconds + (seg.kind == "stop" and seg.seconds or (seg.to - seg.from))
            if seg.levelFrom and (not z.levelMin or seg.levelFrom < z.levelMin) then z.levelMin = seg.levelFrom end
            if seg.levelTo and (not z.levelMax or seg.levelTo > z.levelMax) then z.levelMax = seg.levelTo end
        end
    end
    table.sort(list, function(a, b) return a.first < b.first end)
    return list
end

--------------------------------------------------------------------------
-- One zone sheet (JRN-10, JRN-14)
--------------------------------------------------------------------------

-- Where a stretch a..b happened: the segment (not a flight) it overlapped
-- most, on `mapID` when given, and that segment's point at the middle of
-- the overlap: a stop's centre, a road's point nearest in time, a
-- dungeon's door. Returns mapID, x, y, that middle's time and the seconds
-- of the overlap (what SettleNear weighs its stretches by), or nil.
function Recap.Settle(j, a, b, mapID)
    local best, most = nil, -1
    for _, seg in ipairs(Journey.All(j)) do
        if seg.kind ~= "flight" and seg.mapID and (not mapID or seg.mapID == mapID) and Touches(seg, a, b + 1) then
            local span = Overlap(seg.from, seg.to, a, b)
            if span > most then best, most = seg, span end
        end
    end
    if not best then return nil end
    local t = math.max(best.from, a) + math.max(most, 0) / 2
    local map, x, y = Journey.PointIn(best, t)
    if not x then return nil end
    return map, x, y, t, math.max(most, 0)
end

-- Settle, over the stretches somebody was near the user (a participant's
-- `near`, Sessions.NearStretches: { { from, to }, ... } in time order)
-- instead of the whole session: a friend grouped from across the map
-- was placed on the user's own road, and told as there (6 Nov 2026,
-- .claude/bugs.md). Each stretch is cut to a..b (either may be nil) and
-- settled on its own; the one whose segment it overlapped longest wins,
-- the earlier on a tie, as Settle keeps the earlier segment. Returns
-- what Settle does and then the stretch that won (the span a road is
-- drawn over), or nil where no stretch lands on the route in a..b; an
-- empty list settles nowhere.
function Recap.SettleNear(j, near, a, b, mapID)
    local best, most, won
    for _, s in ipairs(near) do
        local lo, hi = math.max(s[1], a or s[1]), math.min(s[2], b or s[2])
        if hi >= lo then
            local map, x, y, t, span = Recap.Settle(j, lo, hi, mapID)
            if x and (not best or span > most) then
                best, most, won = { map, x, y, t }, span, s
            end
        end
    end
    if not best then return nil end
    return best[1], best[2], best[3], best[4], most, won
end

-- Where on `mapID` the route was at `t`, if it was on that map then.
local function OnMap(j, mapID, t)
    local seg, map, x, y = Journey.At(j, t)
    if seg and map == mapID and x then return x, y, seg end
    return nil
end

-- What the sheet of `mapID` draws: its stops, roads, flights that start or
-- end on it, dungeons entered from it, the levels reached on it, and the
-- meetings placed on it -- each { kind, t, x, y, level, ... }.
function Recap.Sheet(j, mapID, ctx)
    ctx = ctx or {}
    local sheet = { mapID = mapID, stops = {}, roads = {}, flights = {}, dungeons = {}, pins = {}, meetings = {} }
    if not j then return sheet end

    for _, seg in ipairs(Journey.All(j)) do
        local kind = seg.kind
        if kind == "stop" and seg.mapID == mapID then
            sheet.stops[#sheet.stops + 1] = seg
        elseif kind == "road" and seg.mapID == mapID then
            sheet.roads[#sheet.roads + 1] = seg
        elseif kind == "flight" and (seg.mapID1 == mapID or seg.mapID2 == mapID) then
            sheet.flights[#sheet.flights + 1] = seg
        elseif kind == "dungeon" and seg.mapID == mapID and seg.x then
            sheet.dungeons[#sheet.dungeons + 1] = seg
        end
    end

    for n, rec in pairs(j.levels or {}) do
        if rec.mapID == mapID and rec.x then
            sheet.pins[#sheet.pins + 1] = { level = n, x = rec.x, y = rec.y, at = rec.at }
        end
    end
    table.sort(sheet.pins, function(a, b) return a.level < b.level end)

    local meetings = sheet.meetings

    -- Together sessions: at the segment on this map they overlapped most,
    -- the stop's centre or the road's point nearest in time.
    for _, session in ipairs(ctx.sessions or {}) do
        local s1 = session.startedAt
        local s2 = session.endedAt or ns.Sessions.LastTogether(session)
        local _, x, y = Recap.Settle(j, s1, s2, mapID)
        if x then
            meetings[#meetings + 1] = { kind = "session", t = s1, x = x, y = y, session = session,
                level = Recap.LevelAt(j, s1) }
        end
    end

    -- Fights: where they were fought, else by time.
    for _, mark in ipairs(j.marks or {}) do
        if mark.kind == "fight" then
            local x, y
            if mark.mapID == mapID and mark.x then
                x, y = mark.x, mark.y
            elseif not (mark.mapID and mark.x) then
                x, y = OnMap(j, mapID, mark.t)
            end
            if x then
                meetings[#meetings + 1] = { kind = "fight", t = mark.t, x = x, y = y, mark = mark,
                    level = Recap.LevelAt(j, mark.t) }
            end
        end
    end

    -- Notes: by their own position when it is on this zone's map, else by
    -- the time they were written.
    for _, note in ipairs(ctx.notes or {}) do
        local x, y
        if note.mapID == mapID and note.x then
            x, y = note.x, note.y
        elseif not (note.mapID and ns.ZoneOf(note.mapID) == note.mapID and note.x) then
            x, y = OnMap(j, mapID, note.time)
        end
        if x then
            meetings[#meetings + 1] = { kind = "note", t = note.time, x = x, y = y, note = note,
                level = note.myLevel or Recap.LevelAt(j, note.time) }
        end
    end

    table.sort(meetings, ByTime)
    return sheet
end

--------------------------------------------------------------------------
-- First sightings, in hindsight (JRN-23)
--------------------------------------------------------------------------

-- Where the route was at `t`: mapID, x, y, segment. Inside a segment, its point at
-- `t` (Journey.At); in a short gap (a fight pauses the capture), the
-- nearer end of the segments either side, within HINDSIGHT.slack. A time
-- this character's route never covered (an alt was playing) is nil.
function Recap.WhereAt(j, t)
    if not (j and t) then return nil end
    local seg, map, x, y = Journey.At(j, t)
    if seg then
        if x then return map, x, y, seg end
        return nil
    end
    local best, gap, at = nil, HINDSIGHT.slack, nil
    for _, s in ipairs(Journey.All(j)) do
        local d = s.to < t and t - s.to or s.from - t
        if d >= 0 and d <= gap then best, gap, at = s, d, s.to < t and s.to or s.from end
    end
    if not best then return nil end
    map, x, y = Journey.PointIn(best, at)
    if not x then return nil end
    return map, x, y, best
end

-- What first made `guid` matter (D6 amended), and when, or nil: the
-- earlier of being added to the diary and an interaction row of grouping,
-- trading, whispering or saying something (`matters`). Only something done
-- with them: being seen again is not (11 Oct: passers-by seen on both sides
-- of midnight, never spoken to, took a plate's margin). `ctx` carries the
-- stores, read only: diary, interactions, characters. Returns the hinge
-- itself (the interaction row, or the diary entry where the add came first,
-- the add winning a tie as it always has), its time, and which it was
-- ("row" or "added").
-- (5 Nov 2026: split out of Matters for the stranger-glimpse proposal: the
-- glimpse writes the hinge's own words and adds them at its place, so it
-- needs the row, not only its time. Matters reads through this, so the
-- plate's first sighting and the glimpse can never disagree about it.)
function Recap.Hinge(guid, ctx)
    local record = ctx.characters and ctx.characters[guid]
    if not (record and record.firstSeen) then return nil end
    local best, at, how
    local function Take(what, t, kind)
        if t and (not at or t < at) then best, at, how = what, t, kind end
    end

    local entry = ctx.diary and ctx.diary[guid]
    if entry then Take(entry, entry.addedAt or record.firstSeen, "added") end

    for _, row in ipairs(ctx.interactions and ctx.interactions[guid] or {}) do
        if ns.Rows.Get(row.type).matters then
            Take(row, row.time, "row")
            break
        end
    end

    return best, at, how
end

-- When `guid` first mattered, or nil: the hinge's time (Recap.Hinge).
function Recap.Matters(guid, ctx)
    local _, t = Recap.Hinge(guid, ctx)
    return t
end

-- JRN-23: the first sightings worth showing on `j`, oldest first: each
-- { guid, t, mapID, x, y, level, metLevel, mattered }. A first sighting
-- shows only once the person mattered later, not when that was the same
-- encounter (HINDSIGHT.encounter), and only where this character's road
-- was at the time. Nothing here is stored: the record goes, and so does
-- the sighting (INT-2).
function Recap.FirstSightings(j, ctx)
    local list = {}
    if not (j and ctx and ctx.characters) then return list end
    local own = ctx.own or {}
    local from, to = j.startedAt or -math.huge, ctx.now or math.huge
    -- Only someone in the diary or the buffer can have mattered (Hinge):
    -- whoever of them is still packed is a record before the walk.
    ns.Strangers.UnpackThose(ctx.diary)
    ns.Strangers.UnpackThose(ctx.interactions)
    for guid, record in pairs(ctx.characters) do
        local t = record.firstSeen
        if t and t >= from and t <= to and not record.isSelf and not own[guid] then
            local mattered = Recap.Matters(guid, ctx)
            if mattered and mattered - t > HINDSIGHT.encounter then
                local map, x, y, seg = Recap.WhereAt(j, t)
                if x then
                    list[#list + 1] = { guid = guid, t = t, mapID = map, x = x, y = y,
                        subZone = seg.kind == "stop" and seg.subZone or nil,
                        level = Recap.LevelAt(j, t), metLevel = Recap.LevelAt(j, mattered), mattered = mattered }
                end
            end
        end
    end
    table.sort(list, function(a, b)
        if a.t ~= b.t then return a.t < b.t end
        return a.guid < b.guid
    end)
    return list
end

-- Which of the user's characters' roads was somewhere at `t`, and where:
-- me (its GUID), j (its route), mapID, x, y, the segment; nil where no road
-- was there (each road read from its start, Recap.WhereAt's slack and all).
-- (5 Nov 2026: split out of FirstSightingOf for the stranger-glimpse
-- proposal, whose page places a first sighting the hindsight gate does not
-- pass the same way; neither returns anything different for it.)
function Recap.OnRoads(t)
    if not t then return nil end
    for me, j in pairs(ns.db.journey or {}) do
        if (j.startedAt or math.huge) <= t then
            local map, x, y, seg = Recap.WhereAt(j, t)
            if x then return me, j, map, x, y, seg end
        end
    end
    return nil
end

-- JRN-23 on a People page: where `guid` was first seen, on whichever of
-- the user's characters' roads it happened, once they mattered. Nil when
-- the gate is not passed or no road was there.
function Recap.FirstSightingOf(guid, now)
    local ctx = { now = now or ns.Now(), diary = ns.db.diary, interactions = ns.db.interactions,
        characters = ns.db.characters, own = ns.OwnCharacters() }
    local record = ctx.characters[guid]
    if not (record and record.firstSeen) or record.isSelf or ctx.own[guid] then return nil end
    local t = record.firstSeen
    local mattered = Recap.Matters(guid, ctx)
    if not (mattered and mattered - t > HINDSIGHT.encounter) then return nil end
    local me, j, map, x, y, seg = Recap.OnRoads(t)
    if not me then return nil end
    return { guid = guid, me = me, t = t, mapID = map, x = x, y = y,
        subZone = seg.kind == "stop" and seg.subZone or nil, level = Recap.LevelAt(j, t),
        metLevel = Recap.LevelAt(j, mattered), mattered = mattered }
end

--------------------------------------------------------------------------
-- Faces and plates (JRN-21, JRN-22)
--------------------------------------------------------------------------

-- JRN-22: everyone from the diary crossed in an entry, once each, in the
-- order met: { guid, t, rival }. A rival is a diary entry tagged "foe".
function Recap.Faces(e, ctx)
    local diary = ctx.diary or {}
    local seen, list = {}, {}
    local function Add(guid, t)
        if not (guid and diary[guid]) then return end
        local face = seen[guid]
        if face then
            if t < face.t then face.t = t end
            return
        end
        face = { guid = guid, t = t }
        for _, tag in ipairs(diary[guid].tags or {}) do
            if tag == "foe" then face.rival = true end
        end
        seen[guid] = face
        list[#list + 1] = face
    end
    for _, session in ipairs(ctx.sessions or {}) do
        local s1 = session.startedAt
        local s2 = session.endedAt or ns.Sessions.LastTogether(session)
        if Overlap(s1, s2, e.from, e.to) > 0 or (s1 >= e.from and s1 < e.to) then
            for guid in pairs(session.participants or {}) do Add(guid, math.max(s1, e.from)) end
        end
    end
    for _, mark in ipairs(e.fights or {}) do Add(mark.guid, mark.t) end
    for _, note in ipairs(e.notes or {}) do
        for guid in pairs(note.about or {}) do Add(guid, note.time) end
    end
    for _, f in ipairs(e.hindsight or {}) do Add(f.guid, f.t) end
    table.sort(list, function(a, b)
        if a.t ~= b.t then return a.t < b.t end
        return a.guid < b.guid
    end)
    return list
end

-- A position for a note or a fight mark: its own when that is on a zone
-- map, else the route's at its time (as the plates and Sheet place them).
local function Own(j, mapID, x, y, t)
    if mapID and x and ns.ZoneOf and ns.ZoneOf(mapID) == mapID then return mapID, x, y end
    return Recap.WhereAt(j, t)
end
Recap.Own = Own

-- A feature's record placed as its moment is (Moments, below): the moment
-- and its map.
local function Placed(j, spec, rec)
    if spec.moment then
        local m, map = spec.moment(j, rec, Own)
        return m, map
    end
    local map = Own(j, rec.mapID, rec.x, rec.y, rec.t)
    return { kind = spec.kind, t = rec.t }, map
end

-- RegisterMoment's `errand` and `stands`, for entry `e` once every kind has
-- gathered: each record a kind offers as an errand goes to the first sheet
-- (in the kinds' order, then the entry's) whose span holds its moment's
-- time on its moment's map; a sheet whose `stands` refuses what it was
-- offered leaves the entry, and what was offered to it is free for the
-- next. Kept as e.errands = { [record] = { sheet = the sheet's record,
-- errand } }, which Moments turns into moments (a record, not a moment:
-- Moments makes new moments each time it is asked). Nothing is written on
-- a record.
Offer = function(j, e)
    e.errands = {}
    local offered
    for _, spec in ipairs(MOMENTS) do
        if spec.errand then
            for _, rec in ipairs(e[spec.entry] or {}) do
                local m, map = Placed(j, spec, rec)
                local errand = m and map and spec.errand(rec)
                if type(errand) == "table" then
                    errand.t = m.t
                    offered = offered or {}
                    offered[#offered + 1] = { rec = rec, errand = errand, t = m.t, mapID = map }
                end
            end
        end
    end
    for _, spec in ipairs(MOMENTS) do
        if spec.sheet and (offered or spec.stands) then
            local list, kept = e[spec.entry] or {}, {}
            for _, rec in ipairs(list) do
                local m, map = Placed(j, spec, rec)
                local mine, errands = {}, {}
                local from, to = m and m.from, m and m.to
                if type(from) == "number" and type(to) == "number" then
                    for _, o in ipairs(offered or {}) do
                        if not e.errands[o.rec] and o.mapID == map and o.t >= from and o.t <= to then
                            mine[#mine + 1] = o
                            errands[#errands + 1] = o.errand
                        end
                    end
                end
                if not spec.stands or spec.stands(rec, errands) then
                    kept[#kept + 1] = rec
                    for _, o in ipairs(mine) do e.errands[o.rec] = { sheet = rec, errand = o.errand } end
                end
            end
            for i = #list, 1, -1 do list[i] = nil end
            for i, rec in ipairs(kept) do list[i] = rec end
        end
    end
end

-- What put an entry's places on the page (JRN-21): every moment of `e`
-- with a spot on a zone map, each { kind, mapID, x, y, t, ... }. `all`
-- (the ticklist's, Recap.Choices): the ones the player left out too, marked
-- `chosen = "out"`, and nothing listed in e.hidden.
function Recap.Moments(j, e, ctx, all)
    local list = {}
    local function Add(m, map, x, y)
        if not (map and x) then return end
        m.mapID, m.x, m.y = map, x, y
        list[#list + 1] = m
    end

    for _, session in ipairs(ctx.sessions or {}) do
        local s1 = session.startedAt
        local s2 = session.endedAt or ns.Sessions.LastTogether(session)
        local a, b = math.max(s1, e.from), math.min(s2, e.to)
        if b > a or (s1 >= e.from and s1 < e.to) then
            -- At the time it was where it is marked, not when the entry
            -- began: a session already under way would share that moment
            -- with the level's own pin, a plate away.
            -- Its time together is this entry's share of it, as the entry's
            -- people have it (Gather), not the whole session's: a session
            -- over three levels is not three times as long (11 Oct, in the
            -- client: "2 h 41 min together" under levels 8, 9 and 10).
            -- Each face where that person was near the user (SettleNear
            -- over their `near`, 6 Nov 2026): one who was grouped from
            -- across the map has no face on the user's own road; one from
            -- before `near` was kept is near throughout, settled as the
            -- session is.
            local map, x, y, t = Recap.Settle(j, a, math.max(a, b))
            local share = Overlap(s1, s2, e.from, e.to) / math.max(s2 - s1, 1)
            -- (an imported session's strangers: no moment, Recap.Companion)
            for guid, p in pairs(session.participants or {}) do
                if Recap.Companion(session, guid) then
                    local near = ns.Sessions.NearStretches(session, p)
                    local pm, px, py, pt = map, x, y, t
                    if near then pm, px, py, pt = Recap.SettleNear(j, near, a, math.max(a, b)) end
                    Add({ kind = "session", guid = guid, t = pt or a, since = a, session = session,
                        seconds = (p.seconds or 0) * share }, pm, px, py)
                end
            end
        end
    end
    for _, mark in ipairs(e.fights or {}) do
        local map, x, y = Own(j, mark.mapID, mark.x, mark.y, mark.t)
        Add({ kind = "fight", guid = mark.guid, outcome = mark.outcome, t = mark.t, mark = mark }, map, x, y)
    end
    for _, note in ipairs(e.notes or {}) do
        local map, x, y = Own(j, note.mapID, note.x, note.y, note.time)
        for guid in pairs(note.about or {}) do
            Add({ kind = "note", guid = guid, t = note.time, note = note }, map, x, y)
        end
    end
    for _, f in ipairs(e.hindsight or {}) do
        Add({ kind = "first", guid = f.guid, t = f.t, metLevel = f.metLevel, first = f }, f.mapID, f.x, f.y)
    end
    if e.reached and e.reached.mapID then
        Add({ kind = "level", level = e.level, t = e.reached.at }, e.reached.mapID, e.reached.x, e.reached.y)
    end
    -- Where the level ended, the next one reached: a plate shows both ends.
    if e.out and e.out.mapID then
        Add({ kind = "level", level = e.out.level, t = e.out.at, out = true }, e.out.mapID, e.out.x, e.out.y)
    end
    for _, seg in ipairs(e.deaths or {}) do
        local map, x, y = Journey.PointIn(seg, (seg.from + seg.to) / 2)
        Add({ kind = "death", t = seg.from, seg = seg }, map, x, y)
    end
    -- The features' (RegisterMoment), each record where it happened.
    for _, spec in ipairs(MOMENTS) do
        for _, rec in ipairs(e[spec.entry] or {}) do
            if spec.moment then
                Add(spec.moment(j, rec, Own))
            else
                local map, x, y = Own(j, rec.mapID, rec.x, rec.y, rec.t)
                Add({ kind = spec.kind, t = rec.t, [spec.field] = rec }, map, x, y)
            end
        end
    end
    -- A zone new to the road: its first spot, when this entry holds it.
    local firsts = {}
    for _, seg in ipairs(Journey.All(j)) do
        if (seg.kind == "stop" or seg.kind == "road") and seg.mapID and not firsts[seg.mapID] then
            firsts[seg.mapID] = seg
        end
    end
    for map, seg in pairs(firsts) do
        if seg.from >= e.from and seg.from < e.to then
            local _, x, y = Journey.PointIn(seg, seg.from)
            Add({ kind = "arrive", t = seg.from, seg = seg }, map, x, y)
        end
    end
    for _, d in ipairs(e.dungeons or {}) do
        Add({ kind = "dungeon", t = d.seg.from, seg = d.seg, name = d.name, visit = d.visit }, d.seg.mapID, d.seg.x,
            d.seg.y)
    end
    for _, stop in ipairs(e.stops or {}) do
        local seg = stop.seg
        Add({ kind = "stay", t = seg.from, seg = seg, seconds = stop.seconds }, seg.mapID, seg.x, seg.y)
    end
    if e.longestRoad then
        local seg = e.longestRoad.seg
        local mid = (math.max(seg.from, e.from) + math.min(seg.to, e.to)) / 2
        local map, x, y = Journey.PointIn(seg, mid)
        Add({ kind = "road", t = seg.from, seg = seg, seconds = e.longestRoad.seconds }, map, x, y)
    end
    -- The player's choices (Core/Chosen.lua). One left out is off the page,
    -- the level's zone page and what is told of it, and listed in e.hidden
    -- with its key, once however often this is asked, so the ticklist can
    -- bring it back (the map's menu lists only custom cards, by their `rec`).
    -- One kept ranks above the rest (Rank).
    local chosen = j and j.chosen
    if chosen and next(chosen) ~= nil and all then
        for _, m in ipairs(list) do
            local choice = chosen[Recap.Key(m)]
            if choice then m.chosen = choice end
        end
    elseif chosen and next(chosen) ~= nil then
        e.leftOut, e.hidden = e.leftOut or {}, e.hidden or {}
        for i = #list, 1, -1 do
            local m = list[i]
            local key = Recap.Key(m)
            local choice = chosen[key]
            if choice == "out" then
                table.remove(list, i)
                if not e.leftOut[key] then
                    local h = { kind = m.kind, key = key, moment = m }
                    e.leftOut[key] = h
                    e.hidden[#e.hidden + 1] = h
                end
            elseif choice == "keep" then
                m.chosen = "keep"
            end
        end
    end
    -- The errands offered to the entry's sheets (Offer, as it was gathered):
    -- each one's moment marked `errandOf` its sheet's moment, and listed on
    -- it, in time order, as `errands` ({ errand, moment }). One the player
    -- left out is no errand of it (here it is gone already, or, for the
    -- ticklist, marked `out`).
    if e.errands and next(e.errands) ~= nil then
        local sheetOf = {}
        for _, m in ipairs(list) do
            local spec = MOMENT[m.kind]
            if spec and spec.sheet and spec.field and m[spec.field] then sheetOf[m[spec.field]] = m end
        end
        for _, m in ipairs(list) do
            local spec = MOMENT[m.kind]
            local offer = spec and spec.errand and spec.field and e.errands[m[spec.field]]
            local s = offer and sheetOf[offer.sheet]
            if s and m.chosen ~= "out" then
                m.errandOf = s
                s.errands = s.errands or {}
                s.errands[#s.errands + 1] = { errand = offer.errand, moment = m }
            end
        end
        for _, s in pairs(sheetOf) do
            if s.errands then table.sort(s.errands, function(a, b) return a.moment.t < b.moment.t end) end
        end
    end
    return list
end

-- Whether `m` fits in `plate` at the window w, h: the moments' box with it
-- added spans no more than PLATES.inset of the window either way.
local function Fits(plate, m, w, h)
    if plate.mapID ~= m.mapID then return false end
    local x0, x1 = math.min(plate.x0, m.x), math.max(plate.x1, m.x)
    local y0, y1 = math.min(plate.y0, m.y), math.max(plate.y1, m.y)
    return x1 - x0 <= w * PLATES.inset and y1 - y0 <= h * PLATES.inset
end
Recap.Fits, Recap.PLATES = Fits, PLATES

-- Whether `plate` (Recap.Plates's) still holds at another window w, h than
-- the one it was grouped at: its moments span no more than PLATES.inset of
-- it, as Fits asks of each moment going in. The UI asks it of a slot of
-- another size (a small print, a page whose slots differ). A sheet has no
-- window, so every slot holds it (RegisterMoment's `sheet`).
function Recap.Holds(plate, w, h)
    if plate.sheet then return true end
    return plate.x1 - plate.x0 <= w * PLATES.inset and plate.y1 - plate.y0 <= h * PLATES.inset
end

-- Whether the page draws `plate` as a print (a light plate in a snapshot's
-- slot) rather than full. The UI's to say, as only it knows a snapshot's
-- window: UI/Journey/Layouts.lua sets this to its own test (light, and held
-- by a snapshot: the `L` LayoutFor writes). The plate's weight alone until
-- then (the tests of the core).
function Recap.Print(plate)
    return plate.light == true
end

-- The room rule (the city-trips proposal's hook 3, 24 Nov 2026): whether
-- `plates`, the ones a page would show, fit one right page. With no sheet,
-- as ever: PLATES.max. With a sheet, half the page is the sheet's and the
-- other half holds one full plate, or up to two prints (LAYOUT's eight
-- pages with an `H`: H, HF, FH, HL, LH, HLL, LHL, LLH), and never a second
-- sheet. Asked by Recap.Plates alone, so the page (PlatesOf) and a tick's
-- simulation (Chosen.Tick) ask the one rule, and a page never falls
-- through to a map's slot for a sheet (LAYOUT[#plates]).
function Recap.Room(plates)
    local sheets, prints, full = 0, 0, 0
    for _, p in ipairs(plates) do
        if p.sheet then
            sheets = sheets + 1
        elseif Recap.Print(p) then
            prints = prints + 1
        else
            full = full + 1
        end
    end
    if sheets == 0 then return #plates <= PLATES.max end
    if sheets > 1 then return false end
    return (full == 0 and prints <= 2) or (full == 1 and prints == 0)
end

-- Whether the player kept anything on `plate`: a keep, or a card of theirs
-- (both rank as CUSTOM_RANK).
local function Kept(plate)
    for _, m in ipairs(plate.moments) do
        if m.chosen == "keep" or Rank(m) <= CUSTOM_RANK then return true end
    end
    return false
end

-- JRN-21 (Decisions 2, 3, 10): the places `e` is remembered by, at most
-- PLATES.max, oldest first. A plate is a place, not an event: moments go
-- into the first plate whose window they fit, most important first, so a
-- level spent on one hillside is one plate. The places with the best
-- moments win; ties go to the busier, then the earlier. `cover(mapID)` is
-- the plate's window on that map in 0..1 units (w, h), from the art: the
-- UI's to know, a constant in the tests. Each plate: { mapID, cx, cy, t,
-- rank, moments, light }, its moments in time order, `light` when every
-- one of them is a LIGHT kind. `plates.spare`: the places cut for want of
-- room, alike, best first; `plates.loose`: the moments that opened no plate
-- and fitted none (a second stay in a zone shown, filler, a level's pin),
-- in the order placed. Neither is read by the page: the ticklist's
-- (Recap.Choices).
-- A sheet's moment (RegisterMoment's `sheet`) is a plate of its own,
-- `sheet` its kind, holding it and the stays and errands it tells (Told)
-- and nothing else; the page is then cut to the room rule (Room), which may send the
-- sheet itself to `spare`.
function Recap.Plates(j, e, ctx, cover)
    local moments = Recap.Moments(j, e, ctx or {})
    -- A level's pins rank last, so they are placed after everything else:
    -- one joins the plate of whatever happened where it was reached, and
    -- never stretches a plate's box before a moment that matters is in.
    table.sort(moments, function(a, b)
        local ra, rb = Rank(a), Rank(b)
        if ra ~= rb then return ra < rb end
        return a.t < b.t
    end)

    -- The places, with the stays and errands each sheet tells in its plate
    -- (Told), except a sheet in `freed` (one cut for room: its visit's stay
    -- and errands are grouped as ever, so the visit is still on the page as
    -- a place, and an errand's card and mark are back on it).
    local function Arrange(freed)
        -- Which sheet tells each stay or errand: the first in rank order
        -- that does.
        local toldBy = {}
        for _, s in ipairs(moments) do
            if IsSheet(s) and not freed[s] then
                for _, m in ipairs(moments) do
                    if not toldBy[m] and Told(s, m) then toldBy[m] = s end
                end
            end
        end
        local plates, loose, sheetOf = {}, {}, {}
        for _, m in ipairs(moments) do
            if IsSheet(m) then
                -- A sheet opens a plate of its own, whatever its rank, and
                -- nothing else goes in but what it tells (below).
                local plate = { mapID = m.mapID, x0 = m.x, x1 = m.x, y0 = m.y, y1 = m.y, t = m.t, rank = Rank(m),
                    moments = { m }, sheet = m.kind }
                plates[#plates + 1] = plate
                sheetOf[m] = plate
            elseif not toldBy[m] then
                local w, h = cover(m.mapID)
                w, h = w or PLATES.window, h or PLATES.window
                local into
                for _, plate in ipairs(plates) do
                    if not plate.sheet and Fits(plate, m, w, h) then
                        into = plate
                        break
                    end
                end
                if into then
                    into.x0, into.x1 = math.min(into.x0, m.x), math.max(into.x1, m.x)
                    into.y0, into.y1 = math.min(into.y0, m.y), math.max(into.y1, m.y)
                    into.moments[#into.moments + 1] = m
                    into.t = math.min(into.t, m.t)
                else
                    -- Only a moment that would win a plate opens one. A long stay
                    -- opens one in a zone no plate shows yet (a level that went
                    -- somewhere quiet still shows it went); the longest road, and
                    -- then a level's pin, only when there is nothing at all. A pin alone
                    -- took a plate, and the same spot is the next level's start:
                    -- one level-up was two plates (11 Oct, in the client: Goldshire
                    -- last under level 9 and first under level 10, empty both times).
                    -- (A sheet is no map: a zone it is on is not shown by it.)
                    local rank, shown = Rank(m), false
                    for _, plate in ipairs(plates) do shown = shown or (not plate.sheet and plate.mapID == m.mapID) end
                    -- (a moment the player kept opens one, a level's pin too)
                    local opens = (m.kind ~= "level" or m.chosen == "keep")
                        and (rank < RANK.stay or (rank == RANK.stay and not shown))
                    local maps = 0
                    for _, plate in ipairs(plates) do if not plate.sheet then maps = maps + 1 end end
                    if opens or maps == 0 then
                        plates[#plates + 1] = { mapID = m.mapID, x0 = m.x, x1 = m.x, y0 = m.y, y1 = m.y,
                            t = m.t, rank = rank, moments = { m } }
                    else
                        loose[#loose + 1] = m
                    end
                end
            end
        end
        -- The stays and errands a sheet tells, in its plate: a visit told once.
        for _, m in ipairs(moments) do
            local plate = toldBy[m] and sheetOf[toldBy[m]]
            if plate then plate.moments[#plate.moments + 1] = m end
        end
        -- A plate that is only a dungeon's door (with an arrival or a level's
        -- pin at most) is left out where the run behind the door was recorded:
        -- the run has a page of its own (UI/Journey/Run.lua; the user, 28 Oct),
        -- and a map with one door on it beside it says nothing more. Not where
        -- the player kept anything on it (Core/Chosen.lua): the ticklist lists
        -- every door, and a door kept is wanted on the page.
        for i = #plates, 1, -1 do
            local doorOnly, recorded, kept = true, false, false
            for _, m in ipairs(plates[i].moments) do
                kept = kept or m.chosen == "keep"
                if m.kind == "dungeon" then
                    recorded = recorded or m.visit ~= nil
                elseif not DOOR_ONLY[m.kind] then
                    doorOnly = false
                end
            end
            if doorOnly and recorded and not kept then table.remove(plates, i) end
        end
        table.sort(plates, function(a, b)
            if a.rank ~= b.rank then return a.rank < b.rank end
            if #a.moments ~= #b.moments then return #a.moments > #b.moments end
            return a.t < b.t
        end)
        for _, plate in ipairs(plates) do
            plate.cx, plate.cy = (plate.x0 + plate.x1) / 2, (plate.y0 + plate.y1) / 2
            table.sort(plate.moments, ByTime)
            plate.light = true
            for _, m in ipairs(plate.moments) do plate.light = plate.light and LIGHT[m.kind] == true end
        end
        -- The page: the best PLATES.max, then cut to the room rule (Room).
        -- At most one sheet is taken (a second is spare, never on the page);
        -- a pattern with no room loses its lowest-ranked plate the player
        -- has not kept (the sheet as any other), or, all of them kept, its
        -- lowest, and the best of the rest is asked in its place. Without a
        -- sheet the first try always fits: the best three, as ever.
        local out = {}
        local page
        while true do
            page = {}
            local sheets = 0
            for _, plate in ipairs(plates) do
                if not out[plate] and #page < PLATES.max and not (plate.sheet and sheets > 0) then
                    if plate.sheet then sheets = sheets + 1 end
                    page[#page + 1] = plate
                end
            end
            if Recap.Room(page) or #page == 0 then break end
            local cut
            for i = #page, 1, -1 do
                if not Kept(page[i]) then
                    cut = page[i]
                    break
                end
            end
            out[cut or page[#page]] = true
        end
        -- The places that did not fit are kept beside the page's, best first,
        -- for the ticklist (.claude/features/choose-page.md): `spare`, which the
        -- page never reads. (A door left out above is not one: it is never shown.)
        local on, spare = {}, {}
        for _, plate in ipairs(page) do on[plate] = true end
        for _, plate in ipairs(plates) do
            if not on[plate] then spare[#spare + 1] = plate end
        end
        return page, spare, loose
    end

    local plates, spare, loose = Arrange({})
    -- A sheet cut for room lets its visit's stay go: grouped again with
    -- that sheet telling nothing, so the place is not lost with it.
    local freed, again = {}, false
    for _, plate in ipairs(spare) do
        if plate.sheet and #plate.moments > 1 then
            for _, m in ipairs(plate.moments) do
                if IsSheet(m) then freed[m] = true end
            end
            again = true
        end
    end
    if again then plates, spare, loose = Arrange(freed) end
    table.sort(plates, ByTime)
    plates.spare, plates.loose = spare, loose
    return plates
end

--------------------------------------------------------------------------
-- From the diary, cached
--------------------------------------------------------------------------

-- What the diary holds of the user's character `guid`: its sessions, notes
-- and instance visits; and, read only, the stores first sightings are
-- judged from (JRN-23): the diary, the buffer, the records, and the user's
-- own characters.
function Recap.Context(guid, now)
    local ctx = { me = guid, now = now or ns.Now(), maxLevel = Journey.MaxLevel(), sessions = {}, notes = {}, visits = {},
        diary = ns.db.diary, interactions = ns.db.interactions, characters = ns.db.characters,
        own = ns.OwnCharacters() }
    for _, session in pairs(ns.db.sessions) do
        if session.me == guid then ctx.sessions[#ctx.sessions + 1] = session end
    end
    table.sort(ctx.sessions, function(a, b) return a.startedAt < b.startedAt end)
    for _, note in pairs(ns.db.notes) do
        if note.me == guid then ctx.notes[#ctx.notes + 1] = note end
    end
    for _, visit in pairs(ns.db.instances) do
        if visit.me == guid then ctx.visits[#ctx.visits + 1] = visit end
    end
    if guid == ns.ownGUID then
        ctx.level = ns.Plain(UnitLevel("player"))
    end
    local own = ns.OwnCharacters()[guid]
    ctx.level = ctx.level or (own and own.level)
    -- /sd testdata's route plays at a pretend cap of its own.
    local j = Journey.For(guid)
    if j and j.test then
        ctx.maxLevel, ctx.level = j.test.maxLevel or ctx.maxLevel, j.test.level or ctx.level
    end
    return ctx
end

-- The recap is rebuilt only when the route or the diary moved (Journey's
-- version, ns.dataVersion), someone was seen or dealt with anew
-- (ns.seenVersion: a stranger can come to matter, JRN-23), the day turned
-- (a later day), or the character's level did; never per frame.
local cache = {}

function Recap.For(guid)
    local j = Journey.For(guid)
    if not j then return nil end
    local ctx = Recap.Context(guid)
    local key = ("%d:%d:%d:%d:%s"):format(Journey.version, ns.dataVersion, ns.seenVersion or 0,
        ns.DayStart(ctx.now), tostring(ctx.level))
    local hit = cache[guid]
    if hit and hit.key == key and hit.j == j then return hit.recap, hit.ctx end
    local recap = Recap.Build(j, ctx)
    cache[guid] = { key = key, j = j, recap = recap, ctx = ctx }
    return recap, ctx
end

function Recap.SheetFor(guid, mapID)
    local j = Journey.For(guid)
    local _, ctx = Recap.For(guid)
    return Recap.Sheet(j, mapID, ctx or {})
end
