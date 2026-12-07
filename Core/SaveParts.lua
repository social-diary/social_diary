-- How full the save file is, part by part (.claude/features/save-room-bar.md).
--
-- The save budget (Core/DB.lua) counts the file's constants at logout as one
-- number. The Memory page's bar shows the same count split into what holds
-- it, so a player can see what their "Keep at most" number costs: the
-- people they know, their road, dungeons and battlegrounds, sessions,
-- imports, and the strangers.
--
-- A part is a group of keys under the diary (the saved root's `data`, or
-- `shared` while the diary is shared), registered here by the file that
-- keeps the store:
--
--   ns.SaveParts.Register(key, group)
--
-- Groups, in the order they are walked: people, road, instances, sessions,
-- imports, strangers. There is no "other" (signed 7 Dec 2026): a key
-- nobody registered, everything in the saved root outside the diary (the
-- settings, and with a shared diary the account's own lists), the root's
-- own keys, and the variable's name all count as people. A diary key's name
-- counts with its store.
--
-- One walk, one set of what was met, as ns.CountConstants keeps it: a
-- string or number is a constant the first time it is met anywhere, and the
-- part being walked then is credited with it. So each part holds only what
-- it adds to the parts before it, and the parts add up to the total
-- exactly. Strangers come last, so theirs is what forgetting every stranger
-- would free: a name or a zone a stranger shares with someone known is the
-- known one's.
--
-- The count is of the file as it will be saved, not of the table in play
-- (save-room-bar.md, "Back on the page, counted as saved"). The two differ
-- in the strangers alone: in play they are a map, `strangers[guid] = line`,
-- two constants each; saved they are pages, about one constant to a
-- thousand of them (Core/Strangers.lua, "Pages"). So the map is never
-- walked, and the strangers part is what the pages will cost instead:
-- ns.Strangers.PageCount() pages, a constant each (a page is one long
-- string, like no other), and the `strangerPages` key once there is a page.
-- Pages a load could not split (RV6) are in `strangerPages` while playing
-- and are walked as themselves; `strangerMe` as itself. So the total is an
-- estimate of the saved file, and equals ns.CountConstants only on a diary
-- as saved (pages, no map): on the table in play it is less by about two
-- constants a stranger. A line no page can take stays in the map when
-- saved, two constants; it is counted as on a page here, one in a thousand
-- -- a damaged line, none on a healthy save.
--
-- Nothing here writes to the diary, and nothing is saved: the count is made
-- when the Memory page opens and kept in memory (Last), until the diary
-- changes or it grows old (Dirty).

local addonName, ns = ...

local SaveParts = {}
ns.SaveParts = SaveParts

local next, type, pcall = next, type, pcall

-- The groups in walk order. The bar draws them in this order too, strangers
-- at the end, nearest the free room they would give back.
local ORDER = { "people", "road", "instances", "sessions", "imports", "strangers" }
SaveParts.ORDER = ORDER

local PLACE = {}
for i, group in ipairs(ORDER) do PLACE[group] = i end

-- Values met per slice of the walk, one slice a frame. A key and its value
-- are two. A diary near the budget is some 600,000 values: thirty frames,
-- a few milliseconds each.
local SLICE = 20000

-- A count older than this is stale (Dirty), though nothing said the diary
-- changed: capture writes all the time without saying so, and a few
-- minutes of it barely moves the bar. Seconds.
local STALE = 300

--------------------------------------------------------------------------
-- The registry
--------------------------------------------------------------------------

local groupOf = {}

-- `key` a key of the diary table, `group` one of ORDER. A key registered
-- twice takes the later group. Core never names a feature: a feature's own
-- store is registered from that feature's files.
function SaveParts.Register(key, group)
    if type(key) ~= "string" or not PLACE[group] then
        error(("SaveParts.Register: %s into %s"):format(tostring(key), tostring(group)), 2)
    end
    groupOf[key] = group
end

-- The diary's own stores (Core/DB.lua's DIARY). People: who the user knows
-- and what is about them. Listed though people is where an unregistered
-- key goes anyway, so the map is all in one place. Left unregistered, and
-- so people as well: journeyRaw (JRN-18, debug only), Dev's parked route
-- while test data stands in for it, and a feature's debug trace (a feature
-- registers its own store from its own files, if it is ever anything else).
for _, key in ipairs({ "diary", "characters", "notes", "persons", "interactions", "sightings",
    "around", "meta", "schema" }) do
    SaveParts.Register(key, "people")
