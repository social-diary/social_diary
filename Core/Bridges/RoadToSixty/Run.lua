-- Road to Sixty import: the run (.claude/features/rt60-import.md, "The
-- flow" and "Interfaces"). The only one of the import's files that touches
-- the client: RT60's saved globals, the map calls, combat, a frame to work
-- a slice of each frame on.
--
--   ns.RT60.Available()   RT60's account file is loaded (RoadToSixtyDB)
--   ns.RT60.Characters()  the journeys that can be imported: { { guid, name,
--                         class, level, events, people, journeyId, current,
--                         newer (a layout Read doesn't know: Start refuses it) } },
--                         the character logged in first
--   ns.RT60.Start(choice, callbacks)  choice a source GUID (it fills the
--                         character logged in) or "all" (each journey onto
--                         its own character; only while the diary is
--                         shared). callbacks { progress(fraction, stage),
--                         done(counts), failed(reason) }. Returns true when
--                         it started.
--   ns.RT60.Running(), ns.RT60.Cancel()
--
-- Stages (what the settings page words): "read", "convert", "commit".
-- Reasons: "combat" (refused in a fight), "cancelled" (Cancel), "unavailable"
-- (RT60 not loaded, or the import store missing), "running" (one already
-- going), "notShared" ("all" without the shared diary), "unknown" (no such
-- journey), "newer" (saved by a newer RT60 layout than Read knows), "error"
-- (something broke; the error goes to the error frame),
-- or the store's own reason from Import.Commit. Running() is already false
-- when done or failed is called.
--
-- RT60 is read where it is, never loaded: a disabled RT60 would run half
-- set up (the mechanics report). Optional, so `## OptionalDeps: RoadToSixty`
-- puts its file first when it is on. Nothing RT60 saved is written.
--
-- The work runs in a coroutine, about BUDGET ms a frame, and stops for
-- fights: refused while in combat, paused from PLAYER_REGEN_DISABLED until
-- combat is over. Everything is built off to the side (Convert's bundle)
-- and written once at the end, through ns.Import.Commit, out of combat.
-- Nothing here is a protected call or touches a secure frame.

local addonName, ns = ...

local RT60 = ns.RT60 or {}
ns.RT60 = RT60
local Read = RT60.Read

-- Milliseconds of work a frame: enough that a level-60 journey is read in
-- under a minute, little enough that no frame is felt.
local BUDGET = 6

local state     -- the run going on: { co, callbacks, paused, frame }
local frame

--------------------------------------------------------------------------
-- What RT60 has
--------------------------------------------------------------------------

local function DB()
    local db = _G.RoadToSixtyDB
    if type(db) == "table" and type(db.roster) == "table" then return db end
    return nil
end

local function CharDB()
    local char = _G.RoadToSixtyCharDB
    return type(char) == "table" and char or nil
end

function RT60.Available()
    return DB() ~= nil
end

-- The current character's name when RT60's roster has none for it yet.
local function OwnName(guid)
    local own = ns.OwnCharacters and ns.OwnCharacters()[guid]
    if own and own.first then return ns.JoinName(own.first, own.surname) end
    return nil
end

-- Read once a load: the hint and the settings page ask often, and RT60's
-- account file is the same table all session. Read again if RT60's tables
-- are other ones (a test), the live journey grew (its event count is
-- listed), or the character logged in is another.
--
-- Start reads afresh (`fresh`) and leaves its read here: the cache is for
-- speed, and only the list the page shows needs it. What Start imports is
-- whatever RT60's tables hold at that moment, a roster entry or journeyId
-- changed since (an alt's copy added, /rts reset) included (29 Nov 2026).
local cache

local function Entries(fresh)
    local db = DB()
    if not db then return {} end
    local char = CharDB()
    local count = char and type(char.events) == "table" and #char.events or 0
    if not fresh and cache and cache.db == db and cache.char == char and cache.count == count and cache.me == ns.ownGUID then
        return cache.list
    end
    -- Another addon's saved tables: a copy odd past what Roster checks
    -- lists nothing rather than break the page asking (the hint, Settings).
    local ok, list = pcall(Read.Roster, db, char, ns.ownGUID)
    if not ok or type(list) ~= "table" then list = {} end
    for _, entry in ipairs(list) do
        if not entry.name then entry.name = OwnName(entry.guid) end
    end
    cache = { db = db, char = char, count = count, me = ns.ownGUID, list = list }
    return list
end

function RT60.Characters()
    local out = {}
    for _, e in ipairs(Entries()) do
        out[#out + 1] = { guid = e.guid, name = e.name, class = e.class, level = e.level, events = e.events,
            people = e.people, journeyId = e.journeyId, current = e.current, newer = e.newer }
    end
    return out
end

function RT60.Running()
    return state ~= nil
end

--------------------------------------------------------------------------
-- The client's maps, for Convert
--------------------------------------------------------------------------

local function Plain(v)
    return ns.Plain(v)
end

-- The map tree is the client's static data, so what each map is (its zone,
-- a place or a continent, a city) is asked once a run, not once a tick:
-- the route replay places a point every few seconds, standing still too,
-- which came to about a million client calls for a level-53 journey
-- (review, 29 Nov 2026). Emptied when a run starts (ClearMaps), so a city
-- list changed between runs counts.
local zoneOf, placeOf, cityOf = {}, {}, {}
local lastAsked = {}   -- the last ToMap asked: { c, x, y, zone, mx, my }

local function ClearMaps()
    wipe(zoneOf)
    wipe(placeOf)
    wipe(cityOf)
    wipe(lastAsked)
end

local function ZoneOf(mapID)
    if type(mapID) ~= "number" then return nil end
    local zone = zoneOf[mapID]
    if zone == nil then
        zone = ns.ZoneOf(mapID) or false
        zoneOf[mapID] = zone
    end
    return zone or nil
end

-- RT60's world position (yards, as C_Map.GetWorldPosFromMapPos gave it) on
-- the zone map Your Diary draws: the client's best map for it, moved onto
-- its zone when that is smaller (ns.ZoneOf). nil where no zone holds it (at
-- sea, a continent's edge). Guarded: the client must confirm these calls
-- read RT60's positions back (the probe in the report).
local function Place(c, x, y)
    if not (C_Map and C_Map.GetMapPosFromWorldPos and CreateVector2D) then return nil end
    local world = CreateVector2D(x, y)
    local ok, mapID, pos = pcall(C_Map.GetMapPosFromWorldPos, c, world)
    mapID = ok and Plain(mapID) or nil
    if type(mapID) ~= "number" then return nil end
    local zone = ZoneOf(mapID)
    -- Without a map to place it on, the client answers with the continent
    -- (1414, 1415), never the zone (probe on Forever, 29 Nov 2026): the
    -- zone is the one the continent's map has at that spot.
    if not zone and C_Map.GetMapInfoAtPosition and pos and not ns.IsSecret(pos) and pos.GetXY then
        local cx, cy = pos:GetXY()
        cx, cy = Plain(cx), Plain(cy)
        if type(cx) == "number" and type(cy) == "number" then
            local got, info = pcall(C_Map.GetMapInfoAtPosition, mapID, cx, cy)
            local child = got and type(info) == "table" and Plain(info.mapID) or nil
            zone = type(child) == "number" and ZoneOf(child) or nil
        end
    end
    if not zone then return nil end
    if zone ~= mapID then
        ok, mapID, pos = pcall(C_Map.GetMapPosFromWorldPos, c, world, zone)
        if not ok then return nil end
    end
    if not pos or ns.IsSecret(pos) or not pos.GetXY then return nil end
    local mx, my = pos:GetXY()
    mx, my = Plain(mx), Plain(my)
    if type(mx) ~= "number" or type(my) ~= "number" then return nil end
    -- Far off the zone's square is another zone's ground the client gave
    -- the wrong map for: no place.
    if mx < -0.05 or mx > 1.05 or my < -0.05 or my > 1.05 then return nil end
    return zone, mx, my
end

-- Place, but the same point twice in a row is answered from the last
-- call: a player standing still (Convert's `hold`) costs nothing. Exact,
-- not a grid: a cell near a zone line would file one side on the other's
-- map.
local function ToMap(c, x, y)
    local m = lastAsked
    if m.c == c and m.x == x and m.y == y then return m.zone, m.mx, m.my end
    local zone, mx, my = Place(c, x, y)
    m.c, m.x, m.y, m.zone, m.mx, m.my = c, x, y, zone, mx, my
    return zone, mx, my
end

local names = {}
local function MapName(mapID)
    local name = names[mapID]
    if name == nil then
        local info = C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(mapID)
        name = info and Plain(info.name)
        names[mapID] = type(name) == "string" and name ~= "" and name or false
    end
    return names[mapID] or nil
end

-- RT60's own tidy: a "zone" event for a continent is none.
local function IsPlace(mapID)
    if type(mapID) ~= "number" then return false end
    local known = placeOf[mapID]
    if known ~= nil then return known end
    local info = C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(mapID)
    local kind = info and Plain(info.mapType)
    local continent = Enum and Enum.UIMapType and Enum.UIMapType.Continent or 2
    known = not (type(kind) == "number" and kind <= continent)
    placeOf[mapID] = known
    return known
end

-- A city as Core/Location.lua's ns.City counts one, by its map.
local function IsCity(mapID)
    local cities = ns.db and ns.db.settings and ns.db.settings.cities
    if type(cities) ~= "table" or type(mapID) ~= "number" then return false end
    local known = cityOf[mapID]
    if known ~= nil then return known end
    known = false
    local at = mapID
    for _ = 1, 4 do
        if type(at) ~= "number" then break end
        if cities[at] then
            known = true
            break
        end
        at = ns.MapParent(at)
    end
    cityOf[mapID] = known
    return known
end

-- The professions of the character logged in, by name: only its own
-- journey's caps can be given their skill line.
local function SkillLines()
    local lines = {}
    if not (GetProfessions and GetProfessionInfo) then return lines end
    for _, index in pairs({ GetProfessions() }) do
        local name, _, _, _, _, _, line = GetProfessionInfo(index)
        name, line = Plain(name), Plain(line)
        if type(name) == "string" and type(line) == "number" then lines[name] = line end
    end
    return lines
end

--------------------------------------------------------------------------
-- The run
--------------------------------------------------------------------------

local function Finish(callback, ...)
    local cb = state and state.callbacks
    state = nil
    if frame then frame:SetScript("OnUpdate", nil) end
    local fn = cb and cb[callback]
    if fn then fn(...) end
end

-- Puts back what this run's commits replaced, newest first, so a failed
-- run leaves the diary exactly as before: each Commit hands back an undo
-- handle (ns.Import.Undo restores what it replaced, an earlier import of
-- the same journey included). Without one (a store without Undo), the
-- journey is removed, which loses such an earlier import.
local function Rollback()
    local done = state and state.committed
    if not done then return end
    for i = #done, 1, -1 do
        local c = done[i]
        if c.handle ~= nil and ns.Import.Undo then
            ns.Import.Undo(c.handle)
        else
            ns.Import.Remove(c.journeyId)
        end
    end
    state.committed = {}
end

local function Fail(reason)
    Rollback()
    Finish("failed", reason)
end

local function InCombat()
    return InCombatLockdown and InCombatLockdown() == true
end

local sliceStart = 0
local function Step()
    if debugprofilestop() - sliceStart > BUDGET then coroutine.yield() end
end

local function Progress(fraction, stage)
    local cb = state and state.callbacks
    if cb and cb.progress then cb.progress(fraction, stage) end
end

-- The jobs for `choice`: { entry, me } each, or nil and a reason.
local function Jobs(choice)
    local entries = Entries(true)
    local jobs = {}
    if choice == "all" then
        if not ns.diaryShared then return nil, "notShared" end
        for _, entry in ipairs(entries) do jobs[#jobs + 1] = { entry = entry, me = entry.guid } end
    else
        for _, entry in ipairs(entries) do
            if entry.guid == choice then jobs[1] = { entry = entry, me = ns.ownGUID } end
        end
    end
    if #jobs == 0 then return nil, "unknown" end
    -- A layout newer than RT60 1.20.13's may mean what Read doesn't know.
    for _, job in ipairs(jobs) do
        if Read.Newer(job.entry.journey) then return nil, "newer" end
    end
    return jobs
end

-- What Convert counts as route `j`'s own: `j` without what an earlier
-- import of this same journey wrote there (its segment and sitting lines,
-- as the store keeps them on the run, and its levels), which a re-import
-- replaces. Another journey's import stays: that is the character's now.
-- A view of the fields Convert reads (segments, sittings, levels); the
-- route itself is not changed.
local function Own(j, journeyId)
    if type(j) ~= "table" then return nil end
    local run = ns.Import and ns.Import.Run and ns.Import.Run(journeyId)
    if not run then return j end
    local tag = "rt60:" .. tostring(journeyId)
    local lines = type(run.segments) == "table" and run.segments or {}
    local sat = type(run.sittings) == "table" and run.sittings or {}
    local view = { segments = {}, levels = {} }
    for _, seg in ipairs(type(j.segments) == "table" and j.segments or {}) do
        local line = type(seg) == "string" and seg or ns.Journey.Pack(seg)
        if not lines[line] then view.segments[#view.segments + 1] = seg end
    end
    if type(j.sittings) == "table" then
        view.sittings = {}
        for _, line in ipairs(j.sittings) do
            if not sat[line] then view.sittings[#view.sittings + 1] = line end
        end
    end
    for n, rec in pairs(type(j.levels) == "table" and j.levels or {}) do
        if not (type(rec) == "table" and rec.imported == tag) then view.levels[n] = rec end
    end
    -- The chains' finales and starts and the upgrades: Convert leaves out
    -- what the target has of its own.
    for _, name in ipairs({ "finales", "upgrades" }) do
        view[name] = {}
        for _, rec in ipairs(type(j[name]) == "table" and j[name] or {}) do
            if not (type(rec) == "table" and rec.imported == tag) then view[name][#view[name] + 1] = rec end
        end
    end
    view.chainStarts = {}
    for q, rec in pairs(type(j.chainStarts) == "table" and j.chainStarts or {}) do
        if not (type(rec) == "table" and rec.imported == tag) then view.chainStarts[q] = rec end
    end
    return view
end

--------------------------------------------------------------------------
-- What the features hand the import
--------------------------------------------------------------------------

-- A route list's `import` (Journey.RegisterList's spec): what the feature
-- that keeps the list gives the import, by the list's name, so nothing
-- here names a feature. nil where none was given: that part is skipped.
local function Hook(list)
    local spec = ns.Journey and ns.Journey.LISTS and ns.Journey.LISTS[list]
    return type(spec) == "table" and type(spec.import) == "table" and spec.import or nil
end

--------------------------------------------------------------------------
-- Items, loaded before Convert asks
--------------------------------------------------------------------------

-- How long the client gets to load an item asked for: ITEM_WAIT
-- milliseconds on Run's own clock (debugprofilestop, as the budget), or
-- ITEM_TRIES looks a frame apart, whichever ends first. One it has not
-- loaded by then is left out (its gear change is no upgrade). Each item
-- has its own wait, from when it was asked for; they are asked for all at
-- once, so the whole wait is about one item's.
local ITEM_WAIT, ITEM_TRIES = 10000, 300

local function ItemID(str)
    return type(str) == "string" and tonumber(str:match("item:(%d+)")) or nil
end

-- What Convert wants of an item string, or nil while the client does not
-- have it: { link, quality, ilvl, equipLoc, classID, subclassID }, the
-- calls the upgrades' capture already makes. Without C_Item.GetItemInfo,
-- the name and quality by the item's ID (GetItemNameByID,
-- GetItemQualityByID, as Core/Custom.lua asks them), the link made in the
-- client's own form ("|cnIQ<quality>:|H<item string>|h[<name>]|h|r", as
-- RT60's loot lines hold it).
local function ReadItem(str)
    local C = C_Item
    if not C then return nil end
    local link, quality, level, equipLoc, classID, subclassID
    if C.GetItemInfo then
        local ok, _, l, q, lv, _, _, _, _, loc, _, _, cls, sub = pcall(C.GetItemInfo, str)
        if ok then link, quality, level, equipLoc, classID, subclassID = l, q, lv, loc, cls, sub end
    elseif C.GetItemNameByID and C.GetItemQualityByID then
        local id = ItemID(str)
        local okName, name = pcall(C.GetItemNameByID, id)
        local okQuality, q = pcall(C.GetItemQualityByID, id)
        name, q = okName and Plain(name) or nil, okQuality and Plain(q) or nil
        if type(name) == "string" and name ~= "" and type(q) == "number" then
            link, quality = ("|cnIQ%d:|H%s|h[%s]|h|r"):format(q, str, name), q
        end
    end
    link, quality = Plain(link), Plain(quality)
    if type(link) ~= "string" or type(quality) ~= "number" then return nil end
    local ilvl
    if C.GetDetailedItemLevelInfo then
        local got, detailed = pcall(C.GetDetailedItemLevelInfo, link)
        ilvl = got and Plain(detailed) or nil
    end
    if not (type(ilvl) == "number" and ilvl > 0) then ilvl = Plain(level) end
    equipLoc, classID, subclassID = Plain(equipLoc), Plain(classID), Plain(subclassID)
    if type(equipLoc) ~= "string" and C.GetItemInfoInstant then
        local got, _, _, _, loc, _, cls, sub = pcall(C.GetItemInfoInstant, ItemID(str))
        if got then equipLoc, classID, subclassID = Plain(loc), Plain(cls), Plain(sub) end
    end
    return { link = link, quality = quality, ilvl = type(ilvl) == "number" and ilvl > 0 and ilvl or nil,
        equipLoc = type(equipLoc) == "string" and equipLoc or nil,
        classID = type(classID) == "number" and classID or nil,
        subclassID = type(subclassID) == "number" and subclassID or nil }
end

-- Every item string the jobs' gear changes and level snapshots name,
-- asked of the client and waited for (yielding a frame at a time, up to
-- ITEM_WAIT), progress going from 0 to `share`. Returns Convert's
-- item(itemString).
local function Items(jobs, share)
    local wanted, list = {}, {}
    local function Want(str)
        if type(str) == "string" and not wanted[str] and ItemID(str) then
            wanted[str] = true
            list[#list + 1] = str
        end
    end
    for _, job in ipairs(jobs) do
        local journey = job.entry.journey
        for i, e in ipairs(type(journey.events) == "table" and journey.events or {}) do
            if type(e) == "table" and e[2] == "eq" then Want(e[8]) end
            if i % 500 == 0 then Step() end
        end
        for _, snap in pairs(type(journey.levels) == "table" and journey.levels or {}) do
            if type(snap) == "table" and type(snap.links) == "table" then
                for _, str in pairs(snap.links) do Want(str) end
            end
        end
    end

    -- Those already in the cache are read at once; the rest are asked for
    -- and looked at again each frame, each until it loads or its wait is up.
    local known, pending = {}, {}
    local C = C_Item
    for i, str in ipairs(list) do
        local info = ReadItem(str)
        if info then
            known[str] = info
        else
            pending[#pending + 1] = { str = str, at = debugprofilestop(), tries = 0 }
            if C and C.RequestLoadItemDataByID then pcall(C.RequestLoadItemDataByID, ItemID(str)) end
        end
        if i % 50 == 0 then Step() end
    end
    local total = #list
    while #pending > 0 do
        coroutine.yield()
        local left = {}
        for i, wait in ipairs(pending) do
            local info = ReadItem(wait.str)
            wait.tries = wait.tries + 1
            if info then
                known[wait.str] = info
            elseif wait.tries < ITEM_TRIES and debugprofilestop() - wait.at < ITEM_WAIT then
                left[#left + 1] = wait
            end
            if i % 50 == 0 then Step() end
        end
        pending = left
        Progress(share * (total - #pending) / math.max(total, 1), "read")
    end
    Progress(share, "read")
    return function(str) return known[str] end
end

-- The user's own characters, never given a sighting: the diary's list of
-- them and every character in RT60's roster (one account's, so the user's).
local function OwnSet()
    local own = {}
    local known = ns.OwnCharacters and ns.OwnCharacters()
    if type(known) == "table" then
        for guid in pairs(known) do own[guid] = true end
    end
    for _, entry in ipairs(Entries()) do own[entry.guid] = true end
    return function(guid) return own[guid] == true end
end

local function Work(jobs)
    local bundles = {}
    local lines = SkillLines()
    local isOwn = OwnSet()
    ClearMaps()
    -- The items first: the upgrades need their quality, slot and level,
    -- which the client has only once it has loaded them.
    local upgrades, finales, deaths = Hook("upgrades"), Hook("finales"), Hook("deaths")
    local ITEMS = 0.05
    local item = upgrades and Items(jobs, ITEMS) or nil
    local chains = finales and finales.chains and finales.chains() or nil
    for i, job in ipairs(jobs) do
        local entry, me = job.entry, job.me
        local from = entry.guid
        -- Converting fills ITEMS to 0.98; the commits the rest.
        local share = (0.98 - ITEMS) / #jobs
        Progress(ITEMS + (i - 1) * share, "read")
        local opts = {
            from = from, me = me, journeyId = entry.journeyId,
            fromName = entry.name, fromClass = entry.class, fromLevel = entry.level,
            addon = entry.journey.addon,
            toMap = ToMap, mapName = MapName, isPlace = IsPlace, isCity = IsCity, isOwn = isOwn,
            skillLine = from == ns.ownGUID and function(name) return lines[name] end or nil,
            step = Step,
            progress = function(f, stage) Progress(ITEMS + (i - 1 + f) * share, stage) end,
            dungeons = ns.Dungeons, chains = chains, upgrades = upgrades, item = item,
            -- The target's own records of a creature, by its exact name.
            findCreature = ns.CreatureNames and ns.CreatureNames.Find and function(name)
                local j = ns.db.journey and ns.db.journey[me]
                if not j then return nil end
                return ns.CreatureNames.Find(j, name)
            end or nil,
        }
        if from == me then
            -- The same character: only what came before its diary began.
            local begun = ns.db.meta.begun and ns.db.meta.begun[me]
            opts.cutoff = type(begun) == "table" and begun.time or nil
        else
            -- Another character's journey: the route only where this one
            -- has none of its own, and its visits list this one.
            opts.target = Own(ns.db.journey and ns.db.journey[me], entry.journeyId)
            opts.meName = OwnName(me)
            if me == ns.ownGUID and UnitClass then opts.meClass = ns.Plain(select(2, UnitClass("player"))) end
            -- Its groups and runs only before its own diary began: what is
            -- later the diary recorded as that character's already.
            local begun = ns.db.meta.begun and ns.db.meta.begun[from]
            opts.groupsBefore = type(begun) == "table" and type(begun.time) == "number" and begun.time or nil
        end
        bundles[#bundles + 1] = RT60.Convert(entry.journey, opts)
    end

    -- Written at the end, out of combat, one journey a frame. What was
    -- written is noted, so a failure (or Cancel) after some of them takes
    -- those out again (Rollback): failed means nothing came in.
    local total = {}
    for i, bundle in ipairs(bundles) do
        coroutine.yield()
        while InCombat() do coroutine.yield() end
        Progress(0.98 + 0.02 * (i - 1) / #bundles, "commit")
        local run = state
        local counts, handle = ns.Import.Commit(bundle)
        if not counts then return nil, handle or "error" end
        -- Cancelled while this bundle was being written (a Forget inside
        -- the commit cancels): the rollback has run without it, so it is
        -- taken out here. Compared with the run, not nil, in case another
        -- import began meanwhile.
        if state ~= run then
            if handle ~= nil and ns.Import.Undo then ns.Import.Undo(handle) else ns.Import.Remove(bundle.journeyId) end
            return nil, "cancelled"
        end
        state.committed[#state.committed + 1] = { journeyId = bundle.journeyId, handle = handle }
        for key, n in pairs(counts) do
            if type(n) == "number" then total[key] = (total[key] or 0) + n end
        end
    end
    -- Everything is in: the imported deaths whose creature is known and not
    -- yet drawn are looked up, as a live death's is (the deaths' `import`).
    if deaths and deaths.lookUp then
        for _, bundle in ipairs(bundles) do
            local j = ns.db.journey and ns.db.journey[bundle.me]
            local tag = "rt60:" .. tostring(bundle.journeyId)
            for _, rec in ipairs(j and type(j.deaths) == "table" and j.deaths or {}) do
                if type(rec) == "table" and rec.imported == tag and rec.npcID and not rec.display then
                    deaths.lookUp(rec)
                end
            end
        end
    end
    return total
end

local function OnUpdate()
    if not state or state.paused or InCombat() then return end
    sliceStart = debugprofilestop()
    local run = state
    local ok, counts, reason = coroutine.resume(run.co)
    -- Cancelled from inside the slice (Cancel already reported it): the
    -- run is over, whatever the coroutine returned.
    if state ~= run then return end
    if not ok then
        if geterrorhandler then geterrorhandler()(counts) end
        return Fail("error")
    end
    if coroutine.status(state.co) == "dead" then
        if counts then
            Finish("done", counts)
        else
            Fail(reason or "error")
        end
    end
end

function RT60.Start(choice, callbacks)
    callbacks = callbacks or {}
    local function Refuse(reason)
        if callbacks.failed then callbacks.failed(reason) end
        return false
    end
    if state then return Refuse("running") end
    if not RT60.Available() or not (ns.Import and ns.Import.Commit) then return Refuse("unavailable") end
    if InCombat() then return Refuse("combat") end
    local jobs, why = Jobs(choice)
    if not jobs then return Refuse(why) end

    frame = frame or CreateFrame("Frame")
    state = { callbacks = callbacks, committed = {}, co = coroutine.create(function() return Work(jobs) end) }
    frame:SetScript("OnUpdate", OnUpdate)
    Progress(0, "read")
    return true
end

function RT60.Cancel()
    if not state then return end
    Fail("cancelled")
end

-- A fight pauses the work; the frame carries on once it is over.
ns.On("PLAYER_REGEN_DISABLED", function()
    if state then state.paused = true end
end)
ns.On("PLAYER_REGEN_ENABLED", function()
    if state then state.paused = false end
end)
