-- Deaths' words on Your Diary's plates: the killer card's (Card.lua), its
-- tooltip and the death cross's, and the caption's deaths
-- (Text.RegisterCaption, UI/Journey/Text/Caption.lua). A killer's name in a
-- sentence ("a Sunscale Lashtail") is the core's Text.KillerName: close
-- calls, witnesses and the timeline say theirs with it too. Copy changes
-- go through the copywriter skill, as every player-read word does.

local addonName, ns = ...

local Deaths = ns.Deaths
local Text = ns.UI.JourneyText
local Capital, Glue, NUMBER, Times = Text.Capital, Text.Glue, Text.NUMBER, Text.Times
local L, Fmt = ns.L, ns.Fmt

-- Words and what it did them with: "Sunscale Lashtail, with Bite".
local function With(text, spell)
    return spell and Fmt(L["%1$s, with %2$s"], text, spell) or text
end

-- How a plate's mark's tooltip ends (9 Nov 2026: every mark tells all it
-- stands for at once, as a fight's stain does): when, from the first to the
-- last, then at what level, in the core's words (Text.Foot,
-- UI/Journey/Text/Tips.lua): "Today at 12:47, level 20", "Today from 12:47
-- to 13:20, levels 19 to 20". `list` is plain records, each { t, level }
-- (either may be missing); nil with neither. The close calls' and the
-- witnesses' marks end with it too (their Text.lua), so the death-side
-- tooltips read as one family.
function Deaths.Foot(list, now)
    local a = {}
    for _, r in ipairs(list or {}) do
        if type(r.t) == "number" then
            a.from, a.to = math.min(a.from or r.t, r.t), math.max(a.to or r.t, r.t)
        end
        if type(r.level) == "number" and r.level > 0 then
            a.levelFrom, a.levelTo = math.min(a.levelFrom or r.level, r.level), math.max(a.levelTo or r.level, r.level)
        end
    end
    return Text.Foot(a, now)
end

-- The killer card (Card.lua): what the creature did, under its name:
-- "killed you", "killed you twice", "killed you three times", held
-- together as a margin note's phrases are.
function Deaths.Killed(n)
    n = n or 1
    -- Once says no count, and English has a word for two that is no plural
    -- category (as Text.Times has them); the rest is the count's plural.
    if n == 1 then return Glue(ns.Locale.They(L["killed you"], nil)) end
    if n == 2 then return Glue(L["killed you twice"]) end
    return Glue(Fmt(L["killed you %s##times"], ns.Plural(n, L["%s time|%s times##plural"], NUMBER[n] or tostring(n))))
end

-- A creature's rank, as a tooltip says it.
local RANK = { elite = L["Elite"], rare = L["Rare"], rareelite = L["Rare elite"], worldboss = L["Boss"] }