end
-- The user's own route, per character (Core/Journey.lua).
SaveParts.Register("journey", "road")
-- Instance visits (Core/Instances.lua) and battleground matches (Core/Matches.lua).
SaveParts.Register("instances", "instances")
SaveParts.Register("matches", "instances")
SaveParts.Register("sessions", "sessions")
-- What another addon's save brought in (Core/Import/Store.lua).
SaveParts.Register("imports", "imports")
-- The packed strangers and the list of the user's characters their lines
-- name (Core/Strangers.lua). strangerMe only ever grows and stays when
-- every stranger is forgotten, but it is a handful of GUIDs, and it is
-- there for them. The `strangers` map itself is never walked (Begin): what
-- it costs saved is counted as pages (Estimate).
SaveParts.Register("strangers", "strangers")
SaveParts.Register("strangerMe", "strangers")
-- The same strangers as saved, in pages (Core/Strangers.lua, schema 10):
-- in the diary only once a logout has paged them, or on a diary not loaded.
SaveParts.Register("strangerPages", "strangers")
-- What a page held that is no stranger (Core/Strangers.lua): forgetting
-- strangers does not free it, so it is not theirs.
SaveParts.Register("strangerUnread", "people")

--------------------------------------------------------------------------
-- The walk
--------------------------------------------------------------------------
--
-- Its state is module locals, as Core/DB.lua's count keeps its set: the walk
-- makes nothing but the set and its own stack, however many values it
-- passes. Only one walk is ever under way; a second Count joins it.

local met, constants          -- what was met, and how many of it are constants
local queues                  -- [place in ORDER] = the values that start that part
local at, queued              -- the part being walked, and how far into its queue
local stack, keys, depth      -- the tables being walked, the key each stands at
local started, parts          -- constants when the part began; the parts so far
local estimated               -- the pages are counted (Estimate)

local running = false
local walk = 0                -- each walk's number, so an old frame's timer stops
local waiting = {}            -- the callbacks for the walk under way
local last, lastAt, lastChanges

-- Bumped by every change the player makes (SD_DIARY_CHANGED, an import
-- committed or removed). A walk that sees it move starts over.
local changes = 0
local walkChanges

-- One key or value. A table is not walked here but put on the stack, so a
-- walk can stop between any two values and go on in the next frame. The
-- same rules as Core/DB.lua's Met, kept in step with it: a string and a
-- number that print alike are two constants, a number not equal to itself
-- is none, a table is walked once however often it is saved.
local function Meet(v)
    local kind = type(v)
    if kind == "string" then
        if not met[v] then met[v], constants = true, constants + 1 end
    elseif kind == "number" then
        if v == v and not met[v] then met[v], constants = true, constants + 1 end
    elseif kind == "table" and not met[v] then
        met[v] = true
        depth = depth + 1
        stack[depth], keys[depth] = v, nil
    end
end

