-- Run split (.claude/features/run-split.md): a boss killed again after a
-- reset someone else made is a new run (S1), a new group at re-entry is a
-- new run (S2), and the last moment seen inside bounds a span across a
-- logout, a crash or a /reload (S3). Written from the design, not the code:
-- driven through the client's events (Capture/Instances.lua) wherever the
-- client would say it, read back off the saved visits (Core/Instances.lua).
--
-- A relog is the addon loaded again over the same saved tables, as
-- tests/citytrips.lua does it: PLAYER_LOGOUT on the old copy (or not, for a
-- crash), mock.Reset, the saved variables put back, the clock moved, Boot,
-- then PLAYER_ENTERING_WORLD and the timers (the capture checks a moment
-- after entering the world).

local T = ...
local mock, F = T.mock, T.F
local Section, Check, Eq = T.Section, T.Check, T.Eq
local ns, Instances

local MIN, HOUR = 60, 3600
local THANES, THANES_ID = "The Hall of Thanes", 3065
local FALDRIM, PLUNDER = 3493, 3494
-- X and Y: the first group; Z and W: another one. Invented, from fixtures.
local X, Y, Z, W = F.STRANGER, F.GARRICK, F.PUG, F.FRIEND
local ME = F.SELF.guid

-- The loot lines' sentences are globals the mock does not define, and
-- mock.Reset takes them away again at every relog.
local function Strings()
    _G.LOOT_ITEM_SELF = "You receive loot: %s."
    _G.LOOT_ITEM_SELF_MULTIPLE = "You receive loot: %sx%d."
    _G.LOOT_ITEM = "%s receives loot: %s."
    _G.LOOT_ITEM_MULTIPLE = "%s receives loot: %sx%d."
    _G.INSTANCE_RESET_SUCCESS = "%s has been reset."
end

local function Boot()
    ns = T.Boot()
    Instances = ns.Instances
    Strings()
end

-- Blues off no boss's table here: kept as the run's loot, and proving no kill.
local function Link(id, name)
    return ("|cnIQ3:|Hitem:%d::::::::16:1491::::::::|h[%s]|h|r"):format(id, name)
end
local BLUE1 = Link(6337, "Infantry Leggings of the Whale")
local BLUE2 = Link(6339, "Runed Copper Belt of the Owl")
local BLUE3 = Link(6340, "Vanguard Gauntlets of the Bear")

local function In()
    mock.inInstance, mock.instanceName, mock.instanceID = true, THANES, THANES_ID
    mock.fire("ZONE_CHANGED_NEW_AREA")
end
local function Out(ghost)
    mock.ghost = ghost or false
    mock.inInstance = false
    mock.fire("ZONE_CHANGED_NEW_AREA")
    mock.ghost = false
end

