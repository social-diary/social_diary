-- SavedVariables bootstrap.
--
-- DAT-1: each character keeps a diary of its own, unless the user shares one
-- between all of them (the Memory settings). Two files hold it:
--
--   SocialDiaryDB      account-wide: the account settings, the user's own
--                      characters, and the shared diary once there is one.
--   SocialDiaryCharDB  per character: that character's settings, and its own
--                      diary while the diary is not shared.
--
-- The settings themselves are per character, all but ACCOUNT_SETTINGS below.
-- .claude/rules/settings.md says how to choose for a new one.
--
-- Everything else reads ns.db, which is the diary loaded this login with
-- `settings` laid over it, so no other file needs to know which file a value
-- lives in. DAT-2 splits storage into an always-loaded core and a
-- load-on-demand archive; only the core lives here. The archive is a separate
-- addon and does not exist yet.

local addonName, ns = ...

-- Three version numbers, each saved as `schema` in what it numbers: a diary
-- (the shared one, or a character's own), the account file around it, and
-- the per-character file. They move apart: a file can be converted at one
-- login while a diary that is not loaded waits for its next. Bump one with a
-- step in its list below.
local SCHEMA_VERSION = 10    -- a diary
local ACCOUNT_SCHEMA = 2     -- SocialDiaryDB, apart from the shared diary
local CHARACTER_SCHEMA = 3   -- SocialDiaryCharDB, apart from its own diary

-- One diary: everything recorded about other players, and the roads of the
-- characters who write into it. Each record notes which of the user's
-- characters was there (`me`, `addedBy`, or keyed by their GUID), so a shared
-- diary can still tell them apart.
local DIARY = {
    schema = SCHEMA_VERSION,

    characters = {},    -- [guid]      = every character ever observed
    diary = {},         -- [guid]      = characters the user added (DIA-1)
    persons = {},       -- [personId]  = manual alt groupings (DIA-8)
    sessions = {},      -- [sessionId] = open and recent together sessions
    instances = {},     -- [visitId]   = instance visits (INS-1)
    -- [matchId] = battleground matches (Core/Matches.lua, which has the
    -- record's shape). New in 3.1 as a plain table: no step fills it.
    matches = {},
    interactions = {},  -- rolling buffer, 7 days (INT-2)
    sightings = {},     -- recent raw sightings, rolled up after 30 days (SIG-7)
    -- [guid] = a stranger packed, record and sightings in one line of text
    -- (Core/Strangers.lua): everyone outside the diary with nothing in the
    -- buffer, while nobody asks after them. Unpacked into `characters` and
    -- `sightings` when somebody does, packed again at login and logout.
    -- Filled from an older diary by STEPS.diary[6].
    --
    -- In memory only, since schema 10: saved, the lines are joined into
    -- `strangerPages`, a list of long strings (a record `guid .. "\t" ..
    -- line`, records parted by "\n"), and this map is nil, or holds only
    -- whoever could not go on a page. Strangers.Load splits the pages back
    -- into it as the diary loads; Strangers.Close writes them again at
    -- logout. `strangerPages` has no default here: it is never in the diary
    -- while playing (.claude/features/paged-strangers.md). Nor has
    -- `strangerUnread`, what a page held that is no stranger, kept as it was
    -- (Core/Strangers.lua's "Pages"): nil while there is none.
    strangers = {},
    -- The user's characters a packed stranger's rows name, by their place
    -- here. It only ever grows: a line keeps the place, not the GUID.
    strangerMe = {},
    around = {},        -- [guid] = "seen around" stretches of diary entries (SES-9)
    notes = {},         -- [noteId]    = what the user wrote into the diary (DIA-11)
    -- Your Diary (8.11): [charGUID] = the user's own route, per character
    -- (Core/Journey.lua).
    journey = {},
    journeyRaw = {},    -- JRN-18: raw breadcrumbs, a ring buffer, only with debug on
    -- [source] = what another addon's save brought in ("rt60": Road to
    -- Sixty), its runs and the people it keeps; Core/Import/Store.lua has
    -- the shape. New with that import and additive: an older diary gets it empty from
    -- here, no step. What an import adds elsewhere (sessions, visits, route
    -- records) carries `imported`, a field no older record has.
    imports = {},

    -- [guildName] = a snapshot of the guild's roster (Core/Progress/GuildRoster.lua):
    -- { at, members = <packed> }, so the Guild Diary (Core/GuildDiary.lua) can
    -- list every guild-mate. New and additive: an older diary gets it empty
    -- from here, no step.
    guilds = {},

    -- Bookkeeping that is about the addon rather than about other players.
    meta = {
        lastLogin = nil,
        -- [guid] = when that character began this diary: { time, zone,
        -- level }. Stamped still (ns.TouchOwnCharacter), though the
        -- bookplate that showed it went with the front matter (2 Nov 2026).
        begun = {},

        nextSessionId = 1,
        openSession = nil,  -- id of the one open together session (SES-1)
        nextVisitId = 1,    -- Core/Instances.lua's ids (INS-1)
        openVisit = nil,    -- id of the one open visit (Core/Instances.lua)
        nextMatchId = 1,    -- Core/Matches.lua's ids
        openMatch = nil,    -- id of the one open match (Core/Matches.lua)
        -- The last roll-up warning given (Matches.WarningDue): 25, 10, 5..1
        -- matches before the oldest board fades. Cleared when there is room.
        matchWarned = nil,
        nextNoteId = 1,     -- Core/Notes.lua's ids (DIA-11)

        -- The group as last seen, so a /reload does not read every member as
        -- having just joined (SES-3). `time` keeps it honest across a logout.
        roster = { members = {} },

        -- [guid] = when they last got a reunion toast, for the cooldown. Saved
        -- so a /reload does not reset it.
        greeted = {},

        -- [guid] = true: taken out of the diary, so auto-add never puts them
        -- back (Core/AutoAdd.lua). A new table, filled empty on an older
        -- diary by the defaults; nothing to convert.
        declined = {},
    },
}

-- The settings that belong to the person at the keyboard rather than to one
-- character. Every key not listed here is per character.
local ACCOUNT_SETTINGS = {
    -- DAT-1: one diary for every character instead of one each. Read at
    -- login only: a change applies after a /reload (ns.ShareDiary).
    shareDiary = false,
    -- Stored, no longer read (2 Nov 2026, STEPS.account[2]): PRV-4's front
    -- matter read, and the old introduction turned through to its end or
    -- its label dismissed. Both went with the front matter; kept so no
    -- saved field is dropped.
    frontRead = false,
    introDone = false,
    -- PRV-4: the introduction's tour on the loose sheet has been seen,
    -- finished or put away (UI/Windows/Intro/Tour.lua). Until then it is
    -- offered: the parcel at login (UI/Windows/Intro/Parcel.lua), and the
    -- book opened on nobody.
    -- Replaces frontRead and introDone, which stay stored but unread
    -- (STEPS.account[2]).
    introSeen = false,
    -- The note on the dungeon map has been shown: only ever the once
    -- (UI/Dungeon/Tutorial.lua).
    dungeonTutorialSeen = false,
    -- HNT-10: the hints on the pages (Core/Hints.lua). About the person, as
    -- the hints' own record is.
    showHints = true,
    -- The roll-up warnings (25, 10, 5..1 matches before the oldest
    -- battleground board fades): a notice, switched off here
    -- (Core/Matches.lua's WarningDue, the hint in UI/Journal/Hints.lua).
    boardWarnings = true,
    -- A notice on the page the first time the journal opens after a major
    -- update (2.x to 3.0), linking the Changelog (Core/Hints.lua's
    -- Installed). Its own switch, beside Show hints.
    showUpdateHint = true,
    -- Stored, no longer read (9 Dec 2026): the translation notice now shows
    -- once per language without a switch of its own; kept so no saved field
    -- is dropped.
    showLanguageHint = true,
    -- The "Suggest Translation" slip behind the book's top edge, where the
    -- diary reads a translation (UI/Windows/Suggest/Strip.lua): out or
    -- put away, Settings > Language. The account's, as the language is.
    -- An added field: an older table gets it from here, no step.
    showSuggestStrip = true,
    -- "Diary Size" (Settings > Interface > Look and Feel): the diary's windows, in percent
    -- of their designed size, 100 to 200, held to what fits the screen
    -- (UI/Kit/Scale.lua). The account's: a screen is the person's, not the
    -- character's.
    diaryScale = 100,
    -- The diary's language: "auto" (the client's) or a locale's id
    -- ("deDE"). Read as the files load, before InitDB, straight from the
    -- saved table (Locales/Locale.lua); a change applies after a reload.
    language = "auto",
    debug = false,
}

-- SocialDiaryDB.hints: when the hints on the pages may come and which have
-- (Core/Hints.lua's header says each field). Account-wide, beside the
-- settings rather than among them: a record, not a choice (HNT-9).
local HINTS = {
    seen = {},
    retired = {},
    again = {},
    played = 0,
    sittingShown = 0,
    opens = 0,
    remembers = 0,
    -- [locale id] = when the translation's notice was shown in it. New in
    -- 4.0 as a plain table: no step fills it, an older record gets it empty.
    languages = {},
}

local CHARACTER_SETTINGS = {
    storeChat = true,   -- INT-3: chat storage can be switched off
    chatLines = 50,     -- INT-3: lines of chat kept per character...
    chatUnlimited = false,  -- ...or every line
    -- INT-2 and SIG-7 in one: interactions with people outside the diary
    -- are deleted after this, and raw sightings of anyone roll up into
    -- per-person summaries. One window, so the Recently nearby page never
    -- lists a day whose "dealt with" marks are already gone. Decision D3.
    bufferDays = 30,
    -- The other bound on strangers (people outside the diary with nothing
    -- in the buffer, Core/Strangers.lua): at most this many are kept, the
    -- ones seen longest ago going first. Whichever bound comes first.
    strangerLimit = 4000,
    -- Battlegrounds: the full board (every player, every number) is kept
    -- for this many of the newest matches; older ones roll up to their
    -- header and the diary's people (Core/Matches.lua, Jan 9 Nov 2026).
    battlegroundBoards = 100,
    -- Every toast at once, the reunions' and the features' kinds of card
    -- (Core/Reunions.lua, UI/Windows/Reunion/Queue.lua): off, none shows,
    -- whatever the switches under it say. New: an older file has no value
    -- and is given this one, so it reads as on (no step needed).
    showToasts = true,
    toasts = true,      -- REU-1
    nearbyToasts = true,  -- REU-5
    toastCooldownMinutes = 10,  -- at most one toast per person this often
    foeToastsUncooled = false,  -- ...except for foes, if asked (world PvP)
    -- toastAt: where the toast lies, { x, y } of its top from the
    -- screen's top middle, once moved (UI/Windows/Reunion/Toast.lua). Unset is
    -- the default place.
    foeAlert = false,   -- a raid warning when a foe comes into view (Core/Reunions.lua)
    tooltips = true,    -- REU-4
    tooltipSeen = false,  -- REU-6: "Seen N times" for people outside the diary
    -- The slips on the game's group finder (UI/Blizzard/GroupFinder.lua).
    groupFinder = true,
    groupFinderStrangers = true,  -- ...also for people who are not in the diary
    minimapButton = true,  -- the button on the minimap's edge (UI/Blizzard/Minimap.lua)
    minimapAngle = 225,  -- ...and where on the edge, in degrees from east: bottom left until dragged
    bookStack = true,   -- the journal's page stack grows with the diary and turns with the page
    flatSheets = false,  -- "Flat paper only": loose sheets (the map, notes) without folds, bends or grime; a person's name straight, no arc
    paperGrain = 100,   -- "Paper Texture Intensity", percent of the art grain's designed strength (Style.SetGrain)
    revealMap = false,  -- "Always show the whole map": the map sheets fill in unexplored areas too (UI/Map/Art.lua)
    dungeonRoute = true,  -- MAP-4: a run's map draws the usual way through (UI/Dungeon/Print.lua)
    openOnRun = true,   -- inside a dungeon or raid, opening the diary lays the run's map out (ns.UI.OpenJournal)
    -- The parcel at login has been torn open: from then on it comes back
    -- torn, the diary's note beside the book (UI/Windows/Intro/Parcel.lua).
    parcelOpened = false,
    detectSightings = true,  -- SIG-1: passive detection in the open world
    autoAdd = false,    -- "Auto-Add Players": the one exception to DIA-1, off until the user asks (Core/AutoAdd.lua)
    -- autoAddRules (the master switch's rules) and autoAddNextId (the next
    -- rule's id) are deliberately not here: the defaults would bring a
    -- deleted preset back. AutoAdd.Seed fills both once, when the list is
    -- nil; an older character gets them from STEPS.character[3].
    keepRoute = true,   -- JRN-17: Your Diary keeps the character's own route
    peopleSort = "lastMet",  -- the People list's sort, a preference (People.SORTS)

    -- SIG-5: where passive detection pauses. Map ids (Classic's capital
    -- maps) and, as a fallback, zone names. A removed default is stored
    -- as false rather than nil, or the defaults would bring it back.
    cities = {
        [1453] = true,  -- Stormwind City
        [1454] = true,  -- Orgrimmar
        [1455] = true,  -- Ironforge
        [1456] = true,  -- Thunder Bluff
        [1457] = true,  -- Darnassus
        [1458] = true,  -- Undercity
    },
}

local function ApplyDefaults(target, defaults)
    for key, value in pairs(defaults) do
        if type(value) == "table" then
            if type(target[key]) ~= "table" then
                target[key] = {}
            end
            ApplyDefaults(target[key], value)
        elseif target[key] == nil then
            target[key] = value
        end
    end
    return target
end

-- The migration steps, by the version each one reaches: STEPS.diary[5]
-- takes a diary from 4 to 5. A step gets the table as saved, before any
-- default is filled in, so a renamed key is still under its old name and the
-- new one is not yet there. Diary schema 4 and file schema 1 (11 Oct
-- 2026) began the per-character files without carrying older diaries
-- forward, as nobody but the developer had one; the steps start after.
local STEPS = { diary = {}, account = {}, character = {} }

-- 5 (28 Oct 2026): each character's route gains its sittings
-- (Core/Sittings.lua), filled once from the route's own gaps.
STEPS.diary[5] = function(t)
    if type(t.journey) ~= "table" then return end
    for _, j in pairs(t.journey) do
        if type(j) == "table" and j.sittings == nil then
            j.sittings = ns.Sittings.Lines(ns.Sittings.FromRoute(j))
        end
    end
end

-- 6 (25 Nov 2026): strangers are packed (Core/Strangers.lua, discussion
-- #77): everyone outside the diary with nothing in the buffer, record and
-- sightings together in one line of text. Nothing is lost or reread: a
-- line unpacks into the record and rows it was made from, and whoever does
-- not fit one stays as saved. Both shapes are read wherever they are found,
-- so a diary that comes with a later number and its strangers still tables
-- is read as it is; being a newer save, it is never written (save guard G2):
-- the login packs only the session's copy.
--
-- Never in the way of loading: packing is a saving, not a repair. Should
-- it fail, the error is reported and the diary loads as it is, its
-- strangers tables, for the login to pack.
STEPS.diary[6] = function(t)
    local ok, err = pcall(ns.Strangers.Pack, t)
    if not ok and geterrorhandler then geterrorhandler()(err) end
end

-- 7 (19 Nov 2026): "Someone you met" folds into the free card
-- (.claude/features/note-card.md): each inserted `met` card on a route
-- becomes a `noteCard` with the meeting's icon, its line the card's text and
-- its one person (name as written, the diary entry it was picked from) the
-- card's people. A choice on the page made of one (j.chosen, Recap.Key's
-- "met:<t>:") follows it under the new kind.
STEPS.diary[7] = function(t)
    if type(t.journey) ~= "table" then return end
    for _, j in pairs(t.journey) do
        if type(j) == "table" then
            for _, rec in ipairs(type(j.custom) == "table" and j.custom or {}) do
                if type(rec) == "table" and rec.kind == "met" then
                    -- caption: a met card always told the caption; a new card
                    -- starts with it off, an old one keeps what it did.
                    rec.kind, rec.icon, rec.caption = "noteCard", "meeting", true
                    if type(rec.what) == "string" and rec.what ~= "" then rec.text = rec.what end
                    if type(rec.who) == "string" and rec.who ~= "" then
                        rec.people = { { name = rec.who, guid = type(rec.whoGuid) == "string" and rec.whoGuid or nil } }
                    end
                    rec.who, rec.whoGuid, rec.what = nil, nil, nil
                end
            end
            if type(j.chosen) == "table" then
                local moved = {}
                for key, value in pairs(j.chosen) do
                    if type(key) == "string" and key:find("^met:") then moved[key] = value end
                end
                for key, value in pairs(moved) do
                    j.chosen[key] = nil
                    j.chosen["noteCard:" .. key:sub(5)] = value
                end
            end
        end
    end
end

-- 8 (19 Nov 2026): Auto-Add's rules give the people they add a tag
-- (.claude/features/auto-add-rules-plan.md). The people the two fixed rules
-- added before get theirs: "group" for auto_group, "seen" for auto_seen, in
-- the login language, cleaned as any tag is (Diary.Edit.AddTag: never past
-- the most tags an entry has, never twice). No rule id: they predate rules.
STEPS.diary[8] = function(t)
    if type(t.diary) ~= "table" then return end
    local TAGS = { auto_group = ns.L["group##autotag"], auto_seen = ns.L["seen##autotag"] }
    for _, entry in pairs(t.diary) do
        local c = type(entry) == "table" and entry.addedContext
        local tag = type(c) == "table" and TAGS[c.source]
        if tag then
            if type(entry.tags) ~= "table" then entry.tags = {} end
            ns.Diary.Edit.AddTag(entry, tag)
        end
    end
end

-- 9 (28 Nov 2026): a run keeps the player's own notes on its map,
-- `visit.custom`, a list (Core/RunNotes.lua, .claude/features/dungeon-notes.md).
-- New and additive: no saved field moves. The step makes the shape one the
-- readers can rely on: a visit's `custom` is a list or absent, anything else
-- under that key (nothing ever wrote one) is dropped, and an empty list goes.
STEPS.diary[9] = function(t)
    if type(t.instances) ~= "table" then return end
    for _, visit in pairs(t.instances) do
        if type(visit) == "table" and visit.custom ~= nil then
            if type(visit.custom) ~= "table" or next(visit.custom) == nil then visit.custom = nil end
        end
    end
end

-- 10 (7 Dec 2026): the packed strangers are saved in pages
-- (.claude/features/paged-strangers.md R2, R8): the `strangers` map, a key
-- and a line a stranger, two constants each against the save file's limit,
-- becomes `strangerPages`, the same records joined into long strings, a
-- thousand to a string (Strangers.PageSaved). Nothing is reread: each
-- record is the GUID and the line exactly as saved. A line with a tab or a
-- newline in it is written again through the line's own reader and writer,
-- read back the same; whoever cannot be (or a value that is no text) stays
-- in `strangers`, which is read as well as the pages at every load. Pages
-- already there (a diary saved by this build and handed back with a map
-- beside them) are kept, less anyone the map has: its line wins. Run twice,
-- it makes the same pages. A record that is no stranger (no GUID, or no
-- line) goes to `strangerUnread`, as Strangers.Load keeps it: element 1 the
-- records joined by "\n", then any value that is no text. A step after this
-- one finds the strangers in `strangerPages`, not in `strangers`.
--
-- Never in the way of loading, as step 6: paging is a saving, not a
-- repair. Should it fail, the error is reported and the map is left as it
-- is, for Strangers.Load to read and the next logout to page.
STEPS.diary[10] = function(t)
    local ok, err = pcall(ns.Strangers.PageSaved, t)
    if not ok and geterrorhandler then geterrorhandler()(err) end
end

-- Account 2 (2 Nov 2026): the tour replaces the front matter's introduction. A
-- reader who has read the front matter has seen what the tour shows, so it
-- is not offered to them again. frontRead and introDone stay as stored.
STEPS.account[2] = function(t)
    if type(t.settings) == "table" and t.settings.frontRead == true then
        t.settings.introSeen = true
    end
end

-- 2 (29 Oct 2026): the session gap is no longer a setting
-- (Core/Sessions.lua), so its saved value goes.
STEPS.character[2] = function(t)
    if type(t.settings) == "table" then t.settings.sessionGapMinutes = nil end
end

-- 3 (19 Nov 2026): Auto-Add's two fixed rules become a list the player
-- edits (Core/AutoAdd.lua), seeded once from the old switch: with it on,
-- "Group mates" and "Familiar faces" go on as before (now with their tags),
-- "Dungeon & raid companions" stays off; with it off, all three are off.
STEPS.character[3] = function(t)
    if type(t.settings) ~= "table" then t.settings = {} end
    local on = t.settings.autoAdd == true
    ns.AutoAdd.SeedInto(t.settings, on and { group = true, seen = true } or nil)
end

-- Oldest first, bumping `schema` after each step, so a table that skipped
-- versions still walks every one. A table with no number is new, and so
-- current already.
local function Migrate(t, current, steps)
    t.schema = t.schema or current
    for version = t.schema + 1, current do
        if steps[version] then steps[version](t) end
        t.schema = version
    end
end

ns._test.Migrate = Migrate
ns._test.SchemaVersion = SCHEMA_VERSION
ns._test.DiarySteps = STEPS.diary
ns._test.CharacterSteps = STEPS.character
ns._test.AccountSteps = STEPS.account

-- An account file from before schema 4, when it was the one diary, every
-- character's: it has the diary's own `diary` table at the top, which a
-- later account file never has. Its `schema` is a diary's number (at most
-- 3), not an account file's, so it is never read as one (Ahead, Behind).
local function OldShape(account)
    return type(account.diary) == "table" and account.shared == nil
end

-- Before schema 4 the account file was the one diary, every character's.
-- It is kept as the shared diary rather than thrown away, so turning sharing
-- on finds it again; each character's own diary starts empty.
--
-- It rearranges the whole file, so it is a migration like any step and
-- runs only where a step may: on a copy (save guard G3, InitDB's Bring), or
-- on the session's copies when a newer save is loaded (G2). Never on the
-- table the client saves before every step has passed.
local function KeepOldDiary(account)
    if not OldShape(account) then return end
    local old = {}
    for key, value in pairs(account) do
        old[key] = value
        account[key] = nil
    end
    account.own = old.meta and old.meta.characters
    if old.meta then old.meta.characters = nil end
    old.settings = nil
    account.shared = old
end

-- What is loaded this login: the diary in use and the two settings tables,
-- set by InitDB. Every function below reads these, never the globals
-- (SocialDiaryDB, SocialDiaryCharDB): under the save guard they can differ.
local account, character, diary

-- Save guard (.claude/features/save-guard.md). A saved table is never
-- changed until every step it needs has passed: the steps run on a copy
-- (G3), and a save from a newer build is read but never written (G2).

-- A deep copy of a saved table. Saved data is plain tables, strings,
-- numbers and booleans, without cycles or shared subtables (the client
-- could not write them), so a plain walk will do. `next` rather than
-- `pairs`, so a metatable (none on a table as saved) is never asked.
local function Copy(t)
    local out = {}
    for key, value in next, t do
        if type(key) == "table" then key = Copy(key) end
        if type(value) == "table" then value = Copy(value) end
        out[key] = value
    end
    return out
end

-- Saved by a build that knows more steps than this one (G2).
local function Ahead(t, current)
    return type(t) == "table" and type(t.schema) == "number" and t.schema > current
end

-- Has steps to run (G3). A table with no number is new, so current. A
-- number that is not a number at all (a hand-edited file) counts too: Migrate
-- then fails on the copy, and the original stays as it was.
local function Behind(t, current)
    return type(t) == "table" and t.schema ~= nil and t.schema ~= current and not Ahead(t, current)
end

-- Whether the account file loads the shared diary, read off the file as
-- saved. An old-shaped file never does: KeepOldDiary drops its settings
-- (they were the old diary's, from before sharing existed).
local function LoadsShared(account)
    return not OldShape(account) and type(account.settings) == "table" and account.settings.shareDiary == true
end

-- Where the diary to be loaded lives: the table it sits in and its key.
local function DiaryHome(account, character)
    if LoadsShared(account) then return account, "shared" end
    return character, "data"
end

-- G3: every step the account file, the character file and the diary in use
-- need, run on copies. Raises when a step does; InitDB runs it in pcall,
-- and nothing it did is kept then: the saved tables were never touched.
-- `inPlace`: the tables are the session's copies already (G2), no need to
-- copy again. Returns the account and character tables to use, and the
-- diary to put at home[key] once all has passed (nil: none was migrated, or
-- it was migrated where it sits, in a copy).
--
-- A table with nothing to run is not copied: a healthy load costs nothing.
-- A copy is made once per table per schema bump, at the login after an
-- update. The diary inside a copied account file (the shared diary) is
-- migrated where it is, already a copy.
local function Bring(acc, char, inPlace)
    -- The tables that are copies, free to change.
    local mine = {}
    if inPlace then mine[acc], mine[char] = true, true end

    if not mine[acc] and (OldShape(acc) or Behind(acc, ACCOUNT_SCHEMA)) then
        acc = Copy(acc)
        mine[acc] = true
    end
    -- An original reaches here only when it is neither old-shaped nor
    -- behind: KeepOldDiary and Migrate do nothing to it then (Migrate is
    -- only called when there are steps, so not even `schema` is stamped
    -- before the commit).
    KeepOldDiary(acc)
    if Behind(acc, ACCOUNT_SCHEMA) then Migrate(acc, ACCOUNT_SCHEMA, STEPS.account) end

    if not mine[char] and Behind(char, CHARACTER_SCHEMA) then
        char = Copy(char)
        mine[char] = true
    end
    if Behind(char, CHARACTER_SCHEMA) then Migrate(char, CHARACTER_SCHEMA, STEPS.character) end

    -- The diary's steps read the account file in use: STEPS.diary[6]'s
    -- Strangers.Pack asks ns.OwnCharacters() (the user's own characters
    -- are never packed). So the module's `account` is this one while they
    -- run; InitDB sets it again either way once Bring is done.
    account = acc
    local home, key = DiaryHome(acc, char)
    local d = home[key]
    if not Behind(d, SCHEMA_VERSION) then return acc, char, nil end
    if mine[home] then
        Migrate(d, SCHEMA_VERSION, STEPS.diary)
        return acc, char, nil
    end
    d = Copy(d)
    Migrate(d, SCHEMA_VERSION, STEPS.diary)
    return acc, char, d
end

ns._test.Copy = Copy

local function SettingsHome(key)
    return ACCOUNT_SETTINGS[key] ~= nil and account.settings or character.settings
end

-- ns.db: the diary, with `settings` reading and writing whichever file each
-- key lives in. Neither table is saved itself, so the metatables never reach
-- a SavedVariables file.
local function View()
    local settings = setmetatable({}, {
        __index = function(_, key) return SettingsHome(key)[key] end,
        __newindex = function(_, key, value) SettingsHome(key)[key] = value end,
    })
    return setmetatable({ settings = settings }, { __index = diary, __newindex = diary })
end

-- Whether each file came back with data this load, taken before anything
-- is filled in (save guard G1, ns.CheckLostFiles): { account, character }.
-- "With data" is any content at all rather than a `schema`: every file this
-- addon has written since 11 Oct 2026 carries one (Migrate stamps it), so
-- the two agree on a real save, and `next` also counts an account file
-- older than that, which carries a diary's number or none (OldShape). It is
-- the same test as ns.dbRestored's.
local came

-- The save guard's chat line for the session (ns.ReportSaveGuard) is given
-- once per load.
local reported

-- Whether the client handed back saved data this load.
--
-- Session 2 found a beta build that did not restore SavedVariables across
-- `/reload`: the file on disk was written correctly and came back empty on
-- the next load. Fixed in the client since, but the flag stays: it is cheap,
-- and the failure is invisible otherwise, since an empty database looks
-- exactly like a first run. Core/Events.lua reports it with debug on.
--
-- The save guard (.claude/features/save-guard.md) decides what is kept:
--
--   healthy     the saved tables are used and written back, as always; a
--               table with steps to run is migrated on a copy that then
--               replaces it (G3).
--   "newer"     a file or the diary in use was saved by a newer build (G2):
--               the session runs on copies of both files, the globals keep
--               the originals, untouched, for the client to write back.
--   "migration" a step failed (G3): the globals keep the originals,
--               untouched, and the session runs on fresh defaults, so
--               nothing half-migrated is ever read or written.
--
-- ns.dbUnsaved says which (nil when healthy), ns.dbUnsavedError holds a
-- failed step's error. Either way the module's `account`, `character` and
-- `diary` are what the session uses; every function here reads those,
-- never the globals.
function ns.InitDB()
    local function Saved(t) return type(t) == "table" and next(t) ~= nil end
    came = { account = Saved(SocialDiaryDB), character = Saved(SocialDiaryCharDB) }
    local restored = came.account or came.character
    ns.dbUnsaved, ns.dbUnsavedError, ns.dbLost, reported = nil, nil, nil, nil

    SocialDiaryDB = type(SocialDiaryDB) == "table" and SocialDiaryDB or {}
    SocialDiaryCharDB = type(SocialDiaryCharDB) == "table" and SocialDiaryCharDB or {}
    local savedAccount, savedCharacter = SocialDiaryDB, SocialDiaryCharDB

    -- G2, asked of the files as saved, before anything changes either. An
    -- old-shaped account file is not ahead (its number is a diary's), and
    -- the diary to be loaded is found the way InitDB finds it below.
    -- KeepOldDiary comes after this, inside Bring: it rearranges the
    -- account file, so when a newer save trips here it must run on the
    -- copy, never on the original we promise to leave alone.
    local homeTable, homeKey = DiaryHome(savedAccount, savedCharacter)
    local newer = Ahead(savedAccount, ACCOUNT_SCHEMA) and not OldShape(savedAccount)
        or Ahead(savedCharacter, CHARACTER_SCHEMA)
        or Ahead(homeTable[homeKey], SCHEMA_VERSION)
    if newer then
        ns.dbUnsaved = "newer"
        savedAccount, savedCharacter = Copy(savedAccount), Copy(savedCharacter)
    end

    -- G3: the steps, on copies. Only once every one has passed does a copy
    -- replace what is saved.
    local ok, a, c, migrated = pcall(Bring, savedAccount, savedCharacter, newer)
    if ok then
        account, character = a, c
        if migrated then
            local home, key = DiaryHome(account, character)
            home[key] = migrated
        end
        if not newer then
            SocialDiaryDB, SocialDiaryCharDB = account, character
        end
    else
        -- Nothing is written back: the globals still hold the tables as
        -- saved. The session runs on fresh tables of its own, all three,
        -- so no half-migrated part of any is read. "newer" stays the
        -- reason when it is one: updating the addon is what helps then.
        ns.dbUnsaved = ns.dbUnsaved or "migration"
        ns.dbUnsavedError = a
        if geterrorhandler then geterrorhandler()(a) end
        -- Fresh, but not a first run: the player has a diary, it just
        -- could not be read. No welcome parcel or tour (introSeen), and
        -- the language as saved, so Locale.Settle does not read the fresh
        -- "auto" as a choice that came too late.
        local saved = type(SocialDiaryDB) == "table" and type(SocialDiaryDB.settings) == "table"
            and SocialDiaryDB.settings
        local language = saved and type(saved.language) == "string" and saved.language or nil
        account = { settings = { introSeen = true, language = language } }
        character = {}
    end

    -- Stamps a new table's number; on any other, nothing is left to run.
    Migrate(account, ACCOUNT_SCHEMA, STEPS.account)
    Migrate(character, CHARACTER_SCHEMA, STEPS.character)
    -- losses (G1, ns.CheckLostFiles): additive, an older file gets it empty
    -- from here; no step, the account schema stays. trims (the save budget,
    -- ns.OpenTrim below) the same way.
    ApplyDefaults(account, { settings = ACCOUNT_SETTINGS, own = {}, hints = HINTS, losses = {}, trims = {} })
    ApplyDefaults(character, { settings = CHARACTER_SETTINGS })

    -- Read once: the diary in use stays the same until the next load.
    ns.diaryShared = account.settings.shareDiary == true
    local home = ns.diaryShared and account or character
    local key = ns.diaryShared and "shared" or "data"
    if type(home[key]) ~= "table" then home[key] = {} end
    diary = home[key]
    Migrate(diary, SCHEMA_VERSION, STEPS.diary)
    ApplyDefaults(diary, DIARY)

    ns.db = View()
    -- The saved pages of strangers split into the map (R4): here, at
    -- ADDON_LOADED, behind the loading screen, at once. Guarded (review
    -- RV6, 7 Dec 2026): a page that will not split is kept as it was by
    -- Load itself; should anything else in it fail, the error is reported,
    -- the pages it did not take stay in the diary, and the logout's Page
    -- carries them as they are.
    local loaded, loadErr = pcall(ns.Strangers.Load, ns.db)
    if not loaded and geterrorhandler then geterrorhandler()(loadErr) end
    -- A packed stranger is unpacked when their GUID is asked for (Core/Strangers.lua).
    ns.Strangers.Attach()
    -- A new character's Auto-Add rules, after the defaults (never one of
    -- them: Core/AutoAdd.lua).
    ns.AutoAdd.Seed()
    ns.dbRestored = restored
    ns.Touch()
    return ns.db
end

-- The save guard's one chat line when this session's diary is not saved
-- (G2, G3). Not from InitDB: that runs at ADDON_LOADED, before the
-- language is settled (Locale.Settle) and before the chat frame is sure to
-- show it. Core/Events.lua calls it at PLAYER_LOGIN. Once per load.
function ns.ReportSaveGuard()
    if not ns.dbUnsaved or reported then return end
    reported = true
    if ns.dbUnsaved == "newer" then
        -- A newer Social Diary saved it: this version leaves it alone and
        -- writes nothing back until the player updates.
        ns.Print(ns.L["your diary was saved by a newer version of Social Diary, so this one leaves it untouched. Nothing you do is written down until you update the addon."])
    else
        -- A migration step failed: the saved diary stays as it was, nothing
        -- is written back; the report goes through the Feedback page's
        -- GitHub link.
        ns.Print(ns.L["your diary could not be updated to this version, so it is left exactly as it was and nothing you do now is written down. Please report this on GitHub: the link is on the Feedback page in the settings."])
    end
end

-- How many of the lost files' records the account file keeps (G1).
local LOSSES_KEPT = 10

-- The save budget's newest record about the diary in use (`trims`, below),
-- and its place in the list: a shared diary's records (`shared`) while the
-- diary is shared, else this character's own. Another character's record
-- is about another file, so it is neither told here nor carried on (review
-- 2 Dec 2026: an alt was told to copy its own small file, and the
-- character whose file was at risk never heard).
local function LastTrim()
    local trims = account and account.trims
    if type(trims) ~= "table" then return nil end
    local guid = ns.Plain(UnitGUID("player"))
    for i = #trims, 1, -1 do
        local rec = trims[i]
        if type(rec) == "table" then
            if ns.diaryShared then
                if rec.shared == true then return rec, i end
            elseif not rec.shared and guid ~= nil and rec.guid == guid then
                return rec, i
            end
        end
    end
    return nil
end

-- G1: a save file that did not come back. At PLAYER_LOGIN, before
-- ns.TouchOwnCharacter stamps this character into `own` (Core/Events.lua):
--
--   "character"  the account file came back, knows this character (it has
--                logged in with the diary before: `lastLogin`), and the
--                character file came back empty.
--   "account"    the character file came back with data and the account
--                file empty. The parcel is not offered as to a first run
--                (introSeen): the player has been here before.
--
-- Both empty is a first run, or both lost; nobody can tell (debug line only,
-- Core/Events.lua). Not while ns.dbUnsaved is set: that session reads
-- copies or fresh defaults, and its record would not be kept anyway.
--
-- On a detection: ns.dbLost, a record in the account file's `losses`
-- (newest LOSSES_KEPT), and one chat line naming the game's .bak beside
-- the file. Returns the case, or nil.
--
-- A character's own diary that was over the save budget at its last logout
-- (the save budget's record, below) is taken to be the file the client
-- refused for its size: the line says so instead, because the .lua and the
-- .bak it would name are that same file, and putting it back loses it
-- again. The loss's record takes the count (`constants`) and the budget's
-- record goes: it was about a file that is no longer the one in use. A
-- shared diary cannot be told this way, its record is in the file that did
-- not come back.
function ns.CheckLostFiles()
    if ns.dbUnsaved or not came or not account then return nil end
    local guid = ns.Plain(UnitGUID("player"))
    local case
    if came.account and not came.character then
        local mine = guid and type(account.own) == "table" and account.own[guid]
        if type(mine) == "table" and mine.lastLogin ~= nil then case = "character" end
    elseif came.character and not came.account then
        case = "account"
        account.settings.introSeen = true
    end
    if not case then return nil end

    ns.dbLost = case
    if type(account.losses) ~= "table" then account.losses = {} end
    local losses = account.losses
    local loss = { t = ns.Now(), file = case, guid = guid }
    losses[#losses + 1] = loss
    while #losses > LOSSES_KEPT do table.remove(losses, 1) end

    local last, at
    if case == "character" and not ns.diaryShared then last, at = LastTrim() end
    if last and last.over then
        loss.constants = last.constants
        table.remove(account.trims, at)
        -- The character's save file did not load, and at its last logout it
        -- was over the size the game can load, so that is almost certainly
        -- why (an inference: the line says "most likely"). The diary is
        -- still in the file on disk (social_diary.lua, and
        -- social_diary.lua.bak once the game saves), but the game cannot
        -- read it, so the ordinary remedy below, putting the larger file
        -- back, would fail the same way and the line says so. Logging out
        -- or reloading writes this near-empty session over it, so both
        -- files are copied away first. Then a report on GitHub (the
        -- Feedback page's link), where the file can be made to fit.
        ns.Print(ns.L["this character's save file did not load, most likely because its diary has grown too large for the game to load. The diary is still in the file, but the next save would write over it. Without logging out or reloading, copy social_diary.lua and social_diary.lua.bak from WTF/Account/<account>/<realm>/<character>/SavedVariables somewhere safe. Putting the file back as it is will not help, because the game would fail to load it again. Please report this on GitHub so the file can be made to fit: the link is on the Feedback page in the settings."])
    elseif case == "character" then
        -- The character file did not load. With a shared diary it holds only
        -- the character's settings, so the line names both. Logging out,
        -- exiting or /reload is itself a save: the game turns the file on
        -- disk into the .bak and writes this session's near-empty table as
        -- the .lua. If the file on disk was intact and only the read failed,
        -- the good save is the .bak after that; if the file on disk was
        -- damaged, the good save is the .bak now, and the save overwrites
        -- it. So both are copied away first, while the game is still open,
        -- and the larger one (the one that holds the save) is put back
        -- after exiting.
        ns.Print(ns.L["this character's save file did not load: its settings are missing, and its diary too unless the diary is shared. Without logging out or reloading, copy social_diary.lua and social_diary.lua.bak from WTF/Account/<account>/<realm>/<character>/SavedVariables somewhere safe. Then exit the game and, before you log this character in again, put the larger of the two back as social_diary.lua."])
    else
        -- The account file did not load: the account's settings, and the
        -- shared diary if there is one. Same remedy, in the account folder,
        -- before any character logs in.
        ns.Print(ns.L["the account's save file did not load: the settings for every character are missing, and the diary too if your characters share one. Without logging out or reloading, copy social_diary.lua and social_diary.lua.bak from WTF/Account/<account>/SavedVariables somewhere safe. Then exit the game and, before you log in again on any character, put the larger of the two back as social_diary.lua."])
    end
    return case
end

--------------------------------------------------------------------------
-- The save budget (.claude/features/save-budget.md)
--------------------------------------------------------------------------
--
-- The client compiles a save file as one Lua chunk, and a chunk holds at
-- most 262,144 constants: every distinct string and every distinct number
-- in the file, keys and values alike, and the variable's name. Past that
-- the file is refused whole ("constant table overflow", a line in Logs/ and
-- nothing else), the addon is handed nil, starts fresh, and the next save
-- writes the empty diary over the file. Seen in the client on 2 Dec 2026:
-- a file with 200,000 distinct numbers loaded whole, one with 300,000 came
-- back nil.
--
-- So the file is counted at logout, and over the budget the strangers seen
-- longest ago are forgotten (ns.Strangers.Budget, Core/Strangers.lua).
-- The budget is the count that was seen to load, not the limit itself.
ns.CONSTANT_LIMIT = 262144
ns.CONSTANT_BUDGET = 200000

-- The count's one set: every string, number and table met so far. A string
-- and a number that print alike are two keys of it, as they are two
-- constants. Module locals rather than a closure a call: the walk makes
-- nothing but this set, however many values it passes.
local met, constants, skipping

local function Met(v)
    local kind = type(v)
    if kind == "string" then
        if not met[v] then met[v], constants = true, constants + 1 end
    elseif kind == "number" then
        -- One that is not equal to itself cannot be a key, and is no
        -- constant the others are not.
        if v == v and not met[v] then met[v], constants = true, constants + 1 end
    elseif kind == "table" and not met[v] then
        -- Once each: a table saved in two places is written twice, with the
        -- same constants both times, and one inside itself would never end.
        met[v] = true
        -- next, never pairs or an index: a table's metatable is not asked.
        -- The diary's `characters` and `sightings` may still unpack a
        -- stranger asked for by GUID when this runs (Core/Strangers.lua);
        -- walked this way nobody is unpacked, and nobody is missed either:
        -- who is packed is a key and a line in `strangers`, or a record in
        -- `strangerPages` once a logout has paged them, under the same root.
        local skip = skipping and skipping[v]
        for key, value in next, v do
            if not (skip and skip[key]) then
                Met(key)
                Met(value)
            end
        end
    end
end

-- How many constants the client needs to load `root` saved as the variable
-- `name`: the distinct strings plus the distinct numbers anywhere under it,
-- as a key or as a value, plus the name. More than the client's own count
-- wherever it can only guess: a list's positions count as numbers though
-- the client writes most of them as a comment, and two numbers the file
-- would spell alike count as two. true, false and whatever cannot be saved
-- are not counted, nor is a number that is not equal to itself.
--
-- So it can come out a few below the client's, three or so at most (review
-- 2 Dec 2026): stock Lua 5.1 can put true and false among the constants
-- (as a field's value while the table has under 256 of them), and the
-- client writes a number that is not one as a word. The budget's margin
-- under the limit, 62,144, covers that many times over.
--
-- `skip` (optional): [table] = { [key] = true }, those keys of that table
-- (and what is under them) left out of the count: the save budget asks what
-- the file would hold without its strangers (Core/Strangers.lua).
function ns.CountConstants(root, name, skip)
    met, constants, skipping = {}, 0, skip
    local ok, err = pcall(Met, root)
    if ok and type(name) == "string" then Met(name) end
    local n = constants
    met, constants, skipping = nil, nil, nil
    if not ok then error(err, 0) end
    return n
end

-- The saved variable the diary in use is written inside, and its name: the
-- account's while the diary is shared, else this character's.
function ns.SavedRoot()
    if ns.diaryShared then return SocialDiaryDB, "SocialDiaryDB" end
    return SocialDiaryCharDB, "SocialDiaryCharDB"
end

-- The diary in use as a table, not the ns.db view over it: what a count
-- of the saved root meets (the save budget's Without, Core/Strangers.lua).
function ns.DiaryTable()
    return diary
end

-- How many of the budget's records the account file keeps.
local TRIMS_KEPT = 10

-- A new record of a logout that found the diary over the budget, for
-- ns.Strangers.Budget to fill in: appended to the account file's `trims`
-- (newest TRIMS_KEPT), `{ t, guid = this character, dropped = 0, over =
-- true }`, and `shared = true` when the diary counted is the shared one.
-- Budget sets `dropped` and `constants`, and takes `over` off again once
-- the count is under; ns.ReportTrim sets `told`. It is opened before the
-- last count because, with a shared diary, it is in the file being counted.
--
-- A diary that stays over opens one at every logout. The new record then
-- takes the place of the one before it about the same diary (LastTrim) and
-- keeps its `told`: the player hears once while it stays over, not at
-- every login, and one diary's records do not push another's out of the
-- list (review 2 Dec 2026).
--
-- PRV: `guid` is one of the user's own characters, as in `losses` and
-- `own`; nobody else's is kept here, so there is nobody to forget.
function ns.OpenTrim()
    if ns.dbUnsaved or not account then return nil end
    if type(account.trims) ~= "table" then account.trims = {} end
    local trims = account.trims
    local record = { t = ns.Now(), guid = ns.Plain(UnitGUID("player")), dropped = 0, over = true }
    if ns.diaryShared then record.shared = true end
    local last, at = LastTrim()
    if last and last.over then
        record.told = last.told
        table.remove(trims, at)
    end
    trims[#trims + 1] = record
    while #trims > TRIMS_KEPT do table.remove(trims, 1) end
    return record
end

-- PLAYER_LOGIN (Core/Events.lua), after ns.CheckLostFiles: the last logout
-- of the diary in use (LastTrim: never another character's own) ended over
-- the budget, forgetting strangers did not make the diary small enough
-- (none were left, or the rounds ran out: the record does not say which).
-- Said once while it stays over (`told`, which ns.OpenTrim carries on).
-- Not while ns.dbUnsaved is set: `told` would not be kept, and the line
-- would come at every login. A file lost to its size has no record left
-- by now (ns.CheckLostFiles), so "nothing is lost yet" is never said
-- beside it.
function ns.ReportTrim()
    if ns.dbUnsaved or not account then return end
    local last = LastTrim()
    if not last or not last.over or last.told then return end
    -- The line says only that forgetting strangers was not enough, never
    -- that every stranger is gone: the record does not tell which. One
    -- line for a shared diary and a character's own, so it names both
    -- folders. The copy comes first: it is what keeps the diary if the
    -- next load fails.
    ns.Print(ns.L["your diary has grown so large that the game may soon fail to load it, and forgetting the strangers seen longest ago did not make it small enough. Nothing is lost yet. Make a copy of social_diary.lua now: it is in WTF/Account/<account>/SavedVariables if your characters share one diary, and in WTF/Account/<account>/<realm>/<character>/SavedVariables if they do not. Then please report this on GitHub, because it is not meant to happen: the link is on the Feedback page in the settings."])
    last.told = true
end

-- DAT-1: share one diary between all of the user's characters, or keep one
-- each. Takes effect at the next load, which the settings page does at once.
-- Nothing is copied either way: each diary is kept where it is, so switching
-- back finds it as it was.
function ns.ShareDiary(on)
    account.settings.shareDiary = on and true or false
end

-- The user's own characters, account-wide in either case, so that an alt is
-- never a stranger in another character's diary: [guid] = { first, surname,
-- realm, level, lastLogin }.
function ns.OwnCharacters()
    return account.own
end

-- The hints' record (Core/Hints.lua), account-wide; nil before InitDB.
function ns.HintState()
    return account and account.hints
end

-- The user's settings, for the surfaces that read or set one by name (the
-- intro, the Recently nearby page, the toasts), so they do not reach into
-- the saved table's layout. SettingDefault is the shipped value, for a
-- reader that has to fall back on it.
function ns.Setting(key)
    return ns.db.settings[key]
end

-- SetSetting says so (SD_SETTING_CHANGED, Core/Events.lua), once the value
-- is written, so what a setting shows or hides follows it at once without
-- the settings page knowing who that is.
function ns.SetSetting(key, value)
    ns.db.settings[key] = value
    if ns.Fire then ns.Fire("SD_SETTING_CHANGED", key, value) end
end

function ns.SettingDefault(key)
    if ACCOUNT_SETTINGS[key] ~= nil then return ACCOUNT_SETTINGS[key] end
    return CHARACTER_SETTINGS[key]
end

-- Whether a setting is the account's rather than this character's.
function ns.IsAccountSetting(key)
    return ACCOUNT_SETTINGS[key] ~= nil
end

-- A per-character default a registry brings for a key of its own: a
-- feature's kind of toast card has its switch (Toast.RegisterKind,
-- UI/Windows/Reunion/Queue.lua), and core must not name the feature in
-- CHARACTER_SETTINGS to give it one. It goes into that table all the
-- same, so the table stays the one list of which file a key lives in
-- (.claude/rules/settings.md) and SettingDefault knows it. Registered as
-- the files load, before InitDB, it is filled in with the rest; registered
-- later (a test), it is filled in now where the character has no value.
-- A key the diary already has a default for keeps it.
function ns.RegisterSettingDefault(key, value)
    if type(key) ~= "string" or value == nil then return end
    if ACCOUNT_SETTINGS[key] ~= nil or CHARACTER_SETTINGS[key] ~= nil then return end
    CHARACTER_SETTINGS[key] = value
    local settings = character and character.settings
    if type(settings) == "table" and settings[key] == nil then settings[key] = value end
end

-- A setting that must be a positive number to mean anything (a window, a
-- gap), read with its default standing in for anything else: a hand-edited
-- SavedVariables file or an old build's value must not turn into "keep
-- nothing" or "never close".
function ns.PositiveSetting(key)
    local value = ns.db.settings[key]
    if type(value) ~= "number" or value <= 0 then return ns.SettingDefault(key) end
    return value
end

-- INT-2 and SIG-7's one window (D3), in days.
function ns.BufferDays()
    return ns.PositiveSetting("bufferDays")
end

-- The oldest time still inside the window: anything before it is pruned or
-- rolled up. `days` overrides the setting.
function ns.Cutoff(now, days)
    return (now or ns.Now()) - (days or ns.BufferDays()) * ns.DAY
end

-- PRV-3's "delete everything": the diary in use, this character's own or
-- the shared one. The settings stay, because they are the user's preferences
-- rather than data about anybody, and so does the list of the user's own
-- characters. The table is emptied in place rather than replaced, since it
-- is the object the client writes back at logout.
function ns.WipeData()
    -- An import under way is called off first: its rollback would write
    -- earlier imports back into the fresh diary (ns.ForgetEverywhere says so too).
    if ns.RT60 and ns.RT60.Running and ns.RT60.Running() then ns.RT60.Cancel() end
    for key in pairs(diary) do diary[key] = nil end
    ApplyDefaults(diary, DIARY)
    ns.Strangers.Attach()
    -- The saved tables are fresh already. This reaches what is kept in memory
    -- only: sighting encounters, the capture queue, waiting toasts, the
    -- picker's recent list.
    ns.ForgetEverywhere(nil)
    ns.TouchOwnCharacter()
    ns.Touch()
end

-- DAT-3: "settings show the current size". A rough walk, not a
-- serialisation: strings by length, numbers and booleans at a flat rate, and
-- a per-entry overhead for the Lua syntax around each value. Good to within a
-- factor that does not matter for "is this getting big".
local function Size(value, depth)
    local kind = type(value)
    if kind == "string" then return #value + 4 end
    if kind ~= "table" or depth > 20 then return 8 end

    local total = 4
    for key, inner in pairs(value) do
        total = total + Size(key, depth + 1) + Size(inner, depth + 1) + 6
    end
    return total
end

-- The diary in use, not the account file around it: this character's whole
-- file while it keeps its own, the shared diary alone while it shares one.
function ns.EstimateSize()
    return Size(ns.diaryShared and diary or character, 0)
end

-- The same walk over one part of it: a character's route (Journey.Size).
function ns.EstimateSizeOf(value)
    return Size(value, 0)
end

-- Past this the Memory settings warn: the whole file is read at every login
-- and /reload (NFR-2), and diary history is never pruned.
ns.SIZE_WARNING = 20 * 1024 * 1024

-- A character whose bookplate stamp was taken this login before the client
-- knew the zone (TouchOwnCharacter).
local begunPending

-- The same login, once the client knows where it is: the zone the stamp
-- missed. On PLAYER_ENTERING_WORLD and ZONE_CHANGED_NEW_AREA (Core/Events.lua).
function ns.FillBegunZone()
    if not begunPending then return end
    local begun = ns.db.meta.begun[begunPending]
    local zone = ns.Where().zone
    if type(begun) ~= "table" then
        begunPending = nil
    elseif zone and zone ~= "" then
        begun.zone = begun.zone or zone
        begunPending = nil
    end
end

-- Records which of the user's own characters is logged in, so later records
-- can note who was present (DAT-1).
function ns.TouchOwnCharacter()
    local guid = ns.Plain(UnitGUID("player"))
    if not guid then return end

    -- Through the normalizer like every other name: build 70009 was seen to
    -- hand back the surname where UnitFullName used to put the realm, and the
    -- old code stored "Nye" as this character's realm.
    local first, surname = ns.NameFromUnit("player")
    local own = ns.OwnCharacters()
    local entry = own[guid] or {}

    entry.first = first or entry.first
    entry.surname = surname or entry.surname
    entry.realm = ns.Plain(GetRealmName())
    entry.level = ns.Plain(UnitLevel("player"), entry.level)
    -- The class token ("DRUID"), for the character picker's colours
    -- (UI/Journey/Viewing.lua). Additive: an older own entry gets it at this
    -- character's next login.
    entry.class = ns.Plain(select(2, UnitClass("player"))) or entry.class
    -- The guild name, for the Guild Diary (Core/GuildDiary.lua). Best-effort
    -- at login (guild data may load a moment later); kept if the client has
    -- none yet rather than wiped. Additive, no schema change.
    entry.guild = (GetGuildInfo and ns.Plain((GetGuildInfo("player")))) or entry.guild
    entry.lastLogin = ns.Now()
    own[guid] = entry

    -- When this character began this diary: the first login it was seen at,
    -- and where, and at what level.
    local meta = ns.db.meta
    local begun = meta.begun[guid]
    if type(begun) ~= "table" then
        local where = ns.Where()
        begun = { time = entry.lastLogin, zone = where.zone, level = entry.level }
        meta.begun[guid] = begun
        -- At login the client may not know the zone yet (in the client,
        -- 9 Oct 2026, it said ""): FillBegunZone takes it once it does.
        if begun.zone == "" then begun.zone = nil end
        if not begun.zone then begunPending = guid end
    end

    meta.lastLogin = entry.lastLogin
    ns.ownGUID = guid
end
