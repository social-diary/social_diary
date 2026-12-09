-- Instance visits (INS-1), as prd.md's data model has them, and the one
-- visit open now (.claude/dungeon-visits-prd.md §4, §5, §18).
--
-- db.instances[visitId] = { id, me, instanceID, name, instanceType ("party"
-- or "raid"), difficulty, difficultyID, wing, startedAt, endedAt,
-- members = { { guid, first, surname, class, role, level, joined, left } },
-- bossesKilled = { name, ... }, bossTotal, deaths, wipes, sessionIds,
-- spans = { { from, to, ghost } }, pulls = { { id, name, start, stop,
-- killed, secret } }, deathLog = { { guid, time, killer, pull, fight } },
-- loot = { { guid, item, itemID, time } }, inferred = { [boss name] =
-- "loot" } (a kill only its loot told of), rolls = { { key, hkey, item,
-- itemID, time, need = { [guid] = roll, or true when only the choice was
-- said }, winner, winRoll, winNeed } } (group loot rolls, Need only),
-- pauses = { { from, to } } (the user's stretches out of combat inside,
-- between two fights, PAUSE.least seconds or longer; Combat), fighting
-- (true in a fight), calm (when the user's last fight ended), seen (the
-- last moment the user was known inside: .claude/features/run-split.md S3) }.
--
-- Capture/Instances.lua tells this file what the client says (in, out, the
-- group, pulls, loot), and the deaths' capture tells it who died. The open
-- visit's id is meta.openVisit, so a /reload carries on with it. /sd
-- testdata writes visits through New, the timeline (TLN-4) reads them
-- through For, and Core/DungeonRun.lua places their moments on the map.

local addonName, ns = ...

local Instances = {}
ns.Instances = Instances

