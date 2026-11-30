-- The watercolour wash, its arithmetic alone (UI/Ink/Wash.lua): a stroke
-- painted as gradient strips the pen's surfaces can lay (quads with area,
-- finite, in the screen's turn, their two colours real), the same every
-- time, inside the reach its banks can wander to, with no gap along it, a
-- free end rounded past its point, the dried edge darker than the water
-- inside it, a stroke joining another meeting its bank without covering
-- its water and opening its edge there, the outside of a sharp bend round,
-- a ring closing on itself, the grain inside the water, and the cap. Pure
-- functions over plain tables; the strokes are invented.

local T = ...
local Section, Check, Eq = T.Section, T.Check, T.Eq
local ns = T.Boot()
local Wash = ns.UI.InkWash
local WASH = Wash.WASH

local function Finite(v) return type(v) == "number" and v == v and v > -1e9 and v < 1e9 end

local function Corners(p)
    return { { p.x1, p.y1 }, { p.x2, p.y2 }, { p.x3, p.y3 }, { p.x4, p.y4 } }
end

-- Twice the quad's signed area: above 0 in the screen's turn (y down).
local function Area(p)
    local c = Corners(p)
    local s = 0
    for k = 1, 4 do
        local a, b = c[k], c[k % 4 + 1]
        s = s + a[1] * b[2] - b[1] * a[2]
    end
    return s
end

-- Whether x, y lies in the quad, as the client draws it: two triangles.
local function InTriangle(x, y, a, b, c)
    local d1 = (x - b[1]) * (a[2] - b[2]) - (a[1] - b[1]) * (y - b[2])
    local d2 = (x - c[1]) * (b[2] - c[2]) - (b[1] - c[1]) * (y - c[2])
    local d3 = (x - a[1]) * (c[2] - a[2]) - (c[1] - a[1]) * (y - a[2])
    local neg = d1 < 0 or d2 < 0 or d3 < 0
    local pos = d1 > 0 or d2 > 0 or d3 > 0
    return not (neg and pos)
end
local function Covers(p, x, y)
    local c = Corners(p)
    return InTriangle(x, y, c[1], c[2], c[3]) or InTriangle(x, y, c[1], c[3], c[4])
end
local function Covered(prims, x, y)
    for _, p in ipairs(prims) do
        if p.k == "q" and Covers(p, x, y) then return true end
    end
    return false
end

-- The most a bank can lie past r.
local WANDER = WASH.bank.warp[1] + WASH.bank.tooth[1]

-- A straight river from 0, 0 to 200, 0, 10 px across.
local straight = { 0, 0, 5, 50, 0, 5, 100, 0, 5, 150, 0, 5, 200, 0, 5 }

--------------------------------------------------------------------------
Section("a stroke as the pen's primitives, each a gradient across it")

