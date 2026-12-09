-- Strangers, packed (discussion #77; DAT-3).
--
-- Nearly everyone the diary knows is a stranger who walked past once: a
-- character record and a sighting row, kept for bufferDays in case they
-- come to matter. As tables that is five tables and some twenty values a
-- person, which SavedVariables writes a field a line: thirty thousand of
-- them came to 18 MB, and a game exit that hung for a minute.
--
-- So a stranger with nothing in the buffer -- outside the diary, not one of
-- the user's own, no interaction on record -- is saved packed, as the
-- route's segments are (Core/Journey.lua): one line of text, record and
-- rows together.
--
--   db.strangers[guid] = "identity;names;rows" or "identity;names;rows;summary"
--
-- (in memory; saved, since diary schema 10, joined into pages,
-- db.strangerPages: "Pages" below says how, and why).
--
--   identity  firstSeen,lastSeen,faction,class,race,sex,level,guild
--   names     first,surname[,firstSeen,lastSeen]            one a "/"
--   rows      time,last,level,mapID,x,y,me,src,hostile,zone,subZone   one a "/"
--   summary   first,last,count,levelMin,levelMax,hostile,days,lastDay,zones
--
-- Times after the first are seconds from the record's firstSeen (a row's
-- `last` from its own `time`); positions are thousandths of the map, as
-- Core/Location.lua rounds them; `me` is a place in db.strangerMe, the list of
-- the user's characters that wrote into this diary, which only ever grows.
--
-- Nothing else changes, and a packed stranger is no other kind of person.
-- In memory they are the same record in db.characters and the same rows in
-- db.sightings as before, and every reader gets them that way: they are
-- unpacked the first time anyone asks for that GUID (Attach, below), and
-- packed again at logout and at the next login (Pack). A diary saved
-- before strangers were packed is taken over by Core/DB.lua's
-- STEPS.diary[6]; both shapes are read wherever they are found all the
-- same, so a stranger who is a table is never in the way. What walks every
-- person instead of asking for one -- the roll-up, the Recently nearby
-- page's days, a search by name -- reads what it needs off the lines, or
-- unpacks the ones it wants first; each such place says so.
--
-- A line can say exactly what the tables said, or it is not written:
-- ToLine gives up on a field it does not know or a number it cannot spell,
-- and Pack reads every line it made back and compares before the tables
-- go. A record that does not fit simply stays a table, as all of them were.

local addonName, ns = ...

local Strangers = {}
ns.Strangers = Strangers

local find, sub, match, byte = string.find, string.sub, string.match, string.byte
local floor, ceil, concat = math.floor, math.ceil, table.concat

--------------------------------------------------------------------------
-- The words a line shortens
--------------------------------------------------------------------------

-- A class or race id says its token for these, so the line keeps the id
-- alone; any other pair is written out. Only ever a shorthand: a token that
-- is not here, or not the one its id has here, costs a few bytes more.
local CLASS = { "WARRIOR", "PALADIN", "HUNTER", "ROGUE", "PRIEST", "DEATHKNIGHT", "SHAMAN", "MAGE", "WARLOCK",
    "MONK", "DRUID", "DEMONHUNTER", "EVOKER" }
local RACE = { "Human", "Orc", "Dwarf", "NightElf", "Scourge", "Tauren", "Gnome", "Troll", "Goblin", "BloodElf",
    "Draenei" }

local FACTION = { Alliance = "A", Horde = "H", Neutral = "N" }
local SOURCE = { plate = "p", sweep = "w", target = "t", focus = "f", mouse = "m", say = "s", yell = "y",
    emote = "e" }

local function Flipped(codes)
    local words = {}
    for word, code in pairs(codes) do words[code] = word end
    return words
end
local FACTION_OF, SOURCE_OF = Flipped(FACTION), Flipped(SOURCE)

-- Everything a line can carry. A record, name, row or summary with any
-- other key stays a table: a field added later is kept, not dropped.
local RECORD = { guid = true, names = true, firstSeen = true, lastSeen = true, faction = true, level = true,
    class = true, classID = true, race = true, raceID = true, sex = true, guild = true, sightingSummary = true }
local NAME = { first = true, surname = true, firstSeen = true, lastSeen = true }
local ROW = { time = true, last = true, level = true, mapID = true, x = true, y = true, zone = true,
    subZone = true, hostile = true, src = true, me = true }
local SUMMARY = { first = true, last = true, count = true, levelMin = true, levelMax = true, hostile = true,
    zones = true, days = true, lastDay = true }

--------------------------------------------------------------------------
-- One line
--------------------------------------------------------------------------

local function Fits(t, allowed)
    for key in pairs(t) do
        if not allowed[key] then return false end
    end
    return true
end

-- A list with nothing but its 1..n.
local function Listed(t)
    local n = 0
    for _ in pairs(t) do n = n + 1 end
    return n == #t
end

-- A number tostring writes in full and tonumber reads back the same.
local function Whole(n)
    return type(n) == "number" and n == floor(n) and n > -1e12 and n < 1e12
end

local function Word(s)
    return type(s) == "string" and s ~= ""
end

-- Free text: the separators, the marks and the escape sign itself, as %XX.
-- A tab and a newline too since lines are saved in pages (below), where
-- they part a GUID from its line and one record from the next; Unescape
-- always read them, so a line written before still reads the same.
local function Escape(s)
    return (s:gsub("[%%;,/:=!\t\n]", function(c) return ("%%%02X"):format(byte(c)) end))
end

local function Unescape(s)
    return (s:gsub("%%(%x%x)", function(hex) return string.char(tonumber(hex, 16)) end))
end

local function Num(n)
    if n == nil then return "" end
    return tostring(n)
end

local function Text(s)
    if s == nil then return "" end
    return Escape(s)
end

-- A token and its id: "8" where the id says the token, "8:TOKEN" where it
-- does not, "8:!" for an id alone, ":TOKEN" for a token alone, "" for neither.
local function Pair(token, id, known)
    if id == nil then return token == nil and "" or (":" .. Escape(token)) end
    if token ~= nil and known[id] == token then return Num(id) end
    return Num(id) .. ":" .. (token == nil and "!" or Escape(token))
end

local function Unpair(text, known)
    if text == "" then return nil, nil end
    local id, token = match(text, "^(%-?%d*):(.*)$")
    if not id then
        id = tonumber(text)
        return known[id], id
    end
    id = id ~= "" and tonumber(id) or nil
    if token == "!" then return nil, id end
    return Unescape(token), id
end

-- A word with a one-letter code, or itself behind "=".
local function Coded(word, codes)
    if word == nil then return "" end
    return codes[word] or ("=" .. Escape(word))
end

local function Uncoded(text, words)
    if text == "" then return nil end
    if byte(text) == 61 then return Unescape(sub(text, 2)) end
    return words[text]
end

