-- Central event dispatcher.
--
-- One frame for the whole addon. Registration is tracked per event so that
-- dropping the last handler genuinely unregisters the event rather than
-- leaving it firing into a no-op -- SIG-5 requires sighting handlers to be
-- unregistered in cities, not merely ignored.
--
-- The same On/Off also carry the addon's own messages, named SD_*, which
-- ns.Fire dispatches straight away (no frame, no client event). They let
-- Core and Capture say what happened without knowing which window cares,
-- and let one UI file follow another without a callback slot to assign:
--
--   SD_REUNION (guid, reason)  a diary entry joined the group ("group") or
--                              came into view ("nearby"). Fired by
--                              Core/Roster.lua, before Sessions sees the
--                              join, and Capture/Nearby.lua;
--                              UI/Windows/Reunion/Queue.lua toasts it
--                              (REU-1, REU-5).
--   SD_TOAST (kind, guid, data)  a feature has something to tell the
--                              player about someone, on the reunion
--                              toast's card: `kind` a name registered with
--                              ns.UI.Toast.RegisterKind (Queue.lua, its
--                              spec above it), `guid` the player it is
--                              about, a diary entry or a stranger, and
--                              `data` whatever the kind wants handed back
--                              to its spec (nil allowed). Fired by the
--                              feature's own capture; UI/Windows/Reunion/
--                              Queue.lua asks the kind whether it is due
--                              and queues it with the reunions, behind the
--                              same combat gate. None of a reunion's rules
--                              apply (its switches, its cooldown, the
--                              quiet list): only the kind's own, under the
--                              master switch every toast has. An
--                              unregistered kind, or a GUID that is not a
--                              player's, is dropped.
--   SD_MATCH_CLOSED (match)    a battleground match ended, its board read
--                              or not (Core/Matches.lua's record; state
--                              "complete", "noboard" or "left"). Fired by
--                              Capture/Matches.lua; Your Diary and the
--                              roll-up warning follow it.
--   SD_DIARY_CHANGED ()        the user edited or removed diary data: the
--                              entry form, the settings page's deletes,
--                              /sd testdata. UI/Journal/Book.lua refreshes the
--                              journal and the loose entry sheet.
--   SD_IMPORT_CHANGED (journeyId)  an import was committed (or failed and
--                              was taken out) or removed (Core/Import/
--                              Store.lua). The Import settings page
--                              refreshes its rows.
--   SD_PAPER_CHANGED ()        the paper or its grain changed (/sd art, the
--                              Paper Texture Intensity setting).
--                              Fired by UI/Style/Art.lua and UI/Style/Book.lua;
--                              the journal's book repaints.
--   SD_JOURNAL_BUILT (panel)   the journal's book was built (its first
--                              opening), with its frame. Fired by
--                              UI/Journal/Book.lua; what hangs on its
--                              chrome from a file of its own follows it
--                              (UI/Windows/Suggest/Strip.lua).
--   SD_SETTING_CHANGED (key, value)  a setting was written through
--                              ns.SetSetting (Core/DB.lua), with its name
--                              and the value now saved. Fired after the
--                              write, whether or not the value differs.
--                              What a setting shows or hides follows it
--                              (UI/Windows/Suggest/Strip.lua).
--   SD_WORLD_SETTLED ()        a few seconds after entering the world (a
--                              login, a /reload, a loading screen), when the
--                              client has loaded what the character holds
--                              (its bags, its skills). Fired by Capture/
--                              Journey.lua, from a timer of its own its
--                              PLAYER_ENTERING_WORLD handler queues. A
--                              feature's capture that holds what the
--                              character has against its last reading
--                              takes its first one here, which only sets
--                              the mark: what is had then was had out of
--                              sight. Whether the route is kept is the
--                              feature's to ask (ns.Journey.Kept).
--   SD_QUEST_ACCEPTED (questID)   a quest taken, its id a plain number.
--   SD_QUEST_TURNED_IN (questID)  a quest turned in, likewise. Both fired
--                              by Capture/Journey.lua straight after the
--                              route has counted the quest (Journey.Act),
--                              whether or not the route is kept: a
--                              feature asks that itself (ns.Journey.Kept).
--                              The turn-in comes through Capture/
--                              Together.lua's QUEST_TURNED_IN handler,
--                              after the session's count.
--   SD_LEVEL_ROSE (guid, from, level)  a character was read at a higher
--                              level than their record held (`from`, a
--                              number; `level`, the new one, already on
--                              the record). Fired by Characters.Observe
--                              (Core/Characters.lua) on a live reading
--                              only (no `info.time`: a backfilled one
--                              describes the past), never on a first
--                              reading, for anyone, the user's own
--                              characters included (record.isSelf,
--                              ns.ownGUID: the listener's to skip). Any
--                              reading counts: a unit token, a roster's
--                              UNIT_LEVEL, a nameplate.
--   SD_YOU_DIED (death)        the user died (PLAYER_DEAD). `death` is
--                              { guess, time, where }: the killer guessed
--                              at the moment (the deaths' capture's
--                              shape: { player, guid } for a player,
--                              { npcID, name, ... } for a creature, or
--                              nil), when, and ns.Where() then. Fired by
--                              the feature that watches the user's deaths,
--                              inside its PLAYER_DEAD handler, before it
--                              keeps the death on the route, in a session
--                              or not.
--   SD_DEATH_RECAP (death, killer)  the death recap named who killed the
--                              user: `death` the same table SD_YOU_DIED
--                              carried (a listener may key what it wrote
--                              by it), `killer` the recap's ({ player,
--                              guid, spell } or a creature's { npcID,
--                              name, spell, ... } or the world's
--                              { environment }, or the user's own hand
--                              { self, spell }: a Hellfire, a Sapper
--                              Charge). Fired by the same
--                              feature once combat is over, before the
--                              death it keeps takes its killer; never
--                              when no recap came.
--   SD_TRADE_COMPLETED (guid, received, given)  a trade the client said
--                              was completed, with `guid` (who it was
--                              with), `received` what came the user's way
--                              and `given` what went theirs: the trade
--                              row's context.received and context.given
--                              ({ { link, count }, ... }, or nil for none).
--                              Fired by the feature that captures trades
--                              as it stores the row, now (ns.Now() is its
--                              time).
--   SD_FIGHT_SURVIVED (started, ended, taken, max, foe)  a fight the user
--                              came out of alive, as the feature that
--                              judges close calls reads it once the damage
--                              meter does (a moment after combat ends):
--                              from `started` to `ended` (ns.Now() times),
--                              `taken` the damage taken less the healing
--                              the meter lists, `max` the user's maximum
--                              health, `foe` the creature fought most
--                              ({ npcID, name, rank }) or nil. Every
--                              fight judged, close or not (the listener
--                              says what is close enough for it), fired
--                              before the close call is kept; never for a
--                              fight the meter never read, nor while dead,
--                              nor while the route is not kept (the
--                              judge's own gate, ns.Journey.Kept), nor
--                              for a duel's fight (SD_DUEL_FINISHED).
--   SD_DUEL_STARTED (guid)     a duel the user fights was accepted: its
--                              countdown began. `guid` the opponent, nil
--                              when they could not be read. From here to
--                              SD_DUEL_FINISHED the opponent reads as an
--                              enemy in every way the client has
--                              (UnitCanAttack, UnitIsEnemy, reaction 2;
--                              probe 15 Oct), yet is none. Fired by the
--                              feature that captures duels; kept as
--                              ns.Duelling (below).
--   SD_DUEL_FINISHED (guid, outcome)  a duel the user fought came to an
--                              end: `outcome` "won", "lost", "fled" (the
--                              user ran out of bounds), "they_fled", or
--                              nil when it ended with no winner; `guid`
--                              the opponent, nil when they could not be
--                              read. Fired once for every
--                              SD_DUEL_STARTED, by the feature that
--                              captures duels as the client tells the
--                              result (its system line). A knockout's
--                              comes before combat ends; a flight's can
--                              come long after (probe 15 Oct: 18 s), so
--                              a fight is a duel's when it is still open
--                              at this message or ends while ns.Duelling
--                              says one is on. Such a fight is no close
--                              call (a lost duel ends at 1 hp, alive;
--                              Features/CloseCalls/Capture.lua), no
--                              fighting on the route (Capture/Journey.lua,
--                              Journey.FightDrop), and the opponent is not
--                              marked hostile by the sightings for it
--                              (Capture/Sightings.lua). Never for a duel
--                              called off (declined, timed out) or refused.
--
-- Dispatch is synchronous: SD_REUNION's toast has read "last met" before
-- ns.Fire returns, which is what lets Group fire it ahead of Sessions.

local addonName, ns = ...

local frame = CreateFrame("Frame", "SocialDiaryEventFrame")
local handlers = {}

-- The addon's own messages never reach RegisterEvent: the client would
-- reject a name it does not know, and they are dispatched by ns.Fire anyway.
local function IsMessage(event)
    return type(event) == "string" and event:sub(1, 3) == "SD_"
end

function ns.On(event, handler)
    local list = handlers[event]
    if not list then
        list = { live = 0 }
        handlers[event] = list
        if not IsMessage(event) then frame:RegisterEvent(event) end
    end

    -- Sightings switch on and off at every city gate, so a tombstone is
    -- reused rather than letting the list grow with each trip.
    local slot = #list + 1
    for i = 1, #list do
        if list[i] == false then
            slot = i
            break
        end
    end

    list[slot] = handler
    list.live = list.live + 1
end

-- What follows an event once every handler of it has run. Logging out,
-- the strangers are packed again (Core/Strangers.lua): last, so that
-- whoever a handler still asked after is packed with the rest. The frame
-- listens for these whoever else does (registered below, with the
-- dispatch), so Off leaves them registered.
local AFTER = {
    PLAYER_LOGOUT = function() ns.Strangers.Close() end,
}

-- Removal leaves a `false` tombstone rather than compacting, so a handler may
-- call Off on its own event from inside dispatch without disturbing the loop.
-- Tombstones are bounded by the number of registrations and the whole list is
-- dropped once the last live handler goes.
function ns.Off(event, handler)
    local list = handlers[event]
    if not list then return end

    for i = 1, #list do
        if list[i] == handler then
            list[i] = false
            list.live = list.live - 1
        end
    end

    if list.live <= 0 then
        handlers[event] = nil
        if not IsMessage(event) and not AFTER[event] then frame:UnregisterEvent(event) end
    end
end

function ns.IsRegistered(event)
    return handlers[event] ~= nil
end

-- The CHAT_MSG_* payload, whose positions are easy to get wrong and silent
-- when you do: 1 text, 2 sender, 3..10 language/channel/flags, 11 lineID,
-- 12 guid. Unpacked once here so no handler has to count underscores.
--
-- fn(text, sender, guid, lineID, event). `guid` has been through SafeGUID
-- already: nil under chat lockdown, where text, sender and guid all come
-- back secret (INT-4), and for a sender who is not a player. The rest is as
-- the client sent it, so still to be scrubbed.
function ns.ChatHandler(fn)
    return function(event, text, sender, _, _, _, _, _, _, _, _, lineID, guid)
        fn(text, sender, ns.SafeGUID(guid), lineID, event)
    end
end

-- Returns the handler, for an ns.Off later.
function ns.OnChat(event, fn)
    local handler = ns.ChatHandler(fn)
    ns.On(event, handler)
    return handler
end

-- The client's own sentences (LOC-1). A global string as a pattern: "%s
-- receives loot: %s." with its arguments' order ("%2$s" comes second).
local function Pattern(fmt)
    if type(fmt) ~= "string" or fmt == "" then return nil end
    local out, order = {}, {}
    local i = 1
    while i <= #fmt do
        local s, e, pos, conv = fmt:find("^%%(%d?)%$?([sd])", i)
        if fmt:sub(i, i + 1) == "%%" then
            out[#out + 1] = "%%"
            i = i + 2
        elseif s then
            order[#order + 1] = tonumber(pos) or (#order + 1)
            out[#out + 1] = conv == "d" and "(%d+)" or "(.+)"
            i = e + 1
        else
            local c = fmt:sub(i, i)
            out[#out + 1] = c:find("[%^%$%(%)%%%.%[%]%*%+%-%?]") and ("%" .. c) or c
            i = i + 1
        end
    end
    return "^" .. table.concat(out) .. "$", order
end

-- `text` read as the global string `fmt`: its arguments in the string's
-- order, or nil when it is not that sentence.
function ns.ReadString(fmt, text)
    local pattern, order = Pattern(fmt)
    if not pattern or type(text) ~= "string" then return nil end
    local found = { text:match(pattern) }
    if #found == 0 then return nil end
    local args = {}
    for k, at in ipairs(order) do args[at] = found[k] end
    return args
end

--------------------------------------------------------------------------
-- Timers
--------------------------------------------------------------------------

-- Once, after `seconds`. A client without C_Timer runs `fn` straight away:
-- every delay here is a grace period (a roster settling, a trade result
-- arriving), and skipping it is better than never running at all.
function ns.After(seconds, fn)
    if C_Timer and C_Timer.After then
        C_Timer.After(seconds, fn)
    else
        fn()
    end
end

-- Every `seconds`, on one shared ticker per interval: the together tick, the
-- group scan and the sighting sweep all run every 30 seconds, and three
-- tickers on the same period are three wake-ups for the work of one.
--
-- Returns a handle whose Cancel stops `fn`, or nil when the client has no
-- tickers (and `fn` never repeats). A job added later runs on the ticker's
-- existing beat, so its first run can come sooner than `seconds`.
local every = {}  -- [seconds] = { job, ... }; false where one was cancelled

-- One handler, protected: an error in it goes to the client's error
-- handler (the usual Lua error frame) and the next handler for the same
-- event still runs, so a fault in one module -- Your Diary's capture, say
-- -- cannot silence another's. Without an error handler (the tests' mock)
-- the error is raised as it always was, so nothing fails quietly there.
-- The ticker's jobs and the login's steps go through it too.
local function Call(handler, event, ...)
    local handle = geterrorhandler and geterrorhandler()
    if not handle then return handler(event, ...) end
    local ok, err = pcall(handler, event, ...)
    if not ok then handle(err) end
end

function ns.Every(seconds, fn)
    if not (C_Timer and C_Timer.NewTicker) then return nil end

    local jobs = every[seconds]
    if not jobs then
        jobs = {}
        every[seconds] = jobs
        C_Timer.NewTicker(seconds, function()
            for i = 1, #jobs do
                local job = jobs[i]
                if job then Call(job.fn) end
            end
        end)
    end

    -- A cancelled slot is reused, as ns.On reuses its tombstones: the sweep
    -- starts and stops at every city gate.
    local slot = #jobs + 1
    for i = 1, #jobs do
        if jobs[i] == false then
            slot = i
            break
        end
    end

    local job = { fn = fn }
    function job.Cancel()
        if jobs[slot] == job then jobs[slot] = false end
    end
    jobs[slot] = job
    return job
end

-- Client events and the addon's messages run through the same loop.
local function Dispatch(event, ...)
    local list = handlers[event]
    if not list then return end

    for i = 1, #list do
        local handler = list[i]
        if handler then
            Call(handler, event, ...)
        end
    end
end

for event in pairs(AFTER) do frame:RegisterEvent(event) end

frame:SetScript("OnEvent", function(_, event, ...)
    Dispatch(event, ...)
    local after = AFTER[event]
    if after then Call(after, event) end
end)

-- One of the SD_* messages above, to every handler On registered for it, in
-- registration order. A client event's name is refused: firing one by hand
-- would run its handlers on a payload the client never sent.
function ns.Fire(msg, ...)
    if not IsMessage(msg) then
        error(("ns.Fire: %s is not an SD_ message"):format(tostring(msg)), 2)
    end
    Dispatch(msg, ...)
end

--------------------------------------------------------------------------
-- A duel under way
--------------------------------------------------------------------------

-- What SD_DUEL_STARTED and SD_DUEL_FINISHED say, kept for whoever a duel's
-- fight would fool: the close-call judge, the route's fighting, the
-- sightings' hostility. Hearing the end is not enough: fleeing, the user's
-- combat ended 18 s before the "fled" line (probe, 15 Oct), so they ask
-- whether one is on as their fight ends. Registered here, in Core, ahead
-- of every listener of the same messages.
local DUEL = {
    grace = 5,          -- seconds after the end a reading may still say enemy
    most = 10 * 60,     -- no duel lasts this long: an end never heard frees
                        -- what it held
}
local duel  -- the latest: { guid, since, ended }

ns.On("SD_DUEL_STARTED", function(_, guid)
    duel = { guid = guid, since = ns.Now() }
end)

ns.On("SD_DUEL_FINISHED", function()
    if duel and not duel.ended then duel.ended = ns.Now() end
end)

-- Whether a duel is on now; with `guid`, one with them (a duel whose
-- opponent was not read counts for anyone). With `grace`, also the few
-- seconds after it ended, while the opponent may still read as an enemy.
function ns.Duelling(guid, grace)
    if not duel then return false end
    if guid and duel.guid and duel.guid ~= guid then return false end
    local now = ns.Now()
    if now - duel.since > DUEL.most then return false end
    if duel.ended then return grace == true and now - duel.ended <= DUEL.grace end
    return true
end

--------------------------------------------------------------------------
-- The user's death, told once (issue #74)
--------------------------------------------------------------------------
--
-- The client tells one death more than once: PLAYER_DEAD twice at the
-- moment, with one death recap behind both, again when the spirit is
-- released, and once more just after a resurrection (probe runs on WoW
-- Forever). Each told the deaths' capture of a new death: a
-- second fight with the same player, a second cross on the route (#74:
-- "Lost to ... twice", two cards). So a PLAYER_DEAD is a repeat when
--   - the user still reads dead or a ghost and no revive has been seen
--     since the death counted last (the double, the release), or
--   - the user reads alive within REVIVED_ECHO seconds of a revive (the
--     one after a resurrection).
-- A revive is PLAYER_ALIVE reading neither dead nor a ghost (a
-- resurrection, a soulstone; PLAYER_ALIVE also fires on a release and
-- after loading screens while still lying dead, which are none) or
-- PLAYER_UNGHOST (the corpse reached, the spirit healer). Entering combat
-- proves the user alive as well. A login or /reload while dead counts as
-- that death already told. Whatever cannot be read leaves it a new death,
-- as it always was. Registered here, in Core, ahead of every listener of
-- PLAYER_DEAD; each asks ns.FreshDeath() first.
local REVIVED_ECHO = 10

-- dead: a death was counted and no revive seen since. revived: when the
-- last revive was seen. fresh: the verdict on the PLAYER_DEAD at hand.
local own = { dead = false, revived = nil, fresh = true }

-- true or false as the client reads the user, nil when it cannot be read.
local function ReadsDead()
    local value = ns.Plain(UnitIsDeadOrGhost("player"))
    if type(value) == "boolean" then return value end
    return nil
end

local function Revived()
    own.dead, own.revived = false, ns.Now()
end

ns.On("PLAYER_DEAD", function()
    own.fresh = false
    if ns.Feigning("player") then return end
    local dead = ReadsDead()
    if dead == true and own.dead then return end
    if dead == false and own.revived and ns.Now() - own.revived <= REVIVED_ECHO then return end
    own.fresh, own.dead = true, true
end)

ns.On("PLAYER_ALIVE", function()
    if ReadsDead() == false then Revived() end
end)

ns.On("PLAYER_UNGHOST", Revived)

ns.On("PLAYER_REGEN_DISABLED", function() own.dead = false end)

ns.On("PLAYER_ENTERING_WORLD", function()
    own.dead = ReadsDead() == true
end)

-- Whether the PLAYER_DEAD being handled is a death of the user's to keep:
-- not a Feign Death (ns.Feigning, issue #33) and not one told again. Only
-- meaningful inside a PLAYER_DEAD handler.
function ns.FreshDeath()
    return own.fresh
end

ns.On("ADDON_LOADED", function(_, loaded)
    if loaded ~= addonName then return end
    ns.InitDB()
    -- Whether a language chosen before this load is the one the diary
    -- reads (Locales/Locale.lua).
    ns.Locale.Settle(ns.db.settings.language)
    -- The tour's example person, left over from a /reload, crash or logout
    -- mid-tour: gone before anything lists people (Core/Sample.lua).
    Call(ns.Sample.Remove)
end)

ns.On("PLAYER_ENTERING_WORLD", function() ns.FillBegunZone() end)
ns.On("ZONE_CHANGED_NEW_AREA", function() ns.FillBegunZone() end)

ns.On("PLAYER_LOGIN", function()
    -- Each on its own: a bad row in one must not stop the rest, login after
    -- login. The records' prune comes after the rows': a record goes once
    -- the rows that held on to it have, and Auto-Add's declined list after
    -- the records (it keeps whoever still has one).
    -- Last, the strangers still tables are packed (Core/Strangers.lua):
    -- those the roll-up unpacked and kept, or a save that never heard the
    -- logout. (A diary whose number is past this build's is a newer save:
    -- only the session's copy is packed, never written; Core/DB.lua G2.)
    -- The save guard (Core/DB.lua, .claude/features/save-guard.md) first:
    -- a session that saves nothing says so, and a file that did not come
    -- back is told before TouchOwnCharacter stamps this character as known.
    -- Then the save budget's line, if the last logout ended over it:
    -- forgetting strangers did not make the diary small enough
    -- (.claude/features/save-budget.md).
    for _, step in ipairs({ ns.ReportSaveGuard, ns.CheckLostFiles, ns.ReportTrim, ns.Strangers.Attach, ns.TouchOwnCharacter, ns.Interactions.Prune, ns.Diary.FillSeen,
        ns.Sightings.Rollup, ns.Characters.Prune, function() ns.AutoAdd.PruneDeclined() end, ns.Reunions.Prune,
        function() ns.Matches.Expire() ns.Matches.Rollup() end,
        function()
            local started = debugprofilestop and debugprofilestop()
            local packed = ns.Strangers.Pack()
            if packed > 0 then
                ns.Debug("packed %d stranger(s)%s", packed,
                    started and (" in %.0f ms"):format(debugprofilestop() - started) or "")
            end
        end }) do
        Call(step)
    end
    ns.Debug("v%s loaded. /sd opens the journal, /sd help lists commands.", ns.version)

    -- NFR-6 says no data loss on /reload. An empty database looks exactly
    -- like a first run, so with debug on, say which one it was (see
    -- ns.InitDB).
    if not ns.dbRestored then
        ns.Debug("no saved data came back this load -- a first run, or the client dropped it.")
    end
end)
