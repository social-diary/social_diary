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

--------------------------------------------------------------------------
-- Stage 2: people who are not in the diary (dossier, "Stage 2", signed
-- 9 Dec 2026). Find(name, true) also knows the members of recorded runs
-- and the people with a dealing in the buffer; Interactions.Dealings says
-- what those dealings were. Everything above is Find without `wide`, and
-- stands as it is.
--------------------------------------------------------------------------

do
    mock.Reset()
    local ns = T.Boot()
    T.BlankDiary()
    ns.db.instances = ns.db.instances or {}
    local Names, Instances, Interactions = ns.Names, ns.Instances, ns.Interactions
    local now = mock.now
    local ME = F.SELF.guid

    local function Guid(i) return ("Player-4620-0F%06X"):format(i) end

    -- Find's two answers, wide or not, and that it raised nothing. A hit
    -- on the wide side is `guid, 1`.
    local function Finds(name, wide, guid, hits, what)
        local ok, got, n = pcall(Names.Find, name, wide)
        Check(ok, what .. ": Find raised " .. tostring(got))
        Eq(got, guid, what)
        if guid == nil or wide then Eq(n, hits, what .. " (hits)") end
    end
    local function Wide(name, guid, hits, what) Finds(name, true, guid, hits, what) end
    local function Narrow(name, guid, hits, what) Finds(name, nil, guid, hits, what) end

    local function Member(guid, first, surname) return { guid = guid, first = first, surname = surname } end
    -- A run with the user in it, as every run has.
    local function Run(name, startedAt, ...)
        return Instances.New({ instanceID = 129, name = name, startedAt = startedAt, endedAt = startedAt + 40,
            members = { Member(ME, "Ulverston", "Nye"), ... } })
    end
    local function Known(guid, first, surname)
        return ns.Characters.Observe(guid, { first = first, surname = surname, level = 20, faction = "Horde" })
    end
    local function Row(guid, kind, at)
        local row = Interactions.Add(guid, kind, { time = at })
        Check(row ~= nil, "the test could not write a " .. kind .. " row")
        Check(not ns.Diary.IsDiary(guid), "a " .. kind .. " row put the test's stranger into the diary")
        return row
    end

    Check(ns.Rows.Get("level_up").observed == true, "level_up is no longer an observed kind: the test needs another")
    Check(ns.Rows.Get("trade").observed ~= true, "trade became an observed kind: the test needs another")

    local ENTRY = Guid(1)       -- in the diary
    local MATE = Guid(2)        -- a run mate, nothing else
    local DEALT = Guid(3)       -- traded with, nothing else
    local WATCHED = Guid(4)     -- only seen levelling up

    Known(ENTRY, "Bram", "Redfen")
    ns.Diary.Add(ENTRY, { source = "test", quiet = true })

    ----------------------------------------------------------------------
    Section("wide Find: an empty book of runs and dealings")

    Wide("Bram Redfen", ENTRY, 1, "a diary entry, wide")
    Wide("Odalys Brenn", nil, 0, "a run mate before any run")
    Wide("Sorrel Finch", nil, 0, "a dealing before any row")

    ----------------------------------------------------------------------
    Section("wide Find: run mates")

    -- Written through the addon's own API after the index was built: the
    -- next Find has them.
    Run("Razorfen Downs", now - 5000, Member(MATE, "Odalys", "Brenn"))
    Wide("Odalys Brenn", MATE, 1, "a run mate")
    Narrow("Odalys Brenn", nil, 0, "a run mate, without wide")
    Finds("Odalys Brenn", false, nil, 0, "a run mate, wide false")
    Wide("odalys brenn", MATE, 1, "a run mate, lower case")
    Wide("ODALYS BRENN-ClassicBetaPvE", MATE, 1, "a run mate, upper case with a realm tail")
    Wide("Odalys", nil, 0, "a run mate's first name alone")
    Wide("Brenn", nil, 0, "a run mate's surname alone")
    Wide("Odalys Redfen", nil, 0, "a run mate's first name with an entry's surname")
    Wide("Odalys Bren", nil, 0, "the start of a run mate's surname")
    Wide("Bram Redfen", ENTRY, 1, "the diary entry, beside a run mate")
    Narrow("Bram Redfen", ENTRY, nil, "the diary entry, without wide, beside a run mate")

    -- In a second run: still one person.
    Run("Wailing Caverns", now - 4000, Member(MATE, "Odalys", "Brenn"))
    Wide("Odalys Brenn", MATE, 1, "a run mate of two runs")

    -- A member read by first name only is found by that whole name.
    local BARE = Guid(5)
    Run("Shadowfang Keep", now - 3900, Member(BARE, "Perrin"))
    Wide("Perrin", BARE, 1, "a run mate with no surname")
    Wide("Perrin Brenn", nil, 0, "a surname the run mate does not have")

    ----------------------------------------------------------------------
    Section("wide Find: a run mate's name is their newest visit's")

    -- Stored newest first, so "the last one written" is the wrong answer.
    local RENAMED = Guid(6)
    Run("The Deadmines", now - 1000, Member(RENAMED, "Edda", "Marsh"))
    Run("The Deadmines", now - 9000, Member(RENAMED, "Edda", "Crane"))
    Run("The Deadmines", now - 6000, Member(RENAMED, "Edda", "Crane"))
    Wide("Edda Marsh", RENAMED, 1, "the name on the newest visit")
    Wide("Edda Crane", nil, 0, "the name on older visits")

    -- The name they left, on someone else's newer run: that someone, alone.
    local TAKER = Guid(7)
    Run("Gnomeregan", now - 500, Member(TAKER, "Edda", "Crane"))
    Wide("Edda Crane", TAKER, 1, "another run mate under the name someone left")
    Wide("Edda Marsh", RENAMED, 1, "the renamed run mate, beside whoever took the old name")

    ----------------------------------------------------------------------
    Section("wide Find: dealings in the buffer")

    Known(DEALT, "Sorrel", "Finch")
    Wide("Sorrel Finch", nil, 0, "a character record alone, wide")
    Row(DEALT, "trade", now - 300)
    Wide("Sorrel Finch", DEALT, 1, "someone traded with")
    Narrow("Sorrel Finch", nil, 0, "someone traded with, without wide")
    Wide("sorrel finch-ClassicBetaPvE", DEALT, 1, "someone traded with, lower case with a realm tail")
    Wide("Sorrel", nil, 0, "their first name alone")

    local JOINED, WHISPERED = Guid(8), Guid(9)
    Known(JOINED, "Ianthe", "Rook")
    Row(JOINED, "group_join", now - 200)
    Wide("Ianthe Rook", JOINED, 1, "someone grouped with")
    Known(WHISPERED, "Corbin", "Hale")
    Row(WHISPERED, "whisper_in", now - 100)
    Wide("Corbin Hale", WHISPERED, 1, "someone who whispered")

    -- Only seen levelling up: an observed row is no dealing.
    Known(WATCHED, "Tobin", "Lark")
    Row(WATCHED, "level_up", now - 50)
    Wide("Tobin Lark", nil, 0, "someone with only an observed row")
    -- ... until there is a dealing too.
    Row(WATCHED, "trade", now - 40)
    Wide("Tobin Lark", WATCHED, 1, "an observed row and a trade")

    -- Their latest name, as the diary's entries: the earlier one is free.
    mock.now = mock.now + HOUR
    Known(DEALT, "Sorrel", "Wick")
    Names.Reset()   -- a stranger's rename is not the diary's to announce
    Wide("Sorrel Wick", DEALT, 1, "a dealt-with stranger's latest name")
    Wide("Sorrel Finch", nil, 0, "a dealt-with stranger's earlier name")

    ----------------------------------------------------------------------
    Section("wide Find: one person in several sources")

    -- The diary entry is a run mate and was traded with: one person.
    Run("Razorfen Kraul", now - 800, Member(ENTRY, "Bram", "Redfen"))
    Interactions.Add(ENTRY, "trade", { time = now - 700 })
    Wide("Bram Redfen", ENTRY, 1, "a diary entry who is a run mate and was traded with")
    Narrow("Bram Redfen", ENTRY, nil, "the same entry, without wide")

    -- Dealt with and a run mate.
    Run("Razorfen Kraul", now - 600, Member(JOINED, "Ianthe", "Rook"))
    Wide("Ianthe Rook", JOINED, 1, "a run mate who was also grouped with outside")

    -- The record's latest name wins over the visit's, for the buffer ...
    local MOVED = Guid(10)
    Run("Scarlet Monastery", now - 2000, Member(MOVED, "Maren", "Holt"))
    Wide("Maren Holt", MOVED, 1, "a run mate under the visit's name")
    Known(MOVED, "Maren", "Quist")
    Row(MOVED, "trade", now - 150)
    Wide("Maren Quist", MOVED, 1, "a run mate in the buffer, by the record's name")
    Wide("Maren Holt", nil, 0, "a run mate in the buffer, by the visit's older name")

    -- ... and for the diary.
    local KEPT = Guid(11)
    Run("Uldaman", now - 2500, Member(KEPT, "Linus", "Thorne"))
    Known(KEPT, "Linus", "Averill")
    ns.Diary.Add(KEPT, { source = "test", quiet = true })
    Wide("Linus Averill", KEPT, 1, "a diary entry who is a run mate, by the record's name")
    Wide("Linus Thorne", nil, 0, "a diary entry who is a run mate, by the visit's older name")
    Narrow("Linus Averill", KEPT, nil, "the same entry, without wide")
    Narrow("Linus Thorne", nil, 0, "the visit's older name, without wide")

    ----------------------------------------------------------------------
    Section("wide Find: several people of one name say nothing")

    -- A diary entry and a different run mate.
    local TWIN = Guid(12)
    Run("Zul'Farrak", now - 450, Member(TWIN, "Bram", "Redfen"))
    Wide("Bram Redfen", nil, 2, "a diary entry and a different run mate of one name")
    Narrow("Bram Redfen", ENTRY, nil, "without wide, the entry alone")

    -- Two run mates; the same two in a second run are still two.
    local TWO_A, TWO_B = Guid(13), Guid(14)
    Run("Maraudon", now - 440, Member(TWO_A, "Wilmot", "Ashe"))
    Wide("Wilmot Ashe", TWO_A, 1, "the first of two namesakes")
    Run("Maraudon", now - 430, Member(TWO_B, "Wilmot", "Ashe"))
    Wide("Wilmot Ashe", nil, 2, "two run mates of one name")
    Run("Maraudon", now - 420, Member(TWO_A, "Wilmot", "Ashe"), Member(TWO_B, "Wilmot", "Ashe"))
    Wide("Wilmot Ashe", nil, 2, "the same two run mates, in another run together")

    -- ... and someone dealt with makes three.
    local THIRD = Guid(15)
    Known(THIRD, "Wilmot", "Ashe")
    Row(THIRD, "whisper_out", now - 30)
    Wide("Wilmot Ashe", nil, 3, "two run mates and a dealing of one name")
    Wide("wilmot ashe-ClassicBetaPvE", nil, 3, "the three, lower case with a realm tail")
    Narrow("Wilmot Ashe", nil, 0, "the three, without wide")

    -- Someone only observed is not one of them.
    local FOURTH = Guid(16)
    Known(FOURTH, "Wilmot", "Ashe")
    Row(FOURTH, "level_up", now - 20)
    Wide("Wilmot Ashe", nil, 3, "an only-observed namesake counted")

    -- A dealing and a different run mate.
    local OTHER = Guid(17)
    Run("Blackfathom Deeps", now - 410, Member(OTHER, "Corbin", "Hale"))
    Wide("Corbin Hale", nil, 2, "a dealing and a different run mate of one name")

    ----------------------------------------------------------------------
    Section("wide Find: the user's own characters are nobody")

    -- In every run above, and never found.
    Wide("Ulverston Nye", nil, 0, "the user's own character, a member of every run")
    Wide("ulverston nye-ClassicBetaPvE", nil, 0, "the user's own character, as a listing spells it")
    Narrow("Ulverston Nye", nil, 0, "the user's own character, without wide")

    -- An alt: one of the user's own by the account's list, a member of a
    -- run made on the main.
    local ALT = "Player-4707-0ABCDEF2"
    Check(type(ns.OwnCharacters()) == "table", "the account's own characters are not a table")
    ns.OwnCharacters()[ALT] = { first = "Quillon", surname = "Nye", realm = "ClassicBetaPvE", level = 12 }
    Run("Stratholme", now - 400, Member(ALT, "Quillon", "Nye"))
    Names.Reset()
    Wide("Quillon Nye", nil, 0, "an alt of the user's, a member of a run")

    -- Their own are no namesake either: a run mate called as the user is
    -- found, alone.
    local ECHO = Guid(18)
    Run("Scholomance", now - 390, Member(ECHO, "Ulverston", "Nye"))
    Wide("Ulverston Nye", ECHO, 1, "a run mate with the user's name")

    ----------------------------------------------------------------------
    Section("wide Find: what is not a name")

    Wide(nil, nil, 0, "nil, wide")
    Wide("", nil, 0, "an empty string, wide")
    Wide(42, nil, 0, "a number, wide")
    Wide(true, nil, 0, "a boolean, wide")
    Wide({ "Odalys Brenn" }, nil, 0, "a table, wide")
    Wide(function() end, nil, 0, "a function, wide")
    local secret = mock.secret("Odalys Brenn")
    Check(ns.IsSecret(secret), "the test's secret is not one")
    Wide(secret, nil, 0, "a secret name, wide")
    Wide("Odalys Brenn", MATE, 1, "after a secret name, wide")
    Wide("Nobody Atall", nil, 0, "a name nobody has, wide")

    ----------------------------------------------------------------------
    Section("wide Find: the index follows the data")

    -- A diary add and remove of someone no run and no row knows.
    local LONE = Guid(19)
    Known(LONE, "Hesper", "Vane")
    Wide("Hesper Vane", nil, 0, "before they were added")
    ns.Diary.Add(LONE, { source = "test", quiet = true })
    Wide("Hesper Vane", LONE, 1, "added to the diary, wide")
    Narrow("Hesper Vane", LONE, nil, "added to the diary, without wide")
    ns.Diary.Remove(LONE)
    Wide("Hesper Vane", nil, 0, "removed from the diary, wide")
    Narrow("Hesper Vane", nil, 0, "removed from the diary, without wide")

    -- A diary entry who is a run mate, removed: a run mate still.
    ns.Diary.Remove(KEPT)
    Wide("Linus Averill", nil, 0, "removed from the diary: the record's name no longer theirs to be found by")
    Wide("Linus Thorne", KEPT, 1, "removed from the diary: a run mate under the visit's name")
    Narrow("Linus Thorne", nil, 0, "removed from the diary, without wide")

    -- A new row, with both indexes built.
    local LATE = Guid(20)
    Known(LATE, "Ottilie", "Fenn")
    Wide("Ottilie Fenn", nil, 0, "before the row")
    Row(LATE, "trade", now - 10)
    Wide("Ottilie Fenn", LATE, 1, "a row written after the index was built")

    -- A new visit, likewise.
    local NEWER = Guid(21)
    Wide("Jessamy Pike", nil, 0, "before the visit")
    Run("Dire Maul", now - 5, Member(NEWER, "Jessamy", "Pike"))
    Wide("Jessamy Pike", NEWER, 1, "a visit written after the index was built")

    -- Raw writes, as a wipe or an import makes them: after Reset.
    local RAW = Guid(22)
    local visit = Run("Dire Maul", now - 4)
    Wide("Rosalind Ember", nil, 0, "before the raw write")
    visit.members[#visit.members + 1] = Member(RAW, "Rosalind", "Ember")
    Names.Reset()
    Wide("Rosalind Ember", RAW, 1, "a member written raw, after Reset")
    table.remove(visit.members)
    Names.Reset()
    Wide("Rosalind Ember", nil, 0, "a member taken out raw, after Reset")

    local rows = ns.db.interactions[LATE]
    ns.db.interactions[LATE] = nil
    Names.Reset()
    Wide("Ottilie Fenn", nil, 0, "rows taken out raw, after Reset")
    ns.db.interactions[LATE] = rows
    Names.Reset()
    Wide("Ottilie Fenn", LATE, 1, "rows put back raw, after Reset")

    -- Forgotten (PRV-3): out of the runs and the buffer, so nobody.
    ns.Characters.Forget(MATE)
    Names.Reset()
    Wide("Odalys Brenn", nil, 0, "a forgotten run mate")
    ns.Characters.Forget(LATE)
    Names.Reset()
    Wide("Ottilie Fenn", nil, 0, "a forgotten dealing")

    -- The narrow side is as it was through all of it.
    Narrow("Edda Marsh", nil, 0, "a run mate, without wide, at the end")
    Narrow("Tobin Lark", nil, 0, "a dealing, without wide, at the end")
end

--------------------------------------------------------------------------
Section("wide Find: packed strangers stay packed")

do
    mock.Reset()
    local ns = T.Boot()
    T.BlankDiary()
    local Names, Instances = ns.Names, ns.Instances
    local now = mock.now
    local ME = F.SELF.guid
    local MULGORE = { mapID = 1412, x = 0.421, y = 0.616, zone = "Mulgore", subZone = "Bloodhoof Village" }
    local function Guid(i) return ("Player-4620-0F1%05X"):format(i) end

    local function Wide(name, guid, hits, what)
        local ok, got, n = pcall(Names.Find, name, true)
        Check(ok, what .. ": Find raised " .. tostring(got))
        Eq(got, guid, what)
        Eq(n, hits, what .. " (hits)")
    end

    local function Stranger(guid, first, surname)
        ns.Characters.Observe(guid, { first = first, surname = surname, time = now - 3 * HOUR })
        ns.Sightings.Record(guid, { source = "plate" }, MULGORE, now - 2 * HOUR)
        ns.Sightings.Record(guid, { source = "plate" }, MULGORE, now - HOUR)
    end

    -- PASSER: seen in passing, in no run, no row. NAMESAKE: the same, and
    -- called as a run mate is. BOTH: a run mate who is also a packed
    -- stranger (seen at the roadside, a record with nothing in the buffer).
    local PASSER, NAMESAKE, BOTH = Guid(1), Guid(2), Guid(3)
    local MATE, DEALT = Guid(4), Guid(5)
    Stranger(PASSER, "Alder", "Voss")
    Stranger(NAMESAKE, "Tamsin", "Reed")
    Stranger(BOTH, "Greer", "Lowe")

    local function Member(guid, first, surname) return { guid = guid, first = first, surname = surname } end
    Instances.New({ instanceID = 129, name = "Razorfen Downs", startedAt = now - 5000,
        members = { Member(ME, "Ulverston", "Nye"), Member(MATE, "Tamsin", "Reed"), Member(BOTH, "Greer", "Lowe") } })

    ns.Characters.Observe(DEALT, { first = "Sorrel", surname = "Finch", level = 20, faction = "Horde" })
    ns.Interactions.Add(DEALT, "trade", { time = now - 300 })

    ns.Strangers.Pack()
    local function Packed(what)
        for _, guid in ipairs({ PASSER, NAMESAKE, BOTH }) do
            Eq(type(ns.db.strangers[guid]), "string", what .. ": " .. guid .. " is not packed")
            Check(ns.Strangers.Packed(guid), what .. ": Strangers.Packed says no of " .. guid)
            Eq(rawget(ns.db.characters, guid), nil, what .. ": " .. guid .. " has a record again")
        end
    end
    Packed("before any lookup")
    -- Someone with a row is a table, never packed: what stage 2 leans on.
    Check(not ns.Strangers.Packed(DEALT), "someone with a row in the buffer was packed")

    Names.Reset()
    -- Seen in passing and no more: out, by cost (decision 1).
    Wide("Alder Voss", nil, 0, "a packed stranger who is no run mate and has no row")
    Packed("after asking wide for a packed stranger's name")
    Wide("Alder", nil, 0, "a packed stranger's first name, wide")

    -- A run mate with a packed namesake: the run mate, not a doubt.
    Wide("Tamsin Reed", MATE, 1, "a run mate with a packed namesake")
    Packed("after asking wide for a run mate with a packed namesake")

    -- A run mate who is packed: found by the visit's name, left packed.
    Wide("Greer Lowe", BOTH, 1, "a run mate who is a packed stranger")
    Packed("after asking wide for a packed run mate")

    Wide("Sorrel Finch", DEALT, 1, "a dealing, with strangers packed")
    Wide("Ulverston Nye", nil, 0, "the user's own, with strangers packed")
    Wide("Nobody Atall", nil, 0, "a name nobody has, with strangers packed")
    Wide(nil, nil, 0, "nil, wide, with strangers packed")
    Wide(mock.secret("Alder Voss"), nil, 0, "a secret name, wide, with strangers packed")
    Packed("after the wide lookups")

    -- Built afresh, narrow first and then wide.
    Names.Reset()
    local ok, got, n = pcall(Names.Find, "Tamsin Reed")
    Check(ok, "narrow Find raised with strangers packed: " .. tostring(got))
    Eq(got, nil, "a run mate, without wide, with strangers packed")
    Eq(n, 0, "a run mate, without wide, with strangers packed (hits)")
    Wide("Tamsin Reed", MATE, 1, "the run mate, wide after narrow")
    Wide("Alder Voss", nil, 0, "the passer, on a fresh index")
    Packed("after a fresh index")

    -- New writes beside them leave them too.
    ns.Interactions.Add(DEALT, "whisper_in", { time = now - 100 })
    Instances.New({ instanceID = 43, name = "Wailing Caverns", startedAt = now - 50,
        members = { Member(ME, "Ulverston", "Nye"), Member(MATE, "Tamsin", "Reed") } })
    Wide("Tamsin Reed", MATE, 1, "the run mate after new writes")
    Wide("Greer Lowe", BOTH, 1, "the packed run mate after new writes")
    Packed("after new writes and another lookup")
end

--------------------------------------------------------------------------
Section("Dealings: nobody, and nothing that counts")

do
    mock.Reset()
    local ns = T.Boot()
    T.BlankDiary()
    local Interactions = ns.Interactions
    Check(type(Interactions.Dealings) == "function", "ns.Interactions.Dealings is not there")
    local now = mock.now
    local function Guid(i) return ("Player-4620-0F2%05X"):format(i) end

    Check(ns.Rows.Get("level_up").observed == true, "level_up is no longer an observed kind")
    Check(ns.Rows.Get("group_leave").hidden == true, "group_leave is no longer a hidden kind")

    local function Dealings(guid, what)
        local ok, d = pcall(Interactions.Dealings, guid)
        Check(ok, what .. ": Dealings raised " .. tostring(d))
        Check(type(d) == "table", what .. ": not a table")
        return d
    end
    local function Empty(guid, what)
        local d = Dealings(guid, what)
        Eq(d.total, 0, what .. ": total")
        Eq(d.last, nil, what .. ": last")
        Check(type(d.kinds) == "table", what .. ": kinds is not a table")
        Eq(next(d.kinds), nil, what .. ": kinds holds something")
    end
    local function Add(guid, kind, at) return Interactions.Add(guid, kind, { time = at }) end

    local UNKNOWN = Guid(0xFF)
    Empty(nil, "nil")
    Empty(UNKNOWN, "an unknown GUID")
    Empty("Creature-0-1-2-3-2955-000000", "a creature's GUID")
    Empty("not a guid", "a string that is no GUID")
    Empty(42, "a number")
    Empty({}, "a table")
    Empty(mock.secret(UNKNOWN), "a secret GUID")
    -- Asking made no list for them.
    Eq(rawget(ns.db.interactions, UNKNOWN), nil, "asking about an unknown GUID wrote them a list")

    -- A record and no row.
    local QUIET = Guid(1)
    ns.Characters.Observe(QUIET, { first = "Hesper", surname = "Vane" })
    Empty(QUIET, "a record with no rows")
    Eq(rawget(ns.db.interactions, QUIET), nil, "asking about someone with no rows wrote them a list")

    -- Only what was seen of them, and what the timeline never shows.
    local SEEN = Guid(2)
    ns.Characters.Observe(SEEN, { first = "Tobin", surname = "Lark" })
    Add(SEEN, "level_up", now - 900)
    Empty(SEEN, "only an observed row")
    Add(SEEN, "group_leave", now - 800)
    Add(SEEN, "level_up", now - 700)
    Empty(SEEN, "only observed and hidden rows")
    Eq(#Interactions.For(SEEN), 3, "the test's rows are not all there")

    ----------------------------------------------------------------------
    Section("Dealings: the rows with one person, by kind")

    -- Written out of the order they are told in:
    --   group_join    1   at -100           the most recent kind
    --   trade         3   at -900, -300, -600
    --   whisper_in    2   at -500, -400
    -- and, never counted: level_up at -50 (observed), group_leave at -20
    -- (hidden), both newer than everything that counts.
    local P = Guid(3)
    ns.Characters.Observe(P, { first = "Sorrel", surname = "Finch" })
    Add(P, "trade", now - 900)
    Add(P, "whisper_in", now - 500)
    Add(P, "trade", now - 300)
    Add(P, "group_join", now - 100)
    Add(P, "level_up", now - 50)
    Add(P, "whisper_in", now - 400)
    Add(P, "group_leave", now - 20)
    Add(P, "trade", now - 600)
    Eq(#Interactions.For(P), 8, "the test's rows are not all there")

    local version, seen = ns.dataVersion, ns.seenVersion
    local d = Dealings(P, "the stranger")
    Eq(d.total, 6, "total: the rows that are neither observed nor hidden")
    Eq(d.last, now - 100, "last: the newest row that counts")
    Eq(#d.kinds, 3, "the number of kinds")

    local function Kind(i, kind, count, last)
        local k = d.kinds[i]
        Check(type(k) == "table", "kind " .. i .. " is missing")
        Eq(k.type, kind, "kind " .. i .. ": type")
        Eq(k.count, count, "kind " .. i .. ": count")
        Eq(k.last, last, "kind " .. i .. ": last")
    end
    -- Most recent kind first: the one grouping leads the three trades.
    Kind(1, "group_join", 1, now - 100)
    Kind(2, "trade", 3, now - 300)
    Kind(3, "whisper_in", 2, now - 400)

    local sum = 0
    for i = 1, #d.kinds do
        sum = sum + d.kinds[i].count
        Check(d.kinds[i].type ~= "level_up", "an observed kind is among the kinds")
        Check(d.kinds[i].type ~= "group_leave", "a hidden kind is among the kinds")
    end
    Eq(sum, d.total, "the kinds' counts against the total")

    -- Asking writes nothing.
    Eq(#Interactions.For(P), 8, "Dealings added or dropped a row")
    Eq(ns.dataVersion, version, "Dealings moved the data version")
    Eq(ns.seenVersion, seen, "Dealings moved the seen version")
    Eq(Interactions.For(P)[1].type, "trade", "Dealings reordered the rows")
    Eq(Interactions.For(P)[1].time, now - 900, "Dealings reordered the rows (time)")
    Eq(Interactions.For(P)[8].time, now - 600, "Dealings reordered the rows (the last)")

    -- Asked again: the same.
    d = Dealings(P, "the stranger, again")
    Eq(d.total, 6, "total, asked again")
    Kind(1, "group_join", 1, now - 100)
    Kind(3, "whisper_in", 2, now - 400)

    -- A newer row of an older kind lifts that kind to the front.
    Add(P, "whisper_in", now - 10)
    d = Dealings(P, "the stranger, after a newer whisper")
    Eq(d.total, 7, "total, one more")
    Eq(d.last, now - 10, "last, one more")
    Kind(1, "whisper_in", 3, now - 10)
    Kind(2, "group_join", 1, now - 100)
    Kind(3, "trade", 3, now - 300)

    -- Each person's are their own.
    local Q = Guid(4)
    ns.Characters.Observe(Q, { first = "Ianthe", surname = "Rook" })
    Add(Q, "trade", now - 60)
    d = Dealings(Q, "someone else")
    Eq(d.total, 1, "someone else: total")
    Eq(d.last, now - 60, "someone else: last")
    Eq(#d.kinds, 1, "someone else: the number of kinds")
    Kind(1, "trade", 1, now - 60)

    -- A diary entry's rows count the same way.
    ns.Diary.Add(P, { source = "test", quiet = true })
    d = Dealings(P, "the same person, in the diary")
    Eq(d.total, 7, "in the diary: total")
    Kind(1, "whisper_in", 3, now - 10)

    ----------------------------------------------------------------------
    Section("Dealings: kinds of one moment")

    -- Three kinds whose newest rows share a second: the one with more
    -- rows first, then by the type's name. Written so that neither the
    -- order of writing nor the name alone gives the right answer. All
    -- four are kinds that count as a dealing (Interactions.IsDealing;
    -- 9 Dec 2026: talk in earshot, `say` and `yell`, no longer does, so
    -- they are not what this is built from).
    --   whisper_in    2   at -1000, -200
    --   party         1   at -200
    --   whisper_out   1   at -200
    --   trade         4   at -5000 .. -4000   the most rows, the oldest
    for _, kind in ipairs({ "whisper_in", "party", "whisper_out", "trade" }) do
        local spec = ns.Rows.Get(kind)
        Check(spec.observed ~= true and spec.hidden ~= true and not (spec.chat == true and spec.proximity == true),
            kind .. " no longer counts as a dealing by its flags: the tie test needs another kind")
    end
    local R = Guid(5)
    ns.Characters.Observe(R, { first = "Corbin", surname = "Hale" })
    Add(R, "trade", now - 5000)
    Add(R, "trade", now - 4700)
    Add(R, "trade", now - 4400)
    Add(R, "trade", now - 4000)
    Add(R, "whisper_in", now - 1000)
    Add(R, "whisper_out", now - 200)
    Add(R, "whisper_in", now - 200)
    Add(R, "party", now - 200)

    d = Dealings(R, "kinds of one moment")
    Eq(d.total, 8, "total")
    Eq(d.last, now - 200, "last")
    Eq(#d.kinds, 4, "the number of kinds")
    Kind(1, "whisper_in", 2, now - 200)
    Kind(2, "party", 1, now - 200)
    Kind(3, "whisper_out", 1, now - 200)
    -- Recency before count: four old trades come last.
    Kind(4, "trade", 4, now - 4000)

    -- Forgotten (PRV-3): nothing on record.
    ns.Characters.Forget(R)
    Empty(R, "a forgotten person")
end

--------------------------------------------------------------------------
-- What a dealing is (Interactions.IsDealing, 9 Dec 2026, after the
-- review): a row counts unless its kind is `observed`, or `hidden`, or is
-- talk heard in earshot (`chat` and `proximity` together). One rule, for
-- the wide Find's buffer people and for Dealings alike. The kinds are
-- picked by their flags at test time, so a feature that changes a flag
-- moves the test's fixtures with it and not the rule.
--------------------------------------------------------------------------

do
    mock.Reset()
    local ns = T.Boot()
    T.BlankDiary()
    local Names, Instances, Interactions, Rows = ns.Names, ns.Instances, ns.Interactions, ns.Rows
    local now = mock.now
    local ME = F.SELF.guid
    local function Guid(i) return ("Player-4620-0F3%05X"):format(i) end

    Check(type(Interactions.IsDealing) == "function", "ns.Interactions.IsDealing is not there")

    local function Flag(kind, flag) return Rows.Get(kind)[flag] == true end
    -- Every declared kind that passes `test`, in Rows.All's (sorted) order.
    local function Kinds(test)
        local list = {}
        for _, kind in ipairs(Rows.All()) do
            if test(kind) then list[#list + 1] = kind end
        end
        return list
    end
    local function Out(kind) return Flag(kind, "observed") or Flag(kind, "hidden") end

    local EARSHOT = Kinds(function(k) return Flag(k, "chat") and Flag(k, "proximity") and not Out(k) end)
    local HIDDEN = Kinds(function(k) return Flag(k, "hidden") end)
    local OBSERVED = Kinds(function(k) return Flag(k, "observed") end)
    local ADDRESSED = Kinds(function(k) return Flag(k, "chat") and not Flag(k, "proximity") and not Out(k) end)
    local NEAR = Kinds(function(k) return Flag(k, "proximity") and not Flag(k, "chat") and not Out(k) end)
    Check(#EARSHOT >= 2, "fewer than two kinds of talk in earshot are declared: the test needs them")
    Check(#HIDDEN >= 1, "no hidden kind is declared")
    Check(#OBSERVED >= 1, "no observed kind is declared")
    Check(#ADDRESSED >= 1, "no kind of talk addressed to the user is declared")
    Check(#NEAR >= 1, "no kind with proximity alone is declared")

    ----------------------------------------------------------------------
    Section("IsDealing: by the kinds' flags")

    local function Is(kind, expected, what)
        local ok, got = pcall(Interactions.IsDealing, kind)
        Check(ok, what .. " (" .. kind .. "): IsDealing raised " .. tostring(got))
        Eq(got, expected, what .. " (" .. kind .. ")")
    end
    for _, kind in ipairs(EARSHOT) do Is(kind, false, "talk in earshot") end
    for _, kind in ipairs(HIDDEN) do Is(kind, false, "a hidden kind") end
    for _, kind in ipairs(OBSERVED) do Is(kind, false, "an observed kind") end
    for _, kind in ipairs(ADDRESSED) do Is(kind, true, "talk addressed to the user or the group") end
    for _, kind in ipairs(NEAR) do Is(kind, true, "near for an exchange") end

    -- The kinds the decision named, by name: whoever changes one of these
    -- answers changes what the strip says of a stranger.
    Is("say", false, "said nearby")
    Is("yell", false, "yelled nearby")
    Is("group_leave", false, "a leave")
    Is("level_up", false, "a level seen")
    Is("whisper_in", true, "a whisper to the user")
    Is("whisper_out", true, "a whisper from the user")
    Is("party", true, "party chat")
    Is("trade", true, "a trade")
    Is("group_join", true, "a grouping")

    -- Every kind is one or the other, and at least one of each exists.
    local yes, no = 0, 0
    for _, kind in ipairs(Rows.All()) do
        local ok, got = pcall(Interactions.IsDealing, kind)
        Check(ok and type(got) == "boolean", "IsDealing did not answer true or false for " .. kind)
        if got then yes = yes + 1 else no = no + 1 end
    end
    Check(yes > 0 and no > 0, "IsDealing says the same of every kind")

    ----------------------------------------------------------------------
    Section("a dealing: Find and Dealings draw the same line")

    local function Wide(name, guid, hits, what)
        local ok, got, n = pcall(Names.Find, name, true)
        Check(ok, what .. ": Find raised " .. tostring(got))
        Eq(got, guid, what)
        Eq(n, hits, what .. " (hits)")
    end
    local function Narrow(name, guid, hits, what)
        local ok, got, n = pcall(Names.Find, name)
        Check(ok, what .. ": Find raised " .. tostring(got))
        Eq(got, guid, what)
        if guid == nil then Eq(n, hits, what .. " (hits)") end
    end
    local function Dealings(guid, what)
        local ok, d = pcall(Interactions.Dealings, guid)
        Check(ok, what .. ": Dealings raised " .. tostring(d))
        return d
    end
    local function Empty(guid, what)
        local d = Dealings(guid, what)
        Eq(d.total, 0, what .. ": total")
        Eq(d.last, nil, what .. ": last")
        Eq(next(d.kinds), nil, what .. ": kinds holds something")
    end
    local function Add(guid, kind, at)
        local row = Interactions.Add(guid, kind, { time = at, excerpt = "well met" })
        Check(row ~= nil, "the test could not write a " .. kind .. " row")
        return row
    end
    local function Known(guid, first, surname)
        ns.Characters.Observe(guid, { first = first, surname = surname, level = 20, faction = "Horde" })
    end
    -- The rows the test writes are of the plainest kind of each sort where
    -- it is (still) of that sort, so no feature's row is written half
    -- filled; else the first that is.
    local function Prefer(list, kind)
        for i = 1, #list do
            if list[i] == kind then return kind end
        end
        return list[1]
    end
    local TALK = Prefer(ADDRESSED, "whisper_in")
    local EXCHANGE = Prefer(NEAR, "trade")
    local WATCHED = Prefer(OBSERVED, "level_up")
    local LEAVE = Prefer(HIDDEN, "group_leave")

    -- A bystander: only talk in earshot, every kind of it, the newest rows.
    local BYSTANDER = Guid(1)
    Known(BYSTANDER, "Emrys", "Dunn")
    Wide("Emrys Dunn", nil, 0, "a record alone")
    for i, kind in ipairs(EARSHOT) do
        Add(BYSTANDER, kind, now - 900 + i)
        Add(BYSTANDER, kind, now - 800 + i)
    end
    Eq(#Interactions.For(BYSTANDER), 2 * #EARSHOT, "the bystander's rows are not all there")
    Check(not ns.Diary.IsDiary(BYSTANDER), "talk in earshot put the bystander into the diary")
    Wide("Emrys Dunn", nil, 0, "someone only heard nearby")
    Narrow("Emrys Dunn", nil, 0, "someone only heard nearby, without wide")
    Empty(BYSTANDER, "someone only heard nearby")

    -- One row addressed to the user: someone dealt with, and that row alone.
    Add(BYSTANDER, TALK, now - 1000)
    Wide("Emrys Dunn", BYSTANDER, 1, "a bystander, once they spoke to the user")
    Narrow("Emrys Dunn", nil, 0, "the same, without wide")
    local d = Dealings(BYSTANDER, "a bystander, once they spoke to the user")
    Eq(d.total, 1, "the bystander's dealings: total")
    Eq(#d.kinds, 1, "the bystander's dealings: the number of kinds")
    Eq(d.kinds[1].type, TALK, "the bystander's dealings: the kind")
    Eq(d.kinds[1].count, 1, "the bystander's dealings: count")
    -- The talk in earshot is newer, and still not what `last` tells.
    Eq(d.last, now - 1000, "the bystander's dealings: last")
    Eq(d.kinds[1].last, now - 1000, "the bystander's dealings: the kind's last")

    -- Only a hidden kind's rows (a leave whose join the prune took).
    local LEFT = Guid(2)
    Known(LEFT, "Isolde", "Marr")
    for i, kind in ipairs(HIDDEN) do Add(LEFT, kind, now - 700 + i) end
    Wide("Isolde Marr", nil, 0, "someone with only a hidden kind's rows")
    Empty(LEFT, "someone with only a hidden kind's rows")
    Add(LEFT, EXCHANGE, now - 650)
    Wide("Isolde Marr", LEFT, 1, "the same, after an exchange")
    d = Dealings(LEFT, "the same, after an exchange")
    Eq(d.total, 1, "after an exchange: total")
    Eq(d.kinds[1].type, EXCHANGE, "after an exchange: the kind")
    Eq(d.last, now - 650, "after an exchange: last")

    -- Hidden, observed and in earshot together are still nothing.
    local NOBODY = Guid(3)
    Known(NOBODY, "Osric", "Penhale")
    Add(NOBODY, LEAVE, now - 600)
    Add(NOBODY, WATCHED, now - 590)
    Add(NOBODY, EARSHOT[1], now - 580)
    Add(NOBODY, EARSHOT[2], now - 570)
    Wide("Osric Penhale", nil, 0, "hidden, observed and overheard rows together")
    Empty(NOBODY, "hidden, observed and overheard rows together")

    -- A bystander is no namesake: a run mate of their name is found, alone.
    local MATE = Guid(4)
    Instances.New({ instanceID = 129, name = "Razorfen Downs", startedAt = now - 5000,
        members = { { guid = ME, first = "Ulverston", surname = "Nye" },
            { guid = MATE, first = "Osric", surname = "Penhale" } } })
    Wide("Osric Penhale", MATE, 1, "a run mate with an overheard namesake")
    -- ... until the namesake is dealt with.
    Add(NOBODY, TALK, now - 560)
    Wide("Osric Penhale", nil, 2, "a run mate and a namesake who spoke to the user")

    -- A diary entry: found as ever, and their Dealings leave the talk in
    -- earshot out all the same.
    local ENTRY = Guid(5)
    Known(ENTRY, "Bram", "Redfen")
    ns.Diary.Add(ENTRY, { source = "test", quiet = true })
    Add(ENTRY, EXCHANGE, now - 500)
    for i, kind in ipairs(EARSHOT) do Add(ENTRY, kind, now - 400 + i) end
    Add(ENTRY, LEAVE, now - 300)
    Wide("Bram Redfen", ENTRY, 1, "a diary entry with overheard rows, wide")
    Narrow("Bram Redfen", ENTRY, nil, "a diary entry with overheard rows")
    d = Dealings(ENTRY, "a diary entry")
    Eq(d.total, 1, "a diary entry's dealings: total")
    Eq(d.last, now - 500, "a diary entry's dealings: last")
    Eq(#d.kinds, 1, "a diary entry's dealings: the number of kinds")
    Eq(d.kinds[1].type, EXCHANGE, "a diary entry's dealings: the kind")
    for i = 1, #d.kinds do
        Check(Interactions.IsDealing(d.kinds[i].type), "a kind that is no dealing is among a diary entry's kinds")
    end

    -- A diary entry with nothing but overheard rows: found (the diary
    -- holds them), with no dealings to tell of.
    local QUIET = Guid(6)
    Known(QUIET, "Garrick", "Fallow")
    ns.Diary.Add(QUIET, { source = "test", quiet = true })
    Add(QUIET, EARSHOT[1], now - 200)
    Wide("Garrick Fallow", QUIET, 1, "a diary entry only overheard, wide")
    Empty(QUIET, "a diary entry only overheard")
    ns.Diary.Remove(QUIET)
    Wide("Garrick Fallow", nil, 0, "the same, out of the diary: a bystander")

    -- Whoever Dealings tells of with a row in the buffer, the wide Find
    -- knows, and nobody else of these.
    local people = {
        { BYSTANDER, "Emrys Dunn" }, { LEFT, "Isolde Marr" }, { ENTRY, "Bram Redfen" }, { QUIET, "Garrick Fallow" },
    }
    for _, who in ipairs(people) do
        local total = Dealings(who[1], who[2]).total
        local ok, got = pcall(Names.Find, who[2], true)
        Check(ok, who[2] .. ": Find raised")
        Eq(got ~= nil, total > 0 or ns.Diary.IsDiary(who[1]), who[2] .. ": Find and Dealings disagree")
    end
end

--------------------------------------------------------------------------
Section("wide Find: what a write costs")

-- The runs' part of the wide index is read off every visit, so it is kept
-- apart: someone seen or dealt with (ns.TouchSeen, every nameplate) must
-- not make it read the visits again; a new visit or a change to the diary
-- (ns.Touch) must. Counted by the index's own test counters.
do
    mock.Reset()
    local ns = T.Boot()
    T.BlankDiary()
    local Names, Instances = ns.Names, ns.Instances
    local now = mock.now
    local ME = F.SELF.guid
    local function Guid(i) return ("Player-4620-0F4%05X"):format(i) end

    local RunsBuilds, WideBuilds = ns._test.NamesRunsBuilds, ns._test.NamesWideBuilds
    Check(type(RunsBuilds) == "function", "ns._test.NamesRunsBuilds is not there")
    Check(type(WideBuilds) == "function", "ns._test.NamesWideBuilds is not there")

    local function Wide(name, guid, hits, what)
        local ok, got, n = pcall(Names.Find, name, true)
        Check(ok, what .. ": Find raised " .. tostring(got))
        Eq(got, guid, what)
        Eq(n, hits, what .. " (hits)")
    end
    local function Run(startedAt, guid, first, surname)
        return Instances.New({ instanceID = 129, name = "Razorfen Downs", startedAt = startedAt,
            members = { { guid = ME, first = "Ulverston", surname = "Nye" },
                { guid = guid, first = first, surname = surname } } })
    end

    local MATE, DEALT, LATER, ENTRY = Guid(1), Guid(2), Guid(3), Guid(4)
    Run(now - 5000, MATE, "Odalys", "Brenn")
    ns.Characters.Observe(DEALT, { first = "Sorrel", surname = "Finch" })
    ns.Characters.Observe(ENTRY, { first = "Bram", surname = "Redfen" })

    -- Asked narrow only: the wide index is not built, the visits not read.
    Names.Reset()
    local runs, wide = RunsBuilds(), WideBuilds()
    Eq(Names.Find("Odalys Brenn"), nil, "a run mate, without wide")
    Eq(RunsBuilds(), runs, "a narrow Find read the visits")
    Eq(WideBuilds(), wide, "a narrow Find built the wide index")

    -- The first wide Find builds both, once.
    Wide("Odalys Brenn", MATE, 1, "the run mate")
    Eq(RunsBuilds(), runs + 1, "the first wide Find did not read the visits once")
    Eq(WideBuilds(), wide + 1, "the first wide Find did not build the wide index once")

    -- With nothing written, neither is built again: a hit, a miss, a name
    -- that is none, and the narrow side between them.
    runs, wide = RunsBuilds(), WideBuilds()
    Wide("Odalys Brenn", MATE, 1, "the run mate, again")
    Wide("Nobody Atall", nil, 0, "a name nobody has")
    Wide(nil, nil, 0, "nil")
    Names.Find("Odalys Brenn")
    Wide("Odalys Brenn", MATE, 1, "the run mate, after a narrow Find")
    Eq(RunsBuilds(), runs, "the visits were read again with nothing written")
    Eq(WideBuilds(), wide, "the wide index was built again with nothing written")

    -- Someone seen: the visits are not read again.
    ns.TouchSeen()
    Wide("Odalys Brenn", MATE, 1, "the run mate, after someone was seen")
    Eq(RunsBuilds(), runs, "someone seen made the index read the visits again")

    -- A stranger dealt with (the buffer's own write): they are found, and
    -- the visits are still not read again.
    Check(ns.Interactions.Add(DEALT, "trade", { time = now - 300 }) ~= nil, "the test could not write a trade")
    Wide("Sorrel Finch", DEALT, 1, "someone traded with, after the index was built")
    Wide("Odalys Brenn", MATE, 1, "the run mate, after a stranger's trade")
    Eq(RunsBuilds(), runs, "a stranger's trade made the index read the visits again")
    Check(WideBuilds() > wide, "a stranger's trade was found without the wide index being put together again")

    -- A new visit: read again, lazily (at the next wide Find, not before).
    runs = RunsBuilds()
    Run(now - 100, LATER, "Jessamy", "Pike")
    Wide("Jessamy Pike", LATER, 1, "a run mate of a new visit")
    Check(RunsBuilds() > runs, "a new visit did not make the index read the visits again")
    runs = RunsBuilds()
    Wide("Jessamy Pike", LATER, 1, "the same, again")
    Eq(RunsBuilds(), runs, "the visits were read twice for one new visit")

    -- The data version moving (a diary add, here by itself and through
    -- the diary): read again.
    ns.Touch()
    Wide("Odalys Brenn", MATE, 1, "the run mate, after the data version moved")
    Check(RunsBuilds() > runs, "the data version moving did not make the index read the visits again")
    runs = RunsBuilds()
    ns.Diary.Add(ENTRY, { source = "test", quiet = true })
    Wide("Bram Redfen", ENTRY, 1, "a new diary entry")
    Check(RunsBuilds() > runs, "a diary add did not make the index read the visits again")

    -- Reset drops the runs' part too.
    runs = RunsBuilds()
    Names.Reset()
    Wide("Odalys Brenn", MATE, 1, "the run mate, after Reset")
    Check(RunsBuilds() > runs, "Reset did not drop the runs' part")
end
