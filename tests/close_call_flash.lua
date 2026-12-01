-- The close-call judge checked against the game's low-health flash
-- (Features/CloseCalls/Capture.lua, 1 Dec 2026). The client's
-- LowHealthFrame shows in combat once health is at 35% or under; a fight
-- it never showed in never went that low, so the meter's net damage is
-- held to floor(max * 0.65) there: no close call (<= 10% left) and no
-- witness rescue (<= 20% left) from it. SD_FIGHT_SURVIVED carries the held
-- `taken`. The check stands down ("blind": the meter alone, as before)
-- with no such frame, with the flash turned off
-- (doNotFlashLowHealthWarning), or with a fullscreen panel open.
--
-- Written from the spec, not the code. The flash is a plain mock frame
-- installed as _G.LowHealthFrame before the first fight of this load (the
-- capture hooks it once, on the first PLAYER_REGEN_DISABLED that finds it).

local T = ...
local mock = T.mock
local Section, Check, Eq = T.Section, T.Check, T.Eq
local ns = T.Boot()

local J = ns.Journey

local STRIDER = "Creature-0-4615-1-832-2955-00004B69A3"

-- An odd maximum, so the cap's rounding shows: floor(357 * 0.65) = 232
-- (232.05); a ceil or a round-up would give 233, a cap at 35% taken 124.
local MAX = 357
local CAP = 232
mock.healthMax = MAX
mock.health = MAX

