-- The save room's count (.claude/features/save-room-bar.md, "File plan",
-- Core, and "Signed"): ns.SaveParts, one walk of the saved root with one
-- met set, split into six parts in walk order: people, road, instances,
-- sessions, imports, strangers. Unregistered keys, everything outside the
-- diary table and the variable's name count as people; a diary key's name
-- counts with its own group. Strangers come last.
--
-- Counted as the file will be saved ("Back on the page, counted as saved",
-- 7 Dec 2026): the live `strangers` map (two constants a stranger) is not
-- walked; the strangers part is what the pages will cost (about one
-- constant a page, ns.Strangers.PageCount()), plus strangerMe and any page
-- a load could not split. So the total is checked against ns.CountConstants
-- of a copy of the root whose diary went through ns.Strangers.PageSaved
-- (AsSaved, below), never of the live table.
--
-- Written from the design, not from the code (Core/SaveParts.lua was being
-- written alongside). The API as these checks read it:
--
--   ns.SaveParts.Register(key, group)   a key under the diary table
--   ns.SaveParts.CountNow()             the same count, at once (assumed:
--                                       no arguments, of ns.SavedRoot())
--   ns.SaveParts.Count(done)            spread over frames (C_Timer.After),
--                                       done(result) once; a second call
--                                       while one runs joins it
--   ns.SaveParts.Last()                 the last result, or nil
--   ns.SaveParts.Dirty()                (assumed name) true once
--                                       SD_DIARY_CHANGED fired after it
--   result = { total, budget, parts = { people, road, instances,
--              sessions, imports, strangers } }   (no `limit`, no `other`)
--
-- Group attribution is checked by difference: a key is made empty first and
-- counted, then filled with values nothing else holds, and only the parts
-- that should grow may. So whatever the data engineer registered for the
-- core stores, these checks stand.
--
-- Every name here is invented.

local T = ...
local mock, F = T.mock, T.F
local Section, Check, Eq = T.Section, T.Check, T.Eq
local DAY, HOUR = T.DAY, 3600

local GROUPS = { "people", "road", "instances", "sessions", "imports", "strangers" }
local MULGORE = { mapID = 1412, x = 0.421, y = 0.616, zone = "Mulgore", subZone = "Bloodhoof Village" }

--------------------------------------------------------------------------
-- Helpers
--------------------------------------------------------------------------

local function Copy(v)
    if type(v) ~= "table" then return v end
    local out = {}
    for key, value in next, v do out[key] = Copy(value) end
    return out
end

-- Where two values first differ, or nil when they are the same (walked
-- with next, so no metatable is asked).
local function Differs(a, b, path)
    path = path or "it"
    if type(a) ~= type(b) then return ("%s: %s against %s"):format(path, tostring(a), tostring(b)) end
    if type(a) ~= "table" then
        if a ~= b and not (a ~= a and b ~= b) then
            return ("%s: %s against %s"):format(path, tostring(a), tostring(b))
        end
        return nil
    end
    for key, value in next, a do
        local why = Differs(value, rawget(b, key), path .. "." .. tostring(key))
        if why then return why end
    end
    for key in next, b do
        if rawget(a, key) == nil then return ("%s.%s: new"):format(path, tostring(key)) end
    end
    return nil
end

-- The diary table inside the saved root: `data` in the character's file,
-- `shared` in the account's (Core/DB.lua, InitDB).
local function Diary(ns)
    local root = ns.SavedRoot()
    return ns.diaryShared and root.shared or root.data
end

-- A result as the design shapes it: the six parts and nothing else, each a
-- whole number not below 0, adding up to the total.
local function Valid(r, what)
    Check(type(r) == "table" and type(r.parts) == "table", what .. ": no result with parts")
    Eq(r.budget, T.ns.CONSTANT_BUDGET, what .. ": the budget")
    Eq(r.limit, nil, what .. ": result.limit was dropped from the API (Signed 6)")
    Eq(r.parts.other, nil, what .. ": there is no Other group (Signed 4)")
    local sum = 0
    for _, g in ipairs(GROUPS) do
        local n = r.parts[g]
        Check(type(n) == "number" and n >= 0 and n == math.floor(n), what .. ": part " .. g .. " is " .. tostring(n))
        sum = sum + (n or 0)
    end
    for key in pairs(r.parts) do
        local known = false
        for _, g in ipairs(GROUPS) do known = known or g == key end
        Check(known, what .. ": a part the design has not: " .. tostring(key))
    end
    Eq(sum, r.total, what .. ": the parts do not add up to the total")