-- Out of the dungeon this long and the run is over (INS-7, INS-9): a ghost
-- run, a hearth to repair or a disconnect all come back sooner.
local GAP = 30 * 60
-- A run that is kept (INS-10): grouped with someone at some point, a boss
-- killed, or this long inside.
local KEEP_SECONDS = 10 * 60
-- Caps, so one long night cannot grow a record without end.
local MAX_DEATHS, MAX_LOOT, MAX_PULLS, MAX_SPANS, MAX_ROLLS = 60, 40, 60, 40, 40
-- The user's pauses inside (Combat): a stretch out of combat between two
-- fights, kept when it lasted `least` seconds or more, at most `most` a
-- run. Only these: the clock (Core/DungeonRun.lua's Active) leaves out a
-- wait past two minutes, and a wipe's anchor starts again where the pause
-- after it ends; the fights themselves are not needed, and a run keeps a
-- few dozen pauses where it would keep hundreds of fights (3 Nov 2026).
local PAUSE = { least = 30, most = 200 }
Instances.PAUSE = PAUSE

Instances.GAP = GAP

-- Gone longer than this between the last stamp of `seen` (every 30 s
-- inside, and at logout) and the next login, and the time between was
-- offline, not inside (run-split S3). A /reload comes back well within it.
local OFFLINE = 90
Instances.OFFLINE = OFFLINE

-- Back in the same dungeon within GAP: the first complete scan of the
-- group this soon after the re-entry decides whether it is a new group
-- (run-split S2). Later, a roster change is people coming and going in
-- the run, not a new one.
local RECHECK = 10

-- The re-entry waiting for that scan: { id = visit id, at = the span's
-- start }. Kept here, not on the run: a /reload loses it, and nothing new
-- is saved for it.
local recheck

-- Splits a run in two at a time (run-split S1, S2); below, with the pulls.
local Split

-- Stores a new visit under the next id and returns it. The caller's table is
-- kept, not copied: it is the record.
function Instances.New(visit)
    local meta = ns.db.meta
    local id = meta.nextVisitId or 1
    meta.nextVisitId = id + 1

    visit.id = id
    visit.me = visit.me or ns.ownGUID
    ns.db.instances[id] = visit
    return visit
end

-- Every visit, in no particular order.
function Instances.All()
    local list = {}
    for _, visit in pairs(ns.db.instances) do list[#list + 1] = visit end
    return list
end

-- The visits a character was a member of. Few enough to scan: a handful a
-- night, not a sighting stream.
function Instances.For(guid)
    guid = ns.SafeGUID(guid)
    local list = {}
    if not guid then return list end

    for _, visit in pairs(ns.db.instances) do
        for _, member in ipairs(visit.members or {}) do
            if member.guid == guid then
                list[#list + 1] = visit
                break
            end
        end
    end
    return list
end

-- The runs with one person, by dungeon: { total, here, last, runs = {
-- { instanceID, name, count, last }, ... } }. `total` is how many visits
-- they were a member of; `runs` has a line per dungeon, most run first
-- (as often: the more recent first), its `last` the newest startedAt among
-- them and its `name` that visit's; the top `last` is the newest of all.
-- `here` is the count for `instanceID`, 0 when none is given or they never
-- ran it together. A visit without an instanceID goes by its name. Nobody,
-- or no visit: { total = 0, here = 0, runs = {} }.
--
-- Worked out on each call, on For: the caller keeps what it asked for as
-- long as it needs it.
function Instances.Shared(guid, instanceID)
    instanceID = ns.Plain(instanceID)
    local shared = { total = 0, here = 0, runs = {} }
    local byKey = {}

    for _, visit in ipairs(Instances.For(guid)) do
        local key = visit.instanceID or visit.name or ""
        local started = visit.startedAt or 0
        local run = byKey[key]
        if not run then
            run = { instanceID = visit.instanceID, name = visit.name, count = 0, last = started }
            byKey[key] = run
            shared.runs[#shared.runs + 1] = run
        end
        run.count = run.count + 1
        if started > run.last or (run.name == nil and started == run.last) then
            run.last = started
            run.name = visit.name or run.name
        end
        shared.total = shared.total + 1
        if not shared.last or started > shared.last then shared.last = started end
    end

    -- For walks the visits in no order, so the last word is the key: the
    -- same data always sorts the same way.
    table.sort(shared.runs, function(a, b)
        if a.count ~= b.count then return a.count > b.count end
        if a.last ~= b.last then return a.last > b.last end
        return tostring(a.instanceID or a.name or "") < tostring(b.instanceID or b.name or "")
    end)

    local here = instanceID ~= nil and byKey[instanceID]
    if here then shared.here = here.count end
    return shared
end

-- One visit, by id. /sd testdata takes its made-up visits out this way.
function Instances.Remove(id)
    if ns.db.instances[id] == nil then return false end
    if ns.db.meta.openVisit == id then ns.db.meta.openVisit = nil end
    ns.db.instances[id] = nil
    return true
end

--------------------------------------------------------------------------
-- The open visit
--------------------------------------------------------------------------

-- The visit open now, or nil. One of the user's other characters' visit is
-- not this one's.
function Instances.Current()
    local id = ns.db.meta.openVisit
    local visit = id and ns.db.instances[id]
    if not visit or visit.me ~= ns.ownGUID then return nil end
    return visit
end

local function Span(visit)
    local spans = visit.spans
    return spans and spans[#spans]
end

-- Inside it now: the last span has no end.
function Instances.Inside()
    local visit = Instances.Current()
    local span = visit and Span(visit)
    return span ~= nil and span.to == nil, visit
end

local function Member(visit, guid)
    for _, m in ipairs(visit.members) do
        if m.guid == guid then return m end
    end
end

local function SecondsInside(visit, now)
    local n = 0
    for _, span in ipairs(visit.spans or {}) do
        n = n + math.max(0, (span.to or now) - span.from)
    end
    return n
end

-- Whether a run is worth keeping (INS-10): a way drawn on it is, whatever
-- else came of it (traced as it was played: UI/Journey/Left.lua's LiveRun).
local function Kept(visit, now)
    if #(visit.bossesKilled or {}) > 0 then return true end
    if type(visit.route) == "table" and #visit.route > 0 then return true end
    for _, m in ipairs(visit.members or {}) do
        if m.guid ~= visit.me then return true end
    end
    return SecondsInside(visit, now) >= KEEP_SECONDS
end
Instances.Kept = Kept

-- A run ends: at the last time out, and one not worth keeping goes (the
-- route keeps its dungeon segment either way). meta.openVisit is the
-- caller's: a split closes the old run with the new one already open.
local function Finish(visit, now)
    local span = Span(visit)
    if span and not span.to then span.to = now end
    visit.endedAt = span and span.to or now
    visit.pull = nil
    visit.calm, visit.fighting = nil, nil
    if recheck and recheck.id == visit.id then recheck = nil end
    if not Kept(visit, now) then
        ns.db.instances[visit.id] = nil
        ns.Debug("visit %d to %s: not kept (alone, no kill, short)", visit.id, tostring(visit.name))
        return nil
    end
    ns.Touch()
    return visit
end

-- The run is over.
function Instances.Close(now)
    local visit = Instances.Current()
    ns.db.meta.openVisit = nil
    if not visit then return nil end
    return Finish(visit, now or ns.Now())
end

-- In a party or raid instance (INS-6). The same one within GAP of leaving
-- it carries on (INS-7); another one, or a later return, is a new run.
-- `info` is { instanceID, name, instanceType, difficultyID, difficulty }.
function Instances.Enter(info, now)
    now = now or ns.Now()
    local visit = Instances.Current()
    local span = visit and Span(visit)
    if visit and visit.instanceID == info.instanceID then
        if span and not span.to then return visit end
        if span and now - span.to <= GAP then
            -- The group scan that follows (Capture/Instances.lua's Check)
            -- says whether this is the same group (S2). Not when the last
            -- span had to be reopened: there is no re-entry to cut at.
            if #visit.spans < MAX_SPANS then
                visit.spans[#visit.spans + 1] = { from = now }
                recheck = { id = visit.id, at = now }
            else
                span.to = nil
            end
            visit.seen = now
            ns.Touch()
            return visit
        end
    end
    if visit then Instances.Close(now) end

    visit = Instances.New({
        instanceID = info.instanceID, name = info.name, instanceType = info.instanceType,
        difficultyID = info.difficultyID, difficulty = info.difficulty,
        startedAt = now, members = {}, bossesKilled = {}, deaths = 0, wipes = 0,
        spans = { { from = now } }, pulls = {}, deathLog = {}, loot = {}, sessionIds = {},
        bossTotal = ns.Dungeons and ns.Dungeons.BossTotal(info.instanceID, info.difficultyID) or nil,
        seen = now,
    })
    ns.db.meta.openVisit = visit.id
    local session = ns.Sessions.Current and ns.Sessions.Current()
    if session then visit.sessionIds[1] = session.id end
    ns.Touch()
    return visit
end

-- Out of it (a loading screen, a hearth, released as a ghost). `ghost`: the
-- user left dead, so a corpse run follows (INS-32).
function Instances.Leave(now, ghost)
    local visit = Instances.Current()
    local span = visit and Span(visit)
    if not span or span.to then return end
    span.to = now or ns.Now()
    span.ghost = ghost or nil
    visit.endedAt = span.to
    -- A fight does not go on outside: the pause starts here (the time
    -- outside is no time inside, Core/DungeonRun.lua's Inside).
    if visit.fighting then
        visit.fighting, visit.calm = nil, span.to
    end
    ns.Touch()
end

-- The user went into a fight (`on`) or out of it, inside a run. Out of
-- one, the pause starts (visit.calm); into the next, it ends, and is kept
-- (visit.pauses) when it lasted PAUSE.least or more: the time between
-- fights, for Core/DungeonRun.lua's Active (a long wait is not progress
-- along the way). A pause before the run's first fight is not one (no
-- fight before it). Nothing outside a run.
function Instances.Combat(on, now)
    local inside, visit = Instances.Inside()
    if not inside then return end
    now = now or ns.Now()
    if on then
        if visit.fighting then return end
        local calm = visit.calm
        visit.fighting, visit.calm = true, nil
        if calm and now - calm >= PAUSE.least then
            visit.pauses = visit.pauses or {}
            if #visit.pauses < PAUSE.most then visit.pauses[#visit.pauses + 1] = { from = calm, to = now } end
        end
    elseif visit.fighting then
        visit.fighting, visit.calm = nil, now
    end
end

-- Out longer than GAP, or at login: a run left open ends.
function Instances.Expire(now)
    now = now or ns.Now()
    local visit = Instances.Current()
    if not visit then
        ns.db.meta.openVisit = nil
        return
    end
    local span = Span(visit)
    if span and span.to and now - span.to > GAP then Instances.Close(span.to) end
end

-- The user is still inside (run-split S3): stamped by the 30-second ticker
-- and at logout, so a login can tell where the time inside ended. Not a
-- change to the diary, so no Touch.
function Instances.Seen(now)
    local inside, visit = Instances.Inside()
    if inside then visit.seen = now or ns.Now() end
end

-- The first check after loading (run-split S3), before Expire and Enter.
-- A span left open by a logout or a crash ends where the user was last
-- seen inside, when that was more than OFFLINE ago (a /reload is not): the
-- time offline is not time inside, and outside, GAP runs from then. Back
-- in the same dungeon (`info`, as Enter has it), the copy survived: the
-- run carries on with a new span from now, whatever the gap. A run saved
-- before `seen` existed is left as it was.
function Instances.Login(info, now)
    now = now or ns.Now()
    local visit = Instances.Current()
    local span = visit and Span(visit)
    if not span or span.to then return end
    local seen = visit.seen
    if type(seen) ~= "number" or now - seen <= OFFLINE then return end
    seen = math.max(seen, span.from or seen)
    span.to = seen
    visit.endedAt = seen
    if visit.fighting then visit.fighting, visit.calm = nil, seen end
    if info and info.instanceID == visit.instanceID then
        if #visit.spans < MAX_SPANS then
            visit.spans[#visit.spans + 1] = { from = now }
        else
            span.to = nil
        end
        visit.seen = now
    end
    ns.Touch()
end

-- The game reset the instance: the next time in is a new run (INS-8).
function Instances.Reset(now)
    local inside = Instances.Inside()
    if not inside then Instances.Close(now) end
end

-- Who is in the group now, inside (INS-12): `group` is { [guid] = true }
-- for every readable member but the user. New ones join; the missing ones
-- leave, only when the scan was `complete` (a secret GUID is not a leave).
--
-- The first complete scan after a re-entry within GAP (S2): when the run
-- had others with it and none of them is in the group now, this is a new
-- group in a new copy, and the run splits at the re-entry. Only the
-- members who had not left count: a run whose group left it while inside
-- was the user's alone by then, and a re-kill (S1) is its signal.
function Instances.Roster(group, complete, now)
    local inside, visit = Instances.Inside()
    if not inside then return end
    now = now or ns.Now()
    if recheck and (recheck.id ~= visit.id or now - recheck.at > RECHECK) then recheck = nil end
    if recheck and complete then
        local at = recheck.at
        recheck = nil
        -- Only who was there before the re-entry: an incomplete scan in
        -- the window has already let readable newcomers join.
        local others, stayed = false, false
        for _, m in ipairs(visit.members) do
            if m.guid ~= visit.me and not m.left and (m.joined or 0) < at then
                others = true
                if group[m.guid] then stayed = true end
            end
        end
        if others and not stayed then visit = Split(visit, at, now, group) end
    end
    for guid in pairs(group) do
        local m = Member(visit, guid)
        local first, surname = ns.Characters.Name(guid)
        local record = ns.Characters.Get(guid)
        if not m then
            m = { guid = guid, joined = now }
            visit.members[#visit.members + 1] = m
        end
        m.left = nil
        m.first, m.surname = first or m.first, surname or m.surname
        if record then m.class, m.level = record.class or m.class, m.level or record.level end
    end
    if complete then
        for _, m in ipairs(visit.members) do
            if m.guid ~= visit.me and not group[m.guid] and not m.left then m.left = now end
        end
    end
    -- The user is a member too, as in the data model. Their own character
    -- has no record among the characters observed, so read the unit.
    local me = Member(visit, visit.me)
    if not me then
        me = { guid = visit.me, joined = visit.startedAt }
        table.insert(visit.members, 1, me)
    end
    if not me.first then
        local first, surname = ns.Characters.Name(visit.me)
        if not first and UnitName then first = ns.Plain(UnitName("player")) end
        me.first, me.surname = first, surname
        if UnitClass then me.class = me.class or ns.Plain(select(2, UnitClass("player"))) end
        if UnitLevel then me.level = me.level or ns.Plain(UnitLevel("player")) end
    end
    ns.Touch()
end

-- Whether a death or a loot line is one of this run's: the user, or a
-- member who had not left.
local function InRun(visit, guid)
    if guid == ns.ownGUID then return true end
    local m = Member(visit, guid)
    return m ~= nil and not m.left
end

--------------------------------------------------------------------------
-- Pulls and kills (INS-28, INS-29)
--------------------------------------------------------------------------

local function BossName(visit, id, name)
    if name then return name end
    local boss = id and ns.Dungeons and ns.Dungeons.Boss(visit.instanceID, id)
    return boss and boss.name
end

-- One boss, by the pull's id when both have one, else by name. Names can
-- differ between the client and the data (see Killed): the id is the
-- surer of the two.
local function Same(id, name, otherId, otherName)
    if id and otherId then return id == otherId end
    return name ~= nil and name == otherName
end

-- Where a second copy began: the latest re-entry that did not follow a
-- ghost's exit, after `kill`. A corpse run is not a reset: a span begun
-- by running back is the same copy as the one before it, so the cut goes
-- back to the re-entry that began that copy. nil when there is none.
local function CopyStart(visit, killedAt)
    local spans = visit.spans
    for i = #spans, 2, -1 do
        local from = spans[i].from
        if not from or from <= killedAt then return nil end
        if not spans[i - 1].ghost then return from end
    end
    return nil
end

-- The last kill of this boss before `from` (S1), by a pull: its time, or
-- nil. Not a kill only loot told of: an item on two bosses' tables names
-- the first (ns.Dungeons.LootBoss), so the loot may not be that boss's.
local function LastKill(visit, id, name, from)
    local at
    for _, p in ipairs(visit.pulls) do
        if p.killed and p.stop and p.stop < from and Same(id, name, p.id, p.name) then
            if not at or p.stop > at then at = p.stop end
        end
    end
    return at
end

-- A boss cannot die twice in one copy (S1). Pulled, or killed, again after
-- a re-entry when the run killed it before that re-entry: the dungeon was
-- reset while the user was out, and the run splits where the new copy
-- began (CopyStart; failing that, the current span's start). Within one
-- span it is the same kill told twice (ENCOUNTER_END and BOSS_KILL), and
-- nothing changes. Returns the run to record in.
local function Again(visit, id, name, now)
    local span = Span(visit)
    if not (span and span.from) or not (id or name) then return visit end
    local killedAt = LastKill(visit, id, name, span.from)
    if not killedAt then return visit end
    local cut = CopyStart(visit, killedAt) or span.from
    ns.Debug("visit %d to %s: %s again, a new run", visit.id, tostring(visit.name), tostring(name or id))
    return Split(visit, cut, now)
end

-- A boss was pulled. `id` and `name` are nil when the client kept them
-- secret, and `secret` says so.
function Instances.Pull(id, name, secret, now)
    local inside, visit = Instances.Inside()
    if not inside then return nil end
    now = now or ns.Now()
    name = BossName(visit, id, name)
    visit = Again(visit, id, name, now)
    if #visit.pulls >= MAX_PULLS then return nil end
    local pull = { id = id, name = name, start = now, secret = secret or nil }
    visit.pulls[#visit.pulls + 1] = pull
    visit.pull = #visit.pulls
    ns.Touch()
    return pull
end

-- A kill is kept under the client's name: the card prints it. The data may
-- name the same encounter otherwise (3495 is "Infurnus" in the client and
-- "Magmatus" in the data, seen 2026-10-16), so anything that looks a kill
-- up in the data goes by the pull's id (ns.Dungeons.Killed). `dataName` is
-- the data's name, for the wing.
local function Killed(visit, name, now, dataName)
    if not name then return end
    for _, n in ipairs(visit.bossesKilled) do
        if n == name then return end
    end
    visit.bossesKilled[#visit.bossesKilled + 1] = name
    if #visit.bossesKilled == 1 and ns.Dungeons then
        visit.wing = visit.wing or ns.Dungeons.WingOf(visit.instanceID, dataName or name)
        if visit.wing then
            visit.bossTotal = ns.Dungeons.BossTotal(visit.instanceID, visit.difficultyID, visit.wing)
        end
    end
end

-- A pull that ended without a kill is a wipe when at least half the group
-- died in it (MAP-10; ns.DungeonRun.Half). Its deaths are already in.
local function Wiped(visit, pull)
    local index
    for i, p in ipairs(visit.pulls) do
        if p == pull then index = i end
    end
    local n = 0
    for _, d in ipairs(visit.deathLog or {}) do
        if d.pull == index then n = n + 1 end
    end
    return n > 0 and ns.DungeonRun and n >= ns.DungeonRun.Half(visit)
end

-- Whether a kill the run holds is backed by `pulls` or `loot` (one of the
-- two halves of a split): a killed pull under that name, or, for a kill
-- only loot told of, an item off that boss's table.
local function Backed(visit, name, pulls, loot)
    for _, p in ipairs(pulls) do
        if p.killed and p.name == name then return true end
    end
    if not (visit.inferred and visit.inferred[name] and ns.Dungeons) then return false end
    for _, e in ipairs(loot) do
        local boss = ns.Dungeons.LootBoss(visit.instanceID, e.itemID)
        if boss and boss.name == name then return true end
    end
    return false
end

-- Two clears in one run (run-split S1, S2): the run splits at `at`, the
-- re-entry. A new run opens there, through New, with the same dungeon,
-- and takes everything timed at or after it: the spans, the pulls (by
-- start), the deaths, the loot, the rolls, the pauses. The members with
-- the user now come along, joined at the re-entry: `group` ({ [guid] =
-- true }, S2) names them, else everyone who had not left. The drawn route,
-- the sessions, the notes and anything keyed by the run's id stay with
-- the old run, which ends at its last time out and is closed as Close
-- closes one (Kept). The kills, the wipes and the deaths are counted again
-- from what each holds. Returns the new run, open now.
Split = function(visit, at, now, group)
    local fresh = Instances.New({
        me = visit.me,
        instanceID = visit.instanceID, name = visit.name, instanceType = visit.instanceType,
        difficultyID = visit.difficultyID, difficulty = visit.difficulty,
        startedAt = at, members = {}, bossesKilled = {}, deaths = 0, wipes = 0,
        spans = {}, pulls = {}, deathLog = {}, loot = {}, sessionIds = {},
        bossTotal = ns.Dungeons and ns.Dungeons.BossTotal(visit.instanceID, visit.difficultyID) or nil,
    })

    -- Each list in two, in order; `when` is the field that times an entry.
    local function Part(list, when)
        local stay, moved = {}, {}
        for _, x in ipairs(list or {}) do
            if (x[when] or at) >= at then moved[#moved + 1] = x else stay[#stay + 1] = x end
        end
        return stay, moved
    end

    -- The pulls, with where each index went, for the deaths' `pull` and
    -- the open pull.
    local stayIndex, freshIndex = {}, {}
    local stayPulls = {}
    for i, p in ipairs(visit.pulls or {}) do
        if (p.start or at) >= at then
            fresh.pulls[#fresh.pulls + 1] = p
            freshIndex[i] = #fresh.pulls
        else
            stayPulls[#stayPulls + 1] = p
            stayIndex[i] = #stayPulls
        end
    end
    fresh.pull = visit.pull and freshIndex[visit.pull] or nil

    local stayDeaths, movedDeaths = Part(visit.deathLog, "time")
    for _, d in ipairs(stayDeaths) do d.pull = d.pull and stayIndex[d.pull] or nil end
    for _, d in ipairs(movedDeaths) do d.pull = d.pull and freshIndex[d.pull] or nil end

    local stayLoot, movedLoot = Part(visit.loot, "time")
    local staySpans, movedSpans = Part(visit.spans, "from")
    local stayRolls, movedRolls = Part(visit.rolls, "time")
    local stayPauses, movedPauses = Part(visit.pauses, "from")

    -- The kills, in the order they fell: each stays unless only what moved
    -- backs it (a kill after the re-entry of a boss the old run never
    -- killed). One backed by neither (made-up data, a pull past MAX_PULLS)
    -- stays where it was.
    local stayKills = {}
    local inferred = visit.inferred
    for _, name in ipairs(visit.bossesKilled or {}) do
        if not Backed(visit, name, stayPulls, stayLoot) and Backed(visit, name, fresh.pulls, movedLoot) then
            local dataName
            for _, p in ipairs(fresh.pulls) do
                if p.killed and p.name == name and p.id and ns.Dungeons then
                    local boss = ns.Dungeons.Boss(visit.instanceID, p.id)
                    dataName = boss and boss.name
                    break
                end
            end
            Killed(fresh, name, at, dataName)
            if inferred and inferred[name] then
                fresh.inferred = fresh.inferred or {}
                fresh.inferred[name] = inferred[name]
                inferred[name] = nil
            end
        else
            stayKills[#stayKills + 1] = name
        end
    end
    if inferred and next(inferred) == nil then visit.inferred = nil end

    visit.pulls, visit.deathLog, visit.loot, visit.spans = stayPulls, stayDeaths, stayLoot, staySpans
    visit.bossesKilled = stayKills
    fresh.deathLog, fresh.loot, fresh.spans = movedDeaths, movedLoot, movedSpans
    if visit.rolls then
        visit.rolls = stayRolls
        if #movedRolls > 0 then fresh.rolls = movedRolls end
    end
    if visit.pauses then
        visit.pauses = stayPauses
        if #movedPauses > 0 then fresh.pauses = movedPauses end
    end
    -- The run can have reopened its last span at MAX_SPANS; the caller cuts
    -- only at a span's start, so a span always moves. Should none have,
    -- the new run is inside from the cut.
    if #fresh.spans == 0 then fresh.spans[1] = { from = at } end

    -- Who is with the user now. Someone who joined after the re-entry was
    -- never in the old copy: they leave the old run's list.
    local stayMembers = {}
    for _, m in ipairs(visit.members or {}) do
        local mine = m.guid == visit.me
        local along
        if group then along = group[m.guid] else along = not m.left end
        if mine or along then
            fresh.members[#fresh.members + 1] = { guid = m.guid, first = m.first, surname = m.surname,
                class = m.class, role = m.role, level = m.level, joined = math.max(m.joined or at, at) }
        end
        if mine or (m.joined or at) < at then stayMembers[#stayMembers + 1] = m end
    end
    visit.members = stayMembers

    -- The counts, from what each now holds. Deaths past MAX_DEATHS were
    -- counted without a line: they stay with the old run's count.
    fresh.deaths = #movedDeaths
    visit.deaths = math.max((visit.deaths or 0) - #movedDeaths, #stayDeaths)
    for _, v in ipairs({ visit, fresh }) do
        v.wipes = 0
        for _, p in ipairs(v.pulls) do
            if p.stop and not p.killed and Wiped(v, p) then v.wipes = v.wipes + 1 end
        end
    end

    -- What is going on now goes on in the new run.
    -- A calm begun before the cut (out of a fight, then out of the
    -- dungeon) would make a pause across the time outside: it is dropped.
    fresh.fighting = visit.fighting
    fresh.calm = visit.calm and visit.calm >= at and visit.calm or nil
    fresh.seen = now
    local session = ns.Sessions.Current and ns.Sessions.Current()
    if session then fresh.sessionIds[1] = session.id end

    ns.db.meta.openVisit = fresh.id
    Finish(visit, at)
    ns.Touch()
    return fresh
end

-- A pull ended: killed, or not (a wipe, a reset). Matches the open pull,
-- else the last one of that boss, else starts and ends one (a kill the
-- start of which was missed, BOSS_KILL alone).
function Instances.PullEnd(id, name, killed, secret, now)
    local inside, visit = Instances.Inside()
    if not inside then return nil end
    now = now or ns.Now()
    name = BossName(visit, id, name)
    if killed then visit = Again(visit, id, name, now) end
    local pull = visit.pull and visit.pulls[visit.pull]
    if pull and pull.stop then pull = nil end
    if not pull then
        for i = #visit.pulls, 1, -1 do
            local p = visit.pulls[i]
            if (id and p.id == id) or (name and p.name == name) then
                if p.stop and p.killed then return p end
                pull = p
                break
            end
        end
    end
    if not pull then
        pull = Instances.Pull(id, name, secret, now)
        if not pull then return nil end
    end
    pull.stop = now
    pull.killed = killed or nil
    pull.id, pull.name = pull.id or id, pull.name or name
    if secret then pull.secret = true end
    visit.pull = nil
    if killed then
        local boss = pull.id and ns.Dungeons and ns.Dungeons.Boss(visit.instanceID, pull.id)
        Killed(visit, pull.name, now, boss and boss.name)
    elseif Wiped(visit, pull) then
        visit.wipes = (visit.wipes or 0) + 1
    end
    ns.Touch()
    return pull
end

--------------------------------------------------------------------------
-- Deaths (INS-30) and loot (INS-31)
--------------------------------------------------------------------------

-- Whether a boss fight is going on, when the pull events are missing
-- (feasibility report C4: not secret).
local function Fighting()
    local enc = C_InstanceEncounter
    if not (enc and enc.IsEncounterInProgress) then return nil end
    local ok, on = pcall(enc.IsEncounterInProgress)
    return ok and ns.Plain(on) == true or nil
end

-- Someone in the run died. Returns the record, for the killer to be set
-- later, or nil when it is not this run's.
function Instances.Death(guid, killer, now)
    guid = ns.SafeGUID(guid)
    local visit = Instances.Current()
    if not visit or not guid then return nil end
    local span = Span(visit)
    if not span or span.to then return nil end
    if not InRun(visit, guid) then return nil end
    visit.deaths = (visit.deaths or 0) + 1
    if #visit.deathLog >= MAX_DEATHS then return nil end
    local open = visit.pull and visit.pulls[visit.pull]
    local death = { guid = guid, time = now or ns.Now(), killer = killer,
        pull = open and not open.stop and visit.pull or nil,
        fight = (not (open and not open.stop) and Fighting()) or nil }
    visit.deathLog[#visit.deathLog + 1] = death
    ns.Touch()
    return death
end

function Instances.SetKiller(death, killer)
    if not death or not killer then return end
    death.killer = killer
    ns.Touch()
end

-- Someone in the run got an item.
function Instances.Loot(guid, link, now)
    guid = ns.SafeGUID(guid)
    local inside, visit = Instances.Inside()
    if not inside or not guid or type(link) ~= "string" then return nil end
    if not InRun(visit, guid) or #visit.loot >= MAX_LOOT then return nil end
    local itemID = tonumber(link:match("item:(%d+)"))
    local entry = { guid = guid, item = link, itemID = itemID, time = now or ns.Now() }
    visit.loot[#visit.loot + 1] = entry
    -- Loot off a boss's table proves the kill, also one the pull events
    -- missed (a loading screen, a /reload in the fight): MAP-16. Loot off
    -- a boss the run already killed never splits it (S1 is the pulls'):
    -- a corpse is looted late, after a ghost run back in or by a slow
    -- master looter, so its line proves nothing about the copy.
    local boss = ns.Dungeons and ns.Dungeons.LootBoss(visit.instanceID, itemID)
    if boss and not ns.Dungeons.IsTrash(boss) then
        local known
        for _, n in ipairs(visit.bossesKilled) do
            if n == boss.name then known = true end
        end
        for _, p in ipairs(visit.pulls) do
            if p.killed and p.id == boss.id then known = true end
        end
        if not known then
            Killed(visit, boss.name, entry.time)
            visit.inferred = visit.inferred or {}
            visit.inferred[boss.name] = "loot"
        end
    end
    ns.Touch()
    return entry
end

--------------------------------------------------------------------------
-- Rolls (pass B, untested in the client: .claude/dungeon-visits-prd.md)
--------------------------------------------------------------------------

-- Two reports of one drop without a shared key (the chat's loot history
-- id, the history's own) are one drop when the same item comes this close.
local ROLL_MERGE = 120

-- The drop `key` of `link`: its record, made when new. The chat keys a
-- drop by its loot history id (a number), the loot history by its own
-- (a string, kept as `hkey`); a drop one told of is matched to the
-- other's by its item and time.
local function Drop(visit, key, link, itemID, now)
    visit.rolls = visit.rolls or {}
    local field = type(key) == "string" and "hkey" or "key"
    for _, drop in ipairs(visit.rolls) do
        if key ~= nil and drop[field] == key then return drop end
    end
    for _, drop in ipairs(visit.rolls) do
        if drop.itemID == itemID and math.abs((drop.time or 0) - now) <= ROLL_MERGE
            and (key == nil or drop[field] == nil) then
            drop[field] = drop[field] or key
            return drop
        end
    end
    if #visit.rolls >= MAX_ROLLS then return nil end
    local drop = { item = link, itemID = itemID, time = now, need = {} }
    drop[field] = key
    visit.rolls[#visit.rolls + 1] = drop
    return drop
end

-- What the client said about a roll on a drop in the run. `what` is
-- { guid, need (they chose Need), roll (their number, when said), won }:
-- a Need choice, a Need roll, a winner (with their roll and whether it
-- was Need, when said). Only the user's and the members' rolls are kept,
-- and only Need counts (the user's rule): a Greed winner is kept as the
-- winner, its roll not. Returns the drop's record.
function Instances.Roll(key, link, what, now)
    local inside, visit = Instances.Inside()
    if not inside or type(link) ~= "string" or type(what) ~= "table" then return nil end
    local guid = ns.SafeGUID(what.guid)
    if not guid or not InRun(visit, guid) then return nil end
    now = now or ns.Now()
    local itemID = tonumber(link:match("item:(%d+)"))
    local drop = Drop(visit, key, link, itemID, now)
    if not drop then return nil end
    if what.need then
        local roll = tonumber(what.roll)
        local had = drop.need[guid]
        drop.need[guid] = roll or (type(had) == "number" and had) or true
    end
    if what.won then
        drop.winner = guid
        drop.winNeed = what.need or nil
        if what.need and tonumber(what.roll) then drop.winRoll = tonumber(what.roll) end
    end
    ns.Touch()
    return drop
end

--------------------------------------------------------------------------
-- Forgetting
--------------------------------------------------------------------------

-- PRV-3: a visit's member list holds names, so a forgotten person leaves
-- it, with their deaths and their loot (the player's notes on its map keep
-- the name as written, the link gone: Core/RunNotes.lua). The visit itself stays: it is the
-- user's history, and the other members'. nil forgets every visit.
function Instances.Forget(guid)
    if guid == nil then
        wipe(ns.db.instances)
        ns.db.meta.openVisit = nil
        return
    end
    for _, visit in pairs(ns.db.instances) do
        for _, list in ipairs({ visit.members or {}, visit.deathLog or {}, visit.loot or {} }) do
            for i = #list, 1, -1 do
                if list[i].guid == guid then table.remove(list, i) end
            end
        end
        for _, drop in ipairs(visit.rolls or {}) do
            if drop.need then drop.need[guid] = nil end
            if drop.winner == guid then drop.winner, drop.winRoll, drop.winNeed = nil, nil, nil end
        end
        -- The player's notes on its map keep the name and lose the link.
        if ns.RunNotes then ns.RunNotes.Forget(visit, guid) end
    end
end
ns.RegisterStore("instances", Instances.Forget)
