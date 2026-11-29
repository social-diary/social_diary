-- The Road to Sixty import's backfill round (.claude/features/rt60-import.md,
-- "Backfill feasibility round" and "User decisions on backfill round", 29
-- Nov 2026): visits with their bosses, wing and loot; quest chain finales
-- and their starts; deaths with the creature the character knows; upgrades
-- from the gear changes; combat time from the kills; auto-add counting live
-- sightings only; an imported stranger's glimpse.
--
-- Written from the decisions, not the code. Every run goes through
-- ns.RT60.Start with an invented journey (tests/fixtures/rt60.lua's, with
-- more added here): Bram Fieldmark, a character RT60 kept, imported onto
-- the character logged in.

local T = ...
local mock, F = T.mock, T.F
local Section, Check, Eq = T.Section, T.Check, T.Eq

local here = debug.getinfo(1, "S").source:match("^@(.*)[/\\]") or "tests"
local RT = dofile(here .. "/fixtures/rt60.lua")
local T0 = RT.T0
local C, X, Y = 1, -2000, -2000   -- Mulgore at about (0.40, 0.60), as the fixture's

local BRAM = "Player-0000-0000BEEF"
local BJ = BRAM .. ":0"

local save = RT.Save()
_G.RoadToSixtyDB, _G.RoadToSixtyCharDB = save.db, save.char

mock.now = T0 + 40000
local ns = T.Boot()
local SELF = ns.ownGUID
local Import, RT60 = ns.Import, ns.RT60
Check(Import and RT60, "ns.Import or ns.RT60 missing")
local P1, P2 = RT.P1, RT.P2

--------------------------------------------------------------------------
-- Helpers
--------------------------------------------------------------------------

local function Copy(v)
    if type(v) ~= "table" then return v end
    local out = {}
    for k, x in pairs(v) do out[k] = Copy(x) end
    return out
end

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
    for k in pairs(b) do
        if a[k] == nil then return path .. tostring(k) .. "/ (only in the second)" end
    end
    return nil
end

local TAG = "rt60:" .. BJ

-- The run, driven as the client would (as tests/rt60_import.lua does).
local function Run(choice)
    local state = { done = 0 }
    local tickers0 = #mock.tickers
    local scripts0 = {}
    for _, f in ipairs(mock.frames) do scripts0[f] = f.scripts.OnUpdate end
    local callbacks = {
        progress = function() end,
        done = function() state.done = state.done + 1 end,
        failed = function(reason) state.failed = reason or true end,
    }
    RT60.Start(choice, callbacks)
    for _ = 1, 3000 do
        if state.done > 0 or state.failed then break end
        mock.RunTimers()
        for k = tickers0 + 1, #mock.tickers do
            local t = mock.tickers[k]
            if not t.cancelled then t.fn(t) end
        end
        for _, f in ipairs(mock.frames) do
            local u = f.scripts.OnUpdate
            if u and u ~= scripts0[f] and f.recorded.toldShown ~= false then u(f, 0.016) end
        end
    end
    Eq(state.failed, nil, "the import failed")
    Eq(state.done, 1, "the import did not finish")
    return state
end

