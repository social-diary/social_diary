-- Group finder slips, the two lookups under them (dossier: group-finder-
-- slips, "Interfaces"): who in the diary a listed name is (ns.Names.Find),
-- and which runs were shared with them (ns.Instances.Shared).
--
-- Written from the dossier, not from the code. The group finder hands over
-- a name and nothing else ("First Surname", no realm, no GUID), so a wrong
-- match here is a slip of paper saying the wrong thing about a stranger:
-- most of this file is about when Find has to say nothing.

local T = ...
local mock, F = T.mock, T.F
local Section, Check, Eq = T.Section, T.Check, T.Eq
local HOUR = 3600
local ns = T.Boot()

T.BlankDiary()

local Names, Instances = ns.Names, ns.Instances
Check(type(Names) == "table" and type(Names.Find) == "function", "ns.Names.Find is not there (Core/Names.lua)")
Check(type(Names.Reset) == "function", "ns.Names.Reset is not there")
Check(type(Instances.Shared) == "function", "ns.Instances.Shared is not there")

local function Guid(i) return ("Player-4620-0E%06X"):format(i) end

-- Someone the addon has read the name of, and no more.
local function Known(guid, first, surname)
    return ns.Characters.Observe(guid, { first = first, surname = surname, level = 20, faction = "Horde" })
end

-- ... and written into the diary.
local function Entry(guid, first, surname)
    Known(guid, first, surname)
    local entry, added = ns.Diary.Add(guid, { source = "test", quiet = true })
    Check(entry ~= nil and added, "the test could not add " .. first .. " to the diary")
    return guid
end

-- Find's two answers at once, and that it raised nothing.
local function Finds(name, guid, hits, what)
    local ok, got, n = pcall(Names.Find, name)
    Check(ok, what .. ": Find raised " .. tostring(got))
    Eq(got, guid, what)
    if guid == nil then Eq(n, hits, what .. " (hits)") end
end

local BRAM, GARRICK, PUG = F.STRANGER.guid, F.GARRICK.guid, F.PUG.guid

--------------------------------------------------------------------------
Section("Find: nobody in the diary")

Finds("Bram Redfen", nil, 0, "an empty diary")

-- Read, never added: a character record is not a diary entry (decision 1,
-- "diary entries now").
Known(PUG, "Norwood", "Sparks")
Finds("Norwood Sparks", nil, 0, "someone the diary only has a record of")

--------------------------------------------------------------------------
Section("Find: one entry, by the whole name")

Entry(BRAM, "Bram", "Redfen")
Entry(GARRICK, "Garrick", "Fallow")

Finds("Bram Redfen", BRAM, nil, "the name as the group finder gives it")
Finds("Garrick Fallow", GARRICK, nil, "the second entry")
Finds("bram redfen", BRAM, nil, "lower case")
Finds("BRAM REDFEN", BRAM, nil, "upper case")
Finds("Bram Redfen-ClassicBetaPvE", BRAM, nil, "a realm tail")
Finds("Norwood Sparks", nil, 0, "the record beside two entries")

-- Never the first name alone: a row for another "Bram" must stay bare.
Finds("Bram", nil, 0, "the first name alone, of an entry with a surname")
Finds("Redfen", nil, 0, "the surname alone")
Finds("Bram Fallow", nil, 0, "one entry's first name with another's surname")
Finds("Bram Redfenn", nil, 0, "a longer surname")
Finds("Bram Red", nil, 0, "the start of the surname")
Finds("Bram-ClassicBetaPvE", nil, 0, "the first name alone, with a realm tail")

--------------------------------------------------------------------------
Section("Find: an entry without a surname")

local HALE = Entry(Guid(1), "Hale")
Finds("Hale", HALE, nil, "no surname on either side")
Finds("hale", HALE, nil, "no surname, lower case")
Finds("Hale-ClassicBetaPvE", HALE, nil, "no surname, a realm tail")
Finds("Hale Brook", nil, 0, "a given surname the entry does not have")

