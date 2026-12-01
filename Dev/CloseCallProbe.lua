-- A probe for issue #25 (close calls kept at 1% health that never
-- happened): everything the close-call judge (Features/CloseCalls/
-- Capture.lua) reads for a fight, next to what it decided, so a fight the
-- player watched can be held against the sum the judge did.
--
-- Off until /sd ccprobe on (saved per character). While on, each fight:
--   start   the maximum health, the shapeshift form, the meter's readings
--           and the judge's last saved reading (j.meter)
--   during  every change of maximum health and of form
--   end     j.meter as the judge found it, the meter's sessions, the
--           damage taken by the user spell by spell, the healing every
--           source did spell by spell and to whom, and the judge's verdict
--           (SD_FIGHT_SURVIVED), or that it never gave one
-- A line per fight goes to chat; the whole of it to
-- SocialDiaryCharDB.ccprobe, read off the save after a /reload. It holds
-- real names: it stays in the local save, is never committed or copied
-- into tests. /sd ccprobe clear empties it. Dev only: the TOC's Dev/ block.

local addonName, ns = ...

local MAX_FIGHTS = 200

-- Fractions of a second where the client has them (the tests' mock does not).
local function Clock() return GetTime and GetTime() or ns.Now() end
local DEPTH = 6

local function Store()
    if type(SocialDiaryCharDB) ~= "table" then return nil end
    local p = SocialDiaryCharDB.ccprobe
    if type(p) ~= "table" then
        p = { on = false, fights = {} }
        SocialDiaryCharDB.ccprobe = p
    end
    p.fights = p.fights or {}
    return p
end

-- Read without making the store, so a character who never turned it on
-- has no ccprobe in their save.
local function On()
    local p = type(SocialDiaryCharDB) == "table" and SocialDiaryCharDB.ccprobe
    return type(p) == "table" and p.on == true
end

local function Dump(value, depth)
    if ns.IsSecret(value) then return "<secret>" end
    local kind = type(value)
    if kind == "table" then
        depth = depth or 0
        if depth >= DEPTH then return "<table>" end
        local out = {}
        for k, v in pairs(value) do
            local key = ns.IsSecret(k) and "<secret key>" or (type(k) == "number" and k or tostring(k))
            out[key] = Dump(v, depth + 1)
        end
        return out
    end
    if kind == "function" or kind == "userdata" or kind == "thread" then return "<" .. kind .. ">" end
    return value
end

local function Call(fn, ...)
    if type(fn) ~= "function" then return "<missing>" end
    local results = { pcall(fn, ...) }
    if not results[1] then return { error = tostring(results[2]) } end
    table.remove(results, 1)
    return #results == 1 and results[1] or results
end

local function Max()
    return Dump(ns.Plain(UnitHealthMax("player"), "<secret>"))
end

local function Form()
    local id = GetShapeshiftFormID and ns.Plain(GetShapeshiftFormID())
    local index = GetShapeshiftForm and ns.Plain(GetShapeshiftForm())
    return (id and tostring(id) or "none") .. "/" .. tostring(index)
end

local function MeterState()
    local j = ns.Journey.Kept()
    return j and Dump(j.meter) or "<route not kept>"
end

--------------------------------------------------------------------------
-- The meter, read whole
--------------------------------------------------------------------------

-- The latest session's id, as the judge picks it (the highest listed).
local function LatestID(sessions)
    local id
    for _, entry in ipairs(type(sessions) == "table" and sessions or {}) do
        local sid = type(entry) == "table" and ns.Plain(entry.sessionID)
        if type(sid) == "number" and (not id or sid > id) then id = sid end
    end
    return id
end

-- One meter type of one session: its sources, and each source's spells.
local function Read(meter, id, which)
    local session
    if id then
        session = Call(meter.GetCombatSessionFromID, id, which)
    else
        session = Call(meter.GetCombatSessionFromType, Enum.DamageMeterSessionType.Current, which)
    end
    local out = { session = Dump(session), sources = {} }
    local sources = type(session) == "table" and not ns.IsSecret(session) and session.combatSources
    for i, src in ipairs(type(sources) == "table" and sources or {}) do
        if type(src) == "table" then
            local guid, creature = src.sourceGUID, src.sourceCreatureID
            if id then
                out.sources[i] = Dump(Call(meter.GetCombatSessionSourceFromID, id, which, guid, creature))
            else
                out.sources[i] = Dump(Call(meter.GetCombatSessionSourceFromType,
                    Enum.DamageMeterSessionType.Current, which, guid, creature))
            end
        end
    end
    return out
end

local function Meter()
    local meter, types = C_DamageMeter, Enum and Enum.DamageMeterType
    if not (meter and types) then return { error = "<no meter>" } end
    local sessions = meter.GetAvailableCombatSessions and Call(meter.GetAvailableCombatSessions)
    local id = LatestID(sessions)
    return { sessions = Dump(sessions), id = id,
        taken = Read(meter, id, types.DamageTaken), healing = Read(meter, id, types.HealingDone) }
end

-- The local player's damage-taken total in a reading, for the chat line.
local function TakenTotal(m)
    local s = type(m.taken) == "table" and m.taken.session
    for _, src in ipairs(type(s) == "table" and type(s.combatSources) == "table" and s.combatSources or {}) do
        if type(src) == "table" and src.isLocalPlayer == true then return src.totalAmount end
    end
    return 0
end

--------------------------------------------------------------------------
-- The fight
--------------------------------------------------------------------------

local fight

ns.On("PLAYER_REGEN_DISABLED", function()
    if not On() then return end
    fight = { started = ns.Now(), gt = Clock(), maxStart = Max(), formStart = Form(), meterStart = MeterState(),
        changes = {}, low = {} }
    -- Kept from its start, so a /reload soon after it still saves what
    -- it held (the summary 7 s after it ends may never come).
    local p = Store()
    if p then
        if #p.fights >= MAX_FIGHTS then table.remove(p.fights, 1) end
        p.fights[#p.fights + 1] = fight
    end
end)

--------------------------------------------------------------------------
-- The game's low-health warning (the Muddy Boots comparison, 1 Dec 2026)
--------------------------------------------------------------------------
--
-- Whether the client's own red low-health flash (LowHealthFrame) can tell
-- the judge a fight went low even when the player was healed back up,
-- since health itself is secret. Asked of it:
--   * is it there on Forever, how does it show (Show/Hide or only its
--     alpha), what events drive it, and which setting turns it off;
--   * when it comes and goes against what the player saw (note your real
--     lowest health), in and out of combat, before a death, in a duel,
--     under Feign Death, in a shapeshift form.
-- Read two ways, so either kind of showing is caught: its OnShow/OnHide
-- (hooked, after Blizzard's own) and its state polled ten times a second.
-- Nothing is ever called on it but reads. Each change is a line in chat
-- and a row in the fight it fell in (fight.low), or in ccprobe.lowLoose.

local POLL = 0.1
local SEEN_ALPHA = 0.05   -- above this the flash counts as showing
local DEATH_AFTER = 3     -- a death this soon after it showed: not survived
local LOOSE_KEPT = 300
local PULSE = 1.5         -- the flash away this long is gone, not between beats

local lowState = { visible = false }
local deaths = {}         -- Clock() of the user's deaths this session
local duelUntil = 0       -- Clock() a duel is assumed over by

local function LowFrame()
    local f = _G.LowHealthFrame
    if type(f) == "table" and type(f.IsShown) == "function" then return f end
    return nil
end

local function FrameState(f)
    local shown = Call(f.IsShown, f)
    local visible = Call(f.IsVisible, f)
    local alpha = Call(f.GetAlpha, f)
    return shown == true, visible == true, type(alpha) == "number" and alpha or Dump(alpha)
end

local function Context()
    return {
        combat = ns.Plain(InCombatLockdown()) == true,
        dead = ns.Plain(UnitIsDeadOrGhost("player")) == true,
        feign = ns.Feigning("player"),
        duel = Clock() < duelUntil,
        form = Form(),
        max = Max(),
        healthSecret = ns.IsSecret(UnitHealth("player")),
        health = Dump(ns.Plain(UnitHealth("player"), "<secret>")),
        group = ns.Plain(GetNumGroupMembers and GetNumGroupMembers() or 0, 0),
        -- The warning also shows in combat behind a fullscreen panel
        -- (screenEdgeFlash), whatever the health: LowHealthFrame.lua.
        fullscreen = GetUIPanel and GetUIPanel("fullscreen") ~= nil or false,
        noFlash = C_CVar and C_CVar.GetCVar and Dump(C_CVar.GetCVar("doNotFlashLowHealthWarning")) or nil,
        -- Not the frame's own IsAtLowHealth / GetHealthPercent: called
        -- from an addon they fail on secret health (1 Dec 2026, in the
        -- client: "arithmetic on a secret number value, execution tainted").
    }
end

local function LowEvent(kind, source)
    if not On() then return end
    local f = LowFrame()
    local shown, visible, alpha
    if f then shown, visible, alpha = FrameState(f) end
    local row = { gt = Clock(), t = ns.Now(), kind = kind, source = source, shown = shown,
        visible = visible, alpha = alpha, ctx = Context() }
    local where
    if fight then
        row.at = math.floor((row.gt - fight.gt) * 10 + 0.5) / 10
        fight.low[#fight.low + 1] = row
        where = ("fight +%ss"):format(tostring(row.at))
    else
        local p = Store()
        if p then
            p.lowLoose = p.lowLoose or {}
            if #p.lowLoose >= LOOSE_KEPT then table.remove(p.lowLoose, 1) end
            p.lowLoose[#p.lowLoose + 1] = row
        end
        where = "|cffffd100out of combat|r"
    end
    local c = row.ctx
    ns.Print("ccprobe low: |cffff4040%s|r (%s) %s; alpha %s%s%s%s%s", kind, source, where, tostring(alpha),
        c.fullscreen and ", FULLSCREEN PANEL" or "",
        c.duel and ", DUEL" or "", c.feign and ", FEIGN" or "", c.dead and ", DEAD" or "")
end

-- Hooked once: Blizzard's handlers run first and untouched.
local hooked
local function Hook()
    if hooked then return end
    local f = LowFrame()
    if not f or type(f.HookScript) ~= "function" then return end
    hooked = true
    pcall(f.HookScript, f, "OnShow", function() LowEvent("shown", "OnShow") end)
    pcall(f.HookScript, f, "OnHide", function() LowEvent("hidden", "OnHide") end)
end

-- Floating combat text's own "Low Health" (1 Dec 2026): Blizzard_CombatText
-- (load on demand) sets CombatText.lowHealth = 1 when health falls to
-- CombatTextConstants.LowHealthThreshold (0.2 in the source) and clears it
-- above, only while its events are registered (enableFloatingCombatText).
-- Read, never written: is it loaded, is the field plain, when does it flip.
local fctLow = nil   -- the last reading: true, false, or nil (not loaded)

local function FctState()
    local loaded = C_AddOns and C_AddOns.IsAddOnLoaded and ns.Plain(C_AddOns.IsAddOnLoaded("Blizzard_CombatText"))
    local frame = _G.CombatText
    if type(frame) ~= "table" then return loaded, nil, "<no CombatText>" end
    local raw = rawget(frame, "lowHealth")
    if ns.IsSecret(raw) then return loaded, nil, "<secret>" end
    return loaded, raw ~= nil, raw
end

local function FctReport()
    local get = C_CVar and C_CVar.GetCVar or GetCVar
    local loaded, low, raw = FctState()
    local threshold = _G.CombatTextConstants and Dump(_G.CombatTextConstants.LowHealthThreshold)
    local cvars = {}
    for _, name in ipairs({ "enableFloatingCombatText", "floatingCombatTextLowManaHealth_v2",
        "floatingCombatTextLowManaHealth" }) do
        local ok, value = pcall(get, name)
        cvars[#cvars + 1] = name .. "=" .. (ok and tostring(Dump(value)) or "<error>")
    end
    local line = ("fct: Blizzard_CombatText loaded %s, CombatText.lowHealth %s, threshold %s; %s"):format(
        tostring(loaded), tostring(raw), tostring(threshold), table.concat(cvars, " "))
    local p = Store()
    if p then p.fct = line end
    return line
end

-- The poll: only a change of "visible to the player" is told, whatever
-- moved it (shown, or its alpha rising from nothing).
local poller = CreateFrame("Frame")
local since = 0
poller:SetScript("OnUpdate", function(_, elapsed)
    since = since + elapsed
    if since < POLL then return end
    since = 0
    if not On() then return end
    local _, low = FctState()
    if low ~= fctLow then
        local was = fctLow
        fctLow = low
        if was ~= nil or low then
            LowEvent(low and "fct20 low" or (low == false and "fct20 clear" or "fct20 unreadable"),
                "CombatText.lowHealth")
        end
    end
    local f = LowFrame()
    if not f then return end
    local _, visible, alpha = FrameState(f)
    local seen = visible and type(alpha) == "number" and alpha > SEEN_ALPHA
    -- The flash pulses: its alpha dips to nothing between beats, so it is
    -- "gone" only once it has stayed away for PULSE seconds.
    local t = Clock()
    if seen then
        lowState.last = t
        if not lowState.visible then
            lowState.visible = true
            LowEvent("visible", "poll")
        end
    elseif lowState.visible and t - (lowState.last or 0) > PULSE then
        lowState.visible = false
        LowEvent("gone", "poll")
    end
end)

ns.On("PLAYER_DEAD", function() deaths[#deaths + 1] = Clock() end)
-- The duels' capture tells when one runs (Features/Duels/Capture.lua).
ns.On("SD_DUEL_STARTED", function() duelUntil = Clock() + 600 end)
ns.On("SD_DUEL_FINISHED", function() duelUntil = Clock() + 5 end)

-- What the frame is, once: kept in ccprobe.survey and told in chat.
local LOW_EVENTS = { "UNIT_HEALTH", "UNIT_MAXHEALTH", "UNIT_HEALTH_FREQUENT", "PLAYER_ENTERING_WORLD",
    "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "PLAYER_DEAD", "PLAYER_ALIVE", "PLAYER_UNGHOST",
    "CVAR_UPDATE", "UNIT_AURA", "PLAYER_FLAGS_CHANGED" }
local LOW_CVARS = { "doNotFlashLowHealthWarning", "flashLowHealthWarning", "lowHealthWarning",
    "showLowHealthWarning", "screenEdgeFlash", "ffxDeath", "ffxGlow" }

local function Survey()
    local s = { at = ns.Now(), build = Dump({ GetBuildInfo() }) }
    local f = LowFrame()
    s.exists = f ~= nil
    if f then
        s.objectType = Call(f.GetObjectType, f)
        s.name = Call(f.GetName, f)
        local parent = Call(f.GetParent, f)
        s.parent = type(parent) == "table" and Call(parent.GetName, parent) or Dump(parent)
        s.shown, s.visible, s.alpha = FrameState(f)
        s.scripts = {}
        for _, script in ipairs({ "OnShow", "OnHide", "OnEvent", "OnUpdate" }) do
            local ok, has = pcall(f.HasScript, f, script)
            local handler = ok and has and Call(f.GetScript, f, script)
            s.scripts[script] = ok and (has and (type(handler) == "function" and "set" or "none") or "no script") or "?"
        end
        s.events = {}
        for _, event in ipairs(LOW_EVENTS) do
            local ok, on = pcall(f.IsEventRegistered, f, event)
            if ok and on then s.events[#s.events + 1] = event end
        end
        s.methods = {}
        for k, v in pairs(f) do
            if type(k) == "string" and type(v) == "function" then s.methods[#s.methods + 1] = k end
        end
        local mt = getmetatable(f)
        local index = type(mt) == "table" and type(mt.__index) == "table" and mt.__index
        for k, v in pairs(index or {}) do
            if type(k) == "string" and type(v) == "function" and k:find("Health") then
                s.methods[#s.methods + 1] = "(mt) " .. k
            end
        end
        table.sort(s.methods)
        local anims = { pcall(f.GetAnimationGroups, f) }
        s.animations = anims[1] and (#anims - 1) or "?"
    end
    s.globals = {}
    for k, v in pairs(_G) do
        if type(k) == "string" and k:find("LowHealth") then s.globals[#s.globals + 1] = k .. "=" .. type(v) end
    end
    table.sort(s.globals)
    s.cvars = {}
    local get = C_CVar and C_CVar.GetCVar or GetCVar
    for _, name in ipairs(LOW_CVARS) do
        local ok, value = pcall(get, name)
        s.cvars[name] = ok and Dump(value) or "<error>"
    end
    local p = Store()
    if p then p.survey = s end
    ns.Print("ccprobe survey: LowHealthFrame %s%s; shown %s, alpha %s; scripts %s; events %s",
        s.exists and "present" or "|cffff4040MISSING|r", s.exists and (" (" .. tostring(s.objectType) .. ")") or "",
        tostring(s.shown), tostring(s.alpha),
        s.scripts and ("OnShow " .. s.scripts.OnShow .. ", OnHide " .. s.scripts.OnHide .. ", OnEvent "
            .. s.scripts.OnEvent .. ", OnUpdate " .. s.scripts.OnUpdate) or "-",
        s.events and table.concat(s.events, " ") or "-")
    ns.Print("ccprobe survey: methods %s", s.methods and table.concat(s.methods, " ") or "-")
    ns.Print("ccprobe survey: globals %s", table.concat(s.globals, " "))
    local cv = {}
    for name, value in pairs(s.cvars) do cv[#cv + 1] = name .. "=" .. tostring(value) end
    table.sort(cv)
    ns.Print("ccprobe survey: cvars %s", table.concat(cv, " "))
    return s
end

ns.On("PLAYER_LOGIN", function()
    ns.After(3, function()
        Hook()
        if On() then
            Survey()
            ns.Print(FctReport())
        end
    end)
end)

-- /sd ccprobe hpbar (1 Dec 2026, asked for by the user): does a widget
-- given the secret health hand it back through its drawing? A status bar's
-- fill width and a font string's text and width, read a frame after the
-- secret went in, next to a control with a plain value. Expected: secret
-- (widgets that took a secret answer in secrets). Nothing is kept from it
-- but the chat lines; the widgets are invisible (alpha 0).
local testBar, testText
local function HealthBarTest()
    if not testBar then
        testBar = CreateFrame("StatusBar", nil, UIParent)
        testBar:SetSize(200, 10)
        testBar:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 0, 0)
        testBar:SetStatusBarTexture("Interface\\Buttons\\WHITE8x8")
        testBar:SetAlpha(0)
        testText = UIParent:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        testText:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 0, -20)
        testText:SetAlpha(0)
    end
    local max = ns.Plain(UnitHealthMax("player"))
    if type(max) ~= "number" or max <= 0 then
        ns.Print("hpbar: max health unreadable")
        return
    end
    local function Show(label, v)
        if ns.IsSecret(v) then return label .. " |cffff4040secret|r" end
        if type(v) == "number" then return ("%s %.1f"):format(label, v) end
        return label .. " " .. tostring(v)
    end
    local function Read(tag)
        local fill = testBar:GetStatusBarTexture()
        local w = fill and Call(fill.GetWidth, fill)
        local value = Call(testBar.GetValue, testBar)
        local text = Call(testText.GetText, testText)
        local tw = Call(testText.GetStringWidth, testText)
        local pct = type(w) == "number" and not ns.IsSecret(w) and (" = %.1f%%"):format(w / 200 * 100) or ""
        local aspects = testBar.HasSecretValues and Call(testBar.HasSecretValues, testBar)
        local line = ("hpbar %s: %s, %s%s, %s, %s; bar has secrets %s"):format(tag, Show("value", value),
            Show("fill width", w), pct, Show("text", text), Show("text width", tw), tostring(aspects))
        ns.Print(line)
        local p = Store()
        if p then
            p.hpbar = p.hpbar or {}
            p.hpbar[#p.hpbar + 1] = date("%H:%M:%S ") .. line:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
        end
    end
    -- The control: a plain half, so a readable geometry shows it works.
    testBar:SetMinMaxValues(0, max)
    testBar:SetValue(max / 2)
    testText:SetText(tostring(math.floor(max / 2)))
    ns.After(0.2, function()
        Read("control (plain half)")
        -- The real one: the secret health, straight in.
        local health = UnitHealth("player")
        local p = Store()
        local function Note(line)
            ns.Print(line)
            if p then
                p.hpbar = p.hpbar or {}
                p.hpbar[#p.hpbar + 1] = date("%H:%M:%S ") .. line
            end
        end
        Note("hpbar: UnitHealth is " .. (ns.IsSecret(health) and "secret" or "plain"))
        local okV, errV = pcall(testBar.SetValue, testBar, health)
        local okT, errT = pcall(testText.SetText, testText, health)
        if not okV then Note("hpbar: SetValue refused: " .. tostring(errV)) end
        if not okT then Note("hpbar: SetText refused: " .. tostring(errT)) end
        ns.After(0.2, function() Read("secret health") end)
    end)
end

-- A fight's low warnings, summed for the chat line: how often, when first,
-- and whether it was followed by a death (not survived).
local function LowSummary(f)
    local low = f.low or {}
    local shows, first = 0, nil
    for _, row in ipairs(low) do
        if row.kind == "shown" or row.kind == "visible" then
            shows = shows + 1
            first = first or row
        end
    end
    if shows == 0 then return "no low warning", false end
    local died = false
    for _, d in ipairs(deaths) do
        if d >= first.gt and d <= Clock() + DEATH_AFTER then died = true end
    end
    f.lowShows, f.lowDied = shows, died
    local survived = not died and not first.ctx.duel and not first.ctx.feign
    f.lowSurvived = survived
    return ("low warning %d change(s), first at +%ss%s"):format(shows, tostring(first.at),
        died and ", then DIED" or (survived and ", |cff40ff40SURVIVED|r" or " (duel/feign)")), survived
end

local function Change(what)
    if fight then fight.changes[#fight.changes + 1] = { t = ns.Now() - fight.started, what = what } end
end

ns.On("UNIT_MAXHEALTH", function(_, unit)
    if unit == "player" and fight then Change("max " .. tostring(Max())) end
end)

ns.On("UPDATE_SHAPESHIFT_FORM", function()
    if fight then Change("form " .. Form()) end
end)

local pending

ns.On("SD_FIGHT_SURVIVED", function(_, started, now, taken, max, foe)
    if not pending then return end
    pending.verdict = { taken = taken, max = max, took = max and max > 0 and math.floor(taken / max * 100 + 0.5),
        close = max and max > 0 and taken / max >= 0.9 or false, foe = Dump(foe) }
end)

local function Finish(f)
    local p = Store()
    if not p then return end
    f.meterEnd = MeterState()
    local n
    for i, kept in ipairs(p.fights) do
        if kept == f then n = i end
    end
    if not n then
        if #p.fights >= MAX_FIGHTS then table.remove(p.fights, 1) end
        p.fights[#p.fights + 1] = f
    end
    local v = f.verdict
    n = n or #p.fights
    local changes = #f.changes > 0 and (" changes: " .. #f.changes) or ""
    if v then
        ns.Print("ccprobe #%d: %ss, meter taken %s; judge: %s of %s = %s%%%s%s", n, tostring(f.seconds),
            tostring(TakenTotal(f.meter)), tostring(v.taken), tostring(v.max), tostring(v.took),
            v.close and " |cffff4040CLOSE CALL|r" or "", changes)
    else
        ns.Print("ccprobe #%d: %ss, meter taken %s; judge gave no verdict (left, duel or meter unread)%s", n,
            tostring(f.seconds), tostring(TakenTotal(f.meter)), changes)
    end
    ns.Print("ccprobe #%d: form %s -> %s, max %s -> %s. Note your real lowest health for #%d.", n,
        f.formStart, Form(), tostring(f.maxStart), tostring(Max()), n)
    local summary, survived = LowSummary(f)
    local judged = v and v.close
    local verdict = (survived and not judged) and " |cffff4040<- a close call the judge MISSED|r"
        or (judged and not survived and (f.lowShows or 0) == 0) and " |cffff4040<- judge's call without a warning|r"
        or ""
    ns.Print("ccprobe #%d: %s%s", n, summary, verdict)
end

ns.On("PLAYER_REGEN_ENABLED", function()
    local f = fight
    fight = nil
    if not f then return end
    f.seconds = ns.Now() - f.started
    f.meterAtEnd = MeterState()
    pending = f
    -- The judge reads at 1s and retries for up to 5s; the meter is read
    -- here just after its first try, the verdict waited for past its last.
    ns.After(1.2, function() f.meter = Meter() end)
    ns.After(7, function()
        if pending == f then pending = nil end
        Finish(f)
    end)
end)

--------------------------------------------------------------------------
-- /sd ccprobe
--------------------------------------------------------------------------

local function Command(rest)
    local p = Store()
    if not p then return end
    if rest == "on" or rest == "off" then
        p.on = rest == "on"
        ns.Print("ccprobe %s.", rest)
        if p.on then Hook() end
    elseif rest == "clear" then
        p.fights, p.lowLoose = {}, {}
        ns.Print("ccprobe cleared.")
    elseif rest == "low" then
        Hook()
        Survey()
        ns.Print(FctReport())
    elseif rest == "hpbar" then
        HealthBarTest()
    else
        ns.Print("ccprobe: %s, %d fights kept; /sd ccprobe on | off | low (the warning's survey) | clear, /reload to save.",
            p.on and "on" or "off", #p.fights)
    end
end

ns.Slash.Register("ccprobe", Command, "close-call probe (#25): |cffffd100/sd ccprobe [on | off | low | clear]|r",
    { dev = true })
