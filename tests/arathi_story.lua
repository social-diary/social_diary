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
Eq(#B.blacksmith.fights, 9, "fights at the Blacksmith")
Eq(#B.lumbermill.fights, 8, "fights at the Lumber Mill")
Eq(B.blacksmith.dead, 19, "the Alliance's dead at the Blacksmith")
Eq(B.farm.dead, 8, "at the Farm")
Eq(s.dead, 43, "honour lines that are kills (the 80s are the bonus)")
Eq(s.blows.found, 4, "your blows the meter found")
Eq(s.blows.board, 4, "the board's count")
-- Two at the Blacksmith: Nils (8:45), and the test data's fourth, its
-- victim never named (the probe's meter missed it; made up to show one).
Eq(#B.blacksmith.blows, 2, "blows at the Blacksmith")
Eq(B.blacksmith.blows[1].who, "Nils Broadleaf", "the first one's victim")
Eq(B.blacksmith.blows[2].who, nil, "a victim never named")
Eq(#B.lumbermill.blows, 1, "a blow at the Lumber Mill")
-- The halls after the bases (Matches.HALLS): nothing of yours there, as
-- the test data's `where` never names one.
Eq(#s.bases, 7, "five bases and two halls")
Check(s.bases[6].hall and s.bases[6].key == "trollbane", "Trollbane Hall the sixth place")
Check(s.bases[7].hall and s.bases[7].key == "den", "the Defiler's Den the seventh")
Eq(#s.bases[7].deaths + #s.bases[7].fights, 0, "nothing placed in a hall never stood in")

-- The road spans are stretches between the places they join (Jan, 30 Nov
-- 2026): the test data's where list worked through by hand. The Horde's
-- hall (7) is worked out twice: the spans at 268 and 1250 begin 36 s and
-- 42 s after a death (232, 1208) and run on 37 s and 41 s, so they are
-- the ride from the Den to the Blacksmith. Every other span is plain (the
-- 424 span's death at 461 leaves only 5 s of it; 666's 9 s; 962's 17 s).
local ST = {}
local keys = {}
for _, st in ipairs(s.stretches or {}) do ST[st.key] = st keys[#keys + 1] = st.key end
Eq(table.concat(keys, ","), "road:2:5,road:2:2,road:5:5,road:2:7,road:2:3,road:3:3,road:1:2,road:1:1,road:2:4",
    "the stretches, in the order first ridden")
local den = ST["road:2:7"]
Check(den and den.inferred, "the ride from the Den not worked out")
Eq(den and (den.a .. ":" .. den.b .. " " .. den.from .. ">" .. den.to), "2:7 7>2", "from the Den to the Blacksmith")
Eq(den and #den.rides, 2, "two rides from the Den")
Eq(den and den.rides[1].from, 7, "each from the Den")
Eq(den and #den.fights, 1, "the fight on the way (287)")
Eq(den and #den.blows, 1, "the road's blow")
Eq(den and den.blows[1].who, "Brann Fetch", "Brann, killed on the way from the Den")
Eq(den and den.blows[1].road, "road:2:7", "the blow knows its stretch")
Eq(den and den.dead, 4, "the Alliance's dead on the way from the Den")
local farmBS = ST["road:2:5"]
Eq(farmBS and (farmBS.from .. ">" .. farmBS.to), "5>2", "the first ride's way, Farm to Blacksmith")
Eq(farmBS and #farmBS.rides, 2, "Farm and Blacksmith ridden twice")
Check(farmBS and not farmBS.inferred, "a plain ride worked out as from a hall")
local roundBS = ST["road:2:2"]
Eq(roundBS and #roundBS.rides, 3, "round the Blacksmith three times")
Eq(roundBS and #roundBS.deaths, 1, "the death round the Blacksmith (461)")
Eq(roundBS and roundBS.deaths[1].road, "road:2:2", "the death knows its stretch")
Eq(roundBS and roundBS.deaths[1].b, 0, "and no base")
Eq(roundBS and #roundBS.fights, 2, "fights round the Blacksmith (436, 995)")
Eq(roundBS and roundBS.dead, 2, "the dead round the Blacksmith")
local roundStables = ST["road:1:1"]
Eq(roundStables and #roundStables.deaths, 2, "the deaths round the Stables (1064, 1103)")
Eq(roundStables and #roundStables.rides, 3, "round the Stables three times (one of no length)")
-- (the probe placed one fight at the Farm, 1418 s: it began the second
-- the subzone changed; by where you stood it is round the Farm's)
local roundFarm = ST["road:5:5"]
Eq(roundFarm and #roundFarm.fights, 2, "fights round the Farm (1418, 1474)")
Eq(roundFarm and roundFarm.dead, 4, "the dead round the Farm")
Eq(ST["road:2:4"] and (ST["road:2:4"].from .. ">" .. ST["road:2:4"].to), "4>2", "the Gold Mine to the Blacksmith")
-- All that was on the roads before is on its stretch now; nothing is left
-- on no stretch (the where list begins at the Farm, ends at the Blacksmith).
local n = { deaths = 0, fights = 0, blows = 0, dead = 0 }
for _, st in ipairs(s.stretches or {}) do
    n.deaths, n.fights, n.blows, n.dead = n.deaths + #st.deaths, n.fights + #st.fights, n.blows + #st.blows,
        n.dead + st.dead
end
Eq(n.deaths .. "/" .. n.fights .. "/" .. n.blows .. "/" .. n.dead, "3/8/1/13", "deaths, fights, blows, dead on the stretches")
Eq(#s.roads.deaths + #s.roads.fights + #s.roads.blows + s.roads.dead, 0, "something left on no stretch")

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
-- The hardest place ranks above where you fell (Jan, 30 Nov 2026): the
-- seven deaths at the Lumber Mill are a candidate the four leave out.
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
local fell
for _, c in ipairs(s.candidates or {}) do if c.kind == "fell" then fell = c end end
Check(fell, "where you fell not a candidate")
Eq(fell.b, 3, "fell at the Lumber Mill")
Eq(fell.count, 7, "seven times")
Eq(#fell.deaths, 7, "its deaths")
Eq(fell.t, 942, "the last of them")
Eq(Matches.BASES[hardest.b].key, "blacksmith", "where you fought hardest")
Eq(hardest.dead, 19, "its dead")
Check(hardest.won, "you were there when we won")
-- No road strip: no stretch between two places was ridden three times.
for _, c in ipairs(s.candidates or {}) do Check(c.kind ~= "road", "a road strip from rides the data never had") end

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

--------------------------------------------------------------------------
-- Made-up matches, each built for one rule (Story.Build reads only the
-- record). Times are seconds after the gates (t0 0); the Horde's unless
-- said, so your hall is the Defiler's Den (7).

local own = ns.JoinName(ns.Characters.Name(ns.ownGUID))
local S0 = 1790000000
local made = {}
local function Arathi(o)
    local m = Matches.New({ test = true, me = ns.ownGUID, map = Matches.ARATHI, mapName = "Arathi Basin",
        startedAt = S0, faction = o.faction or 0, winner = o.winner, state = o.state or "complete" })
    if not o.open then
        m.t0, m.duration = 0, o.play or 800
        m.endedAt = S0 + m.duration
    end
    for b = 1, 5 do if o.bases then Matches.Base(m, S0 + 1, b, 0) end end
    for _, w in ipairs(o.where or {}) do Matches.Where(m, S0 + w[1], w[2]) end
    for _, e in ipairs(o.bases or {}) do Matches.Base(m, S0 + e[1], e[2], e[3]) end
    for _, a in ipairs(o.acts or {}) do
        local who = a[4]
        if who == "me" then who = "0" elseif type(who) == "string" then who = Matches.Ref(m, who, own) end
        Matches.Act(m, S0 + a[1], a[2], a[3], who)
    end
    for _, c in ipairs(o.combat or {}) do Matches.Combat(m, S0 + c[1], S0 + c[1] + c[2]) end
    for _, d in ipairs(o.deaths or {}) do Matches.Death(m, S0 + d[1], d[2]) end
    for _, h in ipairs(o.honour or {}) do Matches.Honour(m, S0 + h, 1) end
    made[#made + 1] = m
    return m, Story.Build(m, { own = own })
end
local function Kinds(story)
    local out = {}
    for _, x in ipairs(story.strips) do out[#out + 1] = x.kind end
    return table.concat(out, ",")
end
local function Find(list, kind)
    for _, x in ipairs(list or {}) do if x.kind == kind then return x end end
end

--------------------------------------------------------------------------
Section("what you did: how it ended, and not seen again")

do
    -- The Stables: your claim at 10 (ours at 70, theirs assaulting at 400:
    -- held 330 s), your assault at 420 (ours at 480, to the end). The
    -- Blacksmith: your assault at 520, beaten off at 560. The Lumber Mill:
    -- your claim at 720, still contested at the end (800).
    local _, s = Arathi({
        where = { { 5, 1 }, { 500, 0 }, { 510, 2 }, { 700, 0 }, { 710, 3 } },
        bases = { { 10, 1, 4 }, { 70, 1, 2 }, { 300, 2, 1 }, { 400, 1, 3 }, { 420, 1, 4 }, { 480, 1, 2 },
            { 520, 2, 4 }, { 560, 2, 1 }, { 720, 3, 4 } },
        acts = { { 10, 1, "c", "me" }, { 400, 1, "a", "Hesk Morrow" }, { 420, 1, "a", "me" }, { 520, 2, "a", "me" },
            { 560, 2, "d", "Ilsa Venn" }, { 720, 3, "c", "me" } },
        deaths = { { 100, "Odo Fenn" }, { 150, "Bram Redfen" }, { 200, "Corwen Hale" }, { 550, "Dagny Marsh" },
            { 600, "Edda Fenwick" } },
        honour = { 20, 30, 40, 50, 60, 70, 80, 90, 100, 110, 120, 130, 730, 740 },
    })
    local St, Bs, Lm = s.bases[1], s.bases[2], s.bases[3]
    Eq(#St.did, 2, "your claim and your assault at the Stables")
    Eq(St.did[1].verb .. ":" .. tostring(St.did[1].outcome), "c:took", "the claim took the Stables")
    Eq(St.did[1].held, 330, "and we held it 330 s")
    Eq(St.did[2].verb .. ":" .. tostring(St.did[2].outcome), "a:took", "the assault took it back")
    Eq(St.did[2].held, nil, "and we held it to the end")
    Eq(#Bs.did, 1, "your assault at the Blacksmith")
    Eq(Bs.did[1].outcome, "lost", "beaten off: lost")
    Eq(#Lm.did, 1, "your claim at the Lumber Mill")
    Eq(Lm.did[1].outcome, nil, "still contested at the end: no outcome")
    -- Your own claims and assaults, and the takings that came of them, are
    -- what you did, not what you saw: the Stables keeps only the
    -- Alliance's assault; the Blacksmith the defence that beat you off.
    Eq(#St.seen, 1, "the Stables' seen: only theirs")
    Eq(St.seen[1] and (St.seen[1].kind .. ":" .. St.seen[1].side .. ":" .. tostring(St.seen[1].who)),
        "assault:1:Hesk Morrow", "the Alliance's assault, seen")
    Eq(#Bs.seen, 1, "the Blacksmith's seen")
    Eq(Bs.seen[1] and (Bs.seen[1].kind .. ":" .. tostring(Bs.seen[1].who)), "defended:Ilsa Venn", "the defence that beat you off")
    Eq(#Lm.seen, 0, "your own claim seen as well as done")

    -- The hardest place, the Stables' twelve dead, over where you fell
    -- (three deaths there; Jan, 30 Nov 2026), though no blow of yours
    -- was there.
    Eq(Kinds(s), "hardest,fell,did", "the strips")
    local fell, did, hardest = Find(s.strips, "fell"), Find(s.strips, "did"), Find(s.strips, "hardest")
    Eq(fell.b .. ":" .. fell.count .. ":" .. fell.t, "1:3:200", "fell at the Stables, three times, the last at 200")
    Eq(did.verb .. ":" .. tostring(did.outcome) .. ":" .. tostring(did.held), "c:took:330", "the did strip, your first")
    Eq(did.count, 4, "the did strip counts all four")
    Eq(hardest.b, 1, "hardest at the Stables")
    Eq(hardest.dead, 12, "its dead")
    Eq(hardest.blows, 0, "with no blow of yours there")
    Check(not hardest.won, "won with no winner read")
end

do
    -- Two deaths at a base are not a fall.
    local _, s = Arathi({ where = { { 5, 4 } }, deaths = { { 100, "Odo Fenn" }, { 200, "Bram Redfen" } } })
    Check(not Find(s.candidates, "fell"), "fell with two deaths")
end

--------------------------------------------------------------------------
Section("the halls: your own, a place")

do
    -- An Alliance player back at Trollbane Hall (6) and the Horde's at the
    -- Den (7): capture writes the hall's code in `where` (Matches.HallCode).
    Eq(Matches.HallCode(1), 6, "Trollbane Hall's code")
    Eq(Matches.HallCode(0), 7, "the Den's code")
    local _, a = Arathi({ faction = 1, where = { { 5, 6 }, { 60, 0 }, { 90, 5 } },
        combat = { { 10, 8 } }, deaths = { { 20, "Hesk Morrow" } } })
    Eq(#a.bases[6].deaths, 1, "a death at Trollbane Hall")
    Eq(#a.bases[6].fights, 1, "a fight at Trollbane Hall")
    Eq(a.bases[6].deaths[1].b, 6, "the death knows its hall")
    local _, h = Arathi({ where = { { 5, 7 }, { 40, 5 } }, deaths = { { 20, "Hesk Morrow" } } })
    Eq(#h.bases[7].deaths, 1, "a death at the Den")
    Eq(#h.bases[6].deaths, 0, "and none at the other side's hall")
end

--------------------------------------------------------------------------
Section("the road stretches: your hall worked out, round a place, unknown ends")

do
    -- A fight before the first place (5); the Farm from 10, a death there
    -- at 30, the road from 40 to the Farm again at 80: the ride from the
    -- Den (it began 10 s after the death and ran 40 s). Round the Farm,
    -- 100 to 110. The road from 150 to the Blacksmith at 200, a death at
    -- 160 cutting it: before it the Farm's road, after it the Den's. Then
    -- the road from 250, to nowhere known.
    local _, s = Arathi({
        where = { { 10, 5 }, { 40, 0 }, { 80, 5 }, { 100, 0 }, { 110, 5 }, { 150, 0 }, { 200, 2 }, { 250, 0 } },
        combat = { { 5, 4 }, { 50, 5 }, { 105, 3 }, { 170, 6 }, { 260, 9 } },
        deaths = { { 30, "Odo Fenn" }, { 160, "Bram Redfen" } },
    })
    local ST, keys = {}, {}
    for _, st in ipairs(s.stretches) do ST[st.key] = st keys[#keys + 1] = st.key end
    Eq(table.concat(keys, ","), "road:5:7,road:5:5,road:2:5,road:2:7,road:0:2", "the stretches")
    local fromDen = ST["road:5:7"]
    Check(fromDen.inferred, "the ride after your death not from your hall")
    Eq(fromDen.from .. ">" .. fromDen.to, "7>5", "from the Den to the Farm")
    Eq(#fromDen.fights, 1, "the fight on the way")
    local round = ST["road:5:5"]
    Check(round.a == 5 and round.b == 5 and not round.inferred, "round the Farm, a == b")
    Eq(#round.fights, 1, "the fight round the Farm")
    local before, after = ST["road:2:5"], ST["road:2:7"]
    Eq(before.from .. ">" .. before.to, "5>2", "before the death: the Farm's road")
    Check(not before.inferred, "the Farm's road inferred")
    Eq(#before.deaths, 1, "the death that cut it, on it")
    Eq(before.deaths[1].road, "road:2:5", "the death knows its stretch")
    Check(after.inferred, "after the death: not from your hall")
    Eq(after.from .. ">" .. after.to, "7>2", "from the Den to the Blacksmith")
    Eq(#after.fights, 1, "the fight after the death")
    local open = ST["road:0:2"]
    Eq(open.a .. ":" .. open.from .. ">" .. open.to, "0:2>0", "an unknown end is 0")
    Eq(#open.fights, 1, "the fight on the road to nowhere known")
    -- Before the first place there is no stretch: `roads` keeps it.
    Eq(#s.roads.fights, 1, "the fight before the first place")
    Eq(#s.roads.deaths, 0, "nothing else on no stretch")
end

do
    -- Story.ROAD's edges: a span beginning `after` s after a death, running
    -- `ride` s, is from your hall; a second later, or a second shorter, not.
    local R = Story.ROAD
    local function Inferred(gap, len, faction)
        local _, s = Arathi({ faction = faction, where = { { 10, 5 }, { 100 + gap, 0 }, { 100 + gap + len, 2 } },
            deaths = { { 100, "Odo Fenn" } } })
        return s.stretches[1] and s.stretches[1].inferred or false
    end
    Check(Inferred(R.after, R.ride), "a span `after` s after a death, `ride` long, not from your hall")
    Check(not Inferred(R.after + 1, R.ride), "a span begun too long after a death taken from your hall")
    Check(not Inferred(R.after, R.ride - 1), "a span too short taken from your hall")
    Check(Inferred(0, 40, 1), "the Alliance's: not from Trollbane Hall")
    local _, s = Arathi({ faction = 1, where = { { 10, 5 }, { 100, 0 }, { 140, 2 } }, deaths = { { 100, "Odo Fenn" } } })
    Eq(s.stretches[1].key, "road:2:6", "the Alliance's ride from Trollbane Hall")
end

--------------------------------------------------------------------------
Section("the road strip: a road you kept riding and fought on")

do
    -- Farm and Blacksmith three times, a fight on two of the rides.
    local where = { { 10, 5 }, { 20, 0 }, { 40, 2 }, { 60, 0 }, { 80, 5 }, { 100, 0 }, { 120, 2 } }
    local _, s = Arathi({ where = where, combat = { { 25, 6 }, { 65, 6 } } })
    local road = Find(s.strips, "road")
    Check(road, "no road strip for three rides and two fights")
    Eq(road.road, "road:2:5", "its stretch")
    Eq(road.b, 0, "at no base")
    Eq(road.from .. ">" .. road.to, "5>2", "the first ride's way")
    Eq(road.rides, 3, "three rides")
    Eq(road.fights, 2, "two fights")
    Eq(road.t, 100, "the last ride")
    -- One fight: not busy enough.
    local _, quiet = Arathi({ where = where, combat = { { 25, 6 } } })
    Check(not Find(quiet.candidates, "road"), "a road strip with one fight")
    -- Two rides: not kept riding.
    local _, twice = Arathi({ where = { { 10, 5 }, { 20, 0 }, { 40, 2 }, { 60, 0 }, { 80, 5 } },
        combat = { { 25, 6 }, { 65, 6 } } })
    Check(not Find(twice.candidates, "road"), "a road strip with two rides")
    -- Round one place, three times and busy: no road between two places.
    local _, round = Arathi({ where = { { 10, 5 }, { 20, 0 }, { 30, 5 }, { 40, 0 }, { 50, 5 }, { 60, 0 }, { 70, 5 } },
        combat = { { 22, 3 }, { 42, 3 }, { 62, 3 } } })
    Check(not Find(round.candidates, "road"), "a road strip round one place")
end

--------------------------------------------------------------------------
Section("an open match runs to its last moment; the killer is never you")

do
    -- Still open (a /reload inside): no duration, no t0.
    local _, s = Arathi({ open = true, state = "open", where = { { 10, 1 } }, combat = { { 400, 10 } },
        honour = { 380 } })
    Eq(s.T, 400, "an open match's length: its last recorded moment")

    -- A self-inflicted overkill saved as your own name (capture until 30
    -- Nov 2026), and a forgotten killer (""): no killer.
    local m = Arathi({ where = { { 5, 3 } }, deaths = { { 100, own }, { 200, "" }, { 300, "Odo Fenn" } } })
    m.killers = { own, "", "Odo Fenn" }
    Eq(Matches.Killer(m, 1), nil, "you, your own killer")
    Eq(Matches.Killer(m, 2), nil, "a forgotten killer")
    Eq(Matches.Killer(m, 3), "Odo Fenn", "a killer")
    local s2 = Story.Build(m, { own = own })
    local d = s2.bases[3].deaths
    Eq(d[1].killer, nil, "your own name as the killer on the page")
    Eq(d[2].killer, nil, "an empty killer on the page")
    Eq(d[3].killer, "Odo Fenn", "the killer on the page")
end

for _, m in ipairs(made) do Matches.Remove(m.id) end
