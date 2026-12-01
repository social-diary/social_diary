-- Close calls' capture (JRN-25): a fight judged once combat is over, and
-- kept on the logged-in character's route (Kind.lua's Added) while it is
-- kept (Journey.Kept).
--
-- The player's health is secret always (probes, 11 Oct), so a fight is
-- judged by the damage it did, less the healing that came in: the
-- client's damage meter, read once combat is over, when its numbers are
-- plain, against the maximum health. Healing received is no meter type;
-- it is each healer's spells by the unit healed, as PrephDamageMeter's
-- "Targets healed" reads them. What was fought comes off the target while
-- it lasts: every creature the user targets that can attack them, counted
-- by kind.
--
-- Every fight judged is told as SD_FIGHT_SURVIVED (Core/Events.lua's
-- header), close or not, before a close call is kept: the witnesses keep
-- who pulled the user through it (Features/Witnesses/Capture.lua).
-- A duel's fight (SD_DUEL_FINISHED) is neither: a lost duel leaves the
-- user at 1 hp by the rules (probe, 15 Oct: it was kept as a close call).
--
-- Moved out of Capture/Combat.lua (15 Oct), which kept the hunts
-- (Features/Hunts/Capture.lua since). The two shared nothing but small client reads (the user's level, a unit's
-- name, written again here) and the route's gate, which is
-- Journey.Kept here (Combat's Live, the same test). The judge shares no
-- event with the hunts; its own (PLAYER_REGEN_DISABLED,
-- PLAYER_TARGET_CHANGED, PLAYER_REGEN_ENABLED) it now hears from the
-- features' block, before Capture/, rather than after Capture/Journey.lua.
-- Checked handler by handler, nothing it does is read by one it now runs
-- before: the route's FightStart and FightEnd (Capture/Journey.lua) mark
-- the open stop's fight, which the judge never reads, and it writes
-- nothing they read (the creature names, j.names, and the meter's
-- reading, j.meter); on the target, Capture/Nearby.lua and
-- Capture/Sightings.lua take players only, the judge creatures only
-- (ns.NpcID); at combat's end the judge's timer is still queued after
-- Deaths' (Features/Deaths/Capture.lua, before it in the TOC) and before
-- the witnesses' (after Capture/), as it was.

local addonName, ns = ...

local CloseCalls = ns.CloseCalls
local Journey = ns.Journey

local RANKS = { elite = true, rare = true, rareelite = true, worldboss = true }

-- Seconds: how long after combat the damage meter is read, and read again
-- while it does not read yet (`tries` times in all).
local WAIT = { meter = 1, tries = 5 }

local function Level()
    local level = ns.Plain(UnitLevel("player"))
    return type(level) == "number" and level or nil
end

local function Name(unit)
    local name = ns.Plain((UnitName(unit)))
    return type(name) == "string" and name ~= "" and name or nil
end

-- The fight under way: { started, seen = { [guid] = true }, foes, kinds =
-- { [npcID] = { n, name, rank } }, low, blind }.
local fight

--------------------------------------------------------------------------
-- The game's low-health warning, a check on the meter (1 Dec 2026)
--------------------------------------------------------------------------
--
-- The client's own red flash (LowHealthFrame, Blizzard_FrameXML's
-- LowHealthFrame.lua) shows in combat once health is at 35% or under
-- (lowHealthPercentStart), and hides above it. Health is secret; whether
-- the frame shows is not. So a fight it never showed in never went below
-- 35%: the meter's sum, which takes the fight to have begun at full
-- health, cannot say it left the user under 10% (a close call) or 20% (a
-- witness's rescue). Proven in the client on a test character (probe, 1
-- Dec): the flash came at every dip under a third and at no other time.
--
-- Only ever read: its OnShow hooked (after Blizzard's own), and IsShown
-- asked at the start of a fight and on each change of the user's health.
-- The check stands down (`blind`) wherever the flash could stay hidden at
-- low health: no such frame, the "flash at low health" setting off
-- (doNotFlashLowHealthWarning), or a fullscreen panel open in the fight
-- (the flash then follows the panel, not the health). Then the meter
-- alone decides, as it did before.
local NEVER_BELOW = 0.35

local function Warning()
    local f = _G.LowHealthFrame
    if type(f) == "table" and type(f.IsShown) == "function" then return f end
    return nil
end

local function Flashing()
    local f = Warning()
    return f ~= nil and ns.Plain(f:IsShown()) == true
end

-- Whether the flash can be trusted to show at low health right now.
local function Blind()
    if not Warning() then return true end
    local get = C_CVar and C_CVar.GetCVarBool or (GetCVarBool)
    if get and ns.Plain(get("doNotFlashLowHealthWarning")) == true then return true end
    if GetUIPanel and GetUIPanel("fullscreen") ~= nil then return true end
    return false
end

-- Looks at the fight under way: the flash showing, or the check blinded.
local function Watch()
    if not fight then return end
    if Flashing() then fight.low = true end
    if Blind() then fight.blind = true end
end

local hooked
local function Hook()
    local f = Warning()
    if hooked or not f or type(f.HookScript) ~= "function" then return end
    hooked = true
    f:HookScript("OnShow", Watch)
end

local health = CreateFrame("Frame")
health:SetScript("OnEvent", function()
    if fight then Watch() end
end)
if health.RegisterUnitEvent then health:RegisterUnitEvent("UNIT_HEALTH", "player") end

-- The meter's damage, held to what the flash allows: a fight it never
-- showed in left the user above NEVER_BELOW of their health.
local function Bounded(f, taken, max)
    if f.low or f.blind then return taken end
    local most = math.floor(max * (1 - NEVER_BELOW))
    if taken > most then
        ns.Debug("close call: the meter says %d of %d, but the low-health flash never showed: held to %d",
            taken, max, most)
        return most
    end
    return taken
end
CloseCalls._Bounded = Bounded

local function Foe(unit)
    if not fight or not ns.Plain(UnitExists(unit)) or not ns.Plain(UnitCanAttack("player", unit)) then return end
    local guid = ns.Plain(UnitGUID(unit))
    local npcID = ns.NpcID(guid)
    if not npcID or fight.seen[guid] then return end
    fight.seen[guid] = true
    fight.foes = fight.foes + 1
    local kind = fight.kinds[npcID]
    if not kind then
        kind = { n = 0 }
        fight.kinds[npcID] = kind
    end
    kind.n = kind.n + 1
    kind.name = kind.name or Name(unit)
    -- Kept a while, to put right a recap that gives it a surname.
    if kind.name then ns.CreatureNames.Note(npcID, kind.name) end
    -- Its level as it showed: -1 is the skull, a level not told.
    local level = ns.Plain(UnitLevel(unit))
    if type(level) == "number" and level ~= 0 then kind.level = level end
    local rank = UnitClassification and ns.Plain(UnitClassification(unit))
    if RANKS[rank] then kind.rank = rank end
end

-- The kind fought most: the most targeted, ties to the lower id.
local function Main(kinds)
    local best, npcID
    for id, kind in pairs(kinds) do
        if not best or kind.n > best.n or (kind.n == best.n and id < npcID) then best, npcID = kind, id end
    end
    return npcID, best
end

local function Table(value)
    value = ns.Plain(value)
    return type(value) == "table" and value or nil
end

-- The damage meter's latest session of meter type `kind` ("DamageTaken",
-- "HealingDone"), and its id; nil while it does not read.
local function Session(kind)
    local meter, types = C_DamageMeter, Enum and Enum.DamageMeterType
    local which = types and types[kind]
    if not (meter and which) then return nil end
    local id, ok, session
    if meter.GetAvailableCombatSessions and meter.GetCombatSessionFromID then
        local okL, sessions = pcall(meter.GetAvailableCombatSessions)
        for _, entry in ipairs(okL and Table(sessions) or {}) do
            local sid = ns.Plain(Table(entry) and entry.sessionID)
            if type(sid) == "number" and (not id or sid > id) then id = sid end
        end
        if id then ok, session = pcall(meter.GetCombatSessionFromID, id, which) end
    end
    if not id and meter.GetCombatSessionFromType and Enum.DamageMeterSessionType then
        id = "current"
        ok, session = pcall(meter.GetCombatSessionFromType, Enum.DamageMeterSessionType.Current, which)
    end
    session = ok and Table(session)
    local sources = session and Table(session.combatSources)
    if not sources then return nil end
    return sources, id, which
