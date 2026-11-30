-- An Arathi Basin match as the player remembers it (.claude/features/
-- battlegrounds.md, "Arathi Basin view"; the mockup .claude/ui-proposal/
-- arathi-page-mockup.html, its notes arathi-page.md, the strips' words
-- arathi-strips-copy.md). The record's Arathi substrate (Core/Matches.lua:
-- where, bases, acts, combat, deaths, against, fights, honour) read back by
-- base, from the player's side: what happened where they stood, never how
-- the match went. Pure: it reads the record and the diary, never the client.
--
--   bases[b]  per base (Matches.BASES: 1 Stables .. 5 Farm), and `roads`
--             for what happened at no base (kept, never drawn: Jan pruned
--             the roads' line, 16 Nov):
--     fights  { { t, dur } } your combat windows that began there
--     deaths  { { t, killer, against = { name... }, n } } yours; `n` how
--             many were in on it (the recap's players), killer a name
--     blows   { { t, who } } your killing blows (the meter's enemy deaths
--             whose recap names you), who the victim's name or nil
--     dead    the enemy's dead you took part in there (honour lines that
--             are kills, not the resource bonus: Kills below)
--     seen    { { t, kind, side, who } } the base turning while you stood
--             there: kind "claim", "assault", "taken", "defended"; side 0
--             Horde, 1 Alliance (who did it); who a name from the line
--     did     { { t, verb, outcome } } your own claims ("c"), assaults
--             ("a") and defences ("d"); a claim's or assault's outcome
--             "took" (the base turned ours after it), "lost" (they had it
--             back first) or nil (still contested at the end); `held` the
--             seconds a base you took stayed ours, nil to the end; its taking
--             is not in `seen` again (Jan, 30 Nov 2026: one pennant a
--             thing you did, how it ended in it)
--   strips    at most STRIP.most, rarest kind first (KINDS), one a person;
--             a strip at no base (`b` 0, a blow on the road) is pasted
--             without a pin (Jan, 30 Nov 2026)
--   blows     { found, board } your blows the meter found, the board's count
--   dead      the enemy's dead you took part in, in all
--
-- Every time is seconds after the gates opened.

local addonName, ns = ...

local Story = {}
ns.ArathiStory = Story

local Matches

-- The strips (arathi-strips-copy.md, Jan 16 Nov): a nemesis killed you
-- `nemesis` times or more; the hardest place has `hardest` of the enemy's
-- dead you took part in or more and more than half of your placed ones (a
-- blow of yours there no longer asked: Jan, 30 Nov 2026, the Blacksmith's
-- 22 with the one blow on a road); `fell` of your deaths at one base; revenge counts a blow on someone who had killed you
-- earlier, `soon` the seconds it still reads "N s after they killed you";
-- at most `most` strips a page.
Story.STRIP = { nemesis = 3, hardest = 10, fell = 3, soon = 60, most = 4 }

-- Honour lines: most are kills; the resource bonus comes as a bigger
-- amount now and then (13 Nov: six 80s among 1-3s, every 4-5 minutes). An
-- amount is a bonus when it is the match's largest and at least `bonus`
-- times its median. A guess until another match (another level) shows the
-- sizes.
Story.HONOUR = { bonus = 4 }

-- The kinds, rarest first (estimates until capture counts real matches).
Story.KINDS = {
    { kind = "friend", est = 0.05 },   -- a diary person killed you
    { kind = "nemesis", est = 0.15 },  -- one enemy, `nemesis` times or more, never got back
    { kind = "revenge", est = 0.3 },   -- you killed someone who had killed you
    -- (the hardest place just above where you fell: Jan, 30 Nov 2026)
    { kind = "hardest", est = 0.33 },  -- where most of the enemy's dead you were in on fell
    { kind = "fell", est = 0.35 },     -- you died `fell` times or more at one base
    { kind = "person", est = 0.4 },    -- a diary person did something at a base
    { kind = "road", est = 0.5 },      -- the road you kept pushing, fighting on it
    { kind = "did", est = 0.6 },       -- your own claim, assault or defence
}
local RANK = {}
for i, k in ipairs(Story.KINDS) do RANK[k.kind] = i end
Story.RANK = RANK

local VERB = { c = "claim", a = "assault", d = "defended" }

-- Does the record carry the Arathi substrate?
function Story.Has(match)
    Matches = Matches or ns.Matches
    if not match or match.map ~= Matches.ARATHI then return false end
    return (match.where and #match.where > 0) or (match.bases and #match.bases > 0) or false
end

-- When the gates opened, in seconds after startedAt.
local function Start(match)
    if match.t0 then return match.t0 end
    local ended = match.completeAt or match.endedAt
    if ended and match.duration and match.startedAt then
        return math.max(0, (ended - match.startedAt) - match.duration)
    end
    return 0
end

-- The base you stood at, at time t (the record's, after startedAt): 0 none.
local function Placer(match)
    local list = Matches.Wheres(match)
    return function(t)
        local b = 0
        for _, w in ipairs(list) do
            if w.t <= t then b = w.b else break end
        end
        return b
    end
end

-- The honour lines that are kills.
local function Kills(match)
    local list = Matches.Honours(match)
    local amounts = {}
    for _, h in ipairs(list) do if h.amount then amounts[#amounts + 1] = h.amount end end
    table.sort(amounts)
    local most = amounts[#amounts]
    local median = amounts[math.max(1, math.floor((#amounts + 1) / 2))]
    local bonus = most and median and most >= Story.HONOUR.bonus * median and most or nil
    local out = {}
    for _, h in ipairs(list) do
        if h.amount ~= bonus then out[#out + 1] = h end
    end
    return out
end

local function Place()
    return { fights = {}, deaths = {}, blows = {}, dead = 0, seen = {}, did = {} }
end

-- The roads between places (Jan, 30 Nov 2026: rezzing at the Den and
-- riding to the Farm, over and over, went unplaced). A span on no place
-- (`where` 0) lies on the road from the place before it to the place after
-- it. Your own hall is a place since capture learns it (Matches.HALLS);
-- before that, and where it went unread, the hall is worked out: a road
-- span that begins within `after` s of one of your deaths, or that a death
-- of yours cuts, and runs on `ride` s or more after it, is the ride from
-- your hall (you came back to life there). `inferred` says so.
Story.ROAD = { after = 45, ride = 25, rides = 3, busy = 2 }

-- The road stretches of a match: a function from a time (the record's,
-- after startedAt) to its stretch or nil, and the list of stretches, one
-- an unordered pair of places { key, a, b, from, to (the first ride's
-- direction), rides { { t, dur, from, to } }, inferred }; places are
-- `where` codes, 0 unknown (before the first place, after the last).
local function Stretches(match, deathsRaw)
    local list = Matches.Wheres(match)
    local hall = match.faction and Matches.HallCode(match.faction) or nil
    local R = Story.ROAD
    local spans = {}
    for i, w in ipairs(list) do
        if w.b == 0 then
            local from = list[i - 1] and list[i - 1].b or 0
            local to = list[i + 1] and list[i + 1].b or 0
            local ts, te = w.t, list[i + 1] and list[i + 1].t or math.huge
            -- (a death of yours just before it, or inside it: the rest of
            -- it is the ride from your hall)
            local cut
            for _, dt in ipairs(deathsRaw) do
                if (dt <= ts and ts - dt <= R.after) or (dt > ts and dt < te) then
                    if not cut or dt > cut then cut = dt end
                end
            end
            if hall and from ~= hall and cut and te - math.max(cut, ts) >= R.ride then
                if cut > ts then spans[#spans + 1] = { ts = ts, te = cut + 1, from = from, to = to } end
                spans[#spans + 1] = { ts = math.max(cut + 1, ts), te = te, from = hall, to = to, inferred = true }
            else
                spans[#spans + 1] = { ts = ts, te = te, from = from, to = to }
            end
        end
    end
    local byKey, out = {}, {}
    for _, sp in ipairs(spans) do
        local a, b = math.min(sp.from, sp.to), math.max(sp.from, sp.to)
        local key = "road:" .. a .. ":" .. b
        local st = byKey[key]
        if not st then
            st = Place()
            st.key, st.a, st.b, st.from, st.to, st.rides, st.road = key, a, b, sp.from, sp.to, {}, true
            byKey[key] = st
            out[#out + 1] = st
        end
        st.rides[#st.rides + 1] = { t = sp.ts, dur = sp.te == math.huge and nil or sp.te - sp.ts, from = sp.from, to = sp.to }
        st.inferred = st.inferred or sp.inferred
        sp.stretch = st
    end
    return function(t)
        for _, sp in ipairs(spans) do
            if t >= sp.ts and t < sp.te then return sp.stretch end
        end
    end, out
end

-- The story of a match, or nil (Story.Has). opts.own is the user's name.
function Story.Build(match, opts)
    Matches = Matches or ns.Matches
    if not Story.Has(match) then return nil end
    opts = opts or {}
    local t0 = Start(match)
    local At = Placer(match)
    local function Name(ref)
        if ref == nil or ref == "" then return nil end
        if ref == "0" then return opts.own or true end
        return Matches.RefName(match, ref)
    end
    -- (a match still open has no duration yet: it runs to the last thing
    -- recorded, as Warsong's story does, Core/MatchStory.lua)
    local last = 0
    local function Seen(list)
        for _, x in ipairs(list) do last = math.max(last, (x.t or 0) - t0) end
    end
    Seen(Matches.Combats(match)); Seen(Matches.Wheres(match)); Seen(Matches.BaseStates(match))
    Seen(Matches.Acts(match)); Seen(Matches.Honours(match))
    for _, at in ipairs(match.deaths or {}) do last = math.max(last, Matches.Rel(match, at) - t0) end
    local story = { match = match, t0 = t0, T = math.max(match.duration or 0, last, 1), roads = Place(),
        bases = {}, won = Matches.Won(match), faction = match.faction }
    for b, base in ipairs(Matches.BASES) do
        story.bases[b] = Place()
        story.bases[b].key = base.key
    end
    -- (the halls after the bases: their codes, Matches.HallCode)
    for i, h in ipairs(Matches.HALLS) do
        local b = #Matches.BASES + i
        story.bases[b] = Place()
        story.bases[b].key, story.bases[b].hall = h.key, true
    end
    local deathsRaw = {}
    for _, at in ipairs(match.deaths or {}) do deathsRaw[#deathsRaw + 1] = Matches.Rel(match, at) end
    local StretchAt
    StretchAt, story.stretches = Stretches(match, deathsRaw)
    -- A place's marks: a base or hall, else the road stretch you were on
    -- (its `key` as the third return), else `roads` (nowhere known).
    local function Where(t)
        local b = At(t)
        if b > 0 and story.bases[b] then return story.bases[b], b end
        local st = StretchAt(t)
        if st then return st, 0, st.key end
        return story.roads, 0
    end

    for _, c in ipairs(Matches.Combats(match)) do
        local p = Where(c.t)
        p.fights[#p.fights + 1] = { t = c.t - t0, dur = c.dur }
    end

    -- Your deaths: the record's own (PLAYER_DEAD's recap).
    local mine = {}
    for i, at in ipairs(match.deaths or {}) do
        local t = Matches.Rel(match, at)
        local killer = Matches.Killer(match, i)
        local against = {}
        for ref in ((match.against and match.against[i]) or ""):gmatch("[^,]+") do
            local n = Name(ref)
            if n then against[#against + 1] = n end
        end
        local p, b, road = Where(t)
        local d = { t = t - t0, killer = killer, against = against,
            n = math.max(#against, killer and 1 or 0), b = b, road = road }
        p.deaths[#p.deaths + 1] = d
        mine[#mine + 1] = d
    end

    local blows = {}
    for _, x in ipairs(Matches.Blows(match)) do
        local p, b, road = Where(x.t)
        local blow = { t = x.t - t0, who = Name(x.who), b = b, road = road }
        p.blows[#p.blows + 1] = blow
        blows[#blows + 1] = blow
    end
    local board
    for _, s in ipairs(match.players or {}) do
        local p = Matches.Unpack(s)
        if p.guid and p.guid == match.me then board = p.kb end
    end
    story.blows = { found = #blows, board = board }

    local dead = 0
    for _, h in ipairs(Kills(match)) do
        if h.t <= t0 + story.T + 5 then
            local p = Where(h.t)
            p.dead = p.dead + 1
            dead = dead + 1
        end
    end
    story.dead = dead

    -- Bases turning while you stood there; who did it from the lines.
    local acts = Matches.Acts(match)
    local function Actor(b, verb, t)
        for _, a in ipairs(acts) do
            if a.b == b and a.verb == verb and math.abs(a.t - t) <= 3 then return Name(a.who) end
        end
    end
    -- How your claim or assault at base `b`, time `t`, ended: the base's
    -- first change after it that is not your side's own contesting. States
    -- (Matches.BaseStates): 1/2 held by Alliance/Horde, 3/4 contested by
    -- Alliance/Horde.
    local ours = match.faction == 1 and 1 or 2
    local ourAssault = match.faction == 1 and 3 or 4
    -- A base you took is then held until its next change that is not ours
    -- (`held` seconds), or to the end (nil): the flip always comes a
    -- minute after the banner, so its clock says nothing (Jan, 30 Nov 2026).
    local function Outcome(b, t)
        local list = Matches.BaseStates(match)
        for i, e in ipairs(list) do
            if e.b == b and e.t > t - 3 and e.state ~= ourAssault and e.state ~= 0 then
                if e.state ~= ours then return "lost", e.t end
                for j = i + 1, #list do
                    local f = list[j]
                    if f.b == b and f.state ~= ours then return "took", e.t, f.t - e.t end
                end
                return "took", e.t, nil
            end
        end
    end

    local prev = {}
    for _, e in ipairs(Matches.BaseStates(match)) do
        local was = prev[e.b]
        prev[e.b] = e.state
        if was and was ~= e.state and (At(e.t) == e.b or At(e.t - 1) == e.b) then
            local kind, side, who
            if e.state == 3 or e.state == 4 then
                kind = was == 0 and "claim" or "assault"
                side = e.state == 3 and 1 or 0
                who = Actor(e.b, kind == "claim" and "c" or "a", e.t)
            elseif e.state == 1 or e.state == 2 then
                local holder = e.state == 1 and 1 or 0
                local by = (was == 3 and 1) or (was == 4 and 0) or nil
                -- An assault the holder beat off is a defence; anything
                -- else that ends with a new holder is a taking.
                kind = (by ~= nil and by ~= holder) and "defended" or "taken"
                side = holder
                if kind == "defended" then who = Actor(e.b, "d", e.t) end
            end
            if kind then
                local seen = story.bases[e.b].seen
                seen[#seen + 1] = { t = e.t - t0, kind = kind, side = side, who = who }
            end
        end
    end

    -- Your own claims, assaults and defences (the lines that name you).
    local did = {}
    for _, a in ipairs(acts) do
        if a.who == "0" and VERB[a.verb] and story.bases[a.b] then
            local x = { t = a.t - t0, verb = a.verb, b = a.b }
            if a.verb ~= "d" then x.outcome, x.at, x.held = Outcome(a.b, a.t) end
            local list = story.bases[a.b].did
            list[#list + 1] = x
            did[#did + 1] = x
        end
    end

    -- Your own claims and assaults, and the takings that were theirs, are
    -- the pennants of what you did, not of what you saw.
    for _, base in ipairs(story.bases) do
        local keep = {}
        for _, e in ipairs(base.seen) do
            local yours = (e.kind == "claim" or e.kind == "assault") and e.who ~= nil and e.who == (opts.own or true)
            for _, x in ipairs(base.did) do
                if e.kind == "taken" and x.at and e.t == x.at - t0 then yours = true end
            end
            if not yours then keep[#keep + 1] = e end
        end
        base.seen = keep
    end

    story.strips = Story.Strips(story, match, mine, blows, did, acts, Name)
    return story
end

-- The base most of a list's moments were at (the latest wins a tie); 0 none.
local function Most(list)
    local n, best, bestN, bestT = {}, 0, 0, -1
    for _, x in ipairs(list) do
        if x.b and x.b > 0 then
            n[x.b] = (n[x.b] or 0) + 1
            if n[x.b] > bestN or (n[x.b] == bestN and x.t > bestT) then best, bestN, bestT = x.b, n[x.b], x.t end
        end
    end
    return best
end

function Story.Strips(story, match, mine, blows, did, acts, Name)
    local S = Story.STRIP
    local names = Matches.DiaryNames()
    local function Who(name) return name and Matches.Who({ name = name }, names) or nil end
    local cands = {}
    local function Add(s)
        s.rank = RANK[s.kind]
        cands[#cands + 1] = s
    end

    -- Who killed you, by name.
    local by, order = {}, {}
    for _, d in ipairs(mine) do
        if d.killer then
            local k = Matches.Key(d.killer)
            if not by[k] then by[k] = { name = d.killer, deaths = {} } order[#order + 1] = k end
            local list = by[k].deaths
            list[#list + 1] = d
        end
    end
    local nemesis
    local blown = {}
    for _, x in ipairs(blows) do if x.who then blown[Matches.Key(x.who)] = true end end
    for _, k in ipairs(order) do
        local e = by[k]
        local guid = Who(e.name)
        local there = 0
        for _, d in ipairs(mine) do
            local was = d.killer and Matches.Key(d.killer) == k
            for _, n in ipairs(d.against) do if Matches.Key(n) == k then was = true end end
            if was then there = there + 1 end
        end
        local last = e.deaths[#e.deaths]
        local s = { person = guid or k, guid = guid, name = e.name, deaths = e.deaths, count = #e.deaths,
            there = there, never = not blown[k], b = Most(e.deaths), t = last.t }
        if guid then
            s.kind = "friend"
            Add(s)
        elseif #e.deaths >= S.nemesis and s.never then
            -- One nemesis a page (as Warsong's): who killed you most, then
            -- who was there for more of your deaths. Someone you got back
            -- is revenge instead.
            if not nemesis or s.count > nemesis.count or (s.count == nemesis.count and s.there > nemesis.there) then
                nemesis = s
            end
        end
    end
    if nemesis then
        nemesis.kind = "nemesis"
        Add(nemesis)
    end

    -- Revenge: a blow on someone who had killed you before it.
    for _, x in ipairs(blows) do
        local k = x.who and Matches.Key(x.who)
        local e = k and by[k]
        if e then
            local lastKill, times = nil, 0
            for _, d in ipairs(e.deaths) do
                if d.t < x.t then lastKill, times = d, times + 1 end
            end
            if lastKill then
                Add({ kind = "revenge", person = Who(x.who) or k, guid = Who(x.who), name = x.who, t = x.t, b = x.b, road = x.road,
                    after = x.t - lastKill.t, soon = x.t - lastKill.t <= S.soon, times = times, death = lastKill })
            end
        end
    end

    -- Where you died `fell` times or more: the base with the most (the
    -- latest on a tie).
    local fellB, fellN, fellT = 0, 0, -1
    for b, p in ipairs(story.bases) do
        local n = #p.deaths
        local last = p.deaths[n]
        if n >= S.fell and (n > fellN or (n == fellN and last.t > fellT)) then fellB, fellN, fellT = b, n, last.t end
    end
    if fellB > 0 then
        Add({ kind = "fell", b = fellB, count = fellN, t = fellT, deaths = story.bases[fellB].deaths })
    end

    -- The road you kept riding (`rides` times or more) and fought or died
    -- on (`busy` or more): the busiest such stretch.
    local R = Story.ROAD
    local road, roadN = nil, 0
    for _, st in ipairs(story.stretches) do
        local busy = #st.fights + #st.deaths
        if st.a > 0 and st.b > 0 and st.a ~= st.b and #st.rides >= R.rides and busy >= R.busy and busy > roadN then
            road, roadN = st, busy
        end
    end
    if road then
        Add({ kind = "road", b = 0, road = road.key, from = road.from, to = road.to, rides = #road.rides,
            fights = #road.fights, deaths = road.deaths, inferred = road.inferred,
            t = road.rides[#road.rides].t - story.t0 })
    end

    -- A diary person seen at a base in the lines (either side).
    local seenPerson = {}
    for _, a in ipairs(acts) do
        local name = a.verb ~= "t" and a.who ~= "0" and Name(a.who)
        local guid = name and Who(name)
        if guid and not seenPerson[guid] then
            seenPerson[guid] = true
            Add({ kind = "person", person = guid, guid = guid, name = name, verb = a.verb, t = a.t - story.t0, b = a.b })
        end
    end

    -- Your first claim, assault or defence.
    if did[1] then
        Add({ kind = "did", t = did[1].t, b = did[1].b, verb = did[1].verb, count = #did, outcome = did[1].outcome,
            held = did[1].held })
    end

    -- Where most of your kills were.
    local placed, best, bestB = 0, 0, 0
    for b, p in ipairs(story.bases) do
        placed = placed + p.dead
        if p.dead > best then best, bestB = p.dead, b end
    end
    if bestB > 0 and best >= S.hardest and best * 2 > placed then
        local Placed = Placer(match)
        local endT = (match.duration and Start(match) + match.duration) or nil
        Add({ kind = "hardest", t = story.T, b = bestB, dead = best, blows = #story.bases[bestB].blows,
            won = story.won == true and endT ~= nil and Placed(endT) == bestB })
    end

    -- One a person (their rarest), then by rank, the latest first in a kind.
    table.sort(cands, function(a, b)
        if a.rank ~= b.rank then return a.rank < b.rank end
        return (a.t or 0) > (b.t or 0)
    end)
    local out, person = {}, {}
    for _, s in ipairs(cands) do
        if #out >= S.most then break end
        if not (s.person and person[s.person]) then
            if s.person then person[s.person] = true end
            out[#out + 1] = s
        end
    end
    story.candidates = cands
    return out
end
