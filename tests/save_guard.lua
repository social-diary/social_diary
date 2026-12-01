-- The save guard (.claude/features/save-guard.md): a save file that did not
-- come back (G1), a save from a newer version (G2), and migrations run on a
-- copy (G3). Written from the design, on hand-built save tables: each case
-- sets the two SavedVariables as the client would hand them back, loads
-- (ns.InitDB, then the login check), and reads what reached the globals.
--
-- Every name here is invented.

local T = ...
local mock, F = T.mock, T.F
local Section, Check, Eq = T.Section, T.Check, T.Eq
local SELF, DAY = F.SELF, T.DAY

local ALT = "Player-4707-0ABCDEF2"      -- another of the user's characters
local GUEST = "Player-4707-00C0FFEE"    -- a made-up diary entry

--------------------------------------------------------------------------
-- Helpers
--------------------------------------------------------------------------

local function Copy(v)
    if type(v) ~= "table" then return v end
    local out = {}
    for k, x in pairs(v) do out[Copy(k)] = Copy(x) end
    return out
end

-- Where two tables first differ, or nil. Also fails on a metatable that
-- reached a saved table: the originals must come back exactly as they went.
local function Diff(a, b, path)
    path = path or "root"
    if type(a) ~= type(b) then return path .. " (type)" end
    if type(a) ~= "table" then
        if a ~= b then return path .. (" (%s vs %s)"):format(tostring(a), tostring(b)) end
        return nil
    end
    if getmetatable(a) ~= nil then return path .. " (a metatable was set)" end
    for k, v in pairs(a) do
        local d = Diff(v, b[k], path .. "." .. tostring(k))
        if d then return d end
    end
    for k in pairs(b) do
        if a[k] == nil then return path .. "." .. tostring(k) .. " (missing)" end
    end
    return nil
end

local function Same(actual, snapshot, what)
    local d = Diff(actual, snapshot)
    Check(d == nil, what .. (d and (": differs at " .. d) or ""))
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