-- The party as the client has it now: `members` the readable units,
-- `size` the client's count (the user included) when it says more.
local function Group(members, size)
    for i = 1, 4 do mock.SetUnit("party" .. i, members[i]) end
    mock.groupSize = size or (#members > 0 and #members + 1 or 0)
    mock.fire("GROUP_ROSTER_UPDATE")
end

local function Pull(id, name) mock.fire("ENCOUNTER_START", id, name, 1, 5) end
local function Kill(id, name) mock.fire("ENCOUNTER_END", id, name, 1, 5, 1) end
local function Wipe(id, name) mock.fire("ENCOUNTER_END", id, name, 1, 5, 0) end
local function Died(unit) mock.fire("UNIT_DIED", unit.guid) end
local function MyLoot(link) T.Whisper("CHAT_MSG_LOOT", "You receive loot: " .. link .. ".", "") end
local function TheirLoot(unit, link)
    T.Whisper("CHAT_MSG_LOOT", unit[1] .. " receives loot: " .. link .. ".", unit[1])
end

-- The 30-second ticker the capture shares (ns.Every(30)): the expiry and,
-- with S3, the stamp. The mock records tickers and never runs them.
local function Tick()
    for _, ticker in ipairs(mock.tickers) do
        if ticker.interval == 30 then ticker.fn() end
    end
end

local function Runs()
    local n = 0
    for _ in pairs(ns.db.instances) do n = n + 1 end
    return n
end

local function SecondsInside(visit, now)
    local n = 0
    for _, span in ipairs(visit.spans) do n = n + ((span.to or now) - span.from) end
    return n
end

local function MemberOf(visit, guid)
    for _, m in ipairs(visit.members or {}) do
        if m.guid == guid then return m end
    end
end

local function HasKill(visit, name)
    for _, n in ipairs(visit.bossesKilled) do
        if n == name then return true end
    end
    return false
end

-- Whatever run is open ends, and the user is alone and outside.
local function Fresh()
    Out()
    Group({})
    mock.now = mock.now + 2 * HOUR
    Instances.Expire()
    Check(Instances.Current() == nil, "a run was still open before the next case")
end

-- Logging out (or not, for a crash): the old copy hears PLAYER_LOGOUT.
local function Logout()
    mock.fire("PLAYER_LOGOUT")
end

-- The addon loaded again `after` seconds on, over the same saved tables.
-- `inside`: the client puts the user back in the Hall of Thanes. `reload`:
-- PLAYER_ENTERING_WORLD says a /reload rather than a login.
local function Login(after, inside, reload)
    local saved, savedChar = _G.SocialDiaryDB, _G.SocialDiaryCharDB
    local at = mock.now + after
    mock.Reset()
    _G.SocialDiaryDB, _G.SocialDiaryCharDB = saved, savedChar
    mock.now = at
    if inside then
        mock.inInstance, mock.instanceName, mock.instanceID = true, THANES, THANES_ID
    end
    Boot()
    mock.fire("PLAYER_ENTERING_WORLD", not reload, reload or false)
    mock.RunTimers()
end

Boot()
mock.now = 1792073000
mock.timers = {}
mock.fire("PLAYER_ENTERING_WORLD", true, false)
mock.RunTimers()

--------------------------------------------------------------------------
Section("S1: Faldrim killed again after someone else's reset splits the run at the re-entry")

Group({ X })
In()
local first = Instances.Current()
Check(first ~= nil, "no run opened")
local firstId = first.id
mock.now = mock.now + 5 * MIN
Pull(FALDRIM, "Faldrim Anvilmar")
mock.now = mock.now + 30
Died(X)
mock.now = mock.now + 30
Kill(FALDRIM, "Faldrim Anvilmar")
Eq(#first.bossesKilled, 1, "the first kill")
Eq(first.deathLog[1] and first.deathLog[1].pull, 1, "Bram's death in the first pull")
mock.now = mock.now + MIN
MyLoot(BLUE1)
Eq(#first.loot, 1, "the first run's loot")
Instances.Roll(101, BLUE1, { guid = ME, need = true, roll = 61 })
mock.now = mock.now + 2 * MIN
Out()
local out1 = mock.now

-- Ten minutes out; the group's leader reset it (no line for the user).
mock.now = mock.now + 10 * MIN
In()
local reentry = mock.now
Eq(Instances.Current(), first, "the same group back within the gap split the run before any kill")
Eq(#first.spans, 2, "the re-entry is a second span")

mock.now = mock.now + MIN
MyLoot(BLUE2)
Instances.Roll(102, BLUE2, { guid = ME, need = true, roll = 42 })
-- Two fights a minute apart: a pause between them, after the re-entry.
mock.fire("PLAYER_REGEN_DISABLED")
mock.now = mock.now + 10
mock.fire("PLAYER_REGEN_ENABLED")
mock.now = mock.now + 60
mock.fire("PLAYER_REGEN_DISABLED")
mock.now = mock.now + 10
mock.fire("PLAYER_REGEN_ENABLED")
-- Plunder, a boss the first copy never saw killed: a wipe with Bram dead.
mock.now = mock.now + MIN
Pull(PLUNDER, "Plunder")
mock.now = mock.now + 20
Died(X)
mock.now = mock.now + 20
Wipe(PLUNDER, "Plunder")
Eq(Instances.Current(), first, "a wipe on a boss not yet killed split the run")
-- A death to trash on the way back.
mock.now = mock.now + 2 * MIN
Died(X)
local trashDeathAt = mock.now
-- Faldrim again: this copy is not the first one.
mock.now = mock.now + 2 * MIN
Pull(FALDRIM, "Faldrim Anvilmar")
local second = Instances.Current()
Check(second ~= nil and second ~= first, "pulling a boss the run already killed, after a re-entry, did not split it")
mock.now = mock.now + 30
Died(X)
mock.now = mock.now + 30
Kill(FALDRIM, "Faldrim Anvilmar")
mock.now = mock.now + 30
TheirLoot({ "Bram" }, BLUE3)

-- The old run: what came before the re-entry, closed there.
Eq(ns.db.instances[firstId], first, "the old run was not kept (it had a kill and a group)")
Eq(ns.db.meta.openVisit, second.id, "meta.openVisit is not the new run")
Eq(#first.spans, 1, "the old run kept the span after the re-entry")
Eq(first.spans[1].to, out1, "the old run's span changed its end")
Check(first.endedAt ~= nil and first.endedAt >= out1 and first.endedAt <= reentry,
    "the old run does not end between its last time out and the re-entry")
Eq(#first.pulls, 1, "the old run's pulls")
Eq(first.pulls[1].name, "Faldrim Anvilmar", "the old run's pull")
Eq(first.pulls[1].killed, true, "the old run's kill")
Eq(#first.bossesKilled, 1, "the old run's kills")
Eq(first.bossesKilled[1], "Faldrim Anvilmar", "the old run's kill")
Eq(#first.deathLog, 1, "the old run's deaths")
Eq(first.deathLog[1].pull, 1, "the old run's death no longer points at its Faldrim pull")
Eq(first.deaths, 1, "the old run's death count not recounted")
Eq(first.wipes or 0, 0, "the Plunder wipe stayed with the old run")
Eq(#first.loot, 1, "the old run's loot")
Eq(first.loot[1].itemID, 6337, "the old run's item")
Eq(#(first.rolls or {}), 1, "the old run's rolls")
Eq(first.rolls[1].itemID, 6337, "the old run's roll")
for _, p in ipairs(first.pauses or {}) do
    Check(p.from < reentry, "a pause after the re-entry stayed with the old run")
end

-- The new run: the same dungeon, from the re-entry, with what came after.
Eq(second.instanceID, THANES_ID, "the new run's instanceID")
Eq(second.name, THANES, "the new run's name")
Eq(second.instanceType, "party", "the new run's instanceType")
Eq(second.difficultyID, 1, "the new run's difficultyID")
Eq(second.startedAt, reentry, "the new run does not start at the re-entry")
Eq(#second.spans, 1, "the new run's spans")
Eq(second.spans[1].from, reentry, "the new run's span is not the re-entry's")
Eq(second.spans[1].to, nil, "the new run's span is closed")
Check(Instances.Inside(), "not inside after the split")
Eq(#second.pulls, 2, "the new run's pulls: Plunder's wipe and Faldrim")
Eq(second.pulls[1].name, "Plunder", "the new run's first pull")
Eq(second.pulls[1].killed, nil, "Plunder was a wipe")
Eq(second.pulls[2].name, "Faldrim Anvilmar", "the new run's second pull")
Eq(second.pulls[2].killed, true, "the second Faldrim kill")
Check(second.pulls[1].start >= reentry, "a pull before the re-entry moved")
Eq(#second.bossesKilled, 1, "the new run's kills")
Eq(second.bossesKilled[1], "Faldrim Anvilmar", "the new run's kill")
Eq(second.wipes, 1, "the Plunder wipe is not the new run's")
Eq(#second.deathLog, 3, "the new run's deaths: Plunder's, the trash, Faldrim's")
local plunderDeath, trashDeath, faldrimDeath = second.deathLog[1], second.deathLog[2], second.deathLog[3]
Check(plunderDeath.pull ~= nil and second.pulls[plunderDeath.pull] ~= nil
    and second.pulls[plunderDeath.pull].name == "Plunder", "the death in Plunder's pull was not re-indexed")
Eq(trashDeath.pull, nil, "the trash death got a pull")
Eq(trashDeath.time, trashDeathAt, "the trash death's time")
Check(faldrimDeath.pull ~= nil and second.pulls[faldrimDeath.pull] ~= nil
    and second.pulls[faldrimDeath.pull].name == "Faldrim Anvilmar", "the death in the second Faldrim pull")
Eq(second.deaths, 3, "the new run's death count")
for _, d in ipairs(second.deathLog) do Check(d.time >= reentry, "a death before the re-entry moved") end
Eq(#second.loot, 2, "the new run's loot: the user's blue after the re-entry, Bram's after the kill")
Eq(second.loot[1].itemID, 6339, "the loot after the re-entry")
Eq(second.loot[2].itemID, 6340, "Bram's loot (a member of the new run by name)")
Eq(#(second.rolls or {}), 1, "the new run's rolls")
Eq(second.rolls[1].itemID, 6339, "the roll after the re-entry")
Eq(#(second.pauses or {}), 1, "the pause after the re-entry did not move")
local bram = MemberOf(second, X.guid)
Check(bram ~= nil, "Bram, still in the group, is not in the new run")
Eq(bram and bram.joined, reentry, "Bram's join is not the re-entry")
Eq(bram and bram.left, nil, "Bram left the new run")
Check(MemberOf(second, ME) ~= nil, "the user is not in the new run")
Eq(Runs(), 2, "runs after the split")

--------------------------------------------------------------------------
Section("S1: a kill told by BOSS_KILL alone splits too")

Fresh()
Group({ X })
In()
local a = Instances.Current()
mock.now = mock.now + 5 * MIN
mock.fire("BOSS_KILL", FALDRIM, "Faldrim Anvilmar")
Eq(#a.bossesKilled, 1, "BOSS_KILL alone killed nothing")
mock.now = mock.now + MIN
Out()
mock.now = mock.now + 5 * MIN
In()
local reentryA = mock.now
Eq(Instances.Current(), a, "the re-entry split before any kill")
mock.now = mock.now + 5 * MIN
mock.fire("BOSS_KILL", FALDRIM, "Faldrim Anvilmar")
local b = Instances.Current()
Check(b ~= nil and b ~= a, "a second kill without its pull, after a re-entry, did not split")
Eq(b.startedAt, reentryA, "the new run's start")
Eq(#a.pulls, 1, "the old run's pulls")
Eq(#b.pulls, 1, "the new run's pulls")
Eq(b.pulls[1].killed, true, "the new run's kill")
Eq(#b.bossesKilled, 1, "the new run's kills")
Eq(#a.bossesKilled, 1, "the old run's kills")

--------------------------------------------------------------------------
Section("S1: the same kill told twice in one span is no split")

Fresh()
Group({ X })
In()
local twice = Instances.Current()
local before = Runs()
mock.now = mock.now + 5 * MIN
Pull(FALDRIM, "Faldrim Anvilmar")
mock.now = mock.now + MIN
Kill(FALDRIM, "Faldrim Anvilmar")
mock.fire("BOSS_KILL", FALDRIM, "Faldrim Anvilmar")
mock.now = mock.now + 2
Kill(FALDRIM, "Faldrim Anvilmar")
Eq(Instances.Current(), twice, "a repeated kill event split the run")
Eq(Runs(), before, "a repeated kill event opened a run")
Eq(#twice.pulls, 1, "a repeated kill event counted a pull")
Eq(#twice.bossesKilled, 1, "a repeated kill event counted a kill")

--------------------------------------------------------------------------
Section("S1: a wipe, then the kill, is one run; so is a ghost run between them")

Fresh()
Group({ X })
In()
local tries = Instances.Current()
before = Runs()
mock.now = mock.now + 5 * MIN
Pull(FALDRIM, "Faldrim Anvilmar")
mock.now = mock.now + MIN
Wipe(FALDRIM, "Faldrim Anvilmar")
mock.now = mock.now + 2 * MIN
Pull(FALDRIM, "Faldrim Anvilmar")
mock.now = mock.now + MIN
Kill(FALDRIM, "Faldrim Anvilmar")
Eq(Instances.Current(), tries, "a kill after a wipe split the run")
Eq(#tries.pulls, 2, "the wipe and the kill")
Eq(#tries.bossesKilled, 1, "the kill")

-- Plunder wiped, out as a ghost, back, and killed: never killed before.
mock.now = mock.now + 2 * MIN
Pull(PLUNDER, "Plunder")
mock.now = mock.now + MIN
Wipe(PLUNDER, "Plunder")
mock.now = mock.now + MIN
Out(true)
mock.now = mock.now + 4 * MIN
In()
mock.now = mock.now + 2 * MIN
Pull(PLUNDER, "Plunder")
mock.now = mock.now + MIN
Kill(PLUNDER, "Plunder")
Eq(Instances.Current(), tries, "a kill after a wipe and a ghost run split the run")
Eq(Runs(), before, "a run opened")
Eq(#tries.bossesKilled, 2, "both kills in the one run")

--------------------------------------------------------------------------
Section("S1: the cut is at the re-entry after the old kill, a ghost run after it included")

-- Copy 1 kills Faldrim (span 1). Someone else resets; the user comes back
-- (span 2), kills Plunder, dies and runs back as a ghost (span 3), then
-- kills Faldrim again: the new copy began at span 2, not at span 3.
Fresh()
Group({ X })
In()
local cut = Instances.Current()
mock.now = mock.now + 5 * MIN
Pull(FALDRIM, "Faldrim Anvilmar")
mock.now = mock.now + MIN
Kill(FALDRIM, "Faldrim Anvilmar")
mock.now = mock.now + MIN
Out()
local cutOut1 = mock.now
mock.now = mock.now + 8 * MIN
In()
local cutSpan2 = mock.now
mock.now = mock.now + 3 * MIN
Pull(PLUNDER, "Plunder")
mock.now = mock.now + MIN
Kill(PLUNDER, "Plunder")
Eq(Instances.Current(), cut, "a first kill of Plunder after the re-entry split the run")
mock.now = mock.now + 2 * MIN
mock.dead = true
mock.fire("PLAYER_DEAD")
mock.now = mock.now + 10
Out(true)
mock.dead = false
local cutGhostOut = mock.now
mock.now = mock.now + 4 * MIN
In()
local cutSpan3 = mock.now
Eq(Instances.Current(), cut, "the ghost run back split the run before any kill")
mock.now = mock.now + 3 * MIN
Pull(FALDRIM, "Faldrim Anvilmar")
mock.now = mock.now + MIN
Kill(FALDRIM, "Faldrim Anvilmar")
local cutNew = Instances.Current()
Check(cutNew ~= nil and cutNew ~= cut, "Faldrim killed again, after a re-entry and a ghost run, did not split the run")
Eq(cutNew.startedAt, cutSpan2, "the new run does not start at span 2 (the re-entry after the old kill)")
Eq(#cutNew.spans, 2, "the new run does not hold spans 2 and 3")
Eq(cutNew.spans[1].from, cutSpan2, "the new run's first span is not span 2")
Eq(cutNew.spans[1].to, cutGhostOut, "span 2 lost its end (the ghost's way out)")
Eq(cutNew.spans[1].ghost, true, "span 2 lost its ghost mark")
Eq(cutNew.spans[2].from, cutSpan3, "the new run's second span is not span 3")
Eq(cutNew.spans[2].to, nil, "span 3 is closed")
Eq(#cutNew.bossesKilled, 2, "the new run's kills are not Plunder and Faldrim")
Check(HasKill(cutNew, "Plunder") and HasKill(cutNew, "Faldrim Anvilmar"), "the new run lacks Plunder or Faldrim")
Eq(#cutNew.pulls, 2, "the new run's pulls are not Plunder's and Faldrim's")
Eq(#cutNew.deathLog, 1, "the user's death after span 2 did not move to the new run")
Eq(cutNew.deathLog[1] and cutNew.deathLog[1].guid, ME, "the moved death is not the user's")
Eq(#cut.spans, 1, "the old run kept a span after its re-entry")
Eq(cut.spans[1].to, cutOut1, "the old run's span lost its end")
Eq(#cut.bossesKilled, 1, "the old run kept a kill from the new copy")
Eq(cut.bossesKilled[1], "Faldrim Anvilmar", "the old run's kill is not Faldrim")
Eq(#cut.pulls, 1, "the old run kept a pull from the new copy")
Eq(#cut.deathLog, 0, "the old run kept the user's death in the new copy")

--------------------------------------------------------------------------
Section("S1: a kill told only by its loot never splits")

-- 270227 is on Faldrim Anvilmar's table in the Hall of Thanes (DCF's
-- Data/Loot.lua): its loot line proves the kill (MAP-16), and the kill is
-- marked inferred. A kill no pull saw cannot say which copy it was in, so
-- it never splits the run.
Fresh()
Group({ X })
In()
local guessed = Instances.Current()
before = Runs()
mock.now = mock.now + 5 * MIN
MyLoot(Link(270227, "Anvilmar's Lost Hammer"))
Check(HasKill(guessed, "Faldrim Anvilmar"), "Faldrim's loot did not prove the kill")
Eq(guessed.inferred and guessed.inferred["Faldrim Anvilmar"], "loot", "the kill is not marked inferred")
mock.now = mock.now + MIN
Out()
mock.now = mock.now + 5 * MIN
In()
mock.now = mock.now + 3 * MIN
Pull(FALDRIM, "Faldrim Anvilmar")
mock.now = mock.now + MIN
Kill(FALDRIM, "Faldrim Anvilmar")
Eq(Instances.Current(), guessed, "a kill after a loot-inferred one split the run")
Eq(Runs(), before, "a kill after a loot-inferred one opened a run")
Eq(#guessed.bossesKilled, 1, "Faldrim counted twice in one run")

--------------------------------------------------------------------------
Section("S2: another group at the re-entry is a new run")

Fresh()
Group({ X, Y })
In()
local old = Instances.Current()
mock.now = mock.now + 5 * MIN
Pull(FALDRIM, "Faldrim Anvilmar")
mock.now = mock.now + MIN
Kill(FALDRIM, "Faldrim Anvilmar")
mock.now = mock.now + MIN
Out()
local outOld = mock.now
mock.now = mock.now + 2 * MIN
Group({ Z, W })
mock.now = mock.now + 3 * MIN
In()
local fresh = Instances.Current()
Check(fresh ~= nil and fresh ~= old, "a whole new group back within the gap carried on the run")
Eq(fresh.startedAt, mock.now, "the new group's run does not start at the entry")
Eq(ns.db.meta.openVisit, fresh.id, "meta.openVisit")
Eq(old.endedAt, outOld, "the old run does not end at its last time out")
Eq(ns.db.instances[old.id], old, "the old run (grouped, a kill) was not kept")
Eq(old.spans[#old.spans].to, outOld, "the old run's last span")
Check(MemberOf(fresh, Z.guid) ~= nil and MemberOf(fresh, W.guid) ~= nil, "the new group is not in the new run")
Eq(MemberOf(fresh, X.guid), nil, "the old group's member is in the new run")
Eq(MemberOf(fresh, Y.guid), nil, "the old group's member is in the new run")
Eq(#fresh.bossesKilled, 0, "the new run inherited a kill")

Section("S2: alone before and after is no split at the entry")

Fresh()
In()
local solo = Instances.Current()
mock.now = mock.now + 5 * MIN
Pull(FALDRIM, "Faldrim Anvilmar")
mock.now = mock.now + MIN
Kill(FALDRIM, "Faldrim Anvilmar")
Out()
mock.now = mock.now + 5 * MIN
In()
Eq(Instances.Current(), solo, "alone, back within the gap, split at the entry")
Eq(#solo.spans, 2, "the re-entry's span")

Section("S2: one of the group still there is no split")

Fresh()
Group({ X, Y })
In()
local kept = Instances.Current()
mock.now = mock.now + 5 * MIN
Pull(FALDRIM, "Faldrim Anvilmar")
mock.now = mock.now + MIN
Kill(FALDRIM, "Faldrim Anvilmar")
Out()
Group({ X, Z })
mock.now = mock.now + 5 * MIN
In()
Eq(Instances.Current(), kept, "Bram still in the group, yet the run split")

Section("S2: a scan that could not read everyone is no split")

Fresh()
Group({ X, Y })
In()
local partial = Instances.Current()
mock.now = mock.now + 5 * MIN
Pull(FALDRIM, "Faldrim Anvilmar")
mock.now = mock.now + MIN
Kill(FALDRIM, "Faldrim Anvilmar")
Out()
-- Three in the group by the client's count, one readable.
Group({ Z }, 3)
mock.now = mock.now + 5 * MIN
In()
Eq(Instances.Current(), partial, "an incomplete scan split the run")

-- A member behind a secret GUID: not readable, so not known to be gone.
Fresh()
Group({ X, Y })
In()
local hidden = Instances.Current()
mock.now = mock.now + 5 * MIN
Pull(FALDRIM, "Faldrim Anvilmar")
mock.now = mock.now + MIN
Kill(FALDRIM, "Faldrim Anvilmar")
Out()
Group({ Z, F.Like(W, { guid = mock.secret(W.guid) }) }, 3)
mock.now = mock.now + 5 * MIN
In()
Eq(Instances.Current(), hidden, "a scan with a secret GUID split the run")

--------------------------------------------------------------------------
Section("S2: an incomplete scan at the entry, then a complete one within 10 s: a new run")

Fresh()
Group({ X, Y })
In()
local late = Instances.Current()
mock.now = mock.now + 5 * MIN
Pull(FALDRIM, "Faldrim Anvilmar")
mock.now = mock.now + MIN
Kill(FALDRIM, "Faldrim Anvilmar")
Out()
local lateOut = mock.now
Group({ Z, F.Like(W, { guid = mock.secret(W.guid) }) }, 3)
mock.now = mock.now + 5 * MIN
In()
local lateIn = mock.now
Eq(Instances.Current(), late, "an incomplete scan at the entry split the run")
-- Numa's GUID reads a moment later: the whole group is Norwood and Numa.
mock.now = mock.now + 5
Group({ Z, W })
local lateNew = Instances.Current()
Check(lateNew ~= nil and lateNew ~= late, "a complete scan within 10 s of the entry, nobody of the old group in it, did not split")
Eq(lateNew.startedAt, lateIn, "the new run does not start at the entry")
Eq(late.endedAt, lateOut, "the old run does not end at its last time out")
Check(MemberOf(lateNew, Z.guid) ~= nil and MemberOf(lateNew, W.guid) ~= nil, "the new group is not in the new run")
Eq(MemberOf(late, Z.guid), nil, "Norwood, read by the incomplete scan, stayed in the old run")
Eq(MemberOf(late, W.guid), nil, "Numa stayed in the old run")
Eq(MemberOf(lateNew, X.guid), nil, "the old group's Bram is in the new run")

Section("S2: the complete scan more than 10 s after the entry is no split")

Fresh()
Group({ X, Y })
In()
local slow = Instances.Current()
before = Runs()
mock.now = mock.now + 5 * MIN
Pull(FALDRIM, "Faldrim Anvilmar")
mock.now = mock.now + MIN
Kill(FALDRIM, "Faldrim Anvilmar")
Out()
Group({ Z, F.Like(W, { guid = mock.secret(W.guid) }) }, 3)
mock.now = mock.now + 5 * MIN
In()
mock.now = mock.now + 15
Group({ Z, W })
Eq(Instances.Current(), slow, "a complete scan 15 s after the entry split the run")
Eq(Runs(), before, "a complete scan 15 s after the entry opened a run")

Section("S2: grouped before, alone at the re-entry: a new run (deliberate)")

Fresh()
Group({ X })
In()
local leftBehind = Instances.Current()
mock.now = mock.now + 5 * MIN
Pull(FALDRIM, "Faldrim Anvilmar")
mock.now = mock.now + MIN
Kill(FALDRIM, "Faldrim Anvilmar")
Check(MemberOf(leftBehind, X.guid) ~= nil and MemberOf(leftBehind, X.guid).left == nil, "Bram is not a member who stayed")
Out()
local leftOut = mock.now
Group({})
mock.now = mock.now + 5 * MIN
In()
local alone = Instances.Current()
Check(alone ~= nil and alone ~= leftBehind, "back alone, Bram gone from the group, carried on the run")
Eq(alone.startedAt, mock.now, "the solo run does not start at the entry")
Eq(leftBehind.endedAt, leftOut, "the grouped run does not end at its last time out")
Eq(MemberOf(alone, X.guid), nil, "Bram is in the solo run")

--------------------------------------------------------------------------
Section("S3: the open run is stamped while inside")

Fresh()
In()
local stamped = Instances.Current()
mock.now = mock.now + 30
Tick()
Eq(stamped.seen, mock.now, "the ticker did not stamp the run")
mock.now = mock.now + 30
Tick()
Eq(stamped.seen, mock.now, "the second beat did not stamp the run")
local lastInside = mock.now
mock.now = mock.now + 10
Out()
mock.now = mock.now + 30
Tick()
Check(stamped.seen == nil or stamped.seen <= lastInside + 10, "the ticker stamped the run while outside")
mock.now = mock.now + MIN
In()
mock.now = mock.now + 15
Logout()
Eq(stamped.seen, mock.now, "PLAYER_LOGOUT did not stamp the run")

--------------------------------------------------------------------------
Section("S3: logged out inside, in again outside ten hours later")

-- The logout above left a run open; start clean, from a fresh login.
Login(5, false)
Fresh()
In()
local night = Instances.Current()
local nightId, enteredAt = night.id, mock.now
mock.now = mock.now + 5 * MIN
Pull(FALDRIM, "Faldrim Anvilmar")
mock.now = mock.now + MIN
Kill(FALDRIM, "Faldrim Anvilmar")
mock.now = enteredAt + 20 * MIN
Tick()
mock.now = enteredAt + 21 * MIN
local loggedOut = mock.now
Logout()
Login(10 * HOUR, false)
-- The expiry may come at the login's check or the ticker's next beat
-- (within 30 s in the client); either way it ends at the logout.
Tick()
night = ns.db.instances[nightId]
Check(night ~= nil, "the run (a kill) was not kept")
Eq(#night.spans, 1, "a span opened")
Eq(night.spans[1].to, loggedOut, "the span does not end at the logout")
Eq(night.endedAt, loggedOut, "the run does not end at the logout")
Eq(ns.db.meta.openVisit, nil, "the run is still open ten hours on")
Eq(Instances.Current(), nil, "Current")
Eq(SecondsInside(night, mock.now), 21 * MIN, "the hours offline counted as time inside")

--------------------------------------------------------------------------
Section("S3: a crash: no logout, the last stamp bounds the span")

Fresh()
In()
local crash = Instances.Current()
local crashId, crashIn = crash.id, mock.now
mock.now = mock.now + 5 * MIN
Pull(FALDRIM, "Faldrim Anvilmar")
mock.now = mock.now + MIN
Kill(FALDRIM, "Faldrim Anvilmar")
mock.now = crashIn + 15 * MIN
Tick()
local lastStamp = mock.now
mock.now = mock.now + 25        -- the client fell over before the next beat
Login(2 * HOUR, false)
Tick()
crash = ns.db.instances[crashId]
Check(crash ~= nil, "the crashed run was not kept")
Eq(crash.spans[#crash.spans].to, lastStamp, "the span does not end at the last stamp")
Eq(crash.endedAt, lastStamp, "the run does not end at the last stamp")
Eq(ns.db.meta.openVisit, nil, "the crashed run is still open")

--------------------------------------------------------------------------
Section("S3: a /reload inside closes nothing")

Fresh()
In()
local reloaded = Instances.Current()
local reloadedId = reloaded.id
mock.now = mock.now + 5 * MIN
Tick()
mock.now = mock.now + 10
Logout()                        -- a /reload says PLAYER_LOGOUT too
Login(20, true, true)
reloaded = ns.db.instances[reloadedId]
Eq(ns.db.meta.openVisit, reloadedId, "a /reload ended the run")
Eq(#reloaded.spans, 1, "a /reload opened a span")
Eq(reloaded.spans[1].to, nil, "a /reload closed the span")
Check(Instances.Inside(), "not inside after a /reload")

-- No logout heard, 80 seconds since the last stamp: still a /reload.
Tick()
Login(80, true, true)
reloaded = ns.db.instances[reloadedId]
Eq(ns.db.meta.openVisit, reloadedId, "80 s since the stamp ended the run")
Eq(#reloaded.spans, 1, "80 s since the stamp opened a span")
Eq(reloaded.spans[1].to, nil, "80 s since the stamp closed the span")

--------------------------------------------------------------------------
Section("S3: logged out inside, back inside three hours later: one run")

Fresh()
In()
local back = Instances.Current()
local backId, backIn = back.id, mock.now
mock.now = mock.now + 5 * MIN
Pull(FALDRIM, "Faldrim Anvilmar")
mock.now = mock.now + MIN
Kill(FALDRIM, "Faldrim Anvilmar")
mock.now = backIn + 20 * MIN
Tick()
mock.now = mock.now + 30
local backOut = mock.now
Logout()
Login(3 * HOUR, true)
local backLogin = mock.now
back = ns.db.instances[backId]
Eq(ns.db.meta.openVisit, backId, "back inside after hours is not the same run")
Eq(Instances.Current(), back, "Current")
Eq(#back.spans, 2, "the login inside is not a new span")
Eq(back.spans[1].to, backOut, "the first span does not end at the logout")
Eq(back.spans[2].from, backLogin, "the new span does not start at the login")
Eq(back.spans[2].to, nil, "the new span is closed")
mock.now = mock.now + 10 * MIN
Eq(SecondsInside(back, mock.now), (backOut - backIn) + 10 * MIN, "the offline hours counted as time inside")

--------------------------------------------------------------------------
Section("S3: logged out inside, in outside ten minutes later, back in: the same run")

Fresh()
In()
local walk = Instances.Current()
local walkId = walk.id
mock.now = mock.now + 5 * MIN
Pull(FALDRIM, "Faldrim Anvilmar")
mock.now = mock.now + MIN
Kill(FALDRIM, "Faldrim Anvilmar")
mock.now = mock.now + 2 * MIN
Tick()
local walkOut = mock.now
Logout()
Login(10 * MIN, false)
walk = ns.db.instances[walkId]
Eq(ns.db.meta.openVisit, walkId, "ten minutes away ended the run")
Eq(walk.spans[#walk.spans].to, walkOut, "the span does not end at the logout")
mock.now = walkOut + 15 * MIN
In()
Eq(Instances.Current(), walk, "back in within the gap of the logout is a new run")
Eq(#walk.spans, 2, "back in is a second span")
Eq(walk.spans[2].from, mock.now, "the second span's start")

-- The window counts from the logout, not from the login.
Fresh()
In()
local window = Instances.Current()
local windowId = window.id
mock.now = mock.now + 5 * MIN
Pull(FALDRIM, "Faldrim Anvilmar")
mock.now = mock.now + MIN
Kill(FALDRIM, "Faldrim Anvilmar")
local windowOut = mock.now
Logout()
Login(10 * MIN, false)
mock.now = windowOut + 31 * MIN
Tick()
Eq(ns.db.meta.openVisit, nil, "the window restarted at the login")
Eq(ns.db.instances[windowId].endedAt, windowOut, "the run does not end at the logout")

--------------------------------------------------------------------------
Section("S3: a run saved before the stamp existed behaves as it did")

-- An open run as the build before this change left it at a logout: an
-- open span and no `seen`. Logged in outside ten hours later, the old
-- rules hold: the span ends at the login's check, and the run ends 30
-- minutes after that.
Fresh()
local oldShape = Instances.New({
    instanceID = THANES_ID, name = THANES, instanceType = "party", difficultyID = 1, difficulty = "Normal",
    startedAt = mock.now - 20 * MIN, members = {}, bossesKilled = { "Faldrim Anvilmar" }, deaths = 0, wipes = 0,
    spans = { { from = mock.now - 20 * MIN } }, pulls = {}, deathLog = {}, loot = {}, sessionIds = {},
})
ns.db.meta.openVisit = oldShape.id
local oldShapeId = oldShape.id
Login(10 * HOUR, false)            -- no PLAYER_LOGOUT: the old build stamped nothing
local oldLogin = mock.now
oldShape = ns.db.instances[oldShapeId]
Check(oldShape ~= nil, "the old-shaped run went at the login")
Eq(oldShape.spans[1].to, oldLogin, "the old-shaped run's span does not end at the login check")
Eq(ns.db.meta.openVisit, oldShapeId, "the old-shaped run ended at the login, not 30 minutes after it")
mock.now = oldLogin + 31 * MIN
Tick()
Eq(ns.db.meta.openVisit, nil, "the old-shaped run is still open 31 minutes after the login")
Eq(oldShape.endedAt, oldLogin, "the old-shaped run does not end at the login")

--------------------------------------------------------------------------
Section("unchanged: a ghost run stays one run; a reset line makes a new one")

Fresh()
Group({ X })
In()
local ghost = Instances.Current()
before = Runs()
mock.now = mock.now + 5 * MIN
Pull(FALDRIM, "Faldrim Anvilmar")
mock.now = mock.now + MIN
Kill(FALDRIM, "Faldrim Anvilmar")
mock.now = mock.now + 3 * MIN
Died(X)
Out(true)
mock.now = mock.now + 4 * MIN
In()
Eq(Instances.Current(), ghost, "a ghost run back within the gap is a new run")
mock.now = mock.now + 2 * MIN
Pull(PLUNDER, "Plunder")
mock.now = mock.now + MIN
Kill(PLUNDER, "Plunder")
Eq(Instances.Current(), ghost, "another boss after a ghost run split the run")
Eq(Runs(), before, "a run opened")
Check(HasKill(ghost, "Faldrim Anvilmar") and HasKill(ghost, "Plunder"), "the kills of one run")

mock.now = mock.now + MIN
Out()
mock.fire("CHAT_MSG_SYSTEM", "The Hall of Thanes has been reset.")
Eq(Instances.Current(), nil, "a reset left the run open")
mock.now = mock.now + 2 * MIN
In()
local after = Instances.Current()
Check(after ~= nil and after ~= ghost, "back in after a reset carried on the run")
mock.now = mock.now + 5 * MIN
Pull(FALDRIM, "Faldrim Anvilmar")
mock.now = mock.now + MIN
Kill(FALDRIM, "Faldrim Anvilmar")
Eq(Instances.Current(), after, "the first kill of a run after a reset split it")
Eq(Runs(), before + 1, "runs after the reset")
