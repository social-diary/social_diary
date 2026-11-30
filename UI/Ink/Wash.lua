-- A watercolour wash: water (and later grass, any broad ground) laid in
-- thin colour the way a brush lays it on paper, where the pen
-- (UI/Ink/Pen.lua) draws only lines. The arithmetic alone; what draws its
-- primitives is the surface it lies on (a plate's DrawPrim, the board's
-- Quad).
--
-- A waterway is painted as one brush stroke, not filled as a region: its
-- centre line with its half-width r at each point (a river, a lake's
-- length, a ring round an island), so what it costs goes with its length,
-- never with how ragged its banks are. (Filling the ground on a grid, as
-- InkBlot fills a stain, took 3000 to 8000 pieces for Arathi Basin's
-- water; as strokes it is about a thousand.)
--
-- It is painted once, wet, in colour that changes smoothly: no passes laid
-- one over another (16 Nov, the user: three stacked passes, each with its
-- rim, read as tubes inside tubes, coarse and mechanical). Every piece is
-- a gradient across the water (the client blends a texture's colour from
-- one edge to the other, SetGradient, and keeps doing so with its corners
-- moved), so one slice of river is four strips between five rails:
--
--      bank | halo | channel | halo | bank
--
--   bank     where a wash dries its pigment runs to the edge and dries
--            darker: a thin band at each bank, its width and darkness
--            wandering along it (`edge`), so the edge is drawn, not ruled,
--            and here and there nearly lets go
--   halo     just inside a dried edge the pigment has gone: a paler zone
--            (`body.halo`)
--   channel  the body of the water, deeper where it is wide and in slow
--            swells along it (`body`), deepest along a channel that
--            wanders off the middle (`body.channel`); its colour drifting
--            between two blues as a mixed wash does (`hue`)
--   banks    each wanders on its own slow noise and on the paper's tooth
--            (`bank`), so the water is not a tube
--   ends     a free end is rounded: the ribbon runs on past its last point,
--            narrowing as a half disc does, so the brush lifted in one piece
--   joins    a stroke that runs into another (`join`) stops exactly at the
--            other's bank; the other's dark edge opens across the mouth
--            (`mouth.open`) and the joining water's colour comes round to
--            the other's (`mouth.blend`), so two strokes read as one body
--            of water, never one laid over the other
--   grain    pigment settling in the paper's tooth: specks a hair darker,
--            more of them in the pooled edge (`grain`), seeded so a wash
--            speckles the same every time
--
-- A stroke is { x, y, r, x, y, r, ... } (px on the sheet; Wash.Place puts
-- art's strokes there), `closed` for a ring, `join` { start, end } where
-- it runs into another. Primitives as the pen's (ns.UI.Pen's quads
-- { k = "q", ... } and discs { k = "d", ... }), in draw order, with one
-- more field on a quad: `to` { r, g, b, a }, the colour along its lower
-- edge (lower left to lower right), r, g, b, a along its upper; a surface
-- lays it with Style.Gradient(texture, "VERTICAL", to, { r, g, b, a }).
-- `part` on a quad is the stroke it paints (its index in `strokes`).
-- The wash is `layer` 0, its grain 1. Pure arithmetic over plain tables,
-- no client calls; tested off the client (tests/ink_wash.lua). Its table
-- is ns.UI.InkWash.

local addonName, ns = ...

local Wash = {}
ns.UI.InkWash = Wash

--------------------------------------------------------------------------
-- Tuning
--------------------------------------------------------------------------

-- The colours a wash comes in, { r, g, b }: water a grey blue that turns
-- a little green over the paper, as a thin indigo does, drifting toward
-- `waterAlt` and deepening toward `waterDeep`.
Wash.COLOUR = {
    water = { 0.27, 0.43, 0.60 },
    waterAlt = { 0.24, 0.50, 0.50 },
    waterDeep = { 0.12, 0.22, 0.38 },
}

-- A wash's look (any of it can be given again in Build's `look`):
--   step     px between a stroke's points as drawn (coarser, at least
--            `growth` times a try and `tries` in all, while the pieces would
--            pass `cap`); `smooth` times Chaikin first
--   bank     each bank's wander, `warp` { px, wave }, and the paper's
--            tooth, `tooth` { px, wave }: a short, small one
--   edge     the pooled edge: `width` { lo, hi } px and `alpha` { lo, hi },
--            each wandering along the bank over about `wave` px, `dark`
--            of the way toward the deep colour; at most `most` of a bank's
--            half-width
--   body     the water inside: `alpha` { shallow, deep }, full depth where
--            the half-width reaches `deep` px, swelling `swell` of itself
--            over about `wave` px; the channel wanders `channel` of the
--            half-width off the middle over `channelWave` px; the halo is
--            `halo` paler than the channel; the deep water `deepen` of the
--            way toward the deep colour
--   hue      how far the colour drifts toward the other blue, over `wave`
--   ends     px between the points of a rounded end, at most
--   mouth    across a mouth the edge opens over `open` times the other
--            water's half-width each side of it; the joining water comes
--            round to the other's colour over `blend` times its own
--   thin     a slice narrower than this (px) is left out
--   miter    a joint stretches at most this times the half-width; `bend`:
--            a bank on the inside of a turn reaches at most this of its
--            radius, so it never folds over itself; `round`: the outside
--            of a sharp bend is swept in steps of at most this many px
--   grain    `per` specks to a square px, `size` { lo, hi } px across,
--            `alpha` { lo, hi }; `edge` times as many in the pooled edge
local WASH = {
    step = 3, smooth = 2, cap = 2200, growth = 1.35, tries = 4,
    bank = { warp = { 1.1, 34 }, tooth = { 0.35, 4.5 } },
    edge = { width = { 1.0, 2.3 }, alpha = { 0.45, 0.85 }, wave = 46, dark = 0.6, most = 0.4 },
    body = { alpha = { 0.26, 0.40 }, deep = 10, swell = 0.50, wave = 55, channel = 0.35, channelWave = 90,
        halo = 0.35, deepen = 0.35 },
    hue = { amount = 0.7, wave = 120 },
    ends = 2,
    mouth = { open = 0.5, blend = 2.5 },
    thin = 0.4, miter = 2.5, bend = 0.9, round = 2.5,
    grain = { per = 0.012, size = { 0.5, 1.1 }, alpha = { 0.10, 0.24 }, edge = 3 },
}
Wash.WASH = WASH