-- "Bram" beside "Bram Redfen": each is found by its own whole name, and
-- neither counts against the other.
local BARE = Entry(Guid(2), "Bram")
Finds("Bram", BARE, nil, "the entry with no surname, beside one with")
Finds("Bram Redfen", BRAM, nil, "the entry with a surname, beside one without")
ns.Diary.Remove(BARE)
Finds("Bram", nil, 0, "the first name alone, once the bare entry is gone")

--------------------------------------------------------------------------
Section("Find: what is not a name")

Finds(nil, nil, 0, "nil")
Finds("", nil, 0, "an empty string")
Finds(42, nil, 0, "a number")
Finds(true, nil, 0, "a boolean")
Finds({ "Bram Redfen" }, nil, 0, "a table")
Finds(function() end, nil, 0, "a function")

-- A chat lockdown hands the listing's names over secret (API docs): the
-- slip says nothing, and the list must not break for it.
local secret = mock.secret("Bram Redfen")
Check(ns.IsSecret(secret), "the test's secret is not one")
Finds(secret, nil, 0, "a secret name")
-- ... and the lookup is as it was afterwards.
Finds("Bram Redfen", BRAM, nil, "after a secret name")

--------------------------------------------------------------------------
Section("Find: two entries of one name")

-- Asked first, so an index is built before the second one is added.
Finds("Garrick Fallow", GARRICK, nil, "before the namesake")
local TWIN = Entry(Guid(3), "Garrick", "Fallow")
Finds("Garrick Fallow", nil, 2, "two entries of one name")
Finds("garrick fallow-ClassicBetaPvE", nil, 2, "two entries, lower case with a realm tail")
Finds("Bram Redfen", BRAM, nil, "someone else, beside the two")

-- A record of the same name that is not in the diary is no third.
Known(Guid(4), "Garrick", "Fallow")
Finds("Garrick Fallow", nil, 2, "two entries and a record of one name")

ns.Diary.Remove(TWIN)
Finds("Garrick Fallow", GARRICK, nil, "one of the two taken out again")

-- ... and a record of an entry's name does not make the entry doubtful.
Finds("Garrick Fallow", GARRICK, nil, "an entry and a record of one name")

--------------------------------------------------------------------------
Section("Find: the index follows the diary")

Finds("Norwood Sparks", nil, 0, "before they were added")
ns.Diary.Add(PUG, { source = "test", quiet = true })
Finds("Norwood Sparks", PUG, nil, "added after the index was built")

ns.Diary.Remove(PUG)
Finds("Norwood Sparks", nil, 0, "removed, their record kept")
Check(ns.Characters.Get(PUG) ~= nil, "the test's removal took the record too")

ns.Diary.Add(PUG, { source = "test", quiet = true })
Finds("Norwood Sparks", PUG, nil, "added a second time")
ns.Diary.Remove(PUG, "purge")
Finds("Norwood Sparks", nil, 0, "removed with everything about them")

--------------------------------------------------------------------------
Section("Find: a renamed character, by the latest name only")

local WREN = Entry(Guid(5), "Wren", "Oakes")
Finds("Wren Oakes", WREN, nil, "before the rename")

mock.now = mock.now + HOUR
Known(WREN, "Wren", "Marlow")
local first, surname = ns.Characters.Name(WREN)
Eq(ns.JoinName(first, surname), "Wren Marlow", "the test's rename did not take")
Finds("Wren Marlow", WREN, nil, "the latest name")
Finds("Wren Oakes", nil, 0, "an earlier name")

-- The name they left is free: someone else who took it is found by it,
-- alone.
local TAKER = Entry(Guid(6), "Wren", "Oakes")
Finds("Wren Oakes", TAKER, nil, "another entry under the name someone left")
Finds("Wren Marlow", WREN, nil, "the renamed one, beside whoever took the old name")

-- A first name that changed too.
mock.now = mock.now + HOUR
Known(TAKER, "Linnet", "Oakes")
Finds("Linnet Oakes", TAKER, nil, "a new first name")
Finds("Wren Oakes", nil, 0, "the old first name")

--------------------------------------------------------------------------
Section("Find: Reset drops the index")