end

-- The damage the user took in the latest session, and its id; nil while
-- it does not read. No row for the user is none taken.
local function Taken()
    local sources, id = Session("DamageTaken")
    if not sources then return nil end
    for _, src in ipairs(sources) do
        src = Table(src)
        if src and ns.Plain(src.isLocalPlayer) == true then
            local amount = ns.Plain(src.totalAmount)
            if type(amount) ~= "number" then return nil end
            return amount, id
        end
    end
    return 0, id
end

-- Whether the meter's unit name is the user's: by the first name, the
-- realm and any surname aside (the meter's own spelling is untested).
local function Mine(name)
    name = ns.Plain(name)
    local me = ns.Plain((UnitName("player")))
    if type(name) ~= "string" or type(me) ~= "string" then return false end
    local first = me:match("^[^%s%-]+")
    return first ~= nil and name:match("^[^%s%-]+") == first
end

-- A spell row's targets: combatSpellDetails is one or a list of them
-- (as PrephDamageMeter reads it). With one, the row is all theirs, and its
-- total is the sounder number.
local function Targets(spell)
    local d = Table(spell.combatSpellDetails)
    if not d then return {} end
    if d.unitName ~= nil or d.amount ~= nil then d = { d } end
    return d
end

local function Amount(spell, d, alone)
    local first, second = ns.Plain(d.amount), ns.Plain(spell.totalAmount)
    if alone then first, second = second, first end
    if type(first) == "number" and first ~= 0 then return first end
    return type(second) == "number" and second or first
end

-- Whether the user is in a party or raid.
local function Grouped()
    return IsInGroup ~= nil and ns.Plain(IsInGroup()) == true
end

-- The healing the user received in the latest session, from every healer
-- the meter lists (the user, their group): each healer's spells, broken
-- down by the unit healed. Nil while any of it does not read.
--
-- The user's own heal can come with no one named: a single target, its
-- unitName "" and amount 0, the spell's total the only number (Healing
-- Touch, probe 17 Nov, issue #25). Out of a group, the only one it can
-- have healed is the user, so it counts; in one it may have been anyone's,
-- and is left.
local function Received()
    local meter = C_DamageMeter
    local sources, id, which = Session("HealingDone")
    if not (sources and meter.GetCombatSessionSourceFromID) then return nil end
    local total = 0
    local alone = not Grouped()
    for _, src in ipairs(sources) do
        src = Table(src)
        if not src then return nil end
        local own = alone and ns.Plain(src.isLocalPlayer) == true
        local guid, creature = ns.Plain(src.sourceGUID), ns.Plain(src.sourceCreatureID)
        local ok, data
        if id == "current" then
            ok, data = pcall(meter.GetCombatSessionSourceFromType, Enum.DamageMeterSessionType.Current, which,
                guid, creature)
        else
            ok, data = pcall(meter.GetCombatSessionSourceFromID, id, which, guid, creature)
        end
        local spells = ok and Table(data) and Table(data.combatSpells)
        if not spells then return nil end
        for _, spell in ipairs(spells) do
            spell = Table(spell)
            if not spell then return nil end
            local targets = Targets(spell)
            for _, d in ipairs(targets) do
                d = Table(d)
                if not d then return nil end
                if ns.IsSecret(d.unitName) then return nil end
                local named = d.unitName ~= nil and d.unitName ~= ""
                if Mine(d.unitName) or (own and not named) then
                    local amount = Amount(spell, d, #targets == 1)
                    if type(amount) ~= "number" then return nil end
                    total = total + amount
                end
            end
        end
    end
    return total, id
end

-- What the meter added since it was last read: a session that carries on
-- across fights counts from where it was (j.meter, saved, so a /reload
-- does not count it again); a new one, or one that started over, whole.
local function Since(j, kind, amount, id)
    j.meter = j.meter or {}
    local last = j.meter[kind]
    j.meter[kind] = { id = id, amount = amount }
    if last and last.id == id and amount >= last.amount then return amount - last.amount end
    return amount
end

local function Judge(f, now, tries)
    tries = (tries or 0) + 1
    local j = Journey.Kept()
    if not j or ns.Plain(UnitIsDeadOrGhost("player")) == true then return end
    local max = ns.Plain(UnitHealthMax("player"))
    local taken, id = Taken()
    local healed, hid = Received()
    if type(max) ~= "number" or not taken or not healed then
        ns.Debug("close call: the damage meter does not read yet%s", tries < WAIT.tries and ", trying again" or ", given up")
        if tries < WAIT.tries then ns.After(WAIT.meter, function() Judge(f, now, tries) end) end
        return
    end
    -- The healing that kept the user up, theirs and their group's, is
    -- taken off: what is left is how far the fight brought them down.
    taken = Since(j, "taken", taken, id)
    healed = Since(j, "received", healed, hid)
    -- A duel ends at 1 hp by the rules, alive: no close call, and no fight
    -- survived. The meter is still read first, so the next fight in the
    -- same session counts only its own damage.
    if f.duel then
        ns.Debug("close call: a duel's fight, left")
        return
    end
    ns.Debug("close call: %d damage taken, %d healing received", taken, healed)
    taken = math.max(0, taken - healed)
    -- Checked against the game's low-health flash (above).
    taken = Bounded(f, taken, max)
    local npcID, kind = Main(f.kinds)
    -- Told to whoever keeps who pulled them through it (SD_FIGHT_SURVIVED,
    -- Core/Events.lua's header), before the close call is kept.
    ns.Fire("SD_FIGHT_SURVIVED", f.started, now, taken, max,
        npcID and { npcID = npcID, name = kind.name, rank = kind.rank } or nil)
    ns.Debug("close call: fight over, took %d of %d health, %d foe(s), most %s", taken, max, f.foes,
        tostring(kind and kind.name))
    local call = CloseCalls.Added({ t = now, level = Level(), taken = taken, max = max,
        seconds = math.max(0, now - f.started), npcID = npcID, name = kind and kind.name,
        rank = kind and kind.rank, foeLevel = kind and kind.level, foes = f.foes })
    -- Its creature's display, looked up as a killer's is (Deaths'
    -- capture), for its card's picture.
    if call and call.npcID and ns.Deaths then ns.Deaths.LookUp(call) end
end

-- No fight is judged in a battleground (ns.InBattleground): a match is
-- nothing but close calls, and none has a spot on the route.
ns.On("PLAYER_REGEN_DISABLED", function()
    if not Journey.Kept() or ns.InBattleground() then return end
    fight = { started = ns.Now(), seen = {}, foes = 0, kinds = {} }
    Hook()
    Watch()
    Foe("target")
end)

ns.On("PLAYER_TARGET_CHANGED", function()
    Foe("target")
end)

-- A duel's fight (SD_DUEL_FINISHED, Core/Events.lua's header): one still
-- open when the result comes (a knockout's comes before combat ends), or
-- one that ends while a duel is on (a flight's can come long after). A
-- duel with mobs joining in goes with it.
ns.On("SD_DUEL_FINISHED", function()
    if fight then fight.duel = true end
end)

ns.On("PLAYER_REGEN_ENABLED", function()
    -- The flash hides as combat ends: a last look before it does.
    Watch()
    local f = fight
    fight = nil
    if f and ns.Duelling() then f.duel = true end
    if f and Journey.Kept() then
        local now = ns.Now()
        -- The meter takes the last blows in a moment after.
        ns.After(WAIT.meter, function() Judge(f, now) end)
    end
end)
