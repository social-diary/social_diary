-- A watercolour wash over an area: grass, the valley floor, any broad
-- ground whose edge is an outline rather than a stroke's banks (water is
-- strokes, UI/Ink/Wash.lua). The arithmetic alone, on the wash's table
-- (ns.UI.InkWash, loaded first): Wash.Area.
--
-- An area is rings: closed outlines { x, y, x, y, ... } in sheet px, the
-- first its edge, the rest holes in it (the water the grass leaves to the
-- water's own wash), read even-odd. What it is made of:
--   fill     the whole area in one even colour, as the fewest quads that
--            tile it: the rings cut into horizontal bands at their corners,
--            each band's spans between the rings' edges, and a span carried
--            on down while the same two edges bound it, so a quad ends only
--            where one of its sides does. Edge to edge, no overlap, no
--            crack, read even-odd so a hole is paper
--   shade    where the ground meets its edge (the foot of the slopes round
--            a valley) the colour gathers: a band inside the edge, darker
--            at the edge and fading to nothing inside, its width and depth
--            wandering along it, over the fill (gradient strips, as the
--            wash's: `to` along the inner side). Round the holes, none: the
--            water has its own edge
--   edge     each ring's outline wanders a little (`bank`) before anything
--            is cut from it, so the fill and the shade share it and the
--            area is not a traced polygon; the fill's outline is then
--            simplified within `simplify` px, under the shade's darkest
--   grain    specks of the deep colour inside the fill, seeded
--
-- Primitives as the pen's (and the wash's: `to` on a gradient quad, `part`
-- the ring a shade strip lies along, 0 for the fill), `layer` 0 the fill,
-- 1 the shade, 2 the grain. Pure arithmetic over plain tables, no client
-- calls; tested off the client (tests/ink_area.lua).

local addonName, ns = ...

local Wash = ns.UI.InkWash

--------------------------------------------------------------------------
-- Tuning
--------------------------------------------------------------------------

-- The greens, { r, g, b }: a sap green that warms toward `grassAlt` and
-- deepens toward `grassDeep`.
Wash.COLOUR.grass = { 0.42, 0.54, 0.20 }
Wash.COLOUR.grassAlt = { 0.56, 0.58, 0.22 }
Wash.COLOUR.grassDeep = { 0.22, 0.33, 0.10 }

-- An area's look (any of it can be given again in Area's `look`):
--   step      px between an edge's points; `smooth` times Chaikin first
--   simplify  the fill's outline within this many px of the edge (none on
--             a soft area, whose feather must start where its fill ends)
--   bank      the edge's wander, `warp` { px, wave } and `tooth` { px, wave }
--   fill      the area's alpha
--   shade     the band inside the edge: `width` { lo, hi } px and `alpha`
--             { lo, hi } at the edge, each wandering over about `wave` px;
--             at most `bend` of a concave turn's radius wide, so it never
--             folds over itself; `hue` of the way toward the deep colour
--   grain     `per` specks to a square px, `size` { lo, hi } px across,
--             `alpha` { lo, hi }
--   cap       the most primitives in all: past it the step grows by at
--             least `growth`, `tries` times
local AREA = {
    step = 4.5, smooth = 1, simplify = 0.45,
    bank = { warp = { 0.9, 46 }, tooth = { 0.3, 6 } },
    fill = 0.30,
    shade = { width = { 4, 11 }, alpha = { 0.16, 0.34 }, wave = 70, bend = 0.8, hue = 0.7 },
    grain = { per = 0.0015, size = { 0.5, 1.1 }, alpha = { 0.10, 0.22 } },
    cap = 1400, growth = 1.35, tries = 4,
}
Wash.AREA = AREA

--------------------------------------------------------------------------
-- Small helpers
--------------------------------------------------------------------------

local sqrt, sin, abs, min, max, floor, pi = math.sqrt, math.sin, math.abs, math.min, math.max, math.floor, math.pi

local function Lerp(a, b, t) return a + (b - a) * t end
local function Clamp01(v) return v < 0 and 0 or (v > 1 and 1 or v) end
local function Toward(a, b, t) return { a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t, a[3] + (b[3] - a[3]) * t } end

local function Look(look)
    if not look then return AREA end
    local L = {}
    for k, v in pairs(AREA) do L[k] = v end
    for k, v in pairs(look) do L[k] = v end
    return L
end