local function Tagged(list)
    local out = {}
    for _, rec in ipairs(list or {}) do if rec.imported == TAG then out[#out + 1] = rec end end
    return out
end

local function VisitOf(instanceID)
    for _, v in pairs(ns.db.instances) do
        if v.imported == TAG and v.instanceID == instanceID then return v end
    end
end

local function ItemID(link) return tonumber(tostring(link):match("item:(%d+)")) end

--------------------------------------------------------------------------
-- Bram's journey: the fixture's, with kills, a second dungeon, a quest
-- chain, gear changes and a loot inside the Deadmines
--------------------------------------------------------------------------

Check(ns.Dungeons.Known(36), "setup: no dungeon data for the Deadmines (36)")
local dmBosses = {}
for _, b in ipairs(ns.Dungeons.Bosses(36)) do
    if ns.Dungeons.Counts(36, b) then dmBosses[#dmBosses + 1] = b.name end
end
Check(#dmBosses >= 2, "setup: the Deadmines has fewer than two bosses in the data")
local BOSS1, BOSS2 = dmBosses[1], dmBosses[2]

-- A wing of a shared instance, and one of its bosses (Scarlet Monastery).
local SM, smWing, smBoss
for _, id in ipairs({ 189, 1001, 1004, 1007 }) do
    local wings = ns.Dungeons.Wings(id)
    if wings and wings[1] and not smBoss then
        -- (sorted, the first that is a boss: a wing's list also names its
        -- trash, "Trash (Graveyard)", and pairs() walks it in no set order)
        local names = {}
        for name in pairs(wings[1].bosses or {}) do names[#names + 1] = name end
        table.sort(names)
        for _, name in ipairs(names) do
            local boss = ns.Dungeons.Boss(id, name)
            if boss and not ns.Dungeons.IsTrash(boss) and ns.Dungeons.WingOf(id, name) == wings[1].wing then
                SM, smWing, smBoss = id, wings[1].wing, name
                break
            end
        end
    end
end
Check(smBoss, "setup: no instance with wings in the data")

-- The chain: "The Defias Brotherhood", seven quests (Features/QuestFinales/Data.lua).
local CHAIN = ns.QuestFinales.CHAINS[166]
Check(CHAIN and CHAIN.routes[1][1] == 65, "setup: the Defias Brotherhood chain not as expected")
local CHAIN_N = #CHAIN.routes[1]

-- Items, as the client's cache has them (the mock's C_Item).
local ITEMS = {
    [3001] = { "Plain Cap", 1, "INVTYPE_HEAD" },
    [3002] = { "Leafweave Hood", 2, "INVTYPE_HEAD" },     -- quest; worn 700 s: an upgrade
    [3003] = { "Brief Circlet", 2, "INVTYPE_HEAD" },      -- worn 60 s: not
    [3004] = { "Mirela's Coif", 2, "INVTYPE_HEAD" },      -- traded by Mirela; worn on: an upgrade
    [3005] = { "Plain Vest", 1, "INVTYPE_CHEST" },
    [3006] = { "Late Jerkin", 2, "INVTYPE_CHEST" },       -- 700 s apart, 600 offline: not
    [3007] = { "Vendor Tunic", 2, "INVTYPE_CHEST" },      -- vendor; worn on: an upgrade
    [3008] = { "Plain Belt", 1, "INVTYPE_WAIST" },
    [3009] = { "Stranger's Sash", 2, "INVTYPE_WAIST" },   -- traded by an unknown name: no giver
    [3010] = { "Lone Greataxe", 2, "INVTYPE_2HWEAPON" },  -- nothing of its kind before: not
    [3011] = { "Dropped Leggings", 2, "INVTYPE_LEGS" },   -- looted; an upgrade
    [3012] = { "Plain Trousers", 1, "INVTYPE_LEGS" },
    [2001] = { "Pillager's Ring", 2, "INVTYPE_FINGER" },  -- looted in the Deadmines
}
for id, it in pairs(ITEMS) do
    mock.itemInfo[id] = { name = it[1], quality = it[2], equipLoc = it[3], classID = it[3] == "INVTYPE_2HWEAPON" and 2 or 4,
        subclassID = 1 }
end
local function IS(id) return ("item:%d::::::::10:::::"):format(id) end
local function Src(how, extra)
    local s = { t = 0, how = how, c = C, x = X, y = Y }
    for k, v in pairs(extra or {}) do s[k] = v end
    return s
end
local function Eq_(t, slot, id, how, extra)
    local src = how and Src(how, extra) or nil
    if src then src.t = T0 + t - 30 end
    return { T0 + t, "eq", C, X, Y, slot, id, IS(id), nil, src }
end

local function BramJourney()
    local j = RT.Journey(BRAM)
    local add = {
        -- Quest chain: its first taken, its finale turned in.
        { T0 + 150, "qa", C, X, Y, 65 },
        { T0 + 5100, "qd", C, X, Y, 166, 900, 200, "The Defias Brotherhood" },
        -- The player's own loot inside the Deadmines' span.
        { T0 + 3600, "loot", C, X - 50, Y - 50, "|cff1eff00|H" .. IS(2001) .. "|h[Pillager's Ring]|h|r", 2, 36 },
        -- A wing, in the second sitting.
        { T0 + 12200, "in", C, X, Y, SM, "Scarlet Monastery", "party" },
        { T0 + 12400, "out", C, X, Y, SM, { duration = 200, deaths = 0, type = "party" } },
        -- Gear: the head (1), the chest (5), the waist (6), the legs (7), a two-hander (16).
        Eq_(200, 1, 3001, "drop"),
        Eq_(300, 1, 3002, "quest", { id = 99101 }),
        Eq_(1000, 1, 3003, "drop"),
        Eq_(1060, 1, 3004, "trade", { name = "Mirela-Thornwood" }),
        Eq_(2000, 6, 3008, "vendor"),
        Eq_(2100, 6, 3009, "trade", { name = "Nobody-Known" }),
        Eq_(2200, 16, 3010, "drop"),
        Eq_(2300, 7, 3012, "vendor"),
        Eq_(2400, 7, 3011, "drop", { id = 99010, kind = "Creature", name = "Defias Pillager" }),
        Eq_(5900, 5, 3005, "vendor"),
        Eq_(5950, 5, 3006, "vendor"),
        Eq_(6650, 5, 3007, "vendor"),
    }
    for _, e in ipairs(add) do j.events[#j.events + 1] = e end
    table.sort(j.events, function(a, b) return a[1] < b[1] end)
    -- Kills (Packed.lua: the first dt is its full time): two on the first
    -- walk, the first boss and a pillager inside the Deadmines' span, the
    -- second boss after it, the wing's boss inside its span.
    local kills = {
        { T0 + 20, 45, "Plainstrider" }, { T0 + 30, 45, "Plainstrider" },
        { T0 + 3300, 300, BOSS1 }, { T0 + 3400, 60, "Defias Pillager" },
        { T0 + 5000, 300, BOSS2 }, { T0 + 12300, 500, smBoss },
    }
    local names, index, parts, last = {}, {}, {}, 0
    for i, k in ipairs(kills) do
        local n = index[k[3]]
        if not n then names[#names + 1] = k[3]; n = #names; index[k[3]] = n end
        parts[i] = ("%d,%d,%d;"):format(k[1] - last, k[2], n)
        last = k[1]
    end
    j.kills = { d = table.concat(parts), last = last, names = names }
    return j
end

_G.RoadToSixtyDB.roster[BRAM] = { name = "Bram Fieldmark", realm = "Testrealm", guid = BRAM, class = "WARRIOR",
    level = 12, zone = 1412, seen = T0 + 25000, journey = BramJourney() }

-- The character logged in already knows the pillager by its npcID (a death
-- of its own, a list registered `named`), and wears a cap it measures by.
local road = ns.Journey.For(SELF) or ns.Journey.Begin(SELF, T0 + 30000, 20, 1412)
road.deaths = road.deaths or {}
road.deaths[#road.deaths + 1] = { t = T0 + 30000, npcID = 99002, name = "Defias Pillager", mapID = 1412, x = 0.5, y = 0.5 }
road.lastWorn = { [1] = { piece = IS(2999) } }
local wornBefore = Copy(road.lastWorn)

Run(BRAM)
road = ns.Journey.For(SELF)

--------------------------------------------------------------------------
Section("visits: bossTotal, wing, bosses from the kills, the player's loot")

local dm = VisitOf(36)
Check(dm, "no imported Deadmines visit")
Eq(dm.bossTotal, ns.Dungeons.BossTotal(36, dm.difficultyID, dm.wing), "the Deadmines' bossTotal")
Check(dm.bossTotal and dm.bossTotal > 0, "the Deadmines' bossTotal missing")
local killed = {}
for _, name in ipairs(dm.bossesKilled or {}) do killed[name] = true end
Check(killed[BOSS1], "the boss killed inside the span is not among bossesKilled")
Check(not killed[BOSS2], "a boss killed after the span counted")
Check(not killed["Defias Pillager"], "a kill with no boss's name counted")
local pull
for _, p in ipairs(dm.pulls or {}) do
    Check(p.name ~= BOSS2 and p.name ~= "Defias Pillager", "a pull for a kill that is no boss's in the span: " .. tostring(p.name))
    if p.name == BOSS1 then pull = p end
end
Check(pull, "no pull for the boss killed")
Eq(pull and pull.stop, T0 + 3300, "the boss's pull does not end at its kill")
Eq(pull and pull.killed, true, "the boss's pull not killed")
Check(pull and pull.id ~= nil, "the boss's pull has no id")
local ring
for _, l in ipairs(dm.loot or {}) do
    Check(ItemID(l.item or l.link) ~= 2000 and l.itemID ~= 2000, "loot from outside the run is in its loot")
    if l.itemID == 2001 or ItemID(l.item) == 2001 then ring = l end
end
Check(ring, "the player's loot inside the run is not in visit.loot")
Eq(ring and ring.time, T0 + 3600, "the loot's time")
Check(ring and (ring.guid == nil or ring.guid == SELF), "the loot is filed under someone else")

local smv = VisitOf(SM)
Check(smv, "no imported visit to the instance with wings")
Eq(smv and smv.wing, smWing, "the visit's wing is not its boss's")
Eq(smv and smv.bossTotal, ns.Dungeons.BossTotal(SM, smv and smv.difficultyID, smWing), "the wing's bossTotal")

--------------------------------------------------------------------------
Section("finales and chain starts from the quests")

local fin = Tagged(road.finales)
Eq(#fin, 1, "one finale")
local f = fin[1] or {}
Eq(f.questID, 166, "the finale's quest")
Eq(f.t, T0 + 5100, "the finale's time: the turn-in's")
Eq(f.mapID, 1412, "the finale's map")
Check(f.x and math.abs(f.x - 0.4) < 0.01 and math.abs(f.y - 0.6) < 0.01, "the finale's place")
Eq(f.n, CHAIN_N, "the finale's n: the chain's length")
local start = road.chainStarts and road.chainStarts[65]
Check(start, "the chain's start not kept")
Eq(start and start.t, T0 + 150, "the chain's start time: the first quest taken")
Eq(start and start.mapID, 1412, "the chain's start map")

--------------------------------------------------------------------------
Section("deaths: the npcID of a creature the character knows")

local pillager, raider
for _, d in ipairs(Tagged(road.deaths)) do
    if d.t == T0 + 3500 then pillager = d end
    if d.t == T0 + 12500 then raider = d end
end
Check(pillager, "the imported death to the pillager missing")
Eq(pillager and pillager.npcID, 99002, "the pillager's npcID, known to the character, not given")
Check(raider, "the imported death to the raider missing")
Eq(raider and raider.npcID, nil, "a creature the character does not know got an npcID")
Eq(raider and raider.name, "Bristleback Raider", "the unknown creature's name")

--------------------------------------------------------------------------
Section("upgrades from the gear changes")

local ups = {}
for _, u in ipairs(Tagged(road.upgrades)) do ups[ItemID(u.link)] = u end
Check(ups[3002], "a quest reward worn 700 s after a plain cap is no upgrade")
Eq(ups[3002] and ups[3002].from, "quest", "the quest reward's from")
Eq(ups[3002] and ups[3002].t, T0 + 300, "the upgrade's time: when it was put on")
Eq(ups[3002] and ups[3002].mapID, 1412, "the upgrade's map")
Eq(ups[3003], nil, "an item worn 60 s is an upgrade")
Check(ups[3004], "a gift worn on is no upgrade")
Eq(ups[3004] and ups[3004].from, "trade", "the gift's from")
Eq(ups[3004] and ups[3004].guid, P1, "the gift's giver, one person by that name, not given")
Eq(ups[3006], nil, "an item worn 700 s of which 600 offline is an upgrade")
Check(ups[3007], "a vendor's tunic worn on is no upgrade")
Eq(ups[3007] and ups[3007].from, "vendor", "the vendor's from")
Check(ups[3009], "a gift from an unknown name worn on is no upgrade")
Eq(ups[3009] and ups[3009].guid, nil, "a giver whose name is nobody known got a GUID")
Eq(ups[3010], nil, "an item with nothing of its kind before is an upgrade")
Check(ups[3011], "dropped leggings worn on are no upgrade")
Eq(ups[3011] and ups[3011].from, "loot", "a drop's from")
for _, id in ipairs({ 3001, 3005, 3008, 3012 }) do Eq(ups[id], nil, "a plain (white) item is an upgrade: " .. id) end
Eq(Diff(road.lastWorn, wornBefore), nil, "the import changed what the character measures by (lastWorn)")

--------------------------------------------------------------------------
Section("combat time on the imported road, from the kills")

local fought, calm = false, true
for _, sg in ipairs(ns.Journey.Segments(road)) do
    local combat = sg.act and sg.act.combat or 0
    if sg.from and sg.to and sg.from <= T0 + 30 and sg.to >= T0 + 20 and combat > 0 then fought = true end
    if sg.from and sg.from >= T0 + 12100 and sg.to and sg.to <= T0 + 12120 and combat > 0 then calm = false end
end
Check(fought, "a road with kills on it has no combat time")
Check(calm, "a road with no kills on it has combat time")

--------------------------------------------------------------------------
Section("auto-add: imported sightings do not count, live ones do")

local A = ns.AutoAdd
local importedRows = #ns.Sightings.For(P1)
Check(importedRows >= 1, "setup: no imported sightings of P1")
ns.db.settings.autoAddRules = {}
local rule = A.NewRule("seen", { on = true, amount = math.max(2, importedRows) })
local function Waiting(guid)
    for _, w in ipairs(A.Waiting({ rule })) do if w.guid == guid then return true end end
    return false
end
Check(not Waiting(P1), "imported sightings put P1 on the Waiting sheet")
for i = 1, rule.amount do
    ns.Sightings.Record(P1, { level = 25 }, { mapID = 1413, x = 0.3, y = 0.3, zone = "The Barrens" },
        mock.now + i * 3600)
end
Check(Waiting(P1), "live sightings no longer count toward \"seen\"")
ns.db.settings.autoAddRules = {}

--------------------------------------------------------------------------
Section("an imported stranger's glimpse: the import's numbers, and where Add files them")

-- Testa's journey as well: P2 is in both.
Run(RT.A)
local G = ns.Glimpse
local GW = ns.UI.PersonText.GLIMPSE
local g = G.Of(P2)
Check(g and g.imported, "no imported numbers on P2's glimpse")
local tally = RT.Journey().people[P2]
Eq(g.imported.groups, 2 * tally.groups, "groups not summed over the two journeys")
Eq(g.imported.seconds, 2 * tally.seconds, "seconds not summed over the two journeys")
Eq(g.imported.sessions, 2, "imported sessions holding P2")
Eq(g.imported.visits, 2, "imported visits holding P2")
Check(g.imported.met and g.imported.met.imported, "met is not an imported session")
Eq(g.hinge, nil, "setup: P2 has a hinge row")

-- The page: the import's note in the hinge's place, with no leader.
ns.UI.ShowJournal()
ns.UI.SelectPerson(P2)
local book = ns.UI.JournalFrame()
local glimpse = book.glimpse
Check(glimpse and glimpse:IsShown(), "P2's glimpse not open")
local _, line = ns.UI.PersonText.GlimpseImported(g.imported, mock.now)
Eq(glimpse.hinge.line:GetText(), line, "the import's note not in the hinge's place")
local lead = glimpse.print and glimpse.print.links and glimpse.print.links.hinge
Check(not (lead and (lead.drawn or 0) > 0), "the import's note has a leader")

-- Where: the route's spot where the oldest imported session began.
local where = G.Where(g)
Check(where and where.mapID == 1412, "the glimpse's place is not the route's at the session's start")
mock.mapID, mock.zone, mock.position = 1413, "The Barrens", { x = 0.7, y = 0.7 }
local entry = G.Add(P2)
Check(entry, "Add did not file P2")
Eq(entry and entry.addedContext.mapID, 1412, "Add filed P2 where the player stands, not where they met")
mock.mapID, mock.zone, mock.position = 1412, "Mulgore", { x = 0.4213, y = 0.6157 }

-- Without a route at the session's start: the session's zone.
local sess = g.imported.met
local keepMe = sess.me
sess.me = "Player-0000-0000F00D"
sess.zones = sess.zones or {}
local keepZones = Copy(sess.zones)
sess.zones[1] = "Durotar"
local w2 = G.Where({ imported = { met = sess } })
Eq(w2 and w2.zone, "Durotar", "without a route, the place is not the session's zone")
sess.me, sess.zones = keepMe, keepZones
Eq(G.Where({ imported = { sessions = 0 } }), nil, "a place without an imported session")

-- A stranger with a hinge row, and one with neither: unchanged.
local H = "Player-0000-0000D00D"
ns.db.characters[H] = { guid = H, names = { { first = "Hollis", firstSeen = mock.now, lastSeen = mock.now } },
    firstSeen = mock.now, lastSeen = mock.now }
local gh = G.Of(H)
Check(gh and gh.imported == nil, "someone no import keeps has imported numbers")
Eq(G.Where(gh), nil, "someone with neither a hinge nor an import has a place")

--------------------------------------------------------------------------
Section("chain starts are fill-only; Remove takes finales and starts out")

Import.Remove(RT.A .. ":0")
Import.Remove(BJ)
road = ns.Journey.For(SELF)
Eq(#Tagged(road.finales), 0, "Remove left the finale")
Eq(road.chainStarts and road.chainStarts[65], nil, "Remove left the chain's start it brought")
Eq(#Tagged(road.upgrades), 0, "Remove left the upgrades")

road.chainStarts = road.chainStarts or {}
road.chainStarts[65] = { t = T0 + 20000, mapID = 1413, x = 0.5, y = 0.5, level = 14 }
Run(BRAM)
road = ns.Journey.For(SELF)
Eq(road.chainStarts[65].t, T0 + 20000, "the import replaced the character's own chain start")
Eq(road.chainStarts[65].mapID, 1413, "the character's own chain start moved")
Eq(#Tagged(road.finales), 1, "(setup) the finale imported")
Import.Remove(BJ)
road = ns.Journey.For(SELF)
Eq(road.chainStarts[65] and road.chainStarts[65].t, T0 + 20000, "Remove took the character's own chain start")
Eq(#Tagged(road.finales), 0, "Remove left the finale")