-- A diary changed where no add or remove tells of it (a wipe, an import):
-- after Reset the next Find reads the diary as it is now.
Finds("Bram Redfen", BRAM, nil, "before the diary was changed underneath")
local kept = ns.db.diary[BRAM]
ns.db.diary[BRAM] = nil
Names.Reset()
Finds("Bram Redfen", nil, 0, "after Reset, an entry that is gone")
Finds("Garrick Fallow", GARRICK, nil, "after Reset, an entry that stayed")

ns.db.diary[BRAM] = kept
Names.Reset()
Finds("Bram Redfen", BRAM, nil, "after Reset, an entry that is back")

-- Twice in a row, and before any Find, is nothing.
Names.Reset()
Names.Reset()
Finds("Bram Redfen", BRAM, nil, "after two Resets")

--------------------------------------------------------------------------
Section("Find: packed strangers stay packed (stage 2's seam)")

do
    mock.Reset()
    local ns = T.Boot()
    T.BlankDiary()
    local Names = ns.Names
    local now = mock.now
    local MULGORE = { mapID = 1412, x = 0.421, y = 0.616, zone = "Mulgore", subZone = "Bloodhoof Village" }

    local function Finds(name, guid, hits, what)
        local ok, got, n = pcall(Names.Find, name)
        Check(ok, what .. ": Find raised " .. tostring(got))
        Eq(got, guid, what)
        if guid == nil then Eq(n, hits, what .. " (hits)") end
    end

    -- Seen twice at the roadside, nothing more: packed, a line each.
    local function Stranger(guid, first, surname)
        ns.Characters.Observe(guid, { first = first, surname = surname, time = now - 3 * HOUR })
        ns.Sightings.Record(guid, { source = "plate" }, MULGORE, now - 2 * HOUR)
        ns.Sightings.Record(guid, { source = "plate" }, MULGORE, now - HOUR)
    end
    local ALDER, NAMESAKE, OTHER = Guid(0x10), Guid(0x11), Guid(0x12)
    Stranger(ALDER, "Alder", "Voss")
    Stranger(NAMESAKE, "Tamsin", "Reed")
    Stranger(OTHER, "Corwin", "Ashby")

    local ENTRY = Guid(0x13)
    ns.Characters.Observe(ENTRY, { first = "Tamsin", surname = "Reed", level = 20, faction = "Horde" })
    ns.Diary.Add(ENTRY, { source = "test", quiet = true })

    ns.Strangers.Pack()
    local function Packed(what)
        for _, guid in ipairs({ ALDER, NAMESAKE, OTHER }) do
            Eq(type(ns.db.strangers[guid]), "string", what .. ": " .. guid .. " is not packed")
            Check(ns.Strangers.Packed(guid), what .. ": Strangers.Packed says no of " .. guid)
            Eq(rawget(ns.db.characters, guid), nil, what .. ": " .. guid .. " has a record again")
        end
    end
    Packed("before any lookup")
    Check(not ns.Strangers.Packed(ENTRY), "the test's diary entry was packed")

    -- A stranger of that name and nobody in the diary: nothing, and no
    -- line opened to find that out.
    Names.Reset()
    Finds("Alder Voss", nil, 0, "a packed stranger's name")
    Packed("after asking for a packed stranger's name")
    Finds("alder voss-ClassicBetaPvE", nil, 0, "a packed stranger's name, lower case with a realm tail")
    Finds("Alder", nil, 0, "a packed stranger's first name")
    Packed("after asking again")

    -- A stranger of an entry's name: the entry, not a doubt between two.
    Finds("Tamsin Reed", ENTRY, nil, "an entry with a packed namesake")
    Packed("after asking for an entry with a packed namesake")

    -- A name nobody has, and what is not a name.
    Finds("Nobody Atall", nil, 0, "a name nobody has")
    Finds(nil, nil, 0, "nil, with strangers packed")
    Finds(mock.secret("Alder Voss"), nil, 0, "a secret name, with strangers packed")
    Packed("after the names nobody has")

    -- The index built afresh with strangers packed does not open them
    -- either.
    Names.Reset()
    Finds("Corwin Ashby", nil, 0, "a packed stranger's name, on a fresh index")
    Finds("Tamsin Reed", ENTRY, nil, "the entry, on a fresh index")
    Packed("after a fresh index")

    -- Changing the diary beside them leaves them too.
    ns.Diary.Remove(ENTRY)
    Finds("Tamsin Reed", nil, 0, "the entry removed, its packed namesake left")
    Packed("after the entry was removed")
