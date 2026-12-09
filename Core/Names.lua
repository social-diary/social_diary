-- The diary's entries by name.
--
-- Some of the client's lists name a person and nothing else: no GUID, no
-- unit token. This answers "is that someone in the diary?" for a name as
-- such a list gives it: "First Surname", no realm.
--
-- A name is not a key (Core/Characters.lua, FindByName), so the match is
-- narrow on purpose:
--
--   the whole name   "first surname" against the entry's latest name, in
--                    lower case. Never the first name alone: a first name
--                    is shared by many, and saying "you ran a dungeon with
--                    them" of the wrong person is worse than saying nothing.
--                    An entry without a surname on record (an incomplete
--                    read) is only found by a name that has none either.
--   the latest name  an earlier name of theirs is not matched.
--   one entry        two entries of one whole name: nil and the count, and
--                    the caller says nothing rather than guess.
--
-- Diary entries only, unless asked `wide`: then also the people the diary
-- knows but does not hold, the members of recorded runs and whoever the
-- user dealt with lately (below, "The wide index"). Either way it never
-- walks the character records or the strangers, and unpacks nobody:
-- Characters.FindByName does, which is why this is not built on it.
--
-- The index is derived, not saved: built on the first Find, and kept until
-- the data moves on, the way the People index is (Core/People.lua). Every
-- write that can change the answer moves ns.dataVersion (ns.Touch): the
-- diary gaining an entry (Diary's Insert) or losing one (Diary.Remove,
-- Characters.Forget, a wipe), and a diary entry's name changing
-- (Characters.Observe). The version moves for much else as well (a session
-- tick, twice a minute), and then the next Find builds it again: one pass
-- over the diary, a table read per entry. The wide index is kept apart and
-- built only when someone asks wide.
--
-- No frames here.

local addonName, ns = ...

local Names = {}
ns.Names = Names

-- [whole name, lower case] = the entry's GUID, and how many entries have
-- that name. nil until the next Find.
local byName, hits

