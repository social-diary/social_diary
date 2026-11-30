-- The wash over an area, its arithmetic alone (UI/Ink/WashArea.lua): the
-- rings tiled as quads that cover the area once and its holes not at all,
-- the fill, the shade inside the edge fading to nothing (none round a
-- hole), a soft glaze feathered outside its edge instead, the grain inside,
-- the same every time, and the cap. The rings are invented.

local T = ...
local Section, Check, Eq = T.Section, T.Check, T.Eq
local ns = T.Boot()
local Wash = ns.UI.InkWash
local AREA = Wash.AREA

local function Corners(q)
    if q.k then return { { q.x1, q.y1 }, { q.x2, q.y2 }, { q.x3, q.y3 }, { q.x4, q.y4 } } end
    return { { q[1], q[2] }, { q[3], q[4] }, { q[5], q[6] }, { q[7], q[8] } }
end
local function InTriangle(x, y, a, b, c)
    local d1 = (x - b[1]) * (a[2] - b[2]) - (a[1] - b[1]) * (y - b[2])
    local d2 = (x - c[1]) * (b[2] - c[2]) - (b[1] - c[1]) * (y - c[2])
    local d3 = (x - a[1]) * (c[2] - a[2]) - (c[1] - a[1]) * (y - a[2])
    return not ((d1 < 0 or d2 < 0 or d3 < 0) and (d1 > 0 or d2 > 0 or d3 > 0))
end
local function Covers(q, x, y)
    local c = Corners(q)
    return InTriangle(x, y, c[1], c[2], c[3]) or InTriangle(x, y, c[1], c[3], c[4])
end
local function Count(list, x, y, keep)
    local n = 0
    for _, q in ipairs(list) do
        if (not keep or keep(q)) and Covers(q, x, y) then n = n + 1 end
    end
    return n
end
local function Area2(q)
    local c = Corners(q)
    local s = 0
    for k = 1, 4 do
        local a, b = c[k], c[k % 4 + 1]
        s = s + a[1] * b[2] - b[1] * a[2]
    end
    return s
end