end

--------------------------------------------------------------------------
Section("Shared: nobody, and nobody's runs")

do
    mock.Reset()
    local ns = T.Boot()
    T.BlankDiary()
    local Instances = ns.Instances
    local A, B, C = F.STRANGER.guid, F.GARRICK.guid, F.PUG.guid

    local function Member(guid, first) return { guid = guid, first = first } end

    local function Empty(shared, what)
        Check(type(shared) == "table", what .. ": not a table")
        Eq(shared.total, 0, what .. ": total")
        Eq(shared.here, 0, what .. ": here")
        Eq(shared.last, nil, what .. ": last")
        Check(type(shared.runs) == "table", what .. ": runs is not a table")
        Eq(#shared.runs, 0, what .. ": runs")
        Eq(next(shared.runs), nil, what .. ": runs holds something")
    end

    local function Shared(guid, instanceID, what)
        local ok, shared = pcall(Instances.Shared, guid, instanceID)
        Check(ok, what .. ": Shared raised " .. tostring(shared))
        return shared
    end

    Empty(Shared(nil, nil, "nobody"), "nobody")
    Empty(Shared(nil, 129, "nobody, a dungeon given"), "nobody, a dungeon given")
    Empty(Shared("Player-4620-0E0FFFFF", nil, "an unknown GUID"), "an unknown GUID")
    Empty(Shared("Player-4620-0E0FFFFF", 129, "an unknown GUID, a dungeon given"), "an unknown GUID, a dungeon given")
    Empty(Shared(mock.secret(A), 129, "a secret GUID"), "a secret GUID")

    -- In the diary, never in a dungeon together.
    ns.Characters.Observe(A, { first = "Bram", surname = "Redfen", level = 30, faction = "Horde" })
    ns.Diary.Add(A, { source = "test", quiet = true })
    Empty(Shared(A, nil, "an entry with no visits"), "an entry with no visits")
    Empty(Shared(A, 129, "an entry with no visits, a dungeon given"), "an entry with no visits, a dungeon given")

    -- Visits there are, none of them theirs.
    Instances.New({ instanceID = 129, name = "Razorfen Downs", startedAt = 50, endedAt = 60,
        members = { Member(B, "Garrick") } })
    Instances.New({ instanceID = 43, name = "Wailing Caverns", startedAt = 70, members = {} })
    Instances.New({ instanceID = 48, name = "Blackfathom Deeps", startedAt = 80 })
    Empty(Shared(A, nil, "an entry in nobody's visits"), "an entry in nobody's visits")
    Empty(Shared(A, 129, "a dungeon only others ran"), "a dungeon only others ran")

    ----------------------------------------------------------------------
    Section("Shared: the runs with one person")

    -- Stored out of order on purpose: nothing may lean on the order the
    -- visits were made in. With A:
    --   Razorfen Downs (129)    3   at 100, 500, 300   the newest is the middle one stored
    --   Wailing Caverns (43)    2   at 200, 900
    --   Shadowfang Keep (33)    2   at 400, 800
    --   The Deadmines (36)      1   at 1000            the newest of all, the least run
    -- Without A: the visits above, and a Razorfen Downs at 2000.
    local function Visit(instanceID, name, startedAt, ...)
        return Instances.New({ instanceID = instanceID, name = name, startedAt = startedAt,
            endedAt = startedAt + 40, members = { ... } })
    end
    local a, b, c = Member(A, "Bram"), Member(B, "Garrick"), Member(C, "Norwood")

    Visit(33, "Shadowfang Keep", 400, b, a)
    Visit(129, "Klingenhuegel", 100, a, b)
    Visit(36, "The Deadmines", 1000, c, a)
    Visit(129, "Razorfen Downs", 500, a)
    Visit(43, "Wailing Caverns", 200, a, c)
    Visit(129, "RFD", 300, c, b, a)
    Visit(43, "Wailing Caverns", 900, a)
    Visit(33, "Shadowfang Keep", 800, a, b)
    Visit(129, "Razorfen Downs, without them", 2000, b, c)

    local visits = #Instances.All()

    local s = Shared(A, 129, "A, for Razorfen Downs")
    Eq(s.total, 8, "total")
    Eq(s.here, 3, "here, for the dungeon asked about")
    Eq(s.last, 1000, "last: the newest of all their visits")
    Eq(#s.runs, 4, "the number of dungeons")

    local function Run(i, instanceID, name, count, last)
        local run = s.runs[i]
        Check(type(run) == "table", "run " .. i .. " is missing")
        Eq(run.instanceID, instanceID, "run " .. i .. ": instanceID")
        Eq(run.name, name, "run " .. i .. ": name")
        Eq(run.count, count, "run " .. i .. ": count")
        Eq(run.last, last, "run " .. i .. ": last")
    end
    -- Most run first; of the two run twice, the more recent first. The
    -- one visit nobody outdoes for recency still comes last.
    Run(1, 129, "Razorfen Downs", 3, 500)
    Run(2, 43, "Wailing Caverns", 2, 900)
    Run(3, 33, "Shadowfang Keep", 2, 800)
    Run(4, 36, "The Deadmines", 1, 1000)

    -- The counts add up to the total.
    local sum = 0
    for i = 1, #s.runs do sum = sum + s.runs[i].count end
    Eq(sum, s.total, "the runs' counts against the total")

    -- `here` is the argument's, whatever leads the list.
    Eq(Shared(A, 36, "A, for The Deadmines").here, 1, "here, for the least run")
    Eq(Shared(A, 33, "A, for Shadowfang Keep").here, 2, "here, for one run twice")
    Eq(Shared(A, 48, "A, for a dungeon only others were in").here, 0, "here, for a dungeon never run with them")
    Eq(Shared(A, 999, "A, for an unknown dungeon").here, 0, "here, for an unknown dungeon")
    Eq(Shared(A, nil, "A, no dungeon given").here, 0, "here, with no dungeon given")

    -- The dungeon asked about changes `here` and nothing else.
    local plain = Shared(A, nil, "A, no dungeon given")
    Eq(plain.total, 8, "total, with no dungeon given")
    Eq(plain.last, 1000, "last, with no dungeon given")
    Eq(#plain.runs, 4, "the dungeons, with no dungeon given")
    Eq(plain.runs[1].instanceID, 129, "the order, with no dungeon given")
    Eq(plain.runs[4].instanceID, 36, "the order's end, with no dungeon given")

    -- Someone else's runs are their own: B was in five of these, and in
    -- the two A was not.
    --   Razorfen Downs (129)    4   at 50, 100, 300, 2000
    --   Shadowfang Keep (33)    2   at 400, 800
    s = Shared(B, 33, "B")
    Eq(s.total, 6, "B: total")
    Eq(s.here, 2, "B: here")
    Eq(s.last, 2000, "B: last")
    Eq(#s.runs, 2, "B: the number of dungeons")
    Run(1, 129, "Razorfen Downs, without them", 4, 2000)
    Run(2, 33, "Shadowfang Keep", 2, 800)

    -- Asking writes nothing and changes no visit.
    Eq(#Instances.All(), visits, "Shared added or dropped a visit")
    Eq(#Instances.For(A), 8, "Shared changed who was in a visit")

    ----------------------------------------------------------------------
    Section("Shared: a tie in count goes to the more recent")

    -- The order above with the two tied dungeons the other way round in
    -- time: a later Shadowfang Keep run lifts both its count and its last
    -- over Wailing Caverns', and a later Wailing Caverns run ties the
    -- count again with the newer last.
    Visit(33, "Shadowfang Keep", 1100, a)
    s = Shared(A, 33, "A, a third Shadowfang Keep")
    Eq(s.total, 9, "total, one more")
    Eq(s.here, 3, "here, one more")
    Eq(s.last, 1100, "last, one more")
    -- Three and three: Shadowfang Keep (1100) before Razorfen Downs (500).
    Run(1, 33, "Shadowfang Keep", 3, 1100)
    Run(2, 129, "Razorfen Downs", 3, 500)
    Run(3, 43, "Wailing Caverns", 2, 900)
    Run(4, 36, "The Deadmines", 1, 1000)

    ----------------------------------------------------------------------
    Section("Shared: visits without an instanceID go by their name")

    do
        mock.Reset()
        local ns = T.Boot()
        T.BlankDiary()
        local Instances = ns.Instances
        local D = "Player-4620-0E000021"
        local d = { guid = D, first = "Isolde" }

        Instances.New({ name = "Ragefire Chasm", startedAt = 300, members = { d } })
        Instances.New({ name = "Gnomeregan", startedAt = 700, members = { d } })
        Instances.New({ name = "Ragefire Chasm", startedAt = 600, members = { d } })
        Instances.New({ instanceID = 129, name = "Razorfen Downs", startedAt = 100, members = { d } })

        local ok, s = pcall(Instances.Shared, D, 129)
        Check(ok, "Shared raised on visits without an instanceID: " .. tostring(s))
        Eq(s.total, 4, "total")
        Eq(s.here, 1, "here: the one visit with that id")
        Eq(s.last, 700, "last")
        Eq(#s.runs, 3, "two names and an id make three groups")

        Eq(s.runs[1].name, "Ragefire Chasm", "the name run twice leads")
        Eq(s.runs[1].count, 2, "the name run twice: count")
        Eq(s.runs[1].last, 600, "the name run twice: last")
        Eq(s.runs[1].instanceID, nil, "a group by name has no instanceID")

        -- One each: Gnomeregan (700) before Razorfen Downs (100).
        Eq(s.runs[2].name, "Gnomeregan", "of the two run once, the more recent")
        Eq(s.runs[2].count, 1, "Gnomeregan: count")
        Eq(s.runs[2].instanceID, nil, "Gnomeregan has no instanceID")
        Eq(s.runs[3].name, "Razorfen Downs", "the one with an id, run longest ago")
        Eq(s.runs[3].instanceID, 129, "the one with an id keeps it")
        Eq(s.runs[3].last, 100, "Razorfen Downs: last")

        -- No dungeon given: the visits without an id are not "here".
        ok, s = pcall(Instances.Shared, D)
        Check(ok, "Shared raised with no dungeon given: " .. tostring(s))
        Eq(s.here, 0, "here, with no dungeon given, beside visits without an id")
        Eq(s.total, 4, "total, with no dungeon given")
    end

    ----------------------------------------------------------------------
    Section("Shared: a forgotten person shared nothing")

    do
        mock.Reset()
        local ns = T.Boot()
        T.BlankDiary()
        local Instances = ns.Instances
        local E, G = "Player-4620-0E000031", "Player-4620-0E000032"
        ns.Characters.Observe(E, { first = "Orrin", surname = "Vale" })
        ns.Characters.Observe(G, { first = "Maud", surname = "Thistle" })
        Instances.New({ instanceID = 129, name = "Razorfen Downs", startedAt = 100,
            members = { { guid = E, first = "Orrin" }, { guid = G, first = "Maud" } } })
        Eq(Instances.Shared(E, 129).total, 1, "before forgetting")

        ns.Characters.Forget(E)
        local s = Instances.Shared(E, 129)
        Eq(s.total, 0, "forgotten: total")
        Eq(s.here, 0, "forgotten: here")
        Eq(#s.runs, 0, "forgotten: runs")
        -- ... and whoever stood beside them still has the run.
        s = Instances.Shared(G, 129)
        Eq(s.total, 1, "the other member: total")
        Eq(s.here, 1, "the other member: here")
    end
end
