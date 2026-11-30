-- Battleground capture, the 30 Nov 2026 round (Capture/Matches.lua,
-- Core/Matches.lua; .claude/features/battlegrounds.md, Jan's round of
-- 30 Nov): who killed you is never you (the recap lists your own damage
-- too); the enemies who died nameless outlive the match's close and are
-- named once, on the way out of the instance; your own hall learned as the
-- client names it (before the gates, or back to life away from a base) and
-- written as a place in `where`; everyone on the final board kept as a
-- sighting, one zone-only row a player at the match's end, and once at
-- login for matches closed before that existed. Invented names only.

local T = ...
local mock, F = T.mock, T.F
local Section, Check, Eq = T.Section, T.Check, T.Eq
local ns = T.Boot()
local Matches = ns.Matches
local DAY = T.DAY

local SELF = F.SELF

-- The client's PvP state, as tests/matches.lua mocks it (Enum.PvPMatchState
-- from Blizzard's generated docs: Waiting 1, StartUp 2, Engaged 3).
local board, secret = {}, true
local function S(v) if secret and v ~= nil then return mock.secret(v) end return v end
_G.Enum = _G.Enum or {}
Enum.PvPMatchState = { Inactive = 0, Waiting = 1, StartUp = 2, Engaged = 3, PostRound = 4, Complete = 5 }
local matchState = 3
local winnerNow
_G.C_PvP = {
    GetScoreInfo = function(i)
        local r = board[i]
        if not r then return nil end
        return { name = r.name, faction = r.faction, raceName = r.race, classToken = r.class,
            guid = S(r.guid), killingBlows = S(1), honorableKills = S(5), deaths = S(1),
            damageDone = S(1000), healingDone = S(0), stats = {} }
    end,
    GetActiveMatchState = function() return matchState end,
    GetActiveMatchWinner = function() return winnerNow end,
    GetActiveMatchDuration = function() return 0 end,
}
_G.GetNumBattlefieldScores = function() return #board end
_G.RequestBattlefieldScoreData = function() end

-- The damage meter (probe rounds 2-4 and the Arathi probe, 13 Nov 2026):
-- numbered sessions; per session and type its sources. An enemy's name is
-- secret in a match.
local sessions, sources = {}, {}
_G.C_DamageMeter = {
    GetAvailableCombatSessions = function() return sessions end,
    GetCombatSessionFromID = function(id, kind) return { combatSources = (sources[id] or {})[kind] or {} } end,
}
local recaps = {}
local newest
_G.C_DeathRecap = { GetRecapEvents = function(id) return recaps[id or newest] or {} end }

-- Arathi's five bases by their area POIs (neutral: id - 1), named in
-- another client language, as the probe's client would.
local NAMES = { "Ställe", "Schmiede", "Sägewerk", "Goldmine", "Hof" }
local pois, info = {}, {}
for b, base in ipairs(Matches.BASES) do
    pois[b] = base.poi - 1
    for o = -1, 3 do info[base.poi + o] = { name = NAMES[b] } end
end
_G.C_AreaPoiInfo = {
    GetAreaPOIForMap = function() return pois end,
    GetAreaPOIInfo = function(_, id) return info[id] end,
}
local DEN = "Höhle der Entweiher"   -- the Horde's hall, as this client names it

local function Enter(id, name, state)
    mock.inInstance, mock.instanceType, mock.instanceName, mock.instanceID = true, "pvp", name, id
    mock.zone = name
    matchState = state or 3
    mock.fire("ZONE_CHANGED_NEW_AREA")
    return Matches.Current()
end

local function Out(event)
    mock.inInstance, mock.instanceType, mock.instanceName, mock.instanceID = false, "party", "The Deadmines", 36
    mock.zone, mock.subZone = "Orgrimmar", ""
    matchState = 0
    if event == "world" then
        mock.fire("PLAYER_ENTERING_WORLD", false, false)
        mock.RunTimers()
    else
        mock.fire("ZONE_CHANGED_NEW_AREA")
    end
end

-- The end: the board readable, the match closed by its sweep.
local function End(rows, winner)
    board, secret = rows, false
    winnerNow = winner or 0
    matchState = 5
    mock.fire("PVP_MATCH_COMPLETE", winnerNow, 600)
    for _ = 1, 3 do mock.RunTimers() end
