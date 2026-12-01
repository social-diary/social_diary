-- A death by one's own hand (.claude/features/self-kill.md): the death
-- recap's killing blow came from the victim themselves (Hellfire, a Goblin
-- Sapper Charge, a Demonic Rune). D1: whatever the recap says, no spell
-- list. D2: the killer is { source = "recap", self = true, spell }, with no
-- guid, player or name, and settles the death (the guess is not kept), so
-- World PvP takes its probable row and mark back as for a creature. D3:
-- every sentence says the spell and never names the victim as their own
-- killer. D4: the route's death keeps `self` and its spell, and the death
-- cross's tooltip lists it.
--
-- The wording is being written in parallel, so the sentences are checked
-- for what they must hold (the spell; the victim's name once, as the one
-- who died) rather than for their exact English.

local T = ...
local mock, F = T.mock, T.F
local Section, Check, Eq = T.Section, T.Check, T.Eq
local ns = T.Boot()
local Deaths = ns.Deaths

local SELF, STRANGER, HOSTILE = F.SELF, F.STRANGER, F.HOSTILE
local ME, BRAM, FOE = SELF.guid, STRANGER.guid, HOSTILE.guid
local KOBOLD = "Creature-0-4615-1-72-6-0000AAAA01"

-- recaps: id (or "latest", the user's own) -> events, as tests/deaths.lua.
local recaps = {}
_G.C_DeathRecap = {
    GetRecapEvents = function(id) return recaps[id or "latest"] end,
}

-- One recap event. A self-kill's source is the victim, by GUID and name, as
-- the client hands any killing blow over (probe, 8 Oct: source GUID and
-- name, the spell).
local function Hit(source, name, dest, time, spell, extra)
    local event = { sourceGUID = source, sourceName = name, destGUID = dest, timestamp = time,
        event = spell and "SPELL_DAMAGE" or "SWING_DAMAGE", spellName = spell, amount = 400, overkill = 20 }
    for key, value in pairs(extra or {}) do event[key] = value end
    return event
end

local function Mob(guid, name)
    return { guid = guid, name = { name }, isPlayer = false, hostile = true }
end

-- How often `needle` is in `text`, plainly.
local function Count(text, needle)
    local n, from = 0, 1
    while true do
        local at = tostring(text):find(needle, from, true)
        if not at then return n end
        n, from = n + 1, at + #needle
    end
end

local function Has(text, needle) return Count(text, needle) > 0 end

-- The lost fights on the route. (Not "against the user": Journey.Refight
-- only names a diary entry on a mark, so a mark moved onto the user would
-- carry no GUID and such a check could never fail; the count can.)
local function LostMarks()
    local n = 0
    for _, m in ipairs(ns.Journey.Kept().marks or {}) do
        if m.kind == "fight" and m.outcome == "lost" then n = n + 1 end
    end
    return n
end

local function OwnRows()
    return #(ns.Interactions.For(ME) or {})
end

-- The user's death, the recap read once combat is over.
local function Die(events)
    recaps.latest = events
    mock.inCombat = true
    mock.fire("PLAYER_DEAD")
    mock.inCombat = false
    mock.fire("PLAYER_REGEN_ENABLED")
end

local function NoKillerFields(k, what)
    Eq(k.guid, nil, what .. ": a self-kill kept a GUID")
    Eq(k.player, nil, what .. ": a self-kill taken for a player")
    Eq(k.name, nil, what .. ": a self-kill named its victim")
    Eq(k.npcID, nil, what .. ": a self-kill given a creature")
end

T.BlankDiary()
ns._test.SettleGroup()
mock.now = 1793000000
mock.zone = "Hillsbrad Foothills"
mock.fire("PLAYER_ENTERING_WORLD", true, false)
mock.RunTimers()
ns.db.settings.keepRoute = true
if not ns.Journey.Kept() then ns.Journey.Begin(ns.ownGUID, mock.now, 38, 1424) end
Check(ns.Journey.Kept(), "setup: the route is not kept")
-- Read each time: the list is made on the first death kept, so an early
-- read would hold an empty table that never fills.
local function Route() return Deaths.List(ns.Journey.Kept()) end
local function Latest() local r = Route() return r[#r] end

--------------------------------------------------------------------------
Section("the recap read: source == victim is a self-kill (D1, D2)")

local at = mock.now
local k = Deaths.FromRecap({ Hit(ME, "Ulverston Nye", ME, at, "Hellfire") }, ME, at)
Check(k, "the user's self-kill read as no killer")
if k then
    Eq(k.source, "recap", "the user's self-kill: source")
    Eq(k.self, true, "the user's self-kill not marked self")
    Eq(k.spell, "Hellfire", "the user's self-kill lost its spell")
    NoKillerFields(k, "the user's")
end

-- A group member's, by their recap: the same.
k = Deaths.FromRecap({ Hit(BRAM, "Bram", BRAM, at, "Demonic Rune") }, BRAM, at)
Check(k, "a member's self-kill read as no killer")
if k then
    Eq(k.self, true, "a member's self-kill not marked self")
    Eq(k.spell, "Demonic Rune", "a member's self-kill lost its spell")
    NoKillerFields(k, "a member's")
end

-- The killing blow decides, not who else hit in the last moments.
k = Deaths.FromRecap({
    Hit(ME, "Ulverston Nye", ME, at, "Goblin Sapper Charge"),
    Hit(FOE, "Romulus", ME, at - 1, "Backstab"),
    Hit(KOBOLD, "Kobold Vermin", ME, at - 2),
}, ME, at)
Eq(k and k.self, true, "a self-kill after others' hits not read as self")
Eq(k and k.spell, "Goblin Sapper Charge", "the self-kill's spell, with others in the recap")
if k then NoKillerFields(k, "with others in the recap") end

-- No spell readable, and no name either: still the victim's own doing
-- (D1 goes by the GUID alone), not an unreadable recap.
k = Deaths.FromRecap({ Hit(ME, nil, ME, at) }, ME, at)
Check(k, "a self-kill with no spell or name read as no recap at all")
Eq(k and k.self, true, "a spell-less self-kill not marked self")
Eq(k and k.spell, nil, "a spell out of nowhere")
if k then NoKillerFields(k, "no spell") end

-- A stale one is still no one's: being self does not skip the time check.
Eq(Deaths.FromRecap({ Hit(ME, "Ulverston Nye", ME, at - 300, "Hellfire") }, ME, at), nil,
    "a stale self-kill recap taken for this death")

-- The world's damage with the victim as its source (a fall's killing blow
-- may carry the victim's own GUID): the world did it, not the victim, and
-- the victim's GUID is never taken for a killer.
k = Deaths.FromRecap({ Hit(ME, "Ulverston Nye", ME, at, nil, { environmentalType = "FALLING" }) }, ME, at)
Check(k, "a fall with the victim as source read as no killer")
if k then
    Eq(k.environment, "FALLING", "a fall with the victim as source lost the world")
    Eq(k.self, nil, "a fall taken for a self-kill")
    NoKillerFields(k, "a fall")
end

-- Regression: another player is still a player, a creature a creature.
k = Deaths.FromRecap({ Hit(FOE, "Romulus", ME, at, "Backstab") }, ME, at)
Eq(k and k.player, true, "another player's kill no longer a player's")
Eq(k and k.guid, FOE, "another player's GUID")
Eq(k and k.name, "Romulus", "another player's name")
Eq(k and k.self, nil, "another player's kill marked self")
k = Deaths.FromRecap({ Hit(KOBOLD, "Kobold Vermin", ME, at, "Rend") }, ME, at)
Eq(k and k.npcID, 6, "a creature's kill lost its creature")
Eq(k and k.name, "Kobold Vermin", "a creature's name")
Eq(k and k.self, nil, "a creature's kill marked self")

--------------------------------------------------------------------------
Section("the user's own Hellfire: on the route, no fight, no one observed")

Eq(ns.db.characters[ME], nil, "setup: the user is in db.characters already")
Eq(ns.db.strangers and ns.db.strangers[ME], nil, "setup: the user is a packed stranger already")
local lost = LostMarks()
local before = #Route()
mock.SetUnit("target", nil)
mock.now = mock.now + 600
Die({ Hit(ME, "Ulverston Nye", ME, mock.now, "Hellfire") })

Eq(#Route(), before + 1, "the self-kill did not go on the route")
local d = Latest()
Eq(d.self, true, "the route's death not marked self")
Eq(d.spell, "Hellfire", "the route's death lost the spell")
Eq(d.name, nil, "the route's death names someone")
Eq(d.npcID, nil, "the route's death has a creature")
Eq(d.environment, nil, "the route's death has the world")
Eq(d.probable, nil, "the recap's self-kill still a guess")

Eq(OwnRows(), 0, "a fight row written against the user's own GUID")
Eq(ns.Interactions.Fights(ME), nil, "the user counted as their own foe")
Eq(LostMarks(), lost, "a lost-fight mark drawn for a self-kill")
Eq(ns.db.characters[ME], nil, "the user observed into db.characters as a person")
Eq(ns.db.strangers and ns.db.strangers[ME], nil, "the user observed as a packed stranger")

--------------------------------------------------------------------------
Section("a hostile player targeted, the recap says self: the guess taken back")

local guessed = T.Rows(FOE, "pvp_death")
lost = LostMarks()
before = #Route()
mock.now = mock.now + 600
mock.SetUnit("target", HOSTILE)
recaps.latest = { Hit(ME, "Ulverston Nye", ME, mock.now, "Goblin Sapper Charge") }
mock.inCombat = true
mock.fire("PLAYER_DEAD")
Eq(T.Rows(FOE, "pvp_death"), guessed + 1, "setup: the targeted player was not guessed at the moment")
Eq(LostMarks(), lost + 1, "setup: the guess drew no fight mark")
mock.SetUnit("target", nil)
mock.inCombat = false
mock.fire("PLAYER_REGEN_ENABLED")

Eq(T.Rows(FOE, "pvp_death"), guessed, "the guessed player kept a death the user did themselves")
Eq(LostMarks(), lost, "the guess's fight mark not withdrawn (or moved onto the user)")
Eq(OwnRows(), 0, "the guessed death moved onto the user's own GUID")
Eq(ns.db.characters[ME], nil, "the user observed as a person after the guess moved")
Eq(#Route(), before + 1, "the death left the route")
d = Latest()
Eq(d.self, true, "the route's death not marked self after a player guess")
Eq(d.spell, "Goblin Sapper Charge", "the Sapper Charge lost")
Eq(d.name, nil, "the route's death names someone after a player guess")

--------------------------------------------------------------------------
Section("a self-kill with no spell readable still settles it")

-- A creature guessed at the moment, the recap's killing blow the user's
-- own with no spell: the guess goes, nothing else comes in.
before = #Route()
mock.now = mock.now + 600
mock.SetUnit("target", Mob(KOBOLD, "Kobold Vermin"))
recaps.latest = { Hit(ME, "Ulverston Nye", ME, mock.now) }
mock.inCombat = true
mock.fire("PLAYER_DEAD")
Eq(Latest().npcID, 6, "setup: the creature guessed at the moment")
mock.SetUnit("target", nil)
mock.inCombat = false
mock.fire("PLAYER_REGEN_ENABLED")
Eq(#Route(), before + 1, "the death left the route")
d = Latest()
Eq(d.self, true, "a spell-less self-kill not marked self")
Eq(d.npcID, nil, "the guessed creature kept over the recap's self-kill")
Eq(d.name, nil, "the guessed creature's name kept")
Eq(d.probable, nil, "a spell-less self-kill left a guess")
Eq(d.spell, nil, "a spell out of nowhere")
Eq(OwnRows(), 0, "a spell-less self-kill wrote a fight row on the user")

--------------------------------------------------------------------------
Section("a fall whose blow carries the user's own GUID")

before = #Route()
mock.now = mock.now + 600
mock.SetUnit("target", nil)
Die({ Hit(ME, "Ulverston Nye", ME, mock.now, nil, { environmentalType = "FALLING" }) })
Eq(#Route(), before + 1, "the fall left the route")
d = Latest()
Eq(d.environment, "FALLING", "the fall's world lost on the route")
Eq(d.self, nil, "the fall marked a self-kill on the route")
Eq(d.name, nil, "the fall names someone on the route")
Eq(d.npcID, nil, "the fall has a creature on the route")
Eq(OwnRows(), 0, "a fall wrote a fight row on the user's own GUID")
Eq(ns.db.characters[ME], nil, "a fall observed the user as a person")

--------------------------------------------------------------------------
Section("regression: a player's kill and a creature's, on the route and as fights")

local fights = T.Rows(FOE, "pvp_death")
mock.now = mock.now + 600
mock.SetUnit("target", nil)
Die({ Hit(FOE, "Romulus", ME, mock.now, "Backstab") })
Eq(T.Rows(FOE, "pvp_death"), fights + 1, "a player's kill is no longer a fight")
local row = ns._test.LatestInteraction(FOE, "pvp_death")
Eq(row and row.context and row.context.spell, "Backstab", "the player's spell")
d = Latest()
Eq(d.self, nil, "a player's kill marked self on the route")
Eq(d.name, nil, "a player named on the route's death")

mock.now = mock.now + 600
Die({ Hit(KOBOLD, "Kobold Vermin", ME, mock.now, "Rend") })
d = Latest()
Eq(d.npcID, 6, "a creature's kill lost its creature")
Eq(d.name, "Kobold Vermin", "a creature's name")
Eq(d.spell, "Rend", "a creature's spell")
Eq(d.self, nil, "a creature's kill marked self")
Eq(T.Rows(FOE, "pvp_death"), fights + 1, "a creature's kill went on a player")

--------------------------------------------------------------------------
Section("the death cross's tooltip (D4)")

local now = mock.now
local function KillerLines(deaths)
    local _, out = Deaths.DeathCross(#deaths, deaths, now)
    local foot = Deaths.Foot(deaths, now)
    local lines = {}
    for i, line in ipairs(out) do
        if not (foot and i == #out and line == foot) then lines[#lines + 1] = line end
    end
    return lines
end

-- Two Hellfires: one line, said twice; a creature beside them its own.
local lines = KillerLines({
    { t = now - 300, self = true, spell = "Hellfire" },
    { t = now - 200, self = true, spell = "Hellfire" },
    { t = now - 100, npcID = 6, name = "Kobold Vermin", spell = "Rend" },
})
local hellfire = 0
for _, line in ipairs(lines) do
    if Has(line, "Hellfire") then
        hellfire = hellfire + 1
        Check(Has(line, "twice"), "two Hellfire self-kills not counted twice: " .. line)
    end
    Check(not Has(line, "Ulverston"), "the cross names the user as their killer: " .. line)
end
Eq(hellfire, 1, "two Hellfire self-kills not on one line of the cross")
Eq(#lines, 2, "the cross's killers: the Hellfires and the Kobold")

-- One with no spell is still a line of its own, not left out.
lines = KillerLines({ { t = now - 50, self = true } })
Eq(#lines, 1, "a spell-less self-kill left off the cross")
Check(lines[1] and lines[1] ~= "", "a spell-less self-kill's line is empty")

--------------------------------------------------------------------------
Section("a member's Demonic Rune in a dungeon run and a together session")

-- Bram in the diary and in the group: a session opens, and in the
-- dungeon a run, so his death is both's (Capture.lua's Died).
ns.Diary.Add(BRAM, { source = "test" })
mock.groupSize = 2
mock.SetUnit("party1", STRANGER)
mock.fire("GROUP_ROSTER_UPDATE")
mock.RunTimers()
local session = ns.Sessions.Current()
Check(session, "setup: grouping with a diary entry opened no session")

mock.inInstance, mock.instanceName, mock.instanceID = true, "The Hall of Thanes", 3065
mock.fire("ZONE_CHANGED_NEW_AREA")
local visit = ns.Instances.Current()
Check(visit, "setup: no run opened")

-- His recap through the damage meter's list (tests/deaths.lua's member).
_G.Enum.DamageMeterType = { Deaths = 9 }
_G.C_DamageMeter = {
    GetAvailableCombatSessions = function() return { { sessionID = 4 } } end,
    GetCombatSessionFromID = function(id, kind)
        if id ~= 4 or kind ~= 9 then return nil end
        return { combatSources = { { sourceGUID = BRAM, deathRecapID = 7 } } }
    end,
}

mock.now = mock.now + 600
mock.SetUnit("party1target", Mob(KOBOLD, "Kobold Vermin"))
recaps[7] = { Hit(BRAM, "Bram", BRAM, mock.now, "Demonic Rune") }
mock.inCombat = true
mock.fire("UNIT_DIED", BRAM)
mock.SetUnit("party1target", nil)
local runDeath = visit and visit.deathLog[#visit.deathLog]
local sessionDeath = session and session.deathLog and session.deathLog[#session.deathLog]
Eq(runDeath and runDeath.guid, BRAM, "setup: Bram's death not the run's")
Eq(sessionDeath and sessionDeath.guid, BRAM, "setup: Bram's death not the session's")
mock.inCombat = false
mock.fire("PLAYER_REGEN_ENABLED")

for what, death in pairs({ run = runDeath, session = sessionDeath }) do
    local killer = death and death.killer
    Check(killer, "the " .. what .. "'s death lost its killer")
    if killer then
        Eq(killer.source, "recap", "the " .. what .. "'s self-kill not settled by the recap")
        Eq(killer.self, true, "the " .. what .. "'s self-kill not marked self")
        Eq(killer.spell, "Demonic Rune", "the " .. what .. "'s self-kill lost its spell")
        NoKillerFields(killer, "the " .. what .. "'s")
    end
end
Eq(ns.Interactions.Fights(BRAM), nil, "Bram's own Demonic Rune made him a foe")

local Words = ns.UI.DungeonPage.Words
local said = runDeath and Words.Death(visit, runDeath) or ""
Check(Has(said, "Demonic Rune"), "the dungeon's sentence lost the spell: " .. said)
Eq(Count(said, "Bram"), 1, "the dungeon's sentence names Bram as his own killer: " .. said)
local wiped = runDeath and Words.WipedTo(visit, { deaths = { runDeath } })
Check(not (wiped and Has(wiped, "Bram")), "a wipe put down to Bram himself: " .. tostring(wiped))

-- The session's line on Bram's page (the timeline's death items).
local function DeathLines(guid)
    local out = {}
    for _, top in ipairs(ns.Timeline.For(guid)) do
        for _, child in ipairs(top.all or {}) do
            if child.kind == "death" then
                local _, text = ns.UI.DescribeItem(child, guid)
                out[#out + 1] = { death = child.death, text = text }
            end
        end
    end
    return out
end
local function LineOf(guid, death)
    for _, line in ipairs(DeathLines(guid)) do
        if line.death == death then return line.text end
    end
end
-- A death inside a dungeon run is the run's to count on Bram's page, not a
-- line of its own (Core/Timeline.lua, TLN-11): its sentence is asked of the
-- timeline's words directly, as the page would say it outside a run.
said = LineOf(BRAM, sessionDeath)
if not said and sessionDeath then
    local _, text = ns.UI.DescribeItem({ kind = "death", time = sessionDeath.time, death = sessionDeath, moment = true }, BRAM)
    said = text
end
Check(said, "Bram's death has no line on his page")
said = said or ""
Check(Has(said, "Demonic Rune"), "the session's sentence lost the spell: " .. said)
Eq(Count(said, "Bram"), 1, "the session's sentence names Bram as his own killer: " .. said)

--------------------------------------------------------------------------
Section("the user's own Hellfire in the run and the session")

mock.now = mock.now + 600
Die({ Hit(ME, "Ulverston Nye", ME, mock.now, "Hellfire") })
local ownRun = visit and visit.deathLog[#visit.deathLog]
local ownSession = session and session.deathLog[#session.deathLog]
Eq(ownRun and ownRun.guid, ME, "setup: the user's death not the run's")
Eq(ownSession and ownSession.guid, ME, "setup: the user's death not the session's")
Eq(ownRun and ownRun.killer and ownRun.killer.self, true, "the run's own self-kill not marked self")
Eq(ownSession and ownSession.killer and ownSession.killer.self, true, "the session's own self-kill not marked self")

said = ownRun and Words.Death(visit, ownRun) or ""
Check(Has(said, "Hellfire"), "the dungeon's sentence lost the user's Hellfire: " .. said)
Check(not Has(said, "Ulverston"), "the dungeon's sentence names the user as their own killer: " .. said)
said = LineOf(BRAM, ownSession)
if not said and ownSession then
    -- Inside the run, as above: asked of the timeline's words directly.
    local _, text = ns.UI.DescribeItem({ kind = "death", time = ownSession.time, death = ownSession, moment = true }, BRAM)
    said = text
end
said = said or ""
Check(Has(said, "Hellfire"), "the session's sentence lost the user's Hellfire: " .. said)
Check(not Has(said, "Ulverston"), "the session's sentence names the user as their own killer: " .. said)
Eq(OwnRows(), 0, "the user's self-kill in a run wrote a fight row on them")

--------------------------------------------------------------------------
Section("the dungeon's sentence, as the killer is kept (D3)")

-- Built by hand, so the words are checked whatever the capture does.
local function Said(guid, killer) return Words.Death(visit, { guid = guid, time = mock.now, killer = killer }) end

said = Said(BRAM, { source = "recap", self = true, spell = "Demonic Rune" })
Check(Has(said, "Demonic Rune"), "a member's self-kill without its spell: " .. said)
Eq(Count(said, "Bram"), 1, "a member named as their own killer: " .. said)
said = Said(ME, { source = "recap", self = true, spell = "Goblin Sapper Charge" })
Check(Has(said, "Goblin Sapper Charge"), "the user's self-kill without its spell: " .. said)
Check(not Has(said, "Ulverston"), "the user named as their own killer: " .. said)

-- No spell: by their own hand, not a bare "died".
said = Said(BRAM, { source = "recap", self = true })
Eq(Count(said, "Bram"), 1, "a spell-less member's self-kill names Bram twice: " .. said)
Check(said ~= Said(BRAM, nil), "a spell-less self-kill said as a death to nothing: " .. said)
said = Said(ME, { source = "recap", self = true })
Check(said ~= Said(ME, nil), "the user's spell-less self-kill said as a death to nothing: " .. said)

-- Regression: a creature and another player as before.
said = Said(BRAM, { source = "recap", npcID = 6, name = "Kobold Vermin" })
Check(Has(said, "Kobold Vermin"), "a creature's kill lost its name: " .. said)
said = Said(BRAM, { source = "recap", player = true, guid = FOE, name = "Romulus" })
Check(Has(said, "Romulus"), "a player's kill lost their name: " .. said)

mock.inInstance = false
mock.fire("ZONE_CHANGED_NEW_AREA")

--------------------------------------------------------------------------
Section("/sd testdata: the crag's cross on Your Diary's plate (D4)")

-- Through the real plate, not DeathCross alone: the killer pass
-- (Features/Deaths/Card.lua) copies each death for the cross's tooltip,
-- and a copy that drops `self` leaves the self-kills off it. Test data
-- (Features/Deaths/Dev.lua) puts three on one cross at Windshear Crag,
-- level 12: a Demonic Rune, a Hellfire and a Goblin Sapper Charge.
mock.groupSize = 0
mock.SetUnit("party1", nil)
ns.TestData.Write()
ns.UI.ShowJournal()
ns.UI.SetJournalView("people")
ns.UI.SetJournalView("journey")
local page = ns.UI.JourneyPage()

-- Every hover tooltip on level 12's plates, its lines joined by "|"
-- (tests/killer_card.lua's Tips).
local function Level12Tips()
    local said = {}
    for _, at in ipairs(T.DiaryPages(page)) do
        if at.e.level == 12 then
            T.OpenDiaryPage(page, at.i, at.k)
            for _, plate in ipairs(page.plates) do
                if plate:IsShown() and plate.hover then
                    for i = 1, plate.hover.used do
                        local list = plate.hover[i].tip and plate.hover[i].tip()
                        if list then
                            local parts = {}
                            for _, line in ipairs(list) do parts[#parts + 1] = tostring(line[1]) end
                            said[#said + 1] = table.concat(parts, "|")
                        end
                    end
                end
            end
        end
    end
    return said
end
local function CragTip(tips)
    for _, tip in ipairs(tips) do
        if Has(tip, "Demonic Rune") or Has(tip, "Hellfire") or Has(tip, "Goblin Sapper Charge") then return tip end
    end
end

local selfKills = {}
for _, rec in ipairs(Deaths.List(ns.Journey.Mine())) do
    if rec.self then selfKills[rec.spell or "?"] = rec end
end
Check(selfKills["Hellfire"] and selfKills["Demonic Rune"] and selfKills["Goblin Sapper Charge"],
    "setup: test data's three self-kills are not on the user's route")

local tips = Level12Tips()
local crag = CragTip(tips)
Check(crag, "no cross on level 12 tells a self-kill: " .. table.concat(tips, "; "))
crag = crag or ""
Check(crag:find("^Died here"), "the self-kills' tooltip is not a death cross's: " .. crag)
for _, spell in ipairs({ "Demonic Rune", "Hellfire", "Goblin Sapper Charge" }) do
    Check(Has(crag, spell), "the crag's cross leaves out the " .. spell .. ": " .. crag)
end
Check(not Has(crag, "Ulverston") and not Has(crag, "Tester"), "the crag's cross names the user as their killer: " .. crag)
-- Each its own line (none merged into "And others": three lines fit).
Check(not Has(crag, "And others"), "the self-kills merged into others: " .. crag)

-- The player named a killer on the Hellfire's card: the name, not "your
-- own" (Card.lua: `self` only while no name), and the Hellfire's spell
-- stays with that name.
local hellfire = selfKills["Hellfire"]
if hellfire then
    Check(ns.Custom.Edit("killedBy", hellfire, { name = "Old Tom" }), "setup: the Hellfire's card not edited")
    ns.Journey.Touch()
    ns.UI.RefreshJourneyPage(true)
    tips = Level12Tips()
    crag = CragTip(tips) or ""
    Check(Has(crag, "Old Tom"), "the named killer not on the crag's cross: " .. crag)
    for line in (crag .. "|"):gmatch("([^|]*)|") do
        if Has(line, "Hellfire") then
            Check(Has(line, "Old Tom"), "a self-kill the player named still said as their own: " .. line)
        end
    end
    Check(Has(crag, "Demonic Rune") and Has(crag, "Goblin Sapper Charge"),
        "naming one self-kill lost the others from the cross: " .. crag)
end
