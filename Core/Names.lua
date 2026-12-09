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
-- Diary entries only. It walks the diary (Diary.Each) and never
-- db.characters or the strangers, and unpacks nobody: Characters.FindByName
-- does, which is why this is not built on it.
--
-- The index is derived, not saved: built on the first Find, and kept until
-- the data moves on, the way the People index is (Core/People.lua). Every
-- write that can change the answer moves ns.dataVersion (ns.Touch): the
-- diary gaining an entry (Diary's Insert) or losing one (Diary.Remove,
-- Characters.Forget, a wipe), and a diary entry's name changing
-- (Characters.Observe). The version moves for much else as well (a session
-- tick, twice a minute), and then the next Find builds it again: one pass
-- over the diary, a table read per entry.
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

-- A name as the index keys it, or nil. `name` is plain here.
local function Key(name)
    if type(name) ~= "string" then return nil end

    -- A "Name-Realm" tail cannot be part of a name (Core/Identity.lua,
    -- NormalizeName). Not seen in this build; shed in case.
    local head = name:match("^([^%-]+)%-")
    if head then name = head end

    name = name:gsub("^%s+", ""):gsub("%s+$", ""):gsub("%s+", " ")
    if name == "" then return nil end
    return name:lower()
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

-- Drops the index; the next Find builds it.
function Names.Reset()
    byName, hits = nil, nil
end

-- The diary entry of that name: its GUID and 1. Nobody: nil, 0. Several
-- entries of that name: nil and how many. A name the client keeps secret,
-- or none, is nobody: checked before anything compares or indexes with it.
function Names.Find(name)
    if ns.IsSecret(name) or name == nil then return nil, 0 end
    local key = Key(name)
    if not key then return nil, 0 end

    if not Fresh() then Build() end

    -- Stage 2 (strangers) plugs in here, as a second source behind the
    -- diary's: a lookup by name over the packed strangers that unpacks
    -- nobody (Core/Strangers.lua). The callers do not change.
    local n = hits[key] or 0
    if n ~= 1 then return nil, n end
    return byName[key], 1
end