-- A slow noise round a ring of `length` px, -1..1 about, meeting itself.
local function Noise(seed, wave, length)
    local rand = ns.UI.Pen.Random(seed)
    local p1, p2 = rand() * 2 * pi, rand() * 2 * pi
    local w1 = length / max(1, floor(length / wave + 0.5))
    local w2 = length / max(1, floor(length / (wave * 0.41) + 0.5))
    return function(s) return 0.65 * sin(2 * pi * s / w1 + p1) + 0.35 * sin(2 * pi * s / w2 + p2) end
end

-- Twice the signed area of a flat ring (above 0 when it runs clockwise on
-- the screen, y down).
local function Signed(ring)
    local s, n = 0, #ring / 2
    for i = 1, n do
        local j = i % n + 1
        s = s + ring[2 * i - 1] * ring[2 * j] - ring[2 * j - 1] * ring[2 * i]
    end
    return s
end

-- Whether x, y lies inside the rings, even-odd.
local function Inside(rings, x, y)
    local inside = false
    for _, ring in ipairs(rings) do
        local n = #ring / 2
        local j = n
        for i = 1, n do
            local xi, yi, xj, yj = ring[2 * i - 1], ring[2 * i], ring[2 * j - 1], ring[2 * j]
            if (yi > y) ~= (yj > y) and x < (xj - xi) * (y - yi) / (yj - yi) + xi then inside = not inside end
            j = i
        end
    end
    return inside
end
Wash.Inside = Inside

--------------------------------------------------------------------------
-- An edge
--------------------------------------------------------------------------

