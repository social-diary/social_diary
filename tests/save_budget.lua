-- The save budget (.claude/features/save-budget.md): the client refuses a
-- save file with more than 262,144 distinct strings and numbers and hands
-- the addon nil, so at logout the addon counts (ns.CountConstants) and, over
-- a budget, forgets the strangers seen longest ago (ns.Strangers.Budget),
-- notes it in SocialDiaryDB.trims, and says so at the next login
-- (ns.ReportTrim) when strangers alone were not enough.
--
-- Written from the design, not from the code. Budgets here are small and
-- taken from a count of the diary the test made, so nothing needs hundreds
-- of thousands of values. The count the checks trust is the test's own
-- (Count, below), which is first held against numbers counted by hand.
--
-- Every name here is invented.

local T = ...
local mock, F = T.mock, T.F
local Section, Check, Eq = T.Section, T.Check, T.Eq
local DAY, HOUR = T.DAY, 3600

local ME = F.SELF.guid
local ALT = "Player-4707-0ABCDEF2"      -- another of the user's characters
local MULGORE = { mapID = 1412, x = 0.421, y = 0.616, zone = "Mulgore", subZone = "Bloodhoof Village" }

--------------------------------------------------------------------------
-- Helpers
--------------------------------------------------------------------------

local function Copy(v)
    if type(v) ~= "table" then return v end
    local out = {}
    for key, value in pairs(v) do out[key] = Copy(value) end
    return out
end

-- Where two values first differ, or nil when they are the same.
local function Differs(a, b, path)
    path = path or "it"
    if type(a) ~= type(b) then return ("%s: %s against %s"):format(path, tostring(a), tostring(b)) end
    if type(a) ~= "table" then
        if a ~= b then return ("%s: %s against %s"):format(path, tostring(a), tostring(b)) end
        return nil
    end
    for key, value in pairs(a) do
        local why = Differs(value, b[key], path .. "." .. tostring(key))
        if why then return why end
    end
    for key in pairs(b) do
        if a[key] == nil then return ("%s.%s: missing on the left"):format(path, tostring(key)) end
    end
    return nil
end

local function Same(a, b, what)
    local why = Differs(a, b)
    Check(why == nil, what .. (why and (" -- " .. why) or ""))
end

