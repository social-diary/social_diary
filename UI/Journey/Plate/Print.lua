-- A plate as a thing on the page: the card's thickness and shadow, its
-- photo corners, glue and lifted corner, and the print itself, its neat
-- line, mat, vignette and the map's art. One of the plate's four files:
-- the spec is the header of Plate.lua in this folder, whose New asks
-- Parts.Print here to build this part of each plate.

local addonName, ns = ...

local Style = ns.Style
local Plate = ns.UI.JourneyPlate
local Parts = Plate.Parts
local Clamp = Parts.Clamp
local LayerSize = Plate.LayerSize
local PLATE = Plate.PLATE

-- The neat line round the art: ink at `alpha`, `inner` px hugging it, then
-- a `gap` and an `outer` hairline, as the mockup's double rule.
local FRAME = { inner = 1.5, gap = 1.5, outer = 1, alpha = 0.65 }
-- The print's edges darken a little, as an old print does: a band `depth`
-- (a share of the art box's shorter side) inside each side of the neat
-- line, in `tint`, from `alpha` at the edge to nothing, each side's alpha
-- given or taken `uneven` of itself (seeded per plate). Darker toward the
-- bottom right, away from the light. Under the ink: the trail, the marks
-- and the pins lie over it, so they read as they did. None laid flat.
local VIGNETTE = { depth = 0.14, tint = { 0.30, 0.20, 0.08 }, uneven = 0.3,
    alpha = { top = 0.08, left = 0.09, bottom = 0.15, right = 0.13 } }

-- The card's thickness: lit from the top left, its top and left cut edges
-- catch the light (a `width` px line `at` px from the card's edge, -1 on
-- the cut itself, over the card's ink outline, in warm `light` at
-- `lightAlpha`: a catch-light, barely there), its bottom and right edges
-- fall away (a line inside them in ink at `darkAlpha`). None laid flat.
-- (10 Oct, in the client: a line inside the edge at .55 read as a white
-- bevel, a picture frame.)
local THICKNESS = { width = 1, at = -1, light = { 1, 0.95, 0.82 }, lightAlpha = 0.22, darkAlpha = 0.32 }
-- The card's shadow on the page, cast from its height as the loose sheet's
-- is (UI/Paper/Sheet.lua's LIFT): gradient bands along its right and bottom
-- edges, turned with the card, never discs or rings (9 Oct, in the
-- client: discs read as rings). Where the card is glued (height 0) it falls
-- `out` px down and to the right and fades out over `blur` px more, from
-- `alpha` under the card's edge; where it stands `h` px off the page (a
-- lifted corner, LIFT.height), `out` + `gain` * h and `blur` + `spread` *
-- h, so the lifted corner's shadow is further out, wider and softer. Over
-- it, a thin `core` where the card touches the page: `out` px of ink at
-- `alpha`, fading to nothing toward a lifted corner (it does not touch
-- there). The two bands meet on a mitre at the bottom right. Their ends
-- at the top right and bottom left start in a slant, soft. A lifted corner
-- reaches at most `out` + `blur` + (`gain` + `spread`) * LIFT.height px past
-- the card: 9.9, inside the page's 10 px margin (the full page's and the
-- three-plate layout's lifted corners lie 10 px from the page's edge).
-- Glued, a dark contact line about 1.5 px and a soft band about 4.5 px; the
-- lifted corner's band is about twice as wide at the same darkness under
-- the card, so it reads as standing off the page. None laid flat.
-- (10 Oct, in the client: at out 1.2, blur 3.4, .20, core .30, a plate
-- looked pasted on, with no thickness.)
local SHADOW = { out = 1.0, blur = 3.5, alpha = 0.28, gain = 0.30, spread = 0.60,
    core = { out = 1.5, alpha = 0.40 } }

-- Photo corners: folded pockets of dark brown kraft (black read as holes
-- in the page, 9 Oct), `out` px past the card's corner, `scale` of the
-- slot's `pc` (the page's LAYOUT), in `ink` at `alpha`, each a shade
-- lighter or darker by `uneven` (seeded). Their diagonal is a fold: lit
-- from the top left, the fold of a lower right corner faces the light and
-- catches it, an upper left one faces away: a `fold` px line along it in
-- `light` at `lo` (facing away) to `hi` (facing the light). Each throws a
-- small shadow `shadow` = { right, down, alpha } in `shade`, so it stands
-- on the page and its fold on the print. Laid flat: the pocket alone. Where
-- corners cannot move, an L of two strips `strip` px wide, no fold.
-- (10 Oct, in the client: at .12 to .75 in { .78, .64, .45 } the fold could
-- not be seen: an upper right or lower left corner, half facing the light,
-- got .44. Now those get .6 in a paler light.)
local MOUNT = { out = 3.5, scale = 0.7, ink = { 0.29, 0.19, 0.105 }, alpha = 0.95, uneven = 0.08,
    fold = 1, light = { 0.88, 0.76, 0.56 }, lo = 0.20, hi = 1.0,
    shadow = { 1.1, 1.4, 0.34 }, shade = { 0.08, 0.05, 0.02 }, strip = 3 }
