-- The Road to Sixty import (.claude/features/rt60-import.md, signed 29 Nov
-- 2026): the reader, its decoders, the converter's bundle, the store
-- (ns.Import: fill-only merge, tags, idempotency, undo), retention of the
-- people it brings, Forget and Wipe, and the run (ns.RT60.Start: one swap
-- at the end, combat, "all characters").
--
-- Written from the design, not the code. The save is invented
-- (tests/fixtures/rt60.lua); nothing here comes from a real RT60 file.
--
-- Times: T0 is the fixture's; the logged-in character (F.SELF) is not in
-- the RT60 roster, as for a character RT60 never recorded (the dossier's
-- "different GUID" route), until the same-GUID section puts it there.

local T = ...
local mock, F = T.mock, T.F
local Section, Check, Eq = T.Section, T.Check, T.Eq

local here = debug.getinfo(1, "S").source:match("^@(.*)[/\\]") or "tests"
local RT = dofile(here .. "/fixtures/rt60.lua")
local T0, DAY = RT.T0, T.DAY

-- RT60 loads before us (## OptionalDeps), so its saved variables are there
-- by our ADDON_LOADED.
local save = RT.Save()
_G.RoadToSixtyDB, _G.RoadToSixtyCharDB = save.db, save.char

mock.now = T0 + 40000
local ns = T.Boot()
local SELF = ns.ownGUID
Eq(SELF, F.SELF.guid, "logged in as the fixtures' own character")

Check(type(ns.Import) == "table", "ns.Import is missing (Core/Import/Store.lua, data-engineer; TOC, lead)")
Check(type(ns.RT60) == "table", "ns.RT60 is missing (Core/Bridges/RoadToSixty/, capture-engineer; TOC, lead)")
local Import, RT60 = ns.Import, ns.RT60
Check(type(RT60.Read) == "table", "ns.RT60.Read is missing")

--------------------------------------------------------------------------
-- Helpers
--------------------------------------------------------------------------

local function Copy(v)
    if type(v) ~= "table" then return v end
    local out = {}
    for k, x in pairs(v) do out[k] = Copy(x) end
    return out
end

-- The first difference between two values, as a path, or nil.
local function Diff(a, b, path)
    path = path or "/"
    if type(a) ~= type(b) then return path .. " (" .. tostring(a) .. " vs " .. tostring(b) .. ")" end
    if type(a) ~= "table" then
        if a ~= b then return path .. " (" .. tostring(a) .. " vs " .. tostring(b) .. ")" end
        return nil
    end
    for k, x in pairs(a) do
        local d = Diff(x, b[k], path .. tostring(k) .. "/")
        if d then return d end
    end
    for k, x in pairs(b) do
        if a[k] == nil then return path .. tostring(k) .. "/ (only in the second)" end
    end
    return nil
end

local function Count(t)
    local n = 0
    for _ in pairs(t or {}) do n = n + 1 end
    return n
end

-- A point or a kill as an array or with names: the interface says
-- { t, x, y } and { t, xp, name } without saying which.
local function PT(p) return p.t or p[1], p.x or p[2], p.y or p[3] end
local function KILL(k) return k.t or k[1], k.xp or k[2], k.name or k[3] end

local function MemberGUID(m) return type(m) == "table" and (m.guid or m[1]) or m end

-- The bundle's sitting lines, "from;to".
local function Sit(line)
    local a, b = tostring(line):match("^(%d+);(%d+)$")
    return tonumber(a), tonumber(b)
end

local function Tag(jid) return "rt60:" .. jid end

local function Tagged(store, jid)
    local list = {}
    for id, rec in pairs(store) do
        if rec.imported == Tag(jid) then list[#list + 1] = rec end
    end
    table.sort(list, function(a, b) return (a.startedAt or 0) < (b.startedAt or 0) end)
    return list
end

local function Untagged(store)
    local n = 0
    for _, rec in pairs(store) do if rec.imported == nil then n = n + 1 end end
    return n
end

-- The run, driven as the client would: timers, any ticker and any
-- OnUpdate script Run.lua set after `Start` (frames it hid are left
-- alone, as the client would), one round a frame.
local function Runner()
    local state = { progress = {}, done = 0, failed = nil, counts = nil, committedEarly = false }
    local tickers0 = #mock.tickers
    local scripts0 = {}
    for _, f in ipairs(mock.frames) do scripts0[f] = f.scripts.OnUpdate end
    state.callbacks = {
        progress = function(fraction, stage)
            state.progress[#state.progress + 1] = { fraction, stage }
            if state.jid and Import.Run(state.jid) and not state.had then state.committedEarly = true end
        end,
        done = function(counts) state.done = state.done + 1; state.counts = counts end,
        failed = function(reason) state.failed = reason or true end,
    }
    function state.Step()
        mock.RunTimers()
        for k = tickers0 + 1, #mock.tickers do
            local t = mock.tickers[k]
            if not t.wrapped then
                t.wrapped = true
                t.Cancel = function(self) self.cancelled = true end
                t.IsCancelled = function(self) return self.cancelled == true end
            end
            if not t.cancelled then t.fn(t) end
        end
        for _, f in ipairs(mock.frames) do
            local u = f.scripts.OnUpdate
            if u and u ~= scripts0[f] and f.recorded.toldShown ~= false then u(f, 0.016) end
        end
    end
    function state.Drive(max)
        for _ = 1, max or 3000 do
            if state.done > 0 or state.failed then return end
            state.Step()
        end
    end
    return state
end

-- Starts an import of `choice` and returns its state; `jid` is the
-- journey it should commit (to see that nothing lands before the end).
local function Start(choice, jid)
    local state = Runner()
    state.jid = jid
    state.had = jid and Import.Run(jid) ~= nil
    state.ret = RT60.Start(choice, state.callbacks)
    return state
end

local function Refused(state)
    return state.ret == false or state.failed ~= nil
end

-- What the save looked like, to show the import never writes RT60's file.
local saved = Copy(_G.RoadToSixtyDB)

--------------------------------------------------------------------------
Section("the reader lists only importable characters")

Check(RT60.Available(), "RT60.Available() with RoadToSixtyDB loaded")

local list = RT60.Read.Roster(save.db, save.char, SELF)
local byGuid = {}
for _, c in ipairs(list) do byGuid[c.guid] = c end
Eq(#list, 2, "importable characters (Testa and Corvin; not the gone, legacy or friend entries)")
Check(byGuid[RT.A] and byGuid[RT.B], "Testa and Corvin are listed")
Check(not byGuid[RT.GONE], "an entry last seen before Forever's launch was listed")
Check(not byGuid[RT.LEGACY], "a path-only entry was listed")
for _, c in ipairs(list) do
    Check(c.guid ~= RT.LEGACY_KEY and c.guid ~= RT.FRIEND, "a Name-Realm path entry or a friend was listed")
end

local a = byGuid[RT.A]
Eq(a.name, "Testa Brightwell", "the roster's name")
Eq(a.class, "WARRIOR", "class")
Eq(a.level, 12, "level")
Eq(a.events, RT.EVENT_COUNT, "events counted")
Eq(a.people, 3, "people counted")
Eq(a.journeyId, RT.A .. ":0", "journeyId")
Check(not a.current, "Testa is not the character logged in")
Check(type(a.journey) == "table", "the journey is handed on")

local chars = RT60.Characters()
local seen = {}
for _, c in ipairs(chars) do seen[c.guid] = true end
Eq(#chars, 2, "RT60.Characters() reads the global save the same way")
Check(seen[RT.A] and seen[RT.B], "RT60.Characters() lists Testa and Corvin")

-- The live RoadToSixtyCharDB wins over the roster's copy for the
-- character logged in (the copy is as of its last logout).
local own = RT.Save({ self = SELF })
local ownList = RT60.Read.Roster(own.db, own.char, SELF)
local mine
for _, c in ipairs(ownList) do if c.guid == SELF then mine = c end end
Check(mine, "the character logged in is listed when RT60 has it")
Check(mine.current, "and marked current")
Eq(mine.events, RT.EVENT_COUNT, "its live journey counted, not the stale roster copy (3 events)")
Eq(#ownList, 3, "Testa, Corvin and the character logged in")

local untouched = Copy(own)
RT60.Read.Roster(own.db, own.char, SELF)
Eq(Diff(own, untouched), nil, "reading changed the RT60 save")

--------------------------------------------------------------------------
Section("decoders: segments, kills, tallies, names")

local seg = RT60.Read.Segment(RT.Journey().segments[1])
Eq(seg.m, "w", "a segment's mode")
Eq(seg.c, 1, "a segment's continent")
Eq(seg.j, "l", "why it began")
Eq(#seg.points, 5, "the start and four steps")
local want = {
    { T0 + 10, -2000, -2000 }, { T0 + 15, -1990, -2003 }, { T0 + 20, -1978, -2005 },
    { T0 + 30, -1982, -1990 }, { T0 + 50, -1952, -1960 },
}
for i, w in ipairs(want) do
    local t, x, y = PT(seg.points[i])
    Eq(t, w[1], "point " .. i .. "'s time (absolute)")
    Eq(x, w[2], "point " .. i .. "'s x (absolute)")
    Eq(y, w[3], "point " .. i .. "'s y (absolute)")
end
local lone = RT60.Read.Segment({ m = "t", c = 1, t = T0, x = 5, y = 6, d = "" })
Eq(#lone.points, 1, "a segment with no steps is its start point")
local nod = RT60.Read.Segment({ m = "w", c = 1, t = T0, x = 5, y = 6 })
Eq(#nod.points, 1, "a segment without d is its start point")

local kills = RT60.Read.Kills(RT.Journey().kills)
Eq(#kills, 3, "three kills")
local kt = { T0 + 1200, T0 + 1230, T0 + 1225 }
local kx = { 45, 45, 50 }
local kn = { "Plainstrider", "Plainstrider", "Swoop" }
for i = 1, 3 do
    local t, xp, name = KILL(kills[i])
    Eq(t, kt[i], "kill " .. i .. "'s time (the first dt is its full time; one steps back)")
    Eq(xp, kx[i], "kill " .. i .. "'s xp")
    Eq(name, kn[i], "kill " .. i .. "'s name")
end
Eq(#RT60.Read.Kills({ d = "", last = 0, names = {} }), 0, "no kills")

Eq(RT60.Read.Tally({ [RT.PC1] = 2, [RT.PC2] = 1 }), 3, "a tally is the sum of its PCs")
Eq(RT60.Read.Tally(7), 7, "an old plain number reads as it is")
Eq(RT60.Read.Tally(nil), 0, "no tally is 0")

local first, surname = RT60.Read.SplitName("Mirela-Thornwood")
Eq(first, "Mirela", "First-Surname: first")
Eq(surname, "Thornwood", "First-Surname: surname (NormalizeName would drop it)")
first, surname = RT60.Read.SplitName("Quillon")
Eq(first, "Quillon", "a name alone")
Eq(surname, nil, "no surname")

--------------------------------------------------------------------------
Section("convert: the whole journey onto another character")

-- The mock's Mulgore, as Run.lua would place it with C_Map.
local function ToMap(c, x, y)
    if c ~= 1 then return nil end
    return 1412, math.floor(-y / 5000 * 1000 + 0.5) / 1000, math.floor(-x / 3333 * 1000 + 0.5) / 1000
end

local function Convert(journey, opts)
    opts.toMap = opts.toMap or ToMap
    return RT60.Convert(journey, opts)
end

local JID = RT.A .. ":0"
local b = Convert(RT.Journey(RT.A), { from = RT.A, me = SELF, journeyId = JID })

Eq(b.source, "rt60", "bundle.source")
Eq(b.journeyId, JID, "bundle.journeyId")
Eq(b.from, RT.A, "bundle.from")
Eq(b.me, SELF, "bundle.me")
Eq(b.cutoff, nil, "no cutoff asked, none kept")

-- People: every group member, names split, tallies summed.
Eq(Count(b.people), 3, "three people")
Check(not b.people[RT.P_FRIEND] and not b.people[RT.P_GONE], "someone from outside this journey")
local p1 = b.people[RT.P1]
Eq(p1.record.names[1].first, "Mirela", "P1's first name")
Eq(p1.record.names[1].surname, "Thornwood", "P1's surname")
Eq(p1.record.class, "PRIEST", "P1's class")
Eq(p1.record.race, "Human", "P1's race")
Eq(p1.record.level, 22, "P1's level")
Eq(p1.record.guild, "Lantern Watch", "P1's guild")
Eq(p1.record.firstSeen, T0 + 1000, "P1's firstSeen is RT60's first")
Eq(p1.record.lastSeen, T0 + 4600, "P1's lastSeen is RT60's last")
Eq(p1.summary.groups, 3, "P1's groups: two PCs summed")
Eq(p1.summary.seconds, 3600, "P1's seconds summed")
Eq(p1.summary.dungeons, 1, "P1's dungeons")
Eq(p1.summary.first, T0 + 1000, "P1's summary first")
Eq(p1.summary.last, T0 + 4600, "P1's summary last")
Eq(p1.summary.name, "Mirela-Thornwood", "the name as RT60 had it")
local p2 = b.people[RT.P2]
Eq(p2.summary.groups, 2, "P2's old plain-number groups")
Eq(p2.summary.seconds, 1800, "P2's old plain-number seconds")
Eq(p2.summary.raids or 0, 0, "P2's raids: none")
Eq(b.people[RT.P3].record.names[1].surname, nil, "P3 has no surname")

-- The group: one session, every member a participant, diary or not.
Eq(#b.sessions, 1, "one session from grp..grpx")
local s = b.sessions[1]
Eq(s.id, nil, "the bundle's session has no id yet")
Eq(s.startedAt, T0 + 1000, "the session starts at grp")
Eq(s.endedAt, T0 + 4600, "and ends at grpx")
Eq(Count(s.participants), 3, "P1, P2 and P3 took part")
local sp1, sp2, sp3 = s.participants[RT.P1], s.participants[RT.P2], s.participants[RT.P3]
Eq(sp1.since, T0 + 1000, "P1 there from the start")
Eq(sp1.last, T0 + 4600, "P1 to the end")
Eq(sp1.seconds, 3600, "P1's seconds")
Eq(sp1.levelStart, 22, "P1's level as they joined")
Eq(sp2.since, T0 + 1500, "P2 joined later (grpa)")
Eq(sp2.seconds, 3100, "P2's seconds")
Eq(sp3.last, T0 + 2400, "P3 left early (grpl)")
Eq(sp3.seconds, 1400, "P3's seconds")
for g, p in pairs(s.participants) do
    Check(type(p.zones or s.zones) == "table", "the People index reads zones: none for " .. g)
end
Check(type(sp1.rares) == "table" and next(sp1.rares) ~= nil, "the rare killed in the group is on P1")
Check(type(sp3.rares) == "table" and next(sp3.rares) ~= nil, "and on P3, still in the group at the time")

-- The dungeon.
Eq(#b.visits, 1, "one visit")
local v = b.visits[1]
Eq(v.instanceID, 36, "its instanceID")
Eq(v.name, "The Deadmines", "its name")
Eq(v.instanceType, "party", "its type")
Eq(v.startedAt, T0 + 3000, "in")
Eq(v.endedAt, T0 + 4200, "out")
Eq(v.deaths, 1, "the run's deaths")
local members = {}
for _, m in ipairs(v.members or {}) do members[MemberGUID(m)] = true end
Check(members[RT.P1] and members[RT.P2], "the party is the visit's members")

-- The route.
local route = b.route
-- A death by a player is kept, as live capture keeps one, without a
-- killer: a fight mark needs a GUID (Features/Deaths/Kind.lua; lead, 29 Nov).
Eq(#route.deaths, 3, "two deaths to creatures and one by a player")
local byPlayer
for _, d in ipairs(route.deaths) do
    Check(d.name ~= "Gorrak-Stonefist", "a death by a player kept the player's name")
    if d.t == T0 + 5200 then byPlayer = d end
end
Check(byPlayer, "the death by a player is missing")
Check(byPlayer.name == nil and byPlayer.spell == nil and byPlayer.environment == nil and byPlayer.npcID == nil,
    "the death by a player carries killer fields")
Eq(route.deaths[1].t, T0 + 3500, "the first death's time")
Eq(route.deaths[1].name, "Defias Pillager", "the killer's name")
Eq(#route.duels, 1, "one duel: the other's name has no GUID")
Eq(route.duels[1].guid, RT.P1, "the duel's opponent by name -> GUID")
Eq(route.duels[1].t, T0 + 5400, "the duel's time")
Eq(route.levels[11] and route.levels[11].at, T0 + 5000, "level 11 reached")
Eq(route.levels[12] and route.levels[12].at, T0 + 13000, "level 12 reached")
Eq(route.levels[11].mapID, 1412, "placed on the zone map at import time")
Eq(#route.sittings, 2, "two sittings")
local f1, t1 = Sit(route.sittings[1])
local f2, t2 = Sit(route.sittings[2])
Eq(f1, T0, "first sitting from 'on'")
Eq(t1, T0 + 7200, "back on ten minutes after 'off' is the same sitting (Sittings' GAP): to the second 'off'")
Eq(f2, T0 + 12000, "over an hour later: a sitting of its own")
Eq(t2, T0 + 13500, "second sitting's end")
Check(#route.segments >= 1, "segments made from the packed path")
local early = false
for _, sg in ipairs(route.segments) do
    if sg.from and sg.from >= T0 + 10 and sg.from <= T0 + 50 and sg.mapID == 1412 then early = true end
    Check(sg.mapID == nil or sg.mapID == 1412, "a segment on a map nothing placed it on")
end
Check(early, "the first walk became a segment in Mulgore")

Eq(b.counts.people, 3, "counts.people")
Eq(b.counts.sessions, 1, "counts.sessions")
Eq(b.counts.visits, 1, "counts.visits")
Eq(b.counts.deaths, 3, "counts.deaths")
Eq(b.counts.duels, 1, "counts.duels")
Eq(b.counts.levels, 2, "counts.levels")
Eq(b.counts.sittings, 2, "counts.sittings")

--------------------------------------------------------------------------
Section("convert: the same character, cut off where the diary began")

local CUT = T0 + 7500
local c = Convert(RT.Journey(RT.A), { from = RT.A, me = RT.A, journeyId = JID, cutoff = CUT })
Eq(c.cutoff, CUT, "the cutoff is kept")
Eq(#c.sessions, 1, "the group was before the cutoff")
Eq(#c.visits, 1, "the run was before the cutoff")
Eq(#c.route.deaths, 2, "only the deaths before the cutoff")
Eq(c.route.deaths[1].t, T0 + 3500, "the first")
Eq(c.route.deaths[2].t, T0 + 5200, "the second (by a player)")
Eq(#c.route.duels, 1, "the duel before the cutoff")
Check(c.route.levels[11] ~= nil, "level 11 was before it")
Eq(c.route.levels[12], nil, "level 12 came after the diary began (SD has it itself)")
Eq(#c.route.sittings, 1, "only the first sitting")
for _, sg in ipairs(c.route.segments) do
    Check((sg.from or 0) < CUT, "a segment from after the cutoff")
end

--------------------------------------------------------------------------
Section("convert: another character keeps what it has of its own")

-- The target already has level 11, and its own sitting, road and death
-- from T0+11800 to T0+13600.
local target = {
    startedAt = T0 + 4800, startLevel = 10,
    levels = { [11] = { at = T0 + 4900, mapID = 1412, x = 0.5, y = 0.5 } },
    sittings = { ("%d;%d"):format(T0 + 11800, T0 + 13600) },
    segments = { { kind = "stop", from = T0 + 11900, to = T0 + 13600, mapID = 1412,
        levelFrom = 11, levelTo = 11, x = 0.4, y = 0.6, r = 20, seconds = 1700 } },
    deaths = { { t = T0 + 13100, mapID = 1412, x = 0.4, y = 0.6, name = "Own Death Wolf" } },
    marks = {},
}
local d = Convert(RT.Journey(RT.A), { from = RT.A, me = SELF, journeyId = JID, target = target })
Eq(Count(d.people), 3, "people come in full")
Eq(#d.sessions, 1, "group history comes in full")
Eq(d.route.levels[11], nil, "a level the target already has is not brought")
Eq(#d.route.sittings, 1, "the sitting over the target's own time is left out")
local df = Sit(d.route.sittings[1])
Eq(df, T0, "the earlier sitting comes")
local deathTimes = {}
for _, x in ipairs(d.route.deaths) do deathTimes[x.t] = true end
Check(deathTimes[T0 + 3500], "a death where the target has nothing comes")
Check(not deathTimes[T0 + 12500], "a death inside the target's own time came")
for _, sg in ipairs(d.route.segments) do
    Check(not (sg.from and sg.from >= T0 + 11800 and sg.from <= T0 + 13600),
        "a segment inside the target's own time came")
end
Eq(target.levels[11].at, T0 + 4900, "Convert changed the target's level")

--------------------------------------------------------------------------
Section("convert: the target's own line in a visit is the target's, not the source's")

-- (b: Testa's journey onto the character logged in, above)
local ownLine
for _, m in ipairs(b.visits[1].members or {}) do
    Check(MemberGUID(m) ~= RT.A, "the source character is a member of the target's visit")
    if MemberGUID(m) == SELF then ownLine = m end
end
Check(ownLine, "the target has no line of its own in the visit")
Check(type(ownLine) ~= "table" or (ownLine.first ~= "Testa" and ownLine.surname ~= "Brightwell"),
    "the target's line carries the source's name")

--------------------------------------------------------------------------
-- The store, with bundles built by hand
--------------------------------------------------------------------------

local P1, P2, P3 = RT.P1, RT.P2, RT.P3
local CONTROL = "Player-0000-00007777"   -- a stranger nobody imported

local function Bundle()
    local function Rec(first, sur, class, level, guild, f, l)
        return { names = { { first = first, surname = sur, firstSeen = f, lastSeen = l } },
            class = class, race = "Human", level = level, guild = guild, firstSeen = f, lastSeen = l }
    end
    local function Sum(name, groups, seconds, f, l)
        return { first = f, last = l, groups = groups, seconds = seconds, raids = 0, raidSeconds = 0,
            dungeons = 1, raidRuns = 0, name = name }
    end
    local function Part(since, last, level)
        return { since = since, last = last, seconds = last - since, levelStart = level, zones = { "Mulgore" }, near = {} }
    end
    return {
        source = "rt60", journeyId = JID, from = RT.A, me = SELF, addon = "1.20.13",
        cutoff = nil, through = T0 + 9500,
        counts = { people = 3, sessions = 1, visits = 1, deaths = 1, duels = 1, levels = 1,
            segments = 1, sittings = 1 },
        people = {
            [P1] = { record = Rec("Mirela", "Thornwood", "PRIEST", 22, "Lantern Watch", T0 + 1000, T0 + 4600),
                summary = Sum("Mirela-Thornwood", 3, 3600, T0 + 1000, T0 + 4600) },
            [P2] = { record = Rec("Brannoc", "Elm", "WARRIOR", 21, nil, T0 + 1500, T0 + 4600),
                summary = Sum("Brannoc-Elm", 2, 1800, T0 + 1500, T0 + 4600) },
            [P3] = { record = Rec("Quillon", nil, "MAGE", 13, nil, T0 + 1000, T0 + 2400),
                summary = Sum("Quillon", 1, 1400, T0 + 1000, T0 + 2400) },
        },
        sessions = { {
            me = SELF, source = "group", startedAt = T0 + 1000, endedAt = T0 + 4600,
            participants = { [P1] = Part(T0 + 1000, T0 + 4600, 22), [P2] = Part(T0 + 1500, T0 + 4600, 21),
                [P3] = Part(T0 + 1000, T0 + 2400, 13) },
            others = 0, zones = { "Mulgore" }, deaths = {},
        } },
        visits = { {
            me = SELF, instanceID = 36, name = "The Deadmines", instanceType = "party",
            startedAt = T0 + 3000, endedAt = T0 + 4200, deaths = 1, bossesKilled = {},
            members = { { guid = P1, first = "Mirela", surname = "Thornwood", class = "PRIEST", level = 22 },
                { guid = P2, first = "Brannoc", surname = "Elm", class = "WARRIOR", level = 21 } },
        } },
        route = {
            segments = { { kind = "stop", from = T0 + 10, to = T0 + 600, mapID = 1412, levelFrom = 10,
                levelTo = 10, x = 0.4, y = 0.6, r = 20, seconds = 590 } },
            levels = { [12] = { at = T0 + 9000, mapID = 1412, x = 0.4, y = 0.6 } },
            sittings = { ("%d;%d"):format(T0, T0 + 6000) },
            deaths = { { t = T0 + 3500, mapID = 1412, x = 0.4, y = 0.6, name = "Defias Pillager" } },
            duels = { { t = T0 + 5400, guid = P1, mapID = 1412, x = 0.4, y = 0.6 } },
            skillCaps = {},
        },
    }
end

--------------------------------------------------------------------------
Section("store: what the diary had before the import")

-- P1 is known already, seen later than RT60 last saw them, at a higher
-- level, with no guild on record.
ns.db.characters[P1] = { guid = P1,
    names = { { first = "Mirela", surname = "Thornwood", firstSeen = T0 + 5000, lastSeen = T0 + 20000 } },
    firstSeen = T0 + 5000, lastSeen = T0 + 20000, level = 30, class = "PRIEST" }
-- P3 is a stranger saved packed, seen once before RT60's group.
ns.db.characters[P3] = { guid = P3, names = { { first = "Quillon", firstSeen = T0 + 500, lastSeen = T0 + 500 } },
    firstSeen = T0 + 500, lastSeen = T0 + 500 }
ns.db.characters[CONTROL] = { guid = CONTROL, names = { { first = "Wren", surname = "Quickfoot",
    firstSeen = T0 + 600, lastSeen = T0 + 600 } }, firstSeen = T0 + 600, lastSeen = T0 + 600 }
ns.Strangers.Pack()
Check(rawget(ns.db.strangers, P3) ~= nil, "(setup) P3 packed")
Check(rawget(ns.db.strangers, CONTROL) ~= nil, "(setup) the control stranger packed")

-- The character's own route: level 11 and a sitting of its own.
local j = ns.Journey.For(SELF) or ns.Journey.Begin(SELF, T0 + 4800, 10, 1412)
j.levels[11] = { at = T0 + 4900, mapID = 1412, x = 0.5, y = 0.5 }
j.sittings = { ("%d;%d"):format(T0 + 30000, T0 + 31000) }
j.deaths = j.deaths or {}
j.deaths[#j.deaths + 1] = { t = T0 + 30500, mapID = 1412, x = 0.4, y = 0.6, name = "Own Death Wolf" }
local ownDeaths = #j.deaths

-- A session the diary recorded itself.
local mineSession = ns.Sessions.New({ startedAt = T0 + 30000, endedAt = T0 + 30900, source = "group",
    participants = { [P1] = { since = T0 + 30000, last = T0 + 30900, seconds = 900, zones = {}, near = {} } },
    zones = {} })
local diaryBefore = Count(ns.db.diary)

local changed = 0
local ok, err
ns.On("SD_IMPORT_CHANGED", function() changed = changed + 1 end)

--------------------------------------------------------------------------
Section("store: Commit")

local counts = Import.Commit(Bundle())
Check(type(counts) == "table", "Commit returns the counts")
Eq(changed, 1, "SD_IMPORT_CHANGED after Commit")

local run = Import.Run(JID)
Check(run, "Import.Run(journeyId) after Commit")
Eq(run.from, RT.A, "the run's source")
Eq(run.me, SELF, "the run's target")
Eq(run.counts and run.counts.people, 3, "the run's counts")
Eq(#Import.Runs("rt60"), 1, "one run listed")
local store = ns.db.imports and ns.db.imports.rt60
Check(store and store.runs and store.runs[JID], "db.imports.rt60.runs[journeyId]")
Eq(store.people[P1][JID].groups, 3, "P1's summary under the journey")
Eq(store.people[P2][JID].seconds, 1800, "P2's summary")
Check(type(store.people[P1][JID].before) == "table", "what P1's record was, kept for undo")
Check(Import.KeepsPerson(P2), "KeepsPerson for someone imported")
Check(not Import.KeepsPerson(CONTROL), "KeepsPerson for a stranger nobody imported")

-- Sessions and visits: ids given, tagged.
local ts = Tagged(ns.db.sessions, JID)
Eq(#ts, 1, "one imported session")
Check(type(ts[1].id) == "number" and ns.db.sessions[ts[1].id] == ts[1], "the session got an id of its own")
Check(ts[1].id ~= mineSession.id, "the import reused the diary's own session id")
Eq(Count(ts[1].participants), 3, "every member, diary or not")
Check(ns.db.sessions[mineSession.id] == mineSession, "the diary's own session is still there")
local tv = Tagged(ns.db.instances, JID)
Eq(#tv, 1, "one imported visit")
Check(type(tv[1].id) == "number" and ns.db.instances[tv[1].id] == tv[1], "the visit got an id")

-- The route.
j = ns.Journey.For(SELF)
Eq(j.levels[12] and j.levels[12].imported, Tag(JID), "level 12 imported and tagged")
Eq(j.levels[11].at, T0 + 4900, "the character's own level 11 kept")
Eq(j.levels[11].imported, nil, "and not tagged")
local tagD, tagDu = 0, 0
for _, x in ipairs(j.deaths or {}) do if x.imported == Tag(JID) then tagD = tagD + 1 end end
for _, x in ipairs(j.duels or {}) do if x.imported == Tag(JID) then tagDu = tagDu + 1 end end
Eq(tagD, 1, "the death imported and tagged")
Eq(#j.deaths, ownDeaths + 1, "the character's own death kept beside it")
Eq(tagDu, 1, "the duel imported and tagged")

local function SittingAt(t)
    for _, x in ipairs(ns.Sittings.List(j)) do if x.from == t then return x end end
end
local function SegmentFrom(t)
    for _, x in ipairs(ns.Journey.Segments(j)) do if x.from == t then return x end end
end
Check(SittingAt(T0), "the imported sitting is on the route")
Check(SittingAt(T0 + 30000), "the character's own sitting kept")
Check(SegmentFrom(T0 + 10), "the imported segment is on the route")

-- Records: fill-only, never backwards.
local r1 = ns.db.characters[P1]
Eq(r1.firstSeen, T0 + 1000, "firstSeen = the earlier of the two")
Eq(r1.lastSeen, T0 + 20000, "lastSeen never moves backwards on someone known")
Eq(r1.level, 30, "a newer level is not overwritten by RT60's older one")
Eq(r1.guild, "Lantern Watch", "a guild the record lacked is filled")
local r3 = ns.db.characters[P3]
Check(r3, "the packed stranger was reached")
Eq(rawget(ns.db.strangers, P3), nil, "and is no longer a packed line")
Eq(r3.firstSeen, T0 + 500, "P3's firstSeen stays the earlier (SD's)")
Eq(r3.lastSeen, T0 + 2400, "P3's lastSeen moves forward to RT60's")
Eq(r3.class, "MAGE", "P3's class filled")
local r2 = ns.db.characters[P2]
Check(r2, "a new person got a record")
Eq(r2.names[1].first, "Brannoc", "their first name")
Eq(r2.names[1].surname, "Elm", "their surname")
Eq(r2.firstSeen, T0 + 1500, "their firstSeen")
Eq(r2.lastSeen, T0 + 4600, "their lastSeen")
Eq(Count(ns.db.diary), diaryBefore, "nobody was added to the diary")
Check(not ns.Diary.IsDiary(P2), "an imported person is not a diary entry")

--------------------------------------------------------------------------
Section("store: committing the same journey again changes nothing")

local function State()
    local sessions, visits = {}, {}
    for _, x in ipairs(Tagged(ns.db.sessions, JID)) do local y = Copy(x); y.id = nil; sessions[#sessions + 1] = y end
    -- A visit's sessionIds point at sessions, whose ids a re-import gives
    -- anew (lead, 29 Nov): compared as the sessions they point to, by when
    -- each began. An id that points at no session reads as such and fails.
    for _, x in ipairs(Tagged(ns.db.instances, JID)) do
        local y = Copy(x)
        y.id = nil
        if y.sessionIds then
            for i, id in ipairs(y.sessionIds) do
                local session = ns.db.sessions[id]
                y.sessionIds[i] = session and ("session at " .. tostring(session.startedAt)) or ("no session " .. tostring(id))
            end
        end
        visits[#visits + 1] = y
    end
    local jj = ns.Journey.For(SELF)
    return {
        sessions = sessions, visits = visits, untagged = Untagged(ns.db.sessions),
        levels = Copy(jj.levels), deaths = Copy(jj.deaths), duels = Copy(jj.duels),
        segments = Copy(ns.Journey.Segments(jj)), sittings = Copy(ns.Sittings.List(jj)),
        people = { Copy(ns.db.characters[P1]), Copy(ns.db.characters[P2]), Copy(ns.db.characters[P3]) },
        imports = Copy(ns.db.imports), diary = Count(ns.db.diary),
    }
end
local once = State()
Import.Commit(Bundle())
local twice = State()
Eq(Diff(once, twice), nil, "a second Commit of the same journey")
Eq(#Tagged(ns.db.sessions, JID), 1, "still one imported session")
Eq(ns.db.imports.rt60.people[P1][JID].groups, 3, "numbers assigned, never added")
Eq(#Import.Runs("rt60"), 1, "still one run")

--------------------------------------------------------------------------
Section("store: Remove restores what was before, and nothing else")

-- The diary sees P1 again after the import, as Observe would note it.
ns.db.characters[P1].lastSeen = T0 + 30000
changed = 0
Import.Remove(JID)
Eq(changed, 1, "SD_IMPORT_CHANGED after Remove")
Eq(Import.Run(JID), nil, "the run is gone")
Eq(#Import.Runs("rt60"), 0, "no runs listed")
Check(not Import.KeepsPerson(P2), "KeepsPerson after Remove")
Eq(ns.db.imports.rt60.people[P1], nil, "P1's summaries gone")
Eq(#Tagged(ns.db.sessions, JID), 0, "the imported session gone")
Eq(#Tagged(ns.db.instances, JID), 0, "the imported visit gone")
Check(ns.db.sessions[mineSession.id] == mineSession, "the diary's own session left alone")
j = ns.Journey.For(SELF)
Eq(j.levels[12], nil, "the imported level gone")
Eq(j.levels[11] and j.levels[11].at, T0 + 4900, "the character's own level left alone")
Eq(#j.deaths, ownDeaths, "the imported death gone, the own one kept")
for _, x in ipairs(j.duels or {}) do Check(x.imported == nil, "an imported duel left behind") end
Check(not SittingAt(T0), "the imported sitting gone")
Check(SittingAt(T0 + 30000), "the own sitting left alone")
Check(not SegmentFrom(T0 + 10), "the imported segment gone")
r1 = ns.db.characters[P1]
Eq(r1.firstSeen, T0 + 5000, "P1's firstSeen back to what it was")
Eq(r1.guild, nil, "the guild the import filled is gone")
Eq(r1.level, 30, "P1's level as it was")
Eq(r1.lastSeen, T0 + 30000, "what the diary saw after the import is not undone")
Eq(rawget(ns.db.characters, P2), nil, "someone only the import brought is gone again")
Check(not ns.Strangers.Packed(P2), "nor packed")
ok, err = pcall(Import.Remove, "Player-0000-0000FFFF:0")
Check(ok, "removing a journey never imported: " .. tostring(err))
Eq(#Import.Runs("rt60"), 0, "and it imported nothing")

--------------------------------------------------------------------------
Section("retention: imported people outside the diary are kept, as tables")

Import.Commit(Bundle())
mock.now = T0 + 400 * DAY   -- long past every window
ns.Characters.Prune(math.huge)
Check(rawget(ns.db.characters, P2) ~= nil, "Characters.Prune dropped an imported person")
Check(rawget(ns.db.characters, P3) ~= nil, "Characters.Prune dropped an imported person (once packed)")
Eq(rawget(ns.db.strangers, CONTROL), nil, "the control stranger is pruned (the prune ran)")
Eq(#Tagged(ns.db.sessions, JID), 1, "Sessions.PruneLeftovers left the imported session")
Eq(Count(Tagged(ns.db.sessions, JID)[1].participants), 3, "with every participant")
ns.Sessions.PruneLeftovers()
Eq(Count(Tagged(ns.db.sessions, JID)[1].participants), 3, "PruneLeftovers on its own")

ns.Strangers.Pack()
Eq(rawget(ns.db.strangers, P2), nil, "Pack made an imported person a line")
Check(type(rawget(ns.db.characters, P2)) == "table", "an imported person stays a table")
Check(type(rawget(ns.db.characters, P3)) == "table", "so does P3")

ns.db.characters[CONTROL] = { guid = CONTROL, names = { { first = "Wren", firstSeen = T0, lastSeen = T0 } },
    firstSeen = T0, lastSeen = T0 }
ns.Strangers.Pack()
Eq(ns.Strangers.Prune(math.huge), 1, "Strangers.Prune: only the control stranger goes")
Check(rawget(ns.db.characters, P2) ~= nil, "Strangers.Prune left the imported")
ns.Strangers.Limit(1)
Check(rawget(ns.db.characters, P2) ~= nil and rawget(ns.db.characters, P3) ~= nil,
    "Strangers.Limit counted or dropped the imported")

--------------------------------------------------------------------------
Section("sessions with people outside the diary: the readers cope")

ok, err = pcall(ns.People.Index)
Check(ok, "People.Index with imported participants outside the diary: " .. tostring(err))
Eq(ns.People.Stats(P2), nil, "someone outside the diary has no People stats")
Eq(#ns.Sessions.For(P2), 1, "the imported session is theirs")
-- Added later, their history is already there.
ns.Diary.Add(P2, { quiet = true })
Check(ns.Diary.IsDiary(P2), "(setup) P2 added")
local stats = ns.People.Stats(P2)
Check(stats and stats.timesMet >= 1, "the imported session counts as a meeting")
Check(stats and stats.seconds >= 3100, "with its time together")
ok, err = pcall(ns.People.Index)
Check(ok, "People.Index after adding: " .. tostring(err))

--------------------------------------------------------------------------
Section("Forget and Wipe reach the imports store")

ns.Characters.Forget(P3)
Eq(ns.db.imports.rt60.people[P3], nil, "Forget took P3 out of the imports")
Check(not Import.KeepsPerson(P3), "KeepsPerson after Forget")
Check(ns.db.imports.rt60.people[P1] ~= nil, "Forget took someone else as well")
ns.WipeData()
local after = ns.db.imports and ns.db.imports.rt60 or {}
Eq(next(after.runs or {}), nil, "no runs after Wipe")
Eq(next(after.people or {}), nil, "no people after Wipe")
Eq(#Import.Runs("rt60"), 0, "Runs after Wipe")

--------------------------------------------------------------------------
-- The store, after the review (29 Nov 2026): the player's writing, two
-- journeys onto one road, list caps, a failed Import again
--------------------------------------------------------------------------

local function TaggedDeath(jj, jid)
    for _, x in ipairs(jj and jj.deaths or {}) do if x.imported == Tag(jid) then return x end end
end

-- Fails every session write of the store, or only those of journeys after
-- the first it meets (`afterFirst`), until put back. The store writes
-- sessions through ns.Sessions.New.
local realSessionsNew = ns.Sessions.New
local function BreakSessions(afterFirst)
    local first
    ns.Sessions.New = function(session, ...)
        local tag = type(session) == "table" and session.imported or nil
        if tag then
            first = first or tag
            if not afterFirst or tag ~= first then error("forced: the session store refused") end
        end
        return realSessionsNew(session, ...)
    end
    return function() return first end
end
local function MendSessions() ns.Sessions.New = realSessionsNew end

--------------------------------------------------------------------------
Section("store: Import again keeps what the player wrote; Remove takes it")

ns.Journey.Begin(SELF, T0 + 30000, 20, 1412)
Import.Commit(Bundle())
local death = TaggedDeath(ns.Journey.For(SELF), JID)
Check(death, "setup: the imported death")
death.custom = { name = "The Wolf I Named" }
local visit = Tagged(ns.db.instances, JID)[1]
Check(visit, "setup: the imported visit")
visit.custom = { { kind = "note", t = T0 + 3600, text = "Wiped twice on the first pull" } }

Import.Commit(Bundle())
death = TaggedDeath(ns.Journey.For(SELF), JID)
Check(death and type(death.custom) == "table" and death.custom.name == "The Wolf I Named",
    "Import again lost what the player wrote on an imported death")
visit = Tagged(ns.db.instances, JID)[1]
Check(visit and type(visit.custom) == "table" and visit.custom[1]
    and visit.custom[1].text == "Wiped twice on the first pull",
    "Import again lost the player's notes on an imported run")
Eq(#Tagged(ns.db.instances, JID), 1, "Import again doubled the visit")

Import.Remove(JID)
Eq(TaggedDeath(ns.Journey.For(SELF), JID), nil, "Remove left the imported death")
for _, x in ipairs(ns.Journey.For(SELF).deaths or {}) do
    Check(not (type(x.custom) == "table" and x.custom.name == "The Wolf I Named"), "the writing outlived Remove")
end
for _, v in pairs(ns.db.instances) do
    Check(not (type(v.custom) == "table" and v.custom[1] and v.custom[1].text == "Wiped twice on the first pull"),
        "the run's notes outlived Remove")
end

--------------------------------------------------------------------------
Section("store: two journeys onto one road, removed in either order")

local JA, JB2 = RT.A .. ":0", RT.B .. ":" .. tostring(T0)
local ALT = "Player-4707-0ABCDEF2"   -- one of the user's, with no road yet

-- A bundle of journey `jid` onto `me` whose road begins at `start` (level,
-- map), bringing P1 first seen at `seen`.
local function RouteBundle(jid, me, start, level, mapID, seen)
    local bb = Bundle()
    bb.journeyId, bb.me, bb.from = jid, me, jid:match("^(.-):")
    local p = bb.people[P1]
    p.record.firstSeen, p.record.names[1].firstSeen, p.summary.first = seen, seen, seen
    bb.people = { [P1] = p }
    bb.sessions, bb.visits = {}, {}
    bb.route = {
        startedAt = start, startLevel = level, startMapID = mapID,
        segments = { { kind = "stop", from = start + 10, to = start + 600, mapID = mapID, levelFrom = level,
            levelTo = level, x = 0.4, y = 0.6, r = 20, seconds = 590 } },
        levels = { [level + 1] = { at = start + 700, mapID = mapID, x = 0.4, y = 0.6 } },
        sittings = { ("%d;%d"):format(start, start + 900) },
        deaths = { { t = start + 300, mapID = mapID, x = 0.4, y = 0.6, name = "Plainstrider" } },
        duels = {}, skillCaps = {},
    }
    return bb
end

local function Start3(jj) return { jj.startedAt, jj.startLevel, jj.startMapID } end

-- P1 known before either, first seen later than both journeys.
ns.db.characters[P1] = { guid = P1,
    names = { { first = "Mirela", surname = "Thornwood", firstSeen = T0 + 5000, lastSeen = T0 + 20000 } },
    firstSeen = T0 + 5000, lastSeen = T0 + 20000, class = "PRIEST" }

local road = ns.Journey.For(SELF)
local before = Start3(road)
local beforeSegments, beforeSittings = #ns.Journey.Segments(road), #ns.Sittings.List(road)
for _, order in ipairs({ { JA, JB2 }, { JB2, JA } }) do
    local label = order[1] == JA and "A then B" or "B then A"
    Import.Commit(RouteBundle(JA, SELF, T0, 10, 1412, T0 + 1000))
    Import.Commit(RouteBundle(JB2, SELF, T0 - 50000, 5, 1413, T0 + 3000))
    Check(ns.db.characters[P1].firstSeen <= T0 + 1000, label .. ": firstSeen not the earliest of both")
    Import.Remove(order[1])
    local still = order[2] == JA and T0 + 1000 or T0 + 3000
    Check(ns.db.characters[P1].firstSeen <= still,
        label .. ": firstSeen went later than the journey still imported holds")
    Import.Remove(order[2])
    road = ns.Journey.For(SELF)
    Eq(Diff(Start3(road), before), nil, label .. ": the road's start not as before any import")
    Eq(#ns.Journey.Segments(road), beforeSegments, label .. ": segments left behind")
    Eq(#ns.Sittings.List(road), beforeSittings, label .. ": sittings left behind")
    Eq(ns.db.characters[P1].firstSeen, T0 + 5000, label .. ": firstSeen not back to the diary's own")
end

Eq(ns.Journey.For(ALT), nil, "setup: the alt has no road")
for _, order in ipairs({ { JA, JB2 }, { JB2, JA } }) do
    local label = order[1] == JA and "A then B" or "B then A"
    Import.Commit(RouteBundle(JA, ALT, T0, 10, 1412, T0 + 1000))
    Import.Commit(RouteBundle(JB2, ALT, T0 - 50000, 5, 1413, T0 + 3000))
    Check(ns.Journey.For(ALT), label .. ": the imports made no road")
    Import.Remove(order[1])
    Import.Remove(order[2])
    Eq(ns.Journey.For(ALT), nil, label .. ": an empty imported road left behind")
end

--------------------------------------------------------------------------
Section("store: a list's cap never costs the player their own records")

local cap = ns.Journey.T.deaths
Check(type(cap) == "number" and cap > 0, "setup: the deaths list's cap")
road = ns.Journey.For(SELF)
road.deaths = {}
for i = 1, cap - 1 do
    road.deaths[i] = { t = T0 + 100000 + i, mapID = 1412, x = 0.4, y = 0.6, name = "Own Wolf " .. i }
end
local capped = Bundle()
capped.route.deaths = {}
for i = 1, 5 do
    capped.route.deaths[i] = { t = T0 + 3500 + i, mapID = 1412, x = 0.4, y = 0.6, name = "Defias Pillager" }
end
local function Mine(list)
    local own, imp = 0, 0
    for _, x in ipairs(list or {}) do
        if x.imported then imp = imp + 1 else own = own + 1 end
    end
    return own, imp
end
Import.Commit(capped)
road = ns.Journey.For(SELF)
local own = Mine(road.deaths)
Eq(own, cap - 1, "the import pushed the player's own deaths out")
ns.Journey.Append(road, "deaths", { t = T0 + 200000, name = "Own Boar" }, { mapID = 1412, x = 0.5, y = 0.5 })
local imported
own, imported = Mine(road.deaths)
Eq(own, cap, "a live death trimmed the player's own (the imported go first)")
Eq(#road.deaths, cap, "the list past its cap after a live death")
Eq(imported, 0, "imported deaths kept over the player's own")
Import.Remove(JID)

--------------------------------------------------------------------------
Section("store: a failed Import again leaves the earlier import whole")

ns.WipeData()
ns.Journey.Begin(SELF, T0 + 30000, 20, 1412)
Check(Import.Commit(Bundle()), "setup: the first import")
local whole = State()
local listed = #ns.Sessions.For(P2)   -- (the index built, as a page would)
Eq(listed, 1, "(setup) P2's imported session listed")
BreakSessions(false)
local okCommit, again, why = pcall(Import.Commit, Bundle())
MendSessions()
Check(okCommit, "Commit raised instead of saying why: " .. tostring(again))
Eq(again, nil, "a failed Commit returned counts")
Check(type(why) == "string" and why ~= "", "a failed Commit gave no reason")
Eq(Diff(State(), whole), nil, "a failed Import again lost or changed the earlier import")
Check(Import.Run(JID), "the earlier run is gone after a failed Import again")
local after = ns.Sessions.For(P2)
Eq(#after, listed, "Sessions.For does not list the restored session without a reload")
Check(after[1] and ns.db.sessions[after[1].id] == after[1] and after[1].imported == Tag(JID),
    "Sessions.For lists a session that is not the restored one")
Import.Remove(JID)
ns.WipeData()

--------------------------------------------------------------------------
-- The run
--------------------------------------------------------------------------

mock.now = T0 + 40000
ns.db.meta.begun = ns.db.meta.begun or {}

--------------------------------------------------------------------------
Section("run: refused without a shared diary, and in combat")

Eq(ns.diaryShared, false, "(setup) this diary is the character's own")
local st = Start("all")
st.Drive(50)
Check(Refused(st), "'all characters' without the shared diary was not refused")
Eq(#Import.Runs("rt60"), 0, "and nothing was imported")
Check(not RT60.Running(), "and nothing runs")

mock.inCombat = true
st = Start(RT.A, JID)
st.Drive(50)
Check(Refused(st), "an import started in combat was not refused")
Eq(Import.Run(JID), nil, "and nothing was imported")
Check(not RT60.Running(), "and nothing runs")
mock.inCombat = false

--------------------------------------------------------------------------
Section("run: Testa's journey onto the character logged in")

-- A sighting of P1 the diary made itself, long after RT60's group: it is
-- not the import's, and stays through all of it.
ns.Sightings.Record(P1, { level = 30 }, { mapID = 1412, x = 0.5, y = 0.5, zone = "Mulgore" }, T0 + 30000)
local LIVE_ROWS = #ns.Sightings.For(P1)
Eq(LIVE_ROWS, 1, "setup: the diary's own sighting of P1")

-- The rows the import brought for `guid`: every row but the diary's own.
local function ImportedRows(guid)
    local list = {}
    for _, row in ipairs(ns.Sightings.For(guid)) do
        if not (guid == P1 and row.time == T0 + 30000) then list[#list + 1] = row end
    end
    return list
end

mock.clockStep = 10   -- every look at the clock is past the frame's budget
st = Start(RT.A, JID)
Check(st.ret ~= false and not st.failed, "the import did not start: " .. tostring(st.failed))
Check(RT60.Running() or st.done > 0, "RT60.Running() while it works")
st.Drive()
mock.clockStep = 0
Eq(st.failed, nil, "the import failed")
Eq(st.done, 1, "done once")
Check(#st.progress >= 1, "progress was reported")
local last = -1
for _, p in ipairs(st.progress) do
    Check(type(p[1]) == "number" and p[1] >= last and p[1] <= 1, "progress goes 0..1, never back")
    last = p[1]
end
Check(not st.committedEarly, "something was committed before the end (built off to the side, one swap)")
Check(not RT60.Running(), "still running after done")

run = Import.Run(JID)
Check(run, "the run is recorded")
Eq(run.from, RT.A, "from Testa")
Eq(run.me, SELF, "onto the character logged in")
Eq(run.cutoff, nil, "another character: no cutoff (Testa has no diary begun)")
Eq(run.counts.people, 3, "three people")
Eq(#Tagged(ns.db.sessions, JID), 1, "one session")
Eq(#Tagged(ns.db.instances, JID), 1, "one visit")
store = ns.db.imports.rt60
Check(store.people[P1] and store.people[P2] and store.people[P3], "the three are in the imports")
for _, g in ipairs({ RT.P_FRIEND, RT.P_GONE }) do
    Eq(rawget(ns.db.characters, g), nil, "someone from a friend's or a gone journey got a record")
    Check(not ns.Strangers.Packed(g), "someone from a friend's or a gone journey got a line")
    Eq(store.people[g], nil, "someone from a friend's or a gone journey is in the imports")
end
j = ns.Journey.For(SELF)
Check(j, "the character logged in has a route after the import")
Eq(j.levels[12] and j.levels[12].imported, Tag(JID), "level 12 on the route")
-- Placed by Run.lua's own ToMap through the client's maps (the mock's as
-- the client answers, 29 Nov probe: no map given gives the continent,
-- 1414, never the zone): outdoor points land on the zone map.
Eq(j.levels[12].mapID, 1412, "level 12 not placed on its zone map (the continent's answer taken for none)")
Check(type(j.levels[12].x) == "number" and type(j.levels[12].y) == "number", "level 12 has no place on the map")
Check(math.abs(j.levels[12].x - 0.4) < 0.01 and math.abs(j.levels[12].y - 0.6) < 0.01,
    "level 12 not where it was reached on Mulgore's map: " .. tostring(j.levels[12].x) .. ", " .. tostring(j.levels[12].y))
local outdoor = 0
for _, sg in ipairs(ns.Journey.Segments(j)) do
    if sg.from and sg.from >= T0 and sg.from <= T0 + 7200 and sg.mapID == 1412 then outdoor = outdoor + 1 end
    Check(sg.mapID ~= 1414, "a segment placed on the continent's map")
end
Check(outdoor >= 1, "no outdoor segment came in from the first walk")
Eq(Diff(_G.RoadToSixtyDB, saved), nil, "the import wrote into RoadToSixtyDB")

--------------------------------------------------------------------------
Section("run: group members are sighted where and when the group was")

-- (decision, 29 Nov: imported group members get sightings at the time and
-- place of their groups, so they show on Recently nearby; the rows in
-- Core/Sightings.lua's raw shape. How many is not pinned.)
local SPAN = { [P1] = { T0 + 1000, T0 + 4600 }, [P2] = { T0 + 1500, T0 + 4600 }, [P3] = { T0 + 1000, T0 + 2400 } }
for _, g in ipairs({ P1, P2, P3 }) do
    local rows = ImportedRows(g)
    Check(#rows >= 1, "no sightings for a group member " .. g)
    for _, row in ipairs(rows) do
        Check(type(row.time) == "number" and row.time >= SPAN[g][1] and row.time <= SPAN[g][2],
            "a sighting of " .. g .. " outside their time in the group: " .. tostring(row.time))
        Check(ns.Sightings.Last(row) <= SPAN[g][2], "a sighting of " .. g .. " runs past their time in the group")
        Check(row.mapID ~= nil or row.zone ~= nil, "a sighting of " .. g .. " has no zone")
    end
end
Eq(#ns.Sightings.For(P1) - #ImportedRows(P1), LIVE_ROWS, "the diary's own sighting of P1 is gone")
for _, g in ipairs({ SELF, RT.A, RT.B }) do
    Eq(rawget(ns.db.sightings, g), nil, "the player's own character " .. g .. " was sighted by the import")
end

-- Recently nearby reads the day through DayEntries and QueryDay.
-- (each on the day of their own first row: the group runs late in the
-- evening, and a time zone can put midnight inside it)
for _, g in ipairs({ P1, P2, P3 }) do
    local day = ns.DayStart(ImportedRows(g)[1].time)
    local entries = ns.Sightings.DayEntries(day)
    local entry
    for _, e in ipairs(entries) do
        if e.guid == g then entry = e end
        Check(e.guid ~= SELF, "the player is on their own Recently nearby")
    end
    Check(entry, g .. " is not on their day's Recently nearby")
    Check(entry and entry.zone ~= "?", g .. "'s day entry has no zone")
    local shown = ns.Sightings.QueryDay(entries, { search = "", filter = "everyone", sort = "last", dir = -1 })
    local listed = false
    for _, e in ipairs(shown) do if e.guid == g then listed = true end end
    Check(listed, "QueryDay left " .. g .. " out of their day")
end

-- Again: the same rows, not twice.
local rowsOnce = {}
for _, g in ipairs({ P1, P2, P3 }) do rowsOnce[g] = Copy(ImportedRows(g)) end
local onceRun = State()
st = Start(RT.A, JID)
st.Drive()
Eq(st.done, 1, "imported again")
Eq(Diff(onceRun, State()), nil, "importing the same journey twice")
for _, g in ipairs({ P1, P2, P3 }) do
    Eq(Diff(ImportedRows(g), rowsOnce[g]), nil, "importing again changed or doubled the sightings of " .. g)
end

-- One of the user's own characters in the group is never sighted.
local own = ns.OwnCharacters()
own[P3] = { first = "Quillon", level = 13 }
st = Start(RT.A, JID)
st.Drive()
Eq(#ImportedRows(P3), 0, "one of the user's own characters was sighted by the import")
own[P3] = nil
st = Start(RT.A, JID)
st.Drive()
Eq(Diff(ImportedRows(P3), rowsOnce[P3]), nil, "(setup) P3's sightings back")

-- Remove takes exactly the import's rows.
Import.Remove(JID)
for _, g in ipairs({ P2, P3 }) do
    Eq(#ImportedRows(g), 0, "Remove left the import's sightings of " .. g)
end
Eq(#ImportedRows(P1), 0, "Remove left the import's sightings of P1")
Eq(#ns.Sightings.For(P1), LIVE_ROWS, "Remove took the diary's own sighting of P1")
st = Start(RT.A, JID)
st.Drive()
Eq(st.done, 1, "(setup) imported once more")

-- Import again keeps what the first import knew of P1 (lead, 29 Nov: a
-- re-import carries each person's old `before` over). P1 had no record
-- before the import, only the diary's own sighting holding them. Once that
-- sighting goes, Remove after an Import again takes the record the import
-- made, as Remove after the first import would.
Import.Remove(JID)
ns.Characters.Forget(P1)
Eq(rawget(ns.db.characters, P1), nil, "(setup) P1 forgotten")
ns.Sightings.Record(P1, { level = 30 }, { mapID = 1412, x = 0.5, y = 0.5, zone = "Mulgore" }, T0 + 30000)
Eq(rawget(ns.db.characters, P1), nil, "(setup) a sighting alone made P1 a record")
st = Start(RT.A, JID)
st.Drive()
Eq(st.done, 1, "(setup) imported, making P1's record")
st = Start(RT.A, JID)
st.Drive()
Eq(st.done, 1, "(setup) imported again")
local rows = rawget(ns.db.sightings, P1) or {}
for i = #rows, 1, -1 do
    if rows[i].time == T0 + 30000 then table.remove(rows, i) end
end
if #rows == 0 then ns.db.sightings[P1] = nil end
Import.Remove(JID)
Eq(rawget(ns.db.characters, P1), nil, "after Import again, Remove left the record only the import made")
Check(not ns.Strangers.Packed(P1), "after Import again, Remove left P1 packed")
Eq(#ns.Sightings.For(P1), 0, "after Import again, Remove left import sightings of P1")
st = Start(RT.A, JID)
st.Drive()
Eq(st.done, 1, "(setup) imported once more, for what follows")

--------------------------------------------------------------------------
Section("run: Import again after a roll-up counts the sightings once")

-- (second review, 29 Nov) Rows older than bufferDays fold into the
-- record's summary at the roll-up; the import's rows that folded stay in
-- it. Importing again must not bring them back to fold a second time.
local function Counted(guid)
    local summary = ns.Sightings.Summary(guid)
    return summary and { count = summary.count, days = summary.days } or false
end
Check(Import.Run(JID), "(setup) Testa's journey imported")
mock.now = T0 + 60 * DAY
ns.Sightings.Rollup()
local rolled = { Counted(P1), Counted(P2), Counted(P3) }
Check(rolled[1] and rolled[1].count >= 1, "(setup) P1's rows did not fold into the summary")
st = Start(RT.A, JID)
st.Drive()
Eq(st.done, 1, "(setup) imported again after the roll-up")
ns.Sightings.Rollup()
Eq(Diff({ Counted(P1), Counted(P2), Counted(P3) }, rolled), nil,
    "Import again after a roll-up changed the sightings' count or days")
ns.Sightings.Rollup()
Eq(Diff({ Counted(P1), Counted(P2), Counted(P3) }, rolled), nil, "another roll-up changed them")

--------------------------------------------------------------------------
Section("run: the day count when the import's rows fold after newer live ones")

-- (if import-data fixes it, 29 Nov) Live rows twenty days after the group,
-- one already folded, one not yet; the import's rows fold with the second.
-- The summary's days are the distinct days of every row, however they came.
Import.Remove(JID)
ns.Characters.Forget(P1)
local LIVE_AT = T0 + 20 * DAY
ns.Characters.Observe(P1, { first = "Mirela", surname = "Thornwood", time = LIVE_AT })
ns.Sightings.Record(P1, { level = 25 }, { mapID = 1412, x = 0.5, y = 0.5, zone = "Mulgore" }, LIVE_AT)
ns.Sightings.Rollup()
Eq(Counted(P1) and Counted(P1).days, 1, "(setup) the first live row folded")
ns.Sightings.Record(P1, { level = 25 }, { mapID = 1413, x = 0.5, y = 0.5, zone = "The Barrens" }, LIVE_AT + 7200)
st = Start(RT.A, JID)
st.Drive()
Eq(st.done, 1, "(setup) imported")
local days = { [ns.DayStart(LIVE_AT)] = true, [ns.DayStart(LIVE_AT + 7200)] = true }
for _, row in ipairs(ns.Sightings.For(P1)) do days[ns.DayStart(row.time)] = true end
ns.Sightings.Rollup()
Eq(Counted(P1) and Counted(P1).days, Count(days), "the import's rows folding after newer live ones miscount the days")
Import.Remove(JID)
ns.Characters.Forget(P1)
mock.now = T0 + 40000

--------------------------------------------------------------------------
Section("store: Import again keeps what the diary saw after the import")

-- A record at level 10; the import sets 30 and a guild; then the diary sees
-- them itself, at 30 and in that guild, after the run (lastSeen past
-- run.at). Import again must keep both.
ns.Characters.Forget(P1)
ns.db.characters[P1] = { guid = P1, names = { { first = "Mirela", surname = "Thornwood",
    firstSeen = T0 + 500, lastSeen = T0 + 600 } }, firstSeen = T0 + 500, lastSeen = T0 + 600, level = 10 }
local lifted = Bundle()
lifted.people[P1].record.level = 30
Import.Commit(lifted)
Eq(ns.db.characters[P1].level, 30, "(setup) the import's newer level")
Eq(ns.db.characters[P1].guild, "Lantern Watch", "(setup) the import's guild")
mock.now = mock.now + 60
ns.Characters.Observe(P1, { first = "Mirela", surname = "Thornwood", level = 30, guild = "Lantern Watch" })
local seenAt = ns.db.characters[P1].lastSeen
Check(seenAt > Import.Run(JID).at, "(setup) seen after the run")
lifted = Bundle()
lifted.people[P1].record.level = 30
Import.Commit(lifted)
Eq(ns.db.characters[P1].level, 30, "Import again lost the level the diary saw since")
Eq(ns.db.characters[P1].guild, "Lantern Watch", "Import again lost the guild the diary saw since")
Eq(ns.db.characters[P1].lastSeen, seenAt, "Import again moved lastSeen")

-- A name without a surname from the import; a live read fills the surname.
ns.Characters.Forget(P3)
Import.Commit(Bundle())
Eq(ns.db.characters[P3].names[#ns.db.characters[P3].names].surname, nil, "(setup) the import's name has no surname")
mock.now = mock.now + 60
ns.Characters.Observe(P3, { first = "Quillon", surname = "Vane" })
local p3 = ns.db.characters[P3]
local readAt = p3.lastSeen
Eq(p3.names[#p3.names].surname, "Vane", "(setup) the live read filled the surname")
Import.Commit(Bundle())
p3 = ns.db.characters[P3]
Eq(p3.names[#p3.names].surname, "Vane", "Import again lost the surname a live read filled")
Eq(p3.names[#p3.names].lastSeen, readAt, "Import again moved the name's lastSeen")
Eq(p3.lastSeen, readAt, "Import again moved P3's lastSeen")
Import.Remove(JID)
ns.Characters.Forget(P1)
ns.Characters.Forget(P3)
mock.now = T0 + 40000
st = Start(RT.A, JID)
st.Drive()
Eq(st.done, 1, "(setup) Testa imported again, for what follows")

--------------------------------------------------------------------------
-- Run.lua's map caches (29 Nov): what each map is, asked once a run and
-- emptied when a run starts, and the last point asked answered again.
--------------------------------------------------------------------------

local STILL = "Player-0000-0000CAFE"   -- Pim Stillwater, a journey of one spot
local SJ = STILL .. ":0"

-- A journey whose every event and step is at (c, x, y), but its levels at
-- the places `levels` gives ({ [n] = { c, x, y } }).
local function SpotJourney(c, x, y, levels)
    local events = {
        { T0 + 50000, "on", c, x, y, 5, 0 },
        { T0 + 50100, "grp", c, x, y, "party", { RT.M1() }, nil, nil },
        { T0 + 50500, "grpx", c, x, y, { duration = 400, met = 1 } },
    }
    local at = T0 + 50600
    for n, p in pairs(levels or {}) do
        events[#events + 1] = { at + n, "lvl", p[1], p[2], p[3], n }
    end
    table.sort(events, function(p, q) return p[1] < q[1] end)
    events[#events + 1] = { T0 + 50900, "off", c, x, y, 0 }
    return { version = 4, journeyId = SJ, events = events,
        segments = { { m = "w", c = c, t = T0 + 50010, x = x, y = y, d = "5,0,0;5,0,0;5,0,0" } },
        kills = { d = "", last = 0, names = {} }, levels = {},
        people = { [RT.P1] = { name = "Mirela-Thornwood", class = "PRIEST", level = 22,
            first = T0 + 50100, last = T0 + 50500, groups = { [RT.PC1] = 1 } } } }
end

local function Roster(journey)
    _G.RoadToSixtyDB.roster[STILL] = { name = "Pim Stillwater", realm = "Testrealm", guid = STILL, class = "DRUID",
        level = 8, zone = 1412, seen = T0 + 25000, journey = journey }
end

local function Run1()
    local s = Start(STILL, SJ)
    s.Drive()
    Eq(s.failed, nil, "(setup) Pim's import failed")
    Eq(s.done, 1, "(setup) Pim imported")
end

--------------------------------------------------------------------------
Section("run: the same spot asked twice is one set of map calls")

Roster(SpotJourney(1, -2000, -2000))
local realPos, realAt = C_Map.GetMapPosFromWorldPos, C_Map.GetMapInfoAtPosition
local asked = { noMap = 0, withMap = 0, at = 0, other = 0 }
C_Map.GetMapPosFromWorldPos = function(c, world, mapID)
    if world and world.x == -2000 and world.y == -2000 then
        if mapID == nil then asked.noMap = asked.noMap + 1 else asked.withMap = asked.withMap + 1 end
    else
        asked.other = asked.other + 1
    end
    return realPos(c, world, mapID)
end
C_Map.GetMapInfoAtPosition = function(...)
    asked.at = asked.at + 1
    return realAt(...)
end
Run1()
C_Map.GetMapPosFromWorldPos, C_Map.GetMapInfoAtPosition = realPos, realAt
Eq(asked.noMap, 1, "the one spot asked of the client more than once (no map)")
Eq(asked.withMap, 1, "the one spot asked of the client more than once (on its zone)")
Eq(asked.at, 1, "the continent asked more than once what lies at the one spot")
Eq(asked.other, 0, "a spot the journey never had was asked")
local placed = false
for _, sg in ipairs(ns.Journey.Segments(ns.Journey.For(SELF))) do
    if sg.from and sg.from >= T0 + 50000 and sg.from <= T0 + 50900 and sg.mapID == 1412 then placed = true end
end
Check(placed, "the cached answer did not place the spot on Mulgore")
Import.Remove(SJ)

--------------------------------------------------------------------------
Section("run: cached places answer as before: at sea, off the zone's square, on it")

-- Level 6 at sea (in Kalimdor's rect, in no zone's), level 7 in the
-- Barrens with the client naming Mulgore for it (so off Mulgore's square),
-- level 8 in Mulgore.
local SEA, OFF, ON = { 1, -14000, -15000 }, { 1, -1000, -6000 }, { 1, -2000, -2000 }
Roster(SpotJourney(1, -2000, -2000, { [6] = SEA, [7] = OFF, [8] = ON }))
C_Map.GetMapInfoAtPosition = function(mapID, x, y)
    if mapID == 1414 and x * 20000 > 5000 and y * 15000 < 4000 then return C_Map.GetMapInfo(1412) end
    return realAt(mapID, x, y)
end
Run1()
C_Map.GetMapInfoAtPosition = realAt
local jj = ns.Journey.For(SELF)
Check(not (jj.levels[6] and jj.levels[6].mapID), "a level at sea was placed on a map")
Check(not (jj.levels[7] and jj.levels[7].mapID), "a level off its zone's square was placed")
Eq(jj.levels[8] and jj.levels[8].mapID, 1412, "a level in Mulgore not placed there")
Check(jj.levels[8] and math.abs(jj.levels[8].x - 0.4) < 0.01 and math.abs(jj.levels[8].y - 0.6) < 0.01,
    "a level in Mulgore not where it was reached")
Import.Remove(SJ)

--------------------------------------------------------------------------
Section("run: a city added between two runs counts in the second")

-- Group members are not sighted in a city, where live capture is off
-- (SIG-5): Mulgore made one between two runs is one in the second.
Roster(SpotJourney(1, -2000, -2000))
local cities = ns.db.settings.cities
Eq(cities[1412], nil, "(setup) Mulgore is no city")
Run1()
local function PimRows()
    local n = 0
    for _, row in ipairs(ns.Sightings.For(RT.P1)) do
        if row.time >= T0 + 50000 and row.time <= T0 + 50900 then n = n + 1 end
    end
    return n
end
Check(PimRows() >= 1, "(setup) Mirela not sighted in Pim's group outside a city")
cities[1412] = true
Run1()
Eq(PimRows(), 0, "a city added between two runs was not one in the second (the cache kept the first's answer)")
cities[1412] = nil
Import.Remove(SJ)
_G.RoadToSixtyDB.roster[STILL] = nil

--------------------------------------------------------------------------
Section("run: pauses in combat, and Cancel leaves nothing")

local JB = RT.ShortJourney(RT.B).journeyId
mock.clockStep = 10
st = Start(RT.B, JB)
st.Step()
Check(st.done == 0, "(setup) the import finished in its first frame; the budget is not kept")
mock.inCombat = true
mock.fire("PLAYER_REGEN_DISABLED")
for _ = 1, 50 do st.Step() end
Eq(st.done, 0, "the import went on in combat")
Eq(Import.Run(JB), nil, "something was committed in combat")
mock.inCombat = false
mock.fire("PLAYER_REGEN_ENABLED")
st.Drive()
Eq(st.done, 1, "the import carried on after combat")
Check(Import.Run(JB), "and was committed")
Import.Remove(JB)

st = Start(RT.B, JB)
st.Step()
RT60.Cancel()
for _ = 1, 50 do st.Step() end
mock.clockStep = 0
Check(not RT60.Running(), "running after Cancel")
Eq(st.done, 0, "done after Cancel")
Eq(Import.Run(JB), nil, "Cancel left something committed")

--------------------------------------------------------------------------
Section("run: Forget or Wipe while an import runs cancels it")

Import.Remove(JID)
mock.clockStep = 10
st = Start(RT.A, JID)
st.Step()
Check(st.done == 0, "(setup) the import finished in its first frame")
ns.Characters.Forget(P1)
st.Drive(500)
Eq(st.done, 0, "the import went on after someone in it was forgotten")
Check(not RT60.Running(), "still running after Forget")
Eq(Import.Run(JID), nil, "the import was committed after Forget")
Eq(rawget(ns.db.characters, P1), nil, "the forgotten person has a record again")
Check(not ns.Strangers.Packed(P1), "the forgotten person is a packed line again")
Eq(((ns.db.imports and ns.db.imports.rt60 or {}).people or {})[P1], nil, "the forgotten person is in the imports")

st = Start(RT.A, JID)
st.Step()
Check(st.done == 0, "(setup) the import finished in its first frame")
ns.WipeData()
st.Drive(500)
Eq(st.done, 0, "the import went on after the diary was wiped")
Check(not RT60.Running(), "still running after Wipe")
Eq(#Import.Runs("rt60"), 0, "an import landed in the wiped diary")
Eq(rawget(ns.db.characters, P1), nil, "someone from the import has a record in the wiped diary")
mock.clockStep = 0

--------------------------------------------------------------------------
Section("run: a journey in a newer layout is refused")

_G.RoadToSixtyDB.roster[RT.A].journey.version = 5
st = Start(RT.A, JID)
st.Drive(500)
Eq(st.failed, "newer", "a layout-5 journey not refused as newer")
Eq(st.done, 0, "a layout-5 journey imported")
Eq(Import.Run(JID), nil, "something of a layout-5 journey committed")
_G.RoadToSixtyDB.roster[RT.A].journey.version = 4

--------------------------------------------------------------------------
Section("run: the same character, from where its diary began")

Import.Remove(JID)
local mineSave = RT.Save({ self = SELF })
_G.RoadToSixtyDB, _G.RoadToSixtyCharDB = mineSave.db, mineSave.char
local MJ = SELF .. ":0"
local CUTOFF = T0 + 7500
ns.db.meta.begun[SELF] = { time = CUTOFF, level = 11 }
st = Start(SELF, MJ)
st.Drive()
Eq(st.done, 1, "imported")
run = Import.Run(MJ)
Check(run, "the run")
Eq(run.cutoff, CUTOFF, "the cutoff is when this diary began")
Eq(run.me, SELF, "onto itself")
j = ns.Journey.For(SELF)
Check(j, "a route after the import")
local liveDeaths = 0
for _, x in ipairs(j.deaths or {}) do
    if x.imported == Tag(MJ) then
        liveDeaths = liveDeaths + 1
        Check(x.t < CUTOFF, "a death from after the diary began")
    end
end
Eq(liveDeaths, 2, "the deaths before the cutoff, from the live journey (the stale copy has none)")
Check(not (j.levels[12] and j.levels[12].imported), "level 12 came after the diary began")
for _, x in ipairs(Tagged(ns.db.sessions, MJ)) do
    Check(x.startedAt < CUTOFF, "a session from after the diary began")
end
for _, g in ipairs({ P1, P2, P3 }) do
    for _, row in ipairs(ns.Sightings.For(g)) do
        Check(row.time < CUTOFF, "a sighting from after the diary began, of " .. g)
    end
end
Import.Remove(MJ)

--------------------------------------------------------------------------
Section("run: all characters, with the shared diary on")

mock.Reset()
local shared = RT.Save()
_G.RoadToSixtyDB, _G.RoadToSixtyCharDB = shared.db, shared.char
_G.SocialDiaryDB = { settings = { shareDiary = true } }
mock.now = T0 + 40000
ns = T.Boot()
Import, RT60 = ns.Import, ns.RT60
Check(ns.diaryShared, "(setup) the shared diary is on")
st = Start("all")
st.Drive()
Eq(st.failed, nil, "'all' failed under the shared diary")
Eq(st.done, 1, "'all' done once")
local runs = Import.Runs("rt60")
Eq(#runs, 2, "a run for Testa and one for Corvin")
local ra, rb = Import.Run(RT.A .. ":0"), Import.Run(RT.ShortJourney(RT.B).journeyId)
Check(ra and rb, "both runs recorded")
Eq(ra.me, RT.A, "Testa's journey onto Testa")
Eq(rb.me, RT.B, "Corvin's onto Corvin")
local ja = ns.Journey.For(RT.A)
Check(ja and ja.levels and ja.levels[12] and ja.levels[12].imported == Tag(RT.A .. ":0"),
    "Testa's route holds her levels")
local jb = ns.Journey.For(RT.B)
Check(jb and jb.levels and jb.levels[2], "Corvin's route holds his")
local rec = ns.db.characters[RT.P1]
Eq(rec.firstSeen, T0 + 1000, "met first with Testa")
Eq(rec.lastSeen, T0 + 21000, "last with Corvin")
Eq(Count(ns.db.imports.rt60.people[RT.P1]), 2, "P1's summary under both journeys")

--------------------------------------------------------------------------
-- "All characters" that stops half-way: the journeys committed so far are
-- rolled back with Import.Undo (lead, 29 Nov 2026), so a journey imported
-- before comes back exactly as it was, and one imported for the first time
-- leaves nothing.
--------------------------------------------------------------------------

-- Everything an import touches, with the ids a re-import gives anew left
-- out (a visit's sessionIds read as the sessions they point to).
local function AllState()
    local function Norm(store)
        local list = {}
        for _, x in pairs(store) do
            if x.imported then
                local y = Copy(x)
                y.id = nil
                for i, id in ipairs(y.sessionIds or {}) do
                    local session = ns.db.sessions[id]
                    y.sessionIds[i] = session and ("session at " .. tostring(session.startedAt)) or ("no session " .. tostring(id))
                end
                list[#list + 1] = y
            end
        end
        table.sort(list, function(p, q)
            if p.imported ~= q.imported then return tostring(p.imported) < tostring(q.imported) end
            return (p.startedAt or 0) < (q.startedAt or 0)
        end)
        return list
    end
    local out = { imports = Copy(ns.db.imports), sessions = Norm(ns.db.sessions), visits = Norm(ns.db.instances),
        journeys = {}, people = {} }
    for _, g in ipairs({ RT.A, RT.B }) do
        local jj = ns.Journey.For(g)
        out.journeys[g] = jj and { levels = Copy(jj.levels), deaths = Copy(jj.deaths), duels = Copy(jj.duels),
            segments = Copy(ns.Journey.Segments(jj)), sittings = Copy(ns.Sittings.List(jj)),
            startedAt = jj.startedAt, startLevel = jj.startLevel, startMapID = jj.startMapID } or false
    end
    for i, g in ipairs({ RT.P1, RT.P2, RT.P3 }) do out.people[i] = Copy(rawget(ns.db.characters, g)) or false end
    out.sightings = {}
    for i, g in ipairs({ RT.P1, RT.P2, RT.P3 }) do out.sightings[i] = Copy(rawget(ns.db.sightings, g)) or false end
    return out
end

local function NothingImported()
    local leftS, leftV = 0, 0
    for _, x in pairs(ns.db.sessions) do if x.imported then leftS = leftS + 1 end end
    for _, x in pairs(ns.db.instances) do if x.imported then leftV = leftV + 1 end end
    Eq(#Import.Runs("rt60"), 0, "the first journey was not rolled back")
    Eq(leftS, 0, "imported sessions left behind")
    Eq(leftV, 0, "imported visits left behind")
    for _, g in ipairs({ RT.A, RT.B }) do
        local jj = ns.Journey.For(g)
        for _, lv in pairs(jj and jj.levels or {}) do Check(not lv.imported, "an imported level left on " .. g) end
        for _, x in ipairs(jj and jj.deaths or {}) do Check(not x.imported, "an imported death left on " .. g) end
    end
end

realSessionsNew = ns.Sessions.New
Check(type(Import.Undo) == "function", "Import.Undo is missing (Core/Import/Store.lua)")

--------------------------------------------------------------------------
Section("run: all characters again, where the second journey fails: the first back as it was")

Eq(#Import.Runs("rt60"), 2, "setup: both journeys imported once")
local earlier = AllState()
local listedP1 = #ns.Sessions.For(RT.P1)
Check(listedP1 >= 1, "(setup) P1's imported sessions listed")
local firstTag = BreakSessions(true)
st = Start("all")
st.Drive()
MendSessions()
Check(firstTag(), "setup: no journey wrote a session")
Check(st.failed ~= nil, "failed() did not fire when the second journey failed")
Eq(st.done, 0, "done() fired though the second journey failed")
Check(not RT60.Running(), "still running after the failure")
Eq(Diff(AllState(), earlier), nil, "the earlier imports not back exactly as they were")
local afterP1 = ns.Sessions.For(RT.P1)
Eq(#afterP1, listedP1, "Sessions.For does not list the restored sessions after the rollback, without a reload")
for _, x in ipairs(afterP1) do
    Check(ns.db.sessions[x.id] == x and x.imported, "Sessions.For lists a session that is not a restored one")
end

--------------------------------------------------------------------------
Section("run: all characters again, cancelled between its commits: the same")

local realCommit = Import.Commit
local commits = 0
Import.Commit = function(...)
    local counts, why = realCommit(...)
    commits = commits + 1
    if commits == 1 then RT60.Cancel() end
    return counts, why
end
st = Start("all")
st.Drive()
Import.Commit = realCommit
Check(commits >= 1, "setup: Run.lua committed nothing through ns.Import.Commit")
Eq(st.done, 0, "done() fired though it was cancelled between commits")
Check(not RT60.Running(), "still running after Cancel")
Eq(Diff(AllState(), earlier), nil, "Cancel between commits did not put the earlier imports back exactly")

--------------------------------------------------------------------------
Section("run: all characters for the first time, where the second fails, leaves nothing")

for _, r in ipairs(Import.Runs("rt60")) do Import.Remove(r.journeyId) end
Eq(#Import.Runs("rt60"), 0, "setup: no runs")
firstTag = BreakSessions(true)
st = Start("all")
st.Drive()
MendSessions()
Check(firstTag(), "setup: no journey wrote a session")
Check(st.failed ~= nil, "failed() did not fire when the second journey failed")
Eq(st.done, 0, "done() fired though the second journey failed")
NothingImported()

commits = 0
Import.Commit = function(...)
    local counts, why = realCommit(...)
    commits = commits + 1
    if commits == 1 then RT60.Cancel() end
    return counts, why
end
st = Start("all")
st.Drive()
Import.Commit = realCommit
Check(commits >= 1, "setup: Run.lua committed nothing through ns.Import.Commit")
Eq(st.done, 0, "done() fired though it was cancelled between commits")
NothingImported()

--------------------------------------------------------------------------
Section("run: Forget or Wipe inside an all-characters re-import leaves nothing of them")

-- Nothing tagged by an rt60 import that still names `guid` (any guid, nil).
local function TaggedFor(guid)
    local found = {}
    for _, x in pairs(ns.db.sessions) do
        if type(x.imported) == "string" and x.imported:find("^rt60:") and (guid == nil or x.participants[guid]) then
            found[#found + 1] = "session " .. tostring(x.id)
        end
    end
    for _, x in pairs(ns.db.instances) do
        if type(x.imported) == "string" and x.imported:find("^rt60:") then
            local named = guid == nil
            for _, m in ipairs(x.members or {}) do if MemberGUID(m) == guid then named = true end end
            if named then found[#found + 1] = "visit " .. tostring(x.id) end
        end
    end
    if guid then
        for _, row in ipairs(ns.Sightings.For(guid)) do found[#found + 1] = "sighting " .. tostring(row.time) end
        local people = ((ns.db.imports or {}).rt60 or {}).people or {}
        if people[guid] then found[#found + 1] = "imports.people" end
    else
        for _, g in ipairs({ RT.A, RT.B }) do
            local jj = ns.Journey.For(g)
            for n, lv in pairs(jj and jj.levels or {}) do if lv.imported then found[#found + 1] = "level " .. n end end
            for _, x in ipairs(jj and jj.deaths or {}) do if x.imported then found[#found + 1] = "death" end end
        end
        if #Import.Runs("rt60") > 0 then found[#found + 1] = "runs" end
    end
    return table.concat(found, ", ")
end

local function AllWith(during)
    st = Start("all")
    st.Drive()
    Eq(st.done, 1, "(setup) both journeys imported")
    local calls = 0
    Import.Commit = function(...)
        local counts, why = realCommit(...)
        calls = calls + 1
        if calls == 1 then during() end
        return counts, why
    end
    st = Start("all")
    st.Drive()
    Import.Commit = realCommit
    Check(calls >= 1, "setup: Run.lua committed nothing through ns.Import.Commit")
    Check(not RT60.Running(), "still running afterwards")
end

AllWith(function() ns.Characters.Forget(RT.P1) end)
Eq(TaggedFor(RT.P1), "", "Forget inside an all-characters re-import left rt60 data naming P1")
Eq(rawget(ns.db.characters, RT.P1), nil, "Forget inside an all-characters re-import left P1 a record")
Check(not ns.Strangers.Packed(RT.P1), "Forget inside an all-characters re-import left P1 packed")

for _, r in ipairs(Import.Runs("rt60")) do Import.Remove(r.journeyId) end
AllWith(function() ns.WipeData() end)
Eq(TaggedFor(nil), "", "Wipe inside an all-characters re-import left rt60 data")
Eq(rawget(ns.db.characters, RT.P1), nil, "Wipe inside an all-characters re-import left P1 a record")