end

local function Delta(before, after)
    local d = {}
    for _, g in ipairs(GROUPS) do d[g] = after.parts[g] - before.parts[g] end
    d.total = after.total - before.total
    return d
end

local function Expect(d, want, what)
    for _, g in ipairs(GROUPS) do
        Eq(d[g], want[g] or 0, what .. ": part " .. g .. " grew by")
    end
    if want.total then Eq(d.total, want.total, what .. ": the total grew by") end
end

-- Every pending timer run, a round at a time, until `done()` or nothing is
-- left (or a bound, should something keep re-arming itself). Returns how
-- many timers ran.
local function Drain(done)
    local ran = 0
    for _ = 1, 5000 do
        if done and done() then break end
        if #mock.timers == 0 then break end
        ran = ran + #mock.timers
        mock.RunTimers()
    end
    return ran
end

local function Settle()
    for _ = 1, 50 do
        if #mock.timers == 0 then return end
        mock.RunTimers()
    end
end

-- Someone met and seen once, at `at`.
local function Meet(ns, guid, first, surname, at)
    ns.Characters.Observe(guid, { first = first, surname = surname, class = "MAGE", classID = 8, race = "Troll",
        raceID = 8, faction = "Horde", sex = 2, level = 20, time = at })
    ns.Sightings.Record(guid, { source = "plate", level = 20 }, MULGORE, at)
end

local function Guid(i) return ("Player-4620-0E%06X"):format(i) end

-- n strangers, all seen once and packed into lines.
local function Strangers(ns, n)
    local now = mock.now
    for i = 1, n do Meet(ns, Guid(i), "Tamsin", "Orrel" .. i, now - (n - i + 1) * HOUR) end
    ns.Strangers.Pack()
    for i = 1, n do
        Eq(type(ns.db.strangers[Guid(i)]), "string", "setting up: stranger " .. i .. " is not packed")
        Eq(rawget(ns.db.characters, Guid(i)), nil, "setting up: stranger " .. i .. " still a record")
    end
end

local function Fresh()
    mock.Reset()
    local ns = T.Boot()
    Settle()
    -- (nobody limited away by a prune: Characters.Prune runs Strangers.Limit)
    ns.db.settings.strangerLimit = 100000
    return ns
end

-- The constants of the file as a logout would write it: a copy of the
-- saved root, its diary's map turned into pages (STEPS.diary's own
-- ns.Strangers.PageSaved). The checks lean on a healthy diary: every line
-- goes on a page, nothing is left unread.
local function AsSaved(ns)
    local root, name = ns.SavedRoot()
    local copy = Copy(root)
    local d = copy[ns.diaryShared and "shared" or "data"]
    ns.Strangers.PageSaved(d)
    Eq(d.strangers, nil, "setting up: a line no page takes, in the saved copy")
    Eq(d.strangerUnread, nil, "setting up: unread values in the saved copy")
    return ns.CountConstants(copy, name), d
end

-- Strangers from..to straight into the map as lines (as tests/
-- paged_strangers.lua seeds them): cheap enough for thousands.
local function Seed(ns, from, to)
    local ToLine = ns._test.StrangerToLine
    local now = mock.now
    for i = from, to do
        local guid, at = Guid(i), now - (to - i + 1) * 60
        local record = { guid = guid, firstSeen = at, lastSeen = at, faction = "Horde", level = 20, class = "MAGE",
            classID = 8, race = "Troll", raceID = 8, sex = 2,
            names = { { first = "Isolde", surname = "Marrow" .. i, firstSeen = at, lastSeen = at } } }
        local rows = { { time = at, me = ns.ownGUID, level = 20, mapID = 1412, x = 0.421, y = 0.616,
            subZone = "Bloodhoof Village", src = "plate" } }
        local line = ToLine(guid, record, rows, ns.db.strangerMe)
        Check(type(line) == "string", "setting up: stranger " .. i .. " has no line")
        ns.db.strangers[guid] = line
    end
end

--------------------------------------------------------------------------
Section("the module is there, with the design's calls")

local ns = Fresh()
local SP = ns.SaveParts
Check(type(SP) == "table", "ns.SaveParts is missing (Core/SaveParts.lua in the TOC?)")
for _, fn in ipairs({ "Register", "CountNow", "Count", "Last", "Dirty" }) do
    Check(type(SP[fn]) == "function", "ns.SaveParts." .. fn .. " is missing")
