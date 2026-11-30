-- An Arathi Basin told by place, laid out (.claude/ui-proposal/arathi-page.md;
-- its mockup arathi-page-mockup.html, round 6 after Jan's pruning, is the
-- visual spec; the decisions in .claude/features/battlegrounds.md, "Arathi
-- Basin view"): where everything on the match's page goes, as a pure plan
-- the page (UI/Journey/Arathi.lua) draws and the tests
-- (tests/arathi_page.lua) check offline, as Core/MatchStoryPage.lua is
-- Warsong's.
--
-- The story is Core/ArathiStory.lua's (Story.Build): per base your fights,
-- deaths, blows, the enemy's dead you took part in, what you saw turn and
-- what you did; and the strips. Here it is put on the map:
--
--   map      the art (UI/Map/ArathiArt.lua) at MAP, 430 px from x 18, y 94
--   bases    per base, round its ring (the mockup's offsets, page px):
--            stain     your fights as the trail's rust, a blot a fight
--                      round the ring's lower left, sized by its seconds;
--                      one darkness for the base, from its seconds and
--                      deaths (Ink.FightScore's curve, the mockup's)
--            pennants  what you saw turn while you stood there, small and
--                      leaning at the ring's upper left: ours inked, theirs
--                      hollow; a claim or assault and the take that followed
--                      within `merge` s, one pennant
--            crosses   your deaths, a shallow arc under the ring
--            skulls    your killing blows, a row under the crosses; then
--            tally     the enemy's dead you took part in, a pencil tally
--            did       your own claims, assaults and defences: the ring
--                      re-inked and a large pennant planted on it for each
--                      (Jan, 30 Nov 2026: one pennant a thing you did), its
--                      `outcome` drawn in it (UI/Journey/Arathi.lua)
--            box       all of it with the ring and the name: what a strip
--                      keeps clear of
--   halls    the two halls (story.bases 6, 7; Jan, 30 Nov 2026: you rez
--            there) laid as a base is, with no pennants
--   roads    a road stretch you rode with both ends known: its marks (the
--            same rust, crosses and kills, smaller, no ring) on the drawn
--            road between its places, the shortest way over the roads'
--            graph (AP.Road), clear of every place's marks; round one
--            place, just under its marks (AP.Stretches)
--   strips   ArathiStory's (four at most), each at its kind's width,
--            pasted where the map has nothing of yours, as near its pin
--            as it can be, with a pencil leader to it (AP.Strips); a strip
--            of no base (a blow on a road) has no pin: it is pasted in the
--            margin, as clear of the map's marks as it can be, with no
--            leader (Jan, 30 Nov 2026: the map must not invent a place)
--
-- Coordinates are the right page's px from its top left (466 x 534), y
-- down; times are the story's (seconds after the gates).

local addonName, ns = ...

local AP = {}
ns.ArathiPage = AP

local floor, min, max, abs, sqrt, sin, cos, log, pi = math.floor, math.min, math.max, math.abs, math.sqrt, math.sin,
    math.cos, math.log, math.pi

AP.PAGE = { w = 466, h = 534 }

-- The map: the art's window (UI/Map/ArathiArt.lua's VIEW, art px 280..700,
-- 80..500) laid at `size` px from x, y. Jan in the client (16 Nov): the
-- page was crowded and the heading not important; the head is one small
-- line now and the map took its height, as wide as the page lets it.
AP.MAP = { x = 7, y = 56, size = 452 }

-- The bases' rings in the art's px (roads_snapped.json's pois, as
-- UI/Map/ArathiData.lua has them), in Matches.BASES' order.
AP.POIS = {
    { 376, 194 },  -- 1 Stables
    { 482, 296 },  -- 2 Blacksmith
    { 404, 373 },  -- 3 Lumber Mill
    { 574, 206 },  -- 4 Gold Mine
    { 560, 399 },  -- 5 Farm
}
-- The halls' (Trollbane Hall, the Defilers' Den), for what strips keep
-- clear of: their rings and names.
AP.HALLS = { { 302, 105, right = true }, { 664, 472, left = true } }