-- Which of the user's characters, as its place in the list.
local function Hand(hands, guid)
    for i = 1, #hands do
        if hands[i] == guid then return i end
    end
    hands[#hands + 1] = guid
    return #hands
end

-- A position as thousandths, or nothing where it is not one exactly.
local function Thousandths(v)
    local n = floor(v * 1000 + 0.5)
    if n / 1000 == v then return n end
end

local function SummaryToLine(s, first)
    if type(s) ~= "table" or not Fits(s, SUMMARY) then return nil end
    for key in pairs(SUMMARY) do
        if key ~= "zones" and s[key] ~= nil and not Whole(s[key]) then return nil end
    end

    local zones = ""
    if s.zones ~= nil then
        if type(s.zones) ~= "table" or next(s.zones) == nil then return nil end
        local list = {}
        for key, n in pairs(s.zones) do
            if not Whole(n) then return nil end
            if Whole(key) then
                list[#list + 1] = Num(key) .. ":" .. Num(n)
            elseif Word(key) then
                list[#list + 1] = "=" .. Escape(key) .. ":" .. Num(n)
            else
                return nil
            end
        end
        table.sort(list)
        zones = concat(list, "/")
    end

    return concat({ Num(s.first and s.first - first), Num(s.last and s.last - first), Num(s.count),
        Num(s.levelMin), Num(s.levelMax), Num(s.hostile), Num(s.days), Num(s.lastDay and s.lastDay - first),
        zones }, ",")
end

-- The record and its rows as a line, or nil where a line cannot say them
-- exactly. `rows` may be nil: someone on record who was never sighted.
local function ToLine(guid, record, rows, hands)
    if type(record) ~= "table" or not Fits(record, RECORD) then return nil end
    if record.guid ~= guid then return nil end

    local first, last = record.firstSeen, record.lastSeen
    if not (Whole(first) and Whole(last)) then return nil end
    for _, key in ipairs({ "level", "sex", "classID", "raceID" }) do
        if record[key] ~= nil and not Whole(record[key]) then return nil end
    end
    for _, key in ipairs({ "faction", "class", "race", "guild" }) do
        if record[key] ~= nil and not Word(record[key]) then return nil end
    end

    local head = concat({ Num(first), Num(last - first), Coded(record.faction, FACTION),
        Pair(record.class, record.classID, CLASS), Pair(record.race, record.raceID, RACE),
        Num(record.sex), Num(record.level), Text(record.guild) }, ",")

    if type(record.names) ~= "table" or not Listed(record.names) then return nil end
    local names = {}
    for i, name in ipairs(record.names) do
        if type(name) ~= "table" or not Fits(name, NAME) then return nil end
        if not Word(name.first) or (name.surname ~= nil and not Word(name.surname)) then return nil end
        if not (Whole(name.firstSeen) and Whole(name.lastSeen)) then return nil end
        -- The one name most people have was first and last seen when they were.
        if name.firstSeen == first and name.lastSeen == last then
            names[i] = Escape(name.first) .. "," .. Text(name.surname)
        else
            names[i] = concat({ Escape(name.first), Text(name.surname), Num(name.firstSeen - first),
                Num(name.lastSeen - first) }, ",")
        end
    end

    local lines = {}
    if rows ~= nil then
        if type(rows) ~= "table" or #rows == 0 or not Listed(rows) then return nil end
        for i, row in ipairs(rows) do
            if type(row) ~= "table" or not Fits(row, ROW) then return nil end
            if not Whole(row.time) or ns.SafeGUID(row.me) == nil then return nil end
            for _, key in ipairs({ "last", "level", "mapID" }) do
                if row[key] ~= nil and not Whole(row[key]) then return nil end
            end
            for _, key in ipairs({ "zone", "subZone", "src" }) do
                if row[key] ~= nil and not Word(row[key]) then return nil end
            end
            if row.hostile ~= nil and row.hostile ~= true then return nil end

            local x, y = row.x, row.y
            if x ~= nil then
                x = type(x) == "number" and Thousandths(x)
                if not x then return nil end
            end
            if y ~= nil then
                y = type(y) == "number" and Thousandths(y)
                if not y then return nil end
            end

            lines[i] = concat({ Num(row.time - first), Num(row.last and row.last - row.time), Num(row.level),
                Num(row.mapID), Num(x), Num(y), Num(Hand(hands, row.me)), Coded(row.src, SOURCE),
                row.hostile and "1" or "", Text(row.zone), Text(row.subZone) }, ",")
        end
    end

    local line = head .. ";" .. concat(names, "/") .. ";" .. concat(lines, "/")
    if record.sightingSummary ~= nil then
        local summary = SummaryToLine(record.sightingSummary, first)
        if not summary then return nil end
        line = line .. ";" .. summary
    end
    return line
end

local function Split(text, sep)
    local list, from = {}, 1
    while true do
        local at = find(text, sep, from, true)
        if not at then
            list[#list + 1] = sub(text, from)
            return list
        end
        list[#list + 1] = sub(text, from, at - 1)
        from = at + 1
    end
end

local function N(s)
    if s ~= "" then return tonumber(s) end
end

local function S(s)
    if s ~= "" then return Unescape(s) end
end

local function SummaryFromLine(text, first)
    local f = Split(text, ",")
    local function From(s)
        local n = N(s)
        return n and first + n
    end
    local summary = { first = From(f[1]), last = From(f[2]), count = N(f[3]), levelMin = N(f[4]),
        levelMax = N(f[5]), hostile = N(f[6]), days = N(f[7]), lastDay = From(f[8]) }
    if f[9] ~= "" then
        summary.zones = {}
        for _, entry in ipairs(Split(f[9], "/")) do
            local key, n = match(entry, "^(.*):(%-?%d+)$")
            if byte(key) == 61 then key = Unescape(sub(key, 2)) else key = tonumber(key) end
            summary.zones[key] = tonumber(n)
        end
    end
    return summary
end

-- A line as the record and the rows it was made from (rows nil where
-- there were none). Raises on a line that is not one: callers pcall.
local function FromLine(guid, line, hands)
    local part = Split(line, ";")
    local h = Split(part[1], ",")
    local first = tonumber(h[1])
    local record = { guid = guid, firstSeen = first, lastSeen = first + tonumber(h[2]), names = {} }
    record.faction = Uncoded(h[3], FACTION_OF)
    record.class, record.classID = Unpair(h[4], CLASS)
    record.race, record.raceID = Unpair(h[5], RACE)
    record.sex, record.level, record.guild = N(h[6]), N(h[7]), S(h[8])

    if part[2] ~= "" then
        for i, entry in ipairs(Split(part[2], "/")) do
            local f = Split(entry, ",")
            record.names[i] = { first = Unescape(f[1]), surname = S(f[2]),
                firstSeen = f[3] and first + tonumber(f[3]) or record.firstSeen,
                lastSeen = f[4] and first + tonumber(f[4]) or record.lastSeen }
        end
    end

    local rows
    if part[3] ~= "" then
        rows = {}
        for i, entry in ipairs(Split(part[3], "/")) do
            local f = Split(entry, ",")
            local time = first + tonumber(f[1])
            local x, y = N(f[5]), N(f[6])
            rows[i] = { time = time, last = f[2] ~= "" and time + tonumber(f[2]) or nil, level = N(f[3]),
                mapID = N(f[4]), x = x and x / 1000, y = y and y / 1000, me = hands[tonumber(f[7])],
                src = Uncoded(f[8], SOURCE_OF), hostile = f[9] == "1" or nil, zone = S(f[10]),
                subZone = S(f[11]) }
        end
    end

    if part[4] then record.sightingSummary = SummaryFromLine(part[4], first) end
    return record, rows
end

ns._test.StrangerToLine, ns._test.StrangerFromLine = ToLine, FromLine

local function Same(a, b)
    if type(a) ~= type(b) then return false end
    if type(a) ~= "table" then return a == b end
    for key, value in pairs(a) do
        if not Same(value, b[key]) then return false end
    end
    for key in pairs(b) do
        if a[key] == nil then return false end
    end
    return true
end

--------------------------------------------------------------------------
-- Reading a line without unpacking it
--------------------------------------------------------------------------

-- firstSeen, where the rows begin and end in the line (`from` past `to`
-- where there are none), and the first two semicolon positions (bounding
-- the names part). Nil for a line that is not one.
local function Parts(line)
    local a = find(line, ";", 1, true)
    local b = a and find(line, ";", a + 1, true)
    if not b then return nil end
    local first = tonumber(match(line, "^%-?%d+"))
    if not first then return nil end
    local c = find(line, ";", b + 1, true)
    return first, b + 1, c and c - 1 or #line, a, b
end

-- The next row at `at`: its time, its last, and where the one after begins.
local function Span(line, first, at)
    local _, stop, dt, dl = find(line, "^(%-?%d+),(%-?%d*),[^/;]*", at)
    if not stop then return nil end
    local time = first + dt
    return time, dl ~= "" and time + dl or time, stop + 2
end

local function LastSeen(line)
    local first, more = match(line, "^(%-?%d+),(%-?%d+)")
    return first and first + more
end

--------------------------------------------------------------------------
-- The store
--------------------------------------------------------------------------

-- A line that would not unpack, by GUID: left where it is, not tried again
-- on every lookup this session.
local broken = {}

-- A packed stranger, for Stays: no record to ask.
local LINE = {}

-- The spans UnpackSeen has been over every line for, since a line was last
-- written: nobody seen in one is still packed, so asking again (the
-- Recently nearby page, at every refresh) need not read them all again.
local swept, sweptCount = {}, 0

local function Unswept()
    wipe(swept)
    sweptCount = 0
end

--------------------------------------------------------------------------
-- Pages (.claude/features/paged-strangers.md)
--------------------------------------------------------------------------
--
-- A save file loads only while it holds at most ns.CONSTANT_LIMIT distinct
-- constants (Core/DB.lua), and a stranger saved as a key and a line is two
-- of them. So the lines are saved joined into pages: long strings of
-- records, a record `guid .. "\t" .. line`, records parted by "\n".
--
--   saved      db.strangerPages = { page, page, ... }     (no db.strangers)
--   in memory  db.strangers[guid] = line                  (no db.strangerPages)
--
-- Nothing in play changes: every reader and walk has the map as before.
-- Load splits the pages into it as the diary loads (InitDB, behind the
-- loading screen, R4); Close (Page) writes them again at logout and drops
-- the map (R7). Both shapes are read: an old map, or whatever of it is left
-- (below), merges with the pages, and a GUID in both keeps the map's line.
--
-- The pages loaded are kept as they came, with who is on which (`pageOf`),
-- so a logout writes only the pages that changed (R5). Every write to a
-- line goes through Put, which marks the page it was on dirty; a stranger
-- unpacked in play leaves their page, and packed again has none: those go
-- onto fresh pages at logout, with the session's new strangers. Dirty pages
-- are rebuilt in play, a page at a time, out of combat (Tick, R6); a page
-- that comes out under SMALL lets its people go to the fresh pages too, so
-- small pages merge. Whatever is still dirty at logout is rebuilt then.
--
-- A page is read back after it is built, as Pack reads a line back: one
-- that does not split into exactly its records is not used, and its people
-- stay in the map. So does anyone whose line cannot go on a page at all (a
-- value that is no text, a GUID or line with a tab or newline that FromLine
-- and ToLine cannot write again, someone Unpack cannot open): the map is
-- then saved beside the pages with just them in it, and the next load reads
-- them back from it.
--
-- A record in a page that is no stranger (no GUID before its tab, or
-- nothing after it), and a page that is no text, is never dropped and
-- never written into a page again (review, 7 Dec 2026): it is kept in
-- db.strangerUnread, saved as it is read,
--
--   db.strangerUnread = { "record\nrecord...", value, value, ... }
--
-- element 1 the records that are text, joined by "\n" (one constant; "" when
-- there are none), then whatever was no text, as it was. Nil when there is
-- nothing. Unlike the pages it stays in the diary while playing. Forgetting
-- someone drops the records that name their GUID; WipeData clears it.
--
-- A page costs one constant however many are on it: PAGE strangers to a
-- page, 100,000 strangers come to some 100 (R2). On disk a stranger costs
-- its GUID, its line and two bytes, against a key and a line before.

-- How many strangers a fresh page takes, and under how many a rebuilt page
-- lets its people go to the fresh ones (so small pages merge).
local PAGE = 1000
local SMALL = 250
Strangers.PAGE, Strangers.SMALL = PAGE, SMALL

-- Seconds a rebuild waits while the player is in combat.
local COMBAT_WAIT = 2

-- The bookkeeping of the diary in use, ns.db (Load): `text[p]` and
-- `count[p]` a page and how many are on it, `pageOf[guid]` the page they are
-- on, `dirty[p]` and `queue` the pages to rebuild, `unread` and `odd` the
-- records and the values that are no stranger (db.strangerUnread), and `map`
-- the map while it is put away (Page, Unpage). Nil for
-- any other table: a diary as saved (a step) has none, and writes to it
-- mark nothing.
local book

local function NewBook(d)
    return { d = d, text = {}, count = {}, pageOf = {}, dirty = {}, queue = {}, unread = {}, odd = {},
        unsplit = {}, nextId = 1 }
end

local function Book(d)
    if book and book.d == d then return book end
end

-- After Page, the map back where every reader looks, and the pages out of
-- the diary again: anything that asks for a line after a logout's Page
-- (Budget's rounds, a second Close) finds everyone. Saved like this, the
-- diary is in the map's shape, which loads as well.
--
-- Pages Load could not split (`unsplit`) stay in db.strangerPages either way.
local function Unpage(b)
    if not b.map then return end
    local unsplit = b.unsplit
    b.d.strangers, b.d.strangerPages, b.map = b.map, unsplit and unsplit[1] ~= nil and unsplit or nil, nil
end

-- Once Close is done (`closed`), the map is never put back: something that
-- runs after the logout (a late handler, a timer) and asks for the lines
-- gets them, but the diary stays as it will be written, paged and counted
-- (review RV7, 7 Dec 2026: Unpage there wrote the file as a map, uncounted).
-- Only Close's own steps put the map back, before it is closed.
local function Lines(d)
    if book and book.map and book.d == d then
        if book.closed then return book.map end
        Unpage(book)
    end
    if type(d.strangers) ~= "table" then d.strangers = {} end
    return d.strangers
end

local function Hands(d)
    if type(d.strangerMe) ~= "table" then d.strangerMe = {} end
    return d.strangerMe
end

local Schedule

local function Dirty(b, p)
    if b.dirty[p] then return end
    b.dirty[p] = true
    b.queue[#b.queue + 1] = p
    Schedule()
end

-- Every write to someone's line, `line` nil to take it away. Their page is
-- dirty; taken away, they are on none (packed again later, they go to a
-- fresh one). A line changed in place stays on its page, rebuilt with it.
local function Put(d, lines, guid, line)
    lines[guid] = line
    local b = Book(d)
    local p = b and b.pageOf[guid]
    if p == nil then return end
    if line == nil then b.pageOf[guid] = nil end
    Dirty(b, p)
end

-- The record at `from` in a page: its GUID and line, or nil and the text
-- for one that is no record (nil and nil for an empty one); and where the
-- next begins, nil past the end. The GUID ends at the first tab.
local function Record(text, from)
    local stop = find(text, "\n", from, true)
    local last = stop and stop - 1 or #text
    local after = stop and stop + 1
    if last < from then return nil, nil, after end
    local tab = find(text, "\t", from, true)
    if tab and tab > from and tab <= last then
        return sub(text, from, tab - 1), sub(text, tab + 1, last), after
    end
    return nil, sub(text, from, last), after
end

-- Whether a GUID and its line can be a record. An empty line cannot: read
-- back it would be no stranger.
local function Pageable(guid, line)
    return type(guid) == "string" and guid ~= "" and type(line) == "string" and line ~= ""
        and not find(guid, "[\t\n]") and not find(line, "[\t\n]")
end

-- db.strangerUnread (or a value of strangerPages that is no page) read into
-- `unread` (records, text) and `odd` (anything else). Empty records hold
-- nothing and are not kept.
local function ReadUnread(value, unread, odd)
    if type(value) == "string" then
        local at = 1
        while at do
            local stop = find(value, "\n", at, true)
            local rec = sub(value, at, stop and stop - 1 or #value)
            if rec ~= "" then unread[#unread + 1] = rec end
            at = stop and stop + 1
        end
    elseif value ~= nil then
        odd[#odd + 1] = value
    end
end

local function ReadUnreadList(list, unread, odd)
    if type(list) ~= "table" then return ReadUnread(list, unread, odd) end
    local reached = 0
    for i, value in ipairs(list) do
        reached = i
        ReadUnread(value, unread, odd)
    end
    for key, value in pairs(list) do
        if type(key) ~= "number" or key < 1 or key > reached or key ~= floor(key) then
            ReadUnread(value, unread, odd)
        end
    end
end

-- The saved form of `unread` and `odd`, nil for none.
local function UnreadSaved(unread, odd)
    if #unread == 0 and #odd == 0 then return nil end
    local out = { concat(unread, "\n") }
    for i = 1, #odd do out[#out + 1] = odd[i] end
    return out
end

local function KeepUnread(b)
    b.d.strangerUnread = UnreadSaved(b.unread, b.odd)
end

-- gs[i] and ls[i], from..to (from <= to), as a page, read back: nil where
-- the text does not split into exactly them, in order.
local function Build(gs, ls, from, to)
    local parts, k = {}, 0
    for i = from, to do
        k = k + 1
        parts[k] = gs[i] .. "\t" .. ls[i]
    end
    local text = concat(parts, "\n")
    local at, i = 1, from
    while at do
        local guid, line, after = Record(text, at)
        if i > to or guid ~= gs[i] or line ~= ls[i] then return nil end
        i, at = i + 1, after
    end
    if i ~= to + 1 then return nil end
    return text
end

-- The lines one by one: `for guid, line in NextLine, lines`. A value that
-- is not text (a save damaged, or edited by hand) is nobody's line: it is
-- passed over and left where it is, and no walk stops at it.
local function NextLine(lines, guid)
    local line
    repeat
        guid, line = next(lines, guid)
    until guid == nil or type(line) == "string"
    return guid, line
end

-- Whether `guid` is packed: a line of theirs is in the diary, opened or not.
function Strangers.Packed(guid)
    local d = ns.db
    return d ~= nil and type(d.strangers) == "table" and type(d.strangers[guid]) == "string"
end

-- `guid` unpacked into the stores: the record into db.characters and the
-- rows into db.sightings, where every reader looks. Returns the record.
--
-- A record already there is the newer word on them (it can only be, with a
-- line still about, if the stores were written past this file), so it
-- stays, and the line gives it what it alone held: the older rows, an
-- earlier first sighting, a summary.
--
-- Everything that can fail is done before anything is written: a line that
-- does not open, or one that will not go together with what is beside it (a
-- record that is not one, a row without its time), is left as it is, with
-- the tables as they were, and marked broken for the session.
function Strangers.Unpack(guid)
    local d = ns.db
    if not d then return nil end
    local lines = Lines(d)
    local line = lines[guid]
    if type(line) ~= "string" or broken[guid] == line then return nil end

    local characters, sightings = d.characters, d.sightings
    local there, newer = rawget(characters, guid), rawget(sightings, guid)

    local ok, record, rows = pcall(function()
        local record, rows = FromLine(guid, line, Hands(d))
        assert(Whole(record.firstSeen) and Whole(record.lastSeen))
        if there ~= nil then
            assert(type(there) == "table")
            assert(there.firstSeen == nil or type(there.firstSeen) == "number")
        end
        if newer ~= nil then
            assert(type(newer) == "table")
            if rows then
                for i = 1, #newer do rows[#rows + 1] = newer[i] end
                table.sort(rows, function(a, b) return a.time < b.time end)
            else
                rows = newer
            end
        end
        return record, rows
    end)
    if not ok then
        broken[guid] = line
        return nil
    end

    Put(d, lines, guid, nil)
    if there then
        if record.firstSeen < (there.firstSeen or math.huge) then there.firstSeen = record.firstSeen end
        there.sightingSummary = there.sightingSummary or record.sightingSummary
    else
        rawset(characters, guid, record)
    end
    if rows then rawset(sightings, guid, rows) end

    return rawget(characters, guid)
end

-- Asked for someone who is not there as a table: unpacked, if packed.
local UNPACKS = {
    __index = function(store, guid)
        local d = ns.db
        local lines = d and d.strangers
        if not lines or lines[guid] == nil then return nil end
        Strangers.Unpack(guid)
        return rawget(store, guid)
    end,
}

-- db.characters[guid] and db.sightings[guid] unpack a packed stranger, so
-- no reader has to know anyone is packed. On the diary in use; again after
-- anything that replaces the two tables (ns.WipeData).
--
-- Not once Close is done (RV7, 7 Dec 2026): the stores are left plain for
-- the client to write, and a late call (a handler, a timer, a walk's Each)
-- must not put the metatable back on tables about to be saved. Close opens
-- the book again at its start, so a second Close still attaches.
function Strangers.Attach()
    local d = ns.db
    if not d then return end
    local b = Book(d)
    if b and b.closed then return end
    Lines(d)
    Hands(d)
    for _, key in ipairs({ "characters", "sightings" }) do
        local store = d[key]
        if type(store) == "table" and getmetatable(store) ~= UNPACKS then setmetatable(store, UNPACKS) end
    end
end

local function Detach()
    local d = ns.db
    if not d then return end
    for _, key in ipairs({ "characters", "sightings" }) do
        local store = d[key]
        if type(store) == "table" and getmetatable(store) == UNPACKS then setmetatable(store, nil) end
    end
end

-- Whether an import keeps `guid` (Core/Import/Store.lua's KeepsPerson),
-- asked of `d` itself: Pack runs on a diary as saved too (STEPS.diary[6]),
-- before ns.db or that file is there.
local function Imported(d, guid)
    local imports = d.imports
    if type(imports) ~= "table" then return false end
    for _, s in pairs(imports) do
        if type(s) == "table" and type(s.people) == "table" and s.people[guid] ~= nil then return true end
    end
    return false
end

-- Whether `guid` has to stay a table: the diary's people and the user's own
-- keep their history as it is, and someone in the buffer may come to
-- matter (Core/JourneyRecap.lua walks the records for those). So does
-- someone an import keeps (.claude/features/rt60-import.md): their record
-- is never pruned or limited, and they are in imported sessions by GUID.
local function Stays(d, guid, record, own)
    return record.isSelf or guid == ns.ownGUID or own[guid] ~= nil
        or (type(d.diary) == "table" and d.diary[guid] ~= nil)
        or (type(d.interactions) == "table" and d.interactions[guid] ~= nil)
        or Imported(d, guid)
end

-- Every stranger who can be, packed: in the diary in use, or in `d`, a
-- diary as saved. Each line is read back and compared before the tables
-- go: one that does not come back the same is not kept. Returns how many
-- were packed.
function Strangers.Pack(d)
    d = d or ns.db
    if not d or type(d.characters) ~= "table" then return 0 end
    local characters = d.characters
    local sightings = type(d.sightings) == "table" and d.sightings or {}
    local lines, hands = Lines(d), Hands(d)
    local own = ns.OwnCharacters() or {}

    local n = 0
    for guid, record in pairs(characters) do
        if ns.SafeGUID(guid) and type(record) == "table" and not Stays(d, guid, record, own) then
            -- A line of them as well (Unpack says how that can be): the
            -- record takes what it held, and the two go on as one.
            if lines[guid] ~= nil and d == ns.db then Strangers.Unpack(guid) end
            local rows = rawget(sightings, guid)
            local ok, line = pcall(ToLine, guid, record, rows, hands)
            if ok and line and lines[guid] == nil then
                local read, back, backRows = pcall(FromLine, guid, line, hands)
                if read and Same(record, back) and Same(rows, backRows) then
                    Put(d, lines, guid, line)
                    characters[guid] = nil
                    if rows ~= nil then sightings[guid] = nil end
                    n = n + 1
                end
            end
        end
    end
    if n > 0 then Unswept() end
    return n
end

--------------------------------------------------------------------------
-- Pages: load, rebuild, write
--------------------------------------------------------------------------

-- A line with a tab or newline in it (written before Escape knew them)
-- written again through FromLine and ToLine, read back the same; nil where
-- that cannot be done (R3).
local function Fix(guid, line, hands)
    local ok, record, rows = pcall(FromLine, guid, line, hands)
    if not ok then return nil end
    local made, new = pcall(ToLine, guid, record, rows, hands)
    if not made or type(new) ~= "string" or find(new, "[\t\n]") then return nil end
    local read, back, backRows = pcall(FromLine, guid, new, hands)
    if read and Same(record, back) and Same(rows, backRows) then return new end
end

-- gs and ls (1..n) in the order they were last seen, oldest first, a GUID
-- breaking a tie: a page then holds strangers seen about the same time, so
-- forgetting those seen longest ago (Limit, the save budget) empties whole
-- pages, rather than thinning every one. A line whose head cannot be read
-- counts as the oldest.
local function ByLastSeen(gs, ls, n)
    local order, last = {}, {}
    for i = 1, n do
        order[i] = i
        last[i] = LastSeen(ls[i]) or -math.huge
    end
    table.sort(order, function(a, b)
        if last[a] ~= last[b] then return last[a] < last[b] end
        return gs[a] < gs[b]
    end)
    local g2, l2 = {}, {}
    for i = 1, n do
        g2[i], l2[i] = gs[order[i]], ls[order[i]]
    end
    return g2, l2
end

-- How long the last Load's split took, in milliseconds (nil where the
-- client has no clock): for the probe and /sd diagnostics.
local loadTime

-- One saved page split, for Load: its strangers into gs/ls, what is no
-- stranger into `unread`. Writes nothing else, so a page that raises part
-- way leaves no trace (Load keeps it as it was).
local function SplitPage(page, gs, ls, unread)
    local n, at = 0, 1
    while at do
        local guid, line, after = Record(page, at)
        if guid and line ~= "" then
            n = n + 1
            gs[n], ls[n] = guid, line
        elseif guid then
            unread[#unread + 1] = guid .. "\t"
        elseif line then
            unread[#unread + 1] = line
        end
        at = after
    end
    return n
end

-- The diary loaded (InitDB, after its steps and defaults, R4): the saved
-- pages split into the map, at once, behind the loading screen. The pages
-- are kept as they came, out of the diary (the map is what is in it while
-- playing), and who is on which. A GUID already in the map as a line, or on
-- a page before, keeps that line: the page with the other one is dirty, so
-- it is written again without it. A value in the map that is no text
-- (damaged) does not win over a page's line: it goes to db.strangerUnread
-- as it is, and the page's line is theirs (review RV9, 7 Dec 2026).
--
-- Each page is split apart first and taken in only once it has split whole
-- (review RV6): a page that raises is kept as it was, in db.strangerPages,
-- which while playing holds only such pages (`unsplit`); Page writes them
-- back as they are, and so does a map-shaped save. Nobody on them is in
-- the map, so nobody is twice. The error goes to the error handler.
-- tests/: `ns._test.FailStrangerLoad = n` makes the n-th page raise.
function Strangers.Load(d)
    d = d or ns.db
    if type(d) ~= "table" then
        book = nil
        return
    end
    local started = debugprofilestop and debugprofilestop()
    book = NewBook(d)
    local b = book
    local pages = d.strangerPages
    local lines = Lines(d)
    ReadUnreadList(d.strangerUnread, b.unread, b.odd)
    if pages ~= nil and type(pages) ~= "table" then pages = { pages } end
    local unsplit = {}
    if pages then
        local text, count, pageOf, unread = b.text, b.count, b.pageOf, b.unread
        local nth = 0
        for _, page in next, pages do
            if type(page) ~= "string" then
                b.odd[#b.odd + 1] = page
            else
                nth = nth + 1
                local gs, ls, more = {}, {}, {}
                local ok, n = pcall(function()
                    local fail = ns._test.FailStrangerLoad
                    if fail == nth then error("Strangers: a page would not split (test)") end
                    return SplitPage(page, gs, ls, more)
                end)
                if not ok then
                    unsplit[#unsplit + 1] = page
                    if geterrorhandler then geterrorhandler()(n) end
                else
                    local p = b.nextId
                    b.nextId = p + 1
                    local kept, stale = 0, #more > 0
                    for i = 1, #more do unread[#unread + 1] = more[i] end
                    for i = 1, n do
                        local guid, line = gs[i], ls[i]
                        local was = lines[guid]
                        if was == nil or type(was) ~= "string" then
                            if was ~= nil then b.odd[#b.odd + 1] = was end
                            lines[guid], pageOf[guid] = line, p
                            kept = kept + 1
                        else
                            stale = true
                        end
                    end
                    if kept > 0 then
                        text[p], count[p] = page, kept
                        if stale then Dirty(b, p) end
                    end
                end
            end
        end
    end
    b.unsplit = unsplit
    d.strangerPages = unsplit[1] ~= nil and unsplit or nil
    KeepUnread(b)
    loadTime = started and debugprofilestop() - started
end

function Strangers.LoadTime()
    return loadTime
end

-- Page `p` written again from who is still on it, with their lines as they
-- are now. Writes no line: someone whose line cannot go on a page is let go
-- (no page), and Page deals with them at logout. Under SMALL, or a page
-- that does not read back, everyone on it is let go, to the fresh pages.
local function Rebuild(b, p)
    b.dirty[p] = nil
    local old = b.text[p]
    if not old then return end
    local lines, pageOf = Lines(b.d), b.pageOf
    local gs, ls, n, took = {}, {}, 0, {}
    local at = 1
    while at do
        local guid, _, after = Record(old, at)
        if guid and pageOf[guid] == p and not took[guid] then
            took[guid] = true
            local line = lines[guid]
            if Pageable(guid, line) then
                n = n + 1
                gs[n], ls[n] = guid, line
            else
                pageOf[guid] = nil
            end
        end
        at = after
    end
    local text = n >= SMALL and Build(gs, ls, 1, n)
    if text then
        b.text[p], b.count[p] = text, n
    else
        b.text[p], b.count[p] = nil, nil
        for i = 1, n do pageOf[gs[i]] = nil end
    end
end

-- The rebuild in play (R6): one dirty page a timer, never two in a frame,
-- and none in combat. A book replaced since (a wipe, another load) or put
-- away for the logout stops it.
local scheduled

local function Tick(b)
    if scheduled == b then scheduled = nil end
    if book ~= b or b.map then return end
    if InCombatLockdown and InCombatLockdown() then
        scheduled = b
        ns.After(COMBAT_WAIT, function() Tick(b) end)
        return
    end
    local queue = b.queue
    while #queue > 0 do
        local p = table.remove(queue)
        if b.dirty[p] then
            local ok, err = pcall(Rebuild, b, p)
            if not ok then
                -- Left for the logout to try again; not queued, or it
                -- would be tried every frame.
                b.dirty[p] = true
                if geterrorhandler then geterrorhandler()(err) end
            end
            break
        end
    end
    if #queue > 0 then Schedule() end
end

Schedule = function()
    local b = book
    if not b or scheduled == b or b.map then return end
    scheduled = b
    ns.After(0, function() Tick(b) end)
end

-- The pages as they will be written (R7): who is still on a clean page is
-- counted against it (one gone without Put makes it dirty), every dirty page
-- is rebuilt, and whoever has no page goes onto fresh ones, PAGE a page.
-- A line that cannot be a record is written again (Fix), or its stranger
-- unpacked; one that is neither, a value that is no text, or a page that
-- would not read back, stays in the map. Then the pages go into the diary
-- and the map out of it, but for those; the map is kept (b.map) for Unpage.
-- Returns the pages.
local function Page(d)
    -- A diary that was never loaded through Load (a test that sets ns.db
    -- itself): loaded now, so pages and unread records it holds are read
    -- in, never written over.
    -- tests/: the next `ns._test.FailStrangerPage` pages fail, as a fault
    -- in here would (Close's fallbacks).
    local fail = ns._test.FailStrangerPage
    if type(fail) == "number" and fail > 0 then
        ns._test.FailStrangerPage = fail - 1
        error("Strangers: a page failed (test)")
    end
    local b = Book(d)
    if not b then
        Strangers.Load(d)
        b = book
    end
    local lines = Lines(d)
    local text, count, pageOf, dirty = b.text, b.count, b.pageOf, b.dirty
    -- Pages Load could not split, carried as they are (RV6): while playing
    -- they are all db.strangerPages holds.
    local carry, saved = {}, d.strangerPages
    if type(saved) == "table" then
        for _, v in next, saved do carry[#carry + 1] = v end
    elseif saved ~= nil then
        carry[1] = saved
    end
    b.unsplit = carry

    local seen = {}
    for guid, line in next, lines do
        local p = pageOf[guid]
        if p ~= nil then
            if text[p] == nil or type(line) ~= "string" then
                pageOf[guid] = nil
            elseif not dirty[p] then
                seen[p] = (seen[p] or 0) + 1
            end
        end
    end
    for p, n in pairs(count) do
        if not dirty[p] and seen[p] ~= n then dirty[p] = true end
    end
    for p in pairs(dirty) do Rebuild(b, p) end
    wipe(b.queue)

    local hands = Hands(d)
    local gs, ls, n = {}, {}, 0
    local kept, unfit = {}, {}
    for guid, line in next, lines do
        if pageOf[guid] == nil then
            if Pageable(guid, line) then
                n = n + 1
                gs[n], ls[n] = guid, line
            elseif type(guid) == "string" and guid ~= "" and not find(guid, "[\t\n]")
                and type(line) == "string" then
                unfit[#unfit + 1] = guid
            else
                kept[guid] = line
            end
        end
    end
    for _, guid in ipairs(unfit) do
        local line = lines[guid]
        local new = Fix(guid, line, hands)
        if new then
            Put(d, lines, guid, new)
            n = n + 1
            gs[n], ls[n] = guid, new
        elseif not (d == ns.db and Strangers.Unpack(guid)) then
            kept[guid] = line
        end
    end

    gs, ls = ByLastSeen(gs, ls, n)
    for from = 1, n, PAGE do
        local to = from + PAGE - 1
        if to > n then to = n end
        local page = Build(gs, ls, from, to)
        if page then
            local p = b.nextId
            b.nextId = p + 1
            text[p], count[p] = page, to - from + 1
            for i = from, to do pageOf[gs[i]] = p end
        else
            for i = from, to do kept[gs[i]] = ls[i] end
        end
    end

    local ids = {}
    for p in pairs(text) do ids[#ids + 1] = p end
    table.sort(ids)
    local out = {}
    for i, p in ipairs(ids) do out[i] = text[p] end
    for _, v in ipairs(carry) do out[#out + 1] = v end

    d.strangerPages = out[1] ~= nil and out or nil
    d.strangers = next(kept) ~= nil and kept or nil
    b.map = lines
    return out
end

-- STEPS.diary[10] (Core/DB.lua): a diary as saved, its map turned into
-- pages. No bookkeeping, no unpacking (no ns.db yet): whoever cannot go on
-- a page stays in `t.strangers`, the rest is in `t.strangerPages`, PAGE a
-- page, and what is no stranger in `t.strangerUnread`, the shape Load and
-- Close keep. Pages already there come first, less anyone the map has (the
-- map's line wins), so a second run makes the same pages again.
function Strangers.PageSaved(t)
    if type(t) ~= "table" or type(t.strangers) ~= "table" then return end
    local map, hands = t.strangers, Hands(t)
    local gs, ls, n = {}, {}, 0
    local took, kept, unread, odd = {}, {}, {}, {}
    ReadUnreadList(t.strangerUnread, unread, odd)

    local pages = t.strangerPages
    if pages ~= nil and type(pages) ~= "table" then pages = { pages } end
    local function Read(page)
        if type(page) ~= "string" then
            odd[#odd + 1] = page
            return
        end
        local at = 1
        while at do
            local guid, line, after = Record(page, at)
            if guid and line == "" then
                unread[#unread + 1] = guid .. "\t"
            elseif guid then
                -- Only a line in the map wins over the page's; a value
                -- there that is no text goes to strangerUnread (RV9).
                local was = map[guid]
                if (was == nil or type(was) ~= "string") and not took[guid] then
                    took[guid] = true
                    if was ~= nil then odd[#odd + 1] = was end
                    local fit = Pageable(guid, line) and line or Fix(guid, line, hands)
                    if fit then
                        n = n + 1
                        gs[n], ls[n] = guid, fit
                    else
                        kept[guid] = line
                    end
                end
            elseif line then
                unread[#unread + 1] = line
            end
            at = after
        end
    end
    -- In order; then, from a hand-edited list with holes, what ipairs did
    -- not reach (ByLastSeen orders the strangers by when anyway).
    local reached = 0
    for i, page in ipairs(pages or {}) do
        reached = i
        Read(page)
    end
    if pages then
        for key, page in pairs(pages) do
            if type(key) ~= "number" or key < 1 or key > reached or key ~= floor(key) then Read(page) end
        end
    end

    -- The map in GUID order, so what it brings does not depend on a walk's
    -- order (ByLastSeen orders them all again, by when, below).
    local guids = {}
    for guid in pairs(map) do
        if type(guid) == "string" then guids[#guids + 1] = guid else kept[guid] = map[guid] end
    end
    table.sort(guids)
    for _, guid in ipairs(guids) do
        local line = map[guid]
        if not took[guid] then
            took[guid] = true
            if type(line) == "string" and Pageable(guid, line) then
                n = n + 1
                gs[n], ls[n] = guid, line
            else
                local new = type(line) == "string" and guid ~= "" and not find(guid, "[\t\n]")
                    and Fix(guid, line, hands)
                if new then
                    n = n + 1
                    gs[n], ls[n] = guid, new
                else
                    kept[guid] = line
                end
            end
        end
    end

    gs, ls = ByLastSeen(gs, ls, n)
    local out = {}
    for from = 1, n, PAGE do
        local to = from + PAGE - 1
        if to > n then to = n end
        local page = Build(gs, ls, from, to)
        if page then
            out[#out + 1] = page
        else
            for i = from, to do kept[gs[i]] = ls[i] end
        end
    end
    t.strangerPages = out[1] ~= nil and out or nil
    t.strangers = next(kept) ~= nil and kept or nil
    t.strangerUnread = UnreadSaved(unread, odd)
end

-- About how many pages a logout would write now: those kept, and the
-- fresh ones the strangers on none would fill. For the save-room bar
-- (Core/SaveParts.lua), which meets the map while playing, two constants a
-- stranger, where the file will hold about one a page. A walk of the lines.
function Strangers.PageCount()
    local d = ns.db
    if not d then return 0 end
    local b = Book(d)
    local pages, fresh = 0, 0
    if b then
        for _ in pairs(b.text) do pages = pages + 1 end
    end
    for guid in NextLine, Lines(d) do
        if not (b and b.pageOf[guid]) then fresh = fresh + 1 end
    end
    return pages + ceil(fresh / PAGE)
end

-- Tests watch the pages (tests/paged_strangers.lua): { pages = { [p] = text
-- or false }, dirty = { [p] = true } }, copies.
ns._test.StrangerPages = function()
    local out = { pages = {}, dirty = {} }
    if not book then return out end
    for p = 1, book.nextId - 1 do out.pages[p] = book.text[p] or false end
    for p in pairs(book.dirty) do out.dirty[p] = true end
    return out
end

-- /sd sightings unpack (Dev/): this session is saved as tables, the diary
-- as it was before strangers were packed, for a build without this file to
-- read. The next login under this one packs them again.
local held = false

function Strangers.Hold(on)
    held = on and true or false
end

-- PLAYER_LOGOUT, once every handler of it has run (Core/Events.lua): the
-- strangers are packed again, and the two stores are left plain tables for
-- the client to write. From here on they no longer unpack: asking for a
-- packed stranger finds nobody, and writing to one would put a blank record
-- beside their line. So nothing may run after this in a logout, and no
-- source listens for ADDONS_UNLOADING, the one event that follows
-- (tests/strangers.lua holds that).
--
-- The order (R7): Pack; the lines into pages, the map out of the diary
-- (Page: the session's to fresh pages, what is still dirty rebuilt, each
-- page read back); the save budget, counting the diary as written; Detach.
--
-- Every step is guarded, and each one runs whatever the one before did
-- (review, 7 Dec 2026): a map-shaped save is two constants a stranger, and
-- uncounted it can be past what the client loads. So Pack failing still
-- pages; a Page that fails is tried once more at once, the map put back
-- between; and after the budget, a diary that is not paged (the budget
-- raised, or took the map out) is paged again. The diary is saved in the
-- map's shape only where paging itself failed twice; the budget then
-- counted that shape, and forgets as a map needs.
function Strangers.Close()
    local d = ns.db
    local errors = {}
    -- Open again for Close's own steps (a second Close); closed at the end.
    local open = d and Book(d)
    if open then open.closed = nil end
    local function Guarded(fn, ...)
        local ok, err = pcall(fn, ...)
        if not ok then errors[#errors + 1] = err end
        return ok, err
    end

    local n = 0
    Guarded(function()
        Strangers.Attach()
        if held then Strangers.UnpackAll() else n = Strangers.Pack() end
    end)

    local failed = 0
    local function TryPage()
        if not d then return true end
        local ok = Guarded(Page, d)
        if not ok then
            failed = failed + 1
            local b = Book(d)
            if b then Unpage(b) end
        end
        return ok
    end
    if not TryPage() then TryPage() end

    -- The save budget, last of all that changes the diary in a logout: the
    -- count is of the diary as it will be written.
    Guarded(Strangers.Budget)
    if d and failed < 2 then
        local b = Book(d)
        -- Paged again: the budget's record is counted again, of the file
        -- as it will be written (Remeasure).
        if not (b and b.map) and TryPage() then Guarded(Strangers.Remeasure) end
    end

    -- Whatever happened above, the stores are left plain before an error
    -- is handed on (review 2 Dec 2026: a handler that throws itself must
    -- not come between).
    Guarded(Detach)
    local b = d and Book(d)
    if b then b.closed = true end
    if geterrorhandler then
        for _, err in ipairs(errors) do geterrorhandler()(err) end
    end
    return n
end

-- PRV-3, before the stores below it in the list: someone forgotten who is
-- still packed must not be unpacked by a later store asking after them.
-- Everyone (ns.WipeData): the diary is fresh tables by then, so they are
-- attached again, and the pages are forgotten with the map: a fresh book,
-- before the map is asked for (an old one put away must not come back).
-- One person: their line goes through Put (their page is dirty, so it is
-- written again without them), and a record in db.strangerUnread that has
-- their GUID in it goes too. A value there that is no text cannot be
-- searched and stays.
ns.RegisterStore("strangers", function(guid)
    local d = ns.db
    if not d then return end
    if guid == nil then
        local b = Book(d)
        if b then b.map = nil end
        book = NewBook(d)
        d.strangerPages, d.strangerUnread = nil, nil
        wipe(Lines(d))
        wipe(Hands(d))
        wipe(broken)
        Unswept()
        Strangers.Attach()
        return
    end
    if not Book(d) then Strangers.Load(d) end
    Put(d, Lines(d), guid, nil)
    broken[guid] = nil
    local b = Book(d)
    if b and type(guid) == "string" then
        local unread, went = b.unread, false
        for i = #unread, 1, -1 do
            if find(unread[i], guid, 1, true) then
                table.remove(unread, i)
                went = true
            end
        end
        if went then KeepUnread(b) end
        -- A page Load could not split: the lines that name them, out.
        local unsplit = b.unsplit
        for i = 1, #unsplit do
            local page = unsplit[i]
            if type(page) == "string" and find(page, guid, 1, true) then
                local keep, at = {}, 1
                while at do
                    local stop = find(page, "\n", at, true)
                    local rec = sub(page, at, stop and stop - 1 or #page)
                    if not find(rec, guid, 1, true) then keep[#keep + 1] = rec end
                    at = stop and stop + 1
                end
                unsplit[i] = concat(keep, "\n")
            end
        end
        if not b.map then d.strangerPages = unsplit[1] ~= nil and unsplit or nil end
    end
end)

--------------------------------------------------------------------------
-- For what walks everyone
--------------------------------------------------------------------------
--
-- pairs() over db.characters or db.sightings finds the people who are
-- tables. Each walk that must not miss a packed stranger calls one of
-- these first: to unpack the ones it is about, or to count them as they are.

local function Each()
    if not ns.db then return NextLine, {} end
    Strangers.Attach()
    return NextLine, Lines(ns.db)
end

function Strangers.UnpackAll()
    local n = 0
    for guid in Each() do
        if Strangers.Unpack(guid) then n = n + 1 end
    end
    return n
end

-- Those among `keys` (a table keyed by GUID: the diary, the buffer).
function Strangers.UnpackThose(keys)
    if type(keys) ~= "table" or not ns.db then return end
    local lines = Lines(ns.db)
    if next(lines) == nil then return end
    for guid in pairs(keys) do
        if lines[guid] ~= nil then Strangers.Unpack(guid) end
    end
end

-- Those with a row that began before `cutoff`: the roll-up's (SIG-7).
function Strangers.UnpackRolling(cutoff)
    for guid, line in Each() do
        local first, from, to = Parts(line)
        if first and from <= to then
            local time = Span(line, first, from)
            if time and time < cutoff then Strangers.Unpack(guid) end
        end
    end
end

-- Those with a row that began before `to` and was last seen at or after
-- `from`: a day's people, or everyone seen since.
function Strangers.UnpackSeen(from, to)
    local span = from .. ":" .. to
    if swept[span] then return end

    for guid, line in Each() do
        local first, at, stop = Parts(line)
        while first and at <= stop do
            local time, last, after = Span(line, first, at)
            if not time then break end
            if time < to and last >= from then
                Strangers.Unpack(guid)
                break
            end
            at = after
        end
    end

    -- "Since" is asked with a new moment each time: not kept without end.
    if sweptCount >= 64 then Unswept() end
    swept[span], sweptCount = true, sweptCount + 1
end

-- Those with at least `n` rows. With `test`, only those of them that
-- `test(guid, record, rows)` says yes to, asked of the line read into a
-- record and rows of its own (nothing written; a line that does not open
-- is passed over): Auto-Add's backfill weighs a rule's count and filters
-- on the line, and only who passes is unpacked (code review 28 Nov 2026,
-- #7: a rule of two once unpacked most of the lines and kept them so).
function Strangers.UnpackSeenOften(n, test)
    local hands = ns.db and Hands(ns.db)
    for guid, line in Each() do
        local first, at, stop = Parts(line)
        if first and at <= stop then
            local rows = 1
            while rows < n do
                at = find(line, "/", at, true)
                if not at or at > stop then break end
                rows, at = rows + 1, at + 1
            end
            if rows >= n then
                local yes = true
                if test then
                    local ok, record, list = pcall(FromLine, guid, line, hands)
                    yes = ok and test(guid, record, list or {}) and true or false
                end
                if yes then Strangers.Unpack(guid) end
            end
        end
    end
end

-- Those with `first` (lower case, as Characters.FindByName compares) among
-- their names. A wide net: the caller compares the names properly.
function Strangers.UnpackNamed(first)
    local needle = Escape(first):lower()
    for guid, line in Each() do
        local a = find(line, ";", 1, true)
        local b = a and find(line, ";", a + 1, true)
        if b and find(sub(line, a + 1, b - 1):lower(), needle, 1, true) then Strangers.Unpack(guid) end
    end
end

-- Check one lowercased term against a packed line's names and each row's
-- mapID (via `mapMatch`), zone, and subZone -- never non-place fields like
-- timestamps, coords, or `src`.
local function TermHits(term, rawNames, namesLower, line, from, to, mapMatch, rowsPart)
    if term == "" then return true, rowsPart end
    if find(namesLower, term, 1, true) then return true, rowsPart end
    if rawNames == "" and find("?", term, 1, true) then return true, rowsPart end

    if not rowsPart then rowsPart = sub(line, from, to) end

    local at = 1
    while at do
        local id, zone, subZone = match(
            rowsPart,
            "^[^,/]*,[^,/]*,[^,/]*,([^,/]*),[^,/]*,[^,/]*,[^,/]*,[^,/]*,[^,/]*,([^,/]*),([^,/]*)",
            at
        )
        if id then
            if id ~= "" then
                local num = tonumber(id)
                if num and mapMatch and mapMatch(num, term) then return true, rowsPart end
            elseif zone == "" and find("?", term, 1, true) then
                return true, rowsPart
            end

            local place
            if zone ~= "" and subZone ~= "" then
                place = zone .. " " .. subZone
            elseif zone ~= "" then
                place = zone
            elseif subZone ~= "" then
                place = subZone
            end
            if place then
                if find(place, "%", 1, true) then place = Unescape(place) end
                if find(place:lower(), term, 1, true) then return true, rowsPart end
            end
        end
        local slash = find(rowsPart, "/", at, true)
        at = slash and slash + 1
    end
    return false, rowsPart
end

-- Read-only search across packed strangers who have at least one raw sighting
-- row: calls `fn(guid, record, rows)` for every candidate matching `needle`
-- (lowercase plain string; `""` matches all) without unpacking anyone or
-- marking any page dirty. `mapMatch(mapID, term)` tests whether a map's zone
-- name contains `term` (only called with non-empty `term`).
function Strangers.SearchSightings(needle, mapMatch, fn)
    if not ns.db then return end
    needle = needle or ""
    local hands = type(ns.db.strangerMe) == "table" and ns.db.strangerMe or {}

    local filter = needle ~= ""
    local fallback
    if filter then
        if find(needle, " ", 1, true) then
            -- A query with a space may span name/zone/subZone boundaries;
            -- any non-empty space-free token must lie wholly inside one
            -- field, guaranteeing zero false negatives. Only purely
            -- whitespace queries skip the pre-filter.
            fallback = match(needle, "%S+")
            if not fallback then filter = false end
        end
    end

    for guid, line in Each() do
        if broken[guid] ~= line then
            local first, from, to, a, b = Parts(line)
            if first and from <= to then
                local hit = not filter
                if not hit then
                    -- Turn field separator commas into spaces before Unescape
                    -- so literal escaped commas (%2C) inside names stay commas.
                    local rawNames = sub(line, a + 1, b - 1)
                    local namesLower = rawNames:gsub(",", " ")
                    if find(namesLower, "%", 1, true) then namesLower = Unescape(namesLower) end
                    namesLower = namesLower:lower()

                    local rowsPart
                    hit, rowsPart = TermHits(needle, rawNames, namesLower, line, from, to, mapMatch)
                    if not hit and fallback then
                        hit = TermHits(fallback, rawNames, namesLower, line, from, to, mapMatch, rowsPart)
                    end
                end
                if hit then
                    local ok, record, rows = pcall(FromLine, guid, line, hands)
                    if ok and record and rows and #rows > 0 then fn(guid, record, rows) end
                end
            end
        end
    end
end

-- Sightings.Days for the packed: one more in `people[day]` for each day a
-- packed stranger's rows touch. `DayOf` is the caller's day finder.
function Strangers.Days(people, DayOf)
    local on = {}
    for guid, line in Each() do
        local first, at, stop = Parts(line)
        if first and at <= stop and broken[guid] ~= line then
            local time, last, after = Span(line, first, at)
            if time and after > stop then
                -- One row, as most have: no set to keep.
                local day, lastDay = DayOf(time), DayOf(last)
                people[day] = (people[day] or 0) + 1
                if lastDay ~= day then people[lastDay] = (people[lastDay] or 0) + 1 end
            else
                while time do
                    on[DayOf(time)] = true
                    on[DayOf(last)] = true
                    if after > stop then break end
                    time, last, after = Span(line, first, after)
                end
                for day in pairs(on) do
                    people[day] = (people[day] or 0) + 1
                    on[day] = nil
                end
            end
        end
    end
end

-- A line found broken this session is nobody until it opens: no reader can
-- show them, so no count has them either (the Recently nearby page's days
-- would list a day with nobody on it).

-- How many strangers are packed: Characters.Count's.
function Strangers.People()
    local n = 0
    if not ns.db then return 0 end
    for guid, line in NextLine, Lines(ns.db) do
        if broken[guid] ~= line then n = n + 1 end
    end
    return n
end

-- How many strangers are packed, how many of them were sighted, and their rows.
function Strangers.Count()
    local people, sighted, rows = 0, 0, 0
    if not ns.db then return 0, 0, 0 end
    for guid, line in NextLine, Lines(ns.db) do
        local first, at, stop = Parts(line)
        if broken[guid] == line then
            first = nil
        else
            people = people + 1
        end
        if first and at <= stop then
            sighted = sighted + 1
            rows = rows + 1
            while true do
                at = find(line, "/", at, true)
                if not at or at > stop then break end
                rows, at = rows + 1, at + 1
            end
        end
    end
    return people, sighted, rows
end

-- People.PencilledCount for the packed: those sighted, but for `seen`
-- (already counted), the user's own and the diary's.
function Strangers.Pencilled(seen)
    local n = 0
    if not ns.db then return 0 end
    for guid, line in NextLine, Lines(ns.db) do
        local first, at, stop = Parts(line)
        if first and at <= stop and broken[guid] ~= line and not seen[guid] and guid ~= ns.ownGUID
            and not ns.Diary.IsDiary(guid) then
            n = n + 1
        end
    end
    return n
end

-- Characters.Prune for the packed: one with no row left and not seen
-- since `cutoff` goes, as a record would. Returns how many went.
--
-- So does a line found broken this session and not seen since `cutoff`,
-- rows or not: the roll-up could not open it to fold them, and nothing
-- else ever would. Only where its head still says when, and nothing of
-- theirs is a table beside it (then the line may be sound and the table
-- the trouble). A line whose head cannot be read is left alone.
function Strangers.Prune(cutoff)
    local d = ns.db
    if not d then return 0 end
    local lines, own = Lines(d), ns.OwnCharacters() or {}
    local dropped = 0
    for guid, line in NextLine, lines do
        local first, at, stop = Parts(line)
        local unread = broken[guid] == line and rawget(d.characters, guid) == nil
            and rawget(d.sightings, guid) == nil
        if first and (at > stop or unread) and not Stays(d, guid, LINE, own) then
            local last = LastSeen(line)
            if last and last < cutoff then
                Put(d, lines, guid, nil)
                broken[guid] = nil
                dropped = dropped + 1
            end
        end
    end
    return dropped
end

-- The strangers Strangers.Limit counts, in either saved shape: how many,
-- and into `guids` and `seen` (when given) who and when each was last seen.
-- Budget asks for the number alone, to turn "forget k" into a limit.
--
-- `tables`: the budget's rounds on a paged diary (review, 7 Dec 2026):
-- those saved as tables, and the lines Page could not page and left in the
-- map (RV8), never a line on a page, and without taking the map out
-- (Lines). Someone who is a table and has a line as well is left out then:
-- forgetting the table alone would leave half of them. A line whose head
-- cannot be read is left alone, as always.
local function Limited(d, guids, seen, tables)
    local own = ns.OwnCharacters() or {}
    local n = 0
    local map
    if tables then
        local b = Book(d)
        map = b and b.map or d.strangers
        if type(map) ~= "table" then map = nil end
        -- The lines Page left in the map (RV8): forgettable, oldest first,
        -- as tables are. The pages' lines are not.
        local kept = d.strangers
        if type(kept) == "table" and kept ~= map then
            for guid, line in NextLine, kept do
                local last = LastSeen(line)
                if last and rawget(d.characters, guid) == nil and not Stays(d, guid, LINE, own) then
                    n = n + 1
                    if guids then guids[n], seen[n] = guid, last end
                end
            end
        end
    else
        for guid, line in NextLine, Lines(d) do
            local last = LastSeen(line)
            if last and rawget(d.characters, guid) == nil and not Stays(d, guid, LINE, own) then
                n = n + 1
                if guids then guids[n], seen[n] = guid, last end
            end
        end
    end
    for guid, record in pairs(d.characters) do
        if ns.SafeGUID(guid) and type(record) == "table" and not (map and map[guid] ~= nil)
            and not Stays(d, guid, record, own) then
            n = n + 1
            if guids then
                -- A time that is no number (a damaged save) counts as the
                -- oldest: Limit sorts and compares these, and must not
                -- raise on saved data (review 2 Dec 2026: one such record
                -- stopped every trim).
                local last = record.lastSeen or record.firstSeen
                if type(last) ~= "number" or last ~= last then last = 0 end
                guids[n], seen[n] = guid, last
            end
        end
    end
    return n
end

-- The other bound beside bufferDays (the setting `strangerLimit`): at most
-- `limit` strangers are kept, and past it those seen longest ago go, record
-- and sightings, whichever shape they are saved in. A stranger here is who
-- Pack would pack: outside the diary, not the user's own, nothing in the
-- interaction buffer. Everyone else is neither counted nor touched. A line
-- whose head cannot be read is left alone. Returns how many went.
--
-- `tables` (the budget on a paged diary): only those saved as tables are
-- counted and can go, and no line is touched (Limited).
function Strangers.Limit(limit, tables)
    local d = ns.db
    if not d then return 0 end
    limit = limit or ns.PositiveSetting("strangerLimit")
    local lines = not tables and Lines(d) or nil

    local guids, seen = {}, {}
    local n = Limited(d, guids, seen, tables)

    local over = n - limit
    if over <= 0 then return 0 end

    -- The time the last one to go was seen at; those seen at that very
    -- second go only until the count is right.
    local sorted = {}
    for i = 1, n do sorted[i] = seen[i] end
    table.sort(sorted)
    local edge = sorted[over]
    local atEdge = 0
    for i = 1, over do
        if sorted[i] == edge then atEdge = atEdge + 1 end
    end

    local dropped = 0
    for i = 1, n do
        local go = seen[i] < edge
        if not go and seen[i] == edge and atEdge > 0 then
            go, atEdge = true, atEdge - 1
        end
        if go then
            local guid = guids[i]
            if lines then
                Put(d, lines, guid, nil)
            else
                -- Paged: a line left in the map goes from it, and from the
                -- map put away, which Unpage would bring back.
                local kept = d.strangers
                if type(kept) == "table" and kept[guid] ~= nil then
                    kept[guid] = nil
                    local b = Book(d)
                    if b and b.map then b.map[guid] = nil end
                end
            end
            broken[guid] = nil
            d.characters[guid] = nil
            d.sightings[guid] = nil
            dropped = dropped + 1
        end
    end
    return dropped
end

-- The save budget (.claude/features/save-budget.md; the why is at
-- ns.CountConstants, Core/DB.lua): at logout, a diary whose save file holds
-- more constants than `budget` forgets the strangers seen longest ago until
-- it is under, through Limit, so nobody Limit spares is touched and nothing
-- but strangers ever goes. Returns how many went and the count it ended at.
--
-- The rule under pages (review, 7 Dec 2026, the lead's decision;
-- .claude/features/paged-strangers.md): when the strangers are paged (a
-- logout's Close paged them, so the file as written holds pages), the
-- budget never forgets a stranger on a page. A page is one constant for a
-- thousand of them: forgetting them frees next to nothing, and has a cliff
-- (a page goes only when all of it does). Strangers Pack could not write as
-- a line are tables still, several constants each (a field a later build
-- adds to a sighting row makes ToLine refuse every new one), so the rounds
-- below run over those alone (second review, 7 Dec 2026): Without leaves
-- out only their records and rows, and Limit forgets only tables. With no
-- such table to forget, or where forgetting them all could not reach the
-- budget, nobody goes: the record says `over`, and the player is told at
-- the next login (ns.ReportTrim). The lines Page could not page and left
-- in the map are forgettable as tables are (RV8); lines on pages never.
--
-- Past the hard limit (ns.CONSTANT_LIMIT, RV5), "could not reach the
-- budget" no longer holds anyone back: the rounds aim at the count without
-- the forgettable strangers, so every one of them goes, oldest first, on
-- either path, as the one way the file may still load.
--
-- Only while the strangers are saved as the map (mid-session, or a logout
-- where paging failed twice), two constants a stranger again, or as tables
-- (a held logout, Strangers.Hold: the lead's decision, 7 Dec 2026), does it
-- forget, those seen longest ago first: and only where that can help. The
-- file is counted once more with every stranger left out (Without; what is
-- in db.strangerUnread is counted, forgetting does not free it): still
-- over, and nobody goes. Otherwise each round forgets the strangers' share
-- of what is still over, in proportion (strangers * over / what the
-- strangers hold), at least one; the count after each round is exact, and
-- the rounds after meet whatever is left. BUDGET_ROUNDS of them at most:
-- each is a walk of the whole file.
--
-- The record (ns.OpenTrim, the account file's `trims`) is opened as soon
-- as the first count is over: from there either someone goes or the diary
-- stays over, and both are written down. With a shared diary the record is
-- in the file being counted, so the count it holds counts itself (Measure).
-- `over` left on it means no stranger was left to forget, or the rounds
-- ran out; ns.ReportTrim tells the player at the next login.
--
-- Nothing without a diary, or in a session that is never written
-- (ns.dbUnsaved): returns 0.
local BUDGET_ROUNDS = 6

-- The count, written into `record` (the record is nil when the account
-- file would not take one).
--
-- With a diary per character the record is in the account file and the
-- count is of the character's: nothing written into the record can change
-- it, so it is counted once, or not at all when `known` is the count
-- already taken since anything went (review 2 Dec 2026: each count is a
-- walk of the whole file, and a trimming logout came to some twenty).
--
-- With a shared diary the record is under `root`, and its own number is a
-- constant of the file like any other: counted first with a number that is
-- there anyway in its place, then with the count itself. When that makes
-- one more, the record says the one more: right, or one too many, never
-- too few.
local function Measure(record, root, name, known)
    if not record then return known or ns.CountConstants(root, name) end
    if root ~= SocialDiaryDB then
        local count = known or ns.CountConstants(root, name)
        record.constants = count
        return count
    end
    record.constants = record.t
    local count = ns.CountConstants(root, name)
    record.constants = count
    if ns.CountConstants(root, name) ~= count then
        count = count + 1
        record.constants = count
    end
    return count
end

-- The count of `root` as it would be with every stranger Limit can forget
-- gone: their lines in the map, their records and rows (those Limited
-- counts), and the pages. Also how many they are. What forgetting all of
-- them leaves is counted: the map itself stays, empty or holding who Limit
-- spares, so its key is still a constant (review 7 Dec 2026: skipping the
-- key whole left the count one low, and the budget forgot strangers toward
-- a count it could never reach). db.strangerUnread is counted too: it is
-- nobody Limit can forget. Only called while the strangers are the map
-- (Budget, not paged), where `strangerPages` is not in the diary.
--
-- `tables` (paged): only the strangers saved as tables, their records and
-- rows; the pages, the map and every line are counted, as they stay.
local function Without(d, root, name, tables)
    local guids = {}
    local n = Limited(d, guids, {}, tables)
    local them = {}
    for i = 1, n do them[guids[i]] = true end
    local skip = { [d.characters] = them, [d.sightings] = them }
    if tables then
        -- The lines Page left in the map (RV8); its key stays.
        if type(d.strangers) == "table" then skip[d.strangers] = them end
    else
        skip[Lines(d)] = them
        local diary = ns.DiaryTable and ns.DiaryTable()
        if diary then skip[diary] = { strangerPages = true } end
    end
    return n, ns.CountConstants(root, name, skip)
end

-- The record the last Budget opened, and what it counted against, for
-- Remeasure; nil when it opened none.
local opened

function Strangers.Budget(budget)
    opened = nil
    local d = ns.db
    if not d or ns.dbUnsaved then return 0 end
    budget = budget or ns.CONSTANT_BUDGET
    local root, name = ns.SavedRoot()
    local constants = ns.CountConstants(root, name)
    if constants <= budget then return 0, constants end

    -- Paged: only strangers saved as tables can go (the rule above), and
    -- nothing below may take the map out again (Lines). A held logout (Strangers.Hold, /sd
    -- sightings unpack) is not paged, though Page ran: its strangers are
    -- saved as tables, several constants each, so the rounds apply. They
    -- take the map out; Close pages again after the budget.
    local b = Book(d)
    local paged = b ~= nil and b.map ~= nil and not held

    local record = ns.OpenTrim()
    if record then opened = { record = record, budget = budget, root = root, name = name } end
    local dropped = 0
    -- Paged, the rounds are over the strangers saved as tables only
    -- (`paged` as Limited's `tables`): the lines are never forgotten.
    do
        local strangers, without = Without(d, root, name, paged)
        -- Without them still over the budget: nobody goes, unless the file
        -- is past what the client loads at all (RV5): then they are
        -- forgotten toward the count without them, every one that can go,
        -- oldest first, as the one way it still loads.
        local goal = budget
        if without > budget then
            goal = constants > ns.CONSTANT_LIMIT and without or nil
        end
        if goal then
            for round = 1, BUDGET_ROUNDS do
                if round > 1 then strangers = Limited(d, nil, nil, paged) end
                if strangers == 0 then break end
                local share = constants - without
                local go = share > 0 and ceil(strangers * (constants - goal) / share) or strangers
                if go < 1 then go = 1 end
                if go > strangers then go = strangers end
                local went = Strangers.Limit(strangers - go, paged)
                if went == 0 then break end
                dropped = dropped + went
                if record then record.dropped = dropped end
                constants = Measure(record, root, name)
                if constants <= goal then break end
            end
        end
    end
    if dropped > 0 then Unswept() end

    if record then
        -- `constants` is passed as the count already known: it stands
        -- where the record is not in the file counted.
        if constants <= budget then
            -- `over` was a constant too, while it stood; so was a `told`
            -- carried on from the logout before (ns.OpenTrim), and it was
            -- about a diary that stayed over.
            record.over, record.told = nil, nil
            constants = Measure(record, root, name, constants)
        elseif dropped == 0 then
            -- Nobody to forget: the count with the record in it.
            constants = Measure(record, root, name, constants)
        end
    end
    return dropped, constants
end

-- Close, when it paged the diary again after the budget (a held logout, a
-- page that failed once, a budget that raised or took the map out): the
-- file written is not the one the budget counted (the map's key and its
-- lines are gone), so the record the budget opened is counted again, by
-- the same rules (Measure: the shared diary's record counts itself), and
-- `over` and `told` go if the file is now under (review, 7 Dec 2026: a held
-- logout's record said one constant more than the file held).
function Strangers.Remeasure()
    local o = opened
    opened = nil
    if not o then return nil end
    local record = o.record
    local constants = Measure(record, o.root, o.name)
    if constants <= o.budget and (record.over ~= nil or record.told ~= nil) then
        record.over, record.told = nil, nil
        constants = Measure(record, o.root, o.name)
    end
    return constants
end

-- Sightings.Forget(nil) for the packed: the rows and the summaries go,
-- who they were stays.
function Strangers.DropRows()
    local d = ns.db
    if not d then return end
    local lines = Lines(d)
    for guid, line in NextLine, lines do
        local a = find(line, ";", 1, true)
        local b = a and find(line, ";", a + 1, true)
        if b and b < #line then Put(d, lines, guid, sub(line, 1, b)) end
    end
end

-- The lines' size as saved, for /sd sightings packed (Dev/): in pages, a
-- record is its GUID, its line, a tab and a newline.
function Strangers.Bytes()
    local bytes = 0
    if not ns.db then return 0 end
    for guid, line in NextLine, Lines(ns.db) do bytes = bytes + #guid + #line + 2 end
    return bytes
end

-- Lines that would not unpack this session.
function Strangers.Broken()
    return ns.CountKeys(broken)
end