end
Eq(SP.Last(), nil, "a result before anything was counted")
Check(ns.db.strangers == Diary(ns).strangers, "setting up: the diary table is not the saved root's `data`")

--------------------------------------------------------------------------
Section("CountNow: six parts that add up to the file as it will be saved")

Strangers(ns, 12)
local root, name = ns.SavedRoot()
local r = SP.CountNow()
Valid(r, "CountNow")
Eq(r.total, AsSaved(ns), "the total is not the saved file's (the root with its strangers as pages)")
Check(r.total < ns.CountConstants(root, name), "the live map was walked: the total is the table in play's")
Check(r.parts.people > 0, "people counts nothing, yet the file has settings and the variable's name")
Check(r.parts.strangers > 0, "twelve packed strangers count nothing")

--------------------------------------------------------------------------
Section("the walk reads and never writes; nobody packed is unpacked")

local before = Copy(root)
local again = SP.CountNow()
local why = Differs(before, root)
Check(why == nil, "CountNow changed the saved data: " .. tostring(why))
Eq(again.total, r.total, "a second count of the same data differs")
for i = 1, 12 do
    Eq(rawget(ns.db.characters, Guid(i)), nil, "the walk unpacked stranger " .. i .. " into a record")
    Eq(rawget(ns.db.sightings, Guid(i)), nil, "the walk unpacked stranger " .. i .. "'s sightings")
    Eq(type(ns.db.strangers[Guid(i)]), "string", "stranger " .. i .. "'s line is gone after the walk")
end

--------------------------------------------------------------------------
Section("an unregistered key, and anything outside the diary, count as people")

local data = Diary(ns)
data.sdtStrayLedger = {}
root.sdtOutsideNotes = {}
local b0 = SP.CountNow()
data.sdtStrayLedger["Oswin's tally of Hollowmere pebbles"] = true
data.sdtStrayLedger["the second pebble of Hollowmere"] = true
data.sdtStrayLedger["the third pebble of Hollowmere"] = true
root.sdtOutsideNotes["a note kept beside the diary, not in it"] = true
local b1 = SP.CountNow()
Valid(b1, "after the stray keys")
Expect(Delta(b0, b1), { people = 4, total = 4 }, "unregistered and outside values")

--------------------------------------------------------------------------
Section("a registered key counts in its group, its name too")

SP.Register("sdtRoadStones", "road")
data.sdtRoadStones = {}
local c0 = SP.CountNow()
data.sdtRoadStones["milestone at Brinemoor Ford"] = true
data.sdtRoadStones["milestone at Gallow's Reach"] = true
local c1 = SP.CountNow()
Valid(c1, "after the road key")
Expect(Delta(c0, c1), { road = 2, total = 2 }, "a road key's values")
-- A new key's name is a constant of its own group, not people's.
SP.Register("sdtRoadMarkers", "road")
data.sdtRoadMarkers = {}
local c2 = SP.CountNow()
Expect(Delta(c1, c2), { road = 1, total = 1 }, "a new road key's name")
-- ... and an unregistered one's is people's.
data.sdtStrayShelf = {}
local c3 = SP.CountNow()
Expect(Delta(c2, c3), { people = 1, total = 1 }, "a new unregistered key's name")

--------------------------------------------------------------------------
Section("the map is not walked: a stranger more on the same page costs nothing")

-- Stranger 13 on the twelve's page: no page more, and nothing of the map
-- (its GUID, its line, a name only in it) counted anywhere.
local m0 = SP.CountNow()
Seed(ns, 13, 13)
local m1 = SP.CountNow()
Valid(m1, "a thirteenth stranger")
Expect(Delta(m0, m1), { total = 0 }, "a stranger more on a page already counted")
Eq(m1.total, AsSaved(ns), "the total with thirteen strangers")
-- A known person's GUID held in people and in a stranger's line: people's.
data.sdtStrayLedger[Guid(3)] = true
local m2 = SP.CountNow()
Expect(Delta(m1, m2), { people = 1, total = 1 }, "a stranger's GUID also kept by people")

--------------------------------------------------------------------------
Section("an unsplit page kept while playing adds one")

local u0 = SP.CountNow()
data.strangerPages = { Guid(900) .. "\ta page a load could not split, Fenwold" }
local u1 = SP.CountNow()
Expect(Delta(u0, u1), { strangers = 1, total = 1 }, "an unsplit page")
data.strangerPages = nil

--------------------------------------------------------------------------
Section("2,500 strangers cost their pages, not two constants each; none cost no pages")

