-- Arathi Basin's map in the diary's own hand (.claude/arathi-map/README.md):
-- the game's map art painted again as watercolour and pen, from the data in
-- UI/Map/ArathiData.lua (art px). The arithmetic alone, as the ink's: what
-- lays its primitives is the page (UI/Journey/Arathi.lua). Built once per
-- placing and kept; pure, no client calls (tests/arathi_page.lua).
--
-- Drawn bottom to top (each primitive's `draw` = { layer, sublevel }):
--   greens   the valley less its water: InkWash's area (fill, shade, grain)
--   glazes   soft darker patches where the art's grass is darker, and cool
--            grey-green ones where the land is rock
--   water    the waterways, one fluid wash (InkWash.Build)
--   rim      the valley's edge in broken faded pen, its hachures rising
--            away from it (InkRelief), never across a road or the water
--   roads    the diary's pen along the roads' middles
--   rings    the bases' and the halls' rings, in rubric (the art's)
-- and the places' names (Labels), written by the page.
--
-- Settled with the user (README, "Decisions"): rings only, no buildings;
-- the water painted once; no ink inside the valley, only the rim's. The
-- whole is drawn a little lighter than the art (LOOK.tone: alpha and
-- saturation, the mockup's).

local addonName, ns = ...

local Art = {}
ns.UI.ArathiArt = Art

local floor, sin, cos, pi, max, min = math.floor, math.sin, math.cos, math.pi, math.max, math.min

-- The art's window on the page: art px x0 .. x0 + w, y0 .. y0 + w (the
-- preview's crop, page.png), laid at the page's `size` px from its x, y.
Art.VIEW = { x0 = 280, y0 = 80, w = 420 }

-- The look:
--   tone    the whole map a little lighter: every alpha times `alpha`,
--           colour toward its grey by 1 - `sat` (the mockup's opacity .9,
--           saturate .82)
--   greens  the valley's wash: fill alpha, simplify, step (the preview's)
--   glaze   a grass glaze's fill; a rock's fill and colour, coarser
--   road    the pen along a road: `width` px, alpha, Chaikin `smooth`
--           times, a point every `step` px, the nib (thin along its edge,
--           thick across), a wobble of `wobble` of the width
--   ring    a base's ring `r` px (a hall's `hall`), the pen `width` px,
--           `turns` round (the ends overlap), wobbling `wobble`
--   label   the name `off` px right of the ring (a hall's `hallOff`), the
--           hand at `size` pt
--   layers  each part's draw layer and first sublevel; the rings over the
--           rust of your fights (the trail's stains lie in ARTWORK -6..-2)
local INK, RUBRIC = { 0.239, 0.161, 0.071 }, { 0.502, 0.102, 0.051 }
Art.LOOK = {
    tone = { alpha = 0.9, sat = 0.82 },
    greens = { fill = 0.26, simplify = 0.8, step = 6 },
    glaze = { fill = 0.13, step = 9, rock = 0.17, rockStep = 12, rockSimplify = 1.2, rockColour = { 0.30, 0.34, 0.25 } },
    road = { width = 1.25, alpha = 0.9, smooth = 2, step = 4, nib = { angle = 40, thin = 0.55, thick = 1.25 },
        wobble = 0.12, colour = INK },
    ring = { r = 9, hall = 6, width = 1.4, alpha = 0.92, turns = 1.12, n = 40, step = 2.5, wobble = 0.06, colour = RUBRIC },
    label = { size = 12, off = 12, hallOff = 10 },
    layers = {
        greens = { "BACKGROUND", 0 }, glazes = { "BACKGROUND", 3 }, water = { "BORDER", 0 },
        rim = { "BORDER", 3 }, roads = { "BORDER", 4 }, rings = { "ARTWORK", 0 },
    },
}
for _, name in ipairs({ "greens", "glazes", "water" }) do Art.LOOK.layers[name].wash = true end

-- The places, by the data's key: the bases (Matches.BASES' order and keys)
-- and the two halls.
Art.PLACES = {
    { key = "stables", poi = "stables" },
    { key = "blacksmith", poi = "blacksmith" },
    { key = "lumbermill", poi = "lumber_mill" },
    { key = "mine", poi = "gold_mine" },
    { key = "farm", poi = "farm" },
    { key = "trollbane", poi = "trollbane_hall", hall = true },
    { key = "defilers", poi = "defilers_den", hall = true, left = true },
}

local function Data() return ns.UI.ArathiMapData end

-- A point of the art on the page: x, y px at `place` { x, y, size }.
function Art.At(place, ax, ay)
    local V = Art.VIEW
    local k = place.size / V.w
    return place.x + (ax - V.x0) * k, place.y + (ay - V.y0) * k
end

-- A place's ring's middle on the page, by key ("blacksmith"), or nil.
function Art.Place(place, key)
    for _, p in ipairs(Art.PLACES) do
        if p.key == key then
            local at = Data().pois[p.poi]
            return Art.At(place, at[1], at[2])
        end
    end
end

local function Flat(place, line)
    local o = {}
    for i = 1, #line, 2 do o[i], o[i + 1] = Art.At(place, line[i], line[i + 1]) end
    return o
end

-- Every primitive tagged with its draw layer, and toned.
local function Tone(list, from, layer, base)
    local T = Art.LOOK.tone
    local function Grey(r, g, b)
        local y = 0.3 * r + 0.59 * g + 0.11 * b
        return y + (r - y) * T.sat, y + (g - y) * T.sat, y + (b - y) * T.sat
    end
    for i = from, #list do
        local p = list[i]
        p.draw = { layer, min(7, base + (p.layer or 0)) }
        p.r, p.g, p.b = Grey(p.r, p.g, p.b)
        p.a = p.a * T.alpha
        if p.to then
            local r, g, b = Grey(p.to[1], p.to[2], p.to[3])
            p.to = { r, g, b, p.to[4] * T.alpha }
        end
    end
end

-- A closed or open pen line through flat points, the art's pen: `width`
-- px, the nib's share, a slow wobble seeded.
local function PenLine(out, pts, width, alpha, colour, seed, smooth, step, nib, wobble)
    local Pen = ns.UI.Pen
    local P = Pen.Resample(Pen.Chaikin(pts, smooth), step)
    if #P < 2 then return end
    local M = Pen.Mitres(P)
    local n = #P
    Pen.Stroke(out, 0, P, M, function(i)
        local a, b = P[max(i - 1, 1)], P[min(i + 1, n)]
        return width / 2 * Pen.Nib(b.x - a.x, b.y - a.y, nib) * (1 + wobble * sin(i * 0.37 + seed))
    end, function() return 0 end, function() return alpha end, colour)
end

-- The map ends at its window, as the plates' art does at their neat line
-- (the mockup's crop): a wash is cut at it (its corners held to it: the
-- fill's bands are level, so that is exact for them and near enough for a
-- strip of water), a pen stroke that crosses it is left out (a hachure's
-- flick), anything wholly outside too.
local function Clip(list, place, wash)
    local x0, y0, x1, y1 = place.x, place.y, place.x + place.size, place.y + place.size
    local out = {}
    local function In(x, y) return x >= x0 and x <= x1 and y >= y0 and y <= y1 end
    for _, p in ipairs(list) do
        if p.k == "d" then
            if In(p.x, p.y) then out[#out + 1] = p end
        else
            local n = (In(p.x1, p.y1) and 1 or 0) + (In(p.x2, p.y2) and 1 or 0) + (In(p.x3, p.y3) and 1 or 0)
                + (In(p.x4, p.y4) and 1 or 0)
            if n == 4 then
                out[#out + 1] = p
            elseif wash and not (max(p.x1, p.x2, p.x3, p.x4) < x0 or min(p.x1, p.x2, p.x3, p.x4) > x1
                or max(p.y1, p.y2, p.y3, p.y4) < y0 or min(p.y1, p.y2, p.y3, p.y4) > y1) then
                for i = 1, 4 do
                    p["x" .. i] = max(x0, min(x1, p["x" .. i]))
                    p["y" .. i] = max(y0, min(y1, p["y" .. i]))
                end
                out[#out + 1] = p
            end
        end
    end
    return out
end

local cache = {}

-- The map's primitives at `place` { x, y, size } (page px), in draw order:
-- the pen's and the wash's { k = "q" | "d", ... } with `draw` and, on a
-- gradient quad, `to`. And how many of each part: { greens, glazes, water,
-- rim, roads, rings }. Built once per place.
function Art.Prims(place)
    local key = ("%g:%g:%g"):format(place.x, place.y, place.size)
    if cache[key] then return cache[key].prims, cache[key].counts end
    local D = Data()
    local W, R, LK = ns.UI.InkWash, ns.UI.InkRelief, Art.LOOK
    local k = place.size / Art.VIEW.w
    local out, counts = {}, {}
    local function Part(name, list)
        local from = #out + 1
        for _, p in ipairs(Clip(list, place, LK.layers[name].wash)) do out[#out + 1] = p end
        local layer = LK.layers[name]
        Tone(out, from, layer[1], layer[2])
        counts[name] = (counts[name] or 0) + #out - from + 1
    end

    -- The greens: the valley less its water.
    local C = W.COLOUR
    local floorColour = { (C.grass[1] + C.grassAlt[1]) / 2, (C.grass[2] + C.grassAlt[2]) / 2,
        (C.grass[3] + C.grassAlt[3]) / 2 }
    local rings = { Flat(place, D.valley) }
    for _, h in ipairs(D.holes) do rings[#rings + 1] = Flat(place, h) end
    Part("greens", W.Area(rings, { seed = 5, cap = 99999, colour = floorColour,
        look = { fill = LK.greens.fill, simplify = LK.greens.simplify, step = LK.greens.step * k } }))

    -- The glazes: soft, no edge, no grain.
    local G = LK.glaze
    local function Soft(fill, seed, step, simplify)
        return { soft = true, seed = seed, cap = 99999, look = { fill = fill, grain = false, simplify = simplify or 0.8,
            step = step * k, shade = { width = { 7 * k, 15 * k }, alpha = { 0, 0 }, wave = 70 * k, bend = 0.8, hue = 0 } } }
    end
    local glazes = {}
    for i, r in ipairs(D.glazes) do
        for _, p in ipairs(W.Area({ Flat(place, r) }, Soft(G.fill, 100 + i, G.step))) do glazes[#glazes + 1] = p end
    end
    for i, r in ipairs(D.rocks) do
        local o = Soft(G.rock, 300 + i, G.rockStep, G.rockSimplify)
        o.colour = G.rockColour
        for _, p in ipairs(W.Area({ Flat(place, r) }, o)) do glazes[#glazes + 1] = p end
    end
    Part("glazes", glazes)

    -- The water.
    local V = Art.VIEW
    local water = W.Place(D.water, place.x - V.x0 * k, place.y - V.y0 * k, k)
    Part("water", (W.Build(water, { seed = 7, cap = 99999 })))

    -- The rim and its hachures, clear of the roads and of the water as wide
    -- as it is.
    local avoid, wet = {}, {}
    for _, r in ipairs(D.roads) do avoid[#avoid + 1] = Flat(place, r) end
    for _, st in ipairs(water) do
        local line, widest = {}, 0
        for i = 1, #st, 3 do
            line[#line + 1], line[#line + 2] = st[i], st[i + 1]
            widest = max(widest, st[i + 2])
        end
        if st.closed then line[#line + 1], line[#line + 2] = line[1], line[2] end
        line.r = widest
        avoid[#avoid + 1] = line
        wet[#wet + 1] = line
    end
    local rim = Flat(place, D.valley)
    local relief = {}
    R.Edge(relief, rim, { closed = true, seed = 11, avoid = wet })
    local s = 0
    for i = 1, #rim - 2, 2 do s = s + rim[i] * rim[i + 3] - rim[i + 2] * rim[i + 1] end
    R.Hachures(relief, rim, { closed = true, side = s > 0 and 1 or -1, from = "foot", seed = 12, avoid = avoid, scale = k })
    Part("rim", relief)

    -- The roads, by the pen.
    local RD = LK.road
    local roads = {}
    for i, r in ipairs(D.roads) do
        PenLine(roads, Flat(place, r), RD.width * k, RD.alpha, RD.colour, i - 1, RD.smooth, RD.step, RD.nib, RD.wobble)
    end
    Part("roads", roads)

    -- The rings: a little more than once round, the ends overlapping.
    local RG = LK.ring
    local ringsOut = {}
    for i, p in ipairs(Art.PLACES) do
        local at = D.pois[p.poi]
        local x, y = Art.At(place, at[1], at[2])
        local r = (p.hall and RG.hall or RG.r) * k
        local rand = ns.UI.Pen.Random(i * 7 + 3)
        local a0, pts = rand() * 6.28, {}
        for j = 0, RG.n do
            local t = a0 + 2 * pi * RG.turns * j / RG.n
            local g = 1 + RG.wobble * sin(3 * t + i)
            pts[#pts + 1] = x + r * g * cos(t)
            pts[#pts + 1] = y + r * g * sin(t)
        end
        PenLine(ringsOut, pts, RG.width * k, RG.alpha, RG.colour, i, 0, RG.step, RD.nib, RD.wobble)
    end
    Part("rings", ringsOut)

    cache[key] = { prims = out, counts = counts }
    return out, counts
end

-- The places' names: { key, x (where the words start, or end with `right`),
-- y (their middle), right, size, hall }, at `place`.
function Art.Labels(place)
    local D, LB = Data(), Art.LOOK.label
    local k = place.size / Art.VIEW.w
    local out = {}
    for _, p in ipairs(Art.PLACES) do
        local at = D.pois[p.poi]
        local x, y = Art.At(place, at[1], at[2])
        local off = (p.hall and LB.hallOff or LB.off) * k
        out[#out + 1] = { key = p.key, x = p.left and x - off or x + off, y = y, right = p.left, size = LB.size * k,
            hall = p.hall }
    end
    return out
end