-- What the world killed you with (the death recap's environmental kinds).
local WORLD = { FALLING = L["A fall"], DROWNING = L["Drowned"], FATIGUE = L["Exhaustion"], FIRE = L["Fire"],
    LAVA = L["Lava"], SLIME = L["Slime"] }

-- The killer card's tooltip: the creature's name, its rank, how often it
-- killed you on the plate and with what, and when it last did. A killer
-- the death recap never confirmed (`probable`) says so, quietly.
function Deaths.KillerTip(k, now)
    local lines = {}
    if RANK[k.rank] then lines[#lines + 1] = RANK[k.rank] end
    lines[#lines + 1] = With(Times(k.count or 1, L["Killed you here"], L["Killed you here %s"]), k.spell)
    if k.last then lines[#lines + 1] = Fmt(L["The last time %s"], ns.UI.Format.At(k.last, now)) end
    if k.probable then lines[#lines + 1] = L["As near as the diary could tell"] end
    return k.name, lines
end

-- A death cross's tooltip on a plate: how many deaths it marks, then what
-- killed you there, each once, the one that did most first (then in the
-- order it did): "Sunscale Lashtail, with Bite, twice"; "A fall". At most
-- KILLERS lines of them, the last "And others" where more did, then when
-- and at what level (Deaths.Foot). `deaths` are Deaths.List's records
-- matched to the cross (Card.Match), with the level each was at (`level`,
-- the pass's, from the route), or an inserted card's (Kind.lua's
-- `killedBy`: one mark tells all the inserted deaths on its spot); deaths
-- from before they were kept have none, and add only to the count.
-- (9 Nov: inserted deaths on one spot each said "Died here" again.)
-- A death by your own damage (the route's record `self`, the recap's
-- killing blow your own: Hellfire, a Sapper Charge) is a line per spell,
-- "Your own Hellfire, twice", or "Your own handiwork" with none readable;
-- counted and ordered with the others. (self-kill.md D3, D4.)
local KILLERS = 3

-- A death cross's tooltip line, where the killing blow was your own:
-- the spell or item that did it (%s, the client's name: Hellfire, Goblin
-- Sapper Charge, Demonic Rune), in the place a creature's name stands;
-- a count may follow (", twice"). The spell's gender is unknown, so a
-- translation whose possessive agrees with its noun rephrases round it.
-- (self-kill.md D3; copywriter 1 Dec 2026.)
local OWN = L["Your own %s"]
-- The same where the death recap gave no spell: your own doing, said
-- lightly ("handiwork", not "by your own hand", which reads as suicide).
local OWN_HAND = L["Your own handiwork"]

function Deaths.DeathCross(count, deaths, now)
    local lines, at = {}, {}
    for _, d in ipairs(deaths or {}) do
        local spell = d.spell ~= "" and d.spell or nil
        local key = (d.self and ("self:" .. (spell or ""))) or d.name
            or (d.environment and ("world:" .. d.environment:upper()))
        if key then
            local line = at[key]
            if not line then
                local name
                if d.self then
                    name = spell and Fmt(OWN, spell) or OWN_HAND
                else
                    name = d.name or WORLD[d.environment:upper()] or L["The world"]
                end
                line = { n = 0, first = #lines + 1, name = name, own = d.self }
                at[key] = line
                lines[#lines + 1] = line
            end
            line.n = line.n + 1
            -- Your own spell is the line's name already, not "with" it.
            if not line.own then line.spell = d.spell or line.spell end
        end
    end
    table.sort(lines, function(a, b)
        if a.n ~= b.n then return a.n > b.n end
        return a.first < b.first
    end)
    local out = {}
    for i, line in ipairs(lines) do
        if i == KILLERS and #lines > KILLERS then
            out[i] = L["And others"]
            break
        end
        local text = With(line.name, line.spell)
        if line.n == 2 and L["twice"] ~= "" then
            text = Fmt(L["%1$s, %2$s"], text, L["twice"])
        elseif line.n > 1 then
            text = Fmt(L["%1$s, %2$s"], text, ns.Plural(line.n, L["once|%d times##plural"]))
        end
        out[i] = text
    end
    local foot = Deaths.Foot(deaths, now)
    if foot then out[#out + 1] = foot end
    return Times(math.max(count or 0, #(deaths or {}), 1), L["Died here"], L["Died here %s"]), out
end

-- The deaths there: "a death", "two deaths". The plate's moments of kind
-- "death" are the route's (its crosses, Core/JourneyRecap.lua), told here.
-- `said.death` is what killed you, as Text.KillerName writes it, when its
-- card (Card.lua) found no room beside the plate (or a witness's card did
-- not name it): it goes with the deaths ("Two deaths, to a Sunscale
-- Lashtail."), so its name is still written somewhere. They lead at 50,
-- after a fight with a stranger (the diary's "fights", 45) and before a
-- close call (60), and a fight lost to strangers already says how it went,
-- so with that lead the deaths are not added to the tail (40: after the
-- firsts found, before a close call).
--
-- A death the player inserted (Kind.lua's `killedBy`) counts with them, so
-- beside the route's one it is "Two deaths", as two detected would be, and not
-- "A death, and a death". The route's words count both and the inserted kind's
-- only speak where the route's have not: no death of the route's here (a lead at
-- 55, a tail at 45), or the route's left silent after a fight lost to strangers,
-- which says how that fight went and nothing of the one the player wrote.
do
    local function Count(n)
        return ns.Plural(n, L["a death|%s deaths##plural"], NUMBER[n] or tostring(n))
    end
    local function Died(n, c)
        local killer = c.said.death
        return killer and Fmt(L["%1$s, to %2$s"], Count(n), killer) or Count(n)
    end
    local function Inserted(c)
        return c.lists.killedBy and #c.lists.killedBy or 0
    end
    Text.RegisterCaption("death", {
        moment = "death",
        lead = { at = 50, say = function(deaths, c) return Capital(Died(#deaths + Inserted(c), c)) end },
        tail = { at = 40, say = function(deaths, c)
            if c.lead == "fights" then return nil end
            return Died(#deaths + Inserted(c), c)
        end },
    })
    Text.RegisterCaption("killedBy", {
        moment = "killedBy",
        lead = { at = 55, say = function(list, c) return Capital(Died(#list, c)) end },
        tail = { at = 45, say = function(list, c)
            if #(c.lists.death or {}) > 0 and c.lead ~= "fights" then return nil end
            return Died(#list, c)
        end },
    })
end

-- Its row in "Choose what's on this page" (the mark's `label`): at most 25
-- characters, what it is first, then who or what (UI/Journey/Choose.lua).
function Deaths.Row(d)
    return d and d.name and Fmt(L["Killed by %s"], d.name) or L["Died"]
end
