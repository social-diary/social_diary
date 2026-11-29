-- An invented Road to Sixty save, shaped like RT60 v1.20.13's
-- RoadToSixtyDB and RoadToSixtyCharDB (journey layout 4), for the import's
-- tests (tests/rt60_import.lua, tests/rt60_import_ui.lua).
--
-- Every name, GUID and PC ID here is made up. The shapes follow RT60's own
-- headers (Core.lua's layout notes, Roster.lua, Groups.lua, Journal.lua,
-- Packed.lua, Tally.lua) as .claude/features/rt60-import.md sums them up:
--
--   roster[GUID] = { name ("First Last"), realm, guid, class, level, zone,
--                    c, x, y, seen, played, journey = <a RoadToSixtyCharDB> }
--   journey = { version = 4, journeyId = "<GUID>:<start>", segments,
--               events, levels, kills, people, totals, ... }
--   events  = { { t, kind, c, x, y, <the kind's own fields from [6]> } }
--   people[GUID] = { name "First-Surname", race, sex, class, level, guild,
--                    first, last, c, x, y, tallies { [pcID] = n } }
--   segments = { { m, c, j, t, x, y, d = "dt,dx,dy;..." } }
--   kills    = { d = "dt,xp,n;...", last, names = { ... } }
--
-- Positions are world yards as the client's UnitPosition gives them (x
-- north, y west). The mock's Mulgore (map 1412) is yards 0..5000 across
-- and 0..3333 down, so (c 1, x -2000, y -2000) is Mulgore at about
-- (0.40, 0.60). Continent 2991 is Zephras Isle, which no map holds.
--
-- Usage:   local RT = dofile("tests/fixtures/rt60.lua")
--          local save = RT.Save({ self = ownGUID })   -- fresh tables each call
--          RoadToSixtyDB, RoadToSixtyCharDB = save.db, save.char

local RT = {}

-- After RT60's FOREVER_LAUNCH (1793815200): a roster entry seen before it
-- is from the beta realms and is never imported.
RT.LAUNCH = 1793815200
RT.T0 = 1794000000

local T0 = RT.T0

-- Two PCs' tallies, so a sum has two parts.
RT.PC1, RT.PC2 = "a1b2c3d4e5f6", "0f0f0f0f0f0f"

-- The user's RT60 characters.
RT.A = "Player-0000-0000AAAA"   -- Testa Brightwell: the full journey
RT.B = "Player-0000-0000BBBB"   -- Corvin Ashdale: a short one
RT.GONE = "Player-0000-0000CCCC"   -- last seen on the beta: skipped
RT.LEGACY = "Player-0000-0000DDDD" -- a path-only entry: skipped
RT.LEGACY_KEY = "Pell-Testrealm"   -- an old Name-Realm key, path only: skipped

-- People met in groups.
RT.P1 = "Player-0000-00001111"  -- Mirela-Thornwood, tallies over two PCs
RT.P2 = "Player-0000-00002222"  -- Brannoc-Elm, an old plain-number copy
RT.P3 = "Player-0000-00003333"  -- Quillon, no surname
RT.P_GONE = "Player-0000-00009999"   -- only in the gone entry's journey
RT.P_FRIEND = "Player-0000-00008888" -- only in a friend's synced journey
RT.FRIEND = "Player-0000-0000EEEE"

-- Where things happen: Mulgore in the mock.
local C, X, Y = 1, -2000, -2000

local function Member(guid, name, race, sex, class, level, guild)
    return { guid, name, race, sex, class, level, guild }
end

RT.M1 = function() return Member(RT.P1, "Mirela-Thornwood", "Human", "Female", "PRIEST", 22, "Lantern Watch") end
RT.M2 = function() return Member(RT.P2, "Brannoc-Elm", "Dwarf", "Male", "WARRIOR", 21, nil) end
RT.M3 = function() return Member(RT.P3, "Quillon", "Gnome", "Male", "MAGE", 13, nil) end

--------------------------------------------------------------------------
-- Testa Brightwell's journey: every kind the import reads, and some it
-- skips
--------------------------------------------------------------------------
--
-- The timeline (seconds after T0):
--      0  on (level 10)                  6000  off
--    100  zone 1412                       6600  on again, 10 min later: the
--   1000  grp party: P1, P3                     same sitting (Core/Sittings.lua's
--   1500  grpa P2                               GAP, an hour)
--   2000  rare "Rarebeast Test"           6700  loot, qa, qd (skipped)
--   2400  grpl P3                         7000  skill Mining 75
--   3000  in 36 The Deadmines (party)     7200  off
--   3500  die: creature "Defias Pillager", Fireball
--   4200  out 36 (party P1, P2; one death)   12000  on (level 11): over an hour
--   4600  grpx                                      later, a sitting of its own
--   5000  lvl 11                         12500  die: creature "Bristleback Raider"
--   5200  die by a player (no killer)    13000  lvl 12
--   5400  duel won against Mirela-Thornwood (resolves to P1)
--   5500  duel lost against Nobody-Known (no GUID: skipped)
--                                        13500  off
RT.EVENT_COUNT = 25

function RT.Journey(guid, start)
    guid = guid or RT.A
    local function At(s) return T0 + s end
    local events = {
        { At(0), "on", C, X, Y, 10, 5000 },
        { At(100), "zone", C, X, Y, 1412 },
        { At(1000), "grp", C, X, Y, "party", { RT.M1(), RT.M3() }, true, nil },
        { At(1500), "grpa", C, X, Y, RT.M2() },
        { At(2000), "rare", C, X - 10, Y, "Rarebeast Test", "rare", 12, 99001, "x" },
        { At(2400), "grpl", C, X, Y, RT.P3, 13 },
        { At(3000), "in", C, X - 50, Y - 50, 36, "The Deadmines", "party" },
        { At(3500), "die", C, X - 50, Y - 50, "Defias Pillager", nil, "Fireball" },
        { At(4200), "out", C, X - 50, Y - 50, 36, {
            name = "The Deadmines", duration = 1200, kills = 40, xp = 9000, deaths = 1,
            money = 1200, levels = 0, items = {}, party = { RT.P1, RT.P2 }, type = "party",
        } },
        { At(4600), "grpx", C, X, Y, {
            duration = 3600, kills = 55, xp = 12000, quests = 2, deaths = 1, instances = 1,
            met = 3, levels = { [RT.P1] = 22, [RT.P2] = 21 },
        } },
        { At(5000), "lvl", C, X, Y, 11 },
        { At(5200), "die", C, X, Y, "Gorrak-Stonefist", "p", nil },
        { At(5400), "duel", C, X, Y, "Mirela-Thornwood", "won", "me", "PRIEST", 22, "Human", "Lantern Watch", nil },
        { At(5500), "duel", C, X, Y, "Nobody-Known", "lost", "them", nil, nil, nil, nil, nil },
        { At(6000), "off", C, X, Y, 6200 },
        { At(6600), "on", C, X, Y, 11, 6200 },
        { At(6700), "loot", C, X, Y, "|cff1eff00|Hitem:2000::::::::10:::::|h[Invented Ring]|h|r", 2, nil },
        { At(6750), "qa", C, X, Y, 99101 },
        { At(6800), "qd", C, X, Y, 99101, 450, 100, "An Invented Errand" },
        { At(7000), "skill", C, X, Y, "Mining", 75, 74, nil },
        { At(7200), "off", C, X, Y, 6300 },
        { At(12000), "on", C, X, Y, 11, 6300 },
        { At(12500), "die", C, X + 20, Y, "Bristleback Raider", nil, nil },
        { At(13000), "lvl", C, X, Y, 12 },
        { At(13500), "off", C, X, Y, 7000 },
    }
    assert(#events == RT.EVENT_COUNT)

    return {
        version = 4,
        journeyId = guid .. ":" .. tostring(start or 0),
        addon = "1.20.13",
        class = "WARRIOR",
        rosterKey = "Testa Brightwell-Testrealm",
        events = events,
        -- Each step a difference from the point before (Packed.lua).
        -- The first walks in Mulgore at the first sitting; the second at
        -- the second sitting (12100..); the third is on Zephras Isle (2991),
        -- which no map holds.
        segments = {
            { m = "w", c = C, j = "l", t = At(10), x = X, y = Y, d = "5,10,-3;5,12,-2;10,-4,15;20,30,30" },
            { m = "w", c = C, t = At(12100), x = X - 100, y = Y - 100, d = "10,20,0;10,20,0" },
            { m = "w", c = 2991, t = At(13200), x = 100, y = 100, d = "5,5,5" },
        },
        -- dt is since the kill before, the first from 0; -5 steps back
        -- (kills saved across RT60's clock switch, #35).
        kills = { d = ("%d,45,1;30,45,1;-5,50,2;"):format(At(1200)), last = At(1225),
            names = { "Plainstrider", "Swoop" } },
        levels = {
            [11] = { t = At(5000), money = 5100, kills = 40, deaths = 1, gear = {}, links = {} },
            [12] = { t = At(13000), money = 6900, kills = 70, deaths = 2, gear = {}, links = {} },
        },
        people = {
            [RT.P1] = { name = "Mirela-Thornwood", race = "Human", sex = "Female", class = "PRIEST",
                level = 22, guild = "Lantern Watch", first = At(1000), last = At(4600),
                c = C, x = X, y = Y,
                groups = { [RT.PC1] = 2, [RT.PC2] = 1 }, seconds = { [RT.PC1] = 3000, [RT.PC2] = 600 },
                dungeons = { [RT.PC1] = 1 } },
            -- An old copy: counts still plain numbers (layout 2).
            [RT.P2] = { name = "Brannoc-Elm", race = "Dwarf", sex = "Male", class = "WARRIOR",
                level = 21, first = At(1500), last = At(4600), c = C, x = X, y = Y,
                groups = 2, seconds = 1800, dungeons = 1 },
            [RT.P3] = { name = "Quillon", race = "Gnome", sex = "Male", class = "MAGE",
                level = 13, first = At(1000), last = At(2400), c = C, x = X, y = Y,
                groups = { [RT.PC1] = 1 }, seconds = { [RT.PC1] = 1400 } },
        },
        recipes = { Mining = { ["Smelt Copper"] = true } },
        skills = { Mining = { 75, 75 } },
        totals = { kills = 70, killXP = 30000, questXP = 450, deaths = 2, quests = 1,
            instances = 1, distance = 12000, flown = 0 },
        played = 9000,
    }
end

-- Corvin Ashdale's: one evening with Mirela again, much later.
function RT.ShortJourney(guid)
    guid = guid or RT.B
    local function At(s) return T0 + s end
    return {
        version = 4,
        journeyId = guid .. ":" .. tostring(T0 + 19000),
        class = "MAGE",
        events = {
            { At(20000), "on", C, X, Y, 1, 0 },
            { At(20100), "grp", C, X, Y, "party", { RT.M1() }, nil, nil },
            { At(21000), "grpx", C, X, Y, { duration = 900, met = 1, levels = { [RT.P1] = 23 } } },
            { At(21100), "lvl", C, X, Y, 2 },
            { At(21200), "off", C, X, Y, 10 },
        },
        segments = { { m = "w", c = C, j = "l", t = At(20010), x = X, y = Y, d = "5,3,3" } },
        kills = { d = "", last = 0, names = {} },
        levels = { [2] = { t = At(21100) } },
        people = {
            [RT.P1] = { name = "Mirela-Thornwood", race = "Human", sex = "Female", class = "PRIEST",
                level = 23, guild = "Lantern Watch", first = At(20100), last = At(21000),
                groups = { [RT.PC1] = 1 }, seconds = { [RT.PC1] = 900 } },
        },
        totals = { kills = 0, killXP = 0, questXP = 0, deaths = 0, quests = 0, instances = 0,
            distance = 50, flown = 0 },
    }
end

-- A journey no import may read: a beta character's, or a friend's.
local function Foreign(guid, person, personName)
    local function At(s) return T0 + s end
    return {
        version = 4,
        journeyId = guid .. ":0",
        events = {
            { At(30000), "grp", C, X, Y, "party", { { person, personName, "Orc", "Male", "ROGUE", 30 } }, nil, nil },
            { At(30500), "grpx", C, X, Y, { duration = 500, met = 1 } },
            { At(30600), "lvl", C, X, Y, 31 },
        },
        segments = { { m = "w", c = C, t = At(30000), x = X, y = Y, d = "5,1,1" } },
        kills = { d = "", last = 0, names = {} },
        levels = {},
        people = { [person] = { name = personName, class = "ROGUE", level = 30,
            first = At(30000), last = At(30500), groups = { [RT.PC1] = 1 } } },
    }
end

--------------------------------------------------------------------------
-- The save
--------------------------------------------------------------------------

-- Fresh tables each call. opts.self: the GUID of the character logged in,
-- which then has a roster entry with a stale copy (its first three events)
-- and the live RoadToSixtyCharDB (the whole journey), as RT60 keeps both;
-- the import must prefer the live one. Without it, RoadToSixtyCharDB is a
-- fresh character's (no journey worth reading), as for someone logged in
-- on a character RT60 never recorded.
function RT.Save(opts)
    opts = opts or {}
    local seen = T0 + 25000

    local roster = {
        [RT.A] = { name = "Testa Brightwell", realm = "Testrealm", guid = RT.A, class = "WARRIOR",
            level = 12, zone = 1412, c = C, x = X, y = Y, seen = seen, played = 9000,
            journey = RT.Journey(RT.A) },
        [RT.B] = { name = "Corvin Ashdale", realm = "Testrealm", guid = RT.B, class = "MAGE",
            level = 2, zone = 1412, c = C, x = X, y = Y, seen = seen - 100, played = 1200,
            journey = RT.ShortJourney(RT.B) },
        [RT.GONE] = { name = "Gonelda Ash", realm = "Testrealm", guid = RT.GONE, class = "ROGUE",
            level = 31, seen = RT.LAUNCH - 86400, journey = Foreign(RT.GONE, RT.P_GONE, "Gonelda-Ash") },
        -- Saved before the journey copy: absolute points, no journey.
        [RT.LEGACY] = { name = "Lorne Path", realm = "Testrealm", guid = RT.LEGACY, class = "HUNTER",
            level = 8, seen = seen, path = { { c = C, d = "-2000,-2000;-2010,-2000;" } } },
        [RT.LEGACY_KEY] = { name = "Pell", realm = "Testrealm", class = "DRUID", level = 5,
            seen = seen, path = { { c = C, d = "-2100,-2100;" } } },
    }

    local char = { version = 4, journeyId = nil, segments = {}, events = {}, levels = {},
        kills = { d = "", last = 0, names = {} }, recipes = {}, people = {},
        totals = { kills = 0, killXP = 0, questXP = 0, deaths = 0, quests = 0, instances = 0,
            distance = 0, flown = 0 } }

    if opts.self then
        local live = RT.Journey(opts.self)
        local stale = RT.Journey(opts.self)
        for i = #stale.events, 4, -1 do stale.events[i] = nil end
        roster[opts.self] = { name = "Ulverston Nye", realm = "Testrealm", guid = opts.self,
            class = "WARRIOR", level = 12, zone = 1412, c = C, x = X, y = Y, seen = seen,
            played = 9000, journey = stale }
        char = live
    end

    local db = {
        pc = RT.PC1,
        greet = true,
        showPaths = {},
        hidden = {},
        roster = roster,
        friends = {
            ["Friendly Fae-Testrealm"] = { key = "Friendly Fae-Testrealm", name = "Friendly Fae",
                class = "SHAMAN", level = 30, seen = seen,
                journey = Foreign(RT.FRIEND, RT.P_FRIEND, "Fennick-Moss") },
        },
    }
    return { db = db, char = char }
end

return RT
