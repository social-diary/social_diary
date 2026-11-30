-- Battleground matches (.claude/battleground-plan.md): in and out, who was
-- there, your deaths, the end and the final board. Core/Matches.lua keeps
-- the record; this file only says what the client said.
--
-- What the client gives, and how far it can be trusted (research note,
-- 9 Nov 2026, .claude/battleground-research.md; one probe match):
--
--   in and out    IsInInstance "pvp" and GetInstanceInfo's instance id, on
--                 entering the world, a zone change, and the match's own
--                 PVP_MATCH_ACTIVE / PVP_MATCH_STATE_CHANGED. Not secret.
--   who, playing  the scoreboard's name, faction, race and class token are
--                 never secret (Blizzard's docs); teammates' GUIDs read
--                 (probe); enemies by name only, from nameplates, target and
--                 mouseover (their GUID and class are secret, probe).
--   the end       PVP_MATCH_COMPLETE (winner, duration), and
--                 C_PvP.GetActiveMatchWinner as a second source.
--   the board     C_PvP.GetScoreInfo, read after the end: secret "in an
--                 active and incomplete PvP match" only. It takes a few
--                 seconds to fill: asked for at once, read after FIRST
--                 seconds, then every RETRY until a row's GUID reads, at
--                 most TRIES times (wow-pvp-history's sweep). Unproven on
--                 this client: a board that never reads closes the match
--                 as "noboard", with the names gathered during play.
--   deaths        PLAYER_DEAD. Who killed you: the death recap, if it names
--                 a player plainly (unproven inside a match).
--   not used      PARTY_KILL (both GUIDs secret in a match, probe), the
--                 combat log (closed), match chat (secret).
--
-- After Capture/Instances.lua in the TOC; independent of it (Instances
-- takes party and raid only). The rest of the diary stays off in a match
-- (ns.InBattleground): this file is the only one that writes there.
-- Everything uncertain says so under /sd debug, so the next match in the
-- client settles it.

local addonName, ns = ...

local Matches = ns.Matches

-- (10 Nov, in the client, one Warsong: the PvP restriction lifts the
-- moment the match is Complete, the GUIDs read 0.5 s after
-- PVP_MATCH_COMPLETE, and the board is empty again ~17 s later, at
-- PVP_MATCH_INACTIVE. So the first read comes after 1 s, not 3, in case the
-- player leaves at once.)
local FIRST, RETRY, TRIES = 1, 2, 12
local GATHER_EVERY = 5      -- seconds between two reads of the board's names
local ASK_EVERY = 15        -- RequestBattlefieldScoreData while it runs

local P = ns.Plain

-- Horde 0, Alliance 1: the scoreboard's and the winner's numbering.
local function FactionIndex(name)
    name = P(name)
    if name == "Horde" then return 0 end
    if name == "Alliance" then return 1 end
    if name == 0 or name == 1 then return name end
    return nil
end

local function Call(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b = pcall(fn, ...)
    if not ok then return nil end
    return P(a), P(b)
end

-- In a battleground now: { map, mapName }, or nil. Arenas are not matches
-- here (non-goal).
local function Here()
    if not IsInInstance then return nil end
    local inside, kind = IsInInstance()
    if P(inside) ~= true or P(kind) ~= "pvp" then return nil end
    local name, _, _, _, _, _, _, id = GetInstanceInfo()
    id = P(id)
    if type(id) ~= "number" then return nil end
    return { map = id, mapName = P(name) }
end
ns._test.MatchHere = Here

-- The match is over on the client's side (Complete or PostRound), so a
-- zone change or a /reload now does not open a new one.
local function Over()
    if not (C_PvP and C_PvP.GetActiveMatchState and Enum and Enum.PvPMatchState) then return false end
    local state = Call(C_PvP.GetActiveMatchState)
    return state ~= nil and (state == Enum.PvPMatchState.Complete or state == Enum.PvPMatchState.PostRound)
end

--------------------------------------------------------------------------
-- Who was there
--------------------------------------------------------------------------

local greeted = {}   -- [matchId] = { [guid] = true }: one toast a match

local function Greet(match, row)
    local who = Matches.Who(row)
    if not who or who == ns.ownGUID then return end
    greeted[match.id] = greeted[match.id] or {}
    if greeted[match.id][who] then return end
    greeted[match.id][who] = true
    ns.Fire("SD_REUNION", who, "match")
end

local function Seen(match, p)
    local row, new = Matches.Seen(match, p)
    if row and new then Greet(match, row) end
end

-- A row of the scoreboard, plain parts only. `full` reads the numbers and
-- stats too (after the end).
local function ScoreRow(i, full)
    if not (C_PvP and C_PvP.GetScoreInfo) then return nil end
    local ok, row = pcall(C_PvP.GetScoreInfo, i)
    if not ok or type(row) ~= "table" or ns.IsSecret(row) then return nil end
    local function F(key)
        local okF, v = pcall(function() return row[key] end)
        return okF and P(v) or nil
    end
    local p = {
        name = Matches.Name(F("name")),
        guid = ns.SafeGUID(F("guid")),
        side = FactionIndex(F("faction")),
        class = F("classToken"),
        race = F("raceName"),
    }
    if not p.name and not p.guid then return nil end
    if full then
        p.kb, p.hk, p.deaths = F("killingBlows"), F("honorableKills"), F("deaths")
        p.damage, p.healing = F("damageDone"), F("healingDone")
        local stats = F("stats")
        if type(stats) == "table" then
            p.stats = {}
            for _, s in ipairs(stats) do
                local okS, id, v = pcall(function() return s.pvpStatID, s.pvpStatValue end)
                id, v = okS and P(id), okS and P(v)
                if type(id) == "number" and type(v) == "number" then p.stats[id] = v end
            end
            if not next(p.stats) then p.stats = nil end
        end
        for _, k in ipairs({ "kb", "hk", "deaths", "damage", "healing" }) do
            if type(p[k]) ~= "number" then p[k] = nil end
        end
    end
    return p
end

local function Rows()
    local n = Call(GetNumBattlefieldScores)
    if type(n) ~= "number" then return 0 end
    return n
end

local gatheredAt = 0
local function Gather(force)
    local match = Matches.Current()
    if not match then return end
    local now = GetTime and GetTime() or 0
    if not force and now - gatheredAt < GATHER_EVERY then return end
    gatheredAt = now
    match.seenAt = ns.Now()
    for i = 1, Rows() do
        local p = ScoreRow(i, false)
        if p then Seen(match, p) end
    end
    -- Teammates, GUIDs and all (probe: they read during play).
    local members = Call(GetNumGroupMembers) or 0
    for i = 1, members do
        local unit = "raid" .. i
        local guid = ns.SafeGUID(UnitGUID(unit))
        local first, surname = ns.NameFromUnit(unit)
        if guid or first then
            local _, class = UnitClass(unit)
            Seen(match, { guid = guid, name = ns.JoinName(first, surname),
                side = match.faction, class = P(class) })
        end
    end
end
ns._test.MatchGather = Gather

-- Another player met in the match: a nameplate, the target, the mouseover.
-- Enemies come by name (GUID and class are secret, probe 9 Nov).
local function Unit(unit)
    local match = Matches.Current()
    if not match or not unit or not UnitExists(unit) then return end
    if P(UnitIsPlayer(unit)) ~= true then return end
    local first, surname = ns.NameFromUnit(unit)
    if not first then return end
    local guid = ns.SafeGUID(UnitGUID(unit))
    if guid == ns.ownGUID then return end
    local _, class = UnitClass(unit)
    Seen(match, { guid = guid, name = ns.JoinName(first, surname),
        side = FactionIndex((UnitFactionGroup(unit))), class = P(class) })
end

--------------------------------------------------------------------------
-- The story: flag lines, your fights, who fell to whom
--------------------------------------------------------------------------
--
-- What the probe showed (rounds 2-4, 10 Nov 2026, Warsong; the dossier's
-- Probe section):
--   flag lines    CHAT_MSG_BG_SYSTEM_* are plain in a match and name the
--                 carrier: "The Horde flag was picked up by First Surname!",
--                 "... dropped by ...", "The Alliance Flag was returned to
--                 its base by ...", "First Surname captured the Horde flag!",
--                 "The flags are now placed at their bases." English only:
--                 the server sends them as text (another client language
--                 simply records no flags, and the page keeps the board).
--   your fights   the damage meter (C_DamageMeter) is open in a match: each
--                 of your fights is a numbered session with its length; per
--                 source a name and class (plain on both sides), enemies
--                 marked by factionGroup / sourceDisplayType 2. Sessions say
--                 nothing of when they were, so a fight is stamped with the
--                 PLAYER_REGEN_ENABLED that ended it.
--   deaths        the meter's deaths (type 9) per session: name, the second
--                 into the session, a deathRecapID; ours all, theirs some.
--                 A recap names the killer only while it is among the newest
--                 ~28, so the fights are walked after each of yours, not
--                 once at the end.
--   near          (unproven, probe round 4) while a flag is out, whether its
--                 carrier is near you: their nameplate, your target or
--                 mouseover, and for ours UnitInRange on their raid unit.
--                 Counted in seconds, kept on the pick-up's line.

local WALK_AFTER = 1.5   -- seconds after your fight ends: its session is listed
local DMG, DEATHS = 0, 9 -- Enum.DamageMeterType's DamageDone and Deaths
local SIDE_ENEMY = 2     -- sourceDisplayType of an enemy source

local function OwnName()
    return Matches.Name(ns.NameFromUnit("player"))
end

local function Sessions()
    if not (C_DamageMeter and C_DamageMeter.GetAvailableCombatSessions) then return {} end
    local ok, list = pcall(C_DamageMeter.GetAvailableCombatSessions)
    if not ok or type(list) ~= "table" or ns.IsSecret(list) then return {} end
    local out = {}
    for _, s in ipairs(list) do
        local okS, id, dur = pcall(function() return s.sessionID, s.durationSeconds end)
        id, dur = okS and P(id), okS and P(dur)
        if type(id) == "number" then out[#out + 1] = { id = id, dur = type(dur) == "number" and dur or 0 } end
    end
    table.sort(out, function(a, b) return a.id < b.id end)
    return out
end

local function Highest()
    local list = Sessions()
    return list[#list] and list[#list].id or 0
end

-- The sources of one session and type, plain parts only.
local function Sources(id, kind)
    local ok, session = pcall(C_DamageMeter.GetCombatSessionFromID, id, kind)
    if not ok or type(session) ~= "table" or ns.IsSecret(session) then return {} end
    local okL, list = pcall(function() return session.combatSources end)
    if not okL or type(list) ~= "table" then return {} end
    local out = {}
    for _, src in ipairs(list) do
        local okS, r = pcall(function()
            return { name = P(src.name), class = P(src.classFilename), me = P(src.isLocalPlayer),
                enemy = P(src.factionGroup) ~= nil or P(src.sourceDisplayType) == SIDE_ENEMY,
                at = P(src.deathTimeSeconds), recap = P(src.deathRecapID) }
        end)
        if okS and r then out[#out + 1] = r end
    end
    return out
end

-- Who dealt a death, by its recap: the overkill event's source name.
local function RecapKiller(recapID)
    if type(recapID) ~= "number" or recapID <= 0 or not (C_DeathRecap and C_DeathRecap.GetRecapEvents) then return nil end
    local ok, events = pcall(C_DeathRecap.GetRecapEvents, recapID)
    if not ok or type(events) ~= "table" or ns.IsSecret(events) then return nil end
    local killer
    for _, e in ipairs(events) do
        -- (your own GUID is kept here: on an enemy's death it is your
        -- killing blow, Matches.Blows; your own death goes through Killer,
        -- which skips it, and Blows leaves your death out)
        local okE, overkill, name = pcall(function() return e.overkill, e.sourceName end)
        if okE and type(P(overkill)) == "number" and P(overkill) > 0 then killer = Matches.Name(P(name)) end
    end
    return killer
end

local fightEnds = {}   -- epoch seconds your fights ended, not yet walked

-- Writes every session since the last walk as a fight.
local function Walk(match)
    if not (C_DamageMeter and C_DamageMeter.GetCombatSessionFromID) then return end
    match.meter = match.meter or { from = Highest(), seen = nil }
    local meter = match.meter
    meter.seen = meter.seen or meter.from
    local own = OwnName()
    meter.fightOf = meter.fightOf or {}
    meter.dead = meter.dead or {}
    local function DeathKey(src, at) return src.recap and ("r" .. src.recap) or ((src.name or "?") .. "@" .. at) end
    for _, s in ipairs(Sessions()) do
        local index = meter.fightOf[s.id]
        if index and s.id == meter.seen then
            -- The session walked last may have run on (Arathi's are the
            -- raid's, over several of your fights): its deaths since.
            local f = match.fights and match.fights[index]
            local t = f and tonumber(f:match("^(%d+)")) or 0
            for _, src in ipairs(Sources(s.id, DEATHS)) do
                local at = t + (type(src.at) == "number" and src.at or 0)
                local key = DeathKey(src, at)
                if not meter.dead[key] then
                    meter.dead[key] = true
                    local name = Matches.Name(src.name)
                    local who = src.me and "0" or Matches.Ref(match, name, own)
                    local nameless = not who and src.enemy
                    if nameless then who = "" end
                    if who then
                        local killer = RecapKiller(src.recap)
                        Matches.AddDeath(match, index, { who = who, at = at,
                            killer = killer and Matches.Ref(match, killer, own) or nil })
                        if nameless then
                            local n = 0
                            for _ in (match.fights[index]:match(";([^;]*)$") .. ","):gmatch("[^,]*,") do n = n + 1 end
                            meter.unnamed = meter.unnamed or {}
                            meter.unnamed[#meter.unnamed + 1] = { fight = index, death = n, session = s.id,
                                recap = type(src.recap) == "number" and src.recap or nil }
                        end
                    end
                end
            end
        elseif s.id > meter.seen then
            meter.seen = s.id
            local ended = table.remove(fightEnds, 1) or ns.Now()
            local f = { t = Matches.Rel(match, ended - s.dur), dur = s.dur, us = {}, them = {}, deaths = {} }
            for _, src in ipairs(Sources(s.id, DMG)) do
                local name = Matches.Name(src.name)
                if src.class and (name or src.me) then
                    local ref = src.me and "0" or Matches.Ref(match, name, own)
                    if ref then
                        local side = src.enemy and f.them or f.us
                        side[#side + 1] = ref
                    end
                    if name and not src.me then
                        Seen(match, { name = name, class = src.class,
                            side = src.enemy and (match.faction and 1 - match.faction) or match.faction })
                    end
                end
            end
            local nameless = {}
            for _, src in ipairs(Sources(s.id, DEATHS)) do
                local name = Matches.Name(src.name)
                local who = src.me and "0" or Matches.Ref(match, name, own)
                -- An enemy's name is secret in play (Arathi probe, 13 Nov);
                -- the recap still names its killer, and you may be it. Kept
                -- nameless, named after the end (Rename).
                if not who and src.enemy then
                    who = ""
                    nameless[#f.deaths + 1] = src.recap
                end
                meter.dead[DeathKey(src, f.t + (type(src.at) == "number" and src.at or 0))] = true
                if who then
                    local killer = RecapKiller(src.recap)
                    f.deaths[#f.deaths + 1] = { who = who,
                        at = f.t + (type(src.at) == "number" and src.at or 0),
                        killer = killer and Matches.Ref(match, killer, own) or nil }
                end
            end
            local index = Matches.Fight(match, f)
            if index then
                meter.fightOf[s.id] = index
                for death, recap in pairs(nameless) do
                    meter.unnamed = meter.unnamed or {}
                    meter.unnamed[#meter.unnamed + 1] = { fight = index, death = death, session = s.id,
                        recap = type(recap) == "number" and recap or nil }
                end
            end
        end
    end
    wipe(fightEnds)
end
ns._test.MatchWalk = Walk

-- Names the enemies who died nameless, once the match is over: the PvP
-- restriction lifts at its end, and the meter keeps every fight since login
-- (probe round 3, 10 Nov: outside the match it all reads plain). A death is
-- found again by its recap id, else by its place in the session's list.
local function Rename(match)
    local meter = match.meter
    local unnamed = (meter and meter.unnamed) or match.unnamed
    if not (unnamed and next(unnamed)) then return end
    if not (C_DamageMeter and C_DamageMeter.GetCombatSessionFromID) then return end
    local own, left, named, bySession = OwnName(), {}, 0, {}
    for _, u in ipairs(unnamed) do
        local list = bySession[u.session]
        if not list then
            list = Sources(u.session, DEATHS)
            bySession[u.session] = list
        end
        local name
        for _, src in ipairs(list) do
            if src.enemy and u.recap and src.recap == u.recap then name = Matches.Name(src.name) break end
        end
        local ref = name and Matches.Ref(match, name, own)
        if ref and Matches.NameDeath(match, u.fight, u.death, ref) then
            named = named + 1
        else
            left[#left + 1] = u
        end
    end
    if meter then meter.unnamed = left else match.unnamed = left[1] and left or nil end
    ns.Debug("Named %d enemy deaths after the end; %d still nameless.", named, #left)
end

-- Out of the instance: the matches closed with enemies still nameless get
-- their one try now (the names are secret inside it to the end, plain
-- outside; the meter keeps its sessions through a /reload, not a logout,
-- and a recap id must match, so nothing is named wrongly after one).
local function RenameClosed()
    for _, m in ipairs(Matches.All(ns.ownGUID)) do
        if m.unnamed and m.state ~= "open" then
            pcall(Rename, m)
            m.unnamed = nil
        end
    end
end
ns._test.MatchRename = Rename

local function InCombat()
    return P(UnitAffectingCombat and UnitAffectingCombat("player")) == true
end

local combatFrom   -- epoch seconds your combat began, in a match

ns.On("PLAYER_REGEN_DISABLED", function()
    if Matches.Current() then combatFrom = ns.Now() end
end)

ns.On("PLAYER_REGEN_ENABLED", function()
    local match = Matches.Current()
    if not match then return end
    if combatFrom and match.state == "open" then Matches.Combat(match, combatFrom, ns.Now()) end
    combatFrom = nil
    fightEnds[#fightEnds + 1] = ns.Now()
    ns.After(WALK_AFTER, function()
        -- In a fight again already: its session is still running, so the
        -- next end walks both.
        if match.state == "open" and not InCombat() then Walk(match) end
    end)
end)

-- Open carries: [flag] = { line, name, ref, unit, near }.
local carries = {}

local function RaidUnit(name)
    for i = 1, (Call(GetNumGroupMembers) or 0) do
        local unit = "raid" .. i
        if Matches.Name(ns.NameFromUnit(unit)) == name then return unit end
    end
end

local function CarryEnd(match, flag)
    local c = carries[flag]
    if not c then return end
    carries[flag] = nil
    if c.line and c.near then Matches.Near(match, c.line, c.near) end
end

local FLAG = { Horde = 0, Alliance = 1 }

-- One flag line, as the client printed it.
local function FlagLine(msg)
    local match = Matches.Current()
    msg = P(msg)
    if not match or type(msg) ~= "string" then return end
    if msg:find("^Let the battle for ") then Matches.Began(match) return end
    local own = OwnName()
    local word, who = msg:match("^The (%a+) [Ff]lag was picked up by (.+)!$")
    if word and FLAG[word] then
        local flag = FLAG[word]
        CarryEnd(match, flag)
        local name = Matches.Name(who)
        local ref = Matches.Ref(match, name, own)
        carries[flag] = { line = Matches.Flag(match, nil, "p", flag, ref), name = name, near = 0,
            me = ref == "0", unit = name and RaidUnit(name) }
        return
    end
    word, who = msg:match("^The (%a+) [Ff]lag was dropped by (.+)!$")
    if word and FLAG[word] then
        CarryEnd(match, FLAG[word])
        Matches.Flag(match, nil, "d", FLAG[word], Matches.Ref(match, Matches.Name(who), own))
        return
    end
    word = msg:match("^The (%a+) [Ff]lag was returned to its base")
    if word and FLAG[word] then
        who = msg:match(" by (.+)!$")
        CarryEnd(match, FLAG[word])
        Matches.Flag(match, nil, "r", FLAG[word], who and Matches.Ref(match, Matches.Name(who), own) or nil)
        return
    end
    who, word = msg:match("^(.+) captured the (%a+) [Ff]lag!$")
    if word and FLAG[word] then
        CarryEnd(match, FLAG[word])
        Matches.Flag(match, nil, "c", FLAG[word], Matches.Ref(match, Matches.Name(who), own))
        return
    end
    if msg:find("placed at their bases", 1, true) then
        for flag in pairs(carries) do CarryEnd(match, flag) end
        Matches.Flag(match, nil, "x")
    end
end
ns._test.MatchFlagLine = FlagLine

-- Is the carrier near you this second?
local function Is(unit, name)
    if not UnitExists(unit) then return false end
    return Matches.Name(ns.NameFromUnit(unit)) == name
end

local function Near(c)
    if Is("target", c.name) or Is("mouseover", c.name) then return true end
    if c.unit and UnitInRange then
        local ok, inRange = pcall(UnitInRange, c.unit)
        if ok and P(inRange) == true then return true end
    end
    if C_NamePlate and C_NamePlate.GetNamePlates then
        local ok, plates = pcall(C_NamePlate.GetNamePlates)
        if ok and type(plates) == "table" then
            for _, plate in ipairs(plates) do
                local unit = plate.namePlateUnitToken
                if unit and Is(unit, c.name) then return true end
            end
        end
    end
    return false
end

ns.Every(1, function()
    if not next(carries) then return end
    if not Matches.Current() then wipe(carries) return end
    for _, c in pairs(carries) do
        if not c.me and c.name and Near(c) then c.near = c.near + 1 end
    end
end)

--------------------------------------------------------------------------
-- Arathi Basin: where you stood, the bases, their lines
--------------------------------------------------------------------------
--
-- What the probe showed (13 Nov 2026, two Arathi matches; the dossier's
-- Probe section):
--   bases    area POIs on the battleground's map (uiMap 1461): a base's
--            POI id changes with its state (Matches.BASES), plain, any
--            language. Their `name` is the client's own for the base.
--   where    GetSubZoneText reads in a match and is the base's name where
--            you stand at one (ZONE_CHANGED fires for every change; the
--            roads read "", about a quarter of a match). Matched to the
--            POIs' names, so no word list is needed. Your map position and
--            UnitPosition stay closed.
--   lines    CHAT_MSG_BG_SYSTEM_*: "First Surname claims the stables!  If
--            left unchallenged, ...", "... has assaulted the farm!", "...
--            has defended the southern farm!" (a defence may name the base
--            otherwise), "The Horde has taken the farm!". English only:
--            another client language records no acts, and the page keeps
--            what the POIs say.

local AB_UIMAP = 1461
local abFor, baseOfName, baseState = nil, {}, {}

local function InArathi(match)
    return match ~= nil and match.map == Matches.ARATHI and match.state == "open"
end

-- The base a POI id shows, and its state (0 neutral .. 4 Horde assaulting).
local function BaseOfPOI(id)
    for b, base in ipairs(Matches.BASES) do
        local o = id - base.poi
        if o >= -1 and o <= 3 then return b, o + 1 end
    end
end

-- Per match: what was written last (a /reload carries on from the record).
local function Begin(match)
    if abFor == match.id then return end
    abFor, baseOfName, baseState = match.id, {}, {}
    for _, e in ipairs(Matches.BaseStates(match)) do baseState[e.b] = e.state end
end

local function ReadBases(match, now)
    if not (C_AreaPoiInfo and C_AreaPoiInfo.GetAreaPOIForMap) then return end
    local ok, ids = pcall(C_AreaPoiInfo.GetAreaPOIForMap, AB_UIMAP)
    if not ok or type(ids) ~= "table" or ns.IsSecret(ids) then return end
    for _, id in ipairs(ids) do
        id = P(id)
        local b, state
        if type(id) == "number" then b, state = BaseOfPOI(id) end
        if b then
            if baseState[b] ~= state then
                baseState[b] = state
                Matches.Base(match, now, b, state)
            end
            if C_AreaPoiInfo.GetAreaPOIInfo then
                local okI, info = pcall(C_AreaPoiInfo.GetAreaPOIInfo, AB_UIMAP, id)
                local name = okI and type(info) == "table" and not ns.IsSecret(info) and P(info.name)
                if type(name) == "string" and name ~= "" then baseOfName[name] = b end
            end
        end
    end
end

-- Your own hall (Matches.HALLS; Jan, 30 Nov 2026: rezzing at the Den and
-- riding to the Farm was all road). No word list: the hall is learned as
-- the client names it, the subzone you stand in
--   - before the gates: the record open, t0 unread and the match state
--     Waiting or StartUp (C_PvP.GetActiveMatchState; a record opened late
--     by a /reload or a late join keeps t0 unread too, so the state has to
--     say so). Every start is in your hall.
--   - else back to life: PLAYER_UNGHOST, or PLAYER_ALIVE reading alive (the
--     spirit healer's rez in a battleground: which of the two fires here,
--     the client must confirm), standing in a subzone that is no base, once
--     all five bases' names are known (a graveyard by a base must not pass
--     for the hall).
-- Never an empty subzone, a base's name, the battleground's own name or a
-- secret (Call hands back nil). The enemy's hall is never guessed: there
-- is no reading of it. Kept as `match.hall`, so a /reload carries on.
local HALL_LONGEST = 64

local function Bases()
    local n = 0
    for _ in pairs(baseOfName) do n = n + 1 end
    return n
end

local function HallName(match, sub)
    if type(sub) ~= "string" or sub == "" or #sub > HALL_LONGEST then return nil end
    if baseOfName[sub] or sub == match.mapName then return nil end
    return sub
end

local function BeforeGates(match)
    if match.t0 ~= nil then return false end
    local state = Call(C_PvP and C_PvP.GetActiveMatchState)
    local S = Enum and Enum.PvPMatchState
    return S ~= nil and state ~= nil and (state == S.Waiting or state == S.StartUp)
end

local function LearnHall(match, sub, how)
    if match.hall or not Matches.HallCode(match.faction) then return false end
    local name = HallName(match, sub)
    if not name then return false end
    match.hall = name
    ns.Debug("Arathi: your hall learned %s.", how)
    return true
end

local function ReadWhere(match, now, sub)
    if sub == nil then sub = Call(GetSubZoneText) end
    local b = 0
    if type(sub) == "string" then
        if baseOfName[sub] then
            b = baseOfName[sub]
        elseif match.hall and sub == match.hall then
            b = Matches.HallCode(match.faction) or 0
        end
    end
    Matches.Where(match, now, b)
end

local function Arathi()
    local match = Matches.Current()
    if not InArathi(match) then return end
    Begin(match)
    local now = ns.Now()
    ReadBases(match, now)
    local sub = Call(GetSubZoneText)
    if not match.hall and BeforeGates(match) then LearnHall(match, sub, "before the gates") end
    ReadWhere(match, now, sub)
end
ns._test.MatchArathi = Arathi

-- Back to life (the fallback): learned, then where is read again at once.
local function Revived()
    local match = Matches.Current()
    if not InArathi(match) or match.hall then return end
    local dead = P(UnitIsDeadOrGhost("player"))
    if dead ~= false then return end
    Begin(match)
    local now = ns.Now()
    ReadBases(match, now)
    if Bases() < #Matches.BASES then return end
    local sub = Call(GetSubZoneText)
    if LearnHall(match, sub, "back to life") then ReadWhere(match, now, sub) end
end
ns._test.MatchRevived = Revived
ns.On("PLAYER_UNGHOST", Revived)
ns.On("PLAYER_ALIVE", Revived)

for _, event in ipairs({ "ZONE_CHANGED", "ZONE_CHANGED_INDOORS", "ZONE_CHANGED_NEW_AREA", "AREA_POIS_UPDATED" }) do
    ns.On(event, Arathi)
end
-- A base turns without an event now and then: looked at every 2 s too.
ns.Every(2, Arathi)

local BASE_WORD = { stables = 1, blacksmith = 2, ["lumber mill"] = 3, ["gold mine"] = 4, mine = 4, farm = 5 }
local SIDE = { Horde = 0, Alliance = 1 }

-- A base's word in a line: "the farm", or a defence's "the southern farm".
local function BaseOfWord(w)
    w = w and w:lower()
    if not w then return nil end
    if BASE_WORD[w] then return BASE_WORD[w] end
    for word, b in pairs(BASE_WORD) do
        if #w > #word and w:sub(-#word - 1) == " " .. word then return b end
    end
end

local function ArathiLine(match, msg)
    if msg:find("has begun!$") then Matches.Began(match) return end
    local verb, who, word
    who, word = msg:match("^(.+) claims the (.-)!")
    if who then verb = "c" end
    if not verb then who, word = msg:match("^(.+) has assaulted the (.-)!$") if who then verb = "a" end end
    if not verb then who, word = msg:match("^(.+) has defended the (.-)!$") if who then verb = "d" end end
    if verb then
        local b = BaseOfWord(word)
        if b then Matches.Act(match, nil, b, verb, Matches.Ref(match, Matches.Name(who), OwnName())) end
        return
    end
    local side
    side, word = msg:match("^The (%a+) has taken the (.-)!$")
    local b = side and SIDE[side] and BaseOfWord(word)
    if b then Matches.Act(match, nil, b, "t", SIDE[side]) end
end

for _, event in ipairs({ "CHAT_MSG_BG_SYSTEM_ALLIANCE", "CHAT_MSG_BG_SYSTEM_HORDE", "CHAT_MSG_BG_SYSTEM_NEUTRAL" }) do
    ns.On(event, function(_, msg)
        FlagLine(msg)
        local match = Matches.Current()
        msg = P(msg)
        if InArathi(match) and type(msg) == "string" then ArathiLine(match, msg) end
    end)
end
ns._test.MatchArathiLine = function(msg)
    local match = Matches.Current()
    if InArathi(match) then ArathiLine(match, msg) end
end

--------------------------------------------------------------------------
-- In and out
--------------------------------------------------------------------------

local finishedHere = false   -- this match ended while we are still inside

local function Open(info)
    local level = P(UnitLevel("player"))
    local match, new = Matches.Enter({ map = info.map, mapName = info.mapName,
        faction = FactionIndex((UnitFactionGroup("player"))),
        level = type(level) == "number" and level or nil }, ns.Now())
    if new then
        ns.Debug("Match opened: %s (%s).", tostring(info.mapName), tostring(info.map))
        -- The meter's sessions so far are the world's; the match's start after.
        if C_DamageMeter then match.meter = { from = Highest() } end
    end
    if RequestBattlefieldScoreData then pcall(RequestBattlefieldScoreData) end
    Gather(true)
    return match
end

local Finish

local function Check()
    if not ns.ownGUID then return end
    Matches.Expire(ns.Now())
    local info = Here()
    if info then
        if finishedHere or Over() then return end
        Open(info)
        return
    end
    finishedHere = false
    local open = Matches.Current()
    if open then
        if open.completeAt then
            Finish(open, true)
        else
            ns.Debug("Match left before its end.")
            Matches.Close(open, "left")
            ns.Fire("SD_MATCH_CLOSED", open)
        end
    end
    if not (IsInInstance and P(IsInInstance()) == true) then RenameClosed() end
end
ns._test.MatchCheck = Check

--------------------------------------------------------------------------
-- The end and the board
--------------------------------------------------------------------------

local sweeping

-- Reads the whole board if its GUIDs read: true when it was written.
local function ReadBoard(match)
    local rows, readable = {}, 0
    for i = 1, Rows() do
        local p = ScoreRow(i, true)
        if p then
            rows[#rows + 1] = p
            if p.guid then readable = readable + 1 end
        end
    end
    if readable == 0 then return false end
    Matches.Board(match, rows)
    return true
end

--------------------------------------------------------------------------
-- The board's people as sightings
--------------------------------------------------------------------------
--
-- Jan, 30 Nov 2026: everyone on a battleground's board, both sides, is
-- sighted, so they are on Recently nearby and the same enemies met match
-- after match add up there (days seen). The board reads plain once the
-- match is over (above), GUIDs and names included, so this is the one
-- moment the enemies can be kept: their GUIDs are secret during play, and
-- Capture/Sightings.lua drops them then.
--
-- One row a player (Sightings.RecordAt), timed at the match's end and
-- placed as every row inside an instance is: the battleground's name as the
-- zone, no map id, no coordinates, no subzone. No level (the board has
-- none). `hostile` when on the other side. src "board".
--
-- The record comes from the board: the name, the class token, the faction
-- from the side. Race and sex from GetPlayerInfoByGUID where the client
-- still has them (the board's raceName is the client's display name, not
-- the token a record keeps). A board read at a later login (the backfill)
-- leaves a record already there alone: Observe would date it back.
--
-- Once a match (`match.boardSeen`, saved): at the close, or for a match
-- closed before this existed, once at login while its end is inside the
-- sightings buffer and its board is whole (not rolled up). A match closed
-- with sightings off is marked and never written; one from before this
-- existed waits until sightings are on.

local SIDE_FACTION = { [0] = "Horde", [1] = "Alliance" }

local function BoardSightings(match, past)
    if not match or match.boardSeen then return 0 end
    if not ns.db.settings.detectSightings then
        if not past then match.boardSeen = true end
        return 0
    end
    if not (match.board and match.state == "complete") or match.rolled or match.me ~= ns.ownGUID then return 0 end
    match.boardSeen = true

    local at, zone = match.endedAt, P(match.mapName)
    if type(at) ~= "number" or type(zone) ~= "string" or zone == "" then return 0 end
    local where = { zone = zone }
    local own = ns.OwnCharacters() or {}

    local written = 0
    for _, p in ipairs(Matches.Players(match)) do
        local guid = ns.SafeGUID(p.guid)
        local first, surname = ns.NormalizeName(p.name)
        if guid and first and guid ~= match.me and guid ~= ns.ownGUID and not own[guid] then
            local record = ns.Characters.Get(guid)
            if not (past and record) then
                local info = ns.InfoFromGUID(guid) or {}
                record = ns.Characters.Observe(guid, {
                    first = first, surname = surname,
                    class = p.class or info.class,
                    race = info.race, sex = info.sex,
                    faction = SIDE_FACTION[p.side],
                    time = past and at or nil,
                })
            end
            if record and not record.isSelf then
                local hostile
                if p.side ~= nil and match.faction ~= nil then hostile = p.side ~= match.faction end
                local result = ns.Sightings.RecordAt(guid, { hostile = hostile, source = "board" }, where, at)
                -- (their last seen, as a sighting sets it: "Not seen nearby
                -- yet" on a board-only stranger's page, 30 Nov 2026)
                if result then ns.Characters.SeenFromSightings(guid) end
                if result == "new" then
                    written = written + 1
                    -- Auto-Add's "seen" trigger, woken as Capture/Sightings.lua wakes it.
                    ns.AutoAdd.Sighted(guid)
                end
            end
        end
    end
    return written
end
ns._test.MatchBoardSightings = BoardSightings

-- The backfill: one match a step, so a full buffer of them does not land
-- in the login's frame. Oldest first, so the records it makes are dated
-- in order.
local BACKFILL_STEP = 0.2

local function Backfill()
    if not ns.ownGUID or not ns.db.settings.detectSightings then return end
    local cutoff = ns.Cutoff()
    local due = {}
    for _, m in ipairs(Matches.All(ns.ownGUID)) do
        if not m.boardSeen and m.board and m.state == "complete" and not m.rolled
            and type(m.endedAt) == "number" and m.endedAt >= cutoff then
            due[#due + 1] = m
        end
    end
    if #due == 0 then return end
    local i, total = 0, 0
    local function Step()
        i = i + 1
        local m = due[i]
        if not m then
            ns.Debug("Board sightings backfilled: %d match(es), %d new row(s).", #due, total)
            return
        end
        local ok, n = pcall(BoardSightings, m, true)
        if ok then total = total + n else ns.Debug("A match's board sightings failed: %s", tostring(n)) end
        ns.After(BACKFILL_STEP, Step)
    end
    Step()
end
ns._test.MatchBoardBackfill = Backfill

-- Ends the match: with its board if it read (or one last try when `last`).
function Finish(match, last)
    sweeping = nil
    finishedHere = Here() ~= nil
    local okR = pcall(Rename, match)
    if not okR then ns.Debug("The meter's enemy deaths could not be named.") end
    local read = match.board or ReadBoard(match)
    Matches.Close(match, read and "complete" or "noboard")
    ns.Debug("Match closed: %s.", read and "board read" or "the board never read")
    -- Before SD_MATCH_CLOSED, so whatever follows it reads them.
    local okS, n = pcall(BoardSightings, match, false)
    if okS then
        if n > 0 then ns.Debug("Board sightings: %d new row(s).", n) end
    else
        match.boardSeen = true
        ns.Debug("The board's sightings failed: %s", tostring(n))
    end
    Matches.Rollup(ns.Now())
    ns.Fire("SD_MATCH_CLOSED", match)
end

local function Sweep(match, try)
    if sweeping ~= match.id or match.state ~= "open" then return end
    if ReadBoard(match) then
        ns.Debug("Board read %d s after the end.", FIRST + (try - 1) * RETRY)
        Finish(match)
        return
    end
    if try >= TRIES then
        Finish(match)
        return
    end
    if RequestBattlefieldScoreData then pcall(RequestBattlefieldScoreData) end
    ns.After(RETRY, function() Sweep(match, try + 1) end)
end

local function Complete(winner, duration)
    local match = Matches.Current()
    if not match then
        local info = Here()
        if not info then return end
        match = Open(info)
    end
    Gather(true)
    winner = P(winner)
    if winner ~= 0 and winner ~= 1 then
        winner = Call(C_PvP and C_PvP.GetActiveMatchWinner)
    end
    duration = P(duration)
    if type(duration) ~= "number" then duration = Call(C_PvP and C_PvP.GetActiveMatchDuration) end
    Matches.Complete(match, winner, duration, ns.Now())
    -- The last fight may still be running: it is the match's all the same.
    local okW = pcall(Walk, match)
    if not okW then ns.Debug("The meter could not be read at the end.") end
    pcall(Rename, match)
    ns.Debug("Match complete: winner %s, %s s.", tostring(winner), tostring(duration))
    if RequestBattlefieldScoreData then pcall(RequestBattlefieldScoreData) end
    sweeping = match.id
    ns.After(FIRST, function() Sweep(match, 1) end)
end
ns._test.MatchComplete = Complete

--------------------------------------------------------------------------
-- Deaths
--------------------------------------------------------------------------

-- Who dealt the killing blow, if the recap names a player plainly. The
-- recap's id is in the "You died" chat line, which is secret in a match;
-- asked without one, as the newest. Unproven: says so under /sd debug.
-- Also who was in on it: every player the recap names (its last few
-- seconds of damage), for "4 against you" and a nemesis who was there for
-- more of your deaths than they dealt (Arathi probe, 13 Nov: 5 names in one).
local function Killer()
    if not (C_DeathRecap and C_DeathRecap.GetRecapEvents) then return nil end
    local ok, events = pcall(C_DeathRecap.GetRecapEvents)
    if not ok or type(events) ~= "table" or ns.IsSecret(events) then return nil end
    local killer, names, seen = nil, {}, {}
    for _, e in ipairs(events) do
        local okE, overkill, name, guid = pcall(function() return e.overkill, e.sourceName, e.sourceGUID end)
        if okE then
            overkill, name, guid = P(overkill), P(name), P(guid)
            -- (your own damage is in the recap too, a self-inflicted tick
            -- dealing the overkill: you are never your own killer)
            if ns.SafeGUID(guid) and guid ~= ns.ownGUID then
                local n = Matches.Name(name)
                if n and not seen[n] then seen[n] = true names[#names + 1] = n end
                if type(overkill) == "number" and overkill > 0 then killer = n end
            end
        end
    end
    return killer, names
end

-- Honour: "You have been awarded 2 Honor.", plain in a match (probe, 13
-- Nov), nearly one per honourable kill you were credited for. Only the
-- number is read, so the line's language does not matter.
ns.On("CHAT_MSG_COMBAT_HONOR_GAIN", function(_, msg)
    local match = Matches.Current()
    msg = P(msg)
    if not match or match.state ~= "open" or type(msg) ~= "string" then return end
    Matches.Honour(match, ns.Now(), tonumber(msg:match("(%d+)")))
end)

ns.On("PLAYER_DEAD", function()
    local match = Matches.Current()
    if not match or not ns.FreshDeath() then return end
    local now = ns.Now()
    ns.After(1, function()
        local killer, names = Killer()
        ns.Debug("Died in the match; the recap named %s.", killer and "a player" or "no one")
        local own, against = OwnName(), {}
        for _, n in ipairs(names or {}) do
            local ref = Matches.Ref(match, n, own)
            if ref and ref ~= "0" then against[#against + 1] = ref end
        end
        Matches.Death(match, now, killer, against)
    end)
end)

--------------------------------------------------------------------------
-- Wiring
--------------------------------------------------------------------------

ns.On("PLAYER_ENTERING_WORLD", function() ns.After(1, Check) end)
ns.On("ZONE_CHANGED_NEW_AREA", function() Check() end)
ns.On("PVP_MATCH_ACTIVE", function() Check() end)
ns.On("PVP_MATCH_STATE_CHANGED", function()
    Check()
    -- The gates open: the moment the state turns Engaged (a record opened
    -- later, by a /reload or a late join, keeps t0 unread; the story then
    -- counts back from the match's own duration).
    local match = Matches.Current()
    local state = Call(C_PvP and C_PvP.GetActiveMatchState)
    if match and Enum and Enum.PvPMatchState and state == Enum.PvPMatchState.Engaged then
        Matches.Began(match)
    end
end)
ns.On("PVP_MATCH_COMPLETE", function(_, winner, duration) Complete(winner, duration) end)
ns.On("UPDATE_BATTLEFIELD_SCORE", function() Gather(false) end)
ns.On("GROUP_ROSTER_UPDATE", function() Gather(false) end)
ns.On("NAME_PLATE_UNIT_ADDED", function(_, unit) Unit(unit) end)
ns.On("PLAYER_TARGET_CHANGED", function() Unit("target") end)
ns.On("UPDATE_MOUSEOVER_UNIT", function() Unit("mouseover") end)

ns.Every(ASK_EVERY, function()
    if not Matches.Current() then return end
    if RequestBattlefieldScoreData then pcall(RequestBattlefieldScoreData) end
    Gather(false)
end)
ns.Every(60, function() Matches.Expire() end)
-- After Core/Events.lua's login steps (the prune, the roll-ups, the
-- strangers packed), a few seconds on: the board sightings of matches
-- closed before they were kept (BoardSightings' header).
ns.On("PLAYER_LOGIN", function() ns.After(5, Backfill) end)