-- A closed ring smoothed (Chaikin, every corner cut) and a point every
-- `step` px round it: { { x, y, s }, ... } and its length.
local function Ring(ring, times, step)
    local pts = ring
    for _ = 1, times do
        local n = #pts / 2
        if n < 3 then break end
        local out = {}
        for i = 1, n do
            local j = i % n + 1
            local x1, y1, x2, y2 = pts[2 * i - 1], pts[2 * i], pts[2 * j - 1], pts[2 * j]
            out[#out + 1], out[#out + 2] = 0.75 * x1 + 0.25 * x2, 0.75 * y1 + 0.25 * y2
            out[#out + 1], out[#out + 2] = 0.25 * x1 + 0.75 * x2, 0.25 * y1 + 0.75 * y2
        end
        pts = out
    end
    local n = #pts / 2
    local lengths, total = {}, 0
    for i = 1, n do
        local j = i % n + 1
        lengths[i] = sqrt((pts[2 * j - 1] - pts[2 * i - 1]) ^ 2 + (pts[2 * j] - pts[2 * i]) ^ 2)
        total = total + lengths[i]
    end
    local P = {}
    if total <= 0 then return P, 0 end
    local count = max(3, floor(total / step + 0.5))
    local each = total / count
    local i, at = 1, 0
    for k = 0, count - 1 do
        local s = k * each
        while i < n and at + lengths[i] < s do at, i = at + lengths[i], i + 1 end
        local t = lengths[i] > 0 and Clamp01((s - at) / lengths[i]) or 0
        local j = i % n + 1
        P[#P + 1] = { x = Lerp(pts[2 * i - 1], pts[2 * j - 1], t), y = Lerp(pts[2 * i], pts[2 * j], t), s = s }
    end
    return P, total
end

-- Each point's normal pointing into the area (`into` 1: left of the way
-- the ring runs, y down; -1 right) and its mitre's stretch, at most 2.5.
local function Normals(P, into)
    local n, N = #P, {}
    local function Normal(a, b)
        local dx, dy = b.x - a.x, b.y - a.y
        local len = sqrt(dx * dx + dy * dy)
        if len < 1e-9 then return 0, -1 end
        return dy / len, -dx / len
    end
    for i = 1, n do
        local ax, ay = Normal(P[(i - 2) % n + 1], P[i])
        local bx, by = Normal(P[i], P[i % n + 1])
        local nx, ny = ax + bx, ay + by
        local len = sqrt(nx * nx + ny * ny)
        local k = 1
        if len < 1e-6 then nx, ny = bx, by else
            nx, ny = nx / len, ny / len
            k = min(1 / max(nx * bx + ny * by, 1e-3), 2.5)
        end
        N[i] = { nx = into * nx, ny = into * ny, k = k }
    end
    return N
end

-- RDP over a closed ring of { x, y } points: the flat ring kept within
-- `eps` of it.
local function Simplify(P, eps)
    local n = #P
    if n <= 4 then
        local flat = {}
        for _, p in ipairs(P) do flat[#flat + 1], flat[#flat + 2] = p.x, p.y end
        return flat
    end
    local keep = { [1] = true }
    -- Split at the point farthest from the first.
    local far, fk = -1, 1
    for k = 2, n do
        local d = (P[k].x - P[1].x) ^ 2 + (P[k].y - P[1].y) ^ 2
        if d > far then far, fk = d, k end
    end
    keep[fk] = true
    local function Run(a, b)
        -- a .. b, round the ring.
        local span = (b - a) % n
        if span < 2 then return end
        local ax, ay = P[a].x, P[a].y
        local bx, by = P[b].x, P[b].y
        local dx, dy = bx - ax, by - ay
        local len = sqrt(dx * dx + dy * dy)
        local most, mk = -1, nil
        for o = 1, span - 1 do
            local k = (a + o - 1) % n + 1
            local d
            if len < 1e-9 then d = sqrt((P[k].x - ax) ^ 2 + (P[k].y - ay) ^ 2)
            else d = abs((P[k].x - ax) * dy - (P[k].y - ay) * dx) / len end
            if d > most then most, mk = d, k end
        end
        if most > eps then
            keep[mk] = true
            Run(a, mk)
            Run(mk, b)
        end
    end
    Run(1, fk)
    Run(fk, 1)
    local flat = {}
    for k = 1, n do
        if keep[k] then flat[#flat + 1], flat[#flat + 2] = P[k].x, P[k].y end
    end
    return flat
end
Wash.Simplify = Simplify

--------------------------------------------------------------------------
-- The fill
--------------------------------------------------------------------------

-- The rings (flat, even-odd) as quads that tile them: bands between the
-- corners' heights, spans between edges, a span carried down while the
-- same two edges bound it. Each quad { x1, y1, ..., x4, y4 }: upper left,
-- upper right, lower right, lower left.
function Wash.Tile(rings)
    local edges = {}
    local ys = {}
    for _, ring in ipairs(rings) do
        local n = #ring / 2
        for i = 1, n do
            local j = i % n + 1
            local x1, y1, x2, y2 = ring[2 * i - 1], ring[2 * i], ring[2 * j - 1], ring[2 * j]
            ys[#ys + 1] = y1
            if y1 ~= y2 then
                if y1 > y2 then x1, y1, x2, y2 = x2, y2, x1, y1 end
                edges[#edges + 1] = { x1 = x1, y1 = y1, x2 = x2, y2 = y2, id = #edges + 1 }
            end
        end
    end
    table.sort(ys)
    local levels = {}
    for _, y in ipairs(ys) do
        if #levels == 0 or y > levels[#levels] + 1e-7 then levels[#levels + 1] = y end
    end
    table.sort(edges, function(a, b) return a.y1 < b.y1 end)
    local function X(e, y) return e.x1 + (e.x2 - e.x1) * (y - e.y1) / (e.y2 - e.y1) end
    local out, open = {}, {}
    local active, nextEdge = {}, 1
    local function Close(t, y)
        out[#out + 1] = { X(t.l, t.top), t.top, X(t.r, t.top), t.top, X(t.r, y), y, X(t.l, y), y }
    end
    for b = 1, #levels - 1 do
        local y0, y1 = levels[b], levels[b + 1]
        local mid = (y0 + y1) / 2
        -- Edges spanning this band.
        while nextEdge <= #edges and edges[nextEdge].y1 <= y0 + 1e-9 do
            active[#active + 1] = edges[nextEdge]
            nextEdge = nextEdge + 1
        end
        local live = {}
        for _, e in ipairs(active) do
            if e.y2 >= y1 - 1e-9 then live[#live + 1] = e end
        end
        active = live
        table.sort(live, function(a, c) return X(a, mid) < X(c, mid) end)
        local now = {}
        for k = 1, #live - 1, 2 do
            local l, r = live[k], live[k + 1]
            local key = l.id .. ":" .. r.id
            now[key] = open[key] or { l = l, r = r, top = y0 }
        end
        for key, t in pairs(open) do
            if not now[key] then Close(t, y0) end
        end
        open = now
    end
    for _, t in pairs(open) do Close(t, levels[#levels]) end
    -- Those with no area (a span pinched to a point) are dropped.
    local kept = {}
    for _, q in ipairs(out) do
        if abs(q[3] - q[1]) + abs(q[5] - q[7]) > 1e-6 and q[6] - q[2] > 1e-6 then kept[#kept + 1] = q end
    end
    return kept
end

--------------------------------------------------------------------------
-- The area
--------------------------------------------------------------------------

-- The wash over the area `rings` (see the head of this file), with `opts`:
--   colour   { r, g, b } (Wash.COLOUR.grass by default), `alt` and `deep`
--            the colours it warms and deepens toward (the grass's)
--   look     any of AREA's numbers given again
--   seed     the edge's wander, the shade's and the grain's
--   soft     a glaze: no shade, the edge feathered outward over the
--            shade's width from the fill's colour to nothing
--   cap      the most primitives in all
-- Returns its primitives in draw order (fill, shade, grain) and { count,
-- step, fill, shade, grain }.
function Wash.Area(rings, opts)
    opts = opts or {}
    local L = Look(opts.look)
    local colour = opts.colour or Wash.COLOUR.grass
    local alt = opts.alt or Wash.COLOUR.grassAlt
    local deep = opts.deep or Wash.COLOUR.grassDeep
    local seed = opts.seed or 1
    local cap = opts.cap or L.cap
    local result, info
    local step = L.step
    for _ = 1, L.tries do
        result = {}
        info = { count = 0, step = step, fill = 0, shade = 0, grain = 0 }
        -- Each ring laid out, wandering, its normals into the area.
        local laid, flats = {}, {}
        for r, ring in ipairs(rings) do
            local P, total = Ring(ring, L.smooth, step)
            if #P >= 3 then
                -- Into the area: inside the edge's ring, outside a hole's.
                local into = Signed(ring) > 0 and 1 or -1
                -- y down, a clockwise ring has its inside on its right.
                into = -into
                if r > 1 then into = -into end
                local N = Normals(P, into)
                local B = L.bank
                local NW = Noise(seed + r * 31 + 1, B.warp[2], total)
                local NT = Noise(seed + r * 31 + 2, B.tooth[2], total)
                for i, p in ipairs(P) do
                    -- Out of the area by the wander (into it when below 0).
                    local d = B.warp[1] * NW(p.s) + B.tooth[1] * NT(p.s)
                    p.x, p.y = p.x - N[i].nx * d, p.y - N[i].ny * d
                end
                N = Normals(P, into)
                laid[#laid + 1] = { P = P, N = N, total = total, hole = r > 1, part = r, into = into }
                -- A soft area's feather starts exactly where its fill ends,
                -- the same points: a simplified fill would leave slivers of
                -- paper (or of doubled colour) along it.
                flats[#flats + 1] = Simplify(P, opts.soft and 0 or L.simplify)
            end
        end
        -- The fill.
        local c = colour
        for _, q in ipairs(Wash.Tile(flats)) do
            result[#result + 1] = { k = "q", layer = 0, part = 0, x1 = q[1], y1 = q[2], x2 = q[3], y2 = q[4], x3 = q[5],
                y3 = q[6], x4 = q[7], y4 = q[8], r = c[1], g = c[2], b = c[3], a = L.fill }
            info.fill = info.fill + 1
        end
        -- The shade inside the edge (not round the holes); for a soft area
        -- (a glaze) a feather outside it instead, from the fill's own colour
        -- to nothing, so the glaze has no edge at all.
        local S = L.shade
        local soft = opts.soft
        for _, R in ipairs(laid) do
            if not R.hole then
                local P, n = R.P, #R.P
                local N = soft and Normals(P, -R.into) or R.N
                local bandSide = soft and -R.into or R.into
                local NW = Noise(seed + R.part * 31 + 5, S.wave, R.total)
                local NA = Noise(seed + R.part * 31 + 6, S.wave * 0.7, R.total)
                local NH = Noise(seed + R.part * 31 + 7, S.wave * 1.6, R.total)
                -- How wide the band may be at each point: a concave turn's
                -- radius bounds it.
                local width, alpha, tint = {}, {}, {}
                for i, p in ipairs(P) do
                    local a, b = P[(i - 2) % n + 1], P[i % n + 1]
                    local h1 = math.atan2(p.y - a.y, p.x - a.x)
                    local h2 = math.atan2(b.y - p.y, b.x - p.x)
                    local turn = (h2 - h1 + pi) % (2 * pi) - pi
                    local seg = (sqrt((p.x - a.x) ^ 2 + (p.y - a.y) ^ 2) + sqrt((b.x - p.x) ^ 2 + (b.y - p.y) ^ 2)) / 2
                    local w = Lerp(S.width[1], S.width[2], Clamp01(0.5 + 0.5 * NW(p.s)))
                    -- The band lies on the `into` side; y down, a turn > 0
                    -- is to the right: a turn toward the band's side is
                    -- concave there.
                    local toward = (turn > 0 and -1 or 1) == bandSide
                    if toward and abs(turn) > 1e-3 then w = min(w, S.bend * seg / abs(turn)) end
                    width[i] = w
                    if soft then
                        alpha[i], tint[i] = L.fill, colour
                    else
                        alpha[i] = Lerp(S.alpha[1], S.alpha[2], Clamp01(0.5 + 0.6 * NA(p.s)))
                        tint[i] = Toward(Toward(colour, alt, Clamp01(0.5 + 0.5 * NH(p.s))), deep, S.hue)
                    end
                end
                -- Ease the widths so a bound turn does not kink the band.
                local eased = {}
                for i = 1, n do
                    local m = width[i]
                    for d = -2, 2 do
                        local k = (i + d - 1) % n + 1
                        m = min(m, width[k] + abs(d) * step * 0.6)
                    end
                    eased[i] = m
                end
                for i = 1, n do
                    local j = i % n + 1
                    local function Inner(k)
                        local p, m = P[k], N[k]
                        return p.x + m.nx * m.k * eased[k], p.y + m.ny * m.k * eased[k]
                    end
                    local ix1, iy1 = Inner(i)
                    local ix2, iy2 = Inner(j)
                    -- Upper edge on the area's edge, lower inside it.
                    local q = { P[i].x, P[i].y, P[j].x, P[j].y, ix2, iy2, ix1, iy1 }
                    local area = (q[1] * q[4] - q[3] * q[2]) + (q[3] * q[6] - q[5] * q[4]) + (q[5] * q[8] - q[7] * q[6])
                        + (q[7] * q[2] - q[1] * q[8])
                    if abs(area) > 1e-3 then
                        if area < 0 then q = { P[j].x, P[j].y, P[i].x, P[i].y, ix1, iy1, ix2, iy2 } end
                        local tc = Toward(tint[i], tint[j], 0.5)
                        result[#result + 1] = { k = "q", layer = 1, part = R.part, x1 = q[1], y1 = q[2], x2 = q[3],
                            y2 = q[4], x3 = q[5], y3 = q[6], x4 = q[7], y4 = q[8], r = tc[1], g = tc[2], b = tc[3],
                            a = (alpha[i] + alpha[j]) / 2, to = { tc[1], tc[2], tc[3], 0 } }
                        info.shade = info.shade + 1
                    end
                end
            end
        end
        -- The grain, inside the fill.
        local G = L.grain
        local room = max(0, cap - #result)
        if G and room > 0 and #flats > 0 then
            local x0, y0, x1, y1 = math.huge, math.huge, -math.huge, -math.huge
            local edge = flats[1]
            for k = 1, #edge, 2 do
                x0, x1 = min(x0, edge[k]), max(x1, edge[k])
                y0, y1 = min(y0, edge[k + 1]), max(y1, edge[k + 1])
            end
            local area = abs(Signed(edge)) / 2
            for k = 2, #flats do area = area - abs(Signed(flats[k])) / 2 end
            local want = min(room, floor(max(0, area) * G.per + 0.5))
            local rand = ns.UI.Pen.Random(seed + 977)
            local tries = 0
            while info.grain < want and tries < want * 8 do
                tries = tries + 1
                local x, y = Lerp(x0, x1, rand()), Lerp(y0, y1, rand())
                if Inside(flats, x, y) then
                    local d = Lerp(G.size[1], G.size[2], rand())
                    result[#result + 1] = { k = "d", layer = 2, x = x, y = y, rx = d / 2, ry = d / 2 * (0.7 + 0.3 * rand()),
                        th = rand() * pi, r = deep[1], g = deep[2], b = deep[3], a = Lerp(G.alpha[1], G.alpha[2], rand()) }
                    info.grain = info.grain + 1
                end
            end
        end
        info.count = #result
        if info.count <= cap then break end
        step = step * max(L.growth, (info.count / cap) * 1.05)
    end
    return result, info
end
