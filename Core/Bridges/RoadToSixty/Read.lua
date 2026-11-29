-- Road to Sixty import: reading RT60's saved journeys
-- (.claude/features/rt60-import.md).
--
-- Plain functions over plain tables, with no game calls, so the tests drive
-- them with an invented fixture. Convert.lua turns what this reads into the
-- diary's own shapes; Run.lua is the only file that touches the client.
--
-- What is read, as RT60 1.20.13 saves it (its layout `version` 4). Our own
-- readers, written from the format, not from RT60's code:
--
--   RoadToSixtyDB.roster[GUID] = { name ("First Last" on Forever), realm,
--     guid, class, level, seen, journey = a copy of that character's
--     RoadToSixtyCharDB as of its last logout on this PC }
--   RoadToSixtyCharDB, the live journey of the character logged in, which
--     is newer than its roster copy.
--
-- A journey holds `events`, arrays { t, kind, c, x, y, ... } with the
-- kind's own fields from index 6 (world yards; -1, 0, 0 when no place was
-- known), `segments` { m (w on foot, t a flight, g a ghost), c, t, x, y,
-- d = "dt,dx,dy;..." (each step a difference from the point before), j (why
-- the path jumped to it) }, `people[GUID]` (tallies by PC), `kills` { d =
-- "dt,xp,n;...", names }, `journeyId` "<GUID>:<start>".
--
-- Never read: RoadToSixtyCache (a render cache), db.friends (other
-- players' journeys), roster entries from the beta (`seen` before Forever's
-- launch, as RT60's own lists leave them out), entries saved before the
-- journey copy (a `path` and no journey), and /rts seed's made-up journeys
-- (`seeded`). Nothing RT60 saved is ever changed: every list handed on is
-- a copy, so its own file stays as it was.

local addonName, ns = ...

local RT60 = ns.RT60 or {}
ns.RT60 = RT60

local Read = {}
RT60.Read = Read

-- Forever's launch: RT60 leaves out roster entries last seen before it, the
-- beta's and stress test's characters whose realms are gone.
Read.FOREVER_LAUNCH = 1793815200

-- An out within this long of an in to the same instance, with no group
-- starting or ending between, is one run (RT60 joins them at login; an
-- older copy may still hold them split).
Read.RUN_GAP = 30 * 60

--------------------------------------------------------------------------
-- Small decoders
--------------------------------------------------------------------------

-- A tally: { [pcID] = n } summed, a plain number from an older layout as it
-- is, nothing as 0.
function Read.Tally(v)
    if type(v) == "number" then return v end
    if type(v) ~= "table" then return 0 end
    local n = 0
    for _, part in pairs(v) do
        if type(part) == "number" then n = n + part end
    end
    return n
end

-- A segment with its points resolved: { m, c, j, points = { { t, x, y } } },
-- absolute times and world yards, the start first. A ghost leaving an
-- instance was saved as "i" up to RT60 1.5.0: that is a death inside ("di").
function Read.Segment(seg)
    if type(seg) ~= "table" or type(seg.t) ~= "number" or type(seg.x) ~= "number"
        or type(seg.y) ~= "number" then
        return nil
    end
    local t, x, y = seg.t, seg.x, seg.y
    local points = { { t, x, y } }
    local d = type(seg.d) == "string" and seg.d or ""
    for dt, dx, dy in d:gmatch("(%-?%d+),(%-?%d+),(%-?%d+)") do
        t, x, y = t + tonumber(dt), x + tonumber(dx), y + tonumber(dy)
        points[#points + 1] = { t, x, y }
    end
    local j = seg.j
    if j == "i" and seg.m == "g" then j = "di" end
    return { m = seg.m, c = seg.c, j = j, points = points }
end

-- The kills, { { t, xp, name } }, oldest first. Each dt counts from the
-- kill before, the first from zero; dt may be negative (RT60's switch to the
-- realm's clock stepped back).
function Read.Kills(kills)
    local list = {}
    if type(kills) ~= "table" or type(kills.d) ~= "string" then return list end
    local names = type(kills.names) == "table" and kills.names or {}
    local t = 0
    for dt, xp, n in kills.d:gmatch("(%-?%d+),(%d+),(%d+);") do
        t = t + tonumber(dt)
        list[#list + 1] = { t = t, xp = tonumber(xp), name = names[tonumber(n)] }
    end
    return list
end

-- "First-Surname" (a group member as RT60 saves them on Forever: the
-- surname sits where the client puts a realm), or "First Last" (the
-- roster's own names), into first and surname. The surname is nil when it
-- is missing or is really the realm (ns.IsRealmName). NormalizeName would
-- drop the hyphened part, so this splits it itself.
function Read.SplitName(s)
    if type(s) ~= "string" or s == "" then return nil end
    local first, rest = s:match("^([^%-]+)%-(.+)$")
    if not first then first, rest = s:match("^(%S+)%s+(.+)$") end
    if not first then return s, nil end
    if ns.IsRealmName and ns.IsRealmName(rest) then rest = nil end
    return first, rest
end

--------------------------------------------------------------------------
-- The roster
--------------------------------------------------------------------------

local function StampGUID(journey)
    local id = type(journey) == "table" and journey.journeyId
    return type(id) == "string" and id:match("^([%w%-]+):%d+$") or nil
end

local function Count(t)
    local n = 0
    if type(t) == "table" then
        for _ in pairs(t) do n = n + 1 end
    end
    return n
end

-- The highest level a journey's events reached.
local function TopLevel(journey)
    local top
    for _, e in ipairs(type(journey.events) == "table" and journey.events or {}) do
        if type(e) == "table" and (e[2] == "lvl" or e[2] == "on") and type(e[6]) == "number" then
            if not top or e[6] > top then top = e[6] end
        end
    end
    return top
end

-- RT60's layout this reader knows (its DATA_VERSION). Older layouts (1 to
-- 3, or none said: up to 1.8.0) are read too: their only differences that
-- matter here are plain-number tallies (Read.Tally) and the PC's clock
-- before `clockFrom` (minutes off at most, not corrected). A newer layout
-- may mean what this reader doesn't know: it is listed with `newer`, and
-- Run.lua refuses it.
Read.LAYOUT = 4

function Read.Newer(journey)
    return type(journey) == "table" and type(journey.version) == "number" and journey.version > Read.LAYOUT
end

local function Importable(journey)
    return type(journey) == "table" and type(journey.events) == "table"
        and type(journey.segments) == "table" and not journey.seeded
end

-- Every journey that can be imported: { guid, name, class, level, events,
-- people, journeyId, current, journey }, the current character first, then
-- the most recently seen. `charDB` (RoadToSixtyCharDB) stands for the
-- current character's roster copy when it is stamped with its GUID (or not
-- stamped yet), being newer.
function Read.Roster(db, charDB, currentGUID)
    local list = {}
    local roster = type(db) == "table" and type(db.roster) == "table" and db.roster or {}
    local liveTaken = false

    for key, entry in pairs(roster) do
        local guid = type(entry) == "table" and (entry.guid or key)
        if type(guid) == "string" and guid:match("^Player%-") and (tonumber(entry.seen) or 0) >= Read.FOREVER_LAUNCH then
            local journey = entry.journey
            local current = guid == currentGUID
            if current and Importable(charDB) then
                local stamp = StampGUID(charDB)
                if stamp == nil or stamp == guid then
                    journey, liveTaken = charDB, true
                end
            end
            if Importable(journey) and (StampGUID(journey) == nil or StampGUID(journey) == guid) then
                list[#list + 1] = {
                    guid = guid, name = type(entry.name) == "string" and entry.name or nil,
                    class = type(entry.class) == "string" and entry.class
                        or type(journey.class) == "string" and journey.class or nil,
                    level = math.max(tonumber(entry.level) or 0, tonumber(TopLevel(journey)) or 0),
                    events = #journey.events, people = Count(journey.people),
                    journeyId = type(journey.journeyId) == "string" and journey.journeyId or (guid .. ":0"),
                    current = current, journey = journey, seen = tonumber(entry.seen),
                    newer = Read.Newer(journey) or nil,
                }
                if list[#list].level == 0 then list[#list].level = nil end
            end
        end
    end

    -- The character logged in without a roster entry yet (its first login
    -- with RT60 on this PC): its live journey alone, its name left to the
    -- caller.
    if not liveTaken and type(currentGUID) == "string" and Importable(charDB)
        and (StampGUID(charDB) == nil or StampGUID(charDB) == currentGUID) and #charDB.events > 0 then
        local present = false
        for _, item in ipairs(list) do
            if item.guid == currentGUID then present = true end
        end
        if not present then
            list[#list + 1] = {
                guid = currentGUID, class = type(charDB.class) == "string" and charDB.class or nil, level = TopLevel(charDB),
                events = #charDB.events, people = Count(charDB.people),
                journeyId = type(charDB.journeyId) == "string" and charDB.journeyId or (currentGUID .. ":0"),
                current = true, journey = charDB, newer = Read.Newer(charDB) or nil,
            }
        end
    end

    table.sort(list, function(a, b)
        if a.current ~= b.current then return a.current end
        return (a.seen or 0) > (b.seen or 0)
    end)
    return list
end

--------------------------------------------------------------------------
-- A journey's events, tidied
--------------------------------------------------------------------------

-- Two rare events in one second for one kill: the same name, class and
-- level, and the NPC id the same or missing from one (RT60 kept both
-- copies up to 1.19.5).
local function SameRare(a, b)
    return a[6] == b[6] and a[7] == b[7] and a[8] == b[8] and (a[9] == nil or b[9] == nil or a[9] == b[9])
end

-- The events of `journey` as a new list, in time order (stable), with RT60's
-- login tidies that change what is imported replayed on the copy, never on
-- RT60's own:
--   - a death logged twice in one second (PLAYER_DEAD twice, up to 1.5.0);
--   - a rare kill twice in one second, once without its NPC id;
--   - a "zone" event for a continent, when `isPlace(mapID)` is given;
--   - a run split in two by a death and a run back in (an out, then an in
--     to the same instance within RUN_GAP, no group begun or ended between,
--     never a battleground's): one run, the first out dropped and the
--     second in dropped, the two summaries' deaths and party joined.
-- Events that are not arrays with a time and a kind are left out. `step`
-- (optional) is called as it goes, for Run.lua to yield there.
function Read.Events(journey, isPlace, step)
    step = step or function() end
    local raw = type(journey) == "table" and type(journey.events) == "table" and journey.events or {}
    local list = {}
    for i = 1, #raw do
        local e = raw[i]
        if type(e) == "table" and type(e[1]) == "number" and type(e[2]) == "string" then
            list[#list + 1] = { e = e, i = i }
        end
        if i % 500 == 0 then step() end
    end
    table.sort(list, function(a, b)
        if a.e[1] ~= b.e[1] then return a.e[1] < b.e[1] end
        return a.i < b.i
    end)

    local kept, lastDeath, rares = {}, nil, {}
    for n, item in ipairs(list) do
        if n % 500 == 0 then step() end
        local e, keep = item.e, true
        local kind = e[2]
        if kind == "die" then
            keep = e[1] ~= lastDeath
            lastDeath = e[1]
        elseif kind == "rare" then
            if rares.t ~= e[1] then rares = { t = e[1] } end
            for _, r in ipairs(rares) do
                if SameRare(r, e) then keep = false break end
            end
            if keep then rares[#rares + 1] = e end
        elseif kind == "zone" and isPlace then
            keep = isPlace(e[6]) and true or false
        end
        if keep then kept[#kept + 1] = e end
    end

    -- Split runs. A summary is copied before it is changed.
    local i = 1
    while i <= #kept do
        local out = kept[i]
        local joined = false
        if out[2] == "out" then
            local k, regrouped = i + 1, false
            while kept[k] and kept[k][2] ~= "in" and kept[k][2] ~= "out" do
                regrouped = regrouped or kept[k][2] == "grp" or kept[k][2] == "grpx"
                k = k + 1
            end
            local back = kept[k]
            local first = type(out[7]) == "table" and out[7] or nil
            if back and back[2] == "in" and not regrouped and back[6] == out[6] and back[1] - out[1] < Read.RUN_GAP
                and back[8] ~= "pvp" and back[8] ~= "arena"
                and not (first and (first.type == "pvp" or first.type == "arena")) then
                local m = k + 1
                while kept[m] and kept[m][2] ~= "out" and kept[m][2] ~= "in" do m = m + 1 end
                local second = kept[m]
                if second and second[2] == "out" and second[6] == out[6] then
                    if first and type(second[7]) == "table" then
                        local s = {}
                        for key, value in pairs(second[7]) do s[key] = value end
                        s.deaths = (s.deaths or 0) + (first.deaths or 0)
                        local seen, party = {}, {}
                        for _, p in ipairs({ first.party or {}, second[7].party or {} }) do
                            for _, guid in ipairs(p) do
                                if not seen[guid] then seen[guid] = true party[#party + 1] = guid end
                            end
                        end
                        s.party = #party > 0 and party or nil
                        local copy = {}
                        for n, v in pairs(second) do copy[n] = v end
                        copy[7] = s
                        kept[m] = copy
                    end
                    table.remove(kept, k)
                    table.remove(kept, i)
                    joined = true
                end
            end
        end
        if not joined then i = i + 1 end
        if i % 500 == 0 then step() end
    end
    return kept
end

-- The segments of `journey`, decoded (Read.Segment), in time order. `step`
-- as Read.Events'.
function Read.Segments(journey, step)
    local list = {}
    local raw = type(journey) == "table" and type(journey.segments) == "table" and journey.segments or {}
    for i = 1, #raw do
        local seg = Read.Segment(raw[i])
        if seg then list[#list + 1] = seg end
        if step and i % 20 == 0 then step() end
    end
    table.sort(list, function(a, b) return a.points[1][1] < b.points[1][1] end)
    return list
end