--------------------------------------------------------------------------
-- Small helpers
--------------------------------------------------------------------------

local sqrt, sin, cos, abs, min, max, floor, pi = math.sqrt, math.sin, math.cos, math.abs, math.min, math.max,
    math.floor, math.pi

local function Lerp(a, b, t) return a + (b - a) * t end
local function Toward(a, b, t) return { a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t, a[3] + (b[3] - a[3]) * t } end
local function Clamp01(v) return v < 0 and 0 or (v > 1 and 1 or v) end

-- `look` laid over WASH, a level deep.
local function Look(look)
    if not look then return WASH end
    local L = {}
    for k, v in pairs(WASH) do L[k] = v end
    for k, v in pairs(look) do L[k] = v end
    return L
end

-- A slow noise along a stroke, -1..1 about: two waves, `wave` px and a
-- shorter one, their phases by `seed`. On a ring each wave is made to fit
-- its length a whole number of times, so the noise meets itself.
local function Noise(seed, wave, length, closed)
    local rand = ns.UI.Pen.Random(seed)
    local p1, p2 = rand() * 2 * pi, rand() * 2 * pi
    local w1, w2 = wave, wave * 0.41
    if closed and length > 0 then
        w1 = length / max(1, floor(length / w1 + 0.5))
        w2 = length / max(1, floor(length / w2 + 0.5))
    end
    return function(s) return 0.65 * sin(2 * pi * s / w1 + p1) + 0.35 * sin(2 * pi * s / w2 + p2) end
end