-- Dried glue squeezed out at the edges, amber, a little darker than the
-- page and glossy: `count` beads (at least, at most) just past the card's
-- edge, on sides drawn from `sides` (mostly the bottom and the right,
-- where the thumb pressed), each `length` (a share of its side, within)
-- and `bead` px at its fattest (within), tapering to nothing at both ends,
-- in `tint` at `alpha` (within) at its middle. They lie over the card's
-- soft shadow and under its contact line, so the shadow does not swallow
-- them. Along its crest a `gloss` line, `width` px, `length` of the bead,
-- in `tint` at `alpha`, brightest at its end toward the light: the gloss
-- is what says glue, never dirt. All seeded per plate (its map and slot),
-- so it is glued the same way every time it opens. Laid flat, none.
-- (9 Oct, in the client: discs of glue read as smudges; a uniform 1.5 px
-- bead at .10 read as nothing. 10 Oct: beads up to 2.6 px at .32 under
-- the shadow, with a .7 px gloss, could not be seen at all.)
local GLUE = {
    tint = { 0.45, 0.31, 0.10 }, count = { 3, 5 }, length = { 0.05, 0.14 }, bead = { 2.0, 3.2 },
    alpha = { 0.32, 0.46 }, sides = { "bottom", "right", "bottom", "right", "top", "bottom", "right", "left" },
    gloss = { tint = { 1, 0.96, 0.82 }, alpha = 0.60, width = 1, length = 0.6 },
}
-- A corner come unstuck: it stands `height` px off the page at the
-- corner, falling to the glued card over `reach` px along both edges
-- (its shadow is SHADOW's, from that height). It slopes away from the
-- top-left light, so `box` of the card at it darkens toward the corner
-- (to about `shade`), enough to be seen as a slope at the book's size.
-- (10 Oct, in the client: at .16 over 40 by 34 px it was not.)
local LIFT = { height = 6, reach = 46, box = { 50, 42 }, shade = { br = 0.28, bl = 0.22 } }
-- The mat over the card's margin: the card's stock and its grain (as
-- UI/Paper/Sheet.lua lays it), over the picture, under the neat line.
local MAT = { grain = 0.14 }
-- A point this far past the art's edge (px) is still on it.
local EDGE = 0.5

--------------------------------------------------------------------------
-- A plate's mount and map
--------------------------------------------------------------------------

-- `shared` is New's (Plate.lua): the plate, its frames, pools and
-- primitives, under the names they have there. Gives back DrawMount and
-- DrawArt on it.
function Parts.Print(shared)
    local P, INK, INK_STRONG = Style.PAPER, Style.INK, Style.INK_STRONG
    local plate, view, K, clip = shared.plate, shared.view, shared.K, shared.clip
    local Place, Split, Bend, Quad = K.Place, K.Split, K.Bend, K.Quad
    local shadowPool, gluePool, corePool = shared.shadowPool, shared.gluePool, shared.corePool
    local backgroundPool, tilePool, exploredPool = shared.backgroundPool, shared.tilePool, shared.exploredPool
    local vignettePool, glossPool, matPool = shared.vignettePool, shared.glossPool, shared.matPool
    local matGrainPool, edgePool, framePool = shared.matGrainPool, shared.edgePool, shared.framePool
    local liftShadePool, cornerShadowPool = shared.liftShadePool, shared.cornerShadowPool
    local cornerPool, foldPool = shared.cornerPool, shared.foldPool
    local Fill = shared.Fill

    ----------------------------------------------------------------------
    -- The mount: the card's thickness and shadow, glue, a lifted corner,
    -- photo corners

    local Noise = Style.Noise

    -- What a plate's unevenness grows from: its map and its slot, so the
    -- same plate is glued the same way every time it opens.
    local function Seed()
        local s = plate.slot
        return (plate.mapID or 0) * 0.618 + (s.x or 0) * 1.37 + (s.y or 0) * 2.11 + s.w * 0.07 + s.h * 0.13
    end

    -- A texture over four points of the card (K.Quad); where the client
    -- cannot move corners, the box x, y, w, h placed whole instead. Says
    -- which it was.
    local function QuadOr(texture, x1, y1, x2, y2, x3, y3, x4, y4, x, y, w, h)
        if Quad(texture, x1, y1, x2, y2, x3, y3, x4, y4) then return true end
        Place(texture, x, y, w, h)
        return false
    end

    -- How high the card stands at a point of its edge: a lifted corner's
    -- LIFT.height, falling to nothing over LIFT.reach along either edge
    -- that meets there; 0 where it is glued. A print lying loose (the
    -- slot's `height`, a stranger's glimpse: UI/Journal/PersonPlate.lua's
    -- LOOSE) stands that high all round, under any lifted corner.
    local function Height(x, y)
        local s = plate.slot
        local base = s.height or 0
        if not s.lift then return base end
        local d = math.max(math.abs(x - (s.lift == "br" and s.w or 0)), math.abs(y - s.h))
        return base + LIFT.height * math.max(0, 1 - d / LIFT.reach)
    end

    -- How far out the shadow falls at a height, and how far it blurs.
    local function Fall(h)
        return SHADOW.out + SHADOW.gain * h, SHADOW.blur + SHADOW.spread * h
    end

    -- Where along an edge `length` long the card's height changes: its two
    -- ends, and where a lifted corner's reach ends (`at` the start or the
    -- end of the edge, or nil).
    local function Stations(length, at)
        local reach = math.min(LIFT.reach, length)
        if at == "end" then return { 0, length - reach, length } end
        if at == "start" then return { 0, reach, length } end
        return { 0, length }
    end

    -- The card's shadow on the page (SHADOW): a soft band and a core
    -- along its bottom and its right edge, in pieces between the stations,
    -- each piece's ends falling from their height. The bands meet on a
    -- mitre at the bottom right; their other ends start in a slant. A
    -- piece is a gradient across (soft) or along (core) and turns with the
    -- card. Returns how many pieces stand off the page (a lifted corner's).
    local function CastShadow(W, H)
        local lift, I, C = plate.slot.lift, INK, SHADOW.core
        local c = C.out
        local lifted = 0
        -- A print lying loose (the slot's `height`) is paler for standing
        -- higher, by the house light's own fade (UI/Paper/Light.lua's
        -- LIFT.fade); a glued card's (height nil) is SHADOW.alpha as tuned.
        local softAlpha = SHADOW.alpha / (1 + ns.UI.Light.LIFT.fade * (plate.slot.height or 0))

        -- A point of an edge's soft band, from a station: its inner end
        -- (under the card) and its outer end, out and blurred.
        local function BottomSoft(x, first, last)
            local d, b = Fall(Height(x, H))
            if last then return W - 1, H - 1, W + d + b, H + d + b, d + b end
            if first then return d + b, H - 1, d, H + d + b, d + b end
            return x + d, H - 1, x + d, H + d + b, d + b
        end
        local function RightSoft(y, first, last)
            local d, b = Fall(Height(W, y))
            if last then return W - 1, H - 1, W + d + b, H + d + b, d + b end
            if first then return W - 1, d + b, W + d + b, d, d + b end
            return W - 1, y + d, W + d + b, y + d, d + b
        end
        -- The core where the card touches: as dark as it touches.
        local function Touch(x, y)
            return C.alpha * math.max(0, 1 - Height(x, y) / LIFT.height)
        end
        local function BottomCore(x, first, last)
            if last then return W - 1, H - 1, W + c, H + c end
            if first then return 0.5 + c, H - 1, 0.5, H + c end
            return x, H - 1, x, H + c
        end
        local function RightCore(y, first, last)
            if last then return W - 1, H - 1, W + c, H + c end
            if first then return W - 1, 0.5 + c, W + c, 0.5 end
            return W - 1, y, W + c, y
        end

        -- Along the bottom.
        local xs = Stations(W, lift == "br" and "end" or lift == "bl" and "start" or nil)
        for k = 1, #xs - 1 do
            local first, last = k == 1, k == #xs - 1
            local ix1, iy1, ox1, oy1, r1 = BottomSoft(xs[k], first, false)
            local ix2, iy2, ox2, oy2, r2 = BottomSoft(xs[k + 1], false, last)
            local soft = shadowPool:Next()
            -- VERTICAL runs from the bottom up: clear outside, dark inside.
            Style.Shade(soft, "VERTICAL", I[1], I[2], I[3], 0, softAlpha)
            QuadOr(soft, ix1, iy1, ix2, iy2, ox2, oy2, ox1, oy1,
                ox1, H - 1, (last and ox2 or ix2) - ox1, math.max(r1, r2) + 1)
            local a1, a2 = Touch(xs[k], H), Touch(xs[k + 1], H)
            local jx1, jy1, px1, py1 = BottomCore(xs[k], first, false)
            local jx2, jy2, px2, py2 = BottomCore(xs[k + 1], false, last)
            local core = corePool:Next()
            Style.Shade(core, "HORIZONTAL", I[1], I[2], I[3], a1, a2)
            QuadOr(core, jx1, jy1, jx2, jy2, px2, py2, px1, py1, px1, H - 1, px2 - px1, c + 1)
            if Height(xs[k], H) > 0 or Height(xs[k + 1], H) > 0 then lifted = lifted + 2 end
        end

        -- Down the right side.
        local ys = Stations(H, lift == "br" and "end" or nil)
        for k = 1, #ys - 1 do
            local first, last = k == 1, k == #ys - 1
            local ix1, iy1, ox1, oy1, r1 = RightSoft(ys[k], first, false)
            local ix2, iy2, ox2, oy2, r2 = RightSoft(ys[k + 1], false, last)
            local soft = shadowPool:Next()
            Style.Shade(soft, "HORIZONTAL", I[1], I[2], I[3], softAlpha, 0)
            QuadOr(soft, ix1, iy1, ox1, oy1, ox2, oy2, ix2, iy2,
                W - 1, oy1, math.max(r1, r2) + 1, (last and H - 1 or oy2) - oy1)
            local a1, a2 = Touch(W, ys[k]), Touch(W, ys[k + 1])
            local jx1, jy1, px1, py1 = RightCore(ys[k], first, false)
            local jx2, jy2, px2, py2 = RightCore(ys[k + 1], false, last)
            local core = corePool:Next()
            -- From the bottom (the later station) up.
            Style.Shade(core, "VERTICAL", I[1], I[2], I[3], a2, a1)
            QuadOr(core, jx1, jy1, px1, py1, px2, py2, jx2, jy2, W - 1, py1, c + 1, (last and H - 1 or jy2) - py1)
            if Height(W, ys[k]) > 0 or Height(W, ys[k + 1]) > 0 then lifted = lifted + 2 end
        end
        -- For the tests: how far past the card it reaches, glued and at a
        -- lifted corner.
        local d0, b0 = Fall(0)
        local d1, b1 = Fall(lift and LIFT.height or 0)
        plate.reach = { glued = d0 + b0, lifted = d1 + b1 }
        return lifted
    end

    -- The card's thickness (THICKNESS): its top and left cut edges catching
    -- the light, on the cut (`at`), its bottom and right edges in shade, a
    -- line inside each.
    local function Edges(W, H)
        local E = THICKNESS
        local w, L, a = E.width, E.light, E.at or 0
        for _, e in ipairs({ { a, a, W - a - w, w, true }, { a, a + w, w, H - 2 * w - a, true }, { 0, H - w, W, w },
            { W - w, w, w, H - 2 * w } }) do
            local texture = edgePool:Next()
            if e[5] then
                Fill(texture, L[1], L[2], L[3], E.lightAlpha)
            else
                Fill(texture, INK[1], INK[2], INK[3], E.darkAlpha)
            end
            Place(texture, e[1], e[2], e[3], e[4])
        end
    end

    -- A photo corner's triangle on the card, in K.Quad's order: two of its
    -- corners on one point.
    local function CornerAt(which, W, H, size)
        local o = MOUNT.out
        if which == "tl" then return -o, -o, size - o, -o, -o, size - o, -o, size - o end
        if which == "tr" then return W - size + o, -o, W + o, -o, W + o, size - o, W + o, size - o end
        if which == "bl" then return -o, H - size + o, -o, H - size + o, size - o, H + o, -o, H + o end
        return W + o, H - size + o, W + o, H - size + o, W + o, H + o, W - size + o, H + o
    end

    -- A corner's fold, its diagonal: the two ends, and which way it faces
    -- (toward the print's middle), as a unit vector, y down.
    local R2 = math.sqrt(0.5)
    local function FoldAt(which, W, H, size)
        local x1, y1, x2, y2, x3, y3, x4, y4 = CornerAt(which, W, H, size)
        if which == "tl" then return x2, y2, x3, y3, R2, R2 end
        if which == "tr" then return x1, y1, x3, y3, -R2, R2 end
        if which == "bl" then return x1, y1, x3, y3, R2, -R2 end
        return x1, y1, x4, y4, -R2, -R2
    end

    -- Where corners cannot move: an L of two strips along its outer edges.
    local function CornerStrips(which, W, H, size, dx, dy, colour, alpha, pool)
        local o, t = MOUNT.out, MOUNT.strip
        local left = (which == "tl" or which == "bl") and -o or W + o - size
        local top = (which == "tl" or which == "tr") and -o or H + o - size
        local hy = (which == "tl" or which == "tr") and -o or H + o - t
        local vx = (which == "tl" or which == "bl") and -o or W + o - t
        for _, strip in ipairs({ { left, hy, size, t }, { vx, top, t, size } }) do
            local texture = pool:Next()
            Fill(texture, colour[1], colour[2], colour[3], alpha)
            Place(texture, strip[1] + dx, strip[2] + dy, strip[3], strip[4])
        end
    end

    -- A photo corner (MOUNT): its shadow, the kraft pocket a shade of its
    -- own, and the light on its fold, by how the fold faces the top-left
    -- light. Laid flat, the pocket alone.
    local function Corner(which, W, H, pc, flat, seed)
        local size = pc * MOUNT.scale
        local x1, y1, x2, y2, x3, y3, x4, y4 = CornerAt(which, W, H, size)
        local sh, M = MOUNT.shadow, MOUNT.ink
        local tone = 1 + (Noise(seed) - 0.5) * 2 * MOUNT.uneven
        local layers = { { cornerPool, 0, 0, { M[1] * tone, M[2] * tone, M[3] * tone }, MOUNT.alpha } }
        if not flat then table.insert(layers, 1, { cornerShadowPool, sh[1], sh[2], MOUNT.shade, sh[3] }) end
        for _, l in ipairs(layers) do
            local pool, dx, dy, colour, alpha = l[1], l[2], l[3], l[4], l[5]
            if view.canBend then
                local texture = pool:Next()
                Fill(texture, colour[1], colour[2], colour[3], alpha)
                Quad(texture, x1 + dx, y1 + dy, x2 + dx, y2 + dy, x3 + dx, y3 + dy, x4 + dx, y4 + dy)
            else
                CornerStrips(which, W, H, size, dx, dy, colour, alpha, pool)
            end
        end
        if flat or not view.canBend then return end
        -- The fold: a line just inside the diagonal, its ends drawn in so
        -- it stays on the pocket as it narrows to its tips.
        local ax, ay, bx, by, nx, ny = FoldAt(which, W, H, size)
        local f = MOUNT.fold
        local len = math.sqrt((bx - ax) ^ 2 + (by - ay) ^ 2)
        local ux, uy = (bx - ax) / len, (by - ay) / len
        ax, ay, bx, by = ax + ux * f * 1.5, ay + uy * f * 1.5, bx - ux * f * 1.5, by - uy * f * 1.5
        -- Facing the light at the top left (-1, -1): 1; away: -1.
        local facing = (-nx - ny) * R2
        local L = MOUNT.light
        local fold = foldPool:Next()
        Fill(fold, L[1], L[2], L[3], MOUNT.lo + (MOUNT.hi - MOUNT.lo) * (facing + 1) / 2)
        Quad(fold, ax - nx * f, ay - ny * f, bx - nx * f, by - ny * f, bx, by, ax, ay)
    end

    -- A lifted corner's shade on the card: two soft edges crossing at the
    -- corner, darkest where they meet.
    local function LiftShade(which, W, H)
        local bw, bh = LIFT.box[1], LIFT.box[2]
        local a = LIFT.shade[which] / 2
        local x = which == "br" and W - bw or 0
        local across = liftShadePool:Next()
        Style.Shade(across, "HORIZONTAL", INK[1], INK[2], INK[3], which == "br" and 0 or a, which == "br" and a or 0)
        Place(across, x, H - bh, bw, bh)
        local down = liftShadePool:Next()
        Style.Shade(down, "VERTICAL", INK[1], INK[2], INK[3], a, 0)
        Place(down, x, H - bh, bw, bh)
    end

    -- A point `u` along a side and `v` out from it (GLUE): the card's
    -- edge at v = 0, the page beyond.
    local function Out(side, u, v, W, H)
        if side == "top" then return u, -v end
        if side == "bottom" then return u, H + v end
        if side == "left" then return -v, u end
        return W + v, u
    end

    -- One bead of glue: two halves, each a taper from a hair at its end to
    -- `fat` px at its middle, fading in toward the middle; and a gloss
    -- down its middle, brightest toward the light (the left, or the top).
    -- Where corners cannot move, each half is a box half as fat.
    local function Bead(side, mid, length, fat, alpha, W, H)
        local T, across = GLUE.tint, side == "top" or side == "bottom"
        local half = length / 2
        for k = 0, 1 do
            local u0, u1 = mid - half + k * half, mid + k * half
            local t0, t1 = k == 0 and 0.3 or fat, k == 0 and fat or 0.3
            local bead = gluePool:Next()
            local from, to = k == 0 and 0 or alpha, k == 0 and alpha or 0
            local x1, y1 = Out(side, u0, -0.5, W, H)
            local x2, y2 = Out(side, u1, -0.5, W, H)
            local x3, y3 = Out(side, u1, t1, W, H)
            local x4, y4 = Out(side, u0, t0, W, H)
            if view.canBend then
                Style.Shade(bead, "HORIZONTAL", T[1], T[2], T[3], from, to)
                Quad(bead, x1, y1, x2, y2, x3, y3, x4, y4)
            elseif across then
                Style.Shade(bead, "HORIZONTAL", T[1], T[2], T[3], from, to)
                Place(bead, u0, side == "top" and -fat / 2 or H, half, fat / 2)
            else
                -- VERTICAL runs from the bottom up.
                Style.Shade(bead, "VERTICAL", T[1], T[2], T[3], to, from)
                Place(bead, side == "left" and -fat / 2 or W, u0, fat / 2, half)
            end
        end
        local G = GLUE.gloss
        local g = length * G.length
        local gloss = glossPool:Next()
        local gx, gy = Out(side, mid - g / 2, fat * 0.4 + G.width / 2, W, H)
        if across then
            Style.Shade(gloss, "HORIZONTAL", G.tint[1], G.tint[2], G.tint[3], G.alpha, 0)
            Place(gloss, gx, gy - G.width, g, G.width)
        else
            Style.Shade(gloss, "VERTICAL", G.tint[1], G.tint[2], G.tint[3], 0, G.alpha)
            Place(gloss, side == "left" and gx or gx - G.width, gy, G.width, g)
        end
    end

    -- Glue squeezed out from under the card (GLUE): a few beads, where and
    -- how long, fat and dark each by the plate's seed.
    local function Glue(W, H, seed)
        local G = GLUE
        local count = G.count[1] + math.floor(Noise(seed) * (G.count[2] - G.count[1] + 1))
        for k = 1, count do
            local r = seed + k * 7.31
            local side = G.sides[1 + math.floor(Noise(r) * #G.sides)]
            local L = (side == "top" or side == "bottom") and W or H
            local length = L * (G.length[1] + Noise(r + 1) * (G.length[2] - G.length[1]))
            local mid = length / 2 + Noise(r + 2) * (L - length)
            local fat = G.bead[1] + Noise(r + 3) * (G.bead[2] - G.bead[1])
            local alpha = G.alpha[1] + Noise(r + 4) * (G.alpha[2] - G.alpha[1])
            -- None where a corner came unstuck: it pulled its glue away.
            local x0, y0 = Out(side, mid - length / 2, 0, W, H)
            local x1, y1 = Out(side, mid + length / 2, 0, W, H)
            if Height(x0, y0) == 0 and Height(x1, y1) == 0 then Bead(side, mid, length, fat, alpha, W, H) end
        end
    end

    -- How it is held and how it stands: its shadow, its edges, glue, a
    -- corner come unstuck, photo corners. Laid flat, only the corners,
    -- lying flat on it.
    local function DrawMount()
        local s, flat = plate.slot, view.flat
        local W, H, seed = s.w, s.h, Seed()
        local counts = plate.counts
        local glue, corners, lifted = gluePool.used + glossPool.used, cornerPool.used, 0
        plate.reach = nil
        if not flat then
            lifted = CastShadow(W, H)
            Edges(W, H)
            -- A print lying loose (`loose`: a stranger's glimpse, nothing
            -- glued yet) has no glue squeezed out from under it.
            if not s.loose then Glue(W, H, seed) end
            if s.lift then LiftShade(s.lift, W, H) end
        end
        for i, which in ipairs(s.corners or {}) do Corner(which, W, H, s.pc or 24, flat, seed + i * 3.7) end
        -- For the tests: what holds it and how it stands.
        counts.glue, counts.gloss = gluePool.used + glossPool.used - glue, glossPool.used
        counts.lift = lifted + liftShadePool.used
        counts.corners, counts.folds = cornerPool.used - corners, foldPool.used
        counts.shadow, counts.core, counts.edges = shadowPool.used, corePool.used, edgePool.used
    end

    ----------------------------------------------------------------------
    -- The map

    local function Ink(x0, y0, x1, y1)
        Split(x0, y0, x1, y1, function(a, b, c, d, light)
            local texture = framePool:Next()
            Fill(texture, INK_STRONG[1] * light, INK_STRONG[2] * light, INK_STRONG[3] * light, FRAME.alpha)
            Bend(texture, a, b, c, d)
        end)
    end

    -- The neat line: a rule hugging the art, a gap, a hairline.
    local function PrintFrame(x0, y0, x1, y1)
        for _, ring in ipairs({ { 0, FRAME.inner }, { FRAME.inner + FRAME.gap, FRAME.outer } }) do
            local d, w = ring[1], ring[2]
            Ink(x0 - d - w, y0 - d - w, x1 + d + w, y0 - d)
            Ink(x0 - d - w, y1 + d, x1 + d + w, y1 + d + w)
            Ink(x0 - d - w, y0 - d, x0 - d, y1 + d)
            Ink(x1 + d, y0 - d, x1 + d + w, y1 + d)
        end
    end

    -- The mat: the card's stock over its margin, round the art box, so the
    -- picture leaning in never shows past the neat line. And the clip
    -- round the box the turned art covers.
    local grainPath = Style.Art("grain")
    local function Mat(ax, ay, aw, ah)
        local s = plate.slot
        local W, H = s.w, s.h
        local C = view.paper or P
        for _, r in ipairs({ { 0, 0, W, ay }, { 0, ay + ah, W, H }, { 0, ay, ax, ay + ah }, { ax + aw, ay, W, ay + ah } }) do
            local mat = matPool:Next()
            Fill(mat, C[1], C[2], C[3], 1)
            Place(mat, r[1], r[2], r[3] - r[1], r[4] - r[2])
            if grainPath then
                local grain = matGrainPool:Next()
                grain:SetTexture(grainPath)
                grain:SetVertexColor(1, 1, 1, 1)
                grain:SetAlpha(MAT.grain * Style.GrainStrength())
                grain:SetTexCoord(r[1] / W, r[3] / W, r[2] / H, r[4] / H)
                Place(grain, r[1], r[2], r[3] - r[1], r[4] - r[2])
            end
        end
        local a = math.abs(view.turn or 0)
        local c, sn = math.cos(a), math.sin(a)
        clip:SetSize(aw * c + ah * sn, aw * sn + ah * c)
    end

    -- The window of art into the art box (plain paper where there is none),
    -- and how a point of the map lands on the card: At(x, y) is nil off the
    -- window, or `clamped` to its edge.
    -- The print's darkened edges (VIGNETTE): a band inside each side of
    -- the art box, each side's darkness a little its own (seeded).
    local function Vignette(ax, ay, aw, ah)
        local V, T = VIGNETTE, VIGNETTE.tint
        local d, seed = V.depth * math.min(aw, ah), Seed()
        local function A(side, n)
            return V.alpha[side] * (1 + (Style.Noise(seed * 0.71 + n) - 0.5) * 2 * V.uneven)
        end
        -- Where each band went, for Unscale to keep it there.
        local Place = function(t, x, y, w, h)
            Place(t, x, y, w, h)
            local sx, sy = K.Screen(x + w / 2, y + h / 2)
            t.home = { sx, sy, w, h }
        end
        -- VERTICAL runs from the bottom up.
        local top = vignettePool:Next()
        Style.Shade(top, "VERTICAL", T[1], T[2], T[3], 0, A("top", 1))
        Place(top, ax, ay, aw, d)
        local bottom = vignettePool:Next()
        Style.Shade(bottom, "VERTICAL", T[1], T[2], T[3], A("bottom", 2), 0)
        Place(bottom, ax, ay + ah - d, aw, d)
        local left = vignettePool:Next()
        Style.Shade(left, "HORIZONTAL", T[1], T[2], T[3], A("left", 3), 0)
        Place(left, ax, ay, d, ah)
        local right = vignettePool:Next()
        Style.Shade(right, "HORIZONTAL", T[1], T[2], T[3], 0, A("right", 4))
        Place(right, ax + aw - d, ay, d, ah)
    end

    -- Whether the client can draw a texture part way to grey (PLATE):
    -- asked under pcall, as a build without the method may raise on it.
    local probe = K.Texture("BORDER", 0)
    local asked, desaturate = pcall(function() return probe.SetDesaturation end)
    plate.canDesaturate = asked and type(desaturate) == "function"
    probe:Hide()

    local function DrawArt(mapID, window, box, under)
        local s = plate.slot
        local ax, ay, aw, ah = s.pad, s.pad, s.w - 2 * s.pad, s.h - 2 * s.pad
        PrintFrame(ax, ay, ax + aw, ay + ah)
        Mat(ax, ay, aw, ah)
        if not view.flat then Vignette(ax, ay, aw, ah) end
        -- The window's art may reach past the art box (`box`, a full page
        -- drawn with room to pan): under the card's margin, clipped.
        if box then ax, ay, aw, ah = box[1], box[2], box[3], box[4] end
        -- Without a map (the tour's plate, UI/Windows/Intro/Tour.lua) the
        -- art box is the card's own stock: no art, and no ground for it.
        local layer, pieces
        if mapID then layer, pieces = ns.UI.MapArt.For(mapID) end
        local LW, LH = LayerSize(mapID)
        if layer then LW, LH = layer.layerWidth, layer.layerHeight end

        local wx0, wy0, wx1, wy1 = window[1], window[2], window[3], window[4]
        -- For one drawing, a close-up's art may be printed for a wider
        -- window (`under`: a tick's motion easing the picture from the
        -- view before, UI/Journey/Glide.lua), at the window's own scale and
        -- under the card's margin, clipped, so the picture eased from the
        -- old view never shows bare paper. Where a point lands (At) is the
        -- window's alone, so nothing else on the card moves for it.
        local bx, by, bw, bh, art, open = ax, ay, aw, ah, window, box ~= nil
        if under and not box then
            local ux, uy = aw / (wx1 - wx0), ah / (wy1 - wy0)
            bx, by = ax + (under[1] - wx0) * ux, ay + (under[2] - wy0) * uy
            bw, bh = (under[3] - under[1]) * ux, (under[4] - under[2]) * uy
            art, open = under, true
        end

        local B = Style.MAP_BACKGROUND
        if mapID then
            Split(bx, by, bx + bw, by + bh, function(x0, y0, x1, y1, light)
                local texture = backgroundPool:Next()
                Fill(texture, B[1] * light, B[2] * light, B[3] * light, 1)
                Bend(texture, x0, y0, x1, y1, true)
            end, open)
        end

        local tiles, explored = 0, 0
        -- Printed, not shown: drawn part way to grey and toned, or toned
        -- harder where the client cannot desaturate (PLATE).
        local grey = plate.canDesaturate
        if layer then
            tiles, explored = ns.UI.MapArt.Print(layer, pieces, { art[1] * LW, art[2] * LH, art[3] * LW, art[4] * LH },
                bx, by, bw, grey and PLATE.tint or PLATE.plain, K, tilePool, exploredPool, open)
            for _, pool in ipairs({ tilePool, exploredPool }) do
                for i = 1, pool.used do
                    local piece = pool[i]
                    if grey then piece:SetDesaturation(PLATE.desaturate) end
                end
            end
        end
        plate.toned = grey and "desaturated" or "tinted"
        plate.tileCount, plate.exploredCount = tiles, explored
        plate.hasArt = layer ~= nil

        local sx, sy = aw / (wx1 - wx0), ah / (wy1 - wy0)
        local function At(x, y, clamped)
            if not x or not y then return nil end
            local u, v = (x - wx0) * sx, (y - wy0) * sy
            if u < -EDGE or u > aw + EDGE or v < -EDGE or v > ah + EDGE then
                if not clamped then return nil end
                u, v = Clamp(u, 0, aw), Clamp(v, 0, ah)
            end
            return ax + u, ay + v
        end
        plate.At, plate.fullW, plate.fullH = At, sx, sy
        plate.box = { ax, ay, ax + aw, ay + ah }
        return At, sx, sy
    end

    shared.DrawMount, shared.DrawArt = DrawMount, DrawArt
end

Plate.MOUNT, Plate.GLUE, Plate.LIFT = MOUNT, GLUE, LIFT
Plate.SHADOW, Plate.THICKNESS, Plate.VIGNETTE = SHADOW, THICKNESS, VIGNETTE
