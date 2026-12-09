-- Strangers packed, a line each (Core/Strangers.lua): a line says exactly what
-- the tables said, nothing a reader asks comes out differently for it, the
-- diary survives a logout and a login as text, and a diary saved before
-- there were lines is taken over whole.

local T = ...
local mock, F = T.mock, T.F
local Section, Check, Eq = T.Section, T.Check, T.Eq
local DAY, HOUR = T.DAY, 3600
local ns = T.Boot()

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

local ME = F.SELF.guid
local ALT = "Player-4707-0ABCDEF2"

--------------------------------------------------------------------------
Section("a line says what the tables said")

local ToLine, FromLine = ns._test.StrangerToLine, ns._test.StrangerFromLine
local T0 = 1795296088

-- A field a variant leaves out.
local NONE = {}

local function Record(guid, more)
    local record = { guid = guid, firstSeen = T0, lastSeen = T0 + 7200, faction = "Horde", level = 26,
        class = "MAGE", classID = 8, race = "Troll", raceID = 8, sex = 2,
        names = { { first = "Aldren", surname = "Voss", firstSeen = T0, lastSeen = T0 + 7200 } } }
    for key, value in pairs(more or {}) do
        if value == NONE then record[key] = nil else record[key] = value end
    end
    return record
end

local function Row(more)
    local row = { time = T0, me = ME, level = 26, mapID = 1412, x = 0.421, y = 0.616, subZone = "Bloodhoof Village",
        src = "plate" }
    for key, value in pairs(more or {}) do
        if value == NONE then row[key] = nil else row[key] = value end
    end
    return row
end

local G = "Player-4620-00C0FFEE"

local function Round(what, record, rows)
    local hands = {}
    local line = ToLine(G, record, rows, hands)
    Check(type(line) == "string", what .. ": not packed")
    local back, backRows = FromLine(G, line, hands)
    Same(record, back, what .. ": the record")
    Same(rows, backRows, what .. ": the rows")
    return line
end

local plain = Round("someone seen once", Record(G), { Row() })
Check(#plain < 100, "a stranger seen once takes more than a hundred bytes: " .. #plain)
Check(not plain:find(G, 1, true) and not plain:find(ME, 1, true), "a GUID is spelled out in the line")

Round("never sighted", Record(G), nil)
Round("several rows", Record(G), {
    Row(),
    Row({ time = T0 + 4000, last = T0 + 4900, hostile = true, mapID = 1413, subZone = NONE, me = ALT }),
    Row({ time = T0 + 9000, mapID = NONE, x = NONE, y = NONE, zone = "The Deeprun",
        level = NONE, src = "whistle" }),
    Row({ time = T0 + 90000, x = 0, y = 1, src = "emote", last = T0 + 90001 }),
})
Round("a row from before they were first seen", Record(G), { Row({ time = T0 - 3 }) })
Round("names over time", Record(G, { names = {
    { first = "Aldren", surname = "Voss", firstSeen = T0, lastSeen = T0 + 100 },
    { first = "Aldren", firstSeen = T0 + 200, lastSeen = T0 + 7200 },
} }), { Row() })
Round("no name yet", Record(G, { names = {} }), { Row() })
Round("tokens their ids do not say", Record(G, { class = "TINKER", classID = 8, race = "Troll", raceID = 99 }), { Row() })
Round("an id alone, a token alone", Record(G, { class = NONE, race = "Troll", raceID = NONE }), nil)
Round("nothing read but the name", Record(G, { faction = NONE, level = NONE, class = NONE,
    classID = NONE, race = NONE, raceID = NONE, sex = NONE }), nil)
Round("words with the line's own marks in them", Record(G, { faction = "A", guild = "Ash; Oak, Elm/Yew: 100% = more!",
    names = { { first = "Él=an", surname = "D'Or,", firstSeen = T0, lastSeen = T0 + 7200 } } }),
    { Row({ subZone = "Thoradin's Wall; east/west", zone = "A:B", src = "p" }) })
Round("a summary", Record(G, { sightingSummary = { first = T0 - 40 * DAY, last = T0 - 31 * DAY, count = 7, levelMin = 12,
    levelMax = 26, hostile = 2, days = 4, lastDay = T0 - 31 * DAY - 500, zones = { [1412] = 5, ["The Deeprun"] = 2 } } }),
    { Row() })
Round("a summary of nothing", Record(G, { sightingSummary = {} }), nil)
-- A battleground board's row (Capture/Matches.lua BoardSightings, 30 Nov
-- 2026): the zone alone, no map id, no place, no subzone, no level; on
-- the other side; src "board". Beside a nameplate's row, both kept.
Round("a board's row", Record(G), {
    Row(),
    Row({ time = T0 + 5400, mapID = NONE, x = NONE, y = NONE, subZone = NONE, level = NONE,
        zone = "Arathi Basin", hostile = true, src = "board" }),
})
Round("a board's row alone", Record(G), { Row({ mapID = NONE, x = NONE, y = NONE, subZone = NONE, level = NONE,
    zone = "Warsong Gulch", hostile = true, src = "board" }) })

-- What a line cannot say exactly is not written, and stays a table.
local function Refused(what, record, rows)
    Eq(ToLine(G, record, rows, {}), nil, what .. " was packed")
end
Refused("a field the line does not know", Record(G, { seen = { time = T0 } }), nil)
Refused("one of the user's own", Record(G, { isSelf = true }), nil)
Refused("a row's field it does not know", Record(G), { Row({ note = "x" }) })
Refused("a position finer than a thousandth", Record(G), { Row({ x = 0.42137 }) })
Refused("a time that is not whole", Record(G, { lastSeen = T0 + 0.5 }), nil)
Refused("an empty word", Record(G, { guild = "" }), nil)
Refused("an empty list of rows", Record(G), {})
Refused("a row without its character", Record(G), { Row({ me = NONE }) })
Refused("a record under another key", Record("Player-4620-00C0FFEF"), nil)
Refused("a summary with a field it does not know", Record(G, { sightingSummary = { count = 1, note = 2 } }), nil)

--------------------------------------------------------------------------
Section("nothing a reader asks comes out differently")

local MULGORE = { mapID = 1412, x = 0.421, y = 0.616, zone = "Mulgore", subZone = "Bloodhoof Village" }
local BARRENS = { mapID = 1413, x = 0.5, y = 0.31, zone = "The Barrens" }
local DEEPRUN = { zone = "The Deeprun" }

local P = {
    once = "Player-4620-00D00001", often = "Player-4620-00D00002", thrice = "Player-4620-00D00003",
    namesake = "Player-4620-00D00004", unseen = "Player-4620-00D00005", old = "Player-4620-00D00006",
    regular = "Player-4620-00D00007", nomap = "Player-4620-00D00008",
    friend = "Player-4620-00D00009", trader = "Player-4620-00D0000A", alt = ALT,
}