-- Strokes from art pixels onto a sheet: each point at ox + x * scale,
-- oy + y * scale, its r scaled; `closed` and `join` kept.
function Wash.Place(strokes, ox, oy, scale)
    local out = {}
    for _, st in ipairs(strokes) do
        local p = { closed = st.closed, join = st.join }
        for k = 1, #st, 3 do
            p[k], p[k + 1], p[k + 2] = ox + st[k] * scale, oy + st[k + 1] * scale, st[k + 2] * scale
        end
        out[#out + 1] = p
    end
    return out
end

--------------------------------------------------------------------------
-- A stroke's path
--------------------------------------------------------------------------

-- Chaikin over x, y, r triples, `times` over; a ring's corners all cut, an
-- open stroke's ends kept.
local function Smooth(st, times, closed)
    for _ = 1, times do
        local n = #st / 3
        if n < 3 then return st end
        local out = {}
        local function Cut(a, b)
            for c = 0, 2 do out[#out + 1] = 0.75 * st[3 * a + c - 2] + 0.25 * st[3 * b + c - 2] end
            for c = 0, 2 do out[#out + 1] = 0.25 * st[3 * a + c - 2] + 0.75 * st[3 * b + c - 2] end
        end
        if not closed then for c = 1, 3 do out[c] = st[c] end end
        for i = 1, n - 1 do Cut(i, i + 1) end
        if closed then
            Cut(n, 1)
        else
            for c = 0, 2 do out[#out + 1] = st[3 * n + c - 2] end
        end
        st = out
    end
    return st
end

-- The stroke at a point every `step` px: { { x, y, r, s }, ... } (s the
-- length so far), its ends kept (a ring's last point not its first again),
-- and its whole length.
local function Resample(st, step, closed)
    local n = #st / 3
    local P = {}
    if n < 2 then return P, 0 end
    local function At(i) i = (i - 1) % n + 1; return st[3 * i - 2], st[3 * i - 1], st[3 * i] end
    local total, segs = 0, closed and n or n - 1
    local lengths = {}
    for i = 1, segs do
        local x1, y1 = At(i)
        local x2, y2 = At(i + 1)
        lengths[i] = sqrt((x2 - x1) ^ 2 + (y2 - y1) ^ 2)
        total = total + lengths[i]
    end
    if total <= 0 then return P, 0 end
    local count = max(closed and 3 or 1, floor(total / step + 0.5))
    local each = total / count
    local i, at = 1, 0
    for k = 0, closed and count - 1 or count do
        local s = k * each
        while i < segs and at + lengths[i] < s do at, i = at + lengths[i], i + 1 end
        local t = lengths[i] > 0 and min(1, max(0, (s - at) / lengths[i])) or 0
        local x1, y1, r1 = At(i)
        local x2, y2, r2 = At(i + 1)
        P[#P + 1] = { x = x1 + (x2 - x1) * t, y = y1 + (y2 - y1) * t, r = r1 + (r2 - r1) * t, s = s }
    end
    return P, total
end

-- A free end run on past its last point as a half disc: points `most` px
-- apart at most along its heading, each as wide as the disc is there, the
-- last with none. `first` the start (run on backwards, its s below 0).
local function Round(P, first, most)
    local n = #P
    local e, q = first and P[1] or P[n], first and P[2] or P[n - 1]
    local dx, dy = e.x - q.x, e.y - q.y
    local len = sqrt(dx * dx + dy * dy)
    if len < 1e-6 or e.r <= 0 then return end
    dx, dy = dx / len, dy / len
    local R = e.r
    local count = max(2, floor(R / most + 0.999))
    local added = {}
    for k = 1, count do
        -- Even in angle, so the half disc is round where it turns most.
        local a = (pi / 2) * k / count
        local d = R * sin(a)
        added[k] = { x = e.x + dx * d, y = e.y + dy * d, r = R * cos(a), s = first and e.s - d or e.s + d, cap = true }
    end
    if first then
        for k = 1, count do table.insert(P, 1, added[k]) end
    else
        for k = 1, count do P[#P + 1] = added[k] end
    end
end

-- Each point's mitre: the unit normal between its pieces (left of the way
-- it runs, y down) and how far to stretch along it, at most `miter`.
local function Mitres(P, closed, miter)
    local n, M = #P, {}
    local function Normal(a, b)
        local dx, dy = b.x - a.x, b.y - a.y
        local len = sqrt(dx * dx + dy * dy)
        if len < 1e-6 then return 0, -1 end
        return dy / len, -dx / len
    end
    for i = 1, n do
        local prev = (i > 1 or closed) and P[(i - 2) % n + 1] or nil
        local nxt = (i < n or closed) and P[i % n + 1] or nil
        local nx, ny, k
        if not prev then
            nx, ny = Normal(P[i], nxt); k = 1
        elseif not nxt then
            nx, ny = Normal(prev, P[i]); k = 1
        else
            local ax, ay = Normal(prev, P[i])
            local bx, by = Normal(P[i], nxt)
            nx, ny = ax + bx, ay + by
            local len = sqrt(nx * nx + ny * ny)
            if len < 1e-6 then
                nx, ny, k = bx, by, 1
            else
                nx, ny = nx / len, ny / len
                k = min(1 / max(nx * bx + ny * by, 1e-3), miter)
            end
        end
        M[i] = { nx = nx, ny = ny, k = k }
    end
    return M
end

--------------------------------------------------------------------------
-- A stroke's shape: its banks
--------------------------------------------------------------------------

-- The stroke `st` laid out: its points (rounded past its free ends), their
-- mitres, and each point's two banks, how far left and right (`left`,
-- `right`), wandering on their own noise. Then Bank(i, side) is a bank's
-- point (side 1 left, -1 right), unless a join has put it elsewhere.
local function Lay(st, L, step, seed)
    local closed = st.closed
    local P, total = Resample(Smooth(st, L.smooth, closed), step, closed)
    if #P < 2 then return nil end
    local join = (not closed) and st.join or {}
    if not closed then
        if not join[1] then Round(P, true, L.ends) end
        if not join[2] then Round(P, false, L.ends) end
    end
    local M = Mitres(P, closed, L.miter)
    local B = L.bank
    local NL, NR = Noise(seed + 1, B.warp[2], total, closed), Noise(seed + 2, B.warp[2], total, closed)
    local TL, TR = Noise(seed + 3, B.tooth[2], total, closed), Noise(seed + 4, B.tooth[2], total, closed)
    local left, right = {}, {}
    for i, p in ipairs(P) do
        -- The wander fades on a rounded end, so its tip stays closed.
        local fade = min(1, p.r / 2)
        left[i] = max(0, p.r + fade * (B.warp[1] * NL(p.s) + B.tooth[1] * TL(p.s)))
        right[i] = max(0, p.r + fade * (B.warp[1] * NR(p.s) + B.tooth[1] * TR(p.s)))
    end
    -- Where the stroke turns tighter than it is wide, the inside bank would
    -- fold over itself: hold it inside `bend` of the turn's radius there,
    -- and let the hold ease off over the points either side.
    local n = #P
    local hold = { [1] = {}, [-1] = {} }
    for i = 1, n do
        local a = (i > 1 or closed) and P[(i - 2) % n + 1]
        local b = (i < n or closed) and P[i % n + 1]
        if a and b then
            local h1 = math.atan2(P[i].y - a.y, P[i].x - a.x)
            local h2 = math.atan2(b.y - P[i].y, b.x - P[i].x)
            local turn = (h2 - h1 + pi) % (2 * pi) - pi
            local seg = (sqrt((P[i].x - a.x) ^ 2 + (P[i].y - a.y) ^ 2) + sqrt((b.x - P[i].x) ^ 2 + (b.y - P[i].y) ^ 2)) / 2
            if abs(turn) > 1e-3 then
                -- y down: a turn > 0 is to the right, so the right bank is inside.
                local inside = turn > 0 and -1 or 1
                hold[inside][i] = L.bend * seg / abs(turn)
            end
        end
    end
    for _, side in ipairs({ 1, -1 }) do
        local width = side > 0 and left or right
        local most = {}
        for i = 1, n do
            local m = math.huge
            for d = -2, 2 do
                local k = closed and ((i + d - 1) % n + 1) or (i + d)
                local hd = hold[side][k]
                if hd then m = min(m, hd + abs(d) * L.step * 0.5) end
            end
            most[i] = m
        end
        for i = 1, n do width[i] = min(width[i], most[i]) end
    end
    -- A round join where the stroke bends sharply: the point fanned out
    -- into copies whose outer bank sweeps the arc round it (no more than
    -- `round` px apart), the inner bank held at its mitre, so the outside
    -- of a bend is round water, not cut off by one long step.
    local at = {}
    do
        local P2, M2, l2, r2 = {}, {}, {}, {}
        local function Normal(a, b)
            local dx, dy = b.x - a.x, b.y - a.y
            local len = sqrt(dx * dx + dy * dy)
            if len < 1e-6 then return nil end
            return dy / len, -dx / len
        end
        for i = 1, n do
            local p, m = P[i], M[i]
            local a = (i > 1 or closed) and P[(i - 2) % n + 1]
            local b = (i < n or closed) and P[i % n + 1]
            local ax, ay, bx, by
            if a and b then
                ax, ay = Normal(a, p)
                bx, by = Normal(p, b)
            end
            local fanned = false
            if ax and bx then
                local turn = math.atan2(ax * by - ay * bx, ax * bx + ay * by)
                -- y down: turning right (turn > 0) leaves the left bank outside.
                local out = turn > 0 and 1 or -1
                local wo = out > 0 and left[i] or right[i]
                local count = floor(wo * abs(turn) / L.round)
                if count >= 1 then
                    fanned = true
                    local wi = out > 0 and right[i] or left[i]
                    local ix, iy = p.x - out * m.nx * m.k * wi, p.y - out * m.ny * m.k * wi
                    local a0 = math.atan2(ay, ax)
                    for c = 0, count + 1 do
                        local t = c / (count + 1)
                        local ang = a0 + turn * t
                        local nx, ny = cos(ang), sin(ang)
                        local k = #P2 + 1
                        P2[k] = { x = p.x, y = p.y, r = p.r, s = p.s + (t - 0.5) * 1e-3, cap = p.cap }
                        M2[k], l2[k], r2[k] = { nx = nx, ny = ny, k = 1 }, left[i], right[i]
                        local ox, oy = p.x + out * nx * wo, p.y + out * ny * wo
                        at[k] = { [out] = { ox, oy }, [-out] = { ix, iy } }
                    end
                end
            end
            if not fanned then
                local k = #P2 + 1
                P2[k], M2[k], l2[k], r2[k] = p, m, left[i], right[i]
            end
        end
        P, M, left, right = P2, M2, l2, r2
    end
    local S = { P = P, M = M, left = left, right = right, total = total, closed = closed, join = join,
        seed = seed, at = at, open = { [1] = {}, [-1] = {} } }
    -- Read off S when asked: a join cuts its arrays back.
    function S.Bank(i, side)
        local o = S.at[i]
        if o then return o[side][1], o[side][2] end
        local p, m = S.P[i], S.M[i]
        local d = side > 0 and S.left[i] or S.right[i]
        return p.x + side * m.nx * m.k * d, p.y + side * m.ny * m.k * d
    end
    return S
end

-- The point of P nearest x, y: its index and how far.
local function Nearest(S, x, y)
    local best, far = 1, math.huge
    for i, p in ipairs(S.P) do
        local d = (p.x - x) ^ 2 + (p.y - y) ^ 2
        if d < far then best, far = i, d end
    end
    return best, sqrt(far)
end

-- Which side of the host's point h the point x, y lies on (1 left, -1
-- right), and how far out along the normal.
local function Side(H, h, x, y)
    local p, m = H.P[h], H.M[h]
    local d = (x - p.x) * m.nx + (y - p.y) * m.ny
    return d >= 0 and 1 or -1, abs(d)
end

-- The host bank's point nearest x, y, on `side`: its index.
local function NearestBank(H, side, x, y)
    local best, far = 1, math.huge
    for i = 1, #H.P do
        local bx, by = H.Bank(i, side)
        local d = (bx - x) ^ 2 + (by - y) ^ 2
        if d < far then best, far = i, d end
    end
    return best
end

-- Stroke S's end `e` (1 its start, 2 its end) where it joins the nearest
-- of the others: cut back to the first point outside that water, then one
-- slice more whose two corners are the host's bank points nearest its own
-- banks, so it meets the bank and covers none of the host's water. The
-- host's edge is opened across the mouth (H.open), and S's water told
-- whose colour to come round to (S.into).
local function Join(S, e, all, L)
    local P = S.P
    local E = e == 1 and P[1] or P[#P]
    local H, far = nil, math.huge
    for _, other in ipairs(all) do
        if other ~= S then
            local _, d = Nearest(other, E.x, E.y)
            if d < far then H, far = other, d end
        end
    end
    if not H then return end
    -- Walk in from the end to the first point outside the host's water.
    local n = #P
    local order = {}
    for k = 1, n do order[k] = e == 1 and k or n + 1 - k end
    local cut
    for _, i in ipairs(order) do
        local h = Nearest(H, P[i].x, P[i].y)
        local side, d = Side(H, h, P[i].x, P[i].y)
        local width = side > 0 and H.left[h] or H.right[h]
        if d > width * H.M[h].k + 0.5 then cut = i; break end
    end
    if not cut then return end
    local R = max(1, P[cut].r)
    -- The slice that meets the bank, onto the cut point's side of it.
    local p = P[cut]
    local h = Nearest(H, p.x, p.y)
    local side = Side(H, h, p.x, p.y)
    local lx, ly = S.Bank(cut, 1)
    local rx, ry = S.Bank(cut, -1)
    -- Each of S's banks carried on the way S runs till it meets the host's
    -- bank (so the bank goes on without a jump), else the nearest point.
    local q = P[e == 1 and math.max(1, cut - 1) or math.min(n, cut + 1)]
    local dx, dy = q.x - p.x, q.y - p.y
    local len = sqrt(dx * dx + dy * dy)
    if len > 1e-6 then dx, dy = dx / len, dy / len end
    local function Meet(x, y)
        local m0 = #H.P
        local best, bt, bi, bu = nil, math.huge, nil, nil
        for i = 1, H.closed and m0 or m0 - 1 do
            local i2 = i % m0 + 1
            local x1, y1 = H.Bank(i, side)
            local x2, y2 = H.Bank(i2, side)
            local ex, ey = x2 - x1, y2 - y1
            local den = dx * ey - dy * ex
            if abs(den) > 1e-9 then
                local t = ((x1 - x) * ey - (y1 - y) * ex) / den
                local u = ((x1 - x) * dy - (y1 - y) * dx) / den
                if t >= 0 and u >= 0 and u <= 1 and t < bt then best, bt, bi, bu = true, t, i, u end
            end
        end
        if best and bt < 4 * R + 6 then
            local i2 = bi % #H.P + 1
            local x1, y1 = H.Bank(bi, side)
            local x2, y2 = H.Bank(i2, side)
            return bu < 0.5 and bi or i2, x1 + (x2 - x1) * bu, y1 + (y2 - y1) * bu, bi, bu
        end
        local i = NearestBank(H, side, x, y)
        local bx, by = H.Bank(i, side)
        return i, bx, by
    end
    local hl, blx, bly, hlSeg, hlU = Meet(lx, ly)
    local hr, brx, bry, hrSeg, hrU = Meet(rx, ry)
    local mid = { x = (blx + brx) / 2, y = (bly + bry) / 2, r = p.r }
    mid.s = p.s + (e == 1 and -1 or 1) * sqrt((mid.x - p.x) ^ 2 + (mid.y - p.y) ^ 2)
    -- Keep the stroke from the cut outward, then the slice.
    local kept, left, right, M = {}, {}, {}, {}
    local at = {}
    local function Add(p, l, r, m, o)
        local k = #kept + 1
        kept[k], left[k], right[k], M[k], at[k] = p, l, r, m, o
    end
    if e == 1 then
        Add(mid, 0, 0, S.M[cut])
        for i = cut, n do Add(P[i], S.left[i], S.right[i], S.M[i], S.at[i]) end
    else
        for i = 1, cut do Add(P[i], S.left[i], S.right[i], S.M[i], S.at[i]) end
        Add(mid, 0, 0, S.M[cut])
    end
    S.P, S.left, S.right, S.M, S.at = kept, left, right, M, at
    local endAt = e == 1 and 1 or #kept
    -- The mouth: the host's bank from the point nearest S's right bank to
    -- the one nearest its left, so S's end follows the bank's curve.
    local poly, m0 = { { brx, bry } }, #H.P
    local step = 1
    local span = hl - hr
    if H.closed and abs(span) > m0 / 2 then span = span > 0 and span - m0 or span + m0 end
    if span < 0 then step = -1 end
    for k = 1, abs(span) - 1 do
        local i = hr + k * step
        if H.closed then i = (i - 1) % m0 + 1 end
        local x, y = H.Bank(i, side)
        poly[#poly + 1] = { x, y }
    end
    poly[#poly + 1] = { blx, bly }
    S.at[endAt] = { [1] = { blx, bly }, [-1] = { brx, bry }, poly = poly }
    S.into = S.into or {}
    S.into[e] = { host = H, h = Nearest(H, mid.x, mid.y), s = mid.s }
    -- The host's edge opens across the mouth and a little either side.
    local lo, hi = min(hl, hr), max(hl, hr)
    if H.closed and hi - lo > #H.P / 2 then lo, hi = hi, lo + #H.P end
    local reach = L.mouth.open * max(H.left[h], H.right[h]) / max(0.5, L.step) + 1
    local m = #H.P
    for k = floor(lo - reach), math.ceil(hi + reach) do
        local f = 1
        if k < lo then f = 1 - (lo - k) / reach elseif k > hi then f = 1 - (k - hi) / reach end
        local i = H.closed and ((k - 1) % m + 1) or k
        if i >= 1 and i <= m and f > 0 then H.open[side][i] = max(H.open[side][i] or 0, f) end
    end
end

--------------------------------------------------------------------------
-- A stroke's colour
--------------------------------------------------------------------------

-- What the water is like at each point of S: its five rails' places
-- across it (0 the right bank .. 1 the left) and their colours and
-- alphas, worked out once a point. A rail { f, r, g, b, a }.
local function Colour(S, L, colour, joined)
    local P, n = S.P, #S.P
    local E, Bd, Hu = L.edge, L.body, L.hue
    local total, closed, seed = S.total, S.closed, S.seed
    local EW = { Noise(seed + 11, E.wave, total, closed), Noise(seed + 12, E.wave, total, closed) }
    local EA = { Noise(seed + 13, E.wave * 0.8, total, closed), Noise(seed + 14, E.wave * 0.8, total, closed) }
    local SW, CH, HU = Noise(seed + 15, Bd.wave, total, closed), Noise(seed + 16, Bd.channelWave, total, closed),
        Noise(seed + 17, Hu.wave, total, closed)
    local alt, deep = Wash.COLOUR.waterAlt, Wash.COLOUR.waterDeep
    if colour ~= Wash.COLOUR.water then alt, deep = colour, Toward(colour, { 0, 0, 0 }, 0.5) end
    local rails = {}
    -- The water a point's body is: alpha and colour of its channel.
    local function Body(i)
        local p = P[i]
        local half = (S.left[i] + S.right[i]) / 2
        local depth = Clamp01(half / Bd.deep) * (1 + Bd.swell * SW(p.s))
        depth = Clamp01(depth)
        local base = Toward(colour, alt, Clamp01(0.5 + 0.5 * HU(p.s)) * Hu.amount)
        return Lerp(Bd.alpha[1], Bd.alpha[2], depth), Toward(base, deep, depth * Bd.deepen), base, depth
    end
    -- Where S comes round to its host's colour: the host's body at the
    -- mouth, and how far along S that reaches.
    local into = {}
    for e, J in pairs(joined and S.into or {}) do
        local a, c = J.host.Body(J.h)
        into[#into + 1] = { s = J.s, a = a, c = c, reach = L.mouth.blend * max(2, P[e == 1 and 1 or n].r) }
    end
    for i = 1, n do
        local p = P[i]
        local l, r = S.left[i], S.right[i]
        local w = l + r
        local a, c, base, depth = Body(i)
        -- The pooled edge each side: its width and darkness wandering.
        local ew, ea = {}, {}
        for k, side in ipairs({ 1, -1 }) do
            local wide = Lerp(E.width[1], E.width[2], Clamp01(0.5 + 0.5 * EW[k](p.s)))
            ew[side] = min(wide, E.most * (side > 0 and l or r))
            ea[side] = Lerp(E.alpha[1], E.alpha[2], Clamp01(0.5 + 0.6 * EA[k](p.s)))
        end
        -- The channel's place, off the middle, never into the edge.
        local fR = w > 0 and ew[-1] / w or 0
        local fL = w > 0 and 1 - ew[1] / w or 1
        local fC = w > 0 and (r + Bd.channel * CH(p.s) * min(l, r)) / w or 0.5
        if fL - fR < 0.1 then fR, fC, fL = 0.5, 0.5, 0.5 else fC = min(fL - 0.05, max(fR + 0.05, fC)) end
        local edgeC = Toward(base, deep, E.dark)
        local haloA = a * (1 - Bd.halo)
        local function Rail(f, rc, ra) return { f, rc[1], rc[2], rc[3], ra } end
        local row = {
            Rail(0, edgeC, ea[-1]),
            Rail(fR, base, haloA),
            Rail(fC, c, a),
            Rail(fL, base, haloA),
            Rail(1, edgeC, ea[1]),
        }
        -- Across a mouth the edge opens: the bank as the water inside.
        for _, side in ipairs({ 1, -1 }) do
            local o = S.open[side][i]
            if o then
                local b, inner = row[side > 0 and 5 or 1], row[side > 0 and 4 or 2]
                for k = 2, 5 do b[k] = Lerp(b[k], row[3][k], o) end
                for k = 2, 5 do inner[k] = Lerp(inner[k], row[3][k], o) end
            end
        end
        -- Near a join, round to the host's water: the water inside, never
        -- its banks, which run on dark to meet the host's.
        for _, J in ipairs(into) do
            local t = Clamp01(1 - abs(p.s - J.s) / J.reach)
            if t > 0 then
                for k = 2, 4 do
                    local rail = row[k]
                    rail[2], rail[3], rail[4] = Lerp(rail[2], J.c[1], t), Lerp(rail[3], J.c[2], t), Lerp(rail[4], J.c[3], t)
                    rail[5] = Lerp(rail[5], J.a, t)
                end
            end
        end
        rails[i] = row
    end
    S.rails = rails
    return rails
end

--------------------------------------------------------------------------
-- Pieces
--------------------------------------------------------------------------

-- Twice the signed area of four corners in turn (above 0 in the screen's
-- turn, y down).
local function Area(x1, y1, x2, y2, x3, y3, x4, y4)
    return (x1 * y2 - x2 * y1) + (x2 * y3 - x3 * y2) + (x3 * y4 - x4 * y3) + (x4 * y1 - x1 * y4)
end

-- The strip of S between rails a and b (b the nearer the left bank) over
-- the piece from point i to j: its corners on the rails, its colour the
-- upper rail's along its upper edge, the lower's along its lower (each the
-- mean of the piece's two ends). Put in the screen's turn by running it
-- the other way along the water where it came out the other way round, so
-- its upper edge stays on rail b. Returns 1 if made.
-- The place `f` of the way across S at point i (0 its right bank, 1 its
-- left): on the straight between its banks, or, at a mouth, that far
-- along the host's bank from one end of the mouth to the other.
local function Across(S, i, f)
    local o = S.at[i]
    local poly = o and o.poly
    if poly and #poly >= 2 then
        local total, lengths = 0, {}
        for k = 1, #poly - 1 do
            lengths[k] = sqrt((poly[k + 1][1] - poly[k][1]) ^ 2 + (poly[k + 1][2] - poly[k][2]) ^ 2)
            total = total + lengths[k]
        end
        local want, at = f * total, 0
        for k = 1, #poly - 1 do
            if at + lengths[k] >= want or k == #poly - 1 then
                local t = lengths[k] > 0 and Clamp01((want - at) / lengths[k]) or 0
                return poly[k][1] + (poly[k + 1][1] - poly[k][1]) * t, poly[k][2] + (poly[k + 1][2] - poly[k][2]) * t
            end
            at = at + lengths[k]
        end
    end
    local rx, ry = S.Bank(i, -1)
    local lx, ly = S.Bank(i, 1)
    return rx + (lx - rx) * f, ry + (ly - ry) * f
end

local function Strip(out, S, i, j, a, b)
    local Ri, Rj = S.rails[i], S.rails[j]
    local ax1, ay1 = Across(S, i, Ri[a][1])
    local bx1, by1 = Across(S, i, Ri[b][1])
    local ax2, ay2 = Across(S, j, Rj[a][1])
    local bx2, by2 = Across(S, j, Rj[b][1])
    -- Upper left, upper right (rail b), lower right, lower left (rail a).
    local q = { bx1, by1, bx2, by2, ax2, ay2, ax1, ay1 }
    local area = Area(q[1], q[2], q[3], q[4], q[5], q[6], q[7], q[8])
    if abs(area) < 1e-3 then return 0 end
    if area < 0 then q = { bx2, by2, bx1, by1, ax1, ay1, ax2, ay2 } end
    local top, low = {}, {}
    for k = 2, 5 do
        top[k - 1] = (Ri[b][k] + Rj[b][k]) / 2
        low[k - 1] = (Ri[a][k] + Rj[a][k]) / 2
    end
    local prim = { k = "q", layer = 0, part = S.part, x1 = q[1], y1 = q[2], x2 = q[3], y2 = q[4], x3 = q[5], y3 = q[6],
        x4 = q[7], y4 = q[8], r = top[1], g = top[2], b = top[3], a = top[4] }
    if abs(top[1] - low[1]) + abs(top[2] - low[2]) + abs(top[3] - low[3]) + abs(top[4] - low[4]) > 1e-3 then
        prim.to = low
    end
    out[#out + 1] = prim
    return 1
end

-- The colour f of the way across a row of rails: between the two rails
-- either side of it. { r, g, b, a }.
local function ColourAt(row, f)
    for k = 1, #row - 1 do
        local a, b = row[k], row[k + 1]
        if f <= b[1] or k == #row - 1 then
            local t = b[1] > a[1] and Clamp01((f - a[1]) / (b[1] - a[1])) or 0
            return { Lerp(a[2], b[2], t), Lerp(a[3], b[3], t), Lerp(a[4], b[4], t), Lerp(a[5], b[5], t) }
        end
    end
end

-- The piece of S from point i (the last before the bank) to j (the mouth,
-- on the host's bank): a strip for each piece of the bank, so its far
-- edge lies on the bank itself and neither leaves paper nor covers the
-- host's water where the bank curves. Returns the pieces made.
local function Mouth(out, S, i, j)
    local poly = S.at[j].poly
    local total, g = 0, { 0 }
    for k = 1, #poly - 1 do
        total = total + sqrt((poly[k + 1][1] - poly[k][1]) ^ 2 + (poly[k + 1][2] - poly[k][2]) ^ 2)
        g[k + 1] = total
    end
    if total <= 0 then return 0 end
    for k = 1, #g do g[k] = g[k] / total end
    local Ri, Rj = S.rails[i], S.rails[j]
    local made = 0
    for k = 1, #poly - 1 do
        local ax1, ay1 = Across(S, i, g[k])
        local bx1, by1 = Across(S, i, g[k + 1])
        local ax2, ay2, bx2, by2 = poly[k][1], poly[k][2], poly[k + 1][1], poly[k + 1][2]
        local q = { bx1, by1, bx2, by2, ax2, ay2, ax1, ay1 }
        local area = Area(q[1], q[2], q[3], q[4], q[5], q[6], q[7], q[8])
        if abs(area) >= 1e-3 then
            if area < 0 then q = { bx2, by2, bx1, by1, ax1, ay1, ax2, ay2 } end
            local ti, tj = ColourAt(Ri, g[k + 1]), ColourAt(Rj, g[k + 1])
            local li, lj = ColourAt(Ri, g[k]), ColourAt(Rj, g[k])
            local top, low = {}, {}
            for c = 1, 4 do top[c], low[c] = (ti[c] + tj[c]) / 2, (li[c] + lj[c]) / 2 end
            out[#out + 1] = { k = "q", layer = 0, part = S.part, x1 = q[1], y1 = q[2], x2 = q[3], y2 = q[4],
                x3 = q[5], y3 = q[6], x4 = q[7], y4 = q[8], r = top[1], g = top[2], b = top[3], a = top[4], to = low }
            made = made + 1
        end
    end
    return made
end

-- Specks of pigment over S, as many as its area asks, more in the pooled
-- edges, from the seeded stream.
local function Grain(out, S, G, deep, rand, room)
    local P, n = S.P, #S.P
    local area = 0
    for i = 1, n - 1 do
        local seg = sqrt((P[i + 1].x - P[i].x) ^ 2 + (P[i + 1].y - P[i].y) ^ 2)
        area = area + seg * (S.left[i] + S.right[i] + S.left[i + 1] + S.right[i + 1]) / 2
    end
    local want = min(room, floor(area * G.per + 0.5))
    local made, tries = 0, 0
    while made < want and tries < want * 6 do
        tries = tries + 1
        local i = min(n, 1 + floor(rand() * n))
        local f = rand()
        -- A speck in the middle stays only one time in `edge`.
        local inEdge = f < 0.12 or f > 0.88
        if (inEdge or rand() < 1 / G.edge) and S.left[i] + S.right[i] > 1 then
            local rx, ry = S.Bank(i, -1)
            local lx, ly = S.Bank(i, 1)
            local d = G.size[1] + (G.size[2] - G.size[1]) * rand()
            out[#out + 1] = { k = "d", layer = 1, x = rx + (lx - rx) * f, y = ry + (ly - ry) * f,
                rx = d / 2, ry = d / 2 * (0.7 + 0.3 * rand()), th = rand() * pi,
                r = deep[1], g = deep[2], b = deep[3], a = G.alpha[1] + (G.alpha[2] - G.alpha[1]) * rand() }
            made = made + 1
        end
    end
    return made
end

--------------------------------------------------------------------------
-- The wash
--------------------------------------------------------------------------

-- The wash over `strokes` (see the head of this file), with `opts`:
--   colour   { r, g, b } (Wash.COLOUR.water by default)
--   look     any of WASH's numbers given again
--   seed     the banks' wander and the grain's (the same wash is the same)
--   cap      the most primitives in all (the look's by default)
-- Returns its primitives in draw order (the strips stroke by stroke, the
-- grain last, over all), and { count, step, strips, grain }.
function Wash.Build(strokes, opts)
    opts = opts or {}
    local L = Look(opts.look)
    local colour = opts.colour or Wash.COLOUR.water
    local cap = opts.cap or L.cap
    local seed = opts.seed or 1
    local result, info
    local step = L.step
    for _ = 1, L.tries do
        result = {}
        info = { count = 0, step = step, strips = 0, grain = 0 }
        local laid = {}
        for k, st in ipairs(strokes) do
            local S = Lay(st, L, step, seed + k * 101)
            if S then
                S.part = k
                laid[#laid + 1] = S
            end
        end
        -- The joins, once every stroke is laid: each cuts its own end back
        -- to the host's bank and opens the host's edge.
        for _, S in ipairs(laid) do
            for e = 1, 2 do
                if S.join[e] then Join(S, e, laid, L) end
            end
        end
        -- Colour: the hosts first, so a joining stroke can come round to
        -- theirs. A host's body is asked for by index (S.Body).
        for _, S in ipairs(laid) do
            Colour(S, L, colour, false)
            function S.Body(h)
                local row = S.rails[h] or S.rails[#S.rails]
                return row[3][5], { row[3][2], row[3][3], row[3][4] }
            end
        end
        -- Joined strokes again, now their hosts' colour is known. (A host
        -- is read as first coloured: water joining water that itself joins
        -- comes round to its plain colour.)
        for _, S in ipairs(laid) do
            if S.into then Colour(S, L, colour, true) end
        end
        for _, S in ipairs(laid) do
            local n = #S.P
            local pieces = S.closed and n or n - 1
            for k = 1, pieces do
                local i, j = k, S.closed and (k % n + 1) or k + 1
                if S.at[j] and S.at[j].poly then
                    info.strips = info.strips + Mouth(result, S, i, j)
                elseif S.at[i] and S.at[i].poly then
                    info.strips = info.strips + Mouth(result, S, j, i)
                elseif (S.left[i] + S.right[i] + S.left[j] + S.right[j]) / 2 >= L.thin or S.at[i] or S.at[j] then
                    for b = 2, 5 do info.strips = info.strips + Strip(result, S, i, j, b - 1, b) end
                end
            end
        end
        local room = max(0, cap - #result)
        if L.grain and room > 0 then
            local rand = ns.UI.Pen.Random(seed)
            for _, S in ipairs(laid) do
                info.grain = info.grain + Grain(result, S, L.grain, Wash.COLOUR.waterDeep, rand, room - info.grain)
            end
        end
        info.count = #result
        if info.count <= cap then break end
        step = step * max(L.growth, (info.count / cap) * 1.05)
    end
    return result, info
end
