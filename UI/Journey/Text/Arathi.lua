-- An Arathi Basin told by place, in Your Diary's words (ns.UI.JourneyText):
-- the strips, the marks' tooltips and the map's names on the Arathi page
-- (UI/Journey/Arathi.lua draws Core/ArathiStory.lua's story; the words are
-- .claude/ui-proposal/arathi-strips-copy.md's, /copywriter 16 Nov, with
-- Jan's choices). The head is one line (Text.ArathiHead); the stub's words
-- are Warsong's (Text.StoryResult, Text.StorySeeBoard).
--
-- The register is the ledger's, as Warsong's strips: the hand says what
-- happened, a whole sentence with the person as its subject ("Pell killed
-- you four times"); the print the clocks (two at most, "10:21 to 17:44"
-- for three or more); the graphite what the diary worked out. Names are
-- first names on a strip, whole in a tooltip. The enemy is "they": the
-- diary doesn't know an enemy's sex. The kills you took part in are the
-- enemy faction's dead ("19 Alliance dead"), never "a hand in" (§7).
--
-- The base names are the diary's own words, not the client's (which it
-- gives only inside the match): each with its phrase after a preposition
-- ("at the Lumber Mill"), as a ##zone template wants it, and as an object
-- ("claimed the Farm").

local addonName, ns = ...

local Text = ns.UI.JourneyText
local L, Fmt = ns.L, ns.Fmt
local Format = ns.UI.Format

local Said, Times, Secs = Text.StorySaid, Text.StoryTimes, Text.StorySecs
local Clock = Text.StoryClock

local HALLS = { L["Trollbane Hall"], L["Defiler’s Den"] }

-- The places, in the story's order (ArathiStory: Matches.BASES, then the
-- halls, Matches.HALLS, where a side comes back to life; the names as the
-- map's labels have them): the name (a label, a tooltip's title), the
-- place after "at" (a ##zone template's value), the object ("claimed the
-- Farm"), and for the roads the place after "to", "from" and "near", and after
-- "between … and" (`pair`: the same English as the object, its own key
-- because many languages put a place in another case there). A phrase is
-- a whole key, as `at` is, so a translation writes its own preposition
-- and case ("zur Farm", "nahe der Farm", "к Ферме").
local BASES = {
    { name = L["Stables##arathi"], at = L["at the Stables"], the = L["the Stables"],
      to = L["to the Stables"], from = L["from the Stables"],
      near = L["near the Stables"], pair = L["the Stables##between"] },
    { name = L["Blacksmith##arathi"], at = L["at the Blacksmith"], the = L["the Blacksmith"],
      to = L["to the Blacksmith"], from = L["from the Blacksmith"],
      near = L["near the Blacksmith"], pair = L["the Blacksmith##between"] },
    { name = L["Lumber Mill##arathi"], at = L["at the Lumber Mill"], the = L["the Lumber Mill"],
      to = L["to the Lumber Mill"], from = L["from the Lumber Mill"],
      near = L["near the Lumber Mill"], pair = L["the Lumber Mill##between"] },
    { name = L["Gold Mine##arathi"], at = L["at the Gold Mine"], the = L["the Gold Mine"],
      to = L["to the Gold Mine"], from = L["from the Gold Mine"],
      near = L["near the Gold Mine"], pair = L["the Gold Mine##between"] },
    { name = L["Farm##arathi"], at = L["at the Farm"], the = L["the Farm"],
      to = L["to the Farm"], from = L["from the Farm"],
      near = L["near the Farm"], pair = L["the Farm##between"] },
    -- The Alliance hall ("Trollbane Hall" has no article in English).
    { name = HALLS[1], at = L["at Trollbane Hall"], the = L["Trollbane Hall##object"], hall = true,
      to = L["to Trollbane Hall"], from = L["from Trollbane Hall"],
      near = L["near Trollbane Hall"], pair = L["Trollbane Hall##between"] },
    -- The Horde hall.
    { name = HALLS[2], at = L["at the Defiler’s Den"], the = L["the Defiler’s Den"], hall = true,
      to = L["to the Defiler’s Den"], from = L["from the Defiler’s Den"],
      near = L["near the Defiler’s Den"], pair = L["the Defiler’s Den##between"] },
}
local ROAD = L["on the road##arathi"]

function Text.ArathiBase(b) return BASES[b] and BASES[b].name end
-- "at the Blacksmith", "at the Defiler’s Den"; a road, "on the road".
function Text.ArathiAt(b) return BASES[b] and BASES[b].at or ROAD end
function Text.ArathiHall(i) return HALLS[i] end

-- The road stretches (ArathiStory's `stretches`, Jan 30 Nov 2026): where
-- a moment on one was, in words.
local function StretchOf(story, road)
    if type(road) == "table" then return road end
    for _, st in ipairs(story and story.stretches or {}) do if st.key == road then return st end end
end

local function The(code) return BASES[code] and BASES[code].the end
-- A place's road phrase (`form` "to", "from", "near" or "pair"), or nil.
local function Form(code, form) return BASES[code] and BASES[code][form] end

-- "on the road to the Farm" (the ride holding story time `t`, where it
-- went somewhere known), "near the Farm" (round it: left and came back),
-- "on the road between the Defiler’s Den and the Farm" (no ride known),
-- else "on the road".
function Text.ArathiRoadAt(story, st, t)
    if not st then return ROAD end
    -- "10:21 near the Farm": out of a base and back to it
    if st.a == st.b and Form(st.a, "near") then return Form(st.a, "near") end
    local to
    if t then
        for _, r in ipairs(st.rides or {}) do
            if r.t - (story.t0 or 0) <= t then to = r.to end
        end
    end
    -- "on the road to the Farm": the way you were going ("to the Farm" a
    -- place's own phrase)
    if to and Form(to, "to") then return Fmt(L["on the road %s##arathi road"], Form(to, "to")) end
    if Form(st.a, "pair") and Form(st.b, "pair") then
        -- "on the road between the Defiler’s Den and the Farm": no ride known
        return Fmt(L["on the road between %1$s and %2$s##arathi road"], Form(st.a, "pair"), Form(st.b, "pair"))
    end
    return ROAD
end

-- The place of a moment at base or hall `b`, else on road stretch `road`
-- (a key or the stretch), at story time `t`.
function Text.ArathiPlace(story, b, road, t)
    if b and b > 0 then return Text.ArathiAt(b) end
    local st = road and StretchOf(story, road)
    if st then return Text.ArathiRoadAt(story, st, t) end
    return ROAD
end

-- The head, one small line (Jan, 16 Nov: the heading is not important):
-- "Arathi Basin, won in 27 minutes"; "lost in", or "over in" with no
-- winner read (Text.StorySub's words, after the map's name).
function Text.ArathiHead(story, mapName)
    local minutes = math.max(1, math.floor(story.T / 60 + 0.5))
    if story.won == true then
        return ns.Plural(minutes, L["%1$s, won in a minute|%1$s, won in %2$s minutes##plural"], mapName, minutes)
    elseif story.won == false then
        return ns.Plural(minutes, L["%1$s, lost in a minute|%1$s, lost in %2$s minutes##plural"], mapName, minutes)
    end
    return ns.Plural(minutes, L["%1$s, over in a minute|%1$s, over in %2$s minutes##plural"], mapName, minutes)
end

-- The enemy's dead, by the player's own side (0 Horde, 1 Alliance): a
-- whole key per faction, so a translation inflects each its own way (§7).
local DEAD = {
    [0] = { strip = L["%d Alliance dead|%d Alliance dead##plural"],
            here = L["%d Alliance dead here|%d Alliance dead here##plural"],
            blows = L["%1$d Alliance dead here, %2$d by your blow|%1$d Alliance dead here, %2$d by your blow##plural"] },
    [1] = { strip = L["%d Horde dead|%d Horde dead##plural"],
            here = L["%d Horde dead here|%d Horde dead here##plural"],
            blows = L["%1$d Horde dead here, %2$d by your blow|%1$d Horde dead here, %2$d by your blow##plural"] },
}
local function Dead(story) return DEAD[story.faction == 1 and 1 or 0] end

-- The page's own words (the pad's prompts are in UI/Journey/Pad.lua).
Text.ARATHI = {
    unseen = L["the game names no one"],
    there = L["while you were there"],
    won = L["There when we won"],
    never = L["You never killed them"],
    byTheirs = L["Killed by one of theirs"],
    blowTheirs = L["You killed one of theirs"],
}

local function First(name) return type(name) == "string" and name:match("^(%S+)") or name end

-- The print's clocks: one, two ("11:47 and 25:05"), or the first and last.
local function Clocks(times)
    if #times == 0 then return nil end
    if #times == 1 then return Clock(times[1]) end
    if #times == 2 then return Fmt(L["%1$s and %2$s"], Clock(times[1]), Clock(times[2])) end
    return Fmt(L["%1$s to %2$s##clocks"], Clock(times[1]), Clock(times[#times]))
end

-- Every death of yours, bases, halls, road stretches and roads, in time
-- order.
local function Mine(story)
    local out = {}
    for _, base in ipairs(story.bases or {}) do for _, d in ipairs(base.deaths) do out[#out + 1] = d end end
    for _, st in ipairs(story.stretches or {}) do for _, d in ipairs(st.deaths) do out[#out + 1] = d end end
    for _, d in ipairs(story.roads and story.roads.deaths or {}) do out[#out + 1] = d end
    table.sort(out, function(a, b) return a.t < b.t end)
    return out
end

local function TimesOf(deaths)
    local out = {}
    for _, d in ipairs(deaths or {}) do out[#out + 1] = d.t end
    return out
end

-- "10:21 at the Blacksmith", "10:21 on the road to the Farm": a moment
-- and its place (`road` a stretch's key where it was on one).
local function ClockAt(t, b, story, road)
    return Fmt(L["%1$s %2$s##clock and zone"], Clock(t), Text.ArathiPlace(story, b, road, t))
end
Text.ArathiClockAt = ClockAt

-- The nemesis's graphite (arathi-strips-copy.md §3.1): there for twice as
-- many of your deaths as they dealt; else most of their kills at the base
-- the strip is pinned to; else they were never got back.
local function NemesisLine(s)
    if (s.there or 0) >= 2 * s.count then
        return ns.Plural(s.there, L["there for one of your deaths|there for %s of your deaths##plural"], Said(s.there))
    end
    local at = 0
    for _, d in ipairs(s.deaths or {}) do if d.b == s.b then at = at + 1 end end
    if s.b and s.b > 0 and at * 2 >= s.count then
        if at == s.count then return Fmt(L["all %1$s %2$s##zone"], Said(at), Text.ArathiAt(s.b)) end
        return Fmt(L["%1$s %2$s##times at zone"], Times(at), Text.ArathiAt(s.b))
    end
    return L["and you never got them"]
end

-- Where a diary person was first met: "first seen at Tarren Mill", or nil.
local function FirstSeen(guid)
    local s = guid and ns.People and ns.People.Stats and ns.People.Stats(guid)
    local zone = s and s.firstZone
    if not zone or zone == "" then return nil end
    return Fmt(L["first seen %s##zone"], ns.ZoneIn(nil, zone, "at"))
end

-- Your blow on someone, if any (for a diary person's strip).
local function BlowOn(story, name)
    for b, base in ipairs(story.bases or {}) do
        for _, x in ipairs(base.blows) do if x.who == name then return x, b end end
    end
    for _, st in ipairs(story.stretches or {}) do
        for _, x in ipairs(st.blows) do if x.who == name then return x, 0 end end
    end
    for _, x in ipairs(story.roads and story.roads.blows or {}) do if x.who == name then return x, 0 end end
end

-- How a claim or assault of yours ended (ArathiStory's `outcome` and
-- `held`; Jan, 30 Nov 2026): the strip's graphite (one line, 26
-- characters at most) and the pennant's second line. A defence has none.
-- No clock: the flip always comes a minute after the banner, so what
-- counts is what came of it. The minutes are figures, as the strips'
-- seconds are ("26 s after they killed you").
local OUTCOME = {
    -- It turned ours and stayed ours: "You assaulted the Farm" / "and we
    -- held it to the end".
    kept = { strip = L["and we held it to the end##arathi did"], tip = L["We held it to the end##arathi did"] },
    -- It turned ours, then went: "and we held it for 12 min".
    held = { strip = L["and we held it for %s##arathi did"],
             tip = L["We held it for %d minute|We held it for %d minutes##arathi did##plural"] },
    -- Ours for under a minute (it can't, in practice: a base is held a
    -- minute before anyone can turn it again).
    brief = { strip = L["and we held it briefly##arathi did"], tip = L["We held it briefly##arathi did"] },
    -- They had it back before it turned: after an assault "but they took
    -- it back"; after a claim of an empty base it was never theirs, "but
    -- they took it".
    back = { strip = L["but they took it back##arathi did"], tip = L["They took it back##arathi did"] },
    taken = { strip = L["but they took it##arathi did"], tip = L["They took it##arathi did"] },
    -- Still being fought over when the match ended: "but the match ended
    -- first" (the player remembers the match ending, not a state).
    open = { strip = L["but the match ended first##arathi did"], tip = L["The match ended first##arathi did"] },
}

-- A thing you did's outcome in words (`which` "strip" or "tip"), or nil.
local function Outcome(story, d, b, which)
    if d.verb == "d" then return nil end
    if d.outcome == "lost" then return OUTCOME[d.verb == "a" and "back" or "taken"][which] end
    if d.outcome ~= "took" then return OUTCOME.open[which] end
    if not d.held then return OUTCOME.kept[which] end
    local minutes = math.floor(d.held / 60 + 0.5)
    if d.held < 60 or minutes < 1 then return OUTCOME.brief[which] end
    if which == "tip" then return ns.Plural(minutes, OUTCOME.held.tip) end
    return Fmt(OUTCOME.held.strip, Text.LedgerTime(minutes * 60))
end

-- A strip's words: { head = the hand, sub = the diary's memory (ink), print
-- = the clocks and figures, graphite = what the diary worked out }.
function Text.ArathiStrip(s, story)
    local name = First(s.name)
    local w = {}
    local k = s.kind
    if k == "friend" or k == "nemesis" then
        if s.count == 1 then
            -- "Kessa killed you at the Farm" / "25:05"
            local d = s.deaths[1]
            w.head = Fmt(L["%1$s killed you %2$s##zone"], name, Text.ArathiPlace(story, d.b, d.road, d.t))
        else
            -- "Pell killed you four times"
            w.head = Fmt(L["%1$s killed you %2$s"], name, Times(s.count))
        end
        w.print = Clocks(TimesOf(s.deaths))
        if k == "friend" then
            w.sub = FirstSeen(s.guid)
            local blow = BlowOn(story, s.name)
            if blow then w.graphite = Fmt(L["and you killed them at %s"], Clock(blow.t)) end
        else
            w.graphite = NemesisLine(s)
        end
    elseif k == "revenge" then
        -- "You killed Nils" / "8:45" / "26 s after they killed you"
        w.head = Fmt(L["You killed %1$s"], name)
        w.print = Clock(s.t)
        if s.soon then
            w.graphite = Fmt(L["%s after they killed you"], Secs(s.after))
        else
            w.graphite = Fmt(L["who had killed you %s"], Times(s.times or 1))
        end
    elseif k == "fell" then
        -- "You died five times at the Lumber Mill" / "10:21 to 17:44" /
        -- "out of nineteen in all" (your deaths in the whole match, in
        -- words; a plural by that count, so a translation can add its noun)
        w.head = Fmt(L["You died %1$s %2$s##zone"], Times(s.count), Text.ArathiAt(s.b))
        w.print = Clocks(TimesOf(s.deaths))
        local all = #Mine(story)
        if all > s.count then
            w.graphite = ns.Plural(all, L["out of %s in all|out of %s in all##fell##plural"], Said(all))
        else
            -- every death of yours in the match was there
            w.graphite = L["and nowhere else##fell"]
        end
    elseif k == "road" then
        -- On foot from the graveyard back into the fight: "push" is the
        -- player's word, "ride" would say a mount (Jan, 30 Nov). From your
        -- hall: "You pushed to the Farm four times" (two lines, "You pushed
        -- to the Farm / four times"; "pushed back" would read as driven
        -- off, and the hall is in the tooltip's title). Between two bases,
        -- the first push's way: "You pushed from the Stables to the Farm
        -- four times". Print: the death clocks; graphite: "three fights on
        -- the way" (words, a plural by them).
        local rides = Times(s.rides or 1)
        local hallFrom = BASES[s.from] and BASES[s.from].hall
        local hallTo = BASES[s.to] and BASES[s.to].hall
        local base = (hallFrom and not hallTo and s.to) or (hallTo and not hallFrom and s.from) or nil
        if base and Form(base, "to") then
            w.head = Fmt(L["You pushed %1$s %2$s##arathi road"], Form(base, "to"), rides)
        else
            w.head = Fmt(L["You pushed %1$s %2$s %3$s##arathi road"], Form(s.from, "from") or "",
                Form(s.to, "to") or "", rides)
        end
        w.print = Clocks(TimesOf(s.deaths))
        if (s.fights or 0) > 0 then
            w.graphite = ns.Plural(s.fights,
                L["%s fight on the way|%s fights on the way##arathi road##plural"], Said(s.fights))
        end
    elseif k == "hardest" then
        -- "You fought hardest at the Blacksmith" / "19 Alliance dead" (the
        -- enemy's dead you took part in, never "your kills": Jan, 16 and 30 Nov)
        w.head = Fmt(L["You fought hardest %s##zone"], Text.ArathiAt(s.b))
        w.print = ns.Plural(s.dead, Dead(story).strip)
        if s.won then w.graphite = L["and you were there when we won"] end
    elseif k == "person" then
        -- "Kessa claimed the Farm" / "11:47"
        local the = BASES[s.b] and BASES[s.b].the or ""
        if s.verb == "a" then
            w.head = Fmt(L["%1$s assaulted %2$s##base"], name, the)
        elseif s.verb == "d" then
            w.head = Fmt(L["%1$s defended %2$s##base"], name, the)
        else
            w.head = Fmt(L["%1$s claimed %2$s##base"], name, the)
        end
        w.print = Clock(s.t)
    elseif k == "did" then
        -- "You claimed the Farm" / "3:12"
        local the = BASES[s.b] and BASES[s.b].the or ""
        if s.verb == "a" then
            w.head = Fmt(L["You assaulted %s##base"], the)
        elseif s.verb == "d" then
            w.head = Fmt(L["You defended %s##base"], the)
        else
            w.head = Fmt(L["You claimed %s##base"], the)
        end
        w.print = Clock(s.t)
        w.graphite = Outcome(story, s, s.b, "strip")
    end
    return w
end

--------------------------------------------------------------------------
-- The tooltips (the ledger: one fact a line, figures)
--------------------------------------------------------------------------

-- A base's ring: its name; the dead and your blows there, your deaths, and
-- "There when we won" where the hardest strip says so.
function Text.ArathiRingTip(story, b, hardest)
    local base = story.bases[b]
    local lines = {}
    if base.dead > 0 then
        if #base.blows > 0 then
            lines[#lines + 1] = ns.Plural(base.dead, Dead(story).blows, base.dead, #base.blows)
        else
            lines[#lines + 1] = ns.Plural(base.dead, Dead(story).here)
        end
    end
    if #base.deaths > 0 then lines[#lines + 1] = ns.Plural(#base.deaths, L["Died here once|Died here %d times##plural"]) end
    if hardest and hardest.b == b and hardest.won then lines[#lines + 1] = Text.ARATHI.won end
    return BASES[b].name, lines
end

-- Your fights at a base: "Your fights at the Blacksmith" / "9 fights, 2 min
-- in all" / their clocks.
function Text.ArathiStainTip(story, b)
    local base = story.bases[b]
    local secs, clocks = 0, {}
    for _, f in ipairs(base.fights) do
        secs = secs + (f.dur or 0)
        clocks[#clocks + 1] = Clock(f.t)
    end
    local lines = {
        Fmt(L["%1$s, %2$s in all##fights and time"], ns.Plural(#base.fights, L["%d fight|%d fights##plural"]),
            Format.Duration(secs)),
        Format.List(clocks, { max = 6, shown = 5 }),
    }
    return Fmt(L["Your fights %s##zone"], BASES[b].at), lines
end

-- A death's cross: the killer (whole name) as the title; when and where;
-- how many were against you; a diary person's line.
function Text.ArathiCrossTip(d, b, story)
    local title = d.killer or Text.ARATHI.byTheirs
    local lines = { ClockAt(d.t, b, story, d.road) }
    if (d.n or 0) > 0 then lines[#lines + 1] = ns.Plural(d.n, L["%d against you|%d against you##plural"]) end
    return title, lines
end

-- A killing blow's skull: the victim; when and where; who had killed you
-- before it.
function Text.ArathiSkullTip(story, blow, b)
    if not blow.who then return Text.ARATHI.blowTheirs, { ClockAt(blow.t, b, story, blow.road) } end
    local lines = { Fmt(L["You killed them at %1$s %2$s##zone"], Clock(blow.t),
        Text.ArathiPlace(story, b, blow.road, blow.t)) }
    local before = {}
    for _, d in ipairs(Mine(story)) do
        if d.killer == blow.who and d.t < blow.t then before[#before + 1] = Clock(d.t) end
    end
    if #before > 0 then lines[#lines + 1] = Fmt(L["They had killed you at %s"], Format.List(before)) end
    return blow.who, lines
end

-- A road stretch's own stop (Jan, 30 Nov 2026): the road as its title;
-- how often you pushed along it; your fights on it, their time and clocks; your
-- deaths there; the enemy's dead.
function Text.ArathiRoadTip(story, st)
    local title
    if st.a == st.b then
        -- "Near the Farm": you left it and came back (the place's phrase,
        -- its first letter up by the reader's language)
        title = Text.Capital(Form(st.a, "near") or "")
    else
        -- "On the road between the Defiler’s Den and the Farm"
        title = Fmt(L["On the road between %1$s and %2$s##arathi road tip"], Form(st.a, "pair") or "",
            Form(st.b, "pair") or "")
    end
    local lines = {}
    local n = #(st.rides or {})
    if n > 0 then
        if st.a == st.b then
            -- "You pushed out and back 3 times"
            lines[#lines + 1] = ns.Plural(n,
                L["You pushed out and back once|You pushed out and back %d times##arathi road##plural"])
        else
            -- "You pushed this way 4 times" (either way)
            lines[#lines + 1] = ns.Plural(n,
                L["You pushed this way once|You pushed this way %d times##arathi road##plural"])
        end
    end
    if #st.fights > 0 then
        local secs, clocks = 0, {}
        for _, f in ipairs(st.fights) do
            secs = secs + (f.dur or 0)
            clocks[#clocks + 1] = Clock(f.t)
        end
        lines[#lines + 1] = Fmt(L["%1$s, %2$s in all##fights and time"],
            ns.Plural(#st.fights, L["%d fight|%d fights##plural"]), Format.Duration(secs))
        lines[#lines + 1] = Format.List(clocks, { max = 6, shown = 5 })
    end
    if #st.deaths > 0 then
        -- "Died on the way 2 times" (as a base's "Died here 6 times")
        lines[#lines + 1] = ns.Plural(#st.deaths, L["Died on the way once|Died on the way %d times##arathi road##plural"])
    end
    if st.dead > 0 then lines[#lines + 1] = ns.Plural(st.dead, Dead(story).here) end
    if st.inferred then
        -- A quiet last line, lower case as "the game names no one": the
        -- hall end was worked out from your deaths, not read.
        lines[#lines + 1] = L["from your hall, as near as the diary can tell##arathi road"]
    end
    return title, lines
end

-- The tally: "19 Alliance dead here" / "the game names no one".
function Text.ArathiTallyTip(story, n)
    return ns.Plural(n, Dead(story).here), { Text.ARATHI.unseen }
end

-- What one pennant saw: a line a moment, "while you were there".
local SEEN = {
    claim = { who = L["%1$s claimed it at %2$s##arathi"], us = L["We claimed it at %s"], them = L["They claimed it at %s"] },
    assault = { who = L["%1$s assaulted it at %2$s##arathi"], us = L["We assaulted it at %s"],
        them = L["They assaulted it at %s"] },
    defended = { who = L["%1$s defended it at %2$s##arathi"], us = L["We defended it at %s"],
        them = L["They defended it at %s"] },
    taken = { us = L["It became ours at %s"], them = L["It fell to them at %s"] },
}
function Text.ArathiSeenTip(story, b, lines)
    local out = {}
    for _, l in ipairs(lines) do
        local w = SEEN[l.kind]
        if w then
            local name = type(l.who) == "string" and First(l.who) or nil
            if name and w.who then
                out[#out + 1] = Fmt(w.who, name, Clock(l.t))
            else
                out[#out + 1] = Fmt(l.side == story.faction and w.us or w.them, Clock(l.t))
            end
        end
    end
    out[#out + 1] = Text.ARATHI.there
    return BASES[b].name, out
end

-- What you did at a base, a pennant's: each thing, and how it ended under
-- it (Jan, 30 Nov 2026).
local DID = { c = L["You claimed it at %s"], a = L["You assaulted it at %s"], d = L["You defended it at %s"] }
function Text.ArathiDidTip(story, b, list)
    local out = {}
    for _, x in ipairs(list) do
        out[#out + 1] = Fmt(DID[x.verb] or DID.c, Clock(x.t))
        out[#out + 1] = Outcome(story, x, b, "tip")
    end
    return BASES[b].name, out
end

-- A strip's tooltip (§3): the whole name, then the facts.
function Text.ArathiStripTip(s, story)
    local lines = {}
    if s.kind == "friend" or s.kind == "nemesis" then
        lines[1] = Fmt(L["Killed you %s"], Format.Times(s.count))
        for _, d in ipairs(s.deaths or {}) do lines[#lines + 1] = ClockAt(d.t, d.b, story, d.road) end
        local all = #(Mine(story))
        if (s.there or 0) > 0 then
            lines[#lines + 1] = ns.Plural(s.there,
                L["There for %1$d of your %2$d deaths|There for %1$d of your %2$d deaths##plural"], s.there, all)
        end
        if s.kind == "nemesis" then lines[#lines + 1] = Text.ARATHI.never end
        return s.name, lines
    elseif s.kind == "revenge" then
        lines[1] = Fmt(L["You killed them at %1$s %2$s##zone"], Clock(s.t), Text.ArathiPlace(story, s.b, s.road, s.t))
        local before, after = {}, {}
        for _, d in ipairs(Mine(story)) do
            if d.killer == s.name then
                if d.t < s.t then before[#before + 1] = Clock(d.t) else after[#after + 1] = Clock(d.t) end
            end
        end
        if #before > 0 then lines[#lines + 1] = Fmt(L["They had killed you at %s"], Format.List(before)) end
        if #after > 0 then lines[#lines + 1] = Fmt(L["They killed you again at %s"], Format.List(after)) end
        return s.name, lines
    elseif s.kind == "hardest" then
        return Text.ArathiRingTip(story, s.b, s)
    elseif s.kind == "road" then
        local st = StretchOf(story, s.road)
        if st then
            local _, tip = Text.ArathiRoadTip(story, st)
            return Text.ArathiStrip(s, story).head or "", tip
        end
    elseif s.kind == "fell" then
        -- "Lumber Mill" / "Died here 7 times" / their clocks
        local clocks = {}
        for _, d in ipairs(s.deaths or {}) do clocks[#clocks + 1] = Clock(d.t) end
        lines[1] = ns.Plural(s.count, L["Died here once|Died here %d times##plural"])
        lines[2] = Format.List(clocks, { max = 6, shown = 5 })
        return BASES[s.b] and BASES[s.b].name or ROAD, lines
    end
    local w = Text.ArathiStrip(s, story)
    if w.print then lines[1] = w.print end
    if s.kind == "did" then lines[#lines + 1] = Outcome(story, s, s.b, "tip") end
    return w.head or "", lines
end