end

local function Last(list) return list[#list] end

T.BlankDiary()
mock.now = 1794069000
mock.zone = "Orgrimmar"
mock.SetUnit("player", SELF)
mock.fire("PLAYER_ENTERING_WORLD", true, false)
mock.RunTimers()
-- (BlankDiary leaves characters alone, but nothing has written the user's
-- own record yet: it is written as the client shows the player)
ns.Characters.ObserveUnit("player")
local OWN = ns.JoinName(ns.Characters.Name(SELF.guid))
Check(OWN, "setup: the user's own record has no name")

--------------------------------------------------------------------------
Section("who killed you is never you")

do
    local m = Enter(529, "Arathi Basin")
    Check(m, "setup: no match")
    local HESK = "Player-1-0000000A"
    local function Die(events)
        mock.fire("PLAYER_REGEN_DISABLED")
        mock.fire("PLAYER_REGEN_ENABLED")
        newest = 900 + #m.deaths
        recaps[newest] = events
        mock.dead = true
        mock.fire("PLAYER_DEAD")
        mock.RunTimers()
        mock.dead = false
    end
    -- Hesk's blow, then a tick of your own that the recap lists after it.
    Die({ { overkill = 0, sourceName = "Hesk Morrow", sourceGUID = HESK },
        { overkill = 12, sourceName = "Hesk Morrow", sourceGUID = HESK },
        { overkill = 3, sourceName = OWN, sourceGUID = SELF.guid } })
    Eq(#m.deaths, 1, "setup: the death not kept")
    Eq(m.killers and m.killers[1], "Hesk Morrow", "your own tick taken for the killer")
    -- Only your own overkill: no killer, and you are not among who was in on it.
    Die({ { overkill = 0, sourceName = "Hesk Morrow", sourceGUID = HESK },
        { overkill = 40, sourceName = OWN, sourceGUID = SELF.guid } })
    Eq(#m.deaths, 2, "setup: the second death not kept")
    Eq(m.killers and m.killers[2], nil, "a self-inflicted overkill saved you as your own killer")
    Eq(Matches.Killer(m, 2), nil, "Matches.Killer names you")
    local refs = {}
    for r in ((m.against and m.against[2]) or ""):gmatch("[^,]+") do refs[#refs + 1] = Matches.RefName(m, r) end
    Eq(table.concat(refs, ","), "Hesk Morrow", "who was in on it, without you")

    -- A record saved before the fix: your own name, or an emptied name.
    local saved = { me = SELF.guid, killers = { OWN, "", "Hesk Morrow" } }
    Eq(Matches.Killer(saved, 1), nil, "a saved self-kill read back as your killer")
    Eq(Matches.Killer(saved, 2), nil, "an emptied killer read back as a name")
    Eq(Matches.Killer(saved, 3), "Hesk Morrow", "a real killer lost")
    Out()
end

--------------------------------------------------------------------------
Section("the nameless enemy dead: kept past the close, named on the way out, one try")

local LINNET, VAREK = "Player-4620-00C0FFE1", "Player-4620-00C0FFE2"
local function Board()
    return {
        { name = OWN, guid = SELF.guid, faction = 0, class = "WARRIOR", race = "Tauren" },
        { name = "Linnet Coldmere", guid = LINNET, faction = 0, class = "PRIEST", race = "Troll" },
        { name = "Varek Dunmoor-ClassicBetaPvE", guid = VAREK, faction = 1, class = "MAGE", race = "Gnome" },
        { name = "Romulus Lupa", guid = F.HOSTILE.guid, faction = 1, class = "ROGUE", race = "Human" },
    }
end

-- One fight in a match: your death and an enemy's, the enemy's name secret.
local function Fight(m, id, enemyName)
    sessions[#sessions + 1] = { sessionID = id, durationSeconds = 10 }
    sources[id] = { [0] = {}, [9] = {
        { name = OWN, isLocalPlayer = true, deathTimeSeconds = 3, deathRecapID = id * 10 + 1 },
        { name = mock.secret(enemyName), classFilename = "MAGE", factionGroup = 1, sourceDisplayType = 2,
            deathTimeSeconds = 6, deathRecapID = id * 10 + 2 } } }
    recaps[id * 10 + 1] = { { overkill = 30, sourceName = "Hesk Morrow", sourceGUID = "Player-1-0000000A" } }
    recaps[id * 10 + 2] = { { overkill = 15, sourceName = "Ilsa Venn", sourceGUID = "Player-1-0000000D" } }
    ns._test.MatchWalk(m)
    return sources[id][9][2]
end

local mA, endA
do
    mock.now = mock.now + 3600
    mA = Enter(529, "Arathi Basin")
    Check(mA and mA.meter, "setup: no meter place at the open")
    local enemy = Fight(mA, 41, "Wenna Coldbrook")
    Eq(#Matches.Fights(mA), 1, "setup: the fight not written")
    Eq(mA.meter.unnamed and #mA.meter.unnamed, 1, "setup: the nameless death not kept to be named")
    -- (Romulus seen in the match, half an hour before the end: his row)
    ns.Characters.Observe(F.HOSTILE.guid, { first = "Romulus", surname = "Lupa", faction = "Alliance" })
    mock.now = mock.now + 600
    endA = mock.now
    rawset(ns.db.sightings, F.HOSTILE.guid, { { time = endA - 1800, me = ns.ownGUID, zone = "Arathi Basin",
        hostile = true, src = "plate" } })
    End(Board())
    Eq(mA.state, "complete", "setup: the match did not close with its board")
    Eq(mA.meter, nil, "the meter's state kept past the close")
    Eq(mA.unnamed and #mA.unnamed, 1, "the nameless death not kept past the close")
    -- Plain now (in the client: only outside), but still inside: not tried.
    enemy.name = "Wenna Coldbrook"
    mock.fire("ZONE_CHANGED_NEW_AREA")
    Eq(mA.unnamed and #mA.unnamed, 1, "named, or dropped, while still inside")
    Eq(Matches.Fights(mA)[1].deaths[2].who, "", "named while still inside")
    -- Out, by the world-entry check (a loading screen fires
    -- PLAYER_ENTERING_WORLD, not always ZONE_CHANGED_NEW_AREA).
    Out("world")
    Eq(mA.unnamed, nil, "the nameless list kept after its try")
    Eq(Matches.RefName(mA, Matches.Fights(mA)[1].deaths[2].who), "Wenna Coldbrook", "not named on the way out")
end

do
    mock.now = mock.now + 3600
    local m = Enter(529, "Arathi Basin")
    Fight(m, 42, "Grimble Oakhurst")   -- stays secret: the meter lost it
    mock.now = mock.now + 600
    End({ { name = OWN, guid = SELF.guid, faction = 0 } })
    Eq(m.unnamed and #m.unnamed, 1, "setup: the nameless death not kept")
    Out()
    Eq(m.unnamed, nil, "a nameless death kept after its one try")
    Eq(Matches.Fights(m)[1].deaths[2].who, "", "named from nothing")
    Out("world")
    Eq(Matches.Fights(m)[1].deaths[2].who, "", "a second try")
end

--------------------------------------------------------------------------
Section("the board's people as sightings, at the close")

-- A person's rows from match A: up to its end. (The match after it, an hour
-- later, may sight the same people again, 70 min on: a row of its own.)
local function RowsOfA(guid)
    local out = {}
    for _, r in ipairs(ns.Sightings.For(guid)) do
        if r.time and r.time <= endA and r.time >= endA - 3600 then out[#out + 1] = r end
    end
    return out
end

do
    local m = mA
    Eq(m.boardSeen, true, "the match not marked as sighted")
    local lin, var = ns.Characters.Get(LINNET), ns.Characters.Get(VAREK)
    Check(lin and var, "a board player has no record")
    Eq(ns.JoinName(ns.Characters.Name(VAREK)), "Varek Dunmoor", "the name from the board (the realm off)")
    Eq(var and var.faction, "Alliance", "the faction from the board's side")
    Eq(lin and lin.faction, "Horde", "a teammate's faction")
    Eq(var and var.class, "MAGE", "the class from the board")
    for _, x in ipairs({ { LINNET, nil, "a teammate" }, { VAREK, true, "an enemy" } }) do
        local rows = RowsOfA(x[1])
        Eq(#rows, 1, x[3] .. ": not one row")
        local r = rows[1] or {}
        Eq(r.src, "board", x[3] .. ": the row's source")
        Eq(r.time, endA, x[3] .. ": not timed at the match's end")
        Eq(r.zone, "Arathi Basin", x[3] .. ": the battleground's name as the zone")
        Check(r.mapID == nil and r.x == nil and r.y == nil and r.subZone == nil, x[3] .. ": placed past the zone")
        Eq(r.hostile, x[2], x[3] .. ": hostile")
        Eq(r.me, ns.ownGUID, x[3] .. ": whose sighting")
    end
    -- The record's last seen follows the board's row (SeenFromSightings):
    -- the battleground, at its end (or the later match's, an hour on,
    -- where its board sighted them again).
    local seen = var and var.seen
    Eq(seen and seen.zone, "Arathi Basin", "an enemy's last seen not the battleground")
    Check(seen and seen.time and seen.time >= endA, "an enemy's last seen from before the match's end")
    -- Romulus's row of the same place within the hour holds the board's.
    local rom = RowsOfA(F.HOSTILE.guid)
    Eq(#rom, 1, "a same-zone row within the hour not folded into")
    Eq(rom[1] and rom[1].src, "plate", "the row there taken over")
    Eq(rom[1] and rom[1].time, endA - 1800, "the row there moved")
    -- Never you.
    for _, r in ipairs(ns.Sightings.For(SELF.guid)) do Check(r.src ~= "board", "you sighted on your own board") end
    -- Once a match.
    Eq(ns._test.MatchBoardSightings(m), 0, "the board sighted twice")
    Eq(#RowsOfA(LINNET), 1, "a second row from the same board")
end

--------------------------------------------------------------------------
Section("sightings off: nothing written, the match marked")

local OFF1, OFF2 = "Player-4620-00C0FFE3", "Player-4620-00C0FFE4"
do
    ns.db.settings.detectSightings = false
    mock.now = mock.now + 3600
    local m = Enter(489, "Warsong Gulch")
    mock.now = mock.now + 600
    End({ { name = OWN, guid = SELF.guid, faction = 0 },
        { name = "Hollis Larkspur", guid = OFF1, faction = 0, class = "DRUID" },
        { name = "Briony Greyhill", guid = OFF2, faction = 1, class = "HUNTER" } })
    Out()
    Eq(m.state, "complete", "setup: the match did not close")
    Eq(m.boardSeen, true, "a match closed with sightings off not marked")
    Eq(ns.Characters.Get(OFF1), nil, "a record made with sightings off")
    Eq(#ns.Sightings.For(OFF2), 0, "a row written with sightings off")
    ns.db.settings.detectSightings = true
    ns._test.MatchBoardBackfill()
    for _ = 1, 10 do mock.RunTimers() end
    Eq(#ns.Sightings.For(OFF2), 0, "a match closed with sightings off written later")
end

--------------------------------------------------------------------------
Section("the backfill: closed matches inside the buffer, once, this character's, whole boards")

do
    local now = mock.now
    local P = {}
    for i = 1, 6 do P[i] = ("Player-4620-00D0D0%02d"):format(i) end
    local NAMES6 = { "Tobin Ashgrove", "Sorrel Kettleby", "Wildis Fernhollow", "Osrold Mossbank", "Vedis Juniper",
        "Haldis Oakhurst" }
    local function Made(fields, who)
        local m = Matches.New(fields)
        m.players[1] = Matches.Pack({ guid = SELF.guid, name = OWN, side = 0 })
        m.players[2] = Matches.Pack({ guid = P[who], name = NAMES6[who], side = 1, class = "ROGUE" })
        return m
    end
    local ended = now - 2 * DAY
    local function Fields(extra)
        local f = { map = 489, mapName = "Warsong Gulch", faction = 0, startedAt = ended - 900, endedAt = ended,
            duration = 900, state = "complete", board = true }
        for k, v in pairs(extra or {}) do f[k] = v end
        return f
    end
    local m1 = Made(Fields(), 1)
    m1.players[3] = Matches.Pack({ guid = P[2], name = NAMES6[2], side = 0, class = "PALADIN" })
    -- Sorrel known already, seen since: the backfill leaves the record alone.
    ns.Characters.Observe(P[2], { first = "Sorrel", surname = "Kettleby", faction = "Horde" })
    local sorrel = ns.Characters.Get(P[2])
    local seenBefore, firstBefore = sorrel.lastSeen, sorrel.firstSeen
    Made(Fields({ rolled = true }), 3)
    Made(Fields({ me = "Player-4707-0ABCDE99" }), 4)
    Made(Fields({ startedAt = now - 40 * DAY - 900, endedAt = now - 40 * DAY }), 5)
    Made(Fields({ state = "noboard", board = nil }), 6)

    ns._test.MatchBoardBackfill()
    for _ = 1, 10 do mock.RunTimers() end
    Eq(m1.boardSeen, true, "a closed match inside the buffer not backfilled")
    local tobin = ns.Characters.Get(P[1])
    Check(tobin, "the backfill made no record")
    Eq(tobin and tobin.firstSeen, ended, "a backfilled record not dated at the match's end")
    Eq(tobin and tobin.lastSeen, ended, "a backfilled record seen now")
    local rows = ns.Sightings.For(P[1])
    Eq(#rows, 1, "the backfill's row")
    Eq(rows[1] and rows[1].time, ended, "the backfilled row not at the match's end")
    Eq(rows[1] and rows[1].hostile, true, "the other side not hostile")
    Eq(rows[1] and rows[1].src, "board", "the backfilled row's source")
    Eq(sorrel.lastSeen, seenBefore, "a record's lastSeen moved back by the backfill")
    Eq(sorrel.firstSeen, firstBefore, "a record's firstSeen moved by the backfill")
    Eq(#ns.Sightings.For(P[2]), 1, "a known player's backfilled row")
    Eq(ns.Sightings.For(P[2])[1] and ns.Sightings.For(P[2])[1].hostile, nil, "a teammate backfilled hostile")
    for i = 3, 6 do
        Eq(#ns.Sightings.For(P[i]), 0, "backfilled from a match it must not touch: " .. NAMES6[i])
        Eq(ns.Characters.Get(P[i]), nil, "a record from a match it must not touch: " .. NAMES6[i])
    end
    -- Once: the rows gone, a second backfill does not bring them back.
    rawset(ns.db.sightings, P[1], nil)
    ns._test.MatchBoardBackfill()
    for _ = 1, 10 do mock.RunTimers() end
    Eq(#ns.Sightings.For(P[1]), 0, "a match backfilled twice")
end

--------------------------------------------------------------------------
Section("your hall: before the gates")

local function Fresh(state)
    Out()
    mock.now = mock.now + 3600
    mock.subZone = ""
    return Enter(529, "Arathi Basin", state)
end
local function At(sub)
    mock.subZone = sub
    mock.fire("ZONE_CHANGED")
end
local function WhereB(m)
    local w = Last(Matches.Wheres(m))
    return w and w.b
end

Eq(Matches.HallCode(0), 7, "the Horde's hall code")
Eq(Matches.HallCode(1), 6, "the Alliance's hall code")
for _, state in ipairs({ Enum.PvPMatchState.Waiting, Enum.PvPMatchState.StartUp }) do
    local m = Fresh(state)
    Eq(m.t0, nil, "setup: the gates read open")
    At(DEN)
    Eq(m.hall, DEN, "the hall not learned before the gates, state " .. state)
    Eq(WhereB(m), 7, "the Horde's hall not written as 7")
    -- Then the gates, a base, and back at the hall.
    Matches.Began(m)
    At("Hof")
    Eq(WhereB(m), 5, "the Farm")
    At(DEN)
    Eq(WhereB(m), 7, "back in the hall")
end
do
    local m = Fresh(Enum.PvPMatchState.Engaged)
    At(DEN)
    Eq(m.hall, nil, "learned in a match already under way (a late join)")
    m = Fresh(Enum.PvPMatchState.Waiting)
    Matches.Began(m)
    At(DEN)
    Eq(m.hall, nil, "learned with the gates read open")
    for _, x in ipairs({ { "", "an empty subzone" }, { "Hof", "a base's name" }, { "Arathi Basin", "the map's name" },
        { mock.secret(DEN), "a secret" } }) do
        m = Fresh(Enum.PvPMatchState.Waiting)
        At(x[1])
        Eq(m.hall, nil, "learned from " .. x[2])
    end
end

--------------------------------------------------------------------------
Section("your hall: back to life away from a base")

do
    local m = Fresh(Enum.PvPMatchState.Engaged)
    Matches.Began(m)
    -- Four of the five bases' names known: a graveyard by the fifth could
    -- pass for the hall.
    local farm = {}
    for o = -1, 3 do farm[o] = info[Matches.BASES[5].poi + o] info[Matches.BASES[5].poi + o] = nil end
    mock.subZone = DEN
    mock.fire("PLAYER_UNGHOST")
    Eq(m.hall, nil, "learned with a base's name unknown")
    for o = -1, 3 do info[Matches.BASES[5].poi + o] = farm[o] end
    -- Still dead (a ghost running back).
    mock.ghost = true
    mock.fire("PLAYER_UNGHOST")
    Eq(m.hall, nil, "learned while dead")
    mock.ghost = false
    -- Dead or not, unreadable.
    mock.dead = mock.secret(false)
    mock.fire("PLAYER_ALIVE")
    Eq(m.hall, nil, "learned on a secret reading of alive")
    mock.dead = false
    -- Back to life at a base's graveyard.
    mock.subZone = "Schmiede"
    mock.fire("PLAYER_ALIVE")
    Eq(m.hall, nil, "a base's name taken for the hall")
    mock.subZone = DEN
    mock.fire("PLAYER_UNGHOST")
    Eq(m.hall, DEN, "the hall not learned back to life")
    Eq(WhereB(m), 7, "where not read again at once")

    m = Fresh(Enum.PvPMatchState.Engaged)
    Matches.Began(m)
    mock.subZone = DEN
    mock.fire("PLAYER_ALIVE")
    Eq(m.hall, DEN, "PLAYER_ALIVE reading alive does not learn the hall")
    Out()
end

--------------------------------------------------------------------------
Section("your blow on an enemy: the recap names you by your own GUID")

-- The recap of an enemy's death you dealt the overkill to lists you, by
-- your GUID, as its source: that is your killing blow (Matches.Blows,
-- killer "0"). Skipping your own GUID belongs to your own deaths only.
do
    mock.now = mock.now + 3600
    local m = Enter(529, "Arathi Basin")
    sessions[#sessions + 1] = { sessionID = 60, durationSeconds = 10 }
    sources[60] = { [0] = {}, [9] = {
        { name = "Ilsa Venn", classFilename = "MAGE", factionGroup = 1, sourceDisplayType = 2,
            deathTimeSeconds = 6, deathRecapID = 601 } } }
    recaps[601] = { { overkill = 0, sourceName = "Hesk Morrow", sourceGUID = "Player-1-0000000A" },
        { overkill = 22, sourceName = OWN, sourceGUID = SELF.guid } }
    ns._test.MatchWalk(m)
    Eq(#Matches.Fights(m), 1, "setup: the fight not written")
    local blows = Matches.Blows(m)
    Eq(#blows, 1, "your killing blow lost: the recap's own GUID skipped on an enemy's death")
    local d = Matches.Fights(m)[1].deaths[1]
    Eq(d and d.killer, "0", "the enemy's death not killed by you (\"0\")")
    -- Your own death, the overkill your own: no killer, and not a blow.
    newest = 950
    recaps[newest] = { { overkill = 0, sourceName = "Hesk Morrow", sourceGUID = "Player-1-0000000A" },
        { overkill = 7, sourceName = OWN, sourceGUID = SELF.guid } }
    mock.dead = true
    mock.fire("PLAYER_DEAD")
    mock.RunTimers()
    mock.dead = false
    Eq(#m.deaths, 1, "setup: your death not kept")
    Eq(Matches.Killer(m, 1), nil, "your own death names you its killer")
    Check(not (m.killers and m.killers[1] and Matches.SameName(m.killers[1], OWN)), "your own name saved as your killer")
    Eq(#Matches.Blows(m), 1, "your own death counted a blow of yours")
    Out()
end