local prims, info = Wash.Build({ straight }, { seed = 3 })
Check(#prims > 0, "a straight river made nothing")
Eq(info.count, #prims, "the count is not what was made")
local quads, discs, gradients = 0, 0, 0
local lastQuad, firstDisc = 0, nil
for n, p in ipairs(prims) do
    if p.k == "q" then
        quads, lastQuad = quads + 1, n
        local ok = true
        for _, c in ipairs(Corners(p)) do ok = ok and Finite(c[1]) and Finite(c[2]) end
        Check(ok, "a quad has a corner that is not a number")
        Check(Area(p) > 0, "a quad is not in the screen's turn, or has no area")
        Check(p.a >= 0 and p.a <= 1 and p.r >= 0 and p.r <= 1, "a quad's colour is out of range")
        Eq(p.layer, 0, "a quad not on the wash's layer")
        Eq(p.part, 1, "a quad not told whose stroke it paints")
        if p.to then
            gradients = gradients + 1
            Eq(#p.to, 4, "a gradient's lower colour is not r, g, b, a")
            for _, v in ipairs(p.to) do Check(v >= 0 and v <= 1, "a gradient's lower colour is out of range") end
        end
    else
        Eq(p.k, "d", "a primitive neither quad nor disc")
        discs = discs + 1
        firstDisc = firstDisc or n
        Check(Finite(p.x) and Finite(p.y) and p.rx > 0 and p.ry > 0, "a speck with no place or size")
        Eq(p.layer, 1, "a speck not over the wash")
    end
end
Check(quads > 0 and discs > 0, "no strips or no grain")
Check(gradients > quads / 2, ("only %d of %d strips are gradients"):format(gradients, quads))
Check(firstDisc and firstDisc > lastQuad, "a speck drawn under the wash")
Eq(info.grain, discs, "the grain's count is not its specks")
Eq(info.strips, quads, "the strips' count is not the quads")

Section("the same wash every time; another seed another")

local again = Wash.Build({ straight }, { seed = 3 })
Eq(#again, #prims, "the same wash made a different number of pieces")
local same = true
for i, p in ipairs(prims) do
    local q = again[i]
    if p.k ~= q.k or (p.k == "q" and (p.x1 ~= q.x1 or p.y3 ~= q.y3 or p.a ~= q.a)) or (p.k == "d" and p.x ~= q.x) then
        same = false
    end
end
Check(same, "the same wash came out differently")
local other = Wash.Build({ straight }, { seed = 4 })
local differs = #other ~= #prims
for i = 1, math.min(#other, #prims) do
    if other[i].k == "q" and prims[i].k == "q" and other[i].y1 ~= prims[i].y1 then differs = true end
end
Check(differs, "another seed made the very same banks")

Section("inside the reach the banks can wander to, with no gap along it")

local reach = 5 + WANDER + 0.01
for _, p in ipairs(prims) do
    local pts = p.k == "q" and Corners(p) or { { p.x, p.y } }
    for _, c in ipairs(pts) do
        Check(math.abs(c[2]) <= reach, ("a piece %.2f px off a river 10 px wide"):format(c[2]))
        Check(c[1] >= -reach and c[1] <= 200 + reach, "a piece past the river's rounded ends")
    end
end
local gaps = 0
for x = 0, 200, 0.5 do if not Covered(prims, x, 0.13) then gaps = gaps + 1 end end
Eq(gaps, 0, "the wash has gaps along the river")

Section("a free end rounded past its point")

local past = 0
for _, p in ipairs(prims) do
    if p.k == "q" then
        for _, c in ipairs(Corners(p)) do past = math.max(past, c[1] - 200) end
    end
end
Check(past > 3, ("the free end stops %.1f px past its point, not rounded"):format(past))
Check(Covered(prims, 202, 0.1), "the rounded end leaves its own middle bare")

Section("the dried edge darker than the water inside it")

-- A wide river, so the edge, halo and channel each have room.
local wide = { 0, 0, 10, 100, 0, 10, 200, 0, 10 }
local Wd = Wash.Build({ wide }, { seed = 2 })
local edgeA, haloA, n = 0, 0, 0
for _, p in ipairs(Wd) do
    -- The right bank's strip: its lower edge on the bank (y > 0), its
    -- upper the halo.
    if p.k == "q" and p.to and math.min(p.y1, p.y2) > 5 and p.x1 > 20 and p.x1 < 180 then
        edgeA, haloA, n = edgeA + p.to[4], haloA + p.a, n + 1
    end
end
Check(n > 10, "no strips along the bank")
Check(edgeA / n > haloA / n + 0.1, ("the edge (%.2f) is not darker than inside it (%.2f)"):format(edgeA / n, haloA / n))
-- Along the water the colour swells and fades: not one flat alpha.
local lo, hi = 1, 0
for _, p in ipairs(Wd) do
    if p.k == "q" and p.x1 > 20 and p.x1 < 180 and math.abs(p.y1) < 2 then lo, hi = math.min(lo, p.a), math.max(hi, p.a) end
end
Check(hi - lo > 0.04, ("the channel's alpha keeps to %.2f..%.2f along it"):format(lo, hi))

Section("a stroke joining another meets its bank, and opens its edge there")

local host = { 0, 0, 6, 100, 0, 6, 200, 0, 6 }
local joiner = { 100, 60, 4, 100, 30, 4, 100, 0, 4, join = { false, true } }
local Jn = Wash.Build({ host, joiner }, { seed = 6 })
local deepest, nearest = math.huge, math.huge
for _, p in ipairs(Jn) do
    if p.k == "q" and p.part == 2 then
        for _, c in ipairs(Corners(p)) do deepest = math.min(deepest, c[2]) end
    end
end
-- The host's bank wanders 6 +- WANDER from its middle: the joining water
-- never reaches past its nearest.
Check(deepest >= 6 - WANDER - 0.05, ("the joining water reaches %.2f into the host's"):format(6 - deepest))
Check(deepest <= 6 + WANDER + 0.05, ("the joining water stops %.2f short of the host's bank"):format(deepest - 6))
-- No paper between them, under where it runs in.
Check(Covered(Jn, 100, 6 + WANDER + 0.3) or Covered(Jn, 100, 6), "paper between the joining water and the host's")
Check(Covered(Jn, 100, 6 - WANDER - 0.3), "the host's water is missing at the mouth")
-- The host's edge on that bank is lighter across the mouth than the same
-- host's edge with nothing joining it (the host is the first stroke both
-- times, so its banks and edge wander the same).
local alone = Wash.Build({ host }, { seed = 6 })
local function EdgeAt(list, x0, x1)
    local most = 0
    for _, p in ipairs(list) do
        if p.k == "q" and p.part == 1 and math.min(p.y1, p.y2) > 2 and p.x1 > x0 and p.x1 < x1 then
            most = math.max(most, p.to and p.to[4] or p.a)
        end
    end
    return most
end
local opened, closed = EdgeAt(Jn, 98, 102), EdgeAt(alone, 98, 102)
Check(opened < closed - 0.1, ("the host's edge is not opened at the mouth (%.2f, alone %.2f)"):format(opened, closed))
Check(math.abs(EdgeAt(Jn, 20, 60) - EdgeAt(alone, 20, 60)) < 1e-9, "the host's edge changed away from the mouth")
-- The joining water has no rounded end where it joins.
for _, p in ipairs(Jn) do
    if p.k == "q" and p.part == 2 then
        for _, c in ipairs(Corners(p)) do
            Check(c[2] >= 6 - WANDER - 0.05, "the joining water rounded its end into the host")
        end
    end
end
-- Into a small ring, whose bank curves across the mouth: the joining water
-- ends on the curve itself, not on chords across it (which would lie over
-- the ring's water by more than half a px where a chord over half of a
-- 22 px mouth bows in most).
local small = { closed = true }
for k = 0, 47 do
    local t = 2 * math.pi * k / 48
    small[#small + 1], small[#small + 2], small[#small + 3] = 100 + 20 * math.cos(t), 100 + 20 * math.sin(t), 4
end
local stillBanks = { bank = { warp = { 0, 30 }, tooth = { 0, 5 } } }
local Sm = Wash.Build({ small, { 170, 100, 11, 145, 100, 11, 124, 100, 11, join = { false, true } } },
    { seed = 2, look = stillBanks })
local over = {}
for _, p in ipairs(Sm) do
    if p.k == "q" and p.part == 2 then over[#over + 1] = p end
end
Check(#over > 0, "the joining water made nothing")
-- Where a chord over half the mouth would bow in most: a quarter of the
-- way across it either side.
for _, side in ipairs({ -1, 1 }) do
    local a = side * math.asin(5.5 / 24)
    local x, y = 100 + (24 - 0.3) * math.cos(a), 100 + (24 - 0.3) * math.sin(a)
    Check(not Covered(over, x, y), "the joining water lies over the ring's, on chords across its bank")
    x, y = 100 + (24 + 0.3) * math.cos(a), 100 + (24 + 0.3) * math.sin(a)
    Check(Covered(over, x, y), "the joining water stops short of the ring's bank")
end

Section("the outside of a sharp bend is round water")

-- A hard corner, its banks still: heading east then south (y down) the
-- stroke turns right, so its left bank, to the north east, is outside. Its
-- outside is an arc of the stroke's width round the corner, not a mitre's
-- point (which would reach 8 * sqrt 2 out).
local still = { smooth = 0, bank = { warp = { 0, 30 }, tooth = { 0, 5 } } }
local Bd = Wash.Build({ { 0, 0, 8, 60, 0, 8, 60, 60, 8 } }, { seed = 1, look = still })
for a = -80, -10, 10 do
    local t = math.rad(a)
    Check(Covered(Bd, 60 + 7 * math.cos(t), 7 * math.sin(t)), ("the bend's outside bare at %d degrees"):format(a))
end
Check(not Covered(Bd, 67, -7), "the bend's outside is a mitre's point, not round")
for _, p in ipairs(Bd) do
    if p.k == "q" then Check(Area(p) > 0, "a piece of the bend folded over") end
end

Section("a ring closes on itself")

local ring = { closed = true }
for k = 0, 23 do
    local t = 2 * math.pi * k / 24
    ring[#ring + 1], ring[#ring + 2], ring[#ring + 3] = 100 + 60 * math.cos(t), 100 + 60 * math.sin(t), 6
end
local R = Wash.Build({ ring }, { seed = 9 })
local missing = 0
for a = 0, 71 do
    local t = 2 * math.pi * a / 72
    if not Covered(R, 100 + 60 * math.cos(t), 100 + 60 * math.sin(t)) then missing = missing + 1 end
end
Eq(missing, 0, "the ring's water has a gap")
local stray = 0
for _, p in ipairs(R) do
    if p.k == "q" then
        for _, c in ipairs(Corners(p)) do
            local d = math.sqrt((c[1] - 100) ^ 2 + (c[2] - 100) ^ 2)
            if d > 60 + 6 + WANDER + 1 or d < 60 - 6 - WANDER - 1 then stray = stray + 1 end
        end
    end
end
Eq(stray, 0, "a ring drew outside its band (a rounded end where it closes?)")

Section("the grain inside the water")

for _, p in ipairs(prims) do
    if p.k == "d" then Check(math.abs(p.y) <= 5 + WANDER + 0.1, "a speck out on the paper") end
end

Section("the cap, and the strokes placed from the art")

local long = {}
for k = 0, 40 do long[#long + 1], long[#long + 2], long[#long + 3] = k * 10, 0, 9 end
local capped, ci = Wash.Build({ long }, { seed = 5, cap = 150 })
Check(#capped <= 150, ("%d pieces past a cap of 150"):format(#capped))
Check(ci.step > WASH.step, "the cap did not coarsen the step")
local placed = Wash.Place({ { 10, 20, 4, 30, 20, 4, closed = true, join = { true, false } } }, 5, 6, 2)
Eq(placed[1][1], 25, "a point not placed")
Eq(placed[1][2], 46, "a point not placed down")
Eq(placed[1][3], 8, "a radius not scaled")
Check(placed[1].closed and placed[1].join[1], "closed and join not kept")
local none, ni = Wash.Build({}, {})
Eq(#none, 0, "nothing to paint made pieces")
Eq(ni.count, 0, "nothing to paint counted pieces")
