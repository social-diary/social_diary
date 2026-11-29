-- The smoke tests' plumbing: checks, the per-file fresh start, and the run.
--
-- Every test file gets its own copy of the addon, loaded into a reset mock,
-- and its own copy of the fixtures. A file can therefore lean on what its
-- own earlier sections did, but never on another file: the order in run.lua
-- is for reading, not for setup.
--
-- A test file is a chunk that receives the context T:
--
--   local T = ...
--   local mock, F = T.mock, T.F
--   local Section, Check, Eq = T.Section, T.Check, T.Eq
--   local ns = T.Boot()

local H = {}

local here, root
local mock

local checks, section = 0, nil
local verbose = false

-- `--locale deDE`: the whole run under another client's language. The
-- checks are written against the English, so they only count (soft) and
-- never stop a file; what the run proves is that no addon file raised an
-- error with that locale's words (a template that takes other values, a
-- nil where a word was). An error raised from tests/ itself is noise of the
-- English expectations, and ends that file quietly.
local locale, soft = nil, 0

--------------------------------------------------------------------------
-- Checks
--------------------------------------------------------------------------

local function Section(name)
    section = name
    if verbose then print("--- " .. name .. " ---") end
end

-- Counted once they pass, so a failing run's count is the checks that held.
local function Check(ok, what)
    if not ok then
        if locale then soft = soft + 1; return end
        error(("FAILED [%s] %s"):format(section or "?", what), 2)
    end
    checks = checks + 1
end

local function Eq(actual, expected, what)
    if actual ~= expected then
        if locale then soft = soft + 1; return end
        error(("FAILED [%s] %s: expected %s, got %s")
            :format(section or "?", what, tostring(expected), tostring(actual)), 2)
    end
    checks = checks + 1
end

--------------------------------------------------------------------------
-- What the addon prints
--------------------------------------------------------------------------
--
-- ns.Print and ns.Debug end at the chat frame. A green run keeps them to
-- itself; a failing file shows the tail of what the addon said first, which
-- is usually the quickest way to the cause.

local said = {}

