-- Paged strangers (.claude/features/paged-strangers.md, R1-R10): the packed
-- strangers are saved as a few long strings, `strangerPages`, records
-- `guid .. "\t" .. line` joined by "\n", instead of the `strangers` map, so a
-- thousand strangers cost the save file one constant, not two thousand. In
-- memory nothing changes: `db.strangers[guid] = line` while playing.
--
-- Written from the design, not from the code. Everything is checked through
-- the logout (PLAYER_LOGOUT -> Strangers.Close), the saved tables as the
-- client writes and reads them back, and the readers' answers; the one
-- thing nothing saved can show, the background rebuild (R6), leans on a
-- test hook named under "Assumptions" below.
--
-- Names confirmed by the build's engineer (7 Dec 2026):
--   A1 ns.Strangers.PAGE is the page target (R6), 1000.
--   A2 STEPS.diary[10] leaves `strangerPages` and sets `strangers = nil`
--      when every entry could be paged; an entry that cannot (not a string,
--      a key that is no GUID, a line with a separator FromLine/ToLine
--      cannot re-write) stays behind in the map. Every map here pages.
--   A3 ns._test.StrangerPages() returns { pages = { [id] = string|false },
--      dirty = { [id] = true } }: the pages kept this session (false: gone)
--      and which are dirty (R5, R6). Only section 5 needs it.
--   A4 A line put straight into db.strangers for a GUID in no page is
--      saved at the next logout like one Pack wrote (the tests seed
--      thousands that way: tests/strangers.lua does the same by hand).
--   A5 An empty diary saves `strangerPages = nil`, never {}.
--   A rebuilt page under ns.Strangers.SMALL (250) is dropped and its people
--   go onto fresh pages at logout: no check here leans on which page.
--
-- Every name and GUID here is invented.

local T = ...
local mock, F = T.mock, T.F
local Section, Check, Eq = T.Section, T.Check, T.Eq
local DAY = T.DAY

local ME = F.SELF.guid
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

local function Size(t)
    local n = 0
    for _ in pairs(t) do n = n + 1 end
    return n
end