ns = Fresh()
SP = ns.SaveParts
data = Diary(ns)
local z = SP.CountNow()
Valid(z, "no strangers")
Eq(z.total, AsSaved(ns), "the total with no strangers (no strangerPages counted)")
Seed(ns, 1, 2500)
local k = SP.CountNow()
Valid(k, "2,500 strangers")
Eq(k.total, AsSaved(ns), "the total with 2,500 strangers")
local pages = math.ceil(2500 / ns.Strangers.PAGE)
Eq(ns.Strangers.PageCount(), pages, "setting up: the pages 2,500 strangers make")
Check(k.parts.strangers >= pages and k.parts.strangers <= pages + 6,
    ("2,500 strangers cost %d, not their %d pages and a few keys"):format(k.parts.strangers, pages))
Check(k.parts.strangers - z.parts.strangers >= pages + 1, "the pages or their key not counted")
local twice = SP.CountNow()
Eq(twice.total, k.total, "a second count of the same diary differs")
for _, g in ipairs(GROUPS) do Eq(twice.parts[g], k.parts[g], "a second count's " .. g) end
Eq(rawget(ns.db.characters, Guid(7)), nil, "the count unpacked a stranger")

--------------------------------------------------------------------------
Section("a value two groups share is counted once, in the earlier group")

ns = Fresh()
SP = ns.SaveParts
root, name = ns.SavedRoot()
data = Diary(ns)
-- A key per group: people's an unregistered one, the others registered.
local keyOf = { people = "sdtStrayPart" }
for i = 2, #GROUPS do
    keyOf[GROUPS[i]] = "sdtPart" .. i
    SP.Register(keyOf[GROUPS[i]], GROUPS[i])
end
for _, g in ipairs(GROUPS) do data[keyOf[g]] = {} end
local p0 = SP.CountNow()
Valid(p0, "the empty keys")
-- For every pair (earlier, later), one string held by both: the earlier
-- group is credited, so a group gains one per group after it.
local pairsMade = 0
for i = 1, #GROUPS do
    for j = i + 1, #GROUPS do
        local shared = ("tollgate between %s and %s, Fenwold"):format(GROUPS[i], GROUPS[j])
        data[keyOf[GROUPS[i]]][shared] = true
        data[keyOf[GROUPS[j]]][shared] = true
        pairsMade = pairsMade + 1
    end
end
local p1 = SP.CountNow()
Valid(p1, "after the shared values")
Eq(p1.total, AsSaved(ns), "the total is not the saved file's with the shared values")
local want = { total = pairsMade }
for k, g in ipairs(GROUPS) do want[g] = #GROUPS - k end
Expect(Delta(p0, p1), want, "values shared between two groups")

-- A number is a constant like a string, shared the same way.
local n0 = SP.CountNow()
data[keyOf.road][91234567.25] = true
data[keyOf.sessions][91234567.25] = true
local n1 = SP.CountNow()
Expect(Delta(n0, n1), { road = 1, total = 1 }, "a number shared by road and sessions")

--------------------------------------------------------------------------
Section("Count: spread over frames, done once, and the result kept")

ns = Fresh()
SP = ns.SaveParts
root, name = ns.SavedRoot()
data = Diary(ns)
-- Ballast nothing else holds, well over one slice (the design yields
-- every ~20,000 values): 60,000 strings and their 60,000 positions. A
-- slice judged by time would yield too: every clock read costs 1 ms here.
local ballast = {}
for i = 1, 60000 do ballast[i] = ("a grain of Saltmere sand, no. %05d"):format(i) end
data.sdtBallast = ballast
mock.clockStep = 1

