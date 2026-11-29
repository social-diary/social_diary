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
local SCHEMA_VERSION = 9     -- a diary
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
    -- A notice the first time the diary is read in a translation (each
    -- language once, Core/Hints.lua's Languages): it is machine-made, and
    -- how to suggest a better wording. Its own switch, beside the update's.
    showLanguageHint = true,
    -- The "Suggest Translation" slip behind the book's top edge, where the
    -- diary reads a translation (UI/Windows/Suggest/Strip.lua): out or
    -- put away, Settings > Language. The account's, as the language is.
    -- An added field: an older table gets it from here, no step.
    showSuggestStrip = true,
    -- "Diary Size" (Settings > Interface): the diary's windows, in percent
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
-- (a build that numbered its own steps before this one) only waits for its
-- login.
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

-- Before schema 4 the account file was the one diary, every character's.
-- It is kept as the shared diary rather than thrown away, so turning sharing
-- on finds it again; each character's own diary starts empty.
local function KeepOldDiary(account)
    if type(account.diary) ~= "table" or account.shared ~= nil then return end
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
-- set by InitDB.
local account, character, diary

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

-- Whether the client handed back saved data this load.
--
-- Session 2 found a beta build that did not restore SavedVariables across
-- `/reload`: the file on disk was written correctly and came back empty on
-- the next load. Fixed in the client since, but the flag stays: it is cheap,
-- and the failure is invisible otherwise, since an empty database looks
-- exactly like a first run. Core/Events.lua reports it with debug on.
function ns.InitDB()
    local function Saved(t) return type(t) == "table" and next(t) ~= nil end
    local restored = Saved(SocialDiaryDB) or Saved(SocialDiaryCharDB)

    SocialDiaryDB = type(SocialDiaryDB) == "table" and SocialDiaryDB or {}
    SocialDiaryCharDB = type(SocialDiaryCharDB) == "table" and SocialDiaryCharDB or {}
    account, character = SocialDiaryDB, SocialDiaryCharDB
    KeepOldDiary(account)

    Migrate(account, ACCOUNT_SCHEMA, STEPS.account)
    Migrate(character, CHARACTER_SCHEMA, STEPS.character)
    ApplyDefaults(account, { settings = ACCOUNT_SETTINGS, own = {}, hints = HINTS })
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
    -- A packed stranger is unpacked when their GUID is asked for (Core/Strangers.lua).
    ns.Strangers.Attach()
    -- A new character's Auto-Add rules, after the defaults (never one of
    -- them: Core/AutoAdd.lua).
    ns.AutoAdd.Seed()
    ns.dbRestored = restored
    ns.Touch()
    return ns.db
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