-- The saved tables as the client writes them and reads them back
-- (tests/strangers.lua). Logged out, every one is a plain table.
local function Write(v, out)
    if type(v) == "table" then
        Check(getmetatable(v) == nil, "a saved table is not a plain one")
        out[#out + 1] = "{\n"
        for key, value in pairs(v) do
            out[#out + 1] = type(key) == "string" and ("[%q] = "):format(key) or ("[%s] = "):format(tostring(key))
            Write(value, out)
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
    Write(_G.SocialDiaryDB, out)
    out[#out + 1] = "\nSocialDiaryCharDB = "
    Write(_G.SocialDiaryCharDB, out)
    return table.concat(out)
end

-- A fresh client with that text (or those tables) for its saved
-- variables. `loadedOnly`: ADDON_LOADED, no PLAYER_LOGIN yet.
local function Relog(saved, loadedOnly)
    local now = mock.now
    mock.Reset()
    mock.now = now
    local fresh = T.Load()
    mock.SetUnit("player", F.SELF)
    if type(saved) == "string" then
        local env = {}
        setfenv(assert(loadstring(saved)), env)()
        _G.SocialDiaryDB, _G.SocialDiaryCharDB = env.SocialDiaryDB, env.SocialDiaryCharDB
    else
        _G.SocialDiaryDB, _G.SocialDiaryCharDB = saved.account, saved.character
    end
    mock.fire("ADDON_LOADED", fresh.addonName)
    if fresh.db then fresh.db.settings.introSeen = true end
    if not loadedOnly then mock.fire("PLAYER_LOGIN") end
    return fresh
end

-- The diary as saved, wherever it lives.
local function SavedDiary(shared)
    if shared then return _G.SocialDiaryDB.shared end
    return _G.SocialDiaryCharDB.data
end

-- A page's records, split as R2 says: [guid] = line, in page order too.
-- Every record has to be one: a GUID, one tab, a line with neither
-- separator in it.
local function Split(page, what)
    local records, order = {}, {}
    for record in (page .. "\n"):gmatch("(.-)\n") do
        local tab = record:find("\t", 1, true)
        Check(tab ~= nil, what .. ": a record without its tab: " .. record:sub(1, 60))
        if tab then
            local guid, line = record:sub(1, tab - 1), record:sub(tab + 1)
            Check(guid:find("^Player%-") ~= nil, what .. ": a record's key is no GUID: " .. guid:sub(1, 40))
            Check(not line:find("\t", 1, true), what .. ": a second tab in " .. guid .. "'s record")
            Check(line ~= "", what .. ": an empty line for " .. guid)
            records[guid] = line
            order[#order + 1] = guid
        end
    end
    return records, order
end

-- Everyone in a saved diary's pages: [guid] = line, how many, and each
-- page's members. Nobody may be in two pages.
local function Paged(diary, what)
    what = what or "the saved pages"
    local all, n, members = {}, 0, {}
    local pages = diary.strangerPages
    if pages == nil then return all, 0, members end
    Check(type(pages) == "table", what .. ": strangerPages is not a table")
    if type(pages) ~= "table" then return all, 0, members end
    Eq(#pages, Size(pages), what .. ": strangerPages is not a list")
    for i, page in ipairs(pages) do
        Eq(type(page), "string", what .. ": page " .. i .. " is not a string")
        if type(page) == "string" then
            local records, order = Split(page, what .. ", page " .. i)
            members[i] = order
            for guid, line in pairs(records) do
                Check(all[guid] == nil, what .. ": " .. guid .. " is in two pages")
                all[guid] = line
                n = n + 1
            end
        end
    end
    return all, n, members
end

-- R2 after a logout: pages, and no map beside them.
local function LoggedOut(what, shared)
    local diary = SavedDiary(shared)
    Check(type(diary) == "table", what .. ": no diary saved")
    Eq(diary.strangers, nil, what .. ": the `strangers` map is saved beside the pages (R2)")
    return diary
end

local function Guid(i) return ("Player-4620-0E%06X"):format(i) end

-- A stranger's record and rows as a sighting leaves them: name "Vera
-- Holt<i>", seen once at `at` (or never, `rowless`).
local function Stranger(i, at, more, rowless)
    local guid = Guid(i)
    local record = { guid = guid, firstSeen = at, lastSeen = at, faction = "Horde", level = 20, class = "MAGE",
        classID = 8, race = "Troll", raceID = 8, sex = 2,
        names = { { first = "Vera", surname = "Holt" .. i, firstSeen = at, lastSeen = at } } }
    for key, value in pairs(more or {}) do record[key] = value end
    local rows = not rowless and { { time = at, me = ME, level = 20, mapID = 1412, x = 0.421, y = 0.616,
        subZone = "Bloodhoof Village", src = "plate" } } or nil
    return guid, record, rows
end

-- Strangers from..to packed into ns.db.strangers as lines (A4), stranger i
-- seen (to - i + 1) minutes ago: the higher the number, the later seen.
-- Returns [guid] = line.
local function Seed(ns, from, to, lines)
    lines = lines or {}
    local ToLine = ns._test.StrangerToLine
    local now = mock.now
    for i = from, to do
        local guid, record, rows = Stranger(i, now - (to - i + 1) * 60)
        local line = ToLine(guid, record, rows, ns.db.strangerMe)
        Check(type(line) == "string", "setting up: stranger " .. i .. " has no line")
        ns.db.strangers[guid] = line
        lines[guid] = line
    end
    return lines
end

-- A character with a diary of their own, nobody limited away (Characters.
-- Prune runs Strangers.Limit at every login, default 4,000).
local function World()
    mock.Reset()
    local ns = T.Boot()
    ns.db.settings.strangerLimit = 100000
    return ns
end

local PAGE = 1000
do
    local probe = T.Load()
    if type(probe.Strangers.PAGE) == "number" then PAGE = probe.Strangers.PAGE end
end

--------------------------------------------------------------------------
Section("1. a round trip: packed, logged out as pages, read back the same")

local roundText, roundLines
do
    local ns = World()
    local now = mock.now
    -- Some strangers met through the capture, as a player meets them, and
    -- one in the diary who stays a table.
    local met = {}
    for i = 1, 6 do
        local guid = Guid(100 + i)
        ns.Characters.Observe(guid, { first = "Pell", surname = "Ashby" .. i, class = "DRUID", classID = 11,
            race = "Tauren", raceID = 6, faction = "Horde", sex = 3, level = 30 + i, guild = "Quiet Few",
            time = now - i * 3600 })
        ns.Sightings.Record(guid, { source = "plate", level = 30 + i }, MULGORE, now - i * 3600)
        met[guid] = true
    end
    local FRIEND = Guid(199)
    ns.Characters.Observe(FRIEND, { first = "Odo", surname = "Marsh", time = now - DAY })
    ns.Sightings.Record(FRIEND, { source = "plate" }, MULGORE, now - DAY)
    ns.Diary.Add(FRIEND, { quiet = true })

    local was = {}
    for guid in pairs(met) do
        was[guid] = { record = Copy(ns.db.characters[guid]), rows = Copy(ns.db.sightings[guid]) }
    end
    ns.Strangers.Pack()
    for guid in pairs(met) do Eq(type(ns.db.strangers[guid]), "string", "setting up: not packed: " .. guid) end
    roundLines = Seed(ns, 1, 40, Copy(ns.db.strangers))
    local map = Copy(ns.db.strangers)

    mock.fire("PLAYER_LOGOUT")
    local diary = LoggedOut("a logout")
    Eq(type(diary.strangerPages), "table", "a logout saved no strangerPages")
    local paged, n = Paged(diary, "a logout")
    Eq(n, Size(map), "the pages do not hold every packed stranger")
    Same(map, paged, "the pages against the map before the logout")
    Eq(paged[FRIEND], nil, "a diary entry went into a page")
    Check(rawget(diary.characters, FRIEND) ~= nil, "the diary entry is not saved as a table")
    Eq(diary.strangerMe[1], ME, "strangerMe changed (R2 keeps it)")
    for guid in pairs(map) do
        Eq(rawget(diary.characters, guid), nil, "a paged stranger's record is saved twice: " .. guid)
    end

    -- R4: split as the diary loads, before the login.
    roundText = Saved()
    ns = Relog(roundText, true)
    Eq(type(ns.db.strangers), "table", "the loaded diary has no strangers map")
    Same(map, Copy(ns.db.strangers), "the map after ADDON_LOADED")
    mock.fire("PLAYER_LOGIN")
    Same(map, Copy(ns.db.strangers), "the map after the login")

    -- Each unpacks by GUID to the record and rows it was.
    for guid, w in pairs(was) do
        Same(w.record, ns.Characters.Get(guid), "the record after paging: " .. guid)
        Same(w.rows, ns.Sightings.For(guid), "the rows after paging: " .. guid)
    end
    local FromLine = ns._test.StrangerFromLine
    for i = 1, 40 do
        local guid = Guid(i)
        local record, rows = FromLine(guid, roundLines[guid], { ME })
        Same(record, ns.Characters.Get(guid), "a seeded stranger's record after paging: " .. i)
        Same(rows, ns.Sightings.For(guid), "a seeded stranger's rows after paging: " .. i)
    end
    Eq(ns.Characters.FullName(Guid(7)), "Vera Holt7", "a paged stranger's name")

    -- Round and round: nothing moves.
    mock.fire("PLAYER_LOGOUT")
    ns = Relog(Saved())
    mock.fire("PLAYER_LOGOUT")
    LoggedOut("a third logout")
    local again = Paged(SavedDiary(), "a third logout")
    Same(map, again, "the pages after three logouts")
end

--------------------------------------------------------------------------
Section("2. 5,000 packed strangers cost about a constant a page")

do
    local ns = World()
    Seed(ns, 1, 5000)
    mock.fire("PLAYER_LOGOUT")
    local diary = LoggedOut("5,000")
    local paged, n = Paged(diary, "5,000")
    Eq(n, 5000, "5,000 strangers did not all reach the pages")
    local pages = #diary.strangerPages
    Check(pages >= 1 and pages <= 50, "5,000 strangers in " .. pages .. " pages (the design's target is 1,000 a page)")

    local root, name = _G.SocialDiaryCharDB, "SocialDiaryCharDB"
    local with = ns.CountConstants(root, name)
    local kept = diary.strangerPages
    diary.strangerPages = nil
    local without = ns.CountConstants(root, name)
    diary.strangerPages = kept
    local cost = with - without
    -- A page a string, its place in the list a number, and the key: as the
    -- map they were 10,000 (a GUID and a line each).
    Check(cost <= 2 * pages + 1, ("5,000 strangers cost %d constants in %d pages"):format(cost, pages))
    Check(cost < 200, "5,000 strangers cost " .. cost .. " constants, nowhere near the 10,000 of the map")

    -- And they come back, all of them.
    ns = Relog(Saved())
    local count = 0
    for _, line in pairs(ns.db.strangers) do if type(line) == "string" then count = count + 1 end end
    Eq(count, 5000, "5,000 paged strangers after a login")
    Eq(ns.db.strangers[Guid(4321)], paged[Guid(4321)], "one of the 5,000 after a login")
end

--------------------------------------------------------------------------
Section("3. a diary saved as a map (schema 9) is taken over whole")

do
    local ns = T.Load()
    local ToLine, FromLine = ns._test.StrangerToLine, ns._test.StrangerFromLine
    local current = ns._test.SchemaVersion
    Check(current >= 10, "the diary schema is " .. tostring(current) .. ", not 10 or later (R8)")
    Eq(type(ns._test.DiarySteps[10]), "function", "no STEPS.diary[10] (R8)")

    local now = mock.now
    -- Seen within two days whatever the number: a row past the roll-up's
    -- 30 days is folded at login and the record pruned with it (lead's run,
    -- 7 Dec 2026: 901 hours put stranger 901 there).
    local function LineOf(i, surname)
        local at = now - (i % 48 + 1) * 3600
        local guid, record, rows = Stranger(i, at, surname and {
            names = { { first = "Vera", surname = surname, firstSeen = at, lastSeen = at } },
        } or nil)
        return guid, ToLine(guid, record, rows, { ME })
    end
    local map = {}
    for i = 1, 30 do
        local guid, line = LineOf(i)
        map[guid] = line
    end
    local function OldDiary()
        return { schema = 9, characters = {}, sightings = {}, strangers = Copy(map), strangerMe = { ME } }
    end

    -- The step alone, on a table of that shape.
    local shape = OldDiary()
    ns._test.Migrate(shape, current, ns._test.DiarySteps)
    Eq(shape.schema, current, "the steps did not bring the diary to the schema")
    Eq(shape.strangers, nil, "STEPS.diary[10] left the map (A2)")
    local paged, n = Paged(shape, "the step")
    Eq(n, 30, "the step lost strangers")
    Same(map, paged, "the step's pages against the map")
    Same({ ME }, shape.strangerMe, "the step changed strangerMe")

    -- Twice: nothing changes.
    local once = Copy(shape)
    ns._test.DiarySteps[10](shape)
    Same(once, shape, "STEPS.diary[10] run twice changed the diary")
    local empty = { schema = 9 }
    local okay, why = pcall(ns._test.Migrate, empty, current, ns._test.DiarySteps)
    Check(okay, "a diary with no strangers stopped the step -- " .. tostring(why))
    Eq(empty.schema, current, "a diary with no strangers did not reach the schema")
    local nobody = Paged(empty, "an empty diary's step")
    Eq(next(nobody), nil, "an empty diary's step made somebody up")
    Eq(empty.strangerPages, nil, "an empty diary's step wrote strangerPages (A5: nil)")

    -- Both shapes in one table at the step: merged, the map's line wins.
    local A, B, C = Guid(901), Guid(902), Guid(903)
    local _, pageA = LineOf(901, "Pagewise")
    local _, mapA = LineOf(901, "Mapwise")
    local _, lineB = LineOf(902)
    local _, lineC = LineOf(903)
    local both = { schema = 9, strangerMe = { ME }, strangers = { [A] = mapA, [C] = lineC },
        strangerPages = { A .. "\t" .. pageA .. "\n" .. B .. "\t" .. lineB } }
    ns._test.DiarySteps[10](both)
    local merged = Paged(both, "both shapes at the step")
    Same({ [A] = mapA, [B] = lineB, [C] = lineC }, merged, "both shapes at the step: merged, the map's line first")

    -- The whole load, from the file as an older build saved it.
    local asSaved = OldDiary()
    ns = Relog({ character = { schema = 3, settings = { strangerLimit = 100000 }, data = asSaved } })
    local diary = _G.SocialDiaryCharDB.data
    Eq(diary.schema, current, "the loaded diary is not at the schema")
    Eq(asSaved.schema, 9, "the steps ran on the table as saved, not on a copy (save guard G3)")
    Same(map, Copy(ns.db.strangers), "the map in play after the migration")
    for i = 1, 30 do
        local guid = Guid(i)
        local record, rows = FromLine(guid, map[guid], { ME })
        Same(record, ns.Characters.Get(guid), "a migrated stranger's record: " .. i)
        Same(rows, ns.Sightings.For(guid), "a migrated stranger's rows: " .. i)
    end
    mock.fire("PLAYER_LOGOUT")
    LoggedOut("the migrated diary's logout")
    local afterLogout = Paged(SavedDiary(), "the migrated diary's logout")
    for i = 1, 30 do
        Eq(afterLogout[Guid(i)], map[Guid(i)], "a migrated stranger lost at the logout: " .. i)
    end

    -- Both shapes in a diary of this schema as it loads (R4): merged, the
    -- map's line wins, nobody twice.
    ns = Relog({ character = { schema = 3, settings = {}, data = { schema = current, strangerMe = { ME },
        strangers = { [A] = mapA, [C] = lineC },
        strangerPages = { A .. "\t" .. pageA .. "\n" .. B .. "\t" .. lineB } } } }, true)
    Eq(ns.db.strangers[A], mapA, "both shapes as the diary loads: the map's line did not win")
    Eq(ns.db.strangers[B], lineB, "both shapes as the diary loads: the page's stranger is lost")
    Eq(ns.db.strangers[C], lineC, "both shapes as the diary loads: the map's stranger is lost")
    mock.fire("PLAYER_LOGIN")
    Eq(ns.Characters.FullName(A), "Vera Mapwise", "both shapes: the stranger reads as the map's line")
    mock.fire("PLAYER_LOGOUT")
    local final = Paged(LoggedOut("both shapes' logout"), "both shapes' logout")
    Same({ [A] = mapA, [B] = lineB, [C] = lineC }, final, "both shapes' logout: one each, the map's line")
end

--------------------------------------------------------------------------
Section("4. only the pages a session touched are rebuilt")

-- A diary of several pages, saved and loaded: the start of each check.
local manyText, many
do
    local ns = World()
    many = Seed(ns, 1, 3 * PAGE)
    -- Three nobody saw (no rows), five days ago: inside the buffer, so the
    -- login's prune keeps them; Strangers.Prune(a day ago) takes them.
    local ToLine = ns._test.StrangerToLine
    for i = 9001, 9003 do
        local guid, record = Stranger(i, mock.now - 5 * DAY, nil, true)
        local line = ToLine(guid, record, nil, ns.db.strangerMe)
        Check(type(line) == "string", "setting up: a stranger without rows has no line")
        ns.db.strangers[guid], many[guid] = line, line
    end
    mock.fire("PLAYER_LOGOUT")
    manyText = Saved()
end

local function Pages(diary)
    local out = {}
    for i, page in ipairs(diary.strangerPages or {}) do out[i] = page end
    return out
end

-- The pages as the file holds them, read off the text itself: once loaded
-- they are split into the map and leave the diary in play (R1, R4), so the
-- live diary has none to show (lead's run, 7 Dec 2026).
local function TextPages(text)
    local env = {}
    setfenv(assert(loadstring(text)), env)()
    return Pages(env.SocialDiaryCharDB.data)
end

local function Loaded()
    local old = TextPages(manyText)
    local ns = Relog(manyText)
    return ns, old
end

do
    -- What the first logout wrote.
    local ns, old = Loaded()
    Check(#old >= 2, ("%d strangers in %d page(s): no untouched page to check (PAGE %d)"):format(3 * PAGE + 3, #old, PAGE))
    local oldSet = {}
    for _, page in ipairs(old) do oldSet[page] = true end

    -- A session that changes nothing writes the same pages back.
    mock.fire("PLAYER_LOGOUT")
    local same = Pages(LoggedOut("a session that touched nobody"))
    Eq(#same, #old, "a session that touched nobody changed the number of pages")
    for _, page in ipairs(same) do
        Check(oldSet[page], "a session that touched nobody rewrote a page")
    end

    -- Three strangers from the first page asked for (unpacked), and one
    -- of them traded with, so they stay a table.
    ns = Relog(manyText)
    local first = Split(old[1], "page 1")
    local picked = {}
    for guid in pairs(first) do
        picked[#picked + 1] = guid
        if #picked == 3 then break end
    end
    table.sort(picked)
    for _, guid in ipairs(picked) do Check(ns.Characters.Get(guid) ~= nil, "setting up: not unpacked: " .. guid) end
    local DEALT = picked[3]
    ns.Interactions.Add(DEALT, "trade", { time = mock.now })
    mock.fire("PLAYER_LOGOUT")
    local diary = LoggedOut("three from page 1 unpacked")
    local new = Pages(diary)
    local kept, rebuilt = 0, {}
    local newSet = {}
    for _, page in ipairs(new) do
        newSet[page] = true
        if oldSet[page] then
            kept = kept + 1
        else
            for guid, line in pairs(Split(page, "a rebuilt page")) do rebuilt[guid] = line end
        end
    end
    for i = 2, #old do
        Check(newSet[old[i]], "page " .. i .. ", which nobody touched, was rewritten")
    end
    Check(not newSet[old[1]], "page 1 lost a member and was written as it was")
    Eq(kept, #old - 1, "the untouched pages kept")
    -- The pages that are new hold page 1 again, but for the one now a table.
    local want = Copy(first)
    want[DEALT] = nil
    Same(want, rebuilt, "the new pages are not page 1 without the one traded with")
    Eq(Paged(diary)[DEALT], nil, "someone traded with is still paged")
    Check(rawget(diary.characters, DEALT) ~= nil, "someone traded with is not saved as a table")
end

-- Forget, Limit, Prune and Delete everything: the pages match the map at
-- the next logout, whichever page each one was in.
local function MatchesMap(what, ns, gone)
    ns.Strangers.Pack()
    local map = {}
    for guid, line in pairs(ns.db.strangers) do
        if type(line) == "string" then map[guid] = line end
    end
    mock.fire("PLAYER_LOGOUT")
    local paged = Paged(LoggedOut(what), what)
    Same(map, paged, what .. ": the pages against the map at the logout")
    for _, guid in ipairs(gone or {}) do
        Eq(paged[guid], nil, what .. ": " .. guid .. " is back in a page")
    end
    -- And once more round: the gone stay gone.
    local fresh = Relog(Saved())
    for _, guid in ipairs(gone or {}) do
        Eq(fresh.db.strangers[guid], nil, what .. ": " .. guid .. " came back at the next login")
        Eq(fresh.Characters.Get(guid), nil, what .. ": " .. guid .. "'s record came back at the next login")
    end
    return paged
end

do
    local ns = Loaded()
    local LAST = Guid(3 * PAGE)
    Check(ns.Characters.Forget(Guid(PAGE + 5)), "setting up: forgetting a paged stranger found nobody")
    ns.Characters.Forget(LAST)
    MatchesMap("forget", ns, { Guid(PAGE + 5), LAST })
end

do
    local ns = Loaded()
    local strangers = 3 * PAGE + 3
    -- The three without rows were seen five days ago, before anyone else.
    local went = ns.Strangers.Limit(strangers - 5)
    Eq(went, 5, "Limit did not take five")
    MatchesMap("limit", ns, { Guid(9001), Guid(9002), Guid(9003), Guid(1), Guid(2) })
end

do
    local ns = Loaded()
    local went = ns.Strangers.Prune(mock.now - DAY)
    Eq(went, 3, "Prune did not take the three nobody saw")
    MatchesMap("prune", ns, { Guid(9001), Guid(9002), Guid(9003) })
end

do
    local ns = Loaded()
    ns.WipeData()
    local paged = MatchesMap("delete everything", ns, { Guid(1), Guid(PAGE + 1), Guid(9001) })
    Eq(next(paged), nil, "delete everything left a page with somebody in it")
end

-- Unpacked, then packed again in the same session (the login's Pack, or
-- /sd sightings pack): the pages still match the map.
do
    local ns = Loaded()
    for i = 1, 3 * PAGE, PAGE / 2 do ns.Characters.Get(Guid(i)) end
    ns.Strangers.Pack()
    MatchesMap("unpacked and packed again", ns)
end

-- Forget every sighting (Sightings.Forget(nil): the packed lines lose
-- their rows in place, Strangers.DropRows). Every page changed, none was
-- unpacked: the pages are rebuilt only because a line written in place
-- marks its page dirty (Put). Old pages written back would bring the rows
-- back at the next login.
do
    local ns, old = Loaded()
    Check(#old >= 2, "setting up: fewer than two pages")
    Check(#ns.Sightings.For(Guid(PAGE + 7)) == 1, "setting up: a paged stranger has no row")
    ns.Sightings.Forget(nil)
    mock.fire("PLAYER_LOGOUT")
    local paged, n = Paged(LoggedOut("every sighting forgotten"), "every sighting forgotten")
    Eq(n, 3 * PAGE + 3, "forgetting the sightings forgot strangers")
    for guid, line in pairs(paged) do
        local a = line:find(";", 1, true)
        local b = a and line:find(";", a + 1, true)
        Check(b ~= nil and b == #line, "a paged line kept its rows after every sighting was forgotten: " .. guid)
    end
    local fresh = Relog(Saved())
    for _, i in ipairs({ 1, 2, PAGE, PAGE + 7, 2 * PAGE + 1, 3 * PAGE }) do
        Eq(#fresh.Sightings.For(Guid(i)), 0, "after every sighting was forgotten, stranger " .. i .. " has rows again")
        Eq(fresh.Characters.FullName(Guid(i)), "Vera Holt" .. i, "forgetting the sightings forgot stranger " .. i)
    end
end

--------------------------------------------------------------------------
Section("5. the background rebuild: over timers, never in combat, a page a slice")

do
    local ns, old = Loaded()
    local Hook = ns._test.StrangerPages
    Check(type(Hook) == "function", "no ns._test.StrangerPages to watch the rebuild (A3)")
    if type(Hook) == "function" and #old >= 2 then
        local function Dirty()
            local state = Hook()
            return type(state) == "table" and type(state.dirty) == "table" and Size(state.dirty) or -1
        end
        Eq(Dirty(), 0, "a fresh login has dirty pages")

        -- One from each of the first two pages asked for.
        local a = next((Split(old[1], "page 1")))
        local b = next((Split(old[2], "page 2")))
        ns.Characters.Get(a)
        ns.Characters.Get(b)
        Eq(Dirty(), 2, "two pages each lost a member and are not both dirty")

        -- In combat: the timers run, nothing is rebuilt.
        mock.inCombat = true
        mock.fire("PLAYER_REGEN_DISABLED")
        for _ = 1, 20 do mock.RunTimers() end
        Eq(Dirty(), 2, "a page was rebuilt in combat")

        -- Out of it: one timer at a time, never two pages in one.
        mock.inCombat = false
        mock.fire("PLAYER_REGEN_ENABLED")
        local steps, worst, before = 0, 0, Dirty()
        while Dirty() > 0 and steps < 200 do
            if #mock.timers == 0 then break end
            local t = table.remove(mock.timers, 1)
            t.fn()
            steps = steps + 1
            local now = Dirty()
            if before - now > worst then worst = before - now end
            before = now
        end
        Eq(Dirty(), 0, "the dirty pages were not rebuilt over the timers")
        Check(worst <= 1, worst .. " pages rebuilt in one slice")

        -- What the rebuild left is what the logout writes.
        local map = {}
        for guid, line in pairs(ns.db.strangers) do
            if type(line) == "string" then map[guid] = line end
        end
        mock.fire("PLAYER_LOGOUT")
        local paged = Paged(LoggedOut("after the background rebuild"))
        -- a and b were unpacked and packed again at the logout.
        map[a], map[b] = paged[a], paged[b]
        Check(paged[a] ~= nil and paged[b] ~= nil, "a stranger unpacked in play is lost at the logout")
        Same(map, paged, "after the background rebuild: the pages against the map")
    end
end

--------------------------------------------------------------------------
Section("6. a tab or a newline in a word")

do
    local ns = World()
    local ToLine = ns._test.StrangerToLine
    local TABBED, BROKEN, OLD = Guid(701), Guid(702), Guid(703)
    local now = mock.now
    ns.Characters.Observe(TABBED, { first = "Ines", surname = "Roe", guild = "Ash\tOak", time = now - 600 })
    ns.Sightings.Record(TABBED, { source = "plate" }, MULGORE, now - 600)
    ns.Characters.Observe(BROKEN, { first = "Bram", surname = "Ash\nfield", guild = "Line\nBreak\tand Tab",
        time = now - 500 })
    ns.Sightings.Record(BROKEN, { source = "plate" }, MULGORE, now - 500)
    ns.Strangers.Pack()
    for _, guid in ipairs({ TABBED, BROKEN }) do
        local line = ns.db.strangers[guid]
        Eq(type(line), "string", "a word with a separator kept the stranger from being packed: " .. guid)
        if type(line) == "string" then
            Check(not line:find("[\t\n]"), "a tab or a newline went into a line unescaped (R3): " .. guid)
        end
    end

    -- A line from before R3, its tab and newline raw, as an older build
    -- wrote them: re-written when paged, or left a table; lost, never.
    local guid, record, rows = Stranger(703, now - 400, { guild = "Old\tGuild\nHall" })
    local line = ToLine(guid, record, rows, ns.db.strangerMe):gsub("%%09", "\t"):gsub("%%0[Aa]", "\n")
    Check(line:find("\t", 1, true) and line:find("\n", 1, true), "setting up: the old line has no raw separators")
    ns.db.strangers[OLD] = line

    mock.fire("PLAYER_LOGOUT")
    Paged(LoggedOut("separators"), "separators")  -- every record splits clean
    ns = Relog(Saved())
    Eq(ns.Characters.Get(TABBED) and ns.Characters.Get(TABBED).guild, "Ash\tOak", "a guild with a tab")
    Eq(ns.Characters.FullName(BROKEN), "Bram Ash\nfield", "a surname with a newline")
    Eq(ns.Characters.Get(BROKEN) and ns.Characters.Get(BROKEN).guild, "Line\nBreak\tand Tab", "a guild with both")
    Same(record, ns.Characters.Get(OLD), "an old line with raw separators, after paging")
    Same(rows, ns.Sightings.For(OLD), "an old line's rows, after paging")
end

--------------------------------------------------------------------------
Section("7. a shared diary: the pages are in the account file")

do
    mock.Reset()
    local ns = T.Boot()
    -- (sharing takes a reload in the client: a logout, then a load in the
    -- shared mode; the own diary is left as a logout leaves it)
    ns.ShareDiary(true)
    mock.fire("PLAYER_LOGOUT")
    ns = Relog(Saved())
    Eq(ns.diaryShared, true, "setting up: the diary is not shared")
    ns.db.settings.strangerLimit = 100000
    local lines = Seed(ns, 1, 50)
    mock.fire("PLAYER_LOGOUT")
    local diary = LoggedOut("a shared diary", true)
    local paged, n = Paged(diary, "a shared diary")
    Eq(n, 50, "a shared diary's pages do not hold everyone")
    Same(lines, paged, "a shared diary's pages")
    local own = _G.SocialDiaryCharDB.data
    if type(own) == "table" then
        Eq(next((Paged(own, "the character's own diary beside a shared one"))), nil,
            "the shared diary's strangers went into the character file")
    end
    ns = Relog(Saved())
    Eq(ns.diaryShared, true, "the shared diary did not load shared")
    Same(lines, Copy(ns.db.strangers), "a shared diary's map after a login")
    Eq(ns.Characters.FullName(Guid(25)), "Vera Holt25", "a shared diary's paged stranger")
end

--------------------------------------------------------------------------
Section("8. a damaged page loses nobody else, raises nothing, and keeps what it cannot read")

-- Review decision (7 Dec 2026): a record that cannot be read (no tab, an
-- empty line, a page that is no string) is neither dropped nor paged: it
-- goes to `strangerUnread`, a list whose first element is the string
-- records joined by "\n", then the values that are not strings as they
-- were. Every page in `strangerPages` stays sound (Paged checks each one).

-- What `strangerUnread` holds: its string records as a set, and the rest.
local function Unread(diary)
    local records, others = {}, {}
    local list = diary.strangerUnread
    if list == nil then return records, others end
    Check(type(list) == "table", "strangerUnread is not a table")
    if type(list) ~= "table" then return records, others end
    for _, value in ipairs(list) do
        if type(value) == "string" then
            for record in (value .. "\n"):gmatch("(.-)\n") do
                if record ~= "" then records[record] = true end
            end
        else
            others[#others + 1] = value
        end
    end
    return records, others
end

do
    local ns = T.Load()
    local ToLine = ns._test.StrangerToLine
    local now = mock.now
    local good = {}
    local function Rec(i)
        local guid, record, rows = Stranger(i, now - i * 60)
        good[guid] = ToLine(guid, record, rows, { ME })
        return guid .. "\t" .. good[guid]
    end
    local NOTAB, HALF = "no tab here at all", Guid(801) .. "\t"
    local ODD = { "a table" }
    local pages = {
        Rec(1) .. "\n" .. Rec(2) .. "\n" .. Rec(3),
        -- Garbage among good records: no tab, an empty GUID, an empty
        -- record, a line that is no line, half a record at the end.
        NOTAB .. "\n" .. Rec(4) .. "\n\t1,2,3\n\n" .. Guid(800) .. "\tnot a line\n" .. Rec(5) .. "\n" .. HALF,
        42,
        ODD,
        "",
        Rec(6) .. "\n" .. Rec(1),   -- stranger 1 a second time
    }
    local reported = 0
    local handler = _G.geterrorhandler
    _G.geterrorhandler = function() return function() reported = reported + 1 end end

    -- The unread kept, whatever the order: the two string records, 42 and
    -- the table (by value: a table read back from the file is a new one).
    local function UnreadKept(what, diary)
        local records, others = Unread(diary)
        Check(records[NOTAB], what .. ": a record without its tab is not kept unread")
        Check(records[HALF], what .. ": a record with an empty line is not kept unread")
        Check(records["\t1,2,3"], what .. ": a record with no GUID before its tab is not kept unread")
        local list = diary.strangerUnread
        Eq(type(list) == "table" and type(list[1]), "string", what .. ": strangerUnread's first element is not the text")
        if type(list) == "table" and type(list[1]) == "string" then
            local text = list[1]
            Check(not text:find("\n\n", 1, true) and text:sub(1, 1) ~= "\n" and text:sub(-1) ~= "\n",
                what .. ": a blank record is kept unread")
        end
        local number, table_ = false, false
        for _, value in ipairs(others) do
            if value == 42 then number = true end
            if type(value) == "table" and value[1] == "a table" then table_ = true end
        end
        Check(number, what .. ": a page that is a number is not kept unread")
        Check(table_, what .. ": a page that is a table is not kept unread")
    end

    local okay, why = pcall(function()
        ns = Relog({ character = { schema = 3, settings = {}, data = { schema = ns._test.SchemaVersion,
            strangerMe = { ME }, strangerPages = pages } } })
    end)
    Check(okay, "a damaged page raised as the diary loaded -- " .. tostring(why))
    Eq(reported, 0, "a damaged page was reported as an error as the diary loaded")
    Check(ns.db ~= nil, "a damaged page stopped the diary from loading")
    if ns.db then
        for guid, line in pairs(good) do
            Eq(ns.db.strangers[guid], line, "a damaged page lost a stranger: " .. guid)
        end
        Eq(ns.Characters.FullName(Guid(5)), "Vera Holt5", "the stranger after the garbage")
        Eq(ns.db.strangers[Guid(801)], nil, "a record with an empty line became a stranger")
        for key in pairs(ns.db.strangers) do
            Check(type(key) == "string" and key:find("^Player%-") ~= nil,
                "garbage became a key in the map: " .. tostring(key))
        end

        -- strangerUnread counts with the people in the save's parts
        -- (Core/SaveParts.lua), not with the strangers.
        if ns.SaveParts and ns.SaveParts.CountNow and type(ns.db.strangerUnread) == "table" then
            local with = ns.SaveParts.CountNow()
            local kept = ns.db.strangerUnread
            ns.db.strangerUnread = nil
            local without = ns.SaveParts.CountNow()
            ns.db.strangerUnread = kept
            Check(with.parts.people > without.parts.people, "strangerUnread does not count with the people")
            Eq(with.parts.strangers, without.parts.strangers, "strangerUnread counts with the strangers")
        else
            Check(false, "no strangerUnread in the diary in play, or no SaveParts.CountNow to count it")
        end

        -- Two logouts and logins: the good ones paged, the garbage kept.
        for round = 1, 2 do
            local what = "a damaged page's logout " .. round
            okay, why = pcall(mock.fire, "PLAYER_LOGOUT")
            Check(okay, what .. " raised -- " .. tostring(why))
            Eq(reported, 0, what .. ": reported an error")
            local diary = LoggedOut(what)
            local paged = Paged(diary, what)
            for guid, line in pairs(good) do
                Eq(paged[guid], line, what .. " lost a stranger: " .. guid)
            end
            UnreadKept(what, diary)
            ns = Relog(Saved())
        end

        -- Forgetting someone takes the unread records that name them.
        ns.Characters.Forget(Guid(801))
        mock.fire("PLAYER_LOGOUT")
        local records = Unread(LoggedOut("forget beside unread records"))
        Check(not records[HALF], "forgetting someone left an unread record naming them")
        Check(records[NOTAB], "forgetting someone took an unread record that names nobody")

        -- Delete everything clears it.
        ns = Relog(Saved())
        ns.WipeData()
        mock.fire("PLAYER_LOGOUT")
        local wiped = LoggedOut("delete everything beside unread records")
        Eq(wiped.strangerUnread, nil, "delete everything left strangerUnread")
    end
    _G.geterrorhandler = handler
end

--------------------------------------------------------------------------
Section("9. a logout whose budget or packing raises still writes the pages")

-- Strangers.Close pages before the budget (R7) and pages whatever the
-- packing did: an error in either leaves `strangerPages` whole and no map.
do
    local function Broken(what, Break)
        local ns = World()
        local lines = Seed(ns, 1, 30)
        local reported = 0
        local handler = _G.geterrorhandler
        _G.geterrorhandler = function() return function() reported = reported + 1 end end
        local restore = Break(ns)
        local okay, why = pcall(mock.fire, "PLAYER_LOGOUT")
        restore()
        _G.geterrorhandler = handler
        Check(okay, what .. ": the error left the logout -- " .. tostring(why))
        Check(reported >= 1, what .. ": the error did not reach the error handler (did it happen at all?)")
        local diary = SavedDiary()
        local paged = Paged(diary, what)
        Same(lines, paged, what .. ": the pages")
        if diary.strangers ~= nil then
            for guid in pairs(lines) do
                Eq(diary.strangers[guid], nil, what .. ": a paged stranger is in the map as well: " .. guid)
            end
        end
        Eq(getmetatable(diary.characters), nil, what .. ": the records were not left plain")
        Saved()
        local fresh = Relog(Saved())
        Same(lines, Copy(fresh.db.strangers), what .. ": the map after the next login")
    end

    -- (A "count raises on its second call" variant was dropped, 7 Dec
    -- 2026: a paged logout over the budget counts once and forgets nobody,
    -- so there is no second call to break.)
    Broken("the count raising at once", function(ns)
        local count, default = ns.CountConstants, ns.CONSTANT_BUDGET
        ns.CONSTANT_BUDGET = 0
        ns.CountConstants = function() error("a count that breaks") end
        return function() ns.CountConstants, ns.CONSTANT_BUDGET = count, default end
    end)
    Broken("the packing raising", function(ns)
        local pack = ns.Strangers.Pack
        ns.Strangers.Pack = function() error("packing failed") end
        return function() ns.Strangers.Pack = pack end
    end)
    Broken("the budget raising", function(ns)
        local budget = ns.Strangers.Budget
        ns.Strangers.Budget = function() error("a budget that breaks") end
        return function() ns.Strangers.Budget = budget end
    end)
    -- The budget takes the map back out of the book (any walk does, through
    -- Lines: Limit here, which forgets nobody at math.huge) and then raises.
    -- Close pages again after the budget (second review, 7 Dec 2026): without
    -- that, the map is saved and the pages are not.
    Broken("the budget unpaging and then raising", function(ns)
        local budget = ns.Strangers.Budget
        ns.Strangers.Budget = function()
            ns.Strangers.Limit(math.huge)
            error("a budget that unpaged and broke")
        end
        return function() ns.Strangers.Budget = budget end
    end)
    -- Paging fails once (ns._test.FailStrangerPage, the build's hook):
    -- Close tries again at once and ends paged.
    Broken("paging failing once", function(ns)
        Check(ns._test ~= nil, "setting up: no ns._test")
        ns._test.FailStrangerPage = 1
        return function() ns._test.FailStrangerPage = nil end
    end)
end

-- Paging failing twice: the diary is saved in the map's shape, whole, and
-- loads as it would have paged.
do
    local ns = World()
    local lines = Seed(ns, 1, 30)
    local reported = 0
    local handler = _G.geterrorhandler
    _G.geterrorhandler = function() return function() reported = reported + 1 end end
    ns._test.FailStrangerPage = 2
    local okay, why = pcall(mock.fire, "PLAYER_LOGOUT")
    ns._test.FailStrangerPage = nil
    _G.geterrorhandler = handler
    Check(okay, "paging failing twice: the error left the logout -- " .. tostring(why))
    Check(reported >= 1, "paging failing twice was not reported")
    local diary = SavedDiary()
    Eq(next((Paged(diary, "paging failing twice"))), nil, "paging failing twice still wrote pages")
    Same(lines, Copy(diary.strangers or {}), "paging failing twice: the map saved is not every stranger")
    Eq(getmetatable(diary.characters), nil, "paging failing twice: the records were not left plain")
    local fresh = Relog(Saved())
    Same(lines, Copy(fresh.db.strangers), "paging failing twice: the map after the next login")
    mock.fire("PLAYER_LOGOUT")
    Same(lines, Paged(LoggedOut("the logout after paging failed twice")), "the logout after paging failed twice")
end

--------------------------------------------------------------------------
Section("10. STEPS.diary[10] raising: the map is read, and the next logout pages it")

-- The step is guarded: paging is a saving, not a repair (as STEPS.diary[6]
-- is). Forced here through ns.Strangers.PageSaved, the step's body (named
-- by the build's engineer, 7 Dec 2026).
do
    local probe = T.Load()
    local ToLine = probe._test.StrangerToLine
    local now = mock.now
    local map = {}
    for i = 1, 12 do
        local guid, record, rows = Stranger(i, now - i * 3600)
        map[guid] = ToLine(guid, record, rows, { ME })
    end

    mock.Reset()
    mock.now = now
    local ns = T.Load()
    mock.SetUnit("player", F.SELF)
    Check(type(ns.Strangers.PageSaved) == "function", "no ns.Strangers.PageSaved to break the step with")
    local page, calls = ns.Strangers.PageSaved, 0
    ns.Strangers.PageSaved = function()
        calls = calls + 1
        error("the step breaks")
    end
    local reported = 0
    local handler = _G.geterrorhandler
    _G.geterrorhandler = function() return function() reported = reported + 1 end end
    _G.SocialDiaryCharDB = { schema = 3, settings = { strangerLimit = 100000 },
        data = { schema = 9, characters = {}, sightings = {}, strangers = Copy(map), strangerMe = { ME } } }
    local okay, why = pcall(mock.fire, "ADDON_LOADED", ns.addonName)
    ns.Strangers.PageSaved = page
    _G.geterrorhandler = handler
    Check(okay, "a step that raised stopped the load -- " .. tostring(why))
    Check(calls >= 1, "the step never called PageSaved (the test proves nothing)")
    Eq(ns.dbUnsaved, nil, "a guarded step put the session in the failed-migration state")
    Check(ns.db ~= nil, "a step that raised left no diary")
    if ns.db then
        Eq(_G.SocialDiaryCharDB.data.schema, ns._test.SchemaVersion, "the diary did not reach the schema")
        Same(map, Copy(ns.db.strangers), "the map was not read after the step raised")
        ns.db.settings.introSeen = true
        mock.fire("PLAYER_LOGIN")
        Eq(ns.Characters.FullName(Guid(3)), "Vera Holt3", "a stranger from the map after the step raised")
        map[Guid(3)] = nil      -- unpacked by the question, packed again at logout
        mock.fire("PLAYER_LOGOUT")
        local paged = Paged(LoggedOut("the logout after a step that raised"))
        Check(paged[Guid(3)] ~= nil, "the stranger asked for is lost at the logout")
        paged[Guid(3)] = nil
        Same(map, paged, "the logout after a step that raised did not page the map")
    end
end

--------------------------------------------------------------------------
Section("11. after Close nothing takes the map back out")

-- Third review (7 Dec 2026): Strangers.Close is the last thing in a logout,
-- but a call after it (an addon's late handler, a test) must not undo the
-- paging: Attach, Limit or People after it leave the saved diary paged.
do
    local ns = World()
    local lines = Seed(ns, 1, 25)
    mock.fire("PLAYER_LOGOUT")
    local okay, why = pcall(function()
        ns.Strangers.Attach()
        ns.Strangers.Limit(math.huge)
        ns.Strangers.People()
    end)
    Check(okay, "a call after the logout raised -- " .. tostring(why))
    local diary = SavedDiary()
    Same(lines, Paged(diary, "after Close"), "a call after Close changed the pages")
    if diary.strangers ~= nil then
        for guid in pairs(lines) do
            Eq(diary.strangers[guid], nil, "a call after Close put a paged stranger back in the map: " .. guid)
        end
    end
    Eq(getmetatable(diary.characters), nil, "a call after Close left the records unplain")
    local fresh = Relog(Saved())
    Same(lines, Copy(fresh.db.strangers), "after a call after Close: the map at the next login")
end

--------------------------------------------------------------------------
Section("12. a map value that is no line beside the same GUID's page")

-- strangers = { [G] = 0 } and G's good line on a page: the map's value
-- does not win over a line when it is none. G reads from the page, the 0
-- is kept in strangerUnread, at load and after a logout.
do
    local probe = T.Load()
    local G, record, rows = Stranger(1, mock.now - 3600)
    local line = probe._test.StrangerToLine(G, record, rows, { ME })
    local ns = Relog({ character = { schema = 3, settings = {}, data = { schema = probe._test.SchemaVersion,
        strangerMe = { ME }, strangers = { [G] = 0 }, strangerPages = { G .. "\t" .. line } } } }, true)
    Eq(ns.db.strangers[G], line, "a map value that is no line won over the page's line")
    local function HasZero(diary, what)
        local _, others = Unread(diary)
        local found = false
        for _, value in ipairs(others) do if value == 0 then found = true end end
        Check(found, what .. ": the 0 is not kept in strangerUnread")
    end
    HasZero(ns.db, "at load")
    mock.fire("PLAYER_LOGIN")
    Eq(ns.Characters.FullName(G), "Vera Holt1", "the stranger does not read from the page")
    mock.fire("PLAYER_LOGOUT")
    local diary = LoggedOut("a 0 beside a page")
    local paged = Paged(diary, "a 0 beside a page")
    Check(paged[G] ~= nil, "the stranger is not on a page after the logout")
    HasZero(diary, "after the logout")
end

--------------------------------------------------------------------------
Section("13. a page that raises as the diary loads loses nobody")

-- Third review (7 Dec 2026): the split is taken page by page; one that
-- raises (forced with ns._test.FailStrangerLoad = n, the n-th page) goes to
-- the error handler, the session goes on with the others, and the page is
-- written back as it was: at the logout everyone from every page is saved,
-- nobody twice, and the next login reads them all.
do
    local all = {}
    for _, page in ipairs(TextPages(manyText)) do
        for guid, line in pairs(Split(page, "the saved pages")) do all[guid] = line end
    end
    local pages = #TextPages(manyText)
    Check(pages >= 3, "setting up: fewer than three pages")

    local now = mock.now
    mock.Reset()
    mock.now = now
    local ns = T.Load()
    mock.SetUnit("player", F.SELF)
    local env = {}
    setfenv(assert(loadstring(manyText)), env)()
    _G.SocialDiaryDB, _G.SocialDiaryCharDB = env.SocialDiaryDB, env.SocialDiaryCharDB
    ns._test.FailStrangerLoad = 2
    local reported = 0
    local handler = _G.geterrorhandler
    _G.geterrorhandler = function() return function() reported = reported + 1 end end
    local okay, why = pcall(mock.fire, "ADDON_LOADED", ns.addonName)
    ns._test.FailStrangerLoad = nil
    Check(okay, "a page that raised stopped the load -- " .. tostring(why))
    Eq(reported, 1, "a page that raised was not handed to the error handler once")
    Check(ns.db ~= nil, "a page that raised left no diary")
    if ns.db then
        ns.db.settings.introSeen = true
        mock.fire("PLAYER_LOGIN")
        local second = Split(TextPages(manyText)[2], "page 2")
        local inMap = 0
        for guid, line in pairs(all) do
            if not second[guid] then
                Eq(ns.db.strangers[guid], line, "a page that loaded is not read: " .. guid)
            elseif ns.db.strangers[guid] ~= nil then
                inMap = inMap + 1
            end
        end
        Eq(inMap, 0, "people from the page that raised are in the map (they would be saved twice)")
        -- Forgetting someone on the page that would not split strips their
        -- record from it too ("pages", 7 Dec 2026).
        local gone = next(second)
        ns.Characters.Forget(gone)
        all[gone] = nil
        okay, why = pcall(mock.fire, "PLAYER_LOGOUT")
        Check(okay, "the logout after a page that raised failed -- " .. tostring(why))
        local paged = Paged(LoggedOut("the logout after a page that raised"))
        Same(all, paged, "the logout after a page that raised: not everyone, once each")
        Eq(paged[gone], nil, "someone forgotten from the page that raised is still saved")
        local fresh = Relog(Saved())
        Same(all, Copy(fresh.db.strangers), "the next login after a page that raised: not everyone")
        Eq(fresh.Characters.Get(gone), nil, "someone forgotten from the page that raised came back at the next login")
    end
    _G.geterrorhandler = handler
end