local calls, got = 0, nil
SP.Count(function(result) calls, got = calls + 1, result end)
Eq(calls, 0, "120,000 values counted in one go: the walk is not spread over frames")
Check(#mock.timers > 0, "the walk is not waiting on a C_Timer")
local soloRan = Drain(function() return calls > 0 end)
Eq(calls, 1, "done did not fire")
Drain()
Eq(calls, 1, "done fired more than once")
Valid(got, "Count's result")
Eq(got.total, AsSaved(ns), "Count's total is not the saved file's")
Check(SP.Last() == got, "Last is not the result done was given")
Check(got.parts.people >= 100000, "the unregistered ballast is not in people")
Eq(got.total, SP.CountNow().total, "Count and CountNow disagree")
Eq(SP.Dirty(), false, "dirty right after a count")

--------------------------------------------------------------------------
Section("SD_DIARY_CHANGED marks the count dirty, and Last keeps the old result")

local kept = SP.Last()
ns.Fire("SD_DIARY_CHANGED")
Eq(SP.Dirty(), true, "not dirty after SD_DIARY_CHANGED")
Check(kept ~= nil and SP.Last() == kept, "Last lost its result when the diary changed")

--------------------------------------------------------------------------
Section("a second Count while one runs joins it: one walk, each done once")

local a, b, ra, rb = 0, 0, nil, nil
SP.Count(function(result) a, ra = a + 1, result end)
SP.Count(function(result) b, rb = b + 1, result end)
Eq(a + b, 0, "a count finished at once")
local joinedRan = Drain(function() return a > 0 and b > 0 end)
Drain()
Eq(a, 1, "the first caller's done, times")
Eq(b, 1, "the joining caller's done, times")
Eq(joinedRan, soloRan, "two callers took more timers than one: a second walk was started")
Check(ra and rb and ra.total == rb.total, "the two callers were told different counts")
Eq(SP.Dirty(), false, "dirty after the count it was waiting for")
Check(SP.Last() == ra, "Last is not the newest result")

-- And while it runs, nothing is written either.
before = Copy(root)
SP.Count(function() end)
Drain()
why = Differs(before, root)
Check(why == nil, "Count changed the saved data: " .. tostring(why))
mock.clockStep = 0
data.sdtBallast = nil

--------------------------------------------------------------------------
Section("a shared diary: the account's file is counted, and its diary's keys")

ns = Fresh()
ns.ShareDiary(true)
mock.fire("ADDON_LOADED", ns.addonName)
ns.db.settings.introSeen = true
mock.fire("PLAYER_LOGIN")
Settle()
SP = ns.SaveParts
Eq(ns.diaryShared, true, "setting up: the diary is not shared")
root, name = ns.SavedRoot()
Check(root == _G.SocialDiaryDB, "setting up: the shared diary is not the account's file")
data = Diary(ns)
Check(type(data) == "table" and ns.db.strangers == data.strangers, "setting up: the shared diary table")

local h0 = SP.CountNow()
Valid(h0, "the shared diary")
Eq(h0.total, AsSaved(ns), "the total is not the account's file as it will be saved")
SP.Register("sdtSharedRoad", "road")
data.sdtSharedRoad = {}
_G.SocialDiaryCharDB.sdtElsewhere = {}
if type(_G.SocialDiaryCharDB.data) == "table" then _G.SocialDiaryCharDB.data.sdtSharedRoad = {} end
local h1 = SP.CountNow()
data.sdtSharedRoad["the ferry landing at Copperwick"] = true
data.sdtSharedRoad["the ferry landing at Dunmarrow"] = true
local h2 = SP.CountNow()
Expect(Delta(h1, h2), { road = 2, total = 2 }, "a road key in the shared diary")
-- The character's own file is another file: nothing in it is counted.
_G.SocialDiaryCharDB.sdtElsewhere["a note in the character's file"] = true
if type(_G.SocialDiaryCharDB.data) == "table" then
    _G.SocialDiaryCharDB.data.sdtSharedRoad["a road kept in the character's own diary"] = true
end
local h3 = SP.CountNow()
Expect(Delta(h2, h3), { total = 0 }, "the character's file while the diary is shared")

--------------------------------------------------------------------------
-- The walk under way (review, 7 Dec 2026): changes between two slices, a
-- walk that loses its place, CountNow over a running Count, staleness.
--------------------------------------------------------------------------

-- A diary whose count takes several slices: 60,000 string keys (a hash,
-- so a test can make the walk lose its place in it), in people.
local function Slow()
    local fresh = Fresh()
    local d = Diary(fresh)
    local sand = {}
    for i = 1, 60000 do sand[("a grain of Saltmere sand, no. %05d"):format(i)] = true end
    d.sdtSand = sand
    return fresh, d
end

-- A count started and its first slice run; `log.n` is how often done
-- fired, `log.result` with what.
local function Started(parts)
    local log = { n = 0 }
    parts.Count(function(result) log.n, log.result = log.n + 1, result end)
    mock.RunTimers()
    Eq(log.n, 0, "setting up: the count finished in one slice")
    return log
end

local LATE = { ["a pebble put down mid-walk, Saltmere"] = true, ["a second pebble put down mid-walk"] = true }

--------------------------------------------------------------------------
Section("setting up: a key added mid-walk without a word is missed")

-- (what makes the restart checks below able to fail: the walk sorts the
-- diary's keys when it begins, so a key added after is not seen unless
-- the walk begins again)
do
    local fresh, d = Slow()
    local log = Started(fresh.SaveParts)
    d.sdtLate = Copy(LATE)
    Drain(function() return log.n > 0 end)
    Eq(log.n, 1, "setting up: done")
    local root2, name2 = fresh.SavedRoot()
    Check(log.result.total < AsSaved(fresh),
        "setting up: a key added mid-walk was counted without a restart (the restart checks below prove nothing)")
end

for _, how in ipairs({ "SD_DIARY_CHANGED", "SD_IMPORT_CHANGED", "Changed" }) do
    Section("a change mid-walk (" .. how .. ") starts the walk over: the count is of the changed diary")
    local fresh, d = Slow()
    local parts = fresh.SaveParts
    local root2, name2 = fresh.SavedRoot()
    if how == "Changed" then
        Check(type(parts.Changed) == "function", "ns.SaveParts.Changed is missing")
    end
    local log = Started(parts)
    d.sdtLate = Copy(LATE)
    if how == "Changed" then
        if parts.Changed then parts.Changed() end
    else
        fresh.Fire(how)
    end
    Drain(function() return log.n > 0 end)
    Drain()
    Eq(log.n, 1, how .. ": done, times")
    Valid(log.result, how .. ": the restarted count")
    Eq(log.result.total, AsSaved(fresh), how .. ": the total is not of the changed diary")
    Eq(parts.Dirty(), false, how .. ": dirty after the walk that began after the change")
    Check(parts.Last() == log.result, how .. ": Last is not the restarted walk's result")
end

--------------------------------------------------------------------------
Section("a walk that loses its place is counted again whole, done once")

do
    local fresh, d = Slow()
    local parts = fresh.SaveParts
    local root2, name2 = fresh.SavedRoot()
    local log = Started(parts)
    -- Every grain goes and the table grows past its old size: the key the
    -- walk stands at is swept, and next() refuses to go on from it
    -- ("invalid key to 'next'"), as a capture taking out the key the walk
    -- stood at and a collect between two frames would do.
    local sand = d.sdtSand
    local old = {}
    for k in pairs(sand) do old[#old + 1] = k end
    for _, k in ipairs(old) do sand[k] = nil end
    for i = 1, 70000 do sand[("a grain of Brinemoor sand, no. %05d"):format(i)] = true end
    collectgarbage()
    collectgarbage()
    Check(not pcall(next, sand, old[1]), "setting up: next() still goes on from a swept key")
    Drain(function() return log.n > 0 end)
    Drain()
    Eq(log.n, 1, "done, times, after the walk lost its place")
    Valid(log.result, "the count made again")
    Eq(log.result.total, AsSaved(fresh), "the count made again is not of the diary as it is")
    Check(parts.Last() == log.result, "Last is not the count made again")
end

--------------------------------------------------------------------------
Section("CountNow while a count runs finishes that walk: done once, its timer then idle")

do
    local fresh = Slow()
    local parts = fresh.SaveParts
    local root2, name2 = fresh.SavedRoot()
    local log = Started(parts)
    local now = parts.CountNow()
    Eq(log.n, 1, "CountNow did not finish the walk under way (done, times)")
    Check(log.result == now, "done was not given CountNow's result")
    Valid(now, "CountNow over a running walk")
    Eq(now.total, AsSaved(fresh), "CountNow's total over a running walk")
    Drain()
    Eq(log.n, 1, "the old walk's timer fired done again")
    Check(parts.Last() == now, "the old walk's timer replaced the result")
    Eq(#mock.timers, 0, "the old walk's timer keeps re-arming")
end

--------------------------------------------------------------------------
Section("dirty: a count five minutes old, an import changed, Changed()")

do
    local fresh = Fresh()
    local parts = fresh.SaveParts
    parts.CountNow()
    Eq(parts.Dirty(), false, "dirty right after CountNow")
    mock.now = mock.now + 299
    Eq(parts.Dirty(), false, "dirty before five minutes")
    mock.now = mock.now + 1
    Eq(parts.Dirty(), true, "not dirty at five minutes old")
    parts.CountNow()
    Eq(parts.Dirty(), false, "dirty after counting again")
    fresh.Fire("SD_IMPORT_CHANGED")
    Eq(parts.Dirty(), true, "not dirty after SD_IMPORT_CHANGED")
    parts.CountNow()
    Eq(parts.Dirty(), false, "dirty after counting again")
    if parts.Changed then
        parts.Changed()
        Eq(parts.Dirty(), true, "not dirty after Changed()")
    end
end