-- The walk from the top. The saved root and the diary's own keys are read
-- here at once (a few dozen values), sorting the diary's stores into their
-- parts' queues; everything under them is left to Step. The diary is the
-- one InitDB loaded: `shared` in the account's file, `data` in the
-- character's.
local function Begin()
    met, constants = {}, 0
    queues = {}
    for i = 1, #ORDER do queues[i] = {} end
    at, queued = 1, 0
    stack, keys, depth = {}, {}, 0
    started, parts = 0, {}
    estimated = false
    walkChanges = changes

    local root, name = ns.SavedRoot()
    local people = queues[1]
    if type(name) == "string" then people[#people + 1] = name end
    if type(root) ~= "table" then
        if root ~= nil then people[#people + 1] = root end
        return
    end
    -- next, never pairs or an index, as in ns.CountConstants: `characters`
    -- and `sightings` unpack a stranger asked for by GUID, and walked this
    -- way nobody is unpacked. Who is packed is a line in `strangers`, and
    -- that map is passed over whole, its key too: the file holds pages in
    -- its place (Estimate).
    local diary = root[ns.diaryShared and "shared" or "data"]
    if type(diary) ~= "table" then diary = nil end
    met[root] = true
    if diary then met[diary] = true end
    for key, value in next, root do
        people[#people + 1] = key
        if value == diary then
            for k, v in next, diary do
                if k ~= "strangers" then
                    local queue = queues[PLACE[groupOf[k]] or 1]
                    queue[#queue + 1] = k
                    queue[#queue + 1] = v
                end
            end
        else
            people[#people + 1] = value
        end
    end
end

-- What the strangers in the map will cost once a logout pages them, at the
-- end of their part: a constant a page (none is like another, nor like
-- anything else saved), and the key the pages are saved under and their
-- places in it. PageCount
-- walks the lines once, in this slice: a few milliseconds for a hundred
-- thousand strangers, and asks for nobody, so nobody is unpacked.
local function Estimate()
    estimated = true
    local Strangers = ns.Strangers
    local pages = Strangers and Strangers.PageCount and Strangers.PageCount() or 0
    if pages > 0 then
        Meet("strangerPages")
        -- Saved as a list: its places are numbers, counted as ns.CountConstants
        -- counts any list's (most are met already elsewhere).
        for i = 1, pages do Meet(i) end
        constants = constants + pages
    end
end

-- Up to `limit` values further. True once the last part is done.
local function Step(limit)
    local done = 0
    while done < limit do
        if depth > 0 then
            local t = stack[depth]
            local key, value = next(t, keys[depth])
            if key == nil then
                stack[depth], keys[depth] = nil, nil
                depth = depth - 1
            else
                keys[depth] = key
                Meet(key)
                Meet(value)
                done = done + 2
            end
        else
            local queue = queues[at]
            if queued < #queue then
                queued = queued + 1
                Meet(queue[queued])
                done = done + 1
            elseif ORDER[at] == "strangers" and not estimated then
                Estimate()
                done = done + 1
            else
                -- The part is done: what it added since it began is its own.
                parts[ORDER[at]] = constants - started
                started = constants
                if at == #ORDER then return true end
                at, queued = at + 1, 0
            end
        end
    end
    return false
end

local function Walk(limit, fresh)
    if fresh then Begin() end
    return Step(limit)
end

-- The walk is over: the set goes (it holds every string in the diary), the
-- result is kept, and everyone waiting hears, once each. An error in one
-- callback does not keep it from the others.
local function Finish(result, err)
    running = false
    met, queues, stack, keys = nil, nil, nil, nil
    if result then
        last, lastAt, lastChanges = result, ns.Now(), walkChanges
    elseif err and geterrorhandler then
        geterrorhandler()(err)
    end
    local callbacks = waiting
    waiting = {}
    for i = 1, #callbacks do
        local ok, why = pcall(callbacks[i], result)
        if not ok and geterrorhandler then geterrorhandler()(why) end
    end
end

-- One slice, `limit` values, of the walk under way. Returns the result
-- when this slice finished the walk.
--
-- The diary may change between two slices, and the walk is made for that:
--   - The player changed it (a delete on the settings page, the entry
--     form, an import): `changes` moved, and the walk starts over from the
--     top with a new set, since a store it is halfway through may be gone
--     or replaced.
--   - Capture wrote to it, as it does all the time and without a word: a
--     new value in a table already walked is not counted, one taken out of
--     a table not yet walked is not either. The count is as of a moment
--     somewhere inside the walk, a few values either way of a total in the
--     hundred thousands. A table that grew while the walk stood inside it
--     may hand over a key twice or skip one (next's order may change); the
--     set keeps a twice-met one from counting twice.
--   - next refuses to go on from a key that was taken out of its table and
--     swept since ("invalid key to 'next'"). Then the rest cannot be
--     trusted, and the whole walk is made again at once, in this frame, as
--     ns.CountConstants makes it at logout: one longer frame, but a count
--     nothing changed under. Only if that fails too (it cannot, short of a
--     bug) is the walk given up, with nil to the callbacks.
local function Run(limit)
    local ok, finished = pcall(Walk, limit, changes ~= walkChanges)
    if not ok then
        ok, finished = pcall(Walk, math.huge, true)
        if not ok then
            Finish(nil, finished)
            return nil
        end
    end
    if finished then
        local total = 0
        for i = 1, #ORDER do total = total + parts[ORDER[i]] end
        local result = { total = total, budget = ns.CONSTANT_BUDGET, parts = parts }
        Finish(result)
        return result
    end
end

local function Tick(number)
    if not running or number ~= walk then return end
    Run(SLICE)
    if running and number == walk then
        ns.After(0, function() Tick(number) end)
    end
end

--------------------------------------------------------------------------
-- Asking
--------------------------------------------------------------------------

-- Counts the saved root spread over frames, and calls done(result) once,
-- never before Count returns:
--
--   result = { total = n, budget = ns.CONSTANT_BUDGET,
--              parts = { people = n, road = n, instances = n,
--                        sessions = n, imports = n, strangers = n } }
--
-- sum(parts) == total. total estimates the file as it will be saved, the
-- strangers as pages (the header): ns.CountConstants(ns.SavedRoot()) on a
-- diary as saved, not on the map in play. The same table goes to every callback and is kept as
-- Last: read it, don't change it. A second Count while one is under way
-- joins it (both callbacks fire, one walk). nil to the callbacks only if
-- the walk failed outright, which is reported as an error.
function SaveParts.Count(done)
    if type(done) == "function" then waiting[#waiting + 1] = done end
    if running then return end
    running = true
    walk = walk + 1
    -- Begun by the first slice, next frame (Run sees the walk's changes
    -- behind and starts it), as CountNow's is.
    walkChanges = changes - 1
    local number = walk
    ns.After(0, function() Tick(number) end)
end

-- The same walk, all of it now, for the tests (and anyone who cannot wait
-- a frame). With a walk under way, that walk is finished now instead, and
-- its callbacks fire. Returns the result (nil only if the walk failed).
function SaveParts.CountNow()
    if not running then
        running = true
        walk = walk + 1
        walkChanges = changes - 1    -- Run begins it
    end
    return Run(math.huge)
end

-- The last count, or nil before the first. Kept until the next one.
function SaveParts.Last()
    return last
end

-- Whether Last is out of date: there is none, the player changed the diary
-- since its walk began, or it is older than STALE. The Memory page counts
-- again on opening only then.
function SaveParts.Dirty()
    if not last or lastChanges ~= changes then return true end
    return ns.Now() - lastAt >= STALE
end

-- The diary changed in a way no message says: Last is stale from here
-- (Dirty), and a walk under way starts over at its next slice. Settings >
-- Memory calls it after a prune: lowering "Keep at most" or "Forget after"
-- runs ns.Characters.Prune, which forgets strangers at once (Strangers.Limit)
-- without SD_DIARY_CHANGED, and the bar would go on showing them.
function SaveParts.Changed()
    changes = changes + 1
end

local function Changed() SaveParts.Changed() end
ns.On("SD_DIARY_CHANGED", Changed)
ns.On("SD_IMPORT_CHANGED", Changed)