-- The client's damage meter, as tests/combat.lua builds it: a session a
-- fight, the user's damage taken in it, no heals.
local meter = { sessions = {} }
_G.Enum.DamageMeterType = { HealingDone = 2, DamageTaken = 7, Deaths = 9 }
_G.Enum.DamageMeterSessionType = { Overall = 0, Current = 1, Expired = 2 }
_G.C_DamageMeter = {
    GetAvailableCombatSessions = function()
        local list = {}
        for id in pairs(meter.sessions) do list[#list + 1] = { sessionID = id } end
        return list
    end,
    GetCombatSessionFromID = function(id, kind)
        local s = meter.sessions[id]
        if not s then return { combatSources = {} } end
        if kind == Enum.DamageMeterType.DamageTaken then
            return { combatSources = { { isLocalPlayer = false, totalAmount = 999 },
                { isLocalPlayer = true, totalAmount = s.taken } } }
        end
        return { combatSources = {} }
    end,
    GetCombatSessionSourceFromID = function()
        return { combatSpells = {} }
    end,
}

-- The fights told, in order: { taken, max } as SD_FIGHT_SURVIVED says.
local told = {}
ns.On("SD_FIGHT_SURVIVED", function(_, started, ended, taken, max)
    told[#told + 1] = { taken = taken, max = max }
end)

local function Mob()
    return { guid = STRIDER, name = { "Plainstrider" }, isPlayer = false, hostile = true }
end

-- A fight with one foe that took `taken` of MAX. `during(flash)` runs in
-- the middle of it, combat on; `atEnd(flash)` just before
-- PLAYER_REGEN_ENABLED; `atStart(flash)` before PLAYER_REGEN_DISABLED.
-- `duel` ends it as a lost duel. Returns what SD_FIGHT_SURVIVED said
-- (nil if nothing).
local nextSession = 0
local function Fight(taken, opts)
    opts = opts or {}
    local flash = _G.LowHealthFrame
    local before = #told
    if opts.atStart then opts.atStart(flash) end
    mock.inCombat = true
    mock.fire("PLAYER_REGEN_DISABLED")
    mock.SetUnit("target", Mob())
    mock.fire("PLAYER_TARGET_CHANGED")
    mock.now = mock.now + 20
    if opts.during then opts.during(flash) end
    mock.now = mock.now + 20
    nextSession = nextSession + 1
    meter.sessions[nextSession] = { taken = taken }
    if opts.duel then ns.Fire("SD_DUEL_FINISHED", T.F.STRANGER.guid, opts.duel) end
    if opts.atEnd then opts.atEnd(flash) end
    mock.inCombat = false
    mock.SetUnit("target", nil)
    mock.fire("PLAYER_REGEN_ENABLED")
    mock.RunTimers()
    -- The flash hides once combat is over; the next fight starts clean.
    if flash then flash.shown = false end
    return #told > before and told[#told] or nil
end

-- The flash as the client shows it: shown, then its OnShow scripts
-- (Blizzard's own first, then whatever was hooked after it).
local function FlashOn(flash)
    flash:Show()
    local script = flash:GetScript("OnShow")
    if script then script(flash) end
end

-- A player health change: what the capture's own frame hears.
local function Health()
    mock.fire("UNIT_HEALTH", "player")
end

mock.fire("PLAYER_ENTERING_WORLD", true, false)
mock.RunTimers()
local j = J.Mine()
Check(j, "setup: no route")

local function Calls() return #ns.CloseCalls.List(j) end
local function Drop()
    if j.closeCalls and #j.closeCalls > 0 then table.remove(j.closeCalls) end
end

local TAKEN95 = math.floor(MAX * 0.95) -- 339: 5% left
local TAKEN50 = math.floor(MAX * 0.50) -- 178: below the cap

--------------------------------------------------------------------------
Section("close call flash: no LowHealthFrame, the meter alone (as before)")

Eq(_G.LowHealthFrame, nil, "setup: the mock has no LowHealthFrame by default")
do
    local said = Fight(TAKEN95)
    Eq(Calls(), 1, "with no flash frame, 95% taken was no close call")
    Eq(said and said.taken, TAKEN95, "with no flash frame, the taken told was changed")
    Eq(said and said.max, MAX, "the max told")
    Drop()
end

-- The flash, installed now, before the first fight that can hook it. It
-- carries a script of its own, as Blizzard's does, that must still run.
local flash = CreateFrame("Frame")
local blizzardRan = 0
flash:SetScript("OnShow", function() blizzardRan = blizzardRan + 1 end)
_G.LowHealthFrame = flash

--------------------------------------------------------------------------
Section("close call flash: never shown, the meter is held to 65%")

do
    local said = Fight(TAKEN95)
    Eq(Calls(), 0, "95% taken with the flash never showing was kept as a close call")
    Eq(said and said.taken, CAP, "SD_FIGHT_SURVIVED's taken was not held to floor(max * 0.65)")
    Eq(said and said.max, MAX, "the max told, held or not")
    Drop()
end

do
    local said = Fight(TAKEN50)
    Eq(said and said.taken, TAKEN50, "50% taken (under the cap) was changed by the check")
    Eq(Calls(), 0, "50% taken was a close call")
end

do
    -- Exactly at the cap stays as it is.
    local said = Fight(CAP)
    Eq(said and said.taken, CAP, "taken at the cap was changed")
end

--------------------------------------------------------------------------
Section("close call flash: shown, the meter decides")

do
    -- OnShow mid-fight; the flash hides again before combat ends, so only
    -- the hook can have seen it.
    local said = Fight(TAKEN95, { during = function(f)
        FlashOn(f)
        f.shown = false
    end })
    Eq(blizzardRan, 1, "the flash's own OnShow script did not run (the hook replaced it)")
    Eq(Calls(), 1, "95% taken with the flash shown mid-fight was no close call")
    Eq(said and said.taken, TAKEN95, "a fight the flash showed in had its taken held")
    Drop()
end

do
    -- Shown at combat end only, no OnShow call.
    local said = Fight(TAKEN95, { atEnd = function(f) f.shown = true end })
    Eq(Calls(), 1, "the flash showing at combat end was not counted")
    Eq(said and said.taken, TAKEN95, "taken held with the flash showing at combat end")
    Drop()
end

do
    -- Shown as the fight starts (it began low), hidden after, no OnShow.
    local said = Fight(TAKEN95, { atStart = function(f) f.shown = true end,
        during = function(f) f.shown = false end })
    Eq(Calls(), 1, "the flash showing at fight start was not counted")
    Eq(said and said.taken, TAKEN95, "taken held with the flash showing at fight start")
    Drop()
end

do
    -- Seen only on a player UNIT_HEALTH: shown, the event, hidden again.
    local said = Fight(TAKEN95, { during = function(f)
        f.shown = true
        Health()
        f.shown = false
    end })
    Eq(Calls(), 1, "the flash seen on a player UNIT_HEALTH was not counted")
    Eq(said and said.taken, TAKEN95, "taken held with the flash seen on UNIT_HEALTH")
    Drop()
end

do
    -- Shown and hidden with nobody looking (no OnShow, no UNIT_HEALTH):
    -- the check cannot know, and holds the meter. This is what proves the
    -- UNIT_HEALTH case above is the event's doing.
    local said = Fight(TAKEN95, { during = function(f)
        f.shown = true
        f.shown = false
    end })
    Eq(Calls(), 0, "a flash nobody saw was counted as shown")
    Eq(said and said.taken, CAP, "taken not held with the flash unseen")
    Drop()
end

do
    -- A flash outside any fight does not carry into the next.
    flash.shown = true
    Health()
    FlashOn(flash)
    flash.shown = false
    local said = Fight(TAKEN95)
    Eq(Calls(), 0, "a flash before the fight counted for it")
    Eq(said and said.taken, CAP, "taken not held after a flash outside the fight")
    Drop()
end

do
    -- One fight's flash does not carry into the next.
    Fight(TAKEN95, { during = FlashOn })
    Eq(Calls(), 1, "setup: a close call with the flash shown")
    Drop()
    local said = Fight(TAKEN95)
    Eq(Calls(), 0, "the last fight's flash counted for this one")
    Eq(said and said.taken, CAP, "taken not held in the fight after a flashing one")
    Drop()
end

--------------------------------------------------------------------------
Section("close call flash: the flash turned off, the meter alone")

do
    _G.C_CVar = { GetCVarBool = function(name)
        if name == "doNotFlashLowHealthWarning" then return true end
        return false
    end }
    local said = Fight(TAKEN95)
    Eq(Calls(), 1, "with doNotFlashLowHealthWarning on (C_CVar), 95% was no close call")
    Eq(said and said.taken, TAKEN95, "taken held with the flash turned off (C_CVar)")
    Drop()
    _G.C_CVar = nil

    _G.GetCVarBool = function(name) return name == "doNotFlashLowHealthWarning" end
    said = Fight(TAKEN95)
    Eq(Calls(), 1, "with doNotFlashLowHealthWarning on (GetCVarBool), 95% was no close call")
    Eq(said and said.taken, TAKEN95, "taken held with the flash turned off (GetCVarBool)")
    Drop()

    -- Turned back on: the check is back.
    _G.GetCVarBool = function() return false end
    said = Fight(TAKEN95)
    Eq(Calls(), 0, "with the flash setting off (false), the check stood down")
    Eq(said and said.taken, CAP, "taken not held with doNotFlashLowHealthWarning false")
    Drop()
    _G.GetCVarBool = nil
end

--------------------------------------------------------------------------
Section("close call flash: a fullscreen panel open, the meter alone")

do
    local panel = CreateFrame("Frame")
    local open = false
    _G.GetUIPanel = function(which)
        if which == "fullscreen" and open then return panel end
        return nil
    end

    -- Opened mid-fight, seen on a player UNIT_HEALTH, closed again.
    local said = Fight(TAKEN95, { during = function()
        open = true
        Health()
        open = false
    end })
    Eq(Calls(), 1, "a fullscreen panel seen on UNIT_HEALTH did not stand the check down")
    Eq(said and said.taken, TAKEN95, "taken held with a fullscreen panel in the fight")
    Drop()

    -- Open as the fight starts, closed after.
    said = Fight(TAKEN95, { atStart = function() open = true end,
        during = function() open = false end })
    Eq(Calls(), 1, "a fullscreen panel at fight start did not stand the check down")
    Eq(said and said.taken, TAKEN95, "taken held with a fullscreen panel at fight start")
    Drop()

    -- Open at combat end only.
    said = Fight(TAKEN95, { atEnd = function() open = true end })
    open = false
    Eq(Calls(), 1, "a fullscreen panel at combat end did not stand the check down")
    Eq(said and said.taken, TAKEN95, "taken held with a fullscreen panel at combat end")
    Drop()

    -- Blind does not carry into the next fight.
    said = Fight(TAKEN95)
    Eq(Calls(), 0, "the last fight's fullscreen panel stood this one's check down")
    Eq(said and said.taken, CAP, "taken not held in the fight after a blind one")
    Drop()

    -- A panel opened and closed outside any fight does not count.
    open = true
    Health()
    open = false
    said = Fight(TAKEN95)
    Eq(Calls(), 0, "a fullscreen panel before the fight stood its check down")
    Drop()
    _G.GetUIPanel = nil
end

--------------------------------------------------------------------------
Section("close call flash: a duel is still no close call")

do
    local said = Fight(TAKEN95, { duel = "lost" })
    Eq(Calls(), 0, "a lost duel was a close call")
    Eq(said, nil, "a duel was told as a fight survived")
    said = Fight(TAKEN95, { duel = "lost", during = FlashOn })
    Eq(Calls(), 0, "a lost duel the flash showed in was a close call")
    Eq(said, nil, "a duel the flash showed in was told as a fight survived")
end

--------------------------------------------------------------------------
Section("close call flash: the frame gone again, the meter alone")

do
    _G.LowHealthFrame = nil
    local said = Fight(TAKEN95)
    Eq(Calls(), 1, "with the frame gone, 95% taken was no close call")
    Eq(said and said.taken, TAKEN95, "taken held with no flash frame")
    Drop()
end