-- A ring round a point: `n` corners at radius r, a little uneven.
local function Round(cx, cy, r, n, wobble)
    local ring = {}
    for k = 0, n - 1 do
        local t = 2 * math.pi * k / n
        local rr = r * (1 + (wobble or 0) * math.sin(3 * t))
        ring[#ring + 1], ring[#ring + 2] = cx + rr * math.cos(t), cy + rr * math.sin(t)
    end
    return ring
end

--------------------------------------------------------------------------
Section("tiling: an area once, its holes not at all")

local square = { 0, 0, 100, 0, 100, 80, 0, 80 }
local tiles = Wash.Tile({ square })
Eq(#tiles, 1, "a square is not one quad")
local hole = { 30, 20, 30, 60, 70, 60, 70, 20 }
local holed = Wash.Tile({ square, hole })
Check(#holed >= 4 and #holed <= 6, ("a square with a square hole took %d quads"):format(#holed))
local twice, gaps, inHole = 0, 0, 0
for x = 1, 99, 2.3 do
    for y = 1, 79, 2.1 do
        local n = Count(holed, x, y)
        local isHole = x > 30 and x < 70 and y > 20 and y < 60
        if isHole then inHole = inHole + n
        elseif n == 0 then gaps = gaps + 1
        elseif n > 1 then twice = twice + 1 end
    end
end
Eq(gaps, 0, "the tiling leaves gaps in the area")
Eq(twice, 0, "the tiling covers some of the area twice")
Eq(inHole, 0, "the tiling covers the hole")
-- An uneven ring with an uneven hole: no overlap anywhere, the hole bare.
local blob, pond = Round(100, 100, 70, 60, 0.15), Round(110, 95, 25, 30, 0.2)
local T2 = Wash.Tile({ blob, pond })
local over, bare = 0, 0
for x = 30, 170, 3.1 do
    for y = 30, 170, 2.9 do
        local n = Count(T2, x, y)
        local inside = Wash.Inside({ blob, pond }, x, y)
        if n > 1 then over = over + 1 end
        if inside and n == 0 then bare = bare + 1 end
        if not inside and n > 0 then bare = bare + 1 end
    end
end
Eq(over, 0, "the uneven area is covered twice somewhere")
Eq(bare, 0, "the uneven area's tiling misses the area or its hole")
for _, q in ipairs(T2) do Check(Area2(q) > 0, "a tile is not in the screen's turn") end

Section("the area: fill, shade inside the edge, grain")

local prims, info = Wash.Area({ blob, pond }, { seed = 4 })
Check(info.fill > 0 and info.shade > 0 and info.grain > 0, "an area without fill, shade or grain")
Eq(info.count, #prims, "the count is not what was made")
local lastLayer = 0
for _, p in ipairs(prims) do
    Check(p.layer >= lastLayer, "a layer drawn before the one under it")
    lastLayer = p.layer
    if p.k == "q" then
        Check(Area2(p) > 0, "a piece is not in the screen's turn")
        Check(p.a > 0 and p.a <= 1, "a piece's alpha is out of range")
    end
end
-- The shade fades to nothing inside, and lies inside the area.
local outside = 0
for _, p in ipairs(prims) do
    if p.k == "q" and p.layer == 1 then
        Check(p.to and p.to[4] == 0, "the shade does not fade to nothing inside")
        Eq(p.part, 1, "the shade lies along a hole")
        local cx, cy = (p.x1 + p.x2 + p.x3 + p.x4) / 4, (p.y1 + p.y2 + p.y3 + p.y4) / 4
        if not Wash.Inside({ blob }, cx, cy) then outside = outside + 1 end
    end
end
Check(outside <= info.shade * 0.05, ("%d of %d shade strips outside the area"):format(outside, info.shade))
-- The pond stays paper: no fill or shade in its middle.
Eq(Count(prims, 110, 95, function(q) return q.k == "q" end), 0, "the hole is painted")
Check(Count(prims, 100, 140, function(q) return q.k == "q" and q.layer == 0 end) == 1, "the area's fill missing")
for _, p in ipairs(prims) do
    if p.k == "d" then Check(Wash.Inside({ blob, pond }, p.x, p.y), "a speck out of the area") end
end

Section("a soft glaze: no shade, a feather outside its edge")

local g, gi = Wash.Area({ Round(100, 100, 30, 30) }, { soft = true, seed = 2, look = { fill = 0.15, grain = false } })
Eq(gi.grain, 0, "a glaze with grain asked off")
local inside = 0
for _, p in ipairs(g) do
    if p.k == "q" and p.layer == 1 then
        Check(math.abs(p.a - 0.15) < 1e-9, "the feather does not start at the glaze's own alpha")
        Check(p.to and p.to[4] == 0, "the feather does not fade to nothing")
        local cx, cy = (p.x1 + p.x2 + p.x3 + p.x4) / 4, (p.y1 + p.y2 + p.y3 + p.y4) / 4
        if (cx - 100) ^ 2 + (cy - 100) ^ 2 < 29 ^ 2 then inside = inside + 1 end
    end
end
Eq(inside, 0, "a glaze's feather lies inside it")

Section("the same every time, and the cap")

local again = Wash.Area({ blob, pond }, { seed = 4 })
Eq(#again, #prims, "the same area made a different number of pieces")
local same = true
for i, p in ipairs(prims) do
    if p.k == "q" and (p.x1 ~= again[i].x1 or p.y3 ~= again[i].y3) then same = false end
end
Check(same, "the same area came out differently")
local capped, ci = Wash.Area({ blob, pond }, { seed = 4, cap = 120 })
Check(#capped <= 120, ("%d pieces past a cap of 120"):format(#capped))
Check(ci.step > AREA.step, "the cap did not coarsen the step")