-- Everything the addon prints from here until the returned function is
-- called; that call hands back the lines.
local function Listen()
    local said, was = {}, DEFAULT_CHAT_FRAME.AddMessage
    DEFAULT_CHAT_FRAME.AddMessage = function(_, msg) said[#said + 1] = tostring(msg) end
    return function()
        DEFAULT_CHAT_FRAME.AddMessage = was
        return said
    end
end

-- The design's count, written a second time here: the distinct strings plus
-- the distinct numbers found as a key or a value anywhere under `root`,
-- array positions among them, plus the variable's name when it is not
-- already one of the strings. Booleans and the rest count nothing; a number
-- that is not itself is skipped.
local function Count(root, name)
    local strings, numbers, walked, n = {}, {}, {}, 0
    local function Take(v)
        local kind = type(v)
        if kind == "string" then
            if not strings[v] then strings[v] = true; n = n + 1 end
        elseif kind == "number" then
            if v == v and not numbers[v] then numbers[v] = true; n = n + 1 end
        elseif kind == "table" and not walked[v] then
            walked[v] = true
            for key, value in pairs(v) do
                Take(key)
                Take(value)
            end
        end
    end
    Take(root)
    if type(name) == "string" then Take(name) end
    return n
end

-- Values nothing else in a save holds: n strings and (as positions) n numbers.
local function Ballast(n)
    local out = {}
    for i = 1, n do out[i] = ("a pebble from Hollowmere, no. %04d"):format(i) end
    return out
end

-- The saved tables as the client writes them and reads them back
-- (tests/strangers.lua). Logged out (`plain`), every one of them is a table
-- and nothing more.
local function Write(v, out, plain)
    if type(v) == "table" then
        if plain then Check(getmetatable(v) == nil, "a saved table is not a plain one") end
        out[#out + 1] = "{\n"
        for key, value in pairs(v) do
            out[#out + 1] = type(key) == "string" and ("[%q] = "):format(key) or ("[%s] = "):format(tostring(key))
            Write(value, out, plain)
            out[#out + 1] = ",\n"
        end
        out[#out + 1] = "}"
    elseif type(v) == "string" then
        out[#out + 1] = ("%q"):format(v)
    else
        out[#out + 1] = tostring(v)
    end
end

local function Saved()
    local out = { "SocialDiaryDB = " }
    Write(_G.SocialDiaryDB, out, true)
    out[#out + 1] = "\nSocialDiaryCharDB = "
    Write(_G.SocialDiaryCharDB, out, true)
    return table.concat(out)
end

-- A fresh client with that text for its saved variables, loaded and logged
-- in. `fix` may change the two tables first, as another build or a lost file
-- would have left them. Returns the addon and what the login printed.
local function Relog(text, fix)
    local now = mock.now
    mock.Reset()
    mock.now = now
    local fresh = T.Load()
    mock.SetUnit("player", F.SELF)
    local env = {}
    setfenv(assert(loadstring(text)), env)()
    if fix then fix(env) end
    _G.SocialDiaryDB, _G.SocialDiaryCharDB = env.SocialDiaryDB, env.SocialDiaryCharDB
    local stop = Listen()
    mock.fire("ADDON_LOADED", fresh.addonName)
    mock.fire("PLAYER_LOGIN")
    return fresh, stop()
end

--------------------------------------------------------------------------
-- The people
--------------------------------------------------------------------------

local N = 40
local function Guid(i) return ("Player-4620-0D%06X"):format(i) end
local DIARY, DEALT = Guid(901), Guid(902)
local PROTECTED = { DIARY, DEALT, ALT }
-- Two more who must stay, on record without sightings of their own: someone
-- an import keeps, and the character logged in.
local IMPORTED = Guid(903)
local SOURCE = "Player-4620-0D0A0001"   -- the character the import came from
local JOURNEY = SOURCE .. ":0"

local function Meet(ns, guid, first, surname, at)
    ns.Characters.Observe(guid, { first = first, surname = surname, class = "MAGE", classID = 8, race = "Troll",
        raceID = 8, faction = "Horde", sex = 2, level = 20, time = at })
    ns.Sightings.Record(guid, { source = "plate", level = 20 }, MULGORE, at)
end

-- Stranger i was last seen (60 - i) hours ago: the higher the number, the
-- later seen, each at a second of their own, all inside three days.
local function SeenAt(now, i) return now - (60 - i) * HOUR end

-- Three who are no strangers, each seen BEFORE any stranger: in the diary,
-- in the interaction buffer, the user's own. A trim that takes "whoever was
-- seen longest ago" without asking who they are takes these three first.
-- Then `n` strangers, all packed; `mixed` leaves the even ones tables.
local function Populate(ns, n, mixed)
    local now = mock.now
    Meet(ns, DIARY, "Odo", "Marsh", now - 3 * DAY)
    ns.Diary.Add(DIARY, { quiet = true })
    Meet(ns, DEALT, "Ina", "Reed", now - 3 * DAY + 60)
    ns.Interactions.Add(DEALT, "trade", { time = now - 3 * DAY + 90 })
    ns.OwnCharacters()[ALT] = { first = "Jory", surname = "Pell" }
    Meet(ns, ALT, "Jory", "Pell", now - 3 * DAY + 120)

    -- Someone an import keeps: a bundle as tests/rt60_import.lua commits
    -- one, cut down to one person and nothing else.
    local at = now - 3 * DAY + 180
    ns.Import.Commit({
        source = "rt60", journeyId = JOURNEY, from = SOURCE, me = ME, addon = "1.20.13", through = at,
        counts = { people = 1, sessions = 0, visits = 0, deaths = 0, duels = 0, levels = 0, segments = 0, sittings = 0 },
        people = { [IMPORTED] = {
            record = { names = { { first = "Sela", surname = "Wick", firstSeen = at, lastSeen = at } },
                class = "PRIEST", race = "Human", level = 22, firstSeen = at, lastSeen = at },
            summary = { first = at, last = at, groups = 1, seconds = 600, raids = 0, raidSeconds = 0, dungeons = 0,
                raidRuns = 0, name = "Sela-Wick" },
        } },
        sessions = {}, visits = {},
        route = { segments = {}, levels = {}, sittings = {}, deaths = {}, duels = {}, skillCaps = {} },
    })
    Check(ns.Import.KeepsPerson(IMPORTED), "setting up: the import does not keep its person")
    -- The character logged in, on record as one of the user's own, and
    -- (by hand) last seen before any stranger as well.
    local own = ns.Characters.ObserveUnit("player")
    local early = now - 3 * DAY + 240
    own.firstSeen, own.lastSeen = early, early
    for _, known in ipairs(own.names or {}) do known.firstSeen, known.lastSeen = early, early end
    Eq(own.isSelf, true, "setting up: the character's own record is not marked")
    Check(rawget(ns.db.characters, ME) == own, "setting up: the character's own record is not on record")

    if mixed then
        for i = 1, n, 2 do Meet(ns, Guid(i), "Vera", "Holt" .. i, SeenAt(now, i)) end
        ns.Strangers.Pack()
        for i = 2, n, 2 do Meet(ns, Guid(i), "Vera", "Holt" .. i, SeenAt(now, i)) end
    else
        for i = 1, n do Meet(ns, Guid(i), "Vera", "Holt" .. i, SeenAt(now, i)) end
        ns.Strangers.Pack()
    end

    -- The setting is what the tests stand on.
    for i = 1, n do
        local packed = not mixed or i % 2 == 1
        Eq(type(ns.db.strangers[Guid(i)]), packed and "string" or "nil", "setting up: stranger " .. i .. "'s shape")
        Eq(rawget(ns.db.characters, Guid(i)) == nil, packed, "setting up: stranger " .. i .. "'s record")
    end
    for _, guid in ipairs(PROTECTED) do
        Eq(ns.db.strangers[guid], nil, "setting up: someone who is no stranger went into a line")
        Check(rawget(ns.db.characters, guid) ~= nil, "setting up: someone who is no stranger has no record")
    end
    for _, guid in ipairs({ IMPORTED, ME }) do
        Eq(ns.db.strangers[guid], nil, "setting up: someone who is no stranger went into a line: " .. guid)
        local record = rawget(ns.db.characters, guid)
        Check(record ~= nil, "setting up: someone who is no stranger has no record: " .. guid)
        Check((record.lastSeen or 0) < SeenAt(now, 1), "setting up: not seen before every stranger: " .. guid)
    end
    return now
end

-- A character with a diary of their own (the default).
local function World(n, mixed)
    mock.Reset()
    local ns = T.Boot()
    Eq(ns.diaryShared or false, false, "setting up: the diary is shared")
    return ns, Populate(ns, n, mixed)
end

-- The same with one diary for all of the user's characters: the switch
-- takes effect at the next load.
local function SharedWorld(n)
    mock.Reset()
    local ns = T.Boot()
    ns.ShareDiary(true)
    mock.fire("ADDON_LOADED", ns.addonName)
    ns.db.settings.introSeen = true
    mock.fire("PLAYER_LOGIN")
    Eq(ns.diaryShared, true, "setting up: the diary is not shared")
    Check(type(_G.SocialDiaryDB.shared) == "table" and ns.db.diary == _G.SocialDiaryDB.shared.diary,
        "setting up: the shared diary is not in the account file")
    return ns, Populate(ns, n)
end

-- The packed strangers of a diary, [guid] = line, in whichever shape it is
-- in: the map while playing, the pages once logged out
-- (.claude/features/paged-strangers.md R2: records `guid .. "\t" .. line`
-- joined by "\n"), or both.
local function Lines(diary)
    local out = {}
    for _, page in ipairs(type(diary.strangerPages) == "table" and diary.strangerPages or {}) do
        if type(page) == "string" then
            for record in (page .. "\n"):gmatch("(.-)\n") do
                local guid, line = record:match("^([^\t]+)\t(.*)$")
                if guid then out[guid] = line end
            end
        end
    end
    for guid, line in pairs(type(diary.strangers) == "table" and diary.strangers or {}) do out[guid] = line end
    return out
end

-- Whether someone is still on record, in either shape, without unpacking them.
local function Has(diary, guid)
    return Lines(diary)[guid] ~= nil or rawget(diary.characters, guid) ~= nil
end

-- A diary (or a file holding one under `data` or `shared`) with its packed
-- strangers as one map, `paged`, whatever shape they were saved in: two
-- logouts write the same people into different page strings once somebody
-- went, so files are compared this way.
local function Normal(t)
    t = Copy(t)
    local function Flat(d)
        if type(d) ~= "table" then return end
        d.paged = Lines(d)
        d.strangers, d.strangerPages = nil, nil
    end
    if type(t.data) == "table" or type(t.shared) == "table" then
        Flat(t.data)
        Flat(t.shared)
    else
        Flat(t)
    end
    return t
end

-- The count of `root` with every stranger 1..n left out, record, rows and
-- line, no `strangerPages`, and a `strangers` map left empty where there
-- was one (lead's run, 7 Dec 2026: Budget forgets them all and the empty
-- map's key is still in the file): what the budget
-- counts before it forgets anyone (lead's decision, 7 Dec 2026). Nobody is
-- forgotten when the budget is below it.
local function CountWithout(root, name, n, diaryKey)
    local t = Copy(root)
    local d = t[diaryKey or "data"]
    if type(d) == "table" then
        for i = 1, n do
            if type(d.characters) == "table" then d.characters[Guid(i)] = nil end
            if type(d.sightings) == "table" then d.sightings[Guid(i)] = nil end
            if type(d.strangers) == "table" then d.strangers[Guid(i)] = nil end
        end
        -- Lines that are not strangers 1..n (one that cannot be read) stay.
        local left = {}
        for guid, line in pairs(Lines(d)) do
            local i = tonumber(guid:match("^Player%-4620%-0D(%x+)$") or "", 16)
            if not (i and i >= 1 and i <= n) then left[guid] = line end
        end
        d.strangerPages = nil
        -- A map stays in the file, empty, once its strangers are gone (its
        -- key is a constant); pages go whole.
        d.strangers = (type(d.strangers) == "table" or next(left)) and left or nil
    end
    return Count(t, name)
end

-- Of strangers 1..n exactly the `d` seen longest ago are gone: 1..d.
-- Catches a trim that takes the wrong end, or anyone out of turn.
local function OldestGone(what, diary, n, d)
    for i = 1, n do
        if i <= d then
            Check(not Has(diary, Guid(i)), ("%s: stranger %d of the %d seen longest ago is still there"):format(what, i, d))
            Eq(rawget(diary.sightings, Guid(i)), nil, ("%s: stranger %d went and their sightings stayed"):format(what, i))
        else
            Check(Has(diary, Guid(i)), ("%s: stranger %d was seen later than the %d who had to go, and is gone")
                :format(what, i, d))
        end
    end
end

-- The two without sightings are still on record in `diary` (as saved, or
-- ns.db): the import's person, with what the import holds of them, and the
-- character's own record.
local function Kept(what, diary)
    Check(rawget(diary.characters, IMPORTED) ~= nil, what .. ": the trim took someone an import keeps")
    Check(type(diary.imports) == "table" and type(diary.imports.rt60) == "table"
        and type(diary.imports.rt60.people) == "table" and diary.imports.rt60.people[IMPORTED] ~= nil, what .. ": the import lost its person")
    Check(rawget(diary.characters, ME) ~= nil, what .. ": the trim took the character's own record")
end

-- A snapshot of a diary without strangers 1..d, as the trim should leave it.
local function Without(diary, d)
    for i = 1, d do
        for _, store in ipairs({ "strangers", "paged", "characters", "sightings" }) do
            if type(diary[store]) == "table" then diary[store][Guid(i)] = nil end
        end
    end
    return diary
end

-- The account file without the trims, which are checked on their own.
local function NoTrims(account)
    account = Copy(account)
    account.trims = nil
    return account
end

local function Trims()
    local trims = _G.SocialDiaryDB.trims
    Check(type(trims) == "table", "SocialDiaryDB.trims is not a table")
    return trims
end

-- The record with the latest time (the design does not say which end of the
-- array is the newest, so no check here leans on it).
local function Newest(trims)
    local newest
    for _, rec in pairs(trims) do
        if type(rec) == "table" and (not newest or (rec.t or 0) > (newest.t or 0)) then newest = rec end
    end
    return newest
end

-- A record, field by field, and no field the design does not name.
local FIELDS = { t = true, guid = true, dropped = true, constants = true, over = true, told = true, shared = true }
local function RecordIs(what, rec, want)
    Check(type(rec) == "table", what .. ": no record")
    for key in pairs(rec) do
        Check(FIELDS[key], what .. ": the record has a field the design does not name: " .. tostring(key))
    end
    Eq(rec.t, want.t, what .. ": the record's time")
    Eq(rec.guid, ME, what .. ": the record's character")
    Eq(rec.dropped, want.dropped, what .. ": the record's dropped")
    Eq(rec.constants, want.constants, what .. ": the record's count")
    Eq(rec.over, want.over, what .. ": the record's over")
    Eq(rec.told, want.told, what .. ": the record's told")
    Eq(rec.shared, want.shared, what .. ": the record's shared")
end

--------------------------------------------------------------------------
Section("before the diary is loaded, nothing to trim")

do
    local bare = T.Load()
    local ok, dropped = pcall(function() return (bare.Strangers.Budget(0)) end)
    Check(ok, "Strangers.Budget without a diary raised: " .. tostring(dropped))
    Eq(dropped, 0, "Strangers.Budget without a diary")
end

--------------------------------------------------------------------------
Section("the two numbers")

local ns = World(0)
Eq(ns.CONSTANT_LIMIT, 262144, "the client's limit")
Eq(ns.CONSTANT_BUDGET, 200000, "the budget: the count the client was seen to load")

--------------------------------------------------------------------------
Section("CountConstants: numbers counted by hand")

-- Each case is counted by hand in its comment; the addon's count and the
-- test's own must both come to it. A count that comes out low is the one
-- failure this feature cannot afford, so most cases are ones a cheaper
-- count would get wrong.
local function Counts(what, root, name, want)
    Eq(ns.CountConstants(root, name), want, "CountConstants, " .. what)
    Eq(Count(root, name), want, "the test's own count, " .. what)
end

Counts("an empty table", {}, nil, 0)
-- Only the name.
Counts("an empty table and its name", {}, "SocialDiaryDB", 1)
-- Keys count: a b c, and the 1. "a" is a key and a value: once.
Counts("keys, and a value that is also a key", { a = 1, b = "a", c = true }, nil, 4)
-- x y, and the positions 1 2 3. "x" twice: once.
Counts("an array with a value twice", { "x", "y", "x" }, nil, 5)
-- Positions count though the client may not spend a constant on them: an
-- upper bound on purpose. a b c d + 1 2 3 4.
Counts("array positions", { "a", "b", "c", "d" }, nil, 8)
-- A string and a number that print alike are two.
Counts("\"1\" and 1", { ["1"] = 1 }, nil, 2)
Counts("1 and \"1\"", { "1" }, nil, 2)
Counts("\"7\" beside 7", { n = 7, s = "7" }, nil, 4)                   -- n s "7" + 7
-- Booleans count nothing, as a key or as a value: only "flag".
Counts("booleans", { [true] = false, flag = true, [false] = true }, nil, 1)
-- Nothing that is not a string or a number: f, g.
Counts("a function and a coroutine", { f = print, g = coroutine.create(function() end) }, nil, 2)
-- Nested: people name level count Odo Ina (6) + 1 2 12 (3). The 2 is a
-- position and a value, 12 is there twice, "name" and "level" twice.
Counts("nested tables", { people = { { name = "Odo", level = 12 }, { name = "Ina", level = 12 } }, count = 2 }, nil, 9)
-- Three deep, and something only at the bottom: a b c deep + 1 + 0.5.
Counts("three tables deep", { a = { b = { c = { "deep", [0.5] = true } } } }, nil, 6)
-- A value shared between two places far apart: left right note seen + "kept" + 3.
Counts("one value in two places", { left = { note = "kept", seen = 3 }, right = { note = "kept", seen = 3 } }, nil, 6)
-- One table reached twice: x + 1 2 (the 1 is a position and x's value).
local twice = { x = 1 }
Counts("one table in two places", { twice, twice }, nil, 3)
-- Numbers: positions 1 2 3, values -1 1 0.5 0 -> 1 2 3 4 -1 0.5 0.
Counts("negative, whole and broken numbers", { -1, 1, 0.5, 0 }, nil, 7)
Counts("a number as a key", { [1789680679] = "then", [0.25] = "a quarter" }, nil, 4)
-- A number that is not itself is skipped: a b + 0.
Counts("not a number", { a = 0 / 0, b = 0 }, nil, 3)
-- ... and one that is, however large, counts: a + inf.
Counts("infinity", { a = math.huge }, nil, 2)
-- The empty string is a string: once.
Counts("the empty string", { [""] = "" }, nil, 1)
-- The name: already a key (not twice), new (once more), not given.
Counts("the name is already a string", { SocialDiaryDB = 1 }, "SocialDiaryDB", 2)
Counts("the name is new", { SocialDiaryDB = 1 }, "SocialDiaryCharDB", 3)
Counts("no name", { SocialDiaryDB = 1 }, nil, 2)
Counts("the name is a value somewhere below", { a = { b = "SocialDiaryDB" } }, "SocialDiaryDB", 3)
-- A root that is no table counts as itself.
Counts("a string for a root", "alone", nil, 1)
Counts("a number for a root", 5, nil, 1)
Counts("a boolean for a root", true, nil, 0)
Counts("a string for a root, named as itself", "alone", "alone", 1)
Counts("a string for a root, named otherwise", "alone", "SocialDiaryDB", 2)
-- A save in small: schema settings toasts data diary strangers characters
-- names first surname Odo Marsh (12), two GUIDs (2), a line (1), the
-- numbers 8 and 1 (2), and the variable's name (1).
local small = { schema = 8, settings = { toasts = false }, data = { diary = {},
    strangers = { ["Player-4620-0D000001"] = "a line" },
    characters = { ["Player-4620-0D000002"] = { names = { { first = "Odo", surname = "Marsh" } } } } } }
Counts("a save in small", small, "SocialDiaryCharDB", 12 + 2 + 1 + 2 + 1)
-- The count reads and never writes.
local smallWas = Copy(small)
ns.CountConstants(small, "SocialDiaryCharDB")
Same(smallWas, small, "CountConstants changed what it counted")

--------------------------------------------------------------------------
Section("the saved root, and a diary under its budget")

local now
ns, now = World(N)
local root, name = ns.SavedRoot()
Check(root == _G.SocialDiaryCharDB, "a character's own diary: SavedRoot is not SocialDiaryCharDB")
Eq(name, "SocialDiaryCharDB", "a character's own diary: SavedRoot's name")

-- A real diary, both counts: the addon's is never the lower one.
local count = Count(_G.SocialDiaryCharDB, "SocialDiaryCharDB")
Eq(ns.CountConstants(root, name), count, "CountConstants on the diary as it is in a session")
Eq(ns.CountConstants(root), Count(root), "CountConstants on the diary, without the name")
Check(count >= 2 * N, "setting up: forty strangers cost less than two values each")

-- The account file is another file: what it holds is not this file's count.
-- (A build that counts the account variable, or both, sees a diary over its
-- budget here and drops somebody.)
_G.SocialDiaryDB.pebbles = Ballast(300)

local acc, chr = Copy(_G.SocialDiaryDB), Copy(_G.SocialDiaryCharDB)
local dropped, constants = ns.Strangers.Budget(count + 1000)
Eq(dropped, 0, "under the budget, somebody was dropped")
Eq(constants, count, "under the budget, the count returned")
-- Exactly at the budget is not over it.
dropped, constants = ns.Strangers.Budget(count)
Eq(dropped, 0, "exactly at the budget, somebody was dropped")
Eq(constants, count, "exactly at the budget, the count returned")
-- No argument: ns.CONSTANT_BUDGET, far above this diary.
dropped, constants = ns.Strangers.Budget()
Eq(dropped, 0, "under the default budget, somebody was dropped")
Eq(constants, count, "under the default budget, the count returned")
Eq(#Trims(), 0, "under the budget, a record was written")
Eq(next(Trims()), nil, "under the budget, something was written into trims")
Same(acc, Copy(_G.SocialDiaryDB), "under the budget, the account file changed")
Same(chr, Copy(_G.SocialDiaryCharDB), "under the budget, the character file changed")
-- Nothing to say at a login either.
local stop = Listen()
ns.ReportTrim()
Eq(#stop(), 0, "ReportTrim spoke with no record at all")

--------------------------------------------------------------------------
Section("over the budget: the strangers seen longest ago go, and nobody else")

-- (the same diary: forty packed strangers, 2 values each: a GUID, a line;
-- mid-session the strangers are still the map, not pages)
-- Seven over. The rounds forget in proportion (ceil(strangers * over /
-- (count - count without strangers)), lead's decision 7 Dec 2026): 4 here.
-- More than 7 is a trim that does not stop when it is under.
local OVER = 7
local budget = count - OVER
Check(CountWithout(_G.SocialDiaryCharDB, "SocialDiaryCharDB", N) <= budget,
    "setting up: seven over is more than all the strangers together")
acc, chr = Copy(_G.SocialDiaryDB), Copy(_G.SocialDiaryCharDB)
dropped, constants = ns.Strangers.Budget(budget)
Check(type(dropped) == "number" and dropped >= 1,
    "seven over, nobody was dropped: " .. tostring(dropped))
Check(dropped <= OVER, "seven over, more strangers went than values were over: " .. tostring(dropped))
local after = Count(_G.SocialDiaryCharDB, "SocialDiaryCharDB")
Check(after <= budget, ("after the trim the diary is still over its budget: %d > %d"):format(after, budget))
Eq(constants, after, "the count returned is not the count after the trim")
OldestGone("seven over", ns.db, N, dropped)
-- Everything else, value for value: the lines left are the very lines,
-- the diary's entry, the buffer's rows, the user's own, the settings, the
-- journey and every other store.
chr.data = Without(chr.data, dropped)
Same(chr, Copy(_G.SocialDiaryCharDB), "seven over: something else in the character file changed")
Same(NoTrims(acc), NoTrims(_G.SocialDiaryDB), "seven over: something else in the account file changed")
for _, guid in ipairs(PROTECTED) do
    Check(rawget(ns.db.characters, guid) ~= nil, "the trim took someone who is no stranger: " .. guid)
    Check(rawget(ns.db.sightings, guid) ~= nil, "the trim took the sightings of someone who is no stranger: " .. guid)
end
Kept("seven over", ns.db)
Check(ns.db.diary[DIARY] ~= nil, "the trim took a diary entry")
Check(ns.db.interactions[DEALT] ~= nil, "the trim took the interaction buffer's rows")
Check(ns.OwnCharacters()[ALT] ~= nil and ns.OwnCharacters()[ME] ~= nil, "the trim took one of the user's own")
Eq(ns.Characters.FullName(Guid(dropped + 1)), "Vera Holt" .. (dropped + 1), "the first stranger kept does not unpack")
Eq(#ns.Sightings.For(Guid(dropped + 1)), 1, "the first stranger kept lost their sighting")
ns.Strangers.Pack()

Eq(#Trims(), 1, "a trim is one record")
RecordIs("seven over", Trims()[1], { t = now, dropped = dropped, constants = after })

-- A successful trim is silent: at the next login too.
stop = Listen()
ns.ReportTrim()
Eq(#stop(), 0, "ReportTrim spoke after a trim that was enough")
Eq(Trims()[1].told, nil, "ReportTrim marked a record it did not tell")

-- One over: one goes, the one seen longest ago of those left.
local gone = dropped
count = Count(_G.SocialDiaryCharDB, "SocialDiaryCharDB")
mock.now = mock.now + 60
dropped, constants = ns.Strangers.Budget(count - 1)
Eq(dropped, 1, "one over")
gone = gone + 1
OldestGone("one over", ns.db, N, gone)
Check(constants <= count - 1, "one over: still over")
Eq(#Trims(), 2, "a second trim is a second record")
RecordIs("one over", Newest(Trims()), { t = mock.now, dropped = 1, constants = constants })

-- No argument: the budget is ns.CONSTANT_BUDGET, read when called.
local default = ns.CONSTANT_BUDGET
count = Count(_G.SocialDiaryCharDB, "SocialDiaryCharDB")
ns.CONSTANT_BUDGET = count - 1
dropped = ns.Strangers.Budget()
ns.CONSTANT_BUDGET = default
Eq(dropped, 1, "one over the default budget")
gone = gone + 1
OldestGone("one over the default budget", ns.db, N, gone)

--------------------------------------------------------------------------
Section("strangers saved as tables are trimmed with the packed ones")

do
    -- Odd strangers packed, even ones tables (seen this session, not yet
    -- packed again). Twenty over: at least one goes, at most twenty (each
    -- frees two values or more), oldest first whatever
    -- their shape. A trim that only knows the lines takes 1, 3, 5, ...
    local ns, now = World(N, true)
    local count = Count(_G.SocialDiaryCharDB, "SocialDiaryCharDB")
    local OVER = 20
    local acc, chr = Copy(_G.SocialDiaryDB), Copy(_G.SocialDiaryCharDB)
    local dropped, constants = ns.Strangers.Budget(count - OVER)
    Check(type(dropped) == "number" and dropped >= 1, "twenty over, mixed shapes: nobody went")
    Check(dropped <= OVER, "twenty over, mixed shapes: more went than values were over: " .. tostring(dropped))
    Check(dropped >= 2, "setting up: the trim never reached a stranger saved as a table")
    local after = Count(_G.SocialDiaryCharDB, "SocialDiaryCharDB")
    Check(after <= count - OVER, "mixed shapes: still over the budget")
    Eq(constants, after, "mixed shapes: the count returned")
    OldestGone("mixed shapes", ns.db, N, dropped)
    chr.data = Without(chr.data, dropped)
    Same(chr, Copy(_G.SocialDiaryCharDB), "mixed shapes: something else in the character file changed")
    Same(NoTrims(acc), NoTrims(_G.SocialDiaryDB), "mixed shapes: something else in the account file changed")
    RecordIs("mixed shapes", Trims()[1], { t = now, dropped = dropped, constants = after })
end

--------------------------------------------------------------------------
Section("a budget strangers alone cannot reach: nobody is forgotten, and the record says over")

-- Lead's decision (7 Dec 2026, paged strangers): the file is counted once
-- with every stranger left out first; still over then, forgetting them
-- would lose them for nothing, so nobody goes.
do
    local ns, now = World(N)
    local count = Count(_G.SocialDiaryCharDB, "SocialDiaryCharDB")
    local without = CountWithout(_G.SocialDiaryCharDB, "SocialDiaryCharDB", N)
    Check(without > 1 and without < count, "setting up: the count without strangers")
    for _, budget in ipairs({ 0, without - 1 }) do
        local what = "a budget of " .. (budget == 0 and "0" or "one under the count without strangers")
        _G.SocialDiaryDB.trims = {}
        local acc, chr = Copy(_G.SocialDiaryDB), Copy(_G.SocialDiaryCharDB)
        local dropped, constants = ns.Strangers.Budget(budget)
        Eq(dropped, 0, what .. ": strangers were dropped")
        Eq(constants, count, what .. ": the count returned")
        Same(chr, Copy(_G.SocialDiaryCharDB), what .. ": the character file changed")
        Same(NoTrims(acc), NoTrims(_G.SocialDiaryDB), what .. ": the account file changed")
        Kept(what, ns.db)
        Eq(#Trims(), 1, what .. " is one record")
        RecordIs(what, Trims()[1], { t = now, dropped = 0, constants = count, over = true })
    end
end

--------------------------------------------------------------------------
Section("a budget strangers alone stand above: the oldest go until it is under")

do
    local ns, now = World(N)
    local count = Count(_G.SocialDiaryCharDB, "SocialDiaryCharDB")
    local without = CountWithout(_G.SocialDiaryCharDB, "SocialDiaryCharDB", N)
    -- Half way between: about half the strangers have to go.
    local budget = without + math.floor((count - without) / 2)
    Check(budget < count and budget > without, "setting up: a budget between")
    local acc, chr = Copy(_G.SocialDiaryDB), Copy(_G.SocialDiaryCharDB)
    local dropped, constants = ns.Strangers.Budget(budget)
    Check(type(dropped) == "number" and dropped >= 1 and dropped < N,
        "half way to the count without strangers dropped " .. tostring(dropped))
    local after = Count(_G.SocialDiaryCharDB, "SocialDiaryCharDB")
    Check(after <= budget, ("half way: still over the budget: %d > %d"):format(after, budget))
    Eq(constants, after, "half way: the count returned")
    OldestGone("half way", ns.db, N, dropped)
    chr.data = Without(chr.data, dropped)
    Same(chr, Copy(_G.SocialDiaryCharDB), "half way: something that is no stranger changed")
    Same(NoTrims(acc), NoTrims(_G.SocialDiaryDB), "half way: the account file changed")
    Kept("half way", ns.db)
    RecordIs("half way", Trims()[1], { t = now, dropped = dropped, constants = after })

    -- Exactly the count without strangers: every stranger goes, nobody else.
    local ns2, now2 = World(N)
    without = CountWithout(_G.SocialDiaryCharDB, "SocialDiaryCharDB", N)
    chr = Copy(_G.SocialDiaryCharDB)
    dropped, constants = ns2.Strangers.Budget(without)
    Eq(dropped, N, "a budget of the count without strangers: the strangers dropped")
    OldestGone("the count without strangers", ns2.db, N, N)
    after = Count(_G.SocialDiaryCharDB, "SocialDiaryCharDB")
    Check(after <= without, ("the count without strangers: still over: %d > %d"):format(after, without))
    chr.data = Without(chr.data, N)
    Same(chr, Copy(_G.SocialDiaryCharDB), "the count without strangers: something that is no stranger changed")
    Kept("the count without strangers", ns2.db)
    RecordIs("the count without strangers", Trims()[1], { t = now2, dropped = N, constants = after })
end

--------------------------------------------------------------------------
Section("over with no strangers left: nothing else is dropped, and the next login says so once")

do
    local ns, now = World(0)
    local count = Count(_G.SocialDiaryCharDB, "SocialDiaryCharDB")
    local acc, chr = Copy(_G.SocialDiaryDB), Copy(_G.SocialDiaryCharDB)
    local dropped, constants = ns.Strangers.Budget(count - 1)
    Eq(dropped, 0, "no strangers: something was dropped")
    Eq(constants, count, "no strangers: the count returned")
    Same(chr, Copy(_G.SocialDiaryCharDB), "no strangers: the character file changed")
    Same(NoTrims(acc), NoTrims(_G.SocialDiaryDB), "no strangers: the account file changed")
    Eq(#Trims(), 1, "over with nothing dropped is still a record")
    RecordIs("no strangers", Trims()[1], { t = now, dropped = 0, constants = count, over = true })

    -- The login step: one line, then told, then silent.
    local stop = Listen()
    ns.ReportTrim()
    Eq(#stop(), 1, "ReportTrim: an untold record that is over is one chat line")
    Eq(Trims()[1].told, true, "ReportTrim did not mark the record told")
    Eq(Trims()[1].over, true, "ReportTrim changed the record's over")
    stop = Listen()
    ns.ReportTrim()
    ns.ReportTrim()
    Eq(#stop(), 0, "ReportTrim told the same record again")

    -- A later trim that was enough takes the place of the record that was
    -- over, untold as it was: the diary is under again, so silent.
    Trims()[1].told = nil
    mock.now = mock.now + 60
    for i = 1, 5 do Meet(ns, Guid(i), "Vera", "Holt" .. i, SeenAt(mock.now, i)) end
    ns.Strangers.Pack()
    count = Count(_G.SocialDiaryCharDB, "SocialDiaryCharDB")
    Eq((ns.Strangers.Budget(count - 1)), 1, "setting up: the later trim")
    Eq(#Trims(), 1, "a trim that was enough did not take the over record's place")
    Eq(Newest(Trims()).over, nil, "a trim that was enough is marked over")
    stop = Listen()
    ns.ReportTrim()
    Eq(#stop(), 0, "ReportTrim spoke though the newest record is not over")

    -- Records made by hand, one at a time (so the array's order plays no part).
    local function Told(what, rec, lines, told)
        _G.SocialDiaryDB.trims = { rec }
        local stop = Listen()
        ns.ReportTrim()
        Eq(#stop(), lines, "ReportTrim, " .. what .. ": chat lines")
        Eq(rec.told, told, "ReportTrim, " .. what .. ": told")
    end
    Told("over, untold", { t = now - DAY, guid = ME, dropped = 0, constants = 300000, over = true }, 1, true)
    Told("over, strangers dropped, untold", { t = now - DAY, guid = ME, dropped = 12, constants = 250000, over = true }, 1, true)
    Told("over, told", { t = now - DAY, guid = ME, dropped = 0, constants = 300000, over = true, told = true }, 0, true)
    Told("not over", { t = now - DAY, guid = ME, dropped = 3, constants = 199000 }, 0, nil)
    -- Another of the user's characters logged out over, with a diary of
    -- its own: that is another file. Not told here, and left untold for
    -- the character it is about (review 2 Dec 2026).
    Told("over, another character's", { t = now - DAY, guid = ALT, dropped = 0, constants = 300000, over = true }, 0, nil)
    -- A shared diary's record, while this character keeps its own: the same.
    Told("over, a shared diary's", { t = now - DAY, guid = ME, dropped = 0, constants = 300000, over = true, shared = true }, 0, nil)
    -- This character's record is the one told, whichever came last.
    do
        local mine = { t = now - 2 * DAY, guid = ME, dropped = 0, constants = 300000, over = true }
        local alts = { t = now - DAY, guid = ALT, dropped = 0, constants = 300000, over = true }
        _G.SocialDiaryDB.trims = { mine, alts }
        local stop = Listen()
        ns.ReportTrim()
        Eq(#stop(), 1, "ReportTrim: this character's record, behind another character's, was not told")
        Eq(mine.told, true, "ReportTrim: this character's record was not marked told")
        Eq(alts.told, nil, "ReportTrim marked another character's record told")
    end
    _G.SocialDiaryDB.trims = {}
    stop = Listen()
    ns.ReportTrim()
    Eq(#stop(), 0, "ReportTrim spoke with no record")
end

--------------------------------------------------------------------------
-- A whole logout
--------------------------------------------------------------------------

-- The world, everyone asked after (so the strangers are tables when the
-- logout comes, as after a session that saw them), and PLAYER_LOGOUT under
-- `budget` (nil: the default). Two calls make the same diary to the second:
-- one under the default budget says what the other should have left.
local function Logout(n, budget, held, failPages, prepare)
    local ns, now = World(n)
    if prepare then prepare(ns, now) end
    -- The next `failPages` Page calls raise (ns._test.FailStrangerPage, the
    -- paged-strangers build's hook): 2 saves the diary in the map's shape.
    if failPages then ns._test.FailStrangerPage = failPages end
    local was = {}
    for i = 1, n do
        was[i] = { record = Copy(ns.Characters.Get(Guid(i))), rows = Copy(ns.Sightings.For(Guid(i))) }
        Check(was[i].record ~= nil and #was[i].rows == 1, "setting up: stranger " .. i)
    end
    if held then ns.Strangers.Hold(true) end
    local default = ns.CONSTANT_BUDGET
    if budget then ns.CONSTANT_BUDGET = budget end
    mock.fire("PLAYER_LOGOUT")
    ns.CONSTANT_BUDGET = default
    return { ns = ns, now = now, was = was, acc = Copy(_G.SocialDiaryDB), chr = Copy(_G.SocialDiaryCharDB),
        text = Saved() }
end

--------------------------------------------------------------------------
Section("a logout over the budget, its strangers paged: nobody is forgotten, the record says over")

local control = Logout(N)
Eq(type(control.acc.trims), "table", "trims has no default")
Eq(next(control.acc.trims), nil, "a logout under the default budget wrote a record")
local controlLines = Lines(control.chr.data)
for i = 1, N do
    Eq(type(controlLines[Guid(i)]), "string", "a logout under the default budget lost stranger " .. i)
end
local count0 = Count(control.chr, "SocialDiaryCharDB")
-- The count as saved, every stranger left out. Logged out the strangers
-- are pages (.claude/features/paged-strangers.md), forty in one: they
-- cost a few constants, not eighty.
local without0 = CountWithout(control.chr, "SocialDiaryCharDB", N)
Check(count0 > without0 + 1, ("setting up: the strangers cost the saved file %d constants"):format(count0 - without0))

-- Review decision (7 Dec 2026): paged, a stranger is a sliver of a
-- constant, so the budget never forgets them; it only writes down that the
-- diary stayed over, for the next login to tell. Both ways over: by more
-- than the strangers cost, and by less (forgetting all of them would get
-- under). A trim that runs before the packing, or forgets in proportion
-- under pages, drops somebody here.
local trimmed
for _, b in ipairs({ without0 - 1, without0 + 1, count0 - 1 }) do
    local what = ("a paged logout %d over"):format(count0 - b)
    local over = Logout(N, b)
    Eq(#Trims(), 1, what .. ": not one record")
    local rec = Trims()[1]
    RecordIs(what, rec, { t = over.now, dropped = 0, constants = Count(_G.SocialDiaryCharDB, "SocialDiaryCharDB"),
        over = true })
    Same(Normal(control.chr), Normal(over.chr), what .. ": the character file changed")
    Same(NoTrims(control.acc), NoTrims(over.acc), what .. ": the account file differs by more than the record")
    for i = 1, N do
        Eq(type(Lines(_G.SocialDiaryCharDB.data)[Guid(i)]), "string", what .. ": stranger " .. i .. " is gone")
    end
    trimmed = over
end
budget = count0 - 1

-- The next login: everyone as before, and the login says once that the
-- diary stayed over.
do
    local plain, saidPlain = Relog(control.text)
    Eq(plain.Characters.FullName(Guid(1)), "Vera Holt1", "setting up: an untrimmed diary after a login")
    local fresh, said = Relog(trimmed.text)
    Eq(#said, #saidPlain + 1, "the login after a paged logout that stayed over is not one chat line more")
    Eq(#Trims(), 1, "the login wrote a record")
    Eq(Trims()[1].told, true, "the login did not mark the record told")
    for i = 1, N do
        Eq(type(rawget(fresh.db.strangers, Guid(i))), "string", "after a login, stranger " .. i .. " is not a line")
        Same(trimmed.was[i].record, Copy(fresh.Characters.Get(Guid(i))), "after a login, stranger " .. i .. "'s record")
        Same(trimmed.was[i].rows, Copy(fresh.Sightings.For(Guid(i))), "after a login, stranger " .. i .. "'s rows")
    end
    Eq(fresh.Characters.FullName(DIARY), "Odo Marsh", "after a login, the diary entry's name")
    Check(fresh.db.diary[DIARY] ~= nil, "after a login, the diary entry")
    Eq(fresh.Characters.FullName(DEALT), "Ina Reed", "after a login, the name of someone in the buffer")
    Eq(T.Rows(DEALT, "trade"), 1, "after a login, the buffer's row")
    Eq(fresh.Characters.FullName(ALT), "Jory Pell", "after a login, the user's other character")
    Eq(fresh.Characters.FullName(IMPORTED), "Sela Wick", "after a login, the person an import keeps")
    Check(fresh.Import.KeepsPerson(IMPORTED), "after a login, the import no longer keeps its person")
    Check(fresh.Characters.Get(ME) ~= nil, "after a login, the character's own record")
    Eq(#fresh.Sightings.For(DIARY), 1, "after a login, the diary entry's sighting")

    -- Logged out again under the same budget: still nobody, one record
    -- (it takes the place of the last), told already.
    fresh.CONSTANT_BUDGET = budget
    mock.fire("PLAYER_LOGOUT")
    fresh.CONSTANT_BUDGET = default
    Eq(#Trims(), 1, "a second paged logout over the budget: the list grew")
    Eq(Trims()[1].dropped, 0, "a second paged logout over the budget forgot somebody")
    Eq(Trims()[1].told, true, "a second paged logout over the budget lost the told")
    local lines = Lines(_G.SocialDiaryCharDB.data)
    for i = 1, N do Check(lines[Guid(i)] ~= nil, "a second paged logout lost stranger " .. i) end
end

--------------------------------------------------------------------------
Section("a paged logout over the budget forgets the strangers still tables, oldest first, never a line")

-- Second review (7 Dec 2026): paged, the budget forgets only strangers
-- Pack could not put into a line (a field the line does not know), oldest
-- first, until the file is under; every paged line stays. Over for what is
-- no stranger, and no such table to forget: nobody (the section above).
do
    local TABLES = 20
    local function Odd(j) return Guid(600 + j) end
    -- Twenty strangers whose records carry a field no line knows, so each
    -- stays a table; the higher the number, the later seen, all seen before
    -- any packed stranger (a trim that takes "the oldest" across both
    -- shapes, or lines first, takes the wrong ones).
    -- And BOTH, a table whose GUID has a line beside it that will not
    -- open (so Pack cannot merge the two), seen before everyone: never
    -- forgotten while paged.
    local BOTH = Guid(650)
    local function Tables(ns, now)
        for j = 1, TABLES do
            local at = now - 4 * DAY + j * 60
            Meet(ns, Odd(j), "Wren", "Tally" .. j, at)
            rawget(ns.db.characters, Odd(j)).mood = "wary " .. j
        end
        Meet(ns, BOTH, "Wren", "Twice", now - 5 * DAY)
        rawget(ns.db.characters, BOTH).mood = "both"
        ns.db.strangers[BOTH] = "not a line at all"
    end
    local control = Logout(N, nil, false, nil, Tables)
    Check(control.chr.data.characters[BOTH] ~= nil, "setting up: the table beside a line was not saved")
    Eq(Lines(control.chr.data)[BOTH], "not a line at all", "setting up: the line beside a table was not saved")
    for j = 1, TABLES do
        Check(control.chr.data.characters[Odd(j)] ~= nil, "setting up: stranger table " .. j .. " was not saved as a table")
        Eq(Lines(control.chr.data)[Odd(j)], nil, "setting up: stranger table " .. j .. " went into a line")
    end
    local count = Count(control.chr, "SocialDiaryCharDB")
    -- The file without the tables (records and rows): what forgetting them
    -- all would come to.
    local bare = Copy(control.chr)
    for j = 1, TABLES do bare.data.characters[Odd(j)], bare.data.sightings[Odd(j)] = nil, nil end
    local withoutTables = Count(bare, "SocialDiaryCharDB")
    Check(count - withoutTables >= TABLES, "setting up: twenty tables cost too little to trim by")
    local b = withoutTables + math.floor((count - withoutTables) / 2)

    local trimmed = Logout(N, b, false, nil, Tables)
    local saved = _G.SocialDiaryCharDB
    local after = Count(saved, "SocialDiaryCharDB")
    Check(after <= b, ("tables over the budget: the saved file is still over: %d > %d"):format(after, b))
    local rec = Trims()[1]
    Check(type(rec) == "table" and type(rec.dropped) == "number" and rec.dropped >= 1 and rec.dropped < TABLES,
        "tables over the budget: dropped " .. tostring(rec and rec.dropped))
    local d = rec and rec.dropped or 0
    for j = 1, TABLES do
        if j <= d then
            Eq(saved.data.characters[Odd(j)], nil, "tables over the budget: table " .. j .. ", among the oldest, stayed")
            Eq(saved.data.sightings[Odd(j)], nil, "tables over the budget: table " .. j .. " went and its rows stayed")
        else
            Check(saved.data.characters[Odd(j)] ~= nil, "tables over the budget: table " .. j .. ", seen later, went")
        end
    end
    local lines = Lines(saved.data)
    for i = 1, N do
        Eq(lines[Guid(i)], Lines(control.chr.data)[Guid(i)], "tables over the budget: paged stranger " .. i .. " was touched")
    end
    Check(saved.data.characters[BOTH] ~= nil, "tables over the budget: the table beside a line was forgotten")
    Eq(lines[BOTH], "not a line at all", "tables over the budget: the line beside a table was forgotten")
    RecordIs("tables over the budget", rec, { t = trimmed.now, dropped = d, constants = after })
    local expected = Normal(control.chr)
    for j = 1, d do expected.data.characters[Odd(j)], expected.data.sightings[Odd(j)] = nil, nil end
    Same(expected, Normal(trimmed.chr), "tables over the budget: something else changed")
    Kept("tables over the budget", saved.data)

    -- Forgetting every table would still leave it over: nobody, the record
    -- says over (pages are never forgotten, so they count either way).
    local tooFar = Logout(N, withoutTables - 1, false, nil, Tables)
    local rec2 = Trims()[1]
    Eq(rec2 and rec2.dropped, 0, "over even without the tables: somebody was forgotten")
    Eq(rec2 and rec2.over, true, "over even without the tables: the record does not say over")
    Same(Normal(control.chr), Normal(tooFar.chr), "over even without the tables: the file changed")
end

--------------------------------------------------------------------------
Section("past the hard limit, the forgettable strangers go even when the budget is out of reach")

-- Third review (7 Dec 2026): the budget's "nobody, when it cannot help"
-- stops at ns.CONSTANT_LIMIT. A file past the limit is not loaded at all
-- (ns.CONSTANT_LIMIT, Core/DB.lua), so whoever can be forgotten goes:
-- the rounds aim at the count without them, so all of them in practice.
-- Paged lines never. Small numbers: both bounds lowered.
do
    local TABLES = 20
    local function Odd(j) return Guid(620 + j) end
    local function Tables(limit)
        return function(ns, now)
            for j = 1, TABLES do
                Meet(ns, Odd(j), "Wren", "Holloway" .. j, now - 4 * DAY + j * 60)
                rawget(ns.db.characters, Odd(j)).mood = "late " .. j
            end
            if limit then ns.CONSTANT_LIMIT = limit end
        end
    end
    local function Bare(chr)
        local bare = Copy(chr)
        for j = 1, TABLES do bare.data.characters[Odd(j)], bare.data.sightings[Odd(j)] = nil, nil end
        return Count(bare, "SocialDiaryCharDB")
    end

    for _, shape in ipairs({ "paged", "map" }) do
        local fail = shape == "map" and 2 or nil
        local handler = _G.geterrorhandler
        _G.geterrorhandler = function() return function() end end
        local control = Logout(N, nil, false, fail, Tables())
        local count = Count(control.chr, "SocialDiaryCharDB")
        local without = Bare(control.chr)
        Check(count - without >= TABLES, shape .. ": setting up: the tables cost too little")
        -- A budget below the file without any stranger (lines or tables):
        -- by the budget alone, nobody goes.
        local floor_ = CountWithout(control.chr, "SocialDiaryCharDB", N) - (count - without) - 5
        local limit = without + math.floor((count - without) / 2)

        -- Past the limit: tables go, oldest first, until under it.
        local trimmed = Logout(N, floor_, false, fail, Tables(limit))
        _G.geterrorhandler = handler
        local saved = _G.SocialDiaryCharDB
        local after = Count(saved, "SocialDiaryCharDB")
        local what = shape .. " past the limit"
        Check(after <= limit, ("%s: still past the limit: %d > %d"):format(what, after, limit))
        -- Past the limit, the rounds aim at the count without every
        -- forgettable stranger ("pages", 7 Dec 2026): all of them go at
        -- once. Paged, that is the tables; saved as a map, the lines too.
        local rec = Trims()[1]
        local d = rec and rec.dropped or 0
        local all = shape == "paged" and TABLES or TABLES + N
        Eq(d, all, what .. ": not every forgettable stranger went")
        Eq(rec and rec.over, true, what .. ": the record does not say over (the budget is still out of reach)")
        for j = 1, TABLES do
            Eq(saved.data.characters[Odd(j)], nil, what .. ": table " .. j .. " stayed")
        end
        local lines, was = Lines(saved.data), Lines(control.chr.data)
        for i = 1, N do
            if shape == "paged" then
                Eq(lines[Guid(i)], was[Guid(i)], what .. ": paged stranger " .. i .. "'s line was touched")
            else
                Eq(lines[Guid(i)], nil, what .. ": map-shaped stranger " .. i .. " stayed")
            end
        end
        Kept(what, saved.data)

        -- Over the budget, under the limit: nobody, the record says over.
        _G.geterrorhandler = function() return function() end end
        local under = Logout(N, floor_, false, fail, Tables(count + 10))
        _G.geterrorhandler = handler
        local rec2 = Trims()[1]
        Eq(rec2 and rec2.dropped, 0, shape .. " under the limit: somebody was forgotten")
        Eq(rec2 and rec2.over, true, shape .. " under the limit: the record does not say over")
        Same(Normal(control.chr), Normal(under.chr), shape .. " under the limit: the file changed")
    end
end

--------------------------------------------------------------------------
Section("paged, lines Page could not page are forgotten like tables, oldest first")

-- A line with a raw tab that cannot be read whole (its names torn, its head
-- still says when) is neither fixed nor unpacked, so Page leaves it in the
-- map. Paged, the budget treats such lines as it treats tables: forgotten
-- oldest first; a paged line never.
do
    local KEPT = 20
    local function Torn(j) return Guid(680 + j) end
    local function Tear(ns, now)
        for j = 1, KEPT do
            Meet(ns, Torn(j), "Ines", "Roe" .. j, now - 4 * DAY + j * 60)
            rawget(ns.db.characters, Torn(j)).guild = "Ash\tOak"
        end
        ns.Strangers.Pack()
        for j = 1, KEPT do
            local line = ns.db.strangers[Torn(j)]
            Check(type(line) == "string" and line:find("%09", 1, true), "setting up: torn stranger " .. j .. " not packed")
            local a = line:find(";", 1, true)
            local b = line:find(";", a + 1, true)
            ns.db.strangers[Torn(j)] = (line:sub(1, a) .. "Ines,Roe,x,y" .. line:sub(b)):gsub("%%09", "\t")
        end
    end
    local control = Logout(N, nil, false, nil, Tear)
    local diary = control.chr.data
    for j = 1, KEPT do
        Eq(type(diary.strangers) == "table" and type(diary.strangers[Torn(j)]), "string",
            "setting up: torn stranger " .. j .. " is not kept in the map")
    end
    local count = Count(control.chr, "SocialDiaryCharDB")
    local bare = Copy(control.chr)
    for j = 1, KEPT do bare.data.strangers[Torn(j)] = nil end
    local without = Count(bare, "SocialDiaryCharDB")
    Check(count - without >= KEPT, "setting up: the kept lines cost too little")
    local b = without + math.floor((count - without) / 2)

    local trimmed = Logout(N, b, false, nil, Tear)
    local saved = _G.SocialDiaryCharDB
    local after = Count(saved, "SocialDiaryCharDB")
    Check(after <= b, ("kept lines over the budget: still over: %d > %d"):format(after, b))
    local rec = Trims()[1]
    local d = rec and rec.dropped or 0
    Check(d >= 1 and d < KEPT, "kept lines over the budget: dropped " .. tostring(rec and rec.dropped))
    local map = type(saved.data.strangers) == "table" and saved.data.strangers or {}
    for j = 1, KEPT do
        if j <= d then
            Eq(map[Torn(j)], nil, "kept lines: line " .. j .. ", among the oldest, stayed")
        else
            Eq(map[Torn(j)], diary.strangers[Torn(j)], "kept lines: line " .. j .. ", seen later, went or changed")
        end
    end
    local lines, was = Lines(saved.data), Lines(diary)
    for i = 1, N do
        Eq(lines[Guid(i)], was[Guid(i)], "kept lines over the budget: paged stranger " .. i .. " was touched")
    end
    Kept("kept lines over the budget", saved.data)
end

--------------------------------------------------------------------------
Section("Limit without the tables flag (Characters.Prune) forgets lines and tables alike")

do
    local ns = World(N, true)
    local went = ns.Strangers.Limit(N - 6)
    Eq(went, 6, "Limit(N - 6) on a mixed diary")
    OldestGone("Limit, mixed shapes", ns.db, N, 6)
    local tables, lines = 0, 0
    for i = 1, 6 do
        if i % 2 == 1 then lines = lines + 1 else tables = tables + 1 end
    end
    Check(lines == 3 and tables == 3, "setting up: the six oldest are not three of each shape")
    -- And through the login's prune, at the default limit.
    ns.db.settings.strangerLimit = N - 10
    ns.Characters.Prune()
    OldestGone("Characters.Prune at the limit", ns.db, N, 10)
end

--------------------------------------------------------------------------
Section("a logout whose paging failed twice is saved as a map, and forgets in proportion")

-- Only in the map's shape can forgetting strangers help (two constants
-- each): over, and under once they are left out, the oldest go until the
-- file is under.
do
    local handler = _G.geterrorhandler
    _G.geterrorhandler = function() return function() end end
    local map = Logout(N, nil, false, 2)
    Eq(next(map.chr.data.strangerPages or {}), nil, "setting up: paging failing twice still wrote pages")
    Eq(type(map.chr.data.strangers), "table", "setting up: paging failing twice saved no map")
    local count = Count(map.chr, "SocialDiaryCharDB")
    local without = CountWithout(map.chr, "SocialDiaryCharDB", N)
    Check(count - without >= 2 * N, ("setting up: forty strangers as a map cost %d constants"):format(count - without))
    local b = without + math.floor((count - without) / 2)
    local trimmed = Logout(N, b, false, 2)
    _G.geterrorhandler = handler
    local saved = _G.SocialDiaryCharDB
    Eq(type(saved.data.strangers), "table", "the trimmed logout was not saved as a map")
    local after = Count(saved, "SocialDiaryCharDB")
    Check(after <= b, ("a map-shaped logout: the saved file is over its budget: %d > %d"):format(after, b))
    local rec = Trims()[1]
    Check(type(rec) == "table" and type(rec.dropped) == "number" and rec.dropped >= 1 and rec.dropped < N,
        "a map-shaped logout half way dropped " .. tostring(rec and rec.dropped))
    RecordIs("a map-shaped logout", rec, { t = trimmed.now, dropped = rec.dropped, constants = after })
    OldestGone("a map-shaped logout", saved.data, N, rec.dropped)
    local expected = Normal(map.chr)
    expected.data = Without(expected.data, rec.dropped)
    Same(expected, Normal(trimmed.chr), "a map-shaped logout: something that is no stranger changed")
    Kept("a map-shaped logout", saved.data)
end

--------------------------------------------------------------------------
Section("a held logout (strangers saved as tables) is trimmed too")

do
    local control = Logout(N, nil, true)
    Eq(next((Lines(control.chr.data))), nil, "setting up: a held logout packed a stranger")
    for i = 1, N do
        Check(control.chr.data.characters[Guid(i)] ~= nil, "setting up: a held logout lost stranger " .. i)
    end
    Eq(next(control.acc.trims), nil, "a held logout under the default budget wrote a record")
    local count = Count(control.chr, "SocialDiaryCharDB")
    Check(count > count0, "setting up: tables cost no more than lines")

    -- Thirty over: tables cost several constants each, so a few go.
    local OVER = 30
    local trimmed = Logout(N, count - OVER, true)
    local saved = _G.SocialDiaryCharDB
    local after = Count(saved, "SocialDiaryCharDB")
    Check(after <= count - OVER, ("a held logout: the saved file is over its budget: %d > %d"):format(after, count - OVER))
    Eq(#Trims(), 1, "a held, trimmed logout is one record")
    local dropped = Trims()[1].dropped
    Check(type(dropped) == "number" and dropped >= 1 and dropped <= OVER, "a held logout thirty over dropped " .. tostring(dropped))
    RecordIs("a held logout", Trims()[1], { t = trimmed.now, dropped = dropped, constants = after })
    OldestGone("a held logout", saved.data, N, dropped)
    Eq(next((Lines(saved.data))), nil, "a held, trimmed logout packed a stranger")
    local expected = Normal(control.chr)
    expected.data = Without(expected.data, dropped)
    Same(expected, Normal(trimmed.chr), "a held logout: the character file differs by more than the strangers gone")
    Same(NoTrims(control.acc), NoTrims(trimmed.acc), "a held logout: the account file differs by more than the record")

    -- And the people left are the people they were.
    local fresh = Relog(trimmed.text)
    for i = 1, dropped do
        Eq(fresh.Characters.Get(Guid(i)), nil, "held, after a login: stranger " .. i .. " who was dropped is on record")
    end
    for i = dropped + 1, N do
        Same(trimmed.was[i].record, Copy(fresh.Characters.Get(Guid(i))), "held, after a login: stranger " .. i .. "'s record")
        Same(trimmed.was[i].rows, Copy(fresh.Sightings.For(Guid(i))), "held, after a login: stranger " .. i .. "'s rows")
    end
end

--------------------------------------------------------------------------
Section("a logout over with no strangers: the file as it was, and the next login speaks once")

do
    local control = Logout(0)
    local trimmed = Logout(0, 0)
    Same(control.chr, trimmed.chr, "over with no strangers: the logout dropped something from the character file")
    Same(NoTrims(control.acc), NoTrims(trimmed.acc), "over with no strangers: the logout dropped something from the account file")
    Eq(#Trims(), 1, "over with no strangers: one record")
    RecordIs("over with no strangers, at logout", Trims()[1],
        { t = trimmed.now, dropped = 0, constants = Count(trimmed.chr, "SocialDiaryCharDB"), over = true })

    -- What a login prints without the record, for the comparison.
    local _, saidPlain = Relog(control.text)

    -- The login after: one line more, and the record is told. Through the
    -- events, so this fails when the step is not among PLAYER_LOGIN's.
    local fresh, said = Relog(trimmed.text)
    Eq(#said, #saidPlain + 1, "the login after a logout that stayed over is not one chat line more")
    Eq(#Trims(), 1, "the login wrote a record")
    Eq(Trims()[1].told, true, "the login did not mark the record told")
    Eq(Trims()[1].over, true, "the login changed the record")
    Check(fresh.db.diary[DIARY] ~= nil, "the diary entry after the login")

    -- Logged out (under the default budget: no new record) and in again:
    -- told once, not twice.
    mock.fire("PLAYER_LOGOUT")
    Eq(#Trims(), 1, "a logout under the default budget wrote a record")
    Eq(Trims()[1].told, true, "told did not reach the save")
    local _, saidAgain = Relog(Saved())
    Eq(#saidAgain, #saidPlain, "the second login told the same record again")

    -- A character file that did not come back (the lost-file check speaks,
    -- once, tests/save_guard.lua). When this character's last logout ended
    -- over the budget, the file was refused for its size: one line, another
    -- than the lost file's (whose remedy puts the same file back), and no
    -- "nothing is lost yet" beside it, told before or not (review 2 Dec 2026).
    local function Lost(trims)
        return Relog(trimmed.text, function(env)
            env.SocialDiaryCharDB = nil
            env.SocialDiaryDB.trims = trims
        end)
    end
    local function Over(guid, told)
        return { t = trimmed.now, guid = guid, dropped = 0, constants = 300000, over = true, told = told }
    end
    local lostNs, lostOnly = Lost({})
    Eq(lostNs.dbLost, "character", "setting up: the lost character file")
    Eq(#lostOnly, 1, "setting up: a lost character file is one chat line")
    for _, told in ipairs({ false, true }) do
        local what = told and "a lost file whose record was told" or "a lost file whose record was not told"
        local ns2, said = Lost({ Over(ME, told or nil) })
        Eq(ns2.dbLost, "character", what .. ": the lost character file")
        Eq(#said, 1, what .. ": not one chat line")
        Check(said[1] ~= lostOnly[1], what .. ": the line tells the player to put the file back")
        Eq(#Trims(), 0, what .. ": the record of a file no longer in use was kept")
        local losses = _G.SocialDiaryDB.losses
        Eq(losses[#losses].constants, 300000, what .. ": the loss does not hold the count")
        -- And the login after says nothing about a diary grown large.
        mock.fire("PLAYER_LOGOUT")
        local _, again = Relog(Saved())
        Eq(#again, #saidPlain, what .. ": the login after spoke of it again")
    end
    -- Another character's record over the budget says nothing about this
    -- file: the lost file's own line, and that record is left as it is.
    local _, others = Lost({ Over(ALT) })
    Eq(#others, 1, "a lost file beside another character's record: not one chat line")
    Eq(others[1], lostOnly[1], "a lost file beside another character's record: not the lost file's line")
    Eq(#Trims(), 1, "a lost file took another character's record")
    Eq(Trims()[1].told, nil, "a lost file marked another character's record told")
    -- A last logout that was not over: the lost file's own line.
    local _, under = Lost({ { t = trimmed.now, guid = ME, dropped = 3, constants = 199000 } })
    Eq(#under, 1, "a lost file after a trim that was enough: not one chat line")
    Eq(under[1], lostOnly[1], "a lost file after a trim that was enough: not the lost file's line")
end

--------------------------------------------------------------------------
Section("a diary that stays over: one record, told once however often it logs out")

do
    local trimmed = Logout(0, 0)
    local _, saidPlain = Relog(Logout(0).text)
    local fresh, said = Relog(trimmed.text)
    Eq(#said, #saidPlain + 1, "setting up: the first login after staying over")
    for round = 1, 3 do
        local what = "over again, logout " .. round
        mock.now = mock.now + 60
        local default = fresh.CONSTANT_BUDGET
        fresh.CONSTANT_BUDGET = 0
        mock.fire("PLAYER_LOGOUT")
        fresh.CONSTANT_BUDGET = default
        Eq(#Trims(), 1, what .. ": the list grew")
        RecordIs(what, Trims()[1], { t = mock.now, dropped = 0, constants = Count(_G.SocialDiaryCharDB, "SocialDiaryCharDB"),
            over = true, told = true })
        fresh, said = Relog(Saved())
        Eq(#said, #saidPlain, what .. ": the login told it again")
    end

    -- Another character's record that is over is not replaced by this
    -- one's, and its `told` is not taken along.
    local alts = { t = mock.now - DAY, guid = ALT, dropped = 0, constants = 300000, over = true }
    _G.SocialDiaryDB.trims = { alts }
    fresh.CONSTANT_BUDGET = 0
    mock.fire("PLAYER_LOGOUT")
    Eq(#Trims(), 2, "another character's record was replaced")
    Check(Trims()[1] == alts, "another character's record moved")
    Eq(Trims()[2].told, nil, "a first record that is over came told")

    -- Once a trim is enough, the record is neither over nor told, and
    -- going over after that is told afresh.
    local ns = World(5)
    local count = Count(_G.SocialDiaryCharDB, "SocialDiaryCharDB")
    _G.SocialDiaryDB.trims = { { t = mock.now - DAY, guid = ME, dropped = 0, constants = 300000, over = true, told = true } }
    Eq((ns.Strangers.Budget(count - 1)), 1, "setting up: a trim that is enough after staying over")
    Eq(#Trims(), 1, "a trim that was enough did not take the over record's place")
    Eq(Trims()[1].over, nil, "a trim that was enough is marked over")
    Eq(Trims()[1].told, nil, "a trim that was enough kept the told of the logout before")
    -- Over again, further than strangers can help: nobody goes, the record says so.
    Eq((ns.Strangers.Budget(0)), 0, "over again: a budget of 0 forgot somebody")
    Eq(#Trims(), 2, "over after a trim that was enough: two records")
    local stop = Listen()
    ns.ReportTrim()
    Eq(#stop(), 1, "over again after a trim that was enough was not told")
end

--------------------------------------------------------------------------
Section("a stranger whose time is no number: the trim neither raises nor spares the rest")

do
    for _, bad in ipairs({ "1789680679", true, {}, 0 / 0 }) do
        local what = "lastSeen = " .. type(bad) .. (bad ~= bad and " (not a number)" or "")
        local ns = World(6, true)
        local victim
        for guid, record in pairs(_G.SocialDiaryCharDB.data.characters) do
            if type(record) == "table" and guid:find("^Player%-4620%-0D0000") then victim = guid; break end
        end
        Check(victim ~= nil, "setting up: a stranger saved as a table")
        rawget(ns.db.characters, victim).lastSeen = bad
        -- Every stranger has to go to reach it.
        local ok, dropped = pcall(ns.Strangers.Budget, CountWithout(_G.SocialDiaryCharDB, "SocialDiaryCharDB", 6))
        Check(ok, what .. ": the trim raised -- " .. tostring(dropped))
        Eq(dropped, 6, what .. ": the strangers dropped")
        local okLimit, why = pcall(ns.Strangers.Limit, 0)
        Check(okLimit, what .. ": Limit raised -- " .. tostring(why))
    end
end

--------------------------------------------------------------------------
Section("a shared diary: the account variable is the one counted")

do
    local ns, now = SharedWorld(N)
    local root, name = ns.SavedRoot()
    Check(root == _G.SocialDiaryDB, "a shared diary: SavedRoot is not SocialDiaryDB")
    Eq(name, "SocialDiaryDB", "a shared diary: SavedRoot's name")

    -- The character file is another file now: nothing in it counts. (A
    -- build that counts it as well sees this diary over its budget.)
    _G.SocialDiaryCharDB.pebbles = Ballast(300)
    local count = Count(_G.SocialDiaryDB, "SocialDiaryDB")
    Eq(ns.CountConstants(root, name), count, "a shared diary: CountConstants on the account file")

    local acc, chr = Copy(_G.SocialDiaryDB), Copy(_G.SocialDiaryCharDB)
    local dropped, constants = ns.Strangers.Budget(count)
    Eq(dropped, 0, "a shared diary at its budget: somebody was dropped (was the character file counted?)")
    Eq(constants, count, "a shared diary at its budget: the count returned")
    Eq(next(Trims()), nil, "a shared diary at its budget: a record was written")

    -- The most one more record can add to this file, counted and not
    -- guessed: a record with every field the design names, each value one
    -- the file does not hold yet, put where the next record would go.
    local function RecordCost()
        local with = Copy(_G.SocialDiaryDB)
        if type(with.trims) ~= "table" then with.trims = {} end
        local before = Count(with, "SocialDiaryDB")
        with.trims[#with.trims + 1] = { t = -0.0625, guid = "Player-0000-0D0FFFFF", dropped = -0.125,
            constants = -0.25, over = true, told = true }
        return Count(with, "SocialDiaryDB") - before
    end

    -- Three over, by the account file's count. The record lies inside the
    -- file it measures, and the rule is strict: the file WITH the record
    -- ends at or under the budget. So the overshoot to work off is the
    -- three plus whatever the record adds, at most `cost`.
    --   nobody: a build that counts the character file (far smaller
    --     without its pebbles) drops nobody and fails here.
    --   more than 3 + cost: a packed stranger frees two values or more
    --     while the strangers are the map (mid-session), so the rounds
    --     never need more. A build that drops far more than needed
    --     (everyone, say: forty) fails here.
    local OVER = 3
    local cost = RecordCost()
    Check(cost >= 1 and OVER + cost < N / 2, "setting up: a record's cost (" .. cost .. ") proves nothing against forty strangers")
    local budget = count - OVER
    dropped, constants = ns.Strangers.Budget(budget)
    Check(type(dropped) == "number" and dropped >= 1,
        "a shared diary three over dropped nobody: " .. tostring(dropped))
    Check(dropped <= OVER + cost, ("a shared diary three over (and a record of at most %d) dropped %s")
        :format(cost, tostring(dropped)))
    OldestGone("a shared diary", ns.db, N, dropped)
    Eq(#Trims(), 1, "a shared diary: one record")
    RecordIs("a shared diary", Trims()[1], { t = now, dropped = dropped, constants = constants, shared = true })
    -- Strict: the file as it would be written, record and all.
    local after = Count(_G.SocialDiaryDB, "SocialDiaryDB")
    Check(after <= budget, ("a shared diary: the saved file with its record is over its budget: %d > %d"):format(after, budget))
    -- The count stated is that file's: exact, or one above, never below.
    Check(constants == after or constants == after + 1,
        ("a shared diary: the count returned is %s, the file with its record holds %d"):format(tostring(constants), after))
    -- And it did not go further under than it had been over.
    Check(budget - after <= OVER + cost, ("a shared diary: trimmed %d under its budget, having been at most %d over")
        :format(budget - after, OVER + cost))

    Kept("a shared diary", ns.db)
    acc.shared = Without(acc.shared, dropped)
    Same(NoTrims(acc), NoTrims(_G.SocialDiaryDB), "a shared diary: something else in the account file changed")
    Same(chr, Copy(_G.SocialDiaryCharDB), "a shared diary: the character file changed")
    for _, guid in ipairs(PROTECTED) do
        Check(rawget(ns.db.characters, guid) ~= nil, "a shared diary: the trim took someone who is no stranger: " .. guid)
    end

    -- At logout, the same file paged: the strangers left are one page, a
    -- few constants. Under a budget below the file without them, nobody
    -- goes, the record (in the account file, the one counted) says over and
    -- shared, and the pages hold everyone left.
    local left = N - dropped
    local first = Trims()[1]
    local default = ns.CONSTANT_BUDGET
    -- The count without strangers, taken before the logout: the logout
    -- itself writes nothing else into the account file but the record.
    local without = CountWithout(_G.SocialDiaryDB, "SocialDiaryDB", N, "shared")
    ns.CONSTANT_BUDGET = without - 1
    mock.fire("PLAYER_LOGOUT")
    ns.CONSTANT_BUDGET = default
    Eq(#Trims(), 2, "a shared diary over at logout: no second record")
    local second
    for _, rec in ipairs(Trims()) do
        if rec ~= first then second = rec end
    end
    Check(second ~= nil, "a shared diary over at logout: the first record was replaced")
    after = Count(_G.SocialDiaryDB, "SocialDiaryDB")
    RecordIs("a shared diary at logout", second, { t = now, dropped = 0, constants = second.constants, shared = true,
        over = true })
    Check(second.constants == after or second.constants == after + 1,
        ("a shared diary at logout: the record states %s, the file holds %d"):format(tostring(second.constants), after))
    local paged = Lines(_G.SocialDiaryDB.shared)
    Eq(_G.SocialDiaryDB.shared.strangers, nil, "a shared diary at logout: the map is saved beside the pages")
    local n = 0
    for _ in pairs(paged) do n = n + 1 end
    Eq(n, left, "a shared diary at logout: the pages do not hold everyone left")
    OldestGone("a shared diary at logout", _G.SocialDiaryDB.shared, N, dropped)
end

--------------------------------------------------------------------------
Section("trims: the newest 10 kept, and an account file from before has an empty list")

do
    local ns = World(N)
    local start = mock.now
    for round = 1, 12 do
        mock.now = start + round * 60
        local count = Count(_G.SocialDiaryCharDB, "SocialDiaryCharDB")
        Eq((ns.Strangers.Budget(count - 1)), 1, "one over, round " .. round)
    end
    OldestGone("twelve trims", ns.db, N, 12)
    local trims = Trims()
    Eq(#trims, 10, "trims not capped at 10")
    local entries, oldest, newest = 0, math.huge, 0
    for _, rec in pairs(trims) do
        entries = entries + 1
        oldest, newest = math.min(oldest, rec.t), math.max(newest, rec.t)
        Eq(rec.dropped, 1, "a record's dropped, of the ten kept")
    end
    Eq(entries, 10, "trims holds something beside its ten records")
    Eq(oldest, start + 3 * 60, "not the two oldest records were dropped")
    Eq(newest, start + 12 * 60, "the newest record was not kept")

    -- An account file saved before there were trims: loaded, it has the
    -- empty list, and its schema number is the one it had (no migration).
    mock.fire("PLAYER_LOGOUT")
    local schema = _G.SocialDiaryDB.schema
    local text = Saved()
    local fresh = Relog(text, function(env) env.SocialDiaryDB.trims = nil end)
    Eq(type(_G.SocialDiaryDB.trims), "table", "an account file without trims did not get the empty list")
    Eq(next(_G.SocialDiaryDB.trims), nil, "an account file without trims got a record at login")
    Eq(_G.SocialDiaryDB.schema, schema, "the account schema moved")
    Eq(fresh.dbUnsaved, nil, "an account file without trims is not a healthy load")
    -- ... and one that has them keeps them through a load.
    Relog(text)
    Eq(#Trims(), 10, "the records did not come back from the save")
end

--------------------------------------------------------------------------
Section("a session that is not saved is left alone")

do
    -- The flag alone: whatever the reason, that session is never written.
    local ns = World(N)
    local acc, chr = Copy(_G.SocialDiaryDB), Copy(_G.SocialDiaryCharDB)
    ns.dbUnsaved = "newer"
    local dropped = ns.Strangers.Budget(0)
    ns.dbUnsaved = nil
    Eq(dropped, 0, "an unsaved session: Budget dropped somebody")
    Same(acc, Copy(_G.SocialDiaryDB), "an unsaved session: the account file changed (a record?)")
    Same(chr, Copy(_G.SocialDiaryCharDB), "an unsaved session: the character file changed")
    -- (and the same call once the flag is off does trim: the check above can
    -- fail. A budget of 0 forgets nobody now, the file being over without
    -- its strangers too, so the budget is the count without them.)
    Eq((ns.Strangers.Budget(CountWithout(_G.SocialDiaryCharDB, "SocialDiaryCharDB", N))), N,
        "setting up: the same diary, saved, is trimmed")

    -- A diary from a newer version (save guard G2), its strangers tables:
    -- read from a copy and never written. A whole login and logout under a
    -- budget of 0 leaves the saved diary as it was, writes no record, and
    -- the session still knows its strangers.
    mock.Reset()
    local later = T.Load()
    mock.SetUnit("player", F.SELF)
    local then_ = mock.now
    local function OldRecord(guid, first, surname, at)
        return { guid = guid, firstSeen = at, lastSeen = at, faction = "Alliance", level = 14, class = "ROGUE", classID = 4,
            race = "Gnome", raceID = 7, sex = 3, names = { { first = first, surname = surname, firstSeen = at, lastSeen = at } } }
    end
    local function OldRow(at)
        return { time = at, me = ME, level = 14, mapID = 1429, x = 0.3, y = 0.71, subZone = "Goldshire", src = "plate" }
    end
    local R1, R2 = "Player-4620-00F00001", "Player-4620-00F00002"
    local ahead = {
        schema = later._test.SchemaVersion + 1,
        characters = { [R1] = OldRecord(R1, "Rosa", "Kettle", then_ - 2 * DAY), [R2] = OldRecord(R2, "Sten", "Arrow", then_ - 3 * DAY) },
        sightings = { [R1] = { OldRow(then_ - 2 * DAY) }, [R2] = { OldRow(then_ - 3 * DAY) } },
        diary = {},
        interactions = {},
    }
    local aheadAsSaved = Copy(ahead)
    _G.SocialDiaryCharDB = { schema = 2, settings = {}, data = ahead }
    mock.fire("ADDON_LOADED", later.addonName)
    Eq(later.dbUnsaved, "newer", "setting up: a later diary was not read as a newer save")
    mock.fire("PLAYER_LOGIN")
    later.CONSTANT_BUDGET = 0
    Eq((later.Strangers.Budget()), 0, "a newer save: Budget dropped somebody")
    -- Read before the logout: once Close has run nothing unpacks (RV7).
    Check(later.Characters.Get(R1) ~= nil and later.Characters.Get(R2) ~= nil,
        "a newer save: the session's own copy was trimmed")
    mock.fire("PLAYER_LOGOUT")
    later.CONSTANT_BUDGET = 200000
    Same(aheadAsSaved, ahead, "a newer save was changed by a logout over the budget")
    local account = _G.SocialDiaryDB
    Check(type(account) ~= "table" or type(account.trims) ~= "table" or next(account.trims) == nil,
        "a newer save: a record was written")
end

--------------------------------------------------------------------------
Section("the count failing inside a logout: the stores are still left plain, and nobody is lost")

-- Strangers.Close has to finish whatever Budget does: stores left with
-- their metatables are not what the client should write, and a logout that
-- stops half-way has packed nobody. Budget is replaced by one that raises;
-- the build hands the error to the game's error handler. Twice: with a
-- handler that takes it (the mock has none of its own), and with one that
-- raises itself.
do
    local function Failing(what, handler, reported)
        local ns = World(N)
        local was = {}
        for i = 1, N do was[i] = { record = Copy(ns.Characters.Get(Guid(i))), rows = Copy(ns.Sightings.For(Guid(i))) } end
        local budget, previous = ns.Strangers.Budget, _G.geterrorhandler
        local calls = 0
        ns.Strangers.Budget = function()
            calls = calls + 1
            error("a count that breaks")
        end
        _G.geterrorhandler = handler
        local ok, why = pcall(mock.fire, "PLAYER_LOGOUT")
        _G.geterrorhandler = previous
        ns.Strangers.Budget = budget

        Check(calls >= 1, what .. ": the logout never called Strangers.Budget (the test proves nothing)")
        if reported then
            Check(ok, what .. ": the error escaped the logout -- " .. tostring(why))
            Check(#reported >= 1, what .. ": the error did not reach the error handler")
        end
        local diary = _G.SocialDiaryCharDB.data
        Eq(getmetatable(diary.characters), nil, what .. ": the records were not left a plain table")
        Eq(getmetatable(diary.sightings), nil, what .. ": the sightings were not left a plain table")
        Saved()     -- every saved table, plain
        -- Pages are written before the budget (paged strangers R7).
        Eq(diary.strangers, nil, what .. ": the map is saved beside the pages")
        local lines = Lines(diary)
        for i = 1, N do
            Eq(type(lines[Guid(i)]), "string", what .. ": stranger " .. i .. " has no line")
            Eq(rawget(diary.characters, Guid(i)), nil, what .. ": stranger " .. i .. " was not packed")
        end
        for _, guid in ipairs(PROTECTED) do
            Check(rawget(diary.characters, guid) ~= nil, what .. ": someone who is no stranger is gone: " .. guid)
        end
        Kept(what, diary)
        Eq(next(Trims()), nil, what .. ": a record was written")

        -- The lines are whole: the next session reads the same people.
        local fresh = Relog(Saved())
        for i = 1, N do
            Same(was[i].record, Copy(fresh.Characters.Get(Guid(i))), what .. ", after a login: stranger " .. i .. "'s record")
            Same(was[i].rows, Copy(fresh.Sightings.For(Guid(i))), what .. ", after a login: stranger " .. i .. "'s rows")
        end
    end

    local reported = {}
    Failing("the count raised", function() return function(err) reported[#reported + 1] = tostring(err) end end, reported)
    -- (whether this one's error leaves the logout is not the point: the
    -- stores are plain either way)
    Failing("the count raised and so did the error handler", function() return function() error("a handler that breaks") end end)
end

--------------------------------------------------------------------------
Section("a line whose head cannot be read is left alone, and the others are trimmed")

do
    local ns, now = World(N)
    -- Two that are no lines: text that never was one (tests/strangers.lua),
    -- and a real line with its head cut off, up to the first mark.
    local BAD, HEADLESS = Guid(801), Guid(802)
    local whole = ns.db.strangers[Guid(1)]
    local mark = whole:find(";", 1, true)
    Check(mark ~= nil, "setting up: a line has no mark to cut at")
    local headless = whole:sub(mark)
    ns.db.strangers[BAD] = "not a line at all"
    ns.db.strangers[HEADLESS] = headless
    Eq(ns.Characters.Get(BAD), nil, "setting up: text that is no line made a record")
    Eq(ns.Characters.Get(HEADLESS), nil, "setting up: a line without its head made a record")

    local function Left(what)
        Eq(ns.db.strangers[BAD], "not a line at all", what .. ": text that is no line was dropped or changed")
        Eq(ns.db.strangers[HEADLESS], headless, what .. ": a line without its head was dropped or changed")
    end

    -- One over: the stranger seen longest ago goes, as if the two were not there.
    local count = Count(_G.SocialDiaryCharDB, "SocialDiaryCharDB")
    local ok, dropped, constants = pcall(ns.Strangers.Budget, count - 1)
    Check(ok, "a line that cannot be read stopped the trim -- " .. tostring(dropped))
    Eq(dropped, 1, "one over, beside two lines that cannot be read")
    OldestGone("one over, beside two lines that cannot be read", ns.db, N, 1)
    Left("one over")
    Eq(constants, Count(_G.SocialDiaryCharDB, "SocialDiaryCharDB"), "the count returned, beside two lines that cannot be read")

    -- The count without every stranger that can be read (the two that
    -- cannot are no strangers to forget, and stay in it): they all go, the
    -- two stay, and so does everyone who is no stranger.
    local acc, chr = Copy(_G.SocialDiaryDB), Copy(_G.SocialDiaryCharDB)
    ok, dropped, constants = pcall(ns.Strangers.Budget, CountWithout(_G.SocialDiaryCharDB, "SocialDiaryCharDB", N))
    Check(ok, "a line that cannot be read stopped the trim under a budget of 0 -- " .. tostring(dropped))
    Eq(dropped, N - 1, "a budget of 0, beside two lines that cannot be read")
    OldestGone("a budget of 0, beside two lines that cannot be read", ns.db, N, N)
    Left("a budget of 0")
    chr.data = Without(chr.data, N)
    Same(chr, Copy(_G.SocialDiaryCharDB), "a budget of 0, beside two lines that cannot be read: something else changed")
    local newest = Trims()[#Trims()]
    Eq(#Trims(), 2, "two trims, two records")
    for _, rec in ipairs(Trims()) do
        if rec.dropped == N - 1 then newest = rec end
    end
    RecordIs("a budget of 0, beside two lines that cannot be read", newest,
        { t = now, dropped = N - 1, constants = constants })

    -- And through a logout, which packs first: still there, still plain.
    local default = ns.CONSTANT_BUDGET
    ns.CONSTANT_BUDGET = 0
    ok = pcall(mock.fire, "PLAYER_LOGOUT")
    ns.CONSTANT_BUDGET = default
    Check(ok, "a line that cannot be read stopped the logout")
    local kept = Lines(_G.SocialDiaryCharDB.data)
    Eq(kept[BAD], "not a line at all", "a logout dropped text that is no line")
    Eq(kept[HEADLESS], headless, "a logout dropped a line without its head")
    Eq(getmetatable(_G.SocialDiaryCharDB.data.characters), nil, "beside lines that cannot be read, the records were not left plain")
end

--------------------------------------------------------------------------
Section("ReportTrim on a damaged list: no error, no line")

do
    local ns = World(0)
    local function Damaged(what, trims)
        _G.SocialDiaryDB.trims = trims
        local stop = Listen()
        local ok, why = pcall(ns.ReportTrim)
        local said = stop()
        Check(ok, "ReportTrim, " .. what .. ": raised -- " .. tostring(why))
        Eq(#said, 0, "ReportTrim, " .. what .. ": spoke")
    end
    Damaged("entries that are no tables", { "a pressed thistle", 7, true, false })
    Damaged("a string for an entry", { "over" })
    Damaged("a number for an entry", { 262144 })
    Damaged("an entry under a key that is no position", { newest = "over" })
    Damaged("a string for the list", "a pressed thistle")
    Damaged("a number for the list", 262144)
    Damaged("true for the list", true)
    Damaged("false for the list", false)
    Damaged("no list", nil)
    -- (the step is sound again once the list is: the checks above can fail)
    _G.SocialDiaryDB.trims = { { t = mock.now, guid = ME, dropped = 0, constants = 300000, over = true } }
    local stop = Listen()
    ns.ReportTrim()
    Eq(#stop(), 1, "setting up: a sound record after the damaged ones is not told")
    _G.SocialDiaryDB.trims = {}
end