-- The game's error handler, as the client has one: errors a guard catches
-- are handed to it, not swallowed. The mock has none, so it is put in for
-- the loads that should report one, and taken away again after.
local function CatchErrors()
    local errs = {}
    _G.geterrorhandler = function() return function(e) errs[#errs + 1] = tostring(e) end end
    return function()
        _G.geterrorhandler = nil
        return errs
    end
end

--------------------------------------------------------------------------
-- The addon, and this build's three version numbers
--------------------------------------------------------------------------

local ns = T.Load()
mock.SetUnit("player", SELF)
mock.fire("ADDON_LOADED", ns.addonName)

local SV = ns._test.SchemaVersion
-- Read off a first load rather than written down: the account and
-- character numbers are local to Core/DB.lua.
local AS, CS = _G.SocialDiaryDB.schema, _G.SocialDiaryCharDB.schema
Check(type(SV) == "number" and type(AS) == "number" and type(CS) == "number",
    "the three version numbers")

local NOW = ns.Now()

-- An account file as a healthy save hands it back: the reader past the
-- parcel, and the user's own characters, this one among them when `self`.
local function Account(self)
    local own = { [ALT] = { first = "Pellow", surname = "Brack", lastLogin = NOW - 3 * DAY } }
    if self then
        own[SELF.guid] = { first = "Ulverston", surname = "Nye", lastLogin = NOW - DAY }
    end
    return { schema = AS, settings = { introSeen = true, showHints = false }, own = own }
end

-- A diary with something in it the test can read back.
local function Diary(schema)
    return {
        schema = schema or SV,
        diary = {},
        meta = { lastLogin = NOW - DAY },
        futureField = { kept = "a pressed thistle from Hollowmere" },
    }
end

local function Character(diary)
    return { schema = CS, settings = { toasts = false }, data = diary or Diary() }
end

-- One load: the globals as given, InitDB, and (unless `noLogin`) the
-- login check called straight. Returns what was printed.
local function Load(account, character, noLogin)
    _G.SocialDiaryDB, _G.SocialDiaryCharDB = account, character
    local stop = Listen()
    ns.InitDB()
    if not noLogin then ns.CheckLostFiles() end
    return stop()
end

-- The same through the client's events: InitDB at ADDON_LOADED, the check
-- at PLAYER_LOGIN.
local function LoadByEvents(account, character)
    _G.SocialDiaryDB, _G.SocialDiaryCharDB = account, character
    local stop = Listen()
    mock.fire("ADDON_LOADED", ns.addonName)
    mock.fire("PLAYER_LOGIN")
    return stop()
end

local function Losses()
    local l = _G.SocialDiaryDB.losses
    return type(l) == "table" and l or {}
end

local function Mentions(said, text)
    for _, line in ipairs(said) do
        if line:find(text, 1, true) then return true end
    end
    return false
end

--------------------------------------------------------------------------
Section("a healthy load is untouched (all three guards invisible)")

local said = Load(Account(true), Character())
Eq(ns.dbUnsaved, nil, "a healthy load flagged as unsaved")
Eq(ns.dbLost, nil, "a healthy load flagged as lost")
Eq(ns.dbRestored, true, "a healthy load reported as not restored")
Eq(#said, 0, "a healthy load printed a chat line")
Check(type(_G.SocialDiaryDB.losses) == "table", "losses has no default")
Eq(#Losses(), 0, "a healthy load recorded a loss")
Eq(ns.db.futureField.kept, "a pressed thistle from Hollowmere", "the diary was not loaded")
-- Writes reach the save as before: the guard does not cut a healthy load off.
ns.db.futureField.kept = "a blue feather"
Eq(_G.SocialDiaryCharDB.data.futureField.kept, "a blue feather", "a healthy diary does not write to the save")
ns.db.settings.toasts = true
Eq(_G.SocialDiaryCharDB.settings.toasts, true, "a healthy character setting does not write to the save")

-- Through the events: the same, and the whole login says nothing.
said = LoadByEvents(Account(true), Character())
Eq(ns.dbUnsaved, nil, "a healthy login flagged as unsaved")
Eq(ns.dbLost, nil, "a healthy login flagged as lost")
Eq(#said, 0, "a healthy login printed a chat line")
Eq(#Losses(), 0, "a healthy login recorded a loss")

--------------------------------------------------------------------------
Section("a first run (both files empty) is untouched")

said = Load(nil, nil)
Eq(ns.dbRestored, false, "a first run reported as restored")
Eq(ns.dbUnsaved, nil, "a first run flagged as unsaved")
Eq(ns.dbLost, nil, "a first run read as a lost file")
Eq(#said, 0, "a first run printed a chat line")
Eq(#Losses(), 0, "a first run recorded a loss")
Eq(_G.SocialDiaryDB.settings.introSeen, false, "a first run skipped the welcome")

said = LoadByEvents({}, {})
Eq(ns.dbLost, nil, "a first run (events) read as a lost file")
Eq(#said, 0, "a first run (events) printed a chat line")
Eq(#Losses(), 0, "a first run (events) recorded a loss")

--------------------------------------------------------------------------
Section("the character file did not come back (G1)")

said = Load(Account(true), nil)
Eq(ns.dbLost, "character", "a lost character file not detected")
Eq(ns.dbUnsaved, nil, "a lost file is not an unsaved session")
Eq(#Losses(), 1, "the loss was not recorded")
local loss = Losses()[1]
Eq(loss.file, "character", "the loss names the wrong file")
Eq(loss.guid, SELF.guid, "the loss names the wrong character")
Eq(loss.t, NOW, "the loss has no time")
Eq(#said, 1, "a lost character file is not one chat line")
Check(Mentions(said, "social_diary.lua.bak"), "the chat line does not name the game's .bak file")

-- The return value is the flag.
Load(Account(true), {}, true)
Eq(ns.CheckLostFiles(), "character", "CheckLostFiles does not return what it found")

-- Through the events, which also proves the check runs before
-- TouchOwnCharacter (the next section is the one that fails otherwise).
said = LoadByEvents(Account(true), {})
Eq(ns.dbLost, "character", "a lost character file not detected at PLAYER_LOGIN")
Eq(#Losses(), 1, "the loss was not recorded at PLAYER_LOGIN")
Eq(Losses()[1].guid, SELF.guid, "the loss at PLAYER_LOGIN names the wrong character")
Eq(#said, 1, "a lost character file at PLAYER_LOGIN is not one chat line")
Check(ns.OwnCharacters()[SELF.guid].lastLogin == NOW, "the login was not stamped after the check")

-- A /reload after it: the session went on and filled the character file, so
-- the next load is a healthy one, and the loss is not told twice.
said = LoadByEvents(_G.SocialDiaryDB, _G.SocialDiaryCharDB)
Eq(ns.dbLost, nil, "a reload after a loss reported it again")
Eq(#Losses(), 1, "a reload after a loss recorded it again")
Eq(#said, 0, "a reload after a loss printed again")

--------------------------------------------------------------------------
Section("an empty character file on a new alt is a first login, not a loss")

said = Load(Account(false), nil)
Eq(ns.dbLost, nil, "a new alt read as a lost character file")
Eq(#Losses(), 0, "a new alt recorded a loss")
Eq(#said, 0, "a new alt printed a chat line")

-- The order: at PLAYER_LOGIN the check must come before TouchOwnCharacter
-- stamps own[guid], or every new alt reads as a lost file.
said = LoadByEvents(Account(false), {})
Eq(ns.dbLost, nil, "a new alt at PLAYER_LOGIN read as lost (the check ran after TouchOwnCharacter?)")
Eq(#Losses(), 0, "a new alt at PLAYER_LOGIN recorded a loss")
Eq(#said, 0, "a new alt at PLAYER_LOGIN printed a chat line")
Check(ns.OwnCharacters()[SELF.guid], "the new alt was not stamped")

-- Known only by name, never logged in with the addon (no lastLogin): not a loss.
local known = Account(false)
known.own[SELF.guid] = { first = "Ulverston", surname = "Nye" }
Load(known, nil)
Eq(ns.dbLost, nil, "an own entry without lastLogin read as a lost file")

--------------------------------------------------------------------------
Section("the account file did not come back (G1)")

said = Load(nil, Character())
Eq(ns.dbLost, "account", "a lost account file not detected")
Eq(ns.dbUnsaved, nil, "a lost account file is not an unsaved session")
Eq(_G.SocialDiaryDB.settings.introSeen, true, "a returning player is offered the first-run welcome")
Eq(#Losses(), 1, "the account loss was not recorded")
Eq(Losses()[1].file, "account", "the account loss names the wrong file")
Eq(Losses()[1].guid, SELF.guid, "the account loss names the wrong character")
Eq(Losses()[1].t, NOW, "the account loss has no time")
Eq(#said, 1, "a lost account file is not one chat line")
Check(Mentions(said, "social_diary.lua.bak"), "the account chat line does not name the game's .bak file")
Eq(ns.db.futureField.kept, "a pressed thistle from Hollowmere", "the character's diary was not loaded")

said = LoadByEvents({}, Character())
Eq(ns.dbLost, "account", "a lost account file not detected at PLAYER_LOGIN")
Eq(_G.SocialDiaryDB.settings.introSeen, true, "the welcome is offered at PLAYER_LOGIN")
Eq(#Losses(), 1, "the account loss at PLAYER_LOGIN was not recorded")
Eq(#said, 1, "a lost account file at PLAYER_LOGIN is not one chat line")

--------------------------------------------------------------------------
Section("losses: newest 10 kept")

local full = Account(true)
full.losses = {}
for i = 1, 10 do full.losses[i] = { t = i, file = "character", guid = ALT } end
Load(full, nil)
Eq(ns.dbLost, "character", "a loss with a full list not detected")
local list = Losses()
Eq(#list, 10, "losses not capped at 10")
local oldest, newest = math.huge, nil
for _, l in ipairs(list) do
    if l.t < oldest then oldest = l.t end
    if l.t == NOW and l.guid == SELF.guid then newest = l end
end
Check(newest ~= nil, "the newest loss was not kept")
Eq(oldest, 2, "not the oldest loss was dropped")

--------------------------------------------------------------------------
Section("a save from a newer version runs on a copy (G2)")

-- Each of the three: the diary, the account file, the character file.
local function Newer(what, account, character)
    local accSnap, charSnap = Copy(account), Copy(character)
    local said = Load(account, character)
    Eq(ns.dbUnsaved, "newer", "a newer " .. what .. " not flagged")
    Eq(ns.dbLost, nil, "a newer " .. what .. " read as a lost file")
    Eq(ns.dbRestored, true, "a newer " .. what .. " reported as not restored")
    Check(_G.SocialDiaryDB == account and _G.SocialDiaryCharDB == character,
        "a newer " .. what .. ": a saved global was replaced")
    Same(account, accSnap, "a newer " .. what .. ": the account file changed at load")
    Same(character, charSnap, "a newer " .. what .. ": the character file changed at load")
    Check(ns.db ~= nil and ns.db.diary ~= nil, "a newer " .. what .. ": no diary to run on")

    -- The whole login, then writes of every kind: none reaches the save.
    -- The chat line is counted over the load and the login, wherever the
    -- build prints it.
    local stop = Listen()
    mock.fire("PLAYER_LOGIN")
    Eq(#said + #stop(), 1, "a newer " .. what .. " is not one chat line")
    Check(ns.OwnCharacters()[SELF.guid], "a newer " .. what .. ": the session does not know its character")
    ns.db.settings.toasts = true
    ns.db.settings.showHints = true
    ns.db.diary[GUEST] = { guid = GUEST, addedAt = NOW }
    ns.db.meta.lastLogin = NOW + 1
    if ns.db.futureField then ns.db.futureField.kept = "scribbled over" end
    Same(account, accSnap, "a newer " .. what .. ": the session wrote to the account file")
    Same(character, charSnap, "a newer " .. what .. ": the session wrote to the character file")
    Check(_G.SocialDiaryDB == account and _G.SocialDiaryCharDB == character,
        "a newer " .. what .. ": a saved global was replaced in the session")
end

-- A newer diary: still read this session.
local acc, chr = Account(true), Character(Diary(SV + 1))
local savedDiary = chr.data
Newer("diary", acc, chr)
Check(_G.SocialDiaryCharDB.data == savedDiary, "the newer diary is not the same saved table")
Eq(savedDiary.schema, SV + 1, "the newer diary's number was changed")
-- (read back before the writes above changed the copy: load again)
Load(Account(true), Character(Diary(SV + 1)))
Eq(ns.db.futureField.kept, "a pressed thistle from Hollowmere", "the newer diary's data is not read")
Eq(ns.db.settings.toasts, false, "the character's settings are not read beside a newer diary")

-- A newer account file.
acc = Account(true); acc.schema = AS + 1; acc.futureAccountField = { "kept" }
Newer("account file", acc, Character())
Load((function() local a = Account(true); a.schema = AS + 1; return a end)(), Character())
Eq(ns.db.settings.showHints, false, "a newer account file's settings are not read")
Eq(ns.db.futureField.kept, "a pressed thistle from Hollowmere", "the diary beside a newer account file is not read")

-- A newer character file.
chr = Character(); chr.schema = CS + 1; chr.futureCharField = 7
Newer("character file", Account(true), chr)
chr = Character(); chr.schema = CS + 1
Load(Account(true), chr)
Eq(ns.db.settings.toasts, false, "a newer character file's settings are not read")
Eq(ns.db.futureField.kept, "a pressed thistle from Hollowmere", "a newer character file's diary is not read")

-- A newer shared diary: the one in use lives in the account file.
acc = Account(true); acc.settings.shareDiary = true; acc.shared = Diary(SV + 1)
Newer("shared diary", acc, Character())

-- After an unsaved session, a healthy load is saved again.
Load(Account(true), Character())
Eq(ns.dbUnsaved, nil, "the flag outlived the newer load")

--------------------------------------------------------------------------
Section("a failing migration step leaves the save untouched (G3)")

-- A step that writes into the table it is given, then fails: on the
-- original, that half-done write would be saved.
local function Failing(steps, at, what, account, character)
    local orig, calls = steps[at], 0
    steps[at] = function(t)
        calls = calls + 1
        t.halfDone = true
        if type(t.futureField) == "table" then t.futureField.kept = "half migrated" end
        error("a step that breaks (" .. what .. ")")
    end
    local accSnap, charSnap = Copy(account), Copy(character)
    local stopErrors = CatchErrors()
    _G.SocialDiaryDB, _G.SocialDiaryCharDB = account, character
    local stop = Listen()
    local ok, err = pcall(ns.InitDB)
    local said = stop()
    local errs = stopErrors()
    steps[at] = orig

    Check(ok, "a failing " .. what .. " step escaped InitDB: " .. tostring(err))
    Check(calls >= 1, "the failing " .. what .. " step never ran (the test proves nothing)")
    Eq(ns.dbUnsaved, "migration", "a failing " .. what .. " step not flagged")
    Check(#errs >= 1, "a failing " .. what .. " step's error did not reach the error handler")
    Check(_G.SocialDiaryDB == account and _G.SocialDiaryCharDB == character,
        "a failing " .. what .. " step: a saved global was replaced")
    Same(account, accSnap, "a failing " .. what .. " step: the account file changed")
    Same(character, charSnap, "a failing " .. what .. " step: the character file changed")

    -- The session runs, on fresh defaults, and nothing it does is saved.
    Check(ns.db ~= nil and type(ns.db.diary) == "table" and type(ns.db.meta) == "table",
        "a failing " .. what .. " step: no usable diary")
    Eq(ns.db.schema, SV, "a failing " .. what .. " step: the session's diary is not current")
    -- Not a first run: no welcome parcel or tour, and the language as saved.
    Eq(ns.db.settings.introSeen, true, "a failing " .. what .. " step: the session offers the first-run welcome")
    local savedLanguage = type(account.settings) == "table" and account.settings.language
    if type(savedLanguage) == "string" then
        Eq(ns.db.settings.language, savedLanguage, "a failing " .. what .. " step: the saved language was dropped")
    end
    local stopChat = Listen()
    mock.fire("PLAYER_LOGIN")
    Eq(#said + #stopChat(), 1, "a failing " .. what .. " step is not one chat line")
    ns.db.settings.toasts = true
    ns.db.settings.showHints = true
    ns.db.diary[GUEST] = { guid = GUEST, addedAt = NOW }
    Same(account, accSnap, "a failing " .. what .. " step: the session wrote to the account file")
    Same(character, charSnap, "a failing " .. what .. " step: the session wrote to the character file")
end

-- The diary's last step fails on a diary one number behind.
local oldDiary = Diary(SV - 1)
chr = Character(oldDiary)
Failing(ns._test.DiarySteps, SV, "diary", Account(true), chr)
Check(_G.SocialDiaryCharDB.data == oldDiary, "the diary that failed to migrate is not the saved one")
Eq(oldDiary.schema, SV - 1, "the diary that failed to migrate had its number moved")
Eq(oldDiary.halfDone, nil, "the failed step's write reached the saved diary")
Eq(ns.db.futureField, nil, "the session after a failed step is not fresh")

-- The account file's last step fails.
acc = Account(true); acc.schema = AS - 1
Failing(ns._test.AccountSteps, AS, "account", acc, Character())

-- The character file's last step fails.
chr = Character(); chr.schema = CS - 1
Failing(ns._test.CharacterSteps, CS, "character", Account(true), chr)

-- Nothing is reported lost while the session is not saved (and a failing
-- step's original step is back: a healthy load after it is healthy).
Load(Account(true), Character())
Eq(ns.dbUnsaved, nil, "the flag outlived the failed migration")

--------------------------------------------------------------------------
Section("a migration that passes replaces the original (G3)")

-- Each step wrapped to leave a mark, so the test does not lean on what
-- today's steps happen to do.
local function Passing(steps, at, mark)
    local orig = steps[at]
    steps[at] = function(t)
        t[mark] = true
        if orig then return orig(t) end
    end
    return function() steps[at] = orig end
end

-- The character's own diary.
local restore = Passing(ns._test.DiarySteps, SV, "migratedMark")
said = Load(Account(true), Character(Diary(SV - 1)))
restore()
Eq(ns.dbUnsaved, nil, "a passing migration flagged as unsaved")
Eq(#said, 0, "a passing migration printed a chat line")
Eq(_G.SocialDiaryCharDB.data.migratedMark, true, "the migrated diary did not reach the save")
Eq(_G.SocialDiaryCharDB.data.schema, SV, "the saved diary's number did not move")
Eq(_G.SocialDiaryCharDB.data.futureField.kept, "a pressed thistle from Hollowmere", "the migrated diary lost its data")
Eq(ns.db.diary, _G.SocialDiaryCharDB.data.diary, "the session does not write into the saved diary")
ns.db.futureField.kept = "written after the migration"
Eq(_G.SocialDiaryCharDB.data.futureField.kept, "written after the migration", "a write after the migration is not saved")

-- A shared diary: replaced in its home, the account file.
restore = Passing(ns._test.DiarySteps, SV, "migratedMark")
acc = Account(true); acc.settings.shareDiary = true; acc.shared = Diary(SV - 1)
Load(acc, Character())
restore()
Eq(ns.dbUnsaved, nil, "a passing shared migration flagged as unsaved")
Eq(_G.SocialDiaryDB.shared.migratedMark, true, "the migrated shared diary did not reach the save")
Eq(_G.SocialDiaryDB.shared.schema, SV, "the saved shared diary's number did not move")
Eq(ns.db.diary, _G.SocialDiaryDB.shared.diary, "the session does not write into the saved shared diary")

-- The account file.
restore = Passing(ns._test.AccountSteps, AS, "migratedMark")
acc = Account(true); acc.schema = AS - 1
Load(acc, Character())
restore()
Eq(ns.dbUnsaved, nil, "a passing account migration flagged as unsaved")
Eq(_G.SocialDiaryDB.migratedMark, true, "the migrated account file did not reach the save")
Eq(_G.SocialDiaryDB.schema, AS, "the account file's number did not move")
ns.db.settings.showHints = true
Eq(_G.SocialDiaryDB.settings.showHints, true, "an account write after the migration is not saved")

-- The character file.
restore = Passing(ns._test.CharacterSteps, CS, "migratedMark")
chr = Character(); chr.schema = CS - 1
Load(Account(true), chr)
restore()
Eq(ns.dbUnsaved, nil, "a passing character migration flagged as unsaved")
Eq(_G.SocialDiaryCharDB.migratedMark, true, "the migrated character file did not reach the save")
Eq(_G.SocialDiaryCharDB.schema, CS, "the character file's number did not move")
ns.db.settings.toasts = true
Eq(_G.SocialDiaryCharDB.settings.toasts, true, "a character write after the migration is not saved")

-- Twice: a migrated save loads again as a healthy one, and stays as it is.
local snap = Copy(_G.SocialDiaryCharDB)
Load(_G.SocialDiaryDB, _G.SocialDiaryCharDB)
Eq(ns.dbUnsaved, nil, "a second load after a migration flagged")
Eq(_G.SocialDiaryCharDB.schema, snap.schema, "a second load moved the number again")

--------------------------------------------------------------------------
Section("no loss is reported for a session that is not saved")

-- An account file from a newer version, beside an empty character file
-- this character is known to have had: on its own a lost character file.
acc = Account(true); acc.schema = AS + 1
local accSnap = Copy(acc)
said = Load(acc, nil, true)
Eq(ns.dbUnsaved, "newer", "the newer account file not flagged")
local stop = Listen()
Eq(ns.CheckLostFiles(), nil, "a loss reported in an unsaved (newer) session")
Eq(#stop(), 0, "the check printed in an unsaved (newer) session")
Eq(ns.dbLost, nil, "dbLost set in an unsaved (newer) session")
Same(acc, accSnap, "the check wrote a loss into a newer account file")

-- The same at PLAYER_LOGIN.
acc = Account(true); acc.schema = AS + 1
accSnap = Copy(acc)
said = LoadByEvents(acc, {})
Eq(ns.dbLost, nil, "a loss reported at PLAYER_LOGIN in an unsaved session")
Eq(#said, 1, "an unsaved session with an empty character file is not one chat line")
Same(acc, accSnap, "PLAYER_LOGIN wrote a loss into a newer account file")

-- A failing account step beside an empty character file.
local orig = ns._test.AccountSteps[AS]
ns._test.AccountSteps[AS] = function() error("a step that breaks (account)") end
local stopErrors = CatchErrors()
acc = Account(true); acc.schema = AS - 1
accSnap = Copy(acc)
_G.SocialDiaryDB, _G.SocialDiaryCharDB = acc, nil
local ok = pcall(ns.InitDB)
stopErrors()
ns._test.AccountSteps[AS] = orig
Check(ok, "a failing account step escaped InitDB")
Eq(ns.dbUnsaved, "migration", "the failing account step not flagged")
Eq(ns.CheckLostFiles(), nil, "a loss reported in an unsaved (migration) session")
Eq(ns.dbLost, nil, "dbLost set in an unsaved (migration) session")
Same(acc, accSnap, "the check wrote a loss into an account file that failed to migrate")
