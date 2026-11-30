-- The lie of the land, in the pen: where the ground ends (a valley's rim,
-- a plateau's brow) and which way it falls. The arithmetic alone, with the
-- pen's kit (UI/Ink/Pen.lua): the primitives it returns are the pen's
-- quads, for the surface the map lies on to lay. Its table is
-- ns.UI.InkRelief.
--
--   edge      a land edge is sketched, not ruled: pieces of line `piece`
--             px long, the pen lifted between them (`gap`) and set down a
--             hair off the last (`restart`), each tapering at its ends, the
--             nib's width by its heading, its ink a faded brown. A rim
--             reads as drawn by hand round the ground, never as a border
--   hachures  which way the land falls: short strokes across the edge,
--             `spacing` px apart along it, each `length` px, heavy at the
--             top of the slope and flicked thin toward its foot, as a hand
--             draws them. A rim is the foot of the mountains round a
--             valley, so its hachures rise away from it (`from = "foot"`);
--             a brow is the top of a slope, so they fall from it
--             (`from = "crest"`). Each leans a little and is as long as a
--             slow noise says, so the slope swells and eases; none is drawn
--             where it would cross a road or water (`avoid`)
--
-- A line is flat { x, y, x, y, ... } in sheet px, `closed` for a ring;
-- `side` the way the land rises or falls from it (1 left of the way it
-- runs, y down; -1 right). Pure arithmetic over plain tables, no client
-- calls; tested off the client (tests/ink_relief.lua).

local addonName, ns = ...

local Relief = {}
ns.UI.InkRelief = Relief

--------------------------------------------------------------------------
-- Tuning
--------------------------------------------------------------------------

-- The ink a land edge and its hachures are drawn in: the faded brown of a
-- pen running drier than the road's.
Relief.INK = { 0.33, 0.22, 0.10 }

--   edge      `width` px (the nib's share by heading, `nib`), `alpha`
--             { lo, hi } a piece; pieces `piece` { lo, hi } px long, `gap`
--             { lo, hi } px between them, set down up to `restart` px off
--             the line; each tapers over `taper` px at its ends; `step` px
--             between its points; it wanders `wobble` { px, wave } off the
--             line; broken `clear` px from anything in `avoid`
--   hachure   `spacing` { lo, hi } px apart, `length` { lo, hi } by a slow
--             noise over `wave` px, `lean` up to this many degrees off
--             square; `width` { heavy, thin } px; `alpha` { lo, hi };
--             started `gap` px off the edge; kept `clear` px from anything
--             in `avoid`
--   cap       the most primitives one call makes
local RELIEF = {
    edge = { width = 1.05, nib = { angle = 40, thin = 0.7, thick = 1.2 }, alpha = { 0.62, 0.88 },
        piece = { 16, 52 }, gap = { 0.6, 2.6 }, restart = 0.6, taper = 3, step = 4, wobble = { 0.5, 24 }, clear = 1.5 },
    hachure = { spacing = { 3.2, 5.0 }, length = { 4, 12 }, wave = 60, lean = 14, width = { 1.15, 0.3 },
        alpha = { 0.45, 0.8 }, gap = 1.6, clear = 2.5 },
    cap = 1200,
}
Relief.RELIEF = RELIEF

--------------------------------------------------------------------------
-- Small helpers
--------------------------------------------------------------------------

local sqrt, sin, cos, abs, min, max, floor, pi = math.sqrt, math.sin, math.cos, math.abs, math.min, math.max,
    math.floor, math.pi

local function Lerp(a, b, t) return a + (b - a) * t end

local function Look(base, look)
    if not look then return base end
    local L = {}
    for k, v in pairs(base) do L[k] = v end
    for k, v in pairs(look) do L[k] = v end
    return L
end

-- A slow noise along a line, -1..1 about.
local function Noise(seed, wave)
    local rand = ns.UI.Pen.Random(seed)
    local p1, p2 = rand() * 2 * pi, rand() * 2 * pi
    return function(s) return 0.65 * sin(2 * pi * s / wave + p1) + 0.35 * sin(2 * pi * s / (wave * 0.41) + p2) end
end

-- The line at a point every `step` px, { { x, y, s, nx, ny }, ... } with
-- each point's normal (left of the way it runs), and its length. A ring
-- runs round to its first point again.
local function Walk(line, step, closed)
    local pts = {}
    for k = 1, #line, 2 do pts[#pts + 1] = { line[k], line[k + 1] } end
    if closed and #pts > 0 then pts[#pts + 1] = { pts[1][1], pts[1][2] } end
    local flat = {}
    for _, p in ipairs(pts) do flat[#flat + 1], flat[#flat + 2] = p[1], p[2] end
    local P, total = ns.UI.Pen.Resample(flat, step)
    local n = #P
    for i = 1, n do
        local a, b = P[max(1, i - 1)], P[min(n, i + 1)]
        local dx, dy = b.x - a.x, b.y - a.y
        local len = sqrt(dx * dx + dy * dy)
        if len < 1e-9 then P[i].nx, P[i].ny = 0, -1 else P[i].nx, P[i].ny = dy / len, -dx / len end
    end
    return P, total
end

-- Whether x, y lies within `r` of any of `avoid` (flat lines; a line's
-- own `r` adds to it: a river is as wide as it is).
local function Near(avoid, x, y, r)
    if not avoid then return false end
    for _, line in ipairs(avoid) do
        local rr = r + (line.r or 0)
        local r2 = rr * rr
        for k = 1, #line - 3, 2 do
            local x1, y1, x2, y2 = line[k], line[k + 1], line[k + 2], line[k + 3]
            local dx, dy = x2 - x1, y2 - y1
            local len2 = dx * dx + dy * dy
            local t = len2 > 0 and math.max(0, math.min(1, ((x - x1) * dx + (y - y1) * dy) / len2)) or 0
            local px, py = x1 + dx * t - x, y1 + dy * t - y
            if px * px + py * py < r2 then return true end
        end
    end
    return false
end
Relief.Near = Near

--------------------------------------------------------------------------
-- The edge
--------------------------------------------------------------------------

-- A land edge along `line` onto `out`, with `opts`: `closed`, `seed`,
-- `look` (any of RELIEF.edge again), `colour` (Relief.INK), `avoid` (flat
-- lines it breaks for), `room` (the most pieces). Returns how many quads
-- it made.
function Relief.Edge(out, line, opts)
    opts = opts or {}
    local E = Look(RELIEF.edge, opts.look)
    local Pen = ns.UI.Pen
    local colour = opts.colour or Relief.INK
    local room = opts.room or RELIEF.cap
    local P, total = Walk(line, 1, opts.closed)
    if #P < 2 or total <= 0 then return 0 end
    local rand = Pen.Random(opts.seed or 1)
    local wob = Noise((opts.seed or 1) + 7, E.wobble[2])
    local made, s = 0, 0
    local i = 1
    while s < total - 1 and made < room do
        local len = Lerp(E.piece[1], E.piece[2], rand())
        local s1 = min(total, s + len)
        local off = (rand() * 2 - 1) * E.restart
        local alpha = Lerp(E.alpha[1], E.alpha[2], rand())
        -- The piece's points, off the line by its restart and the wobble;
        -- broken where it would cross a road or water (`avoid`).
        local runs, flat = {}, {}
        while i < #P and P[i].s < s do i = i + 1 end
        local k = i
        while k <= #P and P[k].s <= s1 do
            local p = P[k]
            local d = off + E.wobble[1] * wob(p.s)
            local x, y = p.x + p.nx * d, p.y + p.ny * d
            if Near(opts.avoid, x, y, E.clear) then
                if #flat >= 4 then runs[#runs + 1] = flat end
                flat = {}
            else
                flat[#flat + 1], flat[#flat + 2] = x, y
            end
            k = k + 1
        end
        if #flat >= 4 then runs[#runs + 1] = flat end
        for _, flat in ipairs(runs) do
            local L = Pen.Resample(flat, E.step)
            if #L >= 2 then
                local n, plen = #L, L[#L].s
                local M = {}
                -- The pen's mitres, without its trail's tuning.
                for q = 1, n do
                    local a, b = L[max(1, q - 1)], L[min(n, q + 1)]
                    local dx, dy = b.x - a.x, b.y - a.y
                    local dl = sqrt(dx * dx + dy * dy)
                    M[q] = dl < 1e-9 and { nx = 0, ny = -1, k = 1 } or { nx = dy / dl, ny = -dx / dl, k = 1 }
                end
                made = made + Pen.Stroke(out, 0, L, M, function(q)
                    local a, b = L[max(q - 1, 1)], L[min(q + 1, n)]
                    local taper = min(1, (L[q].s + 0.6) / E.taper, (plen - L[q].s + 0.6) / E.taper)
                    return E.width / 2 * Pen.Nib(b.x - a.x, b.y - a.y, E.nib) * max(0.35, taper)
                end, function() return 0 end, function() return alpha end, colour, nil, room - made)
            end
        end
        s = s1 + Lerp(E.gap[1], E.gap[2], rand())
    end
    return made
end

--------------------------------------------------------------------------
-- Hachures
--------------------------------------------------------------------------

-- Hachures along `line` onto `out`, with `opts`: `side` (which way the
-- land goes from the line: 1 left, -1 right), `from` ("foot": the line is
-- the slope's foot and they rise from it; "crest": its top and they fall),
-- `closed`, `seed`, `look` (any of RELIEF.hachure again), `colour`,
-- `avoid` (flat lines to keep clear of), `scale` (their length times
-- this, 1), `room`. Returns how many quads it made.
function Relief.Hachures(out, line, opts)
    opts = opts or {}
    local H = Look(RELIEF.hachure, opts.look)
    local Pen = ns.UI.Pen
    local colour = opts.colour or Relief.INK
    local room = opts.room or RELIEF.cap
    local side = opts.side or 1
    local foot = opts.from ~= "crest"
    local scale = opts.scale or 1
    local P, total = Walk(line, 1, opts.closed)
    if #P < 2 or total <= 0 then return 0 end
    local rand = Pen.Random(opts.seed or 1)
    local long = Noise((opts.seed or 1) + 3, H.wave)
    local made, s, i = 0, rand() * H.spacing[2], 1
    while s < total and made < room do
        while i < #P and P[i].s < s do i = i + 1 end
        local p = P[i]
        local nx, ny = side * p.nx, side * p.ny
        -- Leaning a little off square to the edge.
        local lean = math.rad((rand() * 2 - 1) * H.lean)
        local c, sn = cos(lean), sin(lean)
        local dx, dy = nx * c - ny * sn, nx * sn + ny * c
        local len = Lerp(H.length[1], H.length[2], math.max(0, math.min(1, 0.5 + 0.55 * long(s) + 0.2 * (rand() - 0.5)))) * scale
        local x0, y0 = p.x + nx * H.gap, p.y + ny * H.gap
        local x1, y1 = x0 + dx * len, y0 + dy * len
        local mx, my = (x0 + x1) / 2, (y0 + y1) / 2
        local clear = H.clear
        if not (Near(opts.avoid, x0, y0, clear) or Near(opts.avoid, mx, my, clear) or Near(opts.avoid, x1, y1, clear)) then
            -- Heavy at the slope's top: the far end from a foot, the near
            -- end from a crest.
            local wNear, wFar = H.width[2], H.width[1]
            if not foot then wNear, wFar = H.width[1], H.width[2] end
            local hx, hy = -dy, dx
            local a = Lerp(H.alpha[1], H.alpha[2], rand())
            local q = { x0 + hx * wNear / 2, y0 + hy * wNear / 2, x1 + hx * wFar / 2, y1 + hy * wFar / 2,
                x1 - hx * wFar / 2, y1 - hy * wFar / 2, x0 - hx * wNear / 2, y0 - hy * wNear / 2 }
            local area = (q[1] * q[4] - q[3] * q[2]) + (q[3] * q[6] - q[5] * q[4]) + (q[5] * q[8] - q[7] * q[6])
                + (q[7] * q[2] - q[1] * q[8])
            if area < 0 then q = { q[3], q[4], q[1], q[2], q[7], q[8], q[5], q[6] } end
            Pen.Quad(out, 0, q[1], q[2], q[3], q[4], q[5], q[6], q[7], q[8], colour, a)
            made = made + 1
        end
        s = s + Lerp(H.spacing[1], H.spacing[2], rand())
    end
    return made
end