local function CaptureChat()
    DEFAULT_CHAT_FRAME.AddMessage = function(_, msg)
        said[#said + 1] = tostring(msg)
        if verbose then print(msg) end
    end
end

--------------------------------------------------------------------------
-- One file's context
--------------------------------------------------------------------------

local function Context()
    local T = { mock = mock, Section = Section, Check = Check, Eq = Eq }
    T.F = dofile(here .. "/fixtures.lua")
    T.DAY = 24 * 60 * 60

    -- The addon as the client loads it, before any event.
    function T.Load()
        T.ns = mock.LoadAddon(root)
        return T.ns
    end

    -- ... and logged in as the user's own character, which is where nearly
    -- every test starts.
    function T.Boot()
        local ns = T.Load()
        mock.SetUnit("player", T.F.SELF)
        mock.fire("ADDON_LOADED", ns.addonName)
        -- A reader who has seen the introduction, so the book opens
        -- without its tour; the onboarding tests set it back
        -- (tests/settings.lua, tests/tour.lua).
        ns.db.settings.introSeen = true
        mock.fire("PLAYER_LOGIN")
        return ns
    end

    -- Your Diary's right pages of plates as a reader opens them: an entry
    -- drawn whole where it is spliced, else each of its pieces, one a
    -- sitting (Recap.Pieces). Each { i = entry index, k = piece index or
    -- nil, e = the entry }, in the recap's order.
    function T.DiaryPages(page)
        local ns, list = T.ns, {}
        local j = ns.Journey.For(ns.ownGUID)
        for i, e in ipairs(page.recap.entries) do
            local pieces = ns.JourneyRecap.Pieces(j, e, page.ctx or {})
            if e.spliced then
                list[#list + 1] = { i = i, e = e }
            else
                for k in ipairs(pieces) do list[#list + 1] = { i = i, k = k, e = e } end
            end
        end
        return list
    end

    -- That page's plates drawn (never a run's page, as a test of plates
    -- wants them).
    function T.OpenDiaryPage(page, i, k)
        page.open, page.piece, page.pieceOf = i, k, page.recap.entries[i]
        page.mode, page.runVisit, page.fullMap = "plates", nil, nil
        T.ns.UI.RedrawJourneyPage()
    end

    -- Nobody in the diary, nothing buffered or written, no session open,
    -- nobody in the group. Characters, sightings and settings are left alone.
    function T.BlankDiary()
        local db = T.ns.db
        db.diary, db.interactions, db.sessions, db.notes = {}, {}, {}, {}
        db.meta.openSession = nil
        db.meta.roster = { members = {} }
    end

    -- Chat events by position. The payload positions are the whole risk:
    -- lineID is 11 and guid is 12, and getting them the wrong way round
    -- fails silently.
    function T.Whisper(event, text, sender, lineID, guid)
        mock.fire(event, text, sender, nil, nil, nil, nil, nil, nil, nil, nil, lineID, guid)
    end

    -- How many of someone's buffered rows are of one type.
    function T.Rows(guid, kind)
        local n = 0
        for _, r in ipairs(T.ns.Interactions.For(guid) or {}) do
            if r.type == kind then n = n + 1 end
        end
        return n
    end

    return T
end

--------------------------------------------------------------------------
-- The run
--------------------------------------------------------------------------

-- The guard: a file that runs away (an endless loop, a table that never
-- stops growing) ends the run with its name, instead of filling the
-- machine's memory and swap. Checked every GUARD_STEP VM instructions;
-- LuaJIT only calls a count hook in the interpreter, so the run keeps the
-- JIT off (this suite is faster without it anyway: its code mostly aborts
-- traces). `--max-mb` and `--max-sec` move the limits.
local GUARD_STEP = 1000000
local maxMB, maxSec = 1024, 120
local guarded, startedAt

local function Over()
    local mb = collectgarbage("count") / 1024
    if mb > maxMB then
        collectgarbage(); collectgarbage()   -- garbage is not the file's fault
        mb = collectgarbage("count") / 1024
        if mb > maxMB then return ("used %.0f MB of Lua heap (limit %d MB, --max-mb)"):format(mb, maxMB) end
    end
    local secs = os.clock() - startedAt
    if secs > maxSec then return ("ran %.0f s (limit %d s, --max-sec)"):format(secs, maxSec) end
end

-- Stops the whole run: an error could be swallowed by a pcall in the code
-- under test, and a runaway file leaves nothing worth testing after it.
local function Guard()
    local why = Over()
    if not why then return end
    debug.sethook()
    print(("  FAIL  %-16s %s"):format(guarded, why))
    print(debug.traceback("        where it was:", 2))
    print("\nRUN STOPPED BY THE GUARD")
    os.exit(1)
end

-- `--tz <zone>`: the time zone the whole run reads its clock in (UTC
-- unless named, as CI runs). The made-up diaries sit close to midnight
-- and to a week's turn, and the diary rightly pages by the player's own
-- time, so on a machine set elsewhere (America/Los_Angeles) a few rows
-- landed a day or a page over and the checks' dates disagreed. Set here,
-- before the mock or the addon reads the clock, through the C library,
-- since Lua itself cannot. "UTC0" is a name POSIX and Windows both read;
-- an Olson name ("America/Los_Angeles") works off Windows only.
local function PinTimeZone(zone)
    local ok, ffi = pcall(require, "ffi")
    if not ok then return false end
    return (pcall(function()
        if ffi.os == "Windows" then
            ffi.cdef("int _putenv_s(const char *name, const char *value); void _tzset(void);")
            assert(ffi.C._putenv_s("TZ", zone) == 0)
            ffi.C._tzset()
        else
            ffi.cdef("int setenv(const char *name, const char *value, int overwrite); void tzset(void);")
            assert(ffi.C.setenv("TZ", zone, 1) == 0)
            ffi.C.tzset()
        end
    end))
end

local function Wanted(name, only)
    if #only == 0 then return true end
    for i = 1, #only do
        if name == only[i] or name .. ".lua" == only[i] then return true end
    end
    return false
end

-- files: names under tests/, without ".lua". args: the command line;
-- "-v" prints sections and the addon's output, anything else picks files.
function H.Run(dir, files, args)
    here, root = dir, dir .. "/.."

    local only, zone = {}, "UTC0"
    for i = 1, #(args or {}) do
        if args[i] == "-v" then verbose = true
        elseif args[i] == "--locale" then locale = args[i + 1]
        elseif args[i] == "--tz" then zone = assert(args[i + 1], "--tz takes a time zone")
        elseif args[i] == "--max-mb" then maxMB = assert(tonumber(args[i + 1]), "--max-mb takes a number")
        elseif args[i] == "--max-sec" then maxSec = assert(tonumber(args[i + 1]), "--max-sec takes a number")
        elseif not (args[i - 1] == "--locale" or args[i - 1] == "--tz" or args[i - 1] == "--max-mb" or args[i - 1] == "--max-sec") then
            only[#only + 1] = args[i]
        end
    end

    if not PinTimeZone(zone) then
        local t = 1789680679
        if os.time(os.date("!*t", t)) ~= t then
            print("  NOTE  the time zone could not be set to " .. zone
                .. " (no LuaJIT FFI); checks with dates may fail off UTC")
        end
    end

    if jit then jit.off(); jit.flush() end

    mock = dofile(here .. "/wowmock.lua")
    CaptureChat()
    -- Reset puts every global back as the mock made it, the mock's English
    -- GetLocale among them; under --locale the client's language is part
    -- of the fresh client, so it goes back on after every Reset, the ones
    -- a file makes itself included.
    local reset = mock.Reset
    function mock.Reset()
        reset()
        if locale then _G.GetLocale = function() return locale end end
    end

    local failed, ran = {}, 0
    for _, name in ipairs(files) do
        if Wanted(name, only) then
            ran = ran + 1
            mock.Reset()
            said, section = {}, nil
            local before = checks

            if verbose then print("=== " .. name .. ".lua ===") end
            local chunk = assert(loadfile(here .. "/" .. name .. ".lua"))
            guarded, startedAt = name, os.clock()
            debug.sethook(Guard, "", GUARD_STEP)
            local ok, err = xpcall(function() chunk(Context()) end, debug.traceback)
            debug.sethook()
            local count = checks - before

            -- Under another locale an error from the test's own code is the
            -- English expectations' (a match that found nothing), not the addon's.
            if not ok and locale then
                local top = tostring(err):match("^([^:\n]+%.lua):%d+:") or ""
                if top:find("tests/") and not top:find("wowmock") then ok = true end
            end

            if ok then
                print(("  ok    %-16s %4d checks"):format(name, count))
            else
                failed[#failed + 1] = name
                print(("  FAIL  %-16s %4d checks passed first"):format(name, count))
                if not verbose and #said > 0 then
                    print("        last of what the addon printed:")
                    for i = math.max(1, #said - 10), #said do print("          " .. said[i]) end
                end
                print(err)
            end
            -- The file's copy of the addon is garbage once the next Reset
            -- runs; collect now, so the next file starts from a small heap.
            mock.Reset()
            collectgarbage(); collectgarbage()
        end
    end

    if ran == 0 then
        print("no test file matches " .. table.concat(only, ", "))
        os.exit(1)
    end

    if #failed > 0 then
        print(("\n%d OF %d FILES FAILED (%s); %d checks passed")
            :format(#failed, ran, table.concat(failed, ", "), checks))
        os.exit(1)
    end
    if locale then
        print(("\nNO ADDON ERRORS UNDER %s (%d checks held, %d differ from the English)"):format(locale, checks, soft))
        return
    end
    print(("\nALL %d CHECKS PASSED"):format(checks))
end

return H