-- What the index was built from: the data version, and the diary itself,
-- so a replaced table (a test's blank diary, an import) is never read
-- through a stale index.
local builtFrom = {}

-- How many times the index was built, for the tests: a second Find after
-- no write must not build it again.
local builds = 0
if ns._test then
    function ns._test.NamesBuilds()
        return builds
    end
end

-- Every name keyed so far: [the name as given] = its key, false for none.
-- The same names come by again and again (every row of a list, every build
-- of an index), and keying one is four patterns and a lower. Dropped with
-- the runs' names (below) and by Reset, so it cannot grow without end.
local keyed = {}

-- A name as the index keys it, or nil. `name` is plain here.
local function MakeKey(name)
    -- A "Name-Realm" tail cannot be part of a name (Core/Identity.lua,
    -- NormalizeName). Not seen in this build; shed in case.
    local head = name:match("^([^%-]+)%-")
    if head then name = head end

    name = name:gsub("^%s+", ""):gsub("%s+$", ""):gsub("%s+", " ")
    if name == "" then return nil end
    return name:lower()
end

local function Key(name)
    if type(name) ~= "string" then return nil end
    local key = keyed[name]
    if key == nil then
        key = MakeKey(name) or false
        keyed[name] = key
    end
    return key or nil
end

local function Build()
    byName, hits = {}, {}
    builds = builds + 1

    for guid in ns.Diary.Each() do
        -- Someone in the diary without a record or a name is found by no name.
        local key = Key(ns.JoinName(ns.Characters.Name(guid)))
        if key then
            hits[key] = (hits[key] or 0) + 1
            byName[key] = guid
        end
    end

    builtFrom.version = ns.dataVersion
    builtFrom.diary = ns.db.diary
end

local function Fresh()
    return byName ~= nil
        and builtFrom.version == ns.dataVersion
        and builtFrom.diary == ns.db.diary
end

--------------------------------------------------------------------------
-- The wide index
--------------------------------------------------------------------------
--
-- Three sources, one person a GUID however many of them have it:
--
--   1. the diary's entries, by their latest name;
--   2. the members of recorded runs, by the name their newest run has for
--      them (an older run's name of theirs is not matched). The run's own
--      copy of the name is all that is read: asking for the record of
--      someone who is only a run member could unpack a stranger;
--   3. whoever the user dealt with: a row in the buffer that is a dealing
--      (Interactions.IsDealing: an exchange the timeline shows, and not a
--      bystander's talk). Such a person is never packed, so their name is
--      asked by GUID.
--
-- Someone in 1 or 3 goes by their record's latest name; only without one,
-- or as a run member alone, by the run's. The user's own characters are
-- nobody: this one, the account's others, and whoever a run says it was
-- made by.
--
-- Built in two parts, because they go stale at different rates. A
-- stranger's new row moves ns.seenVersion, not the data version
-- (Interactions.Add), so the index watches both; but in a busy place the
-- seen version moves about once a second, and the runs are the bulk of the
-- work (every member of every visit). So the runs' names are kept apart
-- and outlive a move of the seen version: only the diary, the buffer's keys
-- and the merge are done again then.

-- The runs' part: [guid] = the key off their newest run that names them,
-- and the GUIDs the runs say are the user's own (a visit's `me`).
local runKeys, runMine
local runsFrom = {}

local wideByName, wideHits
local wideFrom = {}

-- For the tests. NamesWideBuilds: how many times the wide index was put
-- together (the diary pass, the buffer pass and the merge), which is once
-- for each first wide Find after anything it watches moved.
-- NamesRunsBuilds: how many times the runs' part was read off the visits,
-- which a move of the seen version alone must not cause.
local wideBuilds, runsBuilds = 0, 0
if ns._test then
    function ns._test.NamesWideBuilds()
        return wideBuilds
    end
    function ns._test.NamesRunsBuilds()
        return runsBuilds
    end
end

-- A new run moves no version (Instances.New), only the next id; a member's
-- name on a run, a run split or forgotten moves the data version.
local function FreshRuns()
    return runKeys ~= nil
        and runsFrom.version == ns.dataVersion
        and runsFrom.visits == ns.db.meta.nextVisitId
        and runsFrom.instances == ns.db.instances
end

-- The runs, once: each member's name off their newest run that has one.
local function BuildRuns()
    runKeys, runMine = {}, {}
    keyed = {}
    runsBuilds = runsBuilds + 1

    local JoinName = ns.JoinName
    local runAt, runId = {}, {}
    for _, visit in ipairs(ns.Instances.All()) do
        if visit.me then runMine[visit.me] = true end
        local at, id = visit.startedAt or 0, visit.id or 0
        for _, m in ipairs(visit.members or {}) do
            local guid = m.guid
            local key = type(guid) == "string" and Key(JoinName(m.first, m.surname))
            if key then
                local had = runAt[guid]
                if not had or at > had or (at == had and id > runId[guid]) then
                    runAt[guid], runId[guid] = at, id
                    runKeys[guid] = key
                end
            end
        end
    end

    runsFrom.version = ns.dataVersion
    runsFrom.visits = ns.db.meta.nextVisitId
    runsFrom.instances = ns.db.instances
end

local function BuildWide()
    if not FreshRuns() then BuildRuns() end

    wideByName, wideHits = {}, {}
    wideBuilds = wideBuilds + 1

    local own = ns.OwnCharacters() or {}
    local me = ns.ownGUID
    local function Add(guid, key)
        if key and guid ~= me and not own[guid] and not runMine[guid] then
            wideHits[key] = (wideHits[key] or 0) + 1
            wideByName[key] = guid
        end
    end

    -- The diary and the people dealt with: [guid] = the record's name, over
    -- the run's; the run's when the record has none; false for neither.
    local known = {}
    local function Known(guid)
        if known[guid] ~= nil then return end
        known[guid] = Key(ns.JoinName(ns.Characters.Name(guid))) or runKeys[guid] or false
    end

    for guid in ns.Diary.Each() do Known(guid) end

    -- The buffer's keys, once: the newest rows first, to the first dealing.
    local IsDealing = ns.Interactions.IsDealing
    for guid, rows in pairs(ns.db.interactions) do
        if known[guid] == nil then
            for i = #rows, 1, -1 do
                if IsDealing(rows[i].type) then
                    Known(guid)
                    break
                end
            end
        end
    end

    -- The merge: everyone once, the run members who are nothing more last.
    for guid, key in pairs(known) do Add(guid, key) end
    for guid, key in pairs(runKeys) do
        if known[guid] == nil then Add(guid, key) end
    end

    wideFrom.version, wideFrom.seen = ns.dataVersion, ns.seenVersion
    wideFrom.diary = ns.db.diary
    wideFrom.interactions = ns.db.interactions
end

local function FreshWide()
    return wideByName ~= nil
        and FreshRuns()
        and wideFrom.version == ns.dataVersion
        and wideFrom.seen == ns.seenVersion
        and wideFrom.diary == ns.db.diary
        and wideFrom.interactions == ns.db.interactions
end

--------------------------------------------------------------------------
-- Asking
--------------------------------------------------------------------------

-- Drops both indexes; the next Find builds the one it needs.
function Names.Reset()
    byName, hits = nil, nil
    wideByName, wideHits = nil, nil
    runKeys, runMine = nil, nil
    keyed = {}
end

-- The diary entry of that name: its GUID and 1. Nobody: nil, 0. Several
-- entries of that name: nil and how many. A name the client keeps secret,
-- or none, is nobody: checked before anything compares or indexes with it.
--
-- `wide`: also the run members and the people dealt with (the wide index),
-- counted by person; Diary.IsDiary tells the caller which they got.
function Names.Find(name, wide)
    if ns.IsSecret(name) or name == nil then return nil, 0 end
    local key = Key(name)
    if not key then return nil, 0 end

    local found, counts
    if wide then
        if not FreshWide() then BuildWide() end
        found, counts = wideByName, wideHits
    else
        if not Fresh() then Build() end
        found, counts = byName, hits
    end

    local n = counts[key] or 0
    if n ~= 1 then return nil, n end
    return found[key], 1
end
