-- An Arathi Basin as the player remembers it (Core/ArathiStory.lua;
-- .claude/features/battlegrounds.md, "Arathi Basin view"): /sd testdata's
-- told Arathi (Dev/TestArathi.lua, the probe's second match of 13 Nov 2026
-- with every name invented) read back per base; then capture's Arathi
-- listeners on a made-up match: the POIs, the subzone, the lines, the
-- combat windows, a death's attackers, and a meter session that runs on.
-- Invented names only.

local T = ...
local mock = T.mock
local Section, Check, Eq = T.Section, T.Check, T.Eq
local ns = T.Boot()

local Matches, Story = ns.Matches, ns.ArathiStory
local OWN = "Wren Abbot"

--------------------------------------------------------------------------
Section("the told Arathi, per base")

SlashCmdList.SOCIALDIARY("testdata")
local m
for _, x in ipairs(Matches.All(ns.ownGUID)) do
    if x.map == 529 and x.state == "complete" then m = x end
end
Check(m, "setup: no told Arathi in the test data")
Check(Story.Has(m), "the told Arathi has no story")
local s = Story.Build(m, { own = OWN })
local B = {}
for b, base in ipairs(Matches.BASES) do B[base.key] = s.bases[b] end

Eq(#B.lumbermill.deaths, 7, "deaths at the Lumber Mill")
Eq(#B.blacksmith.deaths, 6, "deaths at the Blacksmith")
Eq(#B.farm.deaths, 3, "deaths at the Farm")
Eq(#s.roads.deaths, 3, "deaths on the roads")
Eq(#B.blacksmith.fights, 9, "fights at the Blacksmith")
Eq(#B.lumbermill.fights, 8, "fights at the Lumber Mill")
-- (The probe placed one fight at the Farm, 1418 s: it began the second
-- the subzone changed; by where you stood it is the road's.)
Eq(#s.roads.fights, 8, "fights on the roads")
Eq(B.blacksmith.dead, 19, "the Alliance's dead at the Blacksmith")
Eq(B.farm.dead, 8, "at the Farm")
Eq(s.roads.dead, 13, "on the roads")
Eq(s.dead, 43, "honour lines that are kills (the 80s are the bonus)")
Eq(s.blows.found, 4, "your blows the meter found")
Eq(s.blows.board, 4, "the board's count")
-- Two at the Blacksmith: Nils (8:45), and the test data's fourth, its
-- victim never named (the probe's meter missed it; made up to show one).
Eq(#B.blacksmith.blows, 2, "blows at the Blacksmith")
Eq(B.blacksmith.blows[1].who, "Nils Broadleaf", "the first one's victim")
Eq(B.blacksmith.blows[2].who, nil, "a victim never named")
Eq(#s.roads.blows, 1, "the road's blow")
Eq(#B.lumbermill.blows, 1, "a blow at the Lumber Mill")

local d = B.farm.deaths[1]
Eq(d.killer, "Odile Crane", "the first death's killer")
Eq(d.n, 5, "five were in on it")

-- Seen while you stood there: the Blacksmith turned Horde at 132 with you
-- in it, the Alliance's assault at 590.
local function Seen(list, kind, t)
    for _, x in ipairs(list) do if x.kind == kind and x.t == t then return x end end
end
local taken = Seen(B.blacksmith.seen, "taken", 132)
Check(taken and taken.side == 0, "the Horde taking the Blacksmith, seen there")
local assault = Seen(B.blacksmith.seen, "assault", 590)
Check(assault and assault.side == 1, "the Alliance's assault on the Blacksmith, seen there")
Eq(assault and assault.who, "Edda Fenwick", "who assaulted it, from the line")
Check(not Seen(B.mine.seen, "taken", 125), "a base turning while you were elsewhere is not seen")
Eq(#B.farm.did + #B.blacksmith.did, 0, "you claimed nothing")

local kinds = {}
for _, x in ipairs(s.strips) do kinds[#kinds + 1] = x.kind end
Eq(table.concat(kinds, ","), "friend,nemesis,revenge,hardest", "the strips, rarest first")
local friend, nemesis, revenge, hardest = s.strips[1], s.strips[2], s.strips[3], s.strips[4]
Eq(friend.name, "Tester Testerson", "the diary person who killed you")
Eq(friend.count, 2, "twice")
Eq(nemesis.name, "Pell Ravensey", "the nemesis")
Eq(nemesis.count, 4, "killed you four times")
Eq(nemesis.there, 9, "there for nine of your deaths")
Eq(Matches.BASES[nemesis.b].key, "lumbermill", "pinned where they killed you most")
Eq(revenge.name, "Nils Broadleaf", "revenge")
Eq(revenge.after, 26, "26 s after they killed you")
Check(revenge.soon, "soon enough to say so")
Eq(Matches.BASES[hardest.b].key, "blacksmith", "where you fought hardest")
Eq(hardest.dead, 19, "its dead")
Check(hardest.won, "you were there when we won")

--------------------------------------------------------------------------
Section("capture: the bases, where you stood, the lines")

do
    local saved = { _G.C_AreaPoiInfo, _G.GetSubZoneText, _G.C_DeathRecap, _G.C_DamageMeter }
    local ME = Matches.Name(ns.NameFromUnit("player"))   -- the recap names you as the client does
    Check(ME, "setup: no player name")
    local pois, info = { 1609, 1614, 1619, 1624, 1629 }, {}
    local NAMES = { "Stalle", "Schmiede", "Sägewerk", "Goldmine", "Hof" }   -- another client language
    for b, base in ipairs(Matches.BASES) do
        for o = -1, 3 do info[base.poi + o] = { name = NAMES[b] } end
    end
    _G.C_AreaPoiInfo = {
        GetAreaPOIForMap = function() return pois end,
        GetAreaPOIInfo = function(_, id) return info[id] end,
    }
    local sub = "Trollbane-Halle"
    _G.GetSubZoneText = function() return sub end
    local match = Matches.Enter({ map = 529, mapName = "Arathi Basin", faction = 0 }, mock.now)
    local t = match.startedAt
    mock.now = t + 10
    ns._test.MatchArathi()
    Eq(#Matches.BaseStates(match), 5, "the five bases' states at the start")
    Eq(#Matches.Wheres(match), 0, "a start is no base")
    mock.now = t + 40
    sub = "Hof"
    mock.fire("ZONE_CHANGED")
    local w = Matches.Wheres(match)
    Eq(#w == 1 and w[1].b, 5, "at the Farm, by its own name in this language")
    pois[5] = 1633   -- the Farm: Horde assaulting
    mock.now = t + 42
    mock.fire("AREA_POIS_UPDATED")
    local st = Matches.BaseStates(match)
    Eq(st[#st].b .. ":" .. st[#st].state, "5:4", "the Farm under the Horde's assault")
    ns._test.MatchArathi()
    Eq(#Matches.BaseStates(match), 6, "a state written once")
    mock.fire("ZONE_CHANGED")
    Eq(#Matches.Wheres(match), 1, "the same place written once")

    local say = ns._test.MatchArathiLine
    say(ME .. " claims the farm!  If left unchallenged, the Horde will control it in 1 minute!")
    say("Hesk Morrow has assaulted the lumber mill!")
    say("Ilsa Venn has defended the southern farm!")
    say("The Alliance has taken the stables!")
    say("The Battle for Arathi Basin has begun!")
    local acts = Matches.Acts(match)
    Eq(#acts, 4, "the lines kept")
    Eq(acts[1].verb .. acts[1].b .. acts[1].who, "c50", "your claim of the Farm")
    Eq(acts[2].verb .. acts[2].b .. Matches.RefName(match, acts[2].who), "a3Hesk Morrow", "an assault, by name")
    Eq(acts[3].verb .. acts[3].b, "d5", "a defence of the southern farm is the Farm's")
    Eq(acts[4].verb .. acts[4].b .. acts[4].who, "t11", "the Alliance taking the Stables")
    Eq(match.t0, 42, "the gates, from the line")

    -- Your combat window and a death with its attackers.
    mock.now = t + 50
    mock.fire("PLAYER_REGEN_DISABLED")
    mock.now = t + 62
    mock.fire("PLAYER_REGEN_ENABLED")
    local c = Matches.Combats(match)
    Eq(#c == 1 and (c[1].t .. "/" .. c[1].dur), "50/12", "a combat window")
    _G.C_DeathRecap = { GetRecapEvents = function()
        return { { overkill = 0, sourceName = "Hesk Morrow", sourceGUID = "Player-1-0000000A" },
            { overkill = 0, sourceName = "Bram Redfen", sourceGUID = "Player-1-0000000B" },
            { overkill = 20, sourceName = "Hesk Morrow", sourceGUID = "Player-1-0000000A" } }
    end }
    mock.fire("PLAYER_DEAD")
    mock.RunTimers()
    Eq(match.killers and match.killers[1], "Hesk Morrow", "the killer")
    local refs = {}
    for r in (match.against and match.against[1] or ""):gmatch("[^,]+") do refs[#refs + 1] = Matches.RefName(match, r) end
    Eq(table.concat(refs, ","), "Hesk Morrow,Bram Redfen", "who was in on it, once each")

    -- A meter session that runs on over two of your fights: its later death
    -- is added to the fight already written.
    local sessions, sources = { { sessionID = 40, durationSeconds = 5 } }, {}
    _G.C_DamageMeter = {
        GetAvailableCombatSessions = function() return sessions end,
        GetCombatSessionFromID = function(id, kind) return { combatSources = (sources[id] or {})[kind] or {} } end,
    }
    match.meter = { from = 40 }
    _G.C_DeathRecap = { GetRecapEvents = function(id)
        if id == 7 or id == 8 then return { { overkill = 5, sourceName = ME, sourceGUID = "Player-1-0000000C" } } end
        return {}
    end }
    sessions[2] = { sessionID = 41, durationSeconds = 20 }
    sources[41] = { [0] = {}, [9] = { { classFilename = "MAGE", factionGroup = 1, sourceDisplayType = 2,
        deathTimeSeconds = 4, deathRecapID = 7 } } }
    ns._test.MatchWalk(match)
    Eq(#Matches.Fights(match), 1, "the session walked")
    Eq(#Matches.Fights(match)[1].deaths, 1, "its first death")
    sources[41][9][2] = { classFilename = "PRIEST", factionGroup = 1, sourceDisplayType = 2,
        deathTimeSeconds = 30, deathRecapID = 8 }
    ns._test.MatchWalk(match)
    ns._test.MatchWalk(match)
    Eq(#Matches.Fights(match), 1, "a session that ran on is still one fight")
    Eq(#Matches.Fights(match)[1].deaths, 2, "the death it gained since, once")
    Eq(#match.meter.unnamed, 2, "both to be named after the end")
    sources[41][9][2].name = "Wenna Coldbrook"
    ns._test.MatchRename(match)
    Eq(Matches.RefName(match, Matches.Fights(match)[1].deaths[2].who), "Wenna Coldbrook", "the later death named")
    Eq(#Matches.Blows(match), 2, "both your blows")

    Matches.Close(match, "left")
    Matches.Remove(match.id)
    _G.C_AreaPoiInfo, _G.GetSubZoneText, _G.C_DeathRecap, _G.C_DamageMeter = saved[1], saved[2], saved[3], saved[4]
end