-- The head (Jan, 16 Nov: "make the heading way smaller, it is not
-- important"): one line in the hand, "Arathi Basin, won in 27 minutes",
-- its left x and middle y at `size` pt, no seal; the way back under it;
-- the corner stub's box, turned `turn` degrees, its word's and link's rows
-- (`wordY`, `linkY` down), Friz `word` / `link` pt, `pad` px in. No strip
-- is laid over `top`.
AP.HEAD = {
    title = { x = 22, y = 19, size = 17 },
    back = { x = 22, y = 39 },
    stub = { x = 368, y = 5, w = 90, h = 34, turn = 2.2, pad = 7, wordY = 11, word = 10, linkY = 24, link = 10 },
    top = 46,
}

-- The marks round a ring, px from its middle (the mockup's):
--   ring     its radius (the art's, 9 art px), and the hit round it
--   label    the name `off` px right of the ring, `size` pt, `h` px tall
--   stain    a fight's blot at `dist` px (plus up to `spread`) from the
--            ring's middle, `from`..`to` degrees round (y down: 90 is
--            under it), `drop` px lower; its radius `r0` + `perSec` a
--            second, at most `most`; darkness from seconds plus `death` s a
--            death, on the curve with knee `knee` and full `full` minutes
--   pennant  the first `x`, `y` from the ring (its pole's foot), each next
--            `step` px left and `rise` up, `most` at most; drawn at `scale`;
--            merged with the take that followed within `merge` s
--   cross    the arc's middle `y` under the ring, `step` px apart, bowing
--            `bow` px a step squared; `most` crosses at most
--   kills    the row `y` under the ring (and `bow` of the arc's bow): a
--            skull every `skull` px, `gap` px before the tally; the tally
--            at `tally` scale; `most` skulls at most
--   did      the first planted pennant's foot `x`, `y` from the ring,
--            `scale`; each next `step` px right, its foot `lift` px higher
--            (over the name's top); `most` at most, the last standing for
--            the rest
--   pad      round a base's box, what a strip keeps off
-- (the ring's radius and the name's offset and size are the art's px,
-- scaled with the map below)
local MARKS = {
    ring = { r = 9, hit = 11 },
    label = { off = 12, size = 12, h = 14 },
    stain = { dist = 9, spread = 6, from = 100, to = 250, drop = 2, r0 = 3.2, perSec = 0.28, most = 9, death = 20,
        knee = 0.25, full = 4 },
    pennant = { x = -11, y = -3, step = 9, rise = 1.5, most = 4, scale = 0.62, merge = 90, w = 10, h = 14 },
    cross = { y = 19, step = 8.4, bow = 0.35, most = 12, w = 8.2, h = 11 },
    kills = { y = 31, bow = 0.175, skull = 10, gap = 4, tally = 0.72, most = 6, h = 11 },
    did = { x = 6, y = -4, scale = 1, w = 11, h = 15, step = 10, lift = 4, most = 3 },
    pad = 3,
}
AP.MARKS = MARKS
do
    local k = AP.MAP.size / 420
    MARKS.ring.r, MARKS.label.off, MARKS.label.size = MARKS.ring.r * k, MARKS.label.off * k, MARKS.label.size * k
end

-- The strips: each kind's width; the margins `edge` px in from the page's
-- sides; tried every `step` px down from the head; `apart` px between two;
-- a place off the margins costs `inside` px of leader more; a leader
-- crossing another strip or base `cross` more (a name, its own base's
-- too, half that); the turns in degrees, by rank.
AP.STRIP = {
    w = { friend = 150, nemesis = 160, hardest = 160, revenge = 134, fell = 134, person = 134, did = 134, road = 160 },
    edge = 6, step = 4, apart = 6, inside = 120, cross = 400, foot = 6,
    turns = { -1.1, -0.7, 1.2, 0.9 },
    stop = 3,
}

local function Clamp(v, lo, hi) return v < lo and lo or (v > hi and hi or v) end

-- The tally's width at scale 1 (the mockup's: a gate of five is four
-- strokes `gap` apart and one across, `over` px past each end).
local TALLY = { gap = 2.5, over = 1.6, width = 1.3, apart = 3.5 }
AP.TALLY = TALLY
function AP.TallyWidth(n)
    local w = 0
    while n > 0 do
        local k = min(5, n)
        w = w + (k >= 5 and (2 * TALLY.over + 3 * TALLY.gap) or (TALLY.over + (k - 1) * TALLY.gap + TALLY.width))
            + (n > 5 and TALLY.apart or 0)
        n = n - k
    end
    return w
end

-- A point of the art on the page.
function AP.At(ax, ay)
    local M = AP.MAP
    local k = M.size / 420
    return M.x + (ax - 280) * k, M.y + (ay - 80) * k
end

-- A fight's darkness, 0..1, over seconds plus `death` s a death.
function AP.Score(seconds, deaths)
    local S = MARKS.stain
    local m = ((seconds or 0) + S.death * (deaths or 0)) / 60
    return Clamp(log(1 + m / S.knee) / log(1 + S.full / S.knee), 0, 1)
end

-- A small seeded run of numbers (Park-Miller), as the pen's.
local function Random(seed)
    local state = (floor(seed) % 2147483646) + 1
    return function()
        state = (state * 16807) % 2147483647
        return state / 2147483647
    end
end

-- Do boxes a and b meet (`pad` px apart counts)?
local function Meet(a, b, pad)
    pad = pad or 0
    return a.x < b.x + b.w + pad and b.x < a.x + a.w + pad and a.y < b.y + b.h + pad and b.y < a.y + a.h + pad
end
AP.Meet = Meet

local function Grow(box, x0, y0, x1, y1)
    box.x0, box.y0 = min(box.x0, x0), min(box.y0, y0)
    box.x1, box.y1 = max(box.x1, x1), max(box.y1, y1)
end

-- What you saw at a base, as pennants: a claim or an assault and the take
-- of the same side within `merge` s are one.
local function Pennants(seen)
    local P, out = MARKS.pennant, {}
    for _, l in ipairs(seen or {}) do
        local prev
        for _, s in ipairs(out) do
            if s.side == l.side and l.kind == "taken" and l.t - s.t1 <= P.merge then prev = s end
        end
        if prev then
            prev.lines[#prev.lines + 1] = l
            prev.t1 = l.t
        else
            out[#out + 1] = { side = l.side, t1 = l.t, lines = { l } }
        end
    end
    return out
end
AP.Pennants = Pennants

-- The page px of place `code` (a `where` code: 1-5 the bases, Matches.BASES'
-- order; 6, 7 the halls, AP.HALLS' order), and its art px; nil for 0 or
-- an unknown code.
function AP.PlaceAt(code)
    local p = AP.POIS[code] or AP.HALLS[(code or 0) - #AP.POIS]
    if not p or not code or code < 1 then return nil end
    local x, y = AP.At(p[1], p[2])
    return x, y, p[1], p[2]
end

-- A place's marks round x, y into `o` (crosses, skulls, tally, stain) and
-- the box `box` (x0, y0, x1, y1) grown round them: the rust of your fights
-- (blots round S's angles, `drop` px lower), your deaths in an arc `C.y`
-- under it, your kills in a row `K.y` under that. `place` a story Place.
local function LayMarks(o, place, x, y, seed, S, C, K, box)
    if #place.fights > 0 then
        local rand = Random(seed + #place.fights)
        local secs = 0
        for _, f in ipairs(place.fights) do secs = secs + (f.dur or 0) end
        local st = { F = AP.Score(secs, #place.deaths), secs = secs, blots = {} }
        local n = #place.fights
        local sx, sy = 0, 0
        for i, f in ipairs(place.fights) do
            local ang = (S.from + (i - 1) * ((S.to - S.from) / max(1, n - 1)) + (rand() - 0.5) * 20) * pi / 180
            local dist = S.dist + rand() * S.spread
            local bx, by = x + cos(ang) * dist, y + S.drop + sin(ang) * dist * 0.8
            local r = min(S.most, S.r0 + (f.dur or 0) * S.perSec)
            st.blots[i] = { x = bx, y = by, r = r }
            sx, sy = sx + bx, sy + by
            Grow(box, bx - r, by - r, bx + r, by + r)
        end
        st.x, st.y = sx / n, sy / n
        o.stain = st
    end

    local nd = min(#place.deaths, C.most)
    for i = 1, nd do
        local u = (i - 1) - (nd - 1) / 2
        local cx, cy = x + u * C.step, y + C.y + u * u * C.bow
        o.crosses[i] = { x = cx, y = cy, d = place.deaths[i] }
        Grow(box, cx - C.w / 2, cy - C.h / 2, cx + C.w / 2, cy + C.h / 2)
    end

    local nb = min(#place.blows, K.most)
    local tw = place.dead > 0 and AP.TallyWidth(place.dead) * K.tally or 0
    if nb > 0 or place.dead > 0 then
        local w = nb * K.skull + ((nb > 0 and place.dead > 0) and K.gap or 0) + tw
        local x0 = x - w / 2 + 2
        local half = max(0, nd - 1) / 2
        -- (no deaths there: the kills come up into the crosses' row)
        local ky = y + (nd > 0 and K.y or C.y) + half * half * K.bow
        for i = 1, nb do
            o.skulls[i] = { x = x0 + (i - 1) * K.skull + 3, y = ky, blow = place.blows[i] }
        end
        if place.dead > 0 then
            o.tally = { x = x0 + nb * K.skull + (nb > 0 and K.gap or 0), y = ky, w = tw, n = place.dead }
        end
        Grow(box, x0 - 3, ky - K.h / 2, x0 + w + 3, ky + K.h / 2)
    end
end

local function Boxed(box)
    local p = MARKS.pad
    return { x = box.x0 - p, y = box.y0 - p, w = box.x1 - box.x0 + 2 * p, h = box.y1 - box.y0 + 2 * p }
end

-- Every base's and hall's marks laid round its ring: { b, key, hall, x, y,
-- label { x, y, w, box }, stain { F, secs, blots { { x, y, r } }, x, y } or
-- nil, pennants { { x, yb, ours, lines } }, crosses { { x, y, d } }, skulls
-- { { x, y, blow } }, tally { x, y, w, n } or nil, did { { x, yb, verb,
-- outcome, list } } or nil (a pennant a thing you did; the last holds the
-- rest past `most`), box { x, y, w, h } }. The halls (story.bases 6 and 7,
-- Jan, 30 Nov 2026: you rez there) have the same marks, no pennants: no
-- line turns a hall. `labelWidth(b)` measures a place's name; a hall's
-- name lies to its ring's right or left (AP.HALLS). `story.faction` is
-- your side (ours: pennants of that side inked). A place with no position
-- (a code past the halls) is left out.
function AP.Bases(story, labelWidth)
    local out = {}
    local R, LB, P, D = MARKS.ring, MARKS.label, MARKS.pennant, MARKS.did
    for b, base in ipairs(story.bases) do
        local x, y = AP.PlaceAt(b)
        if x then
            local o = { b = b, key = base.key, hall = base.hall, x = x, y = y, crosses = {}, skulls = {}, pennants = {} }
            local lw = labelWidth and labelWidth(b) or 60
            local h = base.hall and AP.HALLS[b - #AP.POIS]
            local lx = (h and h.left) and x - LB.off - lw or x + LB.off
            o.label = { x = lx, y = y, w = lw, box = { x = lx, y = y - LB.h / 2, w = lw, h = LB.h } }
            local box = { x0 = x - R.hit, y0 = y - R.hit, x1 = x + R.hit, y1 = y + R.hit }
            Grow(box, lx, y - LB.h / 2, lx + lw, y + LB.h / 2)

            LayMarks(o, base, x, y, b * 977, MARKS.stain, MARKS.cross, MARKS.kills, box)

            -- What you saw turn there.
            for i, s in ipairs(Pennants(base.seen)) do
                if i > P.most then break end
                local px, yb = x + P.x - (i - 1) * P.step, y + P.y - (i - 1) * P.rise
                o.pennants[i] = { x = px, yb = yb, ours = s.side == story.faction, lines = s.lines }
                Grow(box, px - 4, yb - P.h * P.scale - 4, px + P.w * P.scale + 4, yb + 1)
            end

            -- What you did: a planted pennant each, in time order.
            if #base.did > 0 then
                o.did = {}
                for i, d in ipairs(base.did) do
                    local k = min(i, D.most)
                    local p = o.did[k]
                    if p then
                        p.list[#p.list + 1] = d
                    else
                        local px, yb = x + D.x + (k - 1) * D.step, y + D.y - (k > 1 and D.lift or 0)
                        o.did[k] = { x = px, yb = yb, verb = d.verb, outcome = d.outcome, at = d.at, list = { d } }
                        Grow(box, px - 2, yb - D.h, px + D.w, yb + 3)
                    end
                end
            end

            o.box = Boxed(box)
            out[b] = o
        end
    end
    return out
end

--------------------------------------------------------------------------
-- The roads between places (Jan, 30 Nov 2026)
--------------------------------------------------------------------------

-- A road stretch's marks: the same rust, crosses and kills as a base's,
-- smaller and with no ring, at a point of the drawn road between its two
-- places (AP.Road), the first of `at` (fractions of the way, from its
-- middle out) where they meet no place's marks nor a stretch laid before;
-- where none is clear on the road itself, beside it, `aside` px either side
-- in turn (Farm to Den is short and both ends are busy).
-- Round one place (left it and came back): just under that place's marks,
-- `round` px, else just over them. No route, no footprint (Jan's prunes).
-- A stretch with an unknown end has no place: left out.
local ROADM = {
    stain = { dist = 3, spread = 3, from = 150, to = 390, drop = -1, r0 = 2.6, perSec = 0.2, most = 6 },
    cross = { y = 9, step = 8, bow = 0.25, most = 6, w = 8.2, h = 11 },
    kills = { y = 20, bow = 0.12, skull = 10, gap = 4, tally = 0.72, most = 4, h = 11 },
    hit = { w = 16, h = 14 },
    at = { 0.5, 0.42, 0.58, 0.34, 0.66, 0.26, 0.74, 0.18, 0.82, 0.1, 0.9 },
    aside = { 0, 9, -9, 18, -18, 27, -27, 36, -36 },
    round = 6,
}
AP.ROADM = ROADM

-- The drawn roads as a graph: vertices where the polylines' points are
-- (points within half a px are one: the roads meet at their ends), each
-- road's points joined in order, and a loose end joined to the nearest
-- point of another road within `join` px. Built once per roads table.
local graphs = setmetatable({}, { __mode = "k" })
local JOIN = 6
local function Graph(roads)
    local g = graphs[roads]
    if g then return g end
    local id, pts, adj, line = {}, {}, {}, {}
    local function V(x, y, r)
        local k = floor(x * 2 + 0.5) .. ":" .. floor(y * 2 + 0.5)
        local i = id[k]
        if not i then
            i = #pts + 1
            id[k], pts[i], adj[i], line[i] = i, { x, y }, {}, r
        end
        return i
    end
    local function Edge(a, b)
        if a == b then return end
        local d = sqrt((pts[a][1] - pts[b][1]) ^ 2 + (pts[a][2] - pts[b][2]) ^ 2)
        adj[a][#adj[a] + 1] = { b, d }
        adj[b][#adj[b] + 1] = { a, d }
    end
    local ends = {}
    for r, road in ipairs(roads) do
        local prev
        for j = 1, #road - 1, 2 do
            local v = V(road[j], road[j + 1], r)
            if prev then Edge(prev, v) end
            if j == 1 or j >= #road - 2 then ends[#ends + 1] = v end
            prev = v
        end
    end
    for _, v in ipairs(ends) do
        if #adj[v] <= 1 then
            local best, bd
            for i, p in ipairs(pts) do
                if line[i] ~= line[v] then
                    local d = sqrt((p[1] - pts[v][1]) ^ 2 + (p[2] - pts[v][2]) ^ 2)
                    if d <= JOIN and (not bd or d < bd) then best, bd = i, d end
                end
            end
            if best then Edge(v, best) end
        end
    end
    g = { pts = pts, adj = adj, paths = {} }
    graphs[roads] = g
    return g
end

local function NearestPoint(g, ax, ay)
    local best, bd
    for i, p in ipairs(g.pts) do
        local d = (p[1] - ax) ^ 2 + (p[2] - ay) ^ 2
        if not bd or d < bd then best, bd = i, d end
    end
    return best
end

-- The way along the drawn roads from place `a` to place `b` (where codes),
-- as art points { { x, y } ... } from a's ring to b's: the shortest over
-- the graph (Dijkstra), each end joined to its place's nearest road point.
-- Nil where either has no position or no road joins them. Kept per pair.
function AP.Road(roads, a, b)
    if not roads or a == b then return nil end
    local g = Graph(roads)
    local key = min(a, b) .. ":" .. max(a, b)
    local hit = g.paths[key]
    if hit ~= nil then
        if not hit then return nil end
        if a > b then
            local rev = {}
            for i = #hit, 1, -1 do rev[#rev + 1] = hit[i] end
            return rev
        end
        return hit
    end
    local lo, hi = min(a, b), max(a, b)
    local _, _, ax, ay = AP.PlaceAt(lo)
    local _, _, bx, by = AP.PlaceAt(hi)
    local path = false
    if ax and bx and #g.pts > 0 then
        local s, t = NearestPoint(g, ax, ay), NearestPoint(g, bx, by)
        local dist, prev, done = { [s] = 0 }, {}, {}
        while true do
            local u, du
            for v, d in pairs(dist) do
                if not done[v] and (not du or d < du) then u, du = v, d end
            end
            if not u or u == t then break end
            done[u] = true
            for _, e in ipairs(g.adj[u]) do
                local v, w = e[1], e[2]
                if not done[v] and (not dist[v] or du + w < dist[v]) then dist[v], prev[v] = du + w, u end
            end
        end
        if dist[t] then
            local rev, v = {}, t
            while v do
                rev[#rev + 1] = g.pts[v]
                v = prev[v]
            end
            path = { { ax, ay } }
            for i = #rev, 1, -1 do path[#path + 1] = rev[i] end
            path[#path + 1] = { bx, by }
        end
    end
    g.paths[key] = path
    if not path then return nil end
    return AP.Road(roads, a, b)
end

-- The point `f` of the way along art points `path`, on the page, and the
-- way's direction there (a unit step, page px).
local function Along(path, f)
    local total = 0
    for i = 2, #path do total = total + sqrt((path[i][1] - path[i - 1][1]) ^ 2 + (path[i][2] - path[i - 1][2]) ^ 2) end
    local want, run = total * f, 0
    for i = 2, #path do
        local dx, dy = path[i][1] - path[i - 1][1], path[i][2] - path[i - 1][2]
        local d = sqrt(dx * dx + dy * dy)
        if run + d >= want and d > 0 then
            local u = (want - run) / d
            local x, y = AP.At(path[i - 1][1] + dx * u, path[i - 1][2] + dy * u)
            return x, y, dx / d, dy / d
        end
        run = run + d
    end
    local p = path[#path]
    local x, y = AP.At(p[1], p[2])
    return x, y, 1, 0
end

-- Whether a stretch has anything to mark.
local function Marked(st)
    return #st.fights + #st.deaths + #st.blows + st.dead > 0
end

-- Every road stretch's marks: { key, st, a, b, round, x, y (the cluster's
-- middle), stain, crosses, skulls, tally, box } like a base's (AP.Bases),
-- for the stretches with both ends known and something to mark, laid
-- clear of `bases` (AP.Bases') and the halls' boxes `halls`. `roads` the
-- drawn roads (UI/Map/ArathiData.lua's, in art px); without them a road
-- between two places lies at the straight line's points.
function AP.Stretches(story, bases, roads, halls)
    local out = {}
    local blocks = {}
    for _, b in pairs(bases) do blocks[#blocks + 1] = b.box end
    for _, h in ipairs(halls or {}) do blocks[#blocks + 1] = h end
    local function Clear(box)
        for _, bl in ipairs(blocks) do if Meet(box, bl) then return false end end
        for _, q in ipairs(out) do if Meet(box, q.box, 2) then return false end end
        return true
    end
    local function Lay(st, x, y, seed)
        local o = { key = st.key, st = st, a = st.a, b = st.b, x = x, y = y, crosses = {}, skulls = {} }
        local H = ROADM.hit
        local box = { x0 = x - H.w / 2, y0 = y - H.h / 2, x1 = x + H.w / 2, y1 = y + H.h / 2 }
        LayMarks(o, st, x, y, seed, ROADM.stain, ROADM.cross, ROADM.kills, box)
        o.box = Boxed(box)
        return o
    end
    for i, st in ipairs(story.stretches or {}) do
        if st.a and st.b and st.a > 0 and st.b > 0 and Marked(st) then
            local seed = 4099 + i * 131 + st.a * 17 + st.b
            local laid
            if st.a == st.b then
                -- Round a place: under its marks, else over them.
                local base = bases[st.a]
                if base then
                    local bb = base.box
                    local o = Lay(st, base.x, 0, seed)
                    local up = o.y - o.box.y
                    o = Lay(st, base.x, bb.y + bb.h + ROADM.round + up, seed)
                    if not Clear(o.box) then
                        local down = o.box.y + o.box.h - o.y
                        o = Lay(st, base.x, bb.y - ROADM.round - down, seed)
                    end
                    if Clear(o.box) then laid = o end
                end
                if laid then laid.round = true end
            else
                local path = AP.Road(roads, st.a, st.b)
                if not path then
                    local _, _, ax, ay = AP.PlaceAt(st.a)
                    local _, _, bx, by = AP.PlaceAt(st.b)
                    path = ax and bx and { { ax, ay }, { bx, by } } or nil
                end
                for _, off in ipairs(path and ROADM.aside or {}) do
                    for _, f in ipairs(ROADM.at) do
                        local x, y, ux, uy = Along(path, f)
                        local o = Lay(st, x - uy * off, y + ux * off, seed)
                        if Clear(o.box) then laid = o break end
                    end
                    if laid then break end
                end
            end
            if laid then out[#out + 1] = laid end
        end
    end
    return out
end

-- The halls' rings and names, as boxes a strip keeps off (`labelWidth(i)`
-- measures hall i's name).
function AP.Halls(labelWidth)
    local out = {}
    local LB = MARKS.label
    for i, h in ipairs(AP.HALLS) do
        local x, y = AP.At(h[1], h[2])
        local w = labelWidth and labelWidth(i) or 80
        local x0 = h.left and x - 10 - w or x - 8
        local x1 = h.left and x + 8 or x + 10 + w
        out[i] = { x = x0, y = y - LB.h / 2 - 2, w = x1 - x0, h = LB.h + 4 }
    end
    return out
end

--------------------------------------------------------------------------
-- The strips
--------------------------------------------------------------------------

-- Where strip `s` is pinned on the laid bases: x, y and how far short of
-- it its leader stops. A person who killed you: their crosses there (the
-- nemesis, as the mockup, the ring); where you fell: the crosses of those
-- deaths; revenge: its skull; the rest: the ring. A strip on a road
-- stretch (`road`, its key; a friend's whose deaths were on one) is pinned
-- the same way to that stretch's marks (`stretches`, AP.Stretches'), the
-- road strip to their middle. A strip of no base and no laid stretch has
-- no pin: nil.
local function StretchOf(s, stretches)
    local key = s.road
    if not key and s.deaths and (s.b or 0) == 0 then
        for _, d in ipairs(s.deaths) do key = d.road or key end
    end
    if not key then return nil end
    for _, q in ipairs(stretches or {}) do if q.key == key then return q end end
end

function AP.Pin(s, bases, stretches)
    local base = s.b and s.b > 0 and bases[s.b] or StretchOf(s, stretches)
    if not base then return nil end
    local ring = base.b and MARKS.ring.r + 2 or 6
    if s.kind == "road" then return base.x, base.y, ring end
    if (s.kind == "friend" or s.kind == "fell") and s.deaths then
        local sx, sy, n = 0, 0, 0
        for _, c in ipairs(base.crosses) do
            for _, d in ipairs(s.deaths) do
                if c.d == d then sx, sy, n = sx + c.x, sy + c.y, n + 1 end
            end
        end
        if n > 0 then return sx / n, sy / n, 6 end
    elseif s.kind == "revenge" then
        for _, k in ipairs(base.skulls) do
            if k.blow and k.blow.t == s.t then return k.x, k.y, 6 end
        end
    end
    return base.x, base.y, ring
end


-- Where a leader leaves box `b` for the point x, y: its top or foot (held
-- `inset` px in from the ends), or its side where the point is beside it.
local function From(b, x, y)
    local inset = 10
    if y >= b.y and y <= b.y + b.h then
        return (x < b.x + b.w / 2) and b.x or b.x + b.w, Clamp(y, b.y + 4, b.y + b.h - 4)
    end
    return Clamp(x, b.x + inset, b.x + b.w - inset), y < b.y and b.y or b.y + b.h
end

-- Does the segment from a to b cross box `r`?
local function Crosses(ax, ay, bx, by, r)
    local n = 12
    for i = 1, n - 1 do
        local t = i / n
        local x, y = ax + (bx - ax) * t, ay + (by - ay) * t
        if x > r.x and x < r.x + r.w and y > r.y and y < r.y + r.h then return true end
    end
    return false
end

-- The leader from box `b` to x, y, stopping `stop` px short: a slight bow
-- of flat points (x, y, ...) and its end.
function AP.Leader(b, x, y, stop, n)
    local fx, fy = From(b, x, y)
    local d = sqrt((x - fx) ^ 2 + (y - fy) ^ 2)
    if d < 1 then d = 1 end
    local ex, ey = x - (x - fx) / d * stop, y - (y - fy) / d * stop
    local pts = {}
    n = n or 12
    local dx, dy = ex - fx, ey - fy
    local len = sqrt(dx * dx + dy * dy)
    if len < 1e-6 then len = 1 end
    local bend = len * 0.06
    for i = 0, n do
        local t = i / n
        local k = sin(t * pi) * bend
        pts[#pts + 1] = fx + dx * t - dy / len * k
        pts[#pts + 1] = fy + dy * t + dx / len * k
    end
    return pts, ex, ey
end

-- The strips placed: `list` { { s, w, h } } in the story's order (rarest
-- first), on the laid `bases` (AP.Bases) with the halls' boxes `halls`.
-- Each goes where it meets nothing laid (the head, any base's marks and
-- name, the halls, the strips placed before it) on the page, the nearest
-- its pin, the page's margins first; a leader that would cross another
-- strip or a base not its own costs more. A strip with no pin (AP.Pin)
-- goes after the pinned ones, so it takes no place a pinned one wanted:
-- in the margins first, where it is farthest from every base's marks and
-- the strips already down, with no leader. A strip with nowhere to go is
-- left out. Returns, in the order placed, { { s, box { x, y, w, h, turn },
-- to { x, y, stop } and leader (flat points), ex, ey; or `free` true and
-- none of them } }.
-- The gap between boxes a and b, px (0 where they meet).
local function Gap(a, b)
    local dx = max(0, b.x - (a.x + a.w), a.x - (b.x + b.w))
    local dy = max(0, b.y - (a.y + a.h), a.y - (b.y + b.h))
    return sqrt(dx * dx + dy * dy)
end

function AP.Strips(list, bases, halls, stretches)
    local P, H, ST = AP.PAGE, AP.HEAD, AP.STRIP
    local placed, out = {}, {}
    local blocks = {}
    for _, b in pairs(bases) do blocks[#blocks + 1] = { box = b.box, b = b.b } end
    for _, h in ipairs(halls or {}) do blocks[#blocks + 1] = { box = h } end
    for _, q in ipairs(stretches or {}) do blocks[#blocks + 1] = { box = q.box, road = q.key } end
    -- (the pinned first, in rank; then the free; each keeps its rank's turn)
    local order = {}
    for k, item in ipairs(list) do
        local tx, ty, stop = AP.Pin(item.s, bases, stretches)
        order[#order + 1] = { k = k, item = item, tx = tx, ty = ty, stop = stop, free = not tx and true or nil }
    end
    table.sort(order, function(a, b)
        if (a.free or false) ~= (b.free or false) then return not a.free end
        return a.k < b.k
    end)
    for _, o in ipairs(order) do
        local s, w, h = o.item.s, o.item.w, o.item.h
        local tx, ty = o.tx, o.ty
        local best, bestCost
        local xs = { ST.edge, P.w - ST.edge - w }
        for x = ST.edge + 12, P.w - ST.edge - w - 12, 12 do xs[#xs + 1] = x end
        for xi, x in ipairs(xs) do
            for y = H.top + 2, P.h - ST.foot - h, ST.step do
                local box = { x = x, y = y, w = w, h = h }
                local ok = true
                for _, bl in ipairs(blocks) do
                    if Meet(box, bl.box) then ok = false break end
                end
                if ok then
                    for _, q in ipairs(placed) do
                        if Meet(box, q.box, ST.apart) then ok = false break end
                    end
                end
                if ok then
                    local cost = xi > 2 and ST.inside or 0
                    if o.free then
                        -- (as clear as it can be of everything laid: the
                        -- nearest base's marks or strip, the farther the
                        -- better)
                        local near = 1e9
                        for _, bl in ipairs(blocks) do near = min(near, Gap(box, bl.box)) end
                        for _, q in ipairs(placed) do near = min(near, Gap(box, q.box)) end
                        cost = cost - near
                    else
                        local fx, fy = From(box, tx, ty)
                        cost = cost + sqrt((tx - fx) ^ 2 + (ty - fy) ^ 2)
                        for _, q in ipairs(placed) do
                            if Crosses(fx, fy, tx, ty, q.box) then cost = cost + ST.cross end
                        end
                        for _, bl in ipairs(blocks) do
                            local own = (bl.b ~= nil and bl.b == s.b) or (bl.road ~= nil and bl.road == s.road)
                            if not own and Crosses(fx, fy, tx, ty, bl.box) then cost = cost + ST.cross end
                        end
                        -- (nor through a name, its own base's either)
                        for _, base in pairs(bases) do
                            if Crosses(fx, fy, tx, ty, base.label.box) then cost = cost + ST.cross / 2 end
                        end
                    end
                    if not bestCost or cost < bestCost then best, bestCost = box, cost end
                end
            end
        end
        if best then
            best.turn = ST.turns[o.k] or 0
            local q
            if o.free then
                q = { s = s, box = best, free = true }
            else
                local pts, ex, ey = AP.Leader(best, tx, ty, o.stop or ST.stop)
                q = { s = s, box = best, to = { x = tx, y = ty, stop = o.stop }, leader = pts, ex = ex, ey = ey }
            end
            placed[#placed + 1] = q
            out[#out + 1] = q
        end
    end
    return out
end
