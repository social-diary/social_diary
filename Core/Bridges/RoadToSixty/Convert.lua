-- Road to Sixty import: one RT60 journey turned into a bundle in the
-- diary's own shapes (.claude/features/rt60-import.md, "What lands where"
-- and "Interfaces"). ns.Import.Commit (Core/Import/Store.lua) writes the
-- bundle; nothing here writes the diary.
--
-- A plain function over plain tables, as Read.lua's are: the client's map
-- calls come in through `opts` (Run.lua passes the real ones, the tests a
-- stub), and the only addon code it runs is Core/Journey.lua's compactor,
-- on a scratch route of its own, never on a saved one.
--
--   ns.RT60.Convert(journey, opts) -> bundle
--
-- `journey` is a roster journey (Read.Roster's `journey`). `opts`:
--   from, me      the source GUID and the character it fills
--   journeyId     RT60's stamp, the import's key
--   fromName, fromClass, fromLevel, addon   what the run is called by
--   meName, meClass  the filled character's own name and class, when it
--                 is not the journey's (its line in each visit)
--   cutoff        nil, or a time: nothing at or after it comes in (the
--                 same character, whose diary began then: what is later the
--                 diary recorded itself)
--   groupsBefore  nil, or a time: groups (sessions, their sightings) and
--                 visits only before it (another character's journey,
--                 whose own diary began then: what is later the diary
--                 already holds as that character's)
--   target        the target's own route (db.journey[me]) or nil: route
--                 items (segments, levels, sittings, deaths, duels, skill
--                 caps) come in only where it has nothing of its own at
--                 those times, and a level it has stays its own
--   toMap(c, x, y) -> zone mapID, x, y (0..1), or nil: a world position in
--                 yards (RT60's) on the zone's map
--   mapName(mapID) -> the zone's name, for the sessions' zones (optional)
--   isPlace(mapID) -> whether a map is a place, not a continent (optional;
--                 RT60's tidy of its zone events)
--   isCity(mapID) -> whether the route treats it as a city (optional)
--   skillLine(name) -> a profession's skill line id (optional)
--   findByName(first, surname) -> a GUID, when the diary knows one only
--                 (optional: a duel's opponent not among RT60's people)
--   isOwn(guid) -> true for the user's own characters (optional): never
--                 given sightings
--   dungeons      ns.Dungeons, or a table with its Boss, WingOf, BossTotal
--                 and IsTrash (optional): the visits' bosses and totals
--   chains        the chains chosen, as the finales list's `import` hands
--                 them (optional): the chains' finales and starts on the
--                 route
--   findCreature(name) -> npcID, display: the target character's own
--                 record of a creature by its exact name (optional:
--                 CreatureNames.Find), for the deaths' killers
--   item(itemString) -> { link, quality, ilvl, equipLoc, classID,
--                 subclassID } or nil when the client could not say
--                 (optional; Run.lua loads them first)
--   upgrades      the upgrades list's `import` (Journey.RegisterList): a
--                 table with Key, Kind, Counts and T.worn (optional): the
--                 route's upgrades
--   step()        called often; Run.lua yields there (optional)
--   progress(fraction, stage)  stage "convert" (optional)
--
-- What becomes what:
--   people[g]        a record (fill-only, Store's) and RT60's own numbers
--   grp ... grpx     sessions, every member a participant (signed 29 Nov):
--                    a group is cut where the player was away longer than
--                    the session gap, as a live session closes (SES-2)
--   in / out         instance visits (dungeons and raids; never a
--                    battleground)
--   segments, in/out, die, lvl, qa, qd, on/off
--                    the route, replayed through Journey's compactor at its
--                    own tick, so it is cut into stops, roads, flights and
--                    dungeons by the same rules as one recorded live
--   on / off         sittings
--   die              the route's deaths (a player's kill keeps no killer)
--   duel             duel series, when the name is one person's
--   rare             participants' rares, inside an imported session
--   (sessions)       sightings of every member, as live capture would
--                    have made them while grouped (bundle.sightings)
--   prof / skill     a profession reaching its training's cap
--   kills            the visits' bosses (an XP kill whose name is one of
--                    the dungeon's bosses, inside the run), and the roads'
--                    combat time, estimated (KILL_SECONDS)
--   loot             the player's own items in a visit
--   qa / qd          the chains' starts and finales (QuestFinales)
--   eq               upgrades: an item that arrived (RT60's source), green
--                    or better, worn two minutes of play, measured against
--                    the last of its kind worn in that slot
-- Skipped: loot outside a visit, quests (beyond the route's counts and the
-- chains), crafts, recipes, reputations, guilds, mounts, battleground
-- matches, what the upgrades' capture keeps beside them (lastWorn, fitting).

local addonName, ns = ...

local RT60 = ns.RT60 or {}
ns.RT60 = RT60
local Read = RT60.Read

local SEX = { Male = 2, Female = 3 }
local SESSION_GAP = 20 * 60     -- Core/Sessions.lua's GAP (SES-2)
local SITTING_GAP = 60 * 60     -- Core/Sittings.lua's GAP
local SERIES_GAP = 15 * 60      -- Features/Duels/Kind.lua's SERIES_GAP
local MAX_ZONES, MAX_RARES, MAX_DEATHS = 40, 100, 100
-- Sightings as live capture makes them (Capture/Sightings.lua's
-- THROTTLE_SECONDS; Core/Sightings.lua's BUCKET_SECONDS and ENCOUNTER_GAP).
local SIGHT_EVERY, SIGHT_BUCKET, SIGHT_GAP = 60, 60 * 60, 5 * 60
-- A visit's caps, as Core/Instances.lua's MAX_LOOT and MAX_PULLS.
local MAX_LOOT, MAX_PULLS = 40, 60
-- Combat on the imported roads, estimated (the user chose an estimate over
-- none, 29 Nov 2026). RT60 keeps no fights, only kills that gave XP, so
-- each kill counts KILL_SECONDS of fighting, never more than the time since
-- the kill before it (a pack pulled together is one fight, not three). 20
-- seconds: a solo kill of a mob at the player's level in the classic game
-- takes about 15 to 25 seconds from pull to death, and the live route
-- counts combat as InCombatLockdown's stretches (Journey.FightStart/End),
-- which are that fight and no more. One kill, then, makes a place busy
-- (Journey.T.busyCombat, 15 s), as one live fight does. Kills that gave no
-- XP (gray mobs) and fights that ended in a death are not in RT60's list,
-- so the estimate is low rather than high.
local KILL_SECONDS = 20
-- How an RT60 eq source's `how` reads as an upgrade's `from`
-- (Features/Upgrades/Kind.lua): a roll won is loot, as live counts it.
local FROM = { drop = "loot", roll = "loot", quest = "quest", vendor = "vendor", trade = "trade",
    mail = "mail", ah = "auction", craft = "craft" }
-- A login seconds after an off (a /reload) is one moment, not a new start:
-- what RT60 wrote as the old session closed can land a second after "off".
local SLACK = 2
local DUEL_RESULT = { won = "won", lost = "lost", fled = "fled", theyFled = "they_fled" }
local DUEL_COUNT = { won = "won", lost = "lost", fled = "fled", they_fled = "theyFled" }

local function Nop() end

local function Round3(v)
    v = math.max(0, math.min(1, v))
    return math.floor(v * 1000 + 0.5) / 1000
end

--------------------------------------------------------------------------
-- Intervals
--------------------------------------------------------------------------

-- `list` sorted and merged: { { from, to } } with nothing overlapping.
local function Merge(list)
    table.sort(list, function(a, b) return a[1] < b[1] end)
    local out = {}
    for _, s in ipairs(list) do
        local last = out[#out]
        if last and s[1] <= last[2] then
            if s[2] > last[2] then last[2] = s[2] end
        else
            out[#out + 1] = { s[1], s[2] }
        end
    end
    return out
end

-- Whether [a, b] meets any of `merged`.
local function Overlaps(merged, a, b)
    local lo, hi = 1, #merged
    while lo <= hi do
        local mid = math.floor((lo + hi) / 2)
        local s = merged[mid]
        if s[2] < a then
            lo = mid + 1
        elseif s[1] > b then
            hi = mid - 1
        else
            return true
        end
    end
    return false
end

-- The item of `list` holding `t`: the list sorted by `fromKey`, its items
-- not overlapping (instance stretches, sessions), so the last one that
-- began at or before `t` is the only one that can.
local function Holding(list, t, fromKey, toKey)
    local lo, hi, found = 1, #list, nil
    while lo <= hi do
        local mid = math.floor((lo + hi) / 2)
        if list[mid][fromKey] <= t then found, lo = mid, mid + 1 else hi = mid - 1 end
    end
    local item = found and list[found]
    if item and t <= item[toKey] then return item end
    return nil
end

-- The first index of `times` (sorted) at or after `t`.
local function FirstAt(times, t)
    local lo, hi = 1, #times
    while lo <= hi do
        local mid = math.floor((lo + hi) / 2)
        if times[mid] < t then lo = mid + 1 else hi = mid - 1 end
    end
    return lo
end

-- What the target's own route covers: its sittings and its segments.
local function Coverage(target, step)
    if type(target) ~= "table" then return nil end
    local list = {}
    for i, line in ipairs(type(target.sittings) == "table" and target.sittings or {}) do
        local from, to = tostring(line):match("^(%d+);(%d+)$")
        if from then list[#list + 1] = { tonumber(from), tonumber(to) } end
        if i % 200 == 0 then step() end
    end
    if ns.Journey and ns.Journey.Segments then
        step()
        for i, seg in ipairs(ns.Journey.Segments(target)) do
            if seg.from then list[#list + 1] = { seg.from, math.max(seg.to or seg.from, seg.from) } end
            if i % 200 == 0 then step() end
        end
    end
    step()
    return Merge(list)
end

--------------------------------------------------------------------------
-- Time at the game
--------------------------------------------------------------------------

-- The stretches the character was logged in: { { from, to } }, from each
-- "on" to its "off". A login with no "off" before it (a crash, a lost
-- connection) ended at the last thing written before it. Anything written
-- outside a stretch (a journey from before RT60 logged sessions) opens one.
local function Online(events, segments, step)
    local items = {}
    for _, e in ipairs(events) do items[#items + 1] = { e[1], e[2] } end
    step()
    for _, seg in ipairs(segments) do
        items[#items + 1] = { seg.points[1][1], "seg" }
        items[#items + 1] = { seg.points[#seg.points][1], "seg" }
    end
    step()
    table.sort(items, function(a, b) return a[1] < b[1] end)
    step()

    local list, open, lastAct, closedAt = {}, nil, nil, nil
    for n, item in ipairs(items) do
        if n % 500 == 0 then step() end
        local t, kind = item[1], item[2]
        if kind == "on" then
            if open then
                open[2] = math.max(open[1], lastAct or open[1])
                list[#list + 1] = open
            end
            open, lastAct = { t, t }, t
        elseif kind == "off" then
            if open then
                open[2] = math.max(open[1], t)
                list[#list + 1] = open
                open = nil
            end
            closedAt = t
        else
            if not open and not (closedAt and t - closedAt <= SLACK) then open = { t, t } end
            if open then lastAct = t end
        end
    end
    if open then
        open[2] = math.max(open[1], lastAct or open[1])
        list[#list + 1] = open
    end
    return Merge(list)
end

-- `list`'s stretches before `cutoff`.
local function Clip(list, cutoff)
    if not cutoff then return list end
    local out = {}
    for _, s in ipairs(list) do
        if s[1] < cutoff then out[#out + 1] = { s[1], math.min(s[2], cutoff - 1) } end
    end
    return out
end

-- A timeline of values by time: At(t) is the last value set at or before t.
local function Timeline()
    local times, values = {}, {}
    local tl = {}
    function tl.Set(t, v)
        times[#times + 1], values[#values + 1] = t, v
    end
    function tl.At(t)
        local lo, hi, found = 1, #times, nil
        while lo <= hi do
            local mid = math.floor((lo + hi) / 2)
            if times[mid] <= t then found, lo = mid, mid + 1 else hi = mid - 1 end
        end
        return found and values[found] or nil
    end
    function tl.Each(a, b, fn)
        for i = 1, #times do
            if times[i] > b then break end
            if times[i] >= a then fn(times[i], values[i]) end
        end
    end
    return tl
end

--------------------------------------------------------------------------
-- Groups into sessions
--------------------------------------------------------------------------

-- Every home group RT60 logged: { from, to, members = { [guid] = {
-- spans = { { from, to } }, levelStart, levelEnd, info } } }. A member is
-- RT60's { guid, name, race, sex, class, level, guild, subgroup }.
local function Groups(events, journey, lastTime)
    local groups, cur = {}, nil

    local function Join(m, t)
        if type(m) ~= "table" or type(m[1]) ~= "string" then return end
        local rec = cur.members[m[1]]
        if not rec then
            rec = { spans = {}, levelStart = m[6], info = m }
            cur.members[m[1]] = rec
        end
        local last = rec.spans[#rec.spans]
        if not (last and last[2] == nil) then rec.spans[#rec.spans + 1] = { t, nil } end
        if type(m[6]) == "number" then rec.levelEnd = m[6] end
    end

    local function Leave(guid, t, level)
        local rec = cur and cur.members[guid]
        if not rec then return end
        local last = rec.spans[#rec.spans]
        if last and last[2] == nil then last[2] = t end
        if type(level) == "number" then rec.levelEnd = level end
    end

    local function Close(t, levels)
        for guid, rec in pairs(cur.members) do
            local last = rec.spans[#rec.spans]
            if last and last[2] == nil then last[2] = math.max(last[1], t) end
            if type(levels) == "table" and type(levels[guid]) == "number" then rec.levelEnd = levels[guid] end
        end
        cur.to = math.max(cur.from, t)
        groups[#groups + 1] = cur
        cur = nil
    end

    for _, e in ipairs(events) do
        local kind, t = e[2], e[1]
        if kind == "grp" then
            if cur then Close(t) end
            cur = { from = t, members = {} }
            for _, m in ipairs(type(e[7]) == "table" and e[7] or {}) do Join(m, t) end
        elseif kind == "grpa" then
            cur = cur or { from = t, members = {} }
            Join(e[6], t)
        elseif kind == "grpl" then
            Leave(e[6], t, e[7])
        elseif kind == "grpx" then
            if cur then Close(t, type(e[6]) == "table" and e[6].levels) end
        end
    end
    -- Still grouped at the last logout: it lasted until last seen.
    if cur then
        local g = type(journey.group) == "table" and journey.group
        Close(g and type(g.seen) == "number" and g.seen or lastTime)
    end
    return groups
end

-- The parts of [a, b] the character was online, as { { from, to } }.
local function OnlineParts(online, a, b)
    local parts = {}
    for _, s in ipairs(online) do
        if s[1] > b then break end
        local from, to = math.max(a, s[1]), math.min(b, s[2])
        if to >= from then parts[#parts + 1] = { from, to } end
    end
    return parts
end

-- How long [a, b] overlaps `parts`, and the first and last moment of it.
local function Overlap(parts, a, b)
    local seconds, first, last = 0, nil, nil
    for _, p in ipairs(parts) do
        local from, to = math.max(a, p[1]), math.min(b, p[2])
        if to >= from then
            seconds = seconds + (to - from)
            first = first or from
            last = to
        end
    end
    return seconds, first, last
end

--------------------------------------------------------------------------
-- The bundle
--------------------------------------------------------------------------

function RT60.Convert(journey, opts)
    opts = opts or {}
    local step = opts.step or Nop
    local progress = opts.progress or Nop
    local me, from, cutoff = opts.me, opts.from, opts.cutoff
    local toMap = opts.toMap or function() return nil end

    local events = Read.Events(journey, opts.isPlace, step)
    step()
    local segments = Read.Segments(journey, step)
    step()
    -- The kills that gave XP, in time order (a dt may step back).
    local kills = Read.Kills(journey.kills)
    table.sort(kills, function(a, b) return a.t < b.t end)
    local killTimes = {}
    for i, k in ipairs(kills) do killTimes[i] = k.t end
    step()

    local lastTime = 0
    for _, e in ipairs(events) do if e[1] > lastTime then lastTime = e[1] end end
    for _, seg in ipairs(segments) do
        local t = seg.points[#seg.points][1]
        if t > lastTime then lastTime = t end
    end

    local online = Clip(Online(events, segments, step), cutoff)
    local groupsBefore = opts.groupsBefore
    local groupOnline = Clip(online, groupsBefore)
    local covered = Coverage(opts.target, step)
    local function Free(a, b)
        return not covered or not Overlaps(covered, a, b or a)
    end
    local function Before(t)
        return not cutoff or t < cutoff
    end

    -- The character's level and zone over time.
    local levels, zones = Timeline(), Timeline()
    for _, e in ipairs(events) do
        if (e[2] == "on" or e[2] == "lvl") and type(e[6]) == "number" then levels.Set(e[1], e[6])
        elseif e[2] == "zone" and type(e[6]) == "number" then zones.Set(e[1], e[6]) end
    end

    -- Every event's time, for a binary search into them.
    local eventTimes = {}
    for i, e in ipairs(events) do eventTimes[i] = e[1] end
    -- The player's deaths, and their times, for the visits.
    local dies, dieTimes = {}, {}
    for _, e in ipairs(events) do
        if e[2] == "die" then
            dies[#dies + 1] = e
            dieTimes[#dieTimes + 1] = e[1]
        end
    end

    -- Instance stretches: visits (party, raid) and battlegrounds.
    local spans = {}
    do
        local open
        local function Shut(t, summary)
            open.to, open.summary = math.max(open.from, t), summary
            spans[#spans + 1] = open
            open = nil
        end
        for _, e in ipairs(events) do
            if e[2] == "in" then
                if open then Shut(e[1]) end
                open = { from = e[1], instanceID = e[6], name = e[7], instanceType = e[8] }
            elseif e[2] == "out" and open and (open.instanceID == e[6] or e[6] == nil) then
                Shut(e[1], type(e[7]) == "table" and e[7] or nil)
            end
        end
        if open then Shut(lastTime) end
    end
    -- (in time order, none overlapping: an "in" shuts the one before)
    local function InstanceAt(t)
        return Holding(spans, t, "from", "to")
    end
    local function IsMatch(s)
        return s and (s.instanceType == "pvp" or s.instanceType == "arena") or false
    end

    local function Where(e)
        if e[3] == -1 or type(e[3]) ~= "number" or InstanceAt(e[1]) then return {} end
        local mapID, x, y = toMap(e[3], e[4], e[5])
        if not mapID then return {} end
        return { mapID = mapID, x = Round3(x), y = Round3(y) }
    end

    local bundle = {
        source = "rt60", journeyId = opts.journeyId, from = from, me = me,
        fromName = opts.fromName, fromClass = opts.fromClass, fromLevel = opts.fromLevel,
        addon = opts.addon or journey.addon, cutoff = cutoff,
        people = {}, sessions = {}, visits = {},
        route = { segments = {}, levels = {}, sittings = {}, deaths = {}, duels = {}, skillCaps = {} },
    }
    local through = 0
    local function Through(t) if t and t > through then through = t end end

    ----------------------------------------------------------------------
    -- People
    ----------------------------------------------------------------------
    progress(0.05, "convert")
    local named = {}    -- lower-case first name, and "first surname" -> { guid, ... }
    local function Name(key, guid)
        local list = named[key] or {}
        named[key] = list
        list[#list + 1] = guid
    end
    for guid, p in pairs(type(journey.people) == "table" and journey.people or {}) do
        if type(guid) == "string" and type(p) == "table" and guid ~= me and guid ~= from
            and not (cutoff and type(p.first) == "number" and p.first >= cutoff) then
            local first, surname = Read.SplitName(p.name)
            local last = p.last
            if cutoff and type(last) == "number" and last >= cutoff then last = cutoff - 1 end
            local record = {
                names = first and { { first = first, surname = surname, firstSeen = p.first, lastSeen = last } } or {},
                class = p.class, race = p.race, sex = SEX[p.sex], level = p.level, guild = p.guild,
                firstSeen = p.first, lastSeen = last,
            }
            local summary = { first = p.first, last = p.last, name = p.name }
            for _, key in ipairs({ "groups", "seconds", "raids", "raidSeconds", "dungeons", "raidRuns" }) do
                summary[key] = Read.Tally(p[key])
            end
            bundle.people[guid] = { record = record, summary = summary }
            if first then
                Name(first:lower(), guid)
                if surname then Name((first .. " " .. surname):lower(), guid) end
            end
        end
        step()
    end

    -- Someone in a group RT60 has no person for (it always keeps one, but a
    -- copy can be odd): their record from the member as logged.
    local function Person(guid, m, a, b)
        if bundle.people[guid] or guid == me or guid == from then return end
        local first, surname = Read.SplitName(type(m) == "table" and m[2] or nil)
        bundle.people[guid] = {
            record = {
                names = first and { { first = first, surname = surname, firstSeen = a, lastSeen = b } } or {},
                class = m and m[5], race = m and m[3], sex = m and SEX[m[4]], level = m and m[6],
                guild = m and m[7], firstSeen = a, lastSeen = b,
            },
            summary = { first = a, last = b, name = m and m[2], groups = 0, seconds = 0, raids = 0,
                raidSeconds = 0, dungeons = 0, raidRuns = 0 },
        }
    end

    local function PersonName(guid, m)
        local p = bundle.people[guid]
        local latest = p and p.record.names[1]
        if latest then return latest.first, latest.surname end
        return Read.SplitName(type(m) == "table" and m[2] or nil)
    end

    ----------------------------------------------------------------------
    -- Deaths: what killed the player, as the diary keeps a killer
    ----------------------------------------------------------------------
    -- A creature by its exact name, as the target character's own records
    -- know it (CreatureNames.Find): its npcID, and a display where one was
    -- read. Asked once a name.
    local creatures = {}
    local function Creature(name)
        if not opts.findCreature then return nil end
        local known = creatures[name]
        if known == nil then
            local npcID, display = opts.findCreature(name)
            known = type(npcID) == "number" and { npcID, type(display) == "number" and display or nil } or false
            creatures[name] = known
        end
        if known then return known[1], known[2] end
        return nil
    end

    local function Killer(e)
        local killer, how, spell = e[6], e[7], e[8]
        if type(killer) ~= "string" or killer == "" then return nil end
        if how == "e" then return { environment = killer, source = "recap" } end
        if how == "p" or how == "pet" then return nil end
        local rec = { name = killer, spell = type(spell) == "string" and spell or nil, source = "recap" }
        rec.npcID, rec.display = Creature(killer)
        return rec
    end

    ----------------------------------------------------------------------
    -- Sessions
    ----------------------------------------------------------------------
    progress(0.1, "convert")
    local groups = Groups(events, journey, lastTime)
    -- Who was with the player when, for the sightings: { [guid] = { spans
    -- = { { from, to } } (online and grouped), levelStart, levelEnd } }.
    -- Never the player's own characters.
    local present = {}
    local isOwn = opts.isOwn
    local function IsOwn(guid)
        return guid == me or guid == from or (isOwn ~= nil and isOwn(guid) == true)
    end
    -- The character the visits are written for: the journey's own, or,
    -- filling another character, that one's (opts.meName, opts.meClass), so
    -- its runs list it. Its level is the imported route's, which is now its.
    local myFirst, mySurname, myClass
    if me ~= nil and me ~= from then
        myFirst, mySurname = Read.SplitName(opts.meName)
        myClass = opts.meClass
    else
        myFirst, mySurname = Read.SplitName(opts.fromName)
        myClass = opts.fromClass
    end

    for _, g in ipairs(groups) do
        -- The group's online parts, cut where the player was away longer
        -- than the session gap.
        local parts = OnlineParts(groupOnline, g.from, g.to)
        local pieces, piece = {}, nil
        for _, p in ipairs(parts) do
            if piece and p[1] - piece.to <= SESSION_GAP then
                piece.parts[#piece.parts + 1] = p
                piece.to = p[2]
            else
                piece = { from = p[1], to = p[2], parts = { p } }
                pieces[#pieces + 1] = piece
            end
        end

        for _, pc in ipairs(pieces) do
            local participants, any = {}, false
            for guid, rec in pairs(g.members) do
                if guid ~= me and guid ~= from then
                    local seconds, since, last = 0, nil, nil
                    for _, span in ipairs(rec.spans) do
                        local s, a, b = Overlap(pc.parts, span[1], span[2] or g.to)
                        seconds = seconds + s
                        if a and (not since or a < since) then since = a end
                        if b and (not last or b > last) then last = b end
                    end
                    if since then
                        participants[guid] = { since = since, last = last, seconds = seconds,
                            levelStart = rec.levelStart, levelEnd = rec.levelEnd or rec.levelStart }
                        Person(guid, rec.info, since, last)
                        any = true
                        if not IsOwn(guid) then
                            local p = present[guid]
                            if not p then
                                p = { spans = {}, levelStart = rec.levelStart }
                                present[guid] = p
                            end
                            p.levelEnd = rec.levelEnd or rec.levelStart or p.levelEnd
                            for _, span in ipairs(rec.spans) do
                                local to = span[2] or g.to
                                for _, part in ipairs(pc.parts) do
                                    local a, b = math.max(span[1], part[1]), math.min(to, part[2])
                                    if b >= a then p.spans[#p.spans + 1] = { a, b } end
                                end
                            end
                        end
                    end
                end
            end
            if any then
                local session = {
                    me = me, startedAt = pc.from, endedAt = pc.to, source = "group",
                    participants = participants, others = 0, zones = {}, deaths = {},
                    myLevelStart = levels.At(pc.from), myLevelEnd = levels.At(pc.to),
                }
                -- Its zones: where it began, then each one entered in it, a
                -- dungeon's by its name.
                local seenZone = {}
                local function AddZone(name)
                    if type(name) == "string" and name ~= "" and not seenZone[name] and #session.zones < MAX_ZONES then
                        seenZone[name] = true
                        session.zones[#session.zones + 1] = name
                    end
                end
                local mapName = opts.mapName
                if mapName then
                    local at = zones.At(pc.from)
                    if at then AddZone(mapName(at)) end
                    zones.Each(pc.from, pc.to, function(_, mapID) AddZone(mapName(mapID)) end)
                end
                for _, s in ipairs(spans) do
                    if not IsMatch(s) and s.from <= pc.to and s.to >= pc.from then AddZone(s.name) end
                end
                session.myLevelStart = session.myLevelStart or session.myLevelEnd
                bundle.sessions[#bundle.sessions + 1] = session
                Through(pc.to)
            end
            step()
        end
    end

    -- The player's deaths and the rares killed, into the sessions they fell in.
    -- (a copy in time order: the sessions' own order is what sessionRefs
    -- count by; none overlap, a group ending before the next begins)
    local byStart = {}
    for i, session in ipairs(bundle.sessions) do byStart[i] = session end
    table.sort(byStart, function(a, b) return a.startedAt < b.startedAt end)
    local function SessionAt(t)
        return Holding(byStart, t, "startedAt", "endedAt")
    end
    for _, e in ipairs(events) do
        if e[2] == "die" and Before(e[1]) and not IsMatch(InstanceAt(e[1])) then
            local session = SessionAt(e[1])
            if session and me then
                session.deaths[me] = (session.deaths[me] or 0) + 1
                session.deathLog = session.deathLog or {}
                if #session.deathLog < MAX_DEATHS then
                    local inside = InstanceAt(e[1])
                    local zone = inside and inside.name
                    if not zone and opts.mapName then
                        local at = zones.At(e[1])
                        zone = at and opts.mapName(at)
                    end
                    session.deathLog[#session.deathLog + 1] = { guid = me, time = e[1], zone = zone, killer = Killer(e) }
                end
            end
        elseif e[2] == "rare" and Before(e[1]) then
            local session = SessionAt(e[1])
            if session then
                for _, p in pairs(session.participants) do
                    if p.since <= e[1] and e[1] <= p.last + SESSION_GAP then
                        p.rares = p.rares or {}
                        if #p.rares < MAX_RARES then
                            p.rares[#p.rares + 1] = { name = e[6], npcID = e[9], kind = e[7], time = e[1] }
                        end
                    end
                end
            end
        end
    end

    ----------------------------------------------------------------------
    -- Visits
    ----------------------------------------------------------------------
    progress(0.15, "convert")
    -- Who was in the group at `t`: { [guid] = member record }.
    local function GroupAt(t)
        for _, g in ipairs(groups) do
            if g.from <= t and t <= g.to then
                local list = {}
                for guid, rec in pairs(g.members) do
                    for _, span in ipairs(rec.spans) do
                        if span[1] <= t and t <= (span[2] or g.to) then list[guid] = rec break end
                    end
                end
                return list, g
            end
        end
        return {}, nil
    end

    for _, s in ipairs(spans) do
        if not IsMatch(s) and type(s.instanceID) == "number" and Before(s.to)
            and not (groupsBefore and s.to >= groupsBefore) then
            local present, g = GroupAt(s.from)
            local visit = {
                me = me, instanceID = s.instanceID, name = s.name, instanceType = s.instanceType,
                startedAt = s.from, endedAt = s.to, members = {}, bossesKilled = {}, deaths = 0, wipes = 0,
                spans = { { from = s.from, to = s.to } }, pulls = {}, deathLog = {}, loot = {},
                sessionIds = {}, sessionRefs = {},
            }
            visit.members[1] = { guid = me, first = myFirst, surname = mySurname, class = myClass,
                level = levels.At(s.from), joined = s.from }
            local listed = {}
            local party = s.summary and type(s.summary.party) == "table" and s.summary.party or nil
            local guids = {}
            if party then
                for _, guid in ipairs(party) do guids[#guids + 1] = guid end
            else
                for guid in pairs(present) do guids[#guids + 1] = guid end
                table.sort(guids)
            end
            for _, guid in ipairs(guids) do
                if type(guid) == "string" and guid ~= me and guid ~= from and not listed[guid] then
                    listed[guid] = true
                    local rec = g and g.members[guid]
                    local info = rec and rec.info
                    Person(guid, info, s.from, s.to)
                    local first, surname = PersonName(guid, info)
                    local p = bundle.people[guid]
                    visit.members[#visit.members + 1] = {
                        guid = guid, first = first, surname = surname,
                        class = p and p.record.class or info and info[5],
                        level = rec and (rec.levelEnd or rec.levelStart) or p and p.record.level,
                        joined = s.from,
                    }
                end
            end
            -- Its bosses: an XP kill inside it under one of the dungeon's
            -- boss names (never its trash), as a pull that ended in a kill
            -- (Instances.PullEnd's shape; started when it ended, as a live
            -- kill whose pull was missed is: RT60 saw the death only). The name kept is the client's, as live keeps it.
            local D = opts.dungeons
            if D and D.Boss then
                for k = FirstAt(killTimes, s.from), #kills do
                    local kill = kills[k]
                    if kill.t > s.to then break end
                    local b = type(kill.name) == "string" and D.Boss(s.instanceID, kill.name) or nil
                    if b and not (D.IsTrash and D.IsTrash(b)) and #visit.pulls < MAX_PULLS then
                        local known = false
                        for _, n in ipairs(visit.bossesKilled) do
                            if n == kill.name then known = true end
                        end
                        if not known then
                            visit.pulls[#visit.pulls + 1] = { id = b.id, name = kill.name, start = kill.t, stop = kill.t,
                                killed = true }
                            visit.bossesKilled[#visit.bossesKilled + 1] = kill.name
                            if #visit.bossesKilled == 1 and D.WingOf then
                                visit.wing = D.WingOf(s.instanceID, b.name or kill.name)
                            end
                        end
                    end
                end
            end
            if D and D.BossTotal then visit.bossTotal = D.BossTotal(s.instanceID, nil, visit.wing) end
            -- The player's own loot inside it (RT60 kept green and up).
            for k = FirstAt(eventTimes, s.from), #events do
                local e = events[k]
                if e[1] > s.to or #visit.loot >= MAX_LOOT then break end
                if e[2] == "loot" and type(e[6]) == "string" then
                    visit.loot[#visit.loot + 1] = { guid = me, item = e[6],
                        itemID = tonumber(e[6]:match("item:(%d+)")), time = e[1] }
                end
            end
            for k = FirstAt(dieTimes, s.from), #dieTimes do
                local e = dies[k]
                if e[1] > s.to then break end
                visit.deaths = visit.deaths + 1
                if #visit.deathLog < 60 then
                    visit.deathLog[#visit.deathLog + 1] = { guid = me, time = e[1], killer = Killer(e) }
                end
            end
            for i, session in ipairs(bundle.sessions) do
                if session.startedAt <= s.to and session.endedAt >= s.from then
                    visit.sessionRefs[#visit.sessionRefs + 1] = i
                end
            end
            bundle.visits[#bundle.visits + 1] = visit
            Through(s.to)
        end
        step()
    end

    ----------------------------------------------------------------------
    -- The route, replayed through the compactor
    ----------------------------------------------------------------------
    local Journey = ns.Journey
    local TICK = Journey.T.tick
    local j = { levels = {}, segments = {}, marks = {} }
    local route = bundle.route

    local total = 0
    for _, s in ipairs(online) do total = total + (s[2] - s[1]) end
    local done = 0

    local ei, si, ki = 1, 1, 1
    local lastKill
    local dungeon, match, dead, deadAt, hold = nil, false, false, nil, nil
    local level = levels.At(online[1] and online[1][1] or 0)
    if not level then
        for _, e in ipairs(events) do
            if e[2] == "lvl" and type(e[6]) == "number" then level = e[6] - 1 break end
        end
    end

    local function Handle(e)
        local kind = e[2]
        if kind == "in" then
            hold = nil
            if e[8] == "party" or e[8] == "raid" then
                dungeon = { instanceID = e[6], name = e[7], instanceType = e[8] }
                dead = false
            elseif e[8] == "pvp" or e[8] == "arena" then
                match = true
            end
        elseif kind == "out" then
            if dungeon and (e[6] == nil or e[6] == dungeon.instanceID) then
                dungeon = nil
                Journey.LeaveDungeon(j)
            end
            match = false
        elseif kind == "die" then
            hold = nil
            if not match then
                Journey.Act(j, "deaths", 1)
                dead, deadAt = true, e[1]
            end
        elseif kind == "lvl" and type(e[6]) == "number" then
            level = e[6]
            Journey.Level(j, e[6], e[1], (dungeon or match) and {} or Where(e))
        elseif kind == "on" then
            hold = nil
            if type(e[6]) == "number" then level = e[6] end
        elseif kind == "qa" then
            Journey.Act(j, "questsIn", 1)
        elseif kind == "qd" then
            Journey.Act(j, "questsOut", 1)
        end
    end

    -- The sample at `t` on segment `seg` (on foot), between its points.
    local function Sample(seg, t)
        local pts = seg.points
        local k = seg.k or 1
        while pts[k + 1] and pts[k + 1][1] <= t do k = k + 1 end
        seg.k = k
        local a, b = pts[k], pts[k + 1]
        local wx, wy = a[2], a[3]
        if b and b[1] > a[1] and t > a[1] then
            local f = (t - a[1]) / (b[1] - a[1])
            wx, wy = a[2] + (b[2] - a[2]) * f, a[3] + (b[3] - a[3]) * f
        end
        return seg.c, wx, wy
    end

    -- When the player on segment `seg` moved again after dying: its first
    -- point after the death (a corpse stays put; one released becomes a
    -- ghost, a segment of its own). Never on a segment that began after it.
    local function AliveAt(seg)
        if seg.points[1][1] >= (deadAt or 0) then return seg.points[1][1] end
        if seg.deadAt ~= deadAt then
            seg.deadAt, seg.aliveAt = deadAt, math.huge
            for _, p in ipairs(seg.points) do
                if p[1] > deadAt then seg.aliveAt = p[1] break end
            end
        end
        return seg.aliveAt
    end

    local function Feed(t, c, wx, wy)
        local mapID, mx, my = toMap(c, wx, wy)
        if not mapID or type(mx) ~= "number" or type(my) ~= "number" then
            Journey.Settle(j)
            return
        end
        mx, my = math.max(0, math.min(1, mx)), math.max(0, math.min(1, my))
        local s = { t = t, wx = wx, wy = wy, inst = c, mapID = mapID, x = Round3(mx), y = Round3(my),
            fx = mx, fy = my, level = level, city = opts.isCity and opts.isCity(mapID) or false, resting = false }
        if Journey.OnTaxi(j) then Journey.Land(j, s, t) end
        if not j.startedAt then
            j.startedAt, j.startLevel, j.startMapID = t, level, mapID
        end
        Journey.Feed(j, s)
    end

    for _, stretch in ipairs(online) do
        local t = stretch[1]
        while t <= stretch[2] do
            while events[ei] and events[ei][1] <= t do
                Handle(events[ei])
                ei = ei + 1
            end
            -- The kills since the last tick, as fighting (KILL_SECONDS);
            -- one made while logged out (a stretch's start passing them)
            -- is none of the road's.
            while kills[ki] and kills[ki].t <= t do
                local kt = kills[ki].t
                if kt >= stretch[1] and not match then
                    local seconds = KILL_SECONDS
                    if lastKill and kt - lastKill < seconds then seconds = kt - lastKill end
                    if seconds > 0 then Journey.Act(j, "combat", seconds) end
                end
                lastKill = kt
                ki = ki + 1
            end
            Journey.Tick(j, t)

            -- The segment covering `t`, passing those ended before it.
            while segments[si] and segments[si].points[#segments[si].points][1] < t do
                local seg = segments[si]
                local last = seg.points[#seg.points]
                hold = seg.m == "w" and { c = seg.c, x = last[2], y = last[3] } or nil
                si = si + 1
            end
            local seg = segments[si]
            if seg and seg.points[1][1] > t then seg = nil end
            if seg then hold = nil end

            if match then
                Journey.Stop(j)
            elseif dungeon and not (seg and seg.m == "w") then
                if seg and seg.m == "g" then
                    Journey.Outside(j, true)
                else
                    Journey.InDungeon(j, dungeon, t)
                end
            elseif seg and seg.m == "t" then
                Journey.TakeOff(j, t)
            elseif seg and seg.m == "w" and not (dead and t < AliveAt(seg)) then
                -- Out of the dungeon on foot (a repair, a summons): the
                -- dungeon's segment ends, the run does not, and the next
                -- tick inside opens it again, as a live route would.
                if dungeon then Journey.LeaveDungeon(j) end
                dead = false
                Feed(t, Sample(seg, t))
            elseif dead or (seg and seg.m == "g") then
                Journey.Settle(j)
            elseif hold then
                -- Still where the last path ended: RT60 adds no point for
                -- standing still, and its segment ends where the player
                -- stopped.
                Feed(t, hold.c, hold.x, hold.y)
            end

            done = done + TICK
            if done % 3600 < TICK then progress(0.15 + 0.8 * math.min(1, done / math.max(total, 1)), "convert") end
            step()
            t = t + TICK
        end
    end
    Journey.Stop(j)

    for _, segment in ipairs(Journey.Segments(j)) do
        if Free(segment.from, segment.to) then
            route.segments[#route.segments + 1] = segment
            Through(segment.to)
        end
    end
    route.startedAt, route.startLevel, route.startMapID = j.startedAt, j.startLevel, j.startMapID

    for n, rec in pairs(j.levels) do
        local mine = type(opts.target) == "table" and type(opts.target.levels) == "table" and opts.target.levels[n]
        if not mine and Before(rec.at) and Free(rec.at) then
            route.levels[n] = { at = rec.at, mapID = rec.mapID, x = rec.x, y = rec.y }
            Through(rec.at)
        end
    end

    -- Sittings: the time online, an hour or less apart, as one.
    local sitting
    for _, s in ipairs(online) do
        if sitting and s[1] - sitting[2] <= SITTING_GAP then
            sitting[2] = math.max(sitting[2], s[2])
        else
            sitting = { s[1], s[2] }
            route.sittings[#route.sittings + 1] = sitting
        end
    end
    local lines = {}
    for _, s in ipairs(route.sittings) do
        if Free(s[1], s[2]) then
            lines[#lines + 1] = ("%d;%d"):format(s[1], s[2])
            Through(s[2])
        end
    end
    route.sittings = lines

    ----------------------------------------------------------------------
    -- Deaths, duels and skill caps on the route
    ----------------------------------------------------------------------
    local function Resolve(name)
        local first, surname = Read.SplitName(name)
        if not first then return nil end
        local list = surname and named[(first .. " " .. surname):lower()] or named[first:lower()]
        if list and #list == 1 then return list[1] end
        if list and #list > 1 then return nil end
        return opts.findByName and opts.findByName(first, surname) or nil
    end

    local maxes, ranks, series = {}, {}, nil
    for _, e in ipairs(events) do
        local t, kind = e[1], e[2]
        if Before(t) and Free(t) and not IsMatch(InstanceAt(t)) then
            if kind == "die" then
                local where = Where(e)
                local rec = { t = t, mapID = where.mapID, x = where.x, y = where.y }
                local killer = Killer(e)
                if killer then
                    rec.name, rec.spell, rec.environment = killer.name, killer.spell, killer.environment
                    rec.npcID, rec.display = killer.npcID, killer.display
                end
                route.deaths[#route.deaths + 1] = rec
                Through(t)
            elseif kind == "duel" then
                local guid = Resolve(e[6])
                local outcome = DUEL_RESULT[e[7]]
                if guid and outcome then
                    if not (series and series.guid == guid and t - series.ended <= SERIES_GAP) then
                        local where = Where(e)
                        local zone = where.mapID and opts.mapName and opts.mapName(where.mapID) or nil
                        series = { t = t, ended = t, guid = guid, won = 0, lost = 0, fled = 0, theyFled = 0,
                            mapID = where.mapID, x = where.x, y = where.y, zone = zone }
                        route.duels[#route.duels + 1] = series
                    end
                    local key = DUEL_COUNT[outcome]
                    series[key] = series[key] + 1
                    series.ended, series.last = t, outcome
                    Through(t)
                end
            end
        end
        if kind == "prof" and type(e[6]) == "string" then
            if type(e[8]) == "number" then maxes[e[6]] = e[8] end
            if type(e[7]) == "number" then ranks[e[6]] = e[7] end
        elseif kind == "skill" and type(e[6]) == "string" and type(e[7]) == "number" then
            local name, rank = e[6], e[7]
            local before = type(e[8]) == "number" and e[8] or ranks[name] or 0
            local max = maxes[name]
            if max and max > 0 and rank >= max and before < max and Before(t) and Free(t) then
                local where = Where(e)
                route.skillCaps[#route.skillCaps + 1] = { t = t, mapID = where.mapID, x = where.x, y = where.y,
                    level = levels.At(t), skillLine = opts.skillLine and opts.skillLine(name) or nil,
                    name = name, rank = rank }
                Through(t)
            end
            ranks[name] = rank
        end
    end

    ----------------------------------------------------------------------
    -- Quest chains: their starts and finales (Features/QuestFinales)
    ----------------------------------------------------------------------
    -- As QuestFinales.Begun and .Add keep them live. A finale's `n` is its
    -- chain's length: the server hands in no finale whose chain is not
    -- done, so the turn-in proves the rest (the live fallback, where the
    -- client cannot say; it is never asked here, the quests done being the
    -- source character's). Of a chain's routes, the one the journey turned
    -- in most of. Not where the target has its own (a finale it turned in,
    -- a start it kept), and only where the route takes items (Free).
    route.finales, route.chainStarts = {}, {}
    local chains = opts.chains
    local target = type(opts.target) == "table" and opts.target or nil
    if type(chains) == "table" then
        local firstOf, turnedIn = {}, {}
        for _, chain in pairs(chains) do
            for _, r in ipairs(type(chain.routes) == "table" and chain.routes or {}) do
                if r[1] then firstOf[r[1]] = true end
            end
        end
        for _, e in ipairs(events) do
            if e[2] == "qd" and type(e[6]) == "number" and Before(e[1]) then turnedIn[e[6]] = true end
        end
        local ownStarts = target and type(target.chainStarts) == "table" and target.chainStarts or {}
        local ownFinales = {}
        for _, f in ipairs(target and type(target.finales) == "table" and target.finales or {}) do
            if type(f) == "table" and f.questID then ownFinales[f.questID] = true end
        end
        local function StartOf(questID)
            return route.chainStarts[questID] or ownStarts[questID]
        end
        for n, e in ipairs(events) do
            local t, kind, questID = e[1], e[2], e[6]
            if (kind == "qa" or kind == "qd") and type(questID) == "number" and Before(t) and Free(t)
                and not IsMatch(InstanceAt(t)) then
                if kind == "qa" and firstOf[questID] and not StartOf(questID) then
                    local where = Where(e)
                    route.chainStarts[questID] = { t = t, mapID = where.mapID, x = where.x, y = where.y,
                        level = levels.At(t) }
                    Through(t)
                elseif kind == "qd" and chains[questID] and not ownFinales[questID] then
                    local chain = chains[questID]
                    local best, most = nil, -1
                    for _, r in ipairs(type(chain.routes) == "table" and chain.routes or {}) do
                        local done = 0
                        for _, q in ipairs(r) do
                            if turnedIn[q] then done = done + 1 end
                        end
                        if done > most then best, most = r, done end
                    end
                    if best then
                        ownFinales[questID] = true
                        local where = Where(e)
                        local started = StartOf(best[1])
                        route.finales[#route.finales + 1] = { t = t, mapID = where.mapID, x = where.x, y = where.y,
                            level = levels.At(t), questID = questID,
                            title = type(e[9]) == "string" and e[9] ~= "" and e[9] or chain.title, n = #best,
                            started = started and { t = started.t, mapID = started.mapID, x = started.x,
                                y = started.y, level = started.level } or nil }
                        Through(t)
                    end
                end
            end
            if n % 500 == 0 then step() end
        end
    end

    ----------------------------------------------------------------------
    -- Upgrades (Features/Upgrades)
    ----------------------------------------------------------------------
    -- What live capture keeps, from RT60's gear changes: an item put on
    -- that RT60 saw arrive (the eq event's source; a change read at login
    -- has none and is no candidate), green or better and gear
    -- (Upgrades.Counts), and worn Upgrades.T.worn seconds of online time
    -- before the next change in that slot (the lead, 29 Nov: offline time
    -- does not count). It is measured against the last thing of its own
    -- kind (Upgrades.Kind) worn in that slot: one that stayed on that long,
    -- one worn that arrived unseen, or one RT60's level snapshot found worn
    -- there; with none, it is no upgrade (as live, since 16 Nov). Nothing
    -- counts twice (Upgrades.Known), and nothing the target has as its own.
    -- The capture's lastWorn and fitting are left as they are.
    route.upgrades = {}
    local U, item = opts.upgrades, opts.item
    if type(U) == "table" and U.Key and U.Kind and U.Counts and item then
        local WORN = U.T and U.T.worn or 120
        local seen = {}
        for _, rec in ipairs(target and type(target.upgrades) == "table" and target.upgrades or {}) do
            if type(rec) == "table" and rec.key then seen[rec.key] = true end
        end
        -- Each slot's changes and RT60's snapshots, in time order.
        local bySlot = {}
        local function Add(slot, entry)
            if type(slot) ~= "number" then return end
            bySlot[slot] = bySlot[slot] or {}
            local list = bySlot[slot]
            entry.n = #list + 1   -- the order it was added in, for ties
            list[#list + 1] = entry
        end
        for _, e in ipairs(events) do
            if e[2] == "eq" then
                Add(e[6], { t = e[1], item = type(e[8]) == "string" and e[8] or nil, e = e,
                    source = not e[9] and type(e[10]) == "table" and e[10] or nil })
            end
        end
        -- The snapshots by level, their slots in order: nothing here may hang
        -- on the order pairs() walks a table in.
        local snapLevels = {}
        for n in pairs(type(journey.levels) == "table" and journey.levels or {}) do
            if type(n) == "number" then snapLevels[#snapLevels + 1] = n end
        end
        table.sort(snapLevels)
        for _, n in ipairs(snapLevels) do
            local snap = journey.levels[n]
            if type(snap) == "table" and type(snap.t) == "number" and type(snap.links) == "table" then
                local slots = {}
                for slot in pairs(snap.links) do
                    if tonumber(slot) then slots[#slots + 1] = slot end
                end
                table.sort(slots, function(a, b) return tonumber(a) < tonumber(b) end)
                for _, slot in ipairs(slots) do
                    local str = snap.links[slot]
                    if type(str) == "string" then Add(tonumber(slot), { t = snap.t, item = str, snapshot = true }) end
                end
            end
        end
        step()
        local function Info(str)
            local info = str and item(str)
            return type(info) == "table" and info or nil
        end
        local slotOrder = {}
        for slot in pairs(bySlot) do slotOrder[#slotOrder + 1] = slot end
        table.sort(slotOrder)
        for _, slot in ipairs(slotOrder) do
            local list = bySlot[slot]
            table.sort(list, function(a, b)
                if a.t ~= b.t then return a.t < b.t end
                if (a.snapshot or false) ~= (b.snapshot or false) then return a.snapshot == true end
                return a.n < b.n
            end)
            local measure = {}   -- [kind] = { link, ilvl }
            for i, entry in ipairs(list) do
                local info = Info(entry.item)
                local kind = info and U.Kind(info, slot)
                if entry.snapshot then
                    if kind and not measure[kind] then measure[kind] = { link = info.link or entry.item, ilvl = info.ilvl } end
                elseif info then
                    -- Until the next change in this slot, or the journey's end.
                    local untilT = lastTime
                    for k = i + 1, #list do
                        if not list[k].snapshot then untilT = list[k].t break end
                    end
                    local worn = Overlap(online, entry.t, untilT)
                    local key = U.Key(info.link or entry.item)
                    local stayed = worn >= WORN
                    -- A candidate, as live: seen arriving, and an item that
                    -- could be an upgrade at all. Anything else put on is
                    -- the measure at once (a white cap worn a minute is
                    -- what the next piece replaces, as Capture.lua's Saw).
                    local src = entry.source
                    local candidate = src ~= nil and U.Counts(info)
                    if stayed and candidate and key and not seen[key] and measure[kind]
                        and Before(entry.t) and Free(entry.t) then
                        seen[key] = true
                        local e = entry.e
                        local where = Where(e)
                        local from = FROM[src.how]
                        local guid
                        if from == "trade" and type(src.name) == "string" then guid = Resolve(src.name) end
                        route.upgrades[#route.upgrades + 1] = { t = entry.t, mapID = where.mapID, x = where.x,
                            y = where.y, level = levels.At(entry.t), link = info.link or entry.item, key = key,
                            quality = info.quality, slot = slot, ilvl = info.ilvl, from = from, guid = guid,
                            found = type(src.t) == "number" and src.t or nil,
                            was = { link = measure[kind].link, ilvl = measure[kind].ilvl } }
                        Through(entry.t)
                    end
                    if stayed or not candidate then measure[kind] = { link = info.link or entry.item, ilvl = info.ilvl } end
                end
                if i % 100 == 0 then step() end
            end
        end
        table.sort(route.upgrades, function(a, b)
            if a.t ~= b.t then return a.t < b.t end
            return a.slot < b.slot
        end)
    end

    ----------------------------------------------------------------------
    -- Sightings: the group members, seen while grouped (user, 29 Nov)
    ----------------------------------------------------------------------
    -- Live capture is replayed, so an imported member is no denser than one
    -- seen live: a pulse every SIGHT_EVERY seconds they were grouped with
    -- the player online (Capture/Sightings.lua's throttle; its sweep keeps
    -- someone in view pulsing about that often), each folded into their rows
    -- by Sightings.Record's own rules (one row per zone-hour; a zone line
    -- crossed together stays on its row). No pulse inside an instance or a
    -- city, where live capture is off (SIG-5, SIG-6). The place is the
    -- player's own, as on a live row: the route's position at that moment.
    -- Only inside the imported sessions, so the cutoff (and, filling
    -- another character, groupsBefore) is theirs.
    progress(0.96, "convert")
    bundle.sightings = {}

    -- The player's world position at `t`: on the segment under way, or
    -- where the last one ended (RT60 adds no point for standing still).
    -- Stateless, unlike Sample: the replay above walks the same segments.
    local function PosAt(t)
        local lo, hi, found = 1, #segments, nil
        while lo <= hi do
            local mid = math.floor((lo + hi) / 2)
            if segments[mid].points[1][1] <= t then found, lo = mid, mid + 1 else hi = mid - 1 end
        end
        local seg = found and segments[found]
        if not seg then return nil end
        local pts = seg.points
        if t >= pts[#pts][1] then return seg.c, pts[#pts][2], pts[#pts][3] end
        lo, hi = 1, #pts
        local k = 1
        while lo <= hi do
            local mid = math.floor((lo + hi) / 2)
            if pts[mid][1] <= t then k, lo = mid, mid + 1 else hi = mid - 1 end
        end
        local a, b = pts[k], pts[k + 1]
        if b and b[1] > a[1] and t > a[1] then
            local f = (t - a[1]) / (b[1] - a[1])
            return seg.c, a[2] + (b[2] - a[2]) * f, a[3] + (b[3] - a[3]) * f
        end
        return seg.c, a[2], a[3]
    end

    -- Where the player was at `t`, as ns.Where() would have put it on a row
    -- ({ mapID, x, y }; the zone's map without x and y when the route had no
    -- place there), or false where nothing is recorded. Every member pulses
    -- on the same minutes, so each is asked once.
    local places = {}
    local function PlaceAt(t)
        local place = places[t]
        if place ~= nil then return place end
        place = false
        if not InstanceAt(t) then
            local c, wx, wy = PosAt(t)
            local mapID, mx, my
            if c and c ~= -1 then mapID, mx, my = toMap(c, wx, wy) end
            if type(mapID) == "number" and type(mx) == "number" and type(my) == "number" then
                place = { mapID = mapID, x = Round3(mx), y = Round3(my) }
            else
                local zone = zones.At(t)
                if type(zone) == "number" then place = { mapID = zone } end
            end
            if place and opts.isCity and opts.isCity(place.mapID) then place = false end
        end
        places[t] = place
        return place
    end

    -- Sightings.Record over one member's rows, `me` always this import's.
    local function Fold(rows, t, place, level)
        local function Extend(row)
            if t > (row.last or row.time) then row.last = t end
            if level then row.level = level end
        end
        for i = #rows, 1, -1 do
            local row = rows[i]
            if row.time <= t - SIGHT_BUCKET then break end
            if row.mapID == place.mapID then return Extend(row) end
        end
        local newest = rows[#rows]
        if newest then
            local latest = newest
            for i = #rows - 1, 1, -1 do
                local row = rows[i]
                if row.time <= newest.time - SIGHT_BUCKET then break end
                if (row.last or row.time) > (latest.last or latest.time) then latest = row end
            end
            if latest.time > t - SIGHT_BUCKET and t - (latest.last or latest.time) <= SIGHT_GAP then
                return Extend(latest)
            end
        end
        rows[#rows + 1] = { time = t, me = me, level = level, mapID = place.mapID, x = place.x, y = place.y,
            src = "group" }
    end

    local nSightings, nPulses = 0, 0
    for guid, p in pairs(present) do
        local spans = Merge(p.spans)
        local final = spans[#spans] and spans[#spans][2]
        local rows = {}
        for _, s in ipairs(spans) do
            -- At the join, on the minute after, and at the parting.
            local t = s[1]
            while t <= s[2] do
                local place = PlaceAt(t)
                if place then
                    Fold(rows, t, place, (t == final and p.levelEnd or p.levelStart) or nil)
                end
                nPulses = nPulses + 1
                if nPulses % 200 == 0 then step() end
                if t == s[2] then break end
                t = math.min(s[2], (math.floor(t / SIGHT_EVERY) + 1) * SIGHT_EVERY)
            end
        end
        if #rows > 0 then
            bundle.sightings[guid] = rows
            nSightings = nSightings + #rows
        end
    end

    ----------------------------------------------------------------------
    -- Counts
    ----------------------------------------------------------------------
    local counts = { people = 0, sessions = #bundle.sessions, visits = #bundle.visits,
        deaths = #route.deaths, duels = #route.duels, levels = 0, segments = #route.segments,
        sittings = #route.sittings, skillCaps = #route.skillCaps, sightings = nSightings,
        finales = #route.finales, upgrades = #route.upgrades }
    for _ in pairs(bundle.people) do counts.people = counts.people + 1 end
    for _ in pairs(route.levels) do counts.levels = counts.levels + 1 end
    counts.chainStarts = 0
    for _ in pairs(route.chainStarts) do counts.chainStarts = counts.chainStarts + 1 end
    bundle.counts = counts
    bundle.through = through > 0 and through or nil
    progress(1, "convert")
    return bundle
end