-- The same people either way; `packed` packs every stranger before each
-- question, so each answer has to come through the lines.
local function World(packed)
    mock.Reset()
    local ns = T.Boot()
    local now = mock.now
    local function Meet(guid, first, surname, at, more)
        local info = { first = first, surname = surname, class = "MAGE", classID = 8, race = "Troll", raceID = 8,
            faction = "Horde", sex = 2, level = 20, time = at }
        for key, value in pairs(more or {}) do info[key] = value end
        ns.Characters.Observe(guid, info)
    end
    local function See(guid, at, where, data)
        data = data or {}
        data.source = data.source or "plate"
        data.level = data.level or 20
        ns.Sightings.Record(guid, data, where or MULGORE, at)
    end

    Meet(P.once, "Aldren", "Voss", now - 2 * DAY - 5 * HOUR)
    See(P.once, now - 2 * DAY - 5 * HOUR)

    Meet(P.often, "Berit", "Okane", now - 20 * DAY, { guild = "Ash and Oak" })
    See(P.often, now - 20 * DAY)
    See(P.often, now - 10 * DAY, BARRENS, { hostile = true, source = "target" })
    See(P.often, now - DAY - 700)
    See(P.often, now - DAY, nil, { level = 21 })

    Meet(P.thrice, "Corin", "Hale", now - 3 * DAY)
    See(P.thrice, now - 3 * DAY)
    See(P.thrice, now - 3 * DAY + 2 * HOUR)
    See(P.thrice, now - 3 * DAY + 5 * HOUR, BARRENS, { source = "mouse" })

    Meet(P.namesake, "Aldren", "Mire", now - 4 * DAY)
    See(P.namesake, now - 4 * DAY + 60)

    Meet(P.unseen, "Dessa", "Wynn", now - 40 * DAY)

    Meet(P.old, "Edda", "Roon", now - 35 * DAY)
    See(P.old, now - 35 * DAY)

    Meet(P.regular, "Fenna", "Tull", now - 36 * DAY)
    See(P.regular, now - 36 * DAY, BARRENS)
    See(P.regular, now - 6 * DAY)
    ns.db.characters[P.regular].lastSeen = now - 6 * DAY

    Meet(P.nomap, "Garrow", "Finch", now - 7 * DAY)
    See(P.nomap, now - 7 * DAY, DEEPRUN, { source = "say" })

    -- Who stays a table: the diary's, the buffer's, the user's own.
    Meet(P.friend, "Hale", "Brannock", now - 8 * DAY)
    See(P.friend, now - 8 * DAY)
    ns.Diary.Add(P.friend, { quiet = true })
    Meet(P.trader, "Ione", "Starke", now - 9 * DAY)
    See(P.trader, now - 9 * DAY)
    ns.Interactions.Add(P.trader, "trade", { time = now - 9 * DAY + 50 })
    ns.OwnCharacters()[P.alt] = { first = "Jory", surname = "Pell" }
    Meet(P.alt, "Jory", "Pell", now - 2 * DAY)
    See(P.alt, now - 2 * DAY)

    local function Away()
        if not packed then return end
        ns.Strangers.Pack()
    end
    local r = {}
    local function Ask(key, fn)
        Away()
        r[key] = Copy(fn())
    end

    if packed then
        Eq(ns.Strangers.Pack(), 8, "the eight strangers were not all packed")
        Eq(type(ns.db.strangers[P.once]), "string", "no line for a stranger")
        Eq(rawget(ns.db.characters, P.once), nil, "a stranger's record is still a table")
        Eq(rawget(ns.db.sightings, P.once), nil, "a stranger's rows are still a table")
        for _, who in ipairs({ "friend", "trader", "alt" }) do
            Eq(ns.db.strangers[P[who]], nil, who .. " went into a line")
            Check(rawget(ns.db.characters, P[who]) ~= nil, who .. "'s record is gone")
        end
    end

    Ask("days", ns.Sightings.Days)
    for i, day in ipairs(Copy(r.days)) do
        Ask("onDay" .. i, function()
            local list = ns.Sightings.OnDay(day.start)
            table.sort(list, function(a, b) return a.guid < b.guid end)
            return list
        end)
        Ask("entries" .. i, function()
            local by = {}
            for _, e in ipairs(ns.Sightings.DayEntries(day.start)) do
                by[e.guid] = { e.name, e.zone, e.subZone or false, e.level, e.last, e.hostile, e.days, e.first,
                    e.firstLevel or false, e.dealt or false, e.row }
            end
            return by
        end)
    end
    local function StillPacked(what)
        if not packed then return end
        for _, who in ipairs({ "once", "often", "thrice", "namesake", "unseen", "old", "regular", "nomap" }) do
            local guid = P[who]
            Check(ns.Strangers.Packed(guid), what .. ": unpacked " .. who)
            Eq(rawget(ns.db.characters, guid), nil, what .. ": wrote record for " .. who)
            Eq(rawget(ns.db.sightings, guid), nil, what .. ": wrote sightings for " .. who)
        end
    end
    local function QueryAll(q, what)
        local list = ns.Sightings.QueryAll(q)
        StillPacked(what)
        return list
    end
    Ask("queryAllName", function()
        return QueryAll({ search = "aldren", filter = "everyone", sort = "last", dir = -1 }, "queryAllName")
    end)
    Ask("queryAllFullName", function()
        return QueryAll({ search = "aldren voss", filter = "everyone", sort = "last", dir = -1 }, "queryAllFullName")
    end)
    Ask("queryAllZone", function()
        return QueryAll({ search = "barrens", filter = "everyone", sort = "last", dir = -1 }, "queryAllZone")
    end)
    Ask("queryAllSubZone", function()
        return QueryAll({ search = "bloodhoof", filter = "everyone", sort = "name", dir = 1 }, "queryAllSubZone")
    end)
    Ask("queryAllNoMap", function()
        return QueryAll({ search = "deeprun", filter = "everyone", sort = "last", dir = -1 }, "queryAllNoMap")
    end)
    Ask("queryAllMixed", function()
        return QueryAll({ search = "hale", filter = "everyone", sort = "name", dir = 1 }, "queryAllMixed")
    end)
    Ask("queryAllHostile", function()
        return QueryAll({ search = "mulgore", filter = "hostile", sort = "last", dir = -1 }, "queryAllHostile")
    end)
    Ask("queryAllDealt", function()
        return QueryAll({ search = "mulgore", filter = "dealt", sort = "last", dir = -1 }, "queryAllDealt")
    end)
    Ask("queryAllBefore", function()
        return QueryAll({ search = "mulgore", filter = "before", sort = "last", dir = -1 }, "queryAllBefore")
    end)
    Ask("queryAllSelf", function()
        return QueryAll({ search = "jory", filter = "everyone", sort = "last", dir = -1 }, "queryAllSelf")
    end)
    Ask("queryAllCrossNameZone", function()
        return QueryAll({ search = "voss mulgore", filter = "everyone", sort = "last", dir = -1 },
            "queryAllCrossNameZone")
    end)
    Ask("queryAllCrossZoneSub", function()
        return QueryAll({ search = "mulgore bloodhoof", filter = "everyone", sort = "name", dir = 1 },
            "queryAllCrossZoneSub")
    end)
    Ask("queryAllLeadSpaceZone", function()
        return QueryAll({ search = " mulgore", filter = "everyone", sort = "name", dir = 1 },
            "queryAllLeadSpaceZone")
    end)
    Ask("queryAllSpaceOnly", function()
        return QueryAll({ search = " ", filter = "everyone", sort = "name", dir = 1 }, "queryAllSpaceOnly")
    end)
    Ask("queryAllBothSpaceZone", function()
        return QueryAll({ search = " mulgore ", filter = "everyone", sort = "name", dir = 1 },
            "queryAllBothSpaceZone")
    end)
    Ask("queryAllSrcCode", function()
        return QueryAll({ search = "p", filter = "everyone", sort = "last", dir = -1 }, "queryAllSrcCode")
    end)
    Ask("since", function()
        local guids = {}
        for i, seen in ipairs(ns.Sightings.Since(now - 5 * DAY)) do guids[i] = seen.guid end
        return guids
    end)
    Ask("counts", function()
        return { { ns.Sightings.Count() }, ns.Characters.Count(), ns.People.PencilledCount() }
    end)
    Ask("byFirstName", function() return { ns.Characters.FindByName("aldren") } end)
    Ask("byFullName", function() return { ns.Characters.FindByName("Aldren", "Voss") } end)
    Ask("byNameAlone", function() return { ns.Characters.FindByName("CORIN") } end)
    Ask("byNoName", function() return { ns.Characters.FindByName("Zebedee") } end)
    -- (Who a sightings rule would add: the "Familiar faces" preset, on for the question.)
    Ask("waiting", function()
        local seen
        for _, rule in ipairs(ns.AutoAdd.Rules()) do
            if rule.trigger == "seen" then seen = rule end
        end
        seen.on = true
        local guids = {}
        for i, item in ipairs(ns.AutoAdd.Waiting()) do guids[i] = item.guid end
        seen.on = false
        return guids
    end)
    Ask("summary", function() return { ns.Sightings.Summary(P.often) or false, ns.Sightings.Summary(P.unseen) or false } end)
    Ask("seenBefore", function() return { ns.Sightings.SeenBefore(P.often, now) } end)
    Ask("latest", function() return ns.Sightings.Latest(P.often) end)
    Ask("name", function() return { ns.Characters.FullName(P.nomap), ns.Characters.Get(P.nomap).level } end)
    Ask("record", function() return ns.db.characters[P.often] end)
    Ask("rows", function() return ns.db.sightings[P.thrice] end)
    Ask("until", function() return { ns.Glimpse.Until(P.once) } end)
    Ask("glimpse", function()
        local g = ns.Glimpse.Of(P.thrice, now)
        return g and { g.name, g.seen or false, g["until"] } or false
    end)
    Ask("firstSightings", function()
        return ns.JourneyRecap.FirstSightings({ startedAt = 0 }, ns.JourneyRecap.Context(ME, now))
    end)
    Ask("heat", function() return ns.Heat.Backfill(P.thrice, now) end)

    -- Seen again inside their last row's hour: the row goes on, no new one.
    Ask("again", function()
        local what = ns.Sightings.Record(P.often, { source = "sweep", level = 22 }, MULGORE, now - DAY + 900)
        return { what, ns.Sightings.For(P.often) }
    end)
    -- And an hour on: a new one.
    Ask("later", function()
        local what = ns.Sightings.Record(P.once, { source = "plate" }, BARRENS, now)
        return { what, #ns.Sightings.For(P.once) }
    end)

    Ask("rollup", function() return { ns.Sightings.Rollup(now) } end)
    Ask("prune", function() return ns.Characters.Prune() end)
    Ask("afterRollup", function()
        return { ns.Characters.Get(P.old) or false, ns.Characters.Get(P.unseen) or false,
            ns.Characters.Get(P.regular) or false, ns.Sightings.For(P.regular), ns.Sightings.Summary(P.regular) or false,
            { ns.Sightings.Count() }, ns.Characters.Count(), ns.Sightings.Days() }
    end)
    if packed then
        ns.Strangers.Pack()
        Eq(type(ns.db.strangers[P.regular]), "string", "a stranger with a summary does not go into a line")
    end

    Ask("forget", function()
        return { ns.Characters.Forget(P.thrice), ns.Characters.Get(P.thrice) or false, #ns.Sightings.For(P.thrice),
            ns.Characters.Forget(P.thrice) }
    end)
    if packed then Eq(ns.db.strangers[P.thrice], nil, "someone forgotten kept their line") end

    Ask("shorter", function()
        -- The retention turned down (the Memory page does these three).
        ns.db.settings.bufferDays = 5
        ns.Interactions.Prune(now)
        local rolled = { ns.Sightings.Rollup(now) }
        return { rolled, ns.Characters.Prune() }
    end)
    Ask("afterShorter", function() return { { ns.Sightings.Count() }, ns.Characters.Count(), ns.Sightings.Days() } end)

    Ask("deleteAll", ns.Sightings.DeleteAll)

    Away()
    ns.Strangers.UnpackAll()
    Eq(next(ns.db.strangers), nil, "a line was left after all were unpacked")
    r.characters, r.sightings = Copy(ns.db.characters), Copy(ns.db.sightings)
    return r
end

local tables, lines = World(false), World(true)
local keys = {}
for key in pairs(tables) do keys[#keys + 1] = key end
for key in pairs(lines) do
    if tables[key] == nil then keys[#keys + 1] = key end
end
table.sort(keys)
for _, key in ipairs(keys) do Same(tables[key], lines[key], key) end

-- The answers are worth comparing: the questions found people.
Check(#tables.days >= 6, "the world has too few days to prove anything")
Eq(#tables.queryAllName, 2, "QueryAll by first name did not find both")
Eq(#tables.queryAllFullName, 1, "QueryAll by full name")
Eq(#tables.queryAllZone, 3, "QueryAll by zone across days")
Eq(#tables.queryAllSubZone, 8, "QueryAll by subzone across days")
Eq(#tables.queryAllNoMap, 1, "QueryAll for a row without mapID")
Eq(#tables.queryAllMixed, 2, "QueryAll across packed and unpacked")
Eq(#tables.queryAllHostile, 1, "QueryAll hostile filter")
Eq(#tables.queryAllDealt, 1, "QueryAll dealt filter")
Check(#tables.queryAllBefore >= 2, "QueryAll seen-before filter")
Eq(#tables.queryAllSelf, 0, "QueryAll included the user's own alt")
Eq(#tables.queryAllCrossNameZone, 1, "QueryAll cross-boundary surname + zone")
Eq(#tables.queryAllCrossZoneSub, 8, "QueryAll cross-boundary zone + subzone")
Eq(#tables.queryAllLeadSpaceZone, 8, "QueryAll leading space + zone")
Eq(#tables.queryAllSpaceOnly, 9, "QueryAll single space")
Eq(#tables.queryAllBothSpaceZone, 8, "QueryAll leading and trailing space around zone")
Eq(#tables.queryAllSrcCode, 1, "QueryAll 'p' matched only Deeprun, not packed plate src codes")
Eq(tables.byFirstName[2], 2, "two strangers share a first name")
Eq(tables.byFullName[1], P.once, "the full name finds the one")
Eq(tables.waiting[1], P.thrice, "nobody waits to be added")
Eq(tables.again[1], "updated", "seen again inside the hour started a new row")
Eq(tables.later[1], "new", "seen an hour on did not start a row")
Eq(tables.rollup[1], 2, "the old rows were not rolled up")
Eq(tables.prune, 2, "the two with nothing left were not forgotten")
Eq(tables.afterRollup[1], false, "someone only seen long ago is still on record")
Eq(tables.afterRollup[5].count, 2, "the regular's summary lost a row")

--------------------------------------------------------------------------
Section("logging out and in again, as text")

-- The saved tables as the client writes them and reads them back. Logged
-- out (`plain`), every one of them is a table and nothing more.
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

local function Saved(midSession)
    local out = { "SocialDiaryDB = " }
    Write(_G.SocialDiaryDB, out, not midSession)
    out[#out + 1] = "\nSocialDiaryCharDB = "
    Write(_G.SocialDiaryCharDB, out, not midSession)
    return table.concat(out)
end

-- The packed strangers of a diary as saved, [guid] = line: since paged
-- strangers (.claude/features/paged-strangers.md R2) a logout writes them
-- as `strangerPages`, records `guid .. "\t" .. line` joined by "\n", and
-- no `strangers` map.
local function SavedLines(diary)
    local out = {}
    for _, page in ipairs(type(diary.strangerPages) == "table" and diary.strangerPages or {}) do
        if type(page) == "string" then
            for record in (page .. "\n"):gmatch("(.-)\n") do
                local guid, line = record:match("^([^\t]+)\t(.*)$")
                if guid then out[guid] = line end
            end
        end
    end
    return out
end

-- A fresh client with that text for its saved variables.
local function Relog(text)
    local now = mock.now
    mock.Reset()
    mock.now = now
    local fresh = T.Load()
    mock.SetUnit("player", F.SELF)
    local env = {}
    setfenv(assert(loadstring(text)), env)()
    _G.SocialDiaryDB, _G.SocialDiaryCharDB = env.SocialDiaryDB, env.SocialDiaryCharDB
    mock.fire("ADDON_LOADED", fresh.addonName)
    mock.fire("PLAYER_LOGIN")
    return fresh
end

mock.Reset()
ns = T.Boot()
local now = mock.now
local PAT, QUIN = "Player-4620-00E00001", "Player-4620-00E00002"
ns.Characters.Observe(PAT, { first = "Élan", surname = "D'Or", class = "DRUID", classID = 11, race = "Tauren", raceID = 6,
    faction = "Horde", sex = 3, level = 31, guild = 'The "Quiet" Few; est. 12/3', time = now - 3 * DAY })
ns.Sightings.Record(PAT, { source = "plate", level = 31 }, MULGORE, now - 3 * DAY)
ns.Sightings.Record(PAT, { source = "yell", level = 31, hostile = true }, DEEPRUN, now - 2 * DAY)
ns.Characters.Observe(QUIN, { first = "Quin", surname = "Marsh", class = "MAGE", classID = 8, time = now - DAY })
ns.Sightings.Record(QUIN, { source = "plate" }, BARRENS, now - DAY)
ns.Diary.Add(QUIN, { quiet = true })

local was = { record = Copy(ns.db.characters[PAT]), rows = Copy(ns.db.sightings[PAT]),
    friend = Copy(ns.db.characters[QUIN]), friendRows = Copy(ns.db.sightings[QUIN]) }
local before = #Saved(true)

mock.fire("PLAYER_LOGOUT")
local diary = _G.SocialDiaryCharDB.data
Eq(type(SavedLines(diary)[PAT]), "string", "logging out did not pack the stranger")
Eq(diary.strangers, nil, "the strangers map is saved beside the pages")
Eq(diary.characters[PAT], nil, "the stranger's record is saved twice")
Eq(diary.sightings[PAT], nil, "the stranger's rows are saved twice")
Check(diary.characters[QUIN] ~= nil and diary.sightings[QUIN] ~= nil, "a diary entry went into a line")
Eq(getmetatable(diary.characters), nil, "the records are not a plain table for the client to write")
Eq(getmetatable(diary.sightings), nil, "the sightings are not a plain table for the client to write")
Eq(diary.strangerMe[1], ME, "the line's character is not on the list")

local text = Saved()
Check(#text < before, "the saved text did not get smaller")

ns = Relog(text)
Eq(type(ns.db.strangers[PAT]), "string", "the login unpacked a stranger nobody asked for")
Eq(ns.Characters.FullName(PAT), "Élan D'Or", "the stranger's name after a login")
Eq(ns.db.strangers[PAT], nil, "asked for, the line is still there")
Same(was.record, ns.db.characters[PAT], "the stranger's record after a login")
Same(was.rows, ns.db.sightings[PAT], "the stranger's rows after a login")
Same(was.friend, ns.db.characters[QUIN], "the diary entry's record after a login")
Same(was.friendRows, ns.db.sightings[QUIN], "the diary entry's rows after a login")

-- A second time round, unpacked or not, nothing moves.
mock.fire("PLAYER_LOGOUT")
ns = Relog(Saved())
Same(was.rows, ns.Sightings.For(PAT), "the rows after a second login")
mock.fire("PLAYER_LOGOUT")
ns = Relog(Saved())
mock.fire("PLAYER_LOGOUT")
ns = Relog(Saved())
Same(was.record, ns.Characters.Get(PAT), "the record after two logins packed")

-- Seen again through the capture, as a player would be.
mock.mapID, mock.zone, mock.inInstance, mock.pvpType = 1412, "Mulgore", false, nil
mock.position = { x = 0.4213, y = 0.6157 }
mock.fire("PLAYER_ENTERING_WORLD", false, false)
mock.fire("PLAYER_LOGOUT")
ns = Relog(Saved())
mock.mapID, mock.zone, mock.inInstance, mock.pvpType = 1412, "Mulgore", false, nil
mock.position = { x = 0.4213, y = 0.6157 }
mock.fire("PLAYER_ENTERING_WORLD", false, false)
local STRANGER = F.STRANGER
mock.SetUnit("nameplate3", STRANGER)
mock.fire("NAME_PLATE_UNIT_ADDED", "nameplate3")
ns._test.DrainSightings()
Eq(#ns.Sightings.For(STRANGER.guid), 1, "a stranger's nameplate left no row")
mock.fire("PLAYER_LOGOUT")
ns = Relog(Saved())
mock.mapID, mock.zone, mock.inInstance, mock.pvpType = 1412, "Mulgore", false, nil
mock.position = { x = 0.4213, y = 0.6157 }
mock.fire("PLAYER_ENTERING_WORLD", false, false)
Eq(type(ns.db.strangers[STRANGER.guid]), "string", "the stranger was not packed")
mock.now = mock.now + 600
mock.SetUnit("nameplate3", STRANGER)
mock.fire("NAME_PLATE_UNIT_ADDED", "nameplate3")
ns._test.DrainSightings()
local again = ns.Sightings.For(STRANGER.guid)
Eq(#again, 1, "ten minutes on, the same stranger got a second row")
Eq(again[1].last, mock.now, "the row was not carried on")
Eq(ns.db.strangers[STRANGER.guid], nil, "seen again, their line is still there")
Eq(ns.Characters.FullName(STRANGER.guid), "Bram Redfen", "the stranger's name")

--------------------------------------------------------------------------
Section("a diary saved before there were lines")

mock.Reset()
local old = T.Load()
mock.SetUnit("player", F.SELF)
local then_ = mock.now
local function OldRecord(guid, first, surname, at)
    return { guid = guid, firstSeen = at, lastSeen = at, faction = "Alliance", level = 14, class = "ROGUE", classID = 4,
        race = "Gnome", raceID = 7, sex = 3, names = { { first = first, surname = surname, firstSeen = at, lastSeen = at } } }
end
local function OldRow(at)
    return { time = at, me = ME, level = 14, mapID = 1429, x = 0.3, y = 0.71, subZone = "Goldshire", src = "plate" }
end
local R1, R2, R3, R4 = "Player-4620-00F00001", "Player-4620-00F00002", "Player-4620-00F00003", "Player-4620-00F00004"
local saved = {
    schema = 5,
    characters = {
        [R1] = OldRecord(R1, "Rosa", "Kettle", then_ - 2 * DAY),
        [R2] = OldRecord(R2, "Sten", "Arrow", then_ - 3 * DAY),
        [R3] = OldRecord(R3, "Tove", "Lind", then_ - 4 * DAY),
        [R4] = OldRecord(R4, "Ulla", "Brand", then_ - 5 * DAY),
    },
    sightings = { [R1] = { OldRow(then_ - 2 * DAY) }, [R2] = { OldRow(then_ - 3 * DAY) }, [R3] = { OldRow(then_ - 4 * DAY) },
        [R4] = { OldRow(then_ - 5 * DAY) } },
    diary = { [R2] = { guid = R2, addedAt = then_ - 3 * DAY, addedBy = ME } },
    interactions = { [R3] = { { type = "trade", time = then_ - 4 * DAY, me = ME } } },
}
-- A record with something on it the lines do not know.
saved.characters[R4].seen = { time = then_ - 5 * DAY, zone = "Elwynn Forest" }
local asSaved = Copy(saved)

_G.SocialDiaryCharDB = { schema = 2, settings = {}, data = saved }
mock.fire("ADDON_LOADED", old.addonName)
-- The steps run on a copy that then replaces what was saved (save guard
-- G3, Core/DB.lua): the diary to check is the one the file now holds.
Check(_G.SocialDiaryCharDB.data ~= saved, "the steps ran on the saved table itself, not a copy")
Eq(saved.schema, 5, "the table as saved was changed by the steps")
saved = _G.SocialDiaryCharDB.data
-- STEPS.diary[6]: the strangers are packed as the diary loads, and only they.
Eq(saved.schema, old._test.SchemaVersion, "the diary was not brought to the new schema")
Eq(type(saved.strangers[R1]), "string", "the old stranger did not go into a line")
Eq(rawget(saved.characters, R1), nil, "the old stranger's record is saved twice")
Eq(rawget(saved.sightings, R1), nil, "the old stranger's rows are saved twice")
for _, guid in ipairs({ R2, R3, R4 }) do
    Eq(saved.strangers[guid], nil, "someone who is no stranger went into a line")
    Same(asSaved.characters[guid], rawget(saved.characters, guid), "a record that stays was touched")
    Same(asSaved.sightings[guid], rawget(saved.sightings, guid), "rows that stay were touched")
end
mock.fire("PLAYER_LOGIN")
-- (The login fills in where a diary entry was last seen, as it always has.)
asSaved.characters[R2].seen = Copy(rawget(saved.characters, R2).seen)
for _, guid in ipairs({ R2, R3, R4 }) do
    Eq(saved.strangers[guid], nil, "someone who is no stranger went into a line")
    Same(asSaved.characters[guid], rawget(saved.characters, guid), "a record that stays was touched")
    Same(asSaved.sightings[guid], rawget(saved.sightings, guid), "rows that stay were touched")
end
Same(asSaved.characters[R1], old.Characters.Get(R1), "the old stranger's record")
Same(asSaved.sightings[R1], old.Sightings.For(R1), "the old stranger's rows")
Eq(old.Characters.FullName(R1), "Rosa Kettle", "the old stranger's name")

-- The step alone, on a table of that shape and on one with nothing in it.
local shape = Copy(asSaved)
old._test.Migrate(shape, 6, old._test.DiarySteps)
Eq(shape.schema, 6, "the step did not run")
Eq(type(shape.strangers[R1]), "string", "the step made no line")
Eq(shape.characters[R1], nil, "the step left the record beside its line")
Same(asSaved.characters[R3], shape.characters[R3], "the step touched someone in the buffer")
local empty = { schema = 5 }
old._test.Migrate(empty, 6, old._test.DiarySteps)
Eq(empty.schema, 6, "a diary with no records stopped the step")

-- Packing that fails as the diary loads is reported and nothing more: the
-- diary loads as it was saved, and is read that way.
mock.Reset()
local failing = T.Load()
mock.SetUnit("player", F.SELF)
local pack, reported = failing.Strangers.Pack, 0
local handler = _G.geterrorhandler
_G.geterrorhandler = function() return function() reported = reported + 1 end end
failing.Strangers.Pack = function() error("packing failed") end
local unpacked = Copy(asSaved)
_G.SocialDiaryCharDB = { schema = 2, settings = {}, data = unpacked }
mock.fire("ADDON_LOADED", failing.addonName)
Eq(reported, 1, "a failed packing was not reported")
Check(failing.db ~= nil, "a failed packing stopped the diary from loading")
-- Migrated on a copy that replaced the saved one (save guard G3).
unpacked = _G.SocialDiaryCharDB.data
Eq(unpacked.schema, failing._test.SchemaVersion, "the diary's number after a failed packing")
Eq(next(unpacked.strangers), nil, "a failed packing left lines")
Same(asSaved.characters[R1], failing.Characters.Get(R1), "after a failed packing, the stranger as saved")
Same(asSaved.sightings[R1], failing.Sightings.For(R1), "after a failed packing, the stranger's rows as saved")
-- The login packs them, once packing works again.
failing.Strangers.Pack = pack
mock.fire("PLAYER_LOGIN")
_G.geterrorhandler = handler
Eq(type(unpacked.strangers[R1]), "string", "the login did not pack what the load could not")

-- A diary whose number is past this build's (a newer build saved it, its
-- strangers still tables): save guard G2 reads it from a copy and never
-- writes it, so the saved table is left exactly as it was, login and all,
-- while the session reads its strangers and packs its own copy.
mock.Reset()
local later = T.Load()
mock.SetUnit("player", F.SELF)
local ahead = Copy(asSaved)
ahead.schema = later._test.SchemaVersion + 1
local aheadAsSaved = Copy(ahead)
_G.SocialDiaryCharDB = { schema = 2, settings = {}, data = ahead }
mock.fire("ADDON_LOADED", later.addonName)
Eq(later.dbUnsaved, "newer", "a later diary was not read as a newer save")
Same(aheadAsSaved, ahead, "a later diary was changed as it loaded")
Same(asSaved.characters[R1], later.Characters.Get(R1), "a later diary's stranger, read as saved")
mock.fire("PLAYER_LOGIN")
Same(aheadAsSaved, ahead, "a later diary was changed at the login")
Eq(type(later.db.strangers[R1]), "string", "the session's copy was not packed at the login")
Same(asSaved.sightings[R1], later.Sightings.For(R1), "a later diary's stranger's rows")

--------------------------------------------------------------------------
Section("a line that is not one, and a record beside its line")

mock.Reset()
ns = T.Boot()
now = mock.now
local BAD, BOTH = "Player-4620-00F0000B", "Player-4620-00F0000C"
ns.db.strangers[BAD] = "not a line at all"
Eq(ns.Characters.Get(BAD), nil, "a broken line made a record")
Eq(ns.db.strangers[BAD], "not a line at all", "a broken line was thrown away")
Eq(ns.Characters.Get(BAD), nil, "asked again")
Eq(ns.Strangers.Broken(), 1, "the broken line is not counted")
ns.Sightings.Days()
ns.Sightings.OnDay(ns.DayStart(now))
ns.Sightings.QueryAll({ search = "not", filter = "everyone", sort = "last", dir = -1 })
ns.Sightings.Rollup(now)
ns.Characters.Prune()
ns.Characters.FindByName("not")
ns.AutoAdd.Waiting()
Eq((ns.Sightings.Count()), 0, "a broken line counts as rows")
Eq(ns.db.strangers[BAD], "not a line at all", "housekeeping threw a broken line away")

-- Written past the store while a line was about: nothing of either is lost.
ns.Characters.Observe(BOTH, { first = "Vera", surname = "Holt", time = now - 5 * DAY })
ns.Sightings.Record(BOTH, { source = "plate" }, MULGORE, now - 5 * DAY)
Eq(ns.Strangers.Pack(), 1, "not packed")
rawset(ns.db.characters, BOTH, { guid = BOTH, firstSeen = now - 100, lastSeen = now - 100,
    names = { { first = "Vera", surname = "Holt", firstSeen = now - 100, lastSeen = now - 100 } } })
rawset(ns.db.sightings, BOTH, { { time = now - 100, me = ME, mapID = 1413, x = 0.5, y = 0.31, src = "target" } })
ns.Strangers.Pack()
Eq(ns.db.characters[BOTH].firstSeen, now - 5 * DAY, "the line's first sighting was lost")
local both = ns.Sightings.For(BOTH)
Eq(#both, 2, "a row was lost between the line and the record")
Eq(both[1].time, now - 5 * DAY, "the rows are not oldest first")
Eq(both[2].src, "target", "the newer row")

-- /sd sightings unpack: this session is saved as it was before there were
-- lines, and /sd sightings pack takes that back.
ns.Strangers.Pack()
ns.db.settings.debug = true
SlashCmdList.SOCIALDIARY("sightings unpack")
Eq(next(ns.db.strangers) == BAD and next(ns.db.strangers, BAD) == nil, true, "unpack left a line that can be read")
mock.fire("PLAYER_LOGOUT")
local heldDiary = _G.SocialDiaryCharDB.data
Eq(SavedLines(heldDiary)[BOTH], nil, "held, the logout packed a stranger")
Check(rawget(heldDiary.characters, BOTH) ~= nil, "held, the stranger is not saved as a table")
-- Nothing may run after a logout (Strangers.Close): the next session. Its
-- login packs again (holding lasts a session), so pack is tried on a hold
-- made in that session.
ns = Relog(Saved())
ns.db.settings.debug = true
SlashCmdList.SOCIALDIARY("sightings unpack")
Check(rawget(ns.db.characters, BOTH) ~= nil, "setting up: unpack left the stranger a line")
SlashCmdList.SOCIALDIARY("sightings pack")
Eq(type(ns.db.strangers[BOTH]), "string", "pack did not pack the stranger")
mock.fire("PLAYER_LOGOUT")
Eq(type(SavedLines(_G.SocialDiaryCharDB.data)[BOTH]), "string", "after pack, the logout left them a table")
ns = Relog(Saved())
ns.db.settings.debug = false

-- Delete everything: the lines go with the rest, and the stores still unpack
-- whoever comes after.
ns.Characters.Observe(BOTH, { first = "Vera", surname = "Holt" })
ns.Strangers.Pack()
ns.WipeData()
Eq(next(ns.db.strangers), nil, "delete everything left a line")
Eq(#ns.db.strangerMe, 0, "delete everything left the list of characters")
ns.Characters.Observe(BOTH, { first = "Vera", surname = "Holt", time = now - 50 })
ns.Strangers.Pack()
Eq(ns.Characters.FullName(BOTH), "Vera Holt", "after delete everything a packed stranger is not unpacked")

--------------------------------------------------------------------------
Section("what is wrong in the save stops nothing and loses nothing")

mock.Reset()
ns = T.Boot()
now = mock.now
local JUNK, TORN, STALE, MIXED, ROLLED, FINE = "Player-4620-00F00010", "Player-4620-00F00011",
    "Player-4620-00F00012", "Player-4620-00F00013", "Player-4620-00F00014", "Player-4620-00F00015"

local function Housekeeping()
    ns.Sightings.Days()
    ns.Sightings.OnDay(ns.DayStart(now))
    ns.Sightings.QueryAll({ search = "vera", filter = "everyone", sort = "last", dir = -1 })
    ns.Sightings.Since(now - DAY)
    ns.Sightings.Rollup(now)
    ns.Characters.Prune()
    ns.Characters.FindByName("vera")
    ns.AutoAdd.Waiting()
    ns.People.PencilledCount()
    ns.Sightings.Count()
    ns.Strangers.Bytes()
    ns.Strangers.Pack()
end

-- A stranger's line with its names made unreadable: the head and the rows
-- still say when, the line as a whole does not open.
local function Torn(guid, when)
    ns.Characters.Observe(guid, { first = "Vera", surname = "Holt", time = when })
    ns.Sightings.Record(guid, { source = "plate" }, MULGORE, when)
    ns.Strangers.Pack()
    local line = ns.db.strangers[guid]
    local a = line:find(";", 1, true)
    local b = line:find(";", a + 1, true)
    ns.db.strangers[guid] = line:sub(1, a) .. "Vera,Holt,x,y" .. line:sub(b)
    return ns.db.strangers[guid]
end

-- Something that is not text among the lines: passed over by every walk,
-- left where it is, and nobody.
ns.Characters.Observe(FINE, { first = "Odo", surname = "Marsh", time = now - 100 })
ns.Sightings.Record(FINE, { source = "plate" }, MULGORE, now - 100)
ns.Strangers.Pack()
local junk = {}
ns.db.strangers[JUNK] = junk
local people = ns.Characters.Count()
local okay, why = pcall(Housekeeping)
Check(okay, "a value that is not a line stopped the housekeeping -- " .. tostring(why))
Eq(ns.db.strangers[JUNK], junk, "a value that is not a line was thrown away")
Eq(ns.Characters.Get(JUNK), nil, "a value that is not a line made a record")
Eq(ns.Characters.Count(), people, "a value that is not a line counts as someone")
Eq(ns.Characters.FullName(FINE), "Odo Marsh", "the stranger beside it is not read")
okay, why = pcall(ns.Sightings.Forget, nil)
Check(okay, "a value that is not a line stopped the rows from being dropped -- " .. tostring(why))
ns.db.strangers[JUNK] = nil

-- A line that will not open, seen inside the buffer: it stays, its person
-- is in no count, and they keep their place in what names them.
local torn = Torn(TORN, now - 2 * DAY)
ns.db.around[TORN] = true
local counted = ns.Characters.Count()
local days = ns.Sightings.Days()
Eq(ns.Characters.Get(TORN), nil, "a torn line made a record")
Eq(ns.Characters.Count(), counted - 1, "someone whose line will not open is still counted")
local after = ns.Sightings.Days()
local day = ns.DayStart(now - 2 * DAY)
local function On(list)
    for _, entry in ipairs(list) do
        if entry.start == day then return entry.count end
    end
    return 0
end
Eq(On(after), On(days) - 1, "a day still counts someone nobody can show")
Eq(#ns.Sightings.OnDay(day), On(after), "the day's people and its count differ")
okay, why = pcall(Housekeeping)
Check(okay, "a torn line stopped the housekeeping -- " .. tostring(why))
Eq(ns.db.strangers[TORN], torn, "a torn line inside the buffer was thrown away")
Eq(ns.db.around[TORN], true, "someone whose line will not open left what names them")

-- Past the buffer it goes, as a record would, and they leave with it.
local stale = Torn(STALE, now - 400 * DAY)
ns.db.around[STALE] = true
Housekeeping()
Eq(ns.db.strangers[STALE], nil, "a torn line past the buffer is kept for ever")
Eq(ns.db.around[STALE], nil, "someone gone with their line is still named")
Eq(ns.db.strangers[TORN], torn, "the one inside the buffer went with it")
ns.db.strangers[TORN], ns.db.around[TORN] = nil, nil

-- A line and, beside it, rows that will not sort (one has no time): the
-- line stays, the rows stay, and the packing goes on to everyone else.
ns.Characters.Observe(MIXED, { first = "Ines", surname = "Roe", time = now - 3 * DAY })
ns.Sightings.Record(MIXED, { source = "plate" }, MULGORE, now - 3 * DAY)
ns.Strangers.Pack()
local sound = ns.db.strangers[MIXED]
local odd = { { time = now - 50, me = ME, mapID = 1413, src = "target" }, { me = ME, mapID = 1413 } }
rawset(ns.db.sightings, MIXED, odd)
Eq(ns.Strangers.Unpack(MIXED), nil, "a line was merged into rows that cannot be sorted")
Eq(ns.db.strangers[MIXED], sound, "a merge that failed lost the line")
Eq(rawget(ns.db.sightings, MIXED), odd, "a merge that failed replaced the rows")
Eq(#odd, 2, "a merge that failed changed the rows")
Eq(rawget(ns.db.characters, MIXED), nil, "a merge that failed left a record")
ns.Characters.Observe(FINE, { first = "Odo", surname = "Marsh", time = now - 60 })
okay, why = pcall(ns.Strangers.Pack)
Check(okay, "a merge that failed stopped the packing -- " .. tostring(why))
Eq(type(ns.db.strangers[FINE]), "string", "the packing stopped at the merge that failed")
ns.ForgetEverywhere(MIXED)

-- Rows as a table and a line with more of them, no record: the roll-up
-- folds the old one and keeps the line's two.
ns.Characters.Observe(ROLLED, { first = "Bram", surname = "Ash", time = now - 10 * DAY })
ns.Sightings.Record(ROLLED, { source = "plate" }, MULGORE, now - 10 * DAY)
ns.Sightings.Record(ROLLED, { source = "plate" }, MULGORE, now - 9 * DAY)
ns.Strangers.Pack()
Eq(type(ns.db.strangers[ROLLED]), "string", "not packed")
rawset(ns.db.sightings, ROLLED, { { time = now - 40 * DAY, me = ME, mapID = 1412, src = "plate" } })
ns.Sightings.Rollup(now)
Eq(#ns.Sightings.For(ROLLED), 2, "the roll-up lost the rows a line held")
Eq(ns.Characters.Get(ROLLED).sightingSummary.count, 1, "the roll-up did not fold the old row")

--------------------------------------------------------------------------
Section("past the limit, the strangers seen longest ago go")

do
    mock.Reset()
    local ns = T.Boot()
    local now = mock.now
    Eq(ns.db.settings.strangerLimit, 4000, "the limit's default")

    local function Guid(i) return ("Player-4620-0B%06X"):format(i) end
    local function Meet(i, at)
        ns.Characters.Observe(Guid(i), { first = "Vera", surname = "Holt" .. i, time = at })
        ns.Sightings.Record(Guid(i), { source = "plate" }, MULGORE, at)
    end
    -- Ten strangers, the higher the number the later seen; the odd ones
    -- packed, the even ones tables.
    for i = 1, 9, 2 do Meet(i, now - (20 - i) * 3600) end
    ns.Strangers.Pack()
    for i = 2, 10, 2 do Meet(i, now - (20 - i) * 3600) end
    -- Three who are no strangers, all seen before any of the ten: in the
    -- diary, in the buffer, the user's own.
    local DIARY, DEALT = Guid(101), Guid(102)
    ns.Characters.Observe(DIARY, { first = "Odo", surname = "Marsh", time = now - 2 * DAY })
    ns.Diary.Add(DIARY)
    ns.Characters.Observe(DEALT, { first = "Ina", surname = "Reed", time = now - 2 * DAY })
    ns.Interactions.Add(DEALT, "trade", { time = now - 2 * DAY })
    ns.OwnCharacters()[ALT] = { first = "Bram", surname = "Holt" }
    ns.Characters.Observe(ALT, { first = "Bram", surname = "Holt", time = now - 2 * DAY })
    local known = ns.Characters.Count()

    Eq(ns.Strangers.Limit(10), 0, "nobody is over a limit of ten, and someone went")
    Eq(ns.Characters.Count(), known, "the count changed with nobody over the limit")

    Eq(ns.Strangers.Limit(6), 4, "four over the limit")
    for i = 1, 4 do
        Eq(ns.Characters.Get(Guid(i)), nil, "stranger " .. i .. " is past the limit and kept their record")
        Eq(#ns.Sightings.For(Guid(i)), 0, "stranger " .. i .. " is past the limit and kept their sightings")
        Eq(ns.db.strangers[Guid(i)], nil, "stranger " .. i .. " is past the limit and kept their line")
    end
    for i = 5, 10 do
        Eq(ns.Characters.FullName(Guid(i)), "Vera Holt" .. i, "stranger " .. i .. " is inside the limit and gone")
        Eq(#ns.Sightings.For(Guid(i)), 1, "stranger " .. i .. " is inside the limit and lost their sighting")
    end
    Check(ns.Characters.Get(DIARY) ~= nil, "the limit took someone in the diary")
    Check(ns.Characters.Get(DEALT) ~= nil, "the limit took someone in the buffer")
    Check(ns.Characters.Get(ALT) ~= nil, "the limit took one of the user's own characters")
    Eq(ns.Characters.Count(), known - 4, "the count after the limit")

    -- Seen in the same second: only as many go as are over.
    for i = 21, 24 do Meet(i, now - 30 * 3600) end
    ns.Strangers.Pack()
    Eq(ns.Strangers.Limit(8), 2, "two of four seen in one second are over")
    local left = 0
    for i = 21, 24 do
        if ns.Characters.Get(Guid(i)) then left = left + 1 end
    end
    Eq(left, 2, "of four seen in one second, two stay")

    -- The setting is what the housekeeping reads, with the days.
    ns.db.settings.strangerLimit = 3
    Eq(ns.Characters.Prune(), 5, "the housekeeping did not apply the limit")
    for i = 8, 10 do Check(ns.Characters.Get(Guid(i)) ~= nil, "the latest seen went, stranger " .. i) end
    -- Nothing that is not a number above zero means "keep nobody".
    ns.db.settings.strangerLimit = 0
    Eq(ns.Characters.Prune(), 0, "a limit of zero forgot everyone")
    ns.db.settings.strangerLimit = 4000
end

--------------------------------------------------------------------------
Section("Auto-Add's backfill finds the packed strangers its rules could add")

do
    mock.Reset()
    local ns = T.Boot()
    local now = mock.now
    local function Guid(i) return ("Player-4620-0C%06X"):format(i) end
    -- Seen `times` times, an hour apart, all packed.
    local function Seen(i, times, hostile)
        ns.Characters.Observe(Guid(i), { first = "Wren", surname = "Moss" .. i, time = now - (times + 1) * HOUR })
        for k = times, 1, -1 do
            ns.Sightings.Record(Guid(i), { source = "plate", hostile = hostile or nil }, MULGORE, now - k * HOUR)
        end
    end
    Seen(1, 2)
    Seen(2, 3)
    Seen(3, 5)
    Seen(4, 4, true)   -- the other faction: never a familiar face
    ns.Strangers.Pack()
    for i = 1, 4 do Eq(type(ns.db.strangers[Guid(i)]), "string", "stranger " .. i .. " is not packed") end

    local function Rule(trigger, amount)
        local rule = ns.AutoAdd.Preset(trigger == "seen" and "seen" or "group")
        rule.trigger, rule.amount = trigger, amount
        return rule
    end
    local function Waiting(rules)
        local out = {}
        for _, item in ipairs(ns.AutoAdd.Waiting(rules)) do out[#out + 1] = item.guid end
        table.sort(out)
        return table.concat(out, ",")
    end

    -- A rule that counts the buffer alone unpacks nobody.
    Eq(Waiting({ Rule("traded", 1) }), "", "a trades rule found a stranger")
    for i = 1, 4 do Check(ns.Strangers.Packed(Guid(i)), "a trades rule unpacked stranger " .. i) end

    -- Only who passes is unpacked (code review 28 Nov 2026, #7): a rule
    -- whose filter nobody passes (no class was read of them) leaves every
    -- line as it was, however often they were seen.
    local picky = Rule("seen", 2)
    picky.filters = { class = { MAGE = true } }
    Eq(Waiting({ picky }), "", "a class filter nobody passes found someone")
    for i = 1, 4 do Check(ns.Strangers.Packed(Guid(i)), "a filter nobody passes unpacked stranger " .. i) end

    -- Seen three times: the two seen that often, and nobody hostile.
    Eq(Waiting({ Rule("seen", 3) }), Guid(2) .. "," .. Guid(3), "seen 3 times")
    Check(ns.Strangers.Packed(Guid(1)), "seen twice, unpacked for a rule of three")
    Check(ns.Strangers.Packed(Guid(4)), "seen four times by the other faction, unpacked for a rule of three")
    -- Two rules of one trigger: the lower amount is the net.
    Eq(Waiting({ Rule("seen", 5), Rule("seen", 2) }), Guid(1) .. "," .. Guid(2) .. "," .. Guid(3),
        "seen twice, with a rule of two beside one of five")
    Check(not ns.Strangers.Packed(Guid(1)), "the lower amount did not unpack")

    -- What the sheet offers, the backfill adds; whoever was unpacked and
    -- not added is packed again at the next packing.
    ns.Strangers.Pack()
    local rule = Rule("seen", 5)
    ns.db.settings.autoAddRules = { rule }
    Eq(ns.AutoAdd.AddWaiting(), 1, "the backfill added a packed stranger")
    Check(ns.db.diary[Guid(3)] ~= nil, "the one seen five times is not in the diary")
    ns.Strangers.Pack()
    Check(ns.db.strangers[Guid(3)] == nil, "someone in the diary went back into a line")
end

--------------------------------------------------------------------------
Section("QueryAll over packed strangers: no unpack, no dirty pages, escapes, broken lines")

do
    mock.Reset()
    local ns = T.Boot()
    local now = mock.now
    local ESC = "Player-4620-00EA0001"
    local MOVE = "Player-4620-00EA0002"
    local NOMAP = "Player-4620-00EA0003"
    local ZONELESS = "Player-4620-00EA0004"
    local NAMELESS = "Player-4620-00EA0005"
    local ALL = { ESC, MOVE, NOMAP, ZONELESS, NAMELESS }

    ns.Characters.Observe(ESC, {
        first = "Al=en", surname = "D'Or,", guild = "Ash; Oak, Elm/Yew: 100%",
        class = "MAGE", classID = 8, race = "Troll", raceID = 8, faction = "Horde", sex = 2, level = 17,
        time = now - 3 * DAY,
    })
    ns.Sightings.Record(ESC, { source = "plate", level = 15, hostile = true },
        { mapID = 1412, x = 0.4, y = 0.6, subZone = "Thoradin's Wall; east/west" }, now - 3 * DAY)
    ns.Sightings.Record(ESC, { source = "board", level = 17 },
        { zone = "Cove; A:B, C/D (100%)" }, now - 100)

    ns.Characters.Observe(MOVE, {
        first = "Taran", surname = "Briggs",
        class = "WARRIOR", classID = 1, race = "Tauren", raceID = 6, faction = "Horde", sex = 2, level = 16,
        time = now - 4 * DAY,
    })
    ns.Sightings.Record(MOVE, { source = "plate", level = 12 }, MULGORE, now - 4 * DAY)
    ns.Sightings.Record(MOVE, { source = "plate", level = 16 }, BARRENS, now - 200)

    ns.Characters.Observe(NOMAP, {
        first = "Nessa", surname = "Firth",
        class = "ROGUE", classID = 4, race = "Human", raceID = 1, faction = "Alliance", sex = 3, level = 22,
        time = now - 2 * DAY,
    })
    ns.Sightings.Record(NOMAP, { source = "board", level = 22, hostile = true },
        { zone = "Arathi Basin" }, now - 2 * DAY)

    ns.Characters.Observe(ZONELESS, {
        first = "Kora", surname = "Bell",
        class = "HUNTER", classID = 3, race = "Troll", raceID = 8, faction = "Horde", sex = 3, level = 14,
        time = now - 2 * DAY + 60,
    })
    ns.Sightings.Record(ZONELESS, { source = "plate", level = 14 }, {}, now - 2 * DAY + 60)

    ns.Characters.Observe(NAMELESS, {
        class = "MAGE", classID = 8, race = "Troll", raceID = 8, faction = "Horde", sex = 2, level = 13,
        time = now - 2 * DAY + 120,
    })
    ns.Sightings.Record(NAMELESS, { source = "plate", level = 13 }, BARRENS, now - 2 * DAY + 120)

    Eq(ns.Strangers.Pack(), 5, "setup: the five strangers were not all packed")
    mock.fire("PLAYER_LOGOUT")
    ns = Relog(Saved())

    local function CheckClean(what)
        for _, guid in ipairs(ALL) do
            Check(ns.Strangers.Packed(guid), what .. ": unpacked " .. guid)
            Eq(rawget(ns.db.characters, guid), nil, what .. ": materialized record for " .. guid)
            Eq(rawget(ns.db.sightings, guid), nil, what .. ": materialized sightings for " .. guid)
        end
        local pages = ns._test.StrangerPages()
        Eq(next(pages and pages.dirty or {}), nil, what .. ": dirtied a stranger page")
    end
    CheckClean("after login")

    local function Q(search, filter, sort, dir)
        return ns.Sightings.QueryAll({
            search = search, filter = filter or "everyone", sort = sort or "last", dir = dir or -1,
        })
    end

    -- Escaped characters in names, subzones, and zone-only rows.
    local byFirst = Q("al=en")
    Eq(#byFirst, 1, "escaped first name match")
    Eq(byFirst[1].guid, ESC, "escaped first name guid")
    Eq(byFirst[1].name, "Al=en D'Or,", "escaped full name")
    Eq(byFirst[1].zone, "Cove; A:B, C/D (100%)", "name search picks latest row overall")
    Eq(byFirst[1].level, 17, "latest row level")
    Eq(byFirst[1].hostile, true, "hostile across earlier row")

    local bySurname = Q("d'or,")
    Eq(#bySurname, 1, "escaped surname match")
    Eq(bySurname[1].guid, ESC, "escaped surname guid")

    local byFull = Q("al=en d'or,")
    Eq(#byFull, 1, "escaped full name across space")
    Eq(byFull[1].guid, ESC, "escaped full name guid")

    local bySub = Q("wall; east/west")
    Eq(#bySub, 1, "escaped subzone match")
    Eq(bySub[1].guid, ESC, "escaped subzone guid")
    Eq(bySub[1].zone, "Mulgore", "subzone search picks the matching earlier row's zone")
    Eq(bySub[1].subZone, "Thoradin's Wall; east/west", "subzone search keeps unescaped subzone")
    Eq(bySub[1].level, 15, "subzone search picks the matching row's level")

    local byEscZone = Q("a:b, c/d")
    Eq(#byEscZone, 1, "escaped zone without mapID")
    Eq(byEscZone[1].guid, ESC, "escaped zone guid")
    Eq(#Q("100%"), 1, "literal percent in zone")
    Eq(#Q("("), 1, "literal open paren in zone")
    Eq(#Q("%d"), 0, "Lua pattern must not match digits")
    Eq(#Q("[a-z]"), 0, "Lua character class must not match")

    -- Multi-row zone search on a packed stranger picks their earlier matching row.
    local byName = Q("taran")
    Eq(#byName, 1, "packed stranger by name")
    Eq(byName[1].zone, "The Barrens", "name search uses latest row")
    Eq(byName[1].level, 16, "name search uses latest level")

    local byMulgore = Q("mulgore")
    Eq(#byMulgore, 2, "Mulgore matches both packed strangers with earlier Mulgore rows")
    local mulBy = {}
    for _, e in ipairs(byMulgore) do mulBy[e.guid] = e end
    Check(mulBy[MOVE] and mulBy[ESC], "both earlier-Mulgore strangers present")
    Eq(mulBy[MOVE].zone, "Mulgore", "earlier Mulgore row zone")
    Eq(mulBy[MOVE].subZone, "Bloodhoof Village", "earlier Mulgore row subzone")
    Eq(mulBy[MOVE].level, 12, "earlier Mulgore row level")
    Eq(mulBy[ESC].zone, "Mulgore", "ESC earlier Mulgore row zone")
    Eq(mulBy[ESC].level, 15, "ESC earlier Mulgore row level")

    -- Row without mapID (zone text only).
    local byArathi = Q("arathi")
    Eq(#byArathi, 1, "zone-only packed row")
    Eq(byArathi[1].guid, NOMAP, "zone-only guid")
    Eq(byArathi[1].zone, "Arathi Basin", "zone-only name")
    Eq(byArathi[1].hostile, true, "zone-only hostile")

    -- Cross-boundary space queries, nameless/zoneless "?", and src-code false positive "p".
    local specialQueries = { "briggs mulgore", "mulgore bloodhoof", " mulgore", " ", " mulgore ", "?", "p" }
    local packedRes = {}
    for _, needle in ipairs(specialQueries) do
        packedRes[needle] = Copy(Q(needle))
    end
    Eq(#packedRes["briggs mulgore"], 1, "cross-boundary surname + zone match")
    Eq(packedRes["briggs mulgore"][1].guid, MOVE, "cross-boundary surname + zone guid")
    Eq(packedRes["briggs mulgore"][1].zone, "Mulgore", "cross-boundary surname + zone row")
    Eq(#packedRes["mulgore bloodhoof"], 1, "cross-boundary zone + subzone match")
    Eq(packedRes["mulgore bloodhoof"][1].guid, MOVE, "cross-boundary zone + subzone guid")
    Eq(packedRes["mulgore bloodhoof"][1].subZone, "Bloodhoof Village", "cross-boundary zone + subzone row")
    Eq(#packedRes[" mulgore"], 2, "leading space + zone matches both Mulgore strangers")
    Eq(#packedRes[" "], 5, "single space matches all five strangers")
    Eq(#packedRes[" mulgore "], 2, "leading and trailing space around zone matches both with subzones")

    local qMark = packedRes["?"]
    Eq(#qMark, 2, "searching '?' matches nameless and mapless-and-zoneless packed strangers")
    local qBy = {}
    for _, e in ipairs(qMark) do qBy[e.guid] = e end
    Check(qBy[ZONELESS] and qBy[NAMELESS], "both ZONELESS and NAMELESS matched '?'")
    Eq(qBy[ZONELESS] and qBy[ZONELESS].zone, "?", "mapless-and-zoneless row has '?' zone")
    Eq(qBy[NAMELESS] and qBy[NAMELESS].name, "?", "nameless stranger has '?' name")

    Eq(#packedRes["p"], 0, "searching 'p' does not falsely match packed 'plate' src codes")

    CheckClean("after QueryAll calls")

    -- Broken lines among valid packed strangers: skipped without raising.
    local BAD_STR = "Player-4620-00EA00F1"
    local BAD_TBL = "Player-4620-00EA00F2"
    local BAD_TORN = "Player-4620-00EA00F3"
    local badTbl = {}
    ns.db.strangers[BAD_STR] = "not a line at all"
    ns.db.strangers[BAD_TBL] = badTbl
    local sample = ns.db.strangers[MOVE]
    local a = sample:find(";", 1, true)
    local b = sample:find(";", a + 1, true)
    local tornLine = sample:sub(1, a) .. "Taran,Broken,x,y" .. sample:sub(b)
    ns.db.strangers[BAD_TORN] = tornLine

    local ok1, res1 = pcall(Q, "taran")
    Check(ok1, "QueryAll raised on broken lines (name): " .. tostring(res1))
    Eq(#res1, 1, "broken lines did not hide valid stranger")
    Eq(res1[1].guid, MOVE, "valid stranger returned despite broken lines")

    local ok2, res2 = pcall(Q, "mulgore")
    Check(ok2, "QueryAll raised on broken lines (zone): " .. tostring(res2))
    Eq(#res2, 2, "broken lines skipped on zone search")

    local ok3, res3 = pcall(Q, "not")
    Check(ok3, "QueryAll raised when broken text matched needle: " .. tostring(res3))
    Eq(#res3, 0, "broken line did not return as a match")

    Eq(ns.db.strangers[BAD_STR], "not a line at all", "broken string line left intact")
    Eq(ns.db.strangers[BAD_TBL], badTbl, "non-string entry left intact")
    Eq(ns.db.strangers[BAD_TORN], tornLine, "torn line left intact")
    CheckClean("after QueryAll with broken lines")

    -- Exact parity between packed and unpacked for cross-boundary, "?" and "p" queries.
    ns.db.strangers[BAD_STR], ns.db.strangers[BAD_TBL], ns.db.strangers[BAD_TORN] = nil, nil, nil
    ns.Strangers.UnpackAll()
    for _, needle in ipairs(specialQueries) do
        Same(Q(needle), packedRes[needle], "packed vs unpacked parity for " .. ("%q"):format(needle))
    end
end

--------------------------------------------------------------------------
Section("every walk over the records and the sightings knows of the lines")

-- pairs(), next() or a count over db.characters or db.sightings finds the
-- people who are tables, not the packed strangers. Each walk in the
-- sources is counted here, by file, once it unpacks or counts the packed
-- first (ns.Strangers' helpers) or is known not to need them. A new one fails
-- this until it does the same and is added: asking by GUID needs nothing.
local WALKS = {
    ["Core/AutoAdd.lua"] = 1,       -- Waiting: UnpackSeenOften
    ["Core/Characters.lua"] = 3,    -- FindByName: UnpackNamed; Count: the lines counted; Prune: Strangers.Prune
    ["Core/JourneyRecap.lua"] = 1,  -- FirstSightings: UnpackThose (only the diary's and the buffer's can matter)
    ["Core/People.lua"] = 1,        -- PencilledCount: Strangers.Pencilled
    -- Forget(nil): DropRows; DeleteAll: a line has no `seen` to clear;
    -- Rollup: UnpackRolling; Count: Strangers.Count; Since and OnDay: UnpackSeen;
    -- Days: Strangers.Days; QueryAll: SearchSightings.
    ["Core/Sightings.lua"] = 8,
}

-- The same stores named without a GUID asked of them and no walk on the
-- line: put in a local, a table or an argument, where a walk on another line
-- would not be seen above. Each is listed once whoever takes it is known to
-- ask by GUID only, or to unpack first.
local HANDED = {
    ["Core/Characters.lua"] = 1,    -- the store's Forget: wipe
    ["Core/Glimpse.lua"] = 1,       -- Hinge's ctx: asked by GUID
    -- Hinge and Why: asked by GUID (2); FirstSightings' guard, its walk
    -- listed above; the two ctx tables the plates and the recap build.
    ["Core/JourneyRecap.lua"] = 4,
    -- Record and RecordAt (a board's sighting after the match, 30 Nov
    -- 2026): ListFor asks by GUID; Forget(nil): wipe, with DropRows;
    -- Rollup: UnpackThose.
    ["Core/Sightings.lua"] = 4,
    -- Note.Guid: rawget by GUID (a table already), else Strangers.Packed,
    -- so a card's person is never unpacked.
    ["Features/Note/Kind.lua"] = 1,
}

-- Dev/ is read as well: its two walks say what they count (the tables,
-- beside the lines' own numbers).
WALKS["Dev/Diagnostics.lua"] = 1
WALKS["Dev/SightingsDebug.lua"] = 1

local function Bare(code)
    for _, name in ipairs({ "db.characters", "db.sightings", "ctx.characters" }) do
        local from = 1
        while true do
            local _, stop = code:find(name, from, true)
            if not stop then break end
            if not code:find("^[%w_%[]", stop + 1) then return true end
            from = stop + 1
        end
    end
    return false
end

local found, handed, total, late = {}, {}, 0, nil
local sources = assert(io.popen("find Core Capture UI Features Dev -name '*.lua' 2>/dev/null | sort"))
for file in sources:lines() do
    total = total + 1
    for line in io.lines(file) do
        local code = line:gsub("%-%-.*$", "")
        local walks = code:find("pairs(", 1, true) or code:find("next(", 1, true) or code:find("CountKeys(", 1, true)
        local store = code:find("db.characters", 1, true) or code:find("db.sightings", 1, true)
            or code:find("ctx.characters", 1, true)
        if walks and store then
            found[file] = (found[file] or 0) + 1
        elseif file ~= "Core/Strangers.lua" and Bare(code) then
            handed[file] = (handed[file] or 0) + 1
        end
        if code:find("ADDONS_UNLOADING", 1, true) then late = file end
    end
end
sources:close()
-- Strangers.Close leaves the stores plain: nothing may follow it.
Check(late == nil, tostring(late)
    .. " listens past PLAYER_LOGOUT, after the strangers are packed and the stores no longer unpack")
Check(total >= 50, "the sources not found from " .. (os.getenv("PWD") or "?"))
for file, n in pairs(found) do
    Eq(n, WALKS[file] or 0, "walks over the records or the sightings in " .. file
        .. " (unpack or count the packed strangers first, Core/Strangers.lua, then list it in tests/strangers.lua)")
end
for file, n in pairs(WALKS) do
    Eq(found[file] or 0, n, "a walk listed for " .. file .. " is gone: take it off the list in tests/strangers.lua")
end
for file, n in pairs(handed) do
    Eq(n, HANDED[file] or 0, "the records or the sightings handed on whole in " .. file
        .. " (whoever takes them must ask by GUID or unpack first, then list it in tests/strangers.lua)")
end
for file, n in pairs(HANDED) do
    Eq(handed[file] or 0, n, "a hand-on listed for " .. file .. " is gone: take it off the list in tests/strangers.lua")
end
