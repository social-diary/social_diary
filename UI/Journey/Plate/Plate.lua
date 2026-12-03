-- Your Diary's plates (JRN-14, JRN-21, JRN-22): one window of a zone's map,
-- printed on a card glued into the diary's right page (UI/Journey/Caption.lua
-- lays them out). A close-up shows the art at its own size, one screen
-- pixel to a pixel of the map's art (Decision 3), so every close-up agrees
-- in scale and none is blurred; the full page fits the zone's whole height.
--
-- The card is ns.UI.LooseSheet's, `glued`: one facet of flat card, turned as
-- its slot says, never fallen or put away. Everything on it is placed and
-- turned through the sheet's toolkit (K.Place, K.Quad, K.PlaceButton,
-- K.PlaceText, K.Pool), so it leans with the card. It is a physical print:
-- photo stock with a thickness (THICKNESS: its edges lit and shaded), casting a
-- shadow on the page from its height (SHADOW), the art toned as a print
-- (PLATE, VIGNETTE). What holds it in the book is drawn here (MOUNT, GLUE,
-- LIFT): folded kraft photo corners, glue squeezed out unevenly at its
-- edges, and a corner come unstuck, standing higher, darker and throwing a
-- wider, softer shadow. Laid flat ("Flat paper only"), no turn, shadow,
-- edges, vignette, glue or lift: the corners lie flat.
--
-- What is printed, from the bottom up (the zone sheet's, JRN-14, before
-- the plates replaced it):
--   the map    the window of the zone's art, with the explored areas over it
--              (UI/Map/Art.lua), in a neat line of ink at 65 % (FRAME)
--   the trail  the open level's road and stops as one trail of ink (only
--              the open level's: other levels' roads and marks are left off,
--              10 Oct, where they read as clutter)
--              (UI/Ink/Trail.lua has the arithmetic and its numbers): a road's
--              weight is your pace, a stop's footprint the ground covered,
--              its time the ink. Only roads that meet the window are fed in,
--              cut at its edges (Clip); a stop shows when its middle is in
--              it. A plate smaller than a page has a share of the trail's
--              caps by its area (SHARE). Each pool has a tooltip (no key on
--              the plates, Decision 7): "Quested here, 25 min"
--   deaths     a death's cross on paper at a pool's upper left (no kind's
--              glyph: the tint and the tooltip say what was done there)
--   flights    dashed, in red-brown, cut at the window's edge, from one
--              ring a flight master (DrawFlights)
--   marks      what put the plate there, in ink, at one size on the screen
--              however close the plate (MARK): a level's two ends, where it
--              began (ink round paper) and where the next was reached (a
--              rubric disc), each moved off a pool with a short leader
--              (10 Oct: the level's road from pin to pin), a ring for time
--              together, a crossed stroke for a fight, a slip for a note, a
--              doorway for a dungeon, a hollow lozenge for a first
--              sighting in hindsight (JRN-23), and whatever a feature
--              registers (Plate.RegisterMark)
--              Each has a tooltip (UI/Journey/Text/Tips.lua's, a registered
--              mark's its own `tip`)
-- The page writes the margin notes and draws their pencil leaders (they
-- cross the plate's edge, and the page does not turn): plate.where has each
-- person's mark on the page, through plate:OnPage's transform.
--
-- Drawn once, as the page opens or turns to a level, from pools of
-- textures; nothing per frame, nothing random: the same plate lies the same
-- way after a /reload. The page keeps three plates and hands them the
-- slots it needs (SetSlot), so their textures serve whichever plate is
-- shown, never a new set per plate.

local addonName, ns = ...

local Style = ns.Style
local Trail = ns.UI.InkTrail

-- The card above the page, below the leaders. The card is aged photo
-- stock (`stock`): a warm off-white gone a little yellow, clearly lighter
-- than the page so it reads as a print glued in, never as more page, but
-- never white. The art is printed on it, not shown
-- on a screen: its colour drawn part way to grey (`desaturate`, where the
-- client can: SetDesaturation) and warmed and darkened toward the page by
-- `tint`, or by `plain` where it cannot desaturate (a warmer, darker tint
-- does the work alone). A map's art size where the client will not say (a
-- classic zone).
-- (9 Oct: at { 1, .94, .82 } alone the art stayed sunlit yellow, a screen.
-- 10 Oct: a stock of { .915, .885, .80 } read as near-white, cool card
-- against the parchment, and with the light edge as a white bevel.)
local PLATE = { level = 5, stock = { 0.90, 0.85, 0.70 }, desaturate = 0.35, tint = { 0.97, 0.91, 0.78 },
    plain = { 0.93, 0.85, 0.70 } }
local ART = { w = 1002, h = 668 }
-- Each plate's share of the trail's caps (InkTrail's CAP) by its area
-- against `area` (the one-plate slot), at least `least`: a small plate of
-- three about a third, a lone plate or the full page the whole.
local SHARE = { least = 0.35, area = 440 * 320 }
-- Hover squares over the pools: up to `most` of them, each as wide as its
-- footprint within `size`; a droplet's the least.
local HOVER = { most = 200, size = { 12, 28 } }

local Plate = {}

local function Clamp(v, lo, hi) return v < lo and lo or (v > hi and hi or v) end

--------------------------------------------------------------------------
-- Marks by kind (Plate.RegisterMark)
--------------------------------------------------------------------------

-- A kind of moment with a mark of its own registers it here, so a
-- feature's file (Features/<Name>/, loaded after UI/) adds its mark to
-- every plate, the full zone page's too, without this file knowing of it
-- (.claude/registry-refactor.md, phase 3). The plate draws every
-- registered kind the same way (DrawMoments): the open entry's moments of
-- the kind in the window, those within MARK.merge of each other one mark
-- (its tooltip telling each), at most `cap` marks, each stepped clear of
-- the marks already down (Apart) and laid on a round halo of paper, then
-- the kind's own shape, a hover square, the marks kept for the margin and
-- the plate's one card of the kind chosen from them.
-- What stays bespoke in DrawMoments is what is not one mark a spot of one
-- kind: the doors, the levels' pins, the people's shared marks (PRIORITY
-- picks the one on top) and the death crosses (on a pool's edge, or on
-- the road).
--
-- `spec`:
--   order    a number, lowest drawn first. A mark down keeps its place and
--            the later ones step round it (Apart, with a tether), so the
--            order says which matter most where they crowd. Today's:
--            the deaths on the road (ROAD_DEATHS, 60, core); a kind registered
--            from Features/<Name>/ says its number there (filler goes after
--            the deaths on the road, last of all). Leave gaps; equal orders draw in the
--            order they registered. All of them after the doors, pins
--            and people (which are core and come first).
--   cap      how many marks of it a plate draws at most; past it the rest
--            is left off. Kept in CAP under `count` (Plate.CAP[count]).
--   count    its key in plate.counts (how many marks were drawn) and in
--            CAP. The plural names the tests know, never the kind's
--            (a feature's Mark.lua says its own).
--   radius   the room the mark claims (Apart's r, Radius(kind)): about
--            half its height, a px or two more.
--   halo     the size of the round paper laid under it (MARK.halo), so it
--            reads over the art; false where the shape lays its own paper
--            (on a dot of paper as a death's cross is: kit.halo).
--   hover    the size of its hover square (MARK.hover where nil).
--   draw     function(kit, x, y, arg, rec): the mark round x, y on the card,
--            only through the kit (below), so it turns and is lit with
--            the card and its textures come from the plate's pools. `rec`
--            is the record of the spot's first moment (its moment's
--            `field`, as the page reads it: a custom card's copy), so a
--            mark may be what the card chose (a free card's icon); nil
--            where there is none: the picker draws each kind without one,
--            and a mark must draw then too.
--   arg      optional function(list) → draw's `arg`, from the moments
--            merged on the spot (say, the best of their records, or the
--            ink it is drawn in); it may sort `list` (the order the kept
--            mark and the tooltip have).
--   tip      function(m, now) → title, lines: each moment's words under
--            the mouse (the feature's Text.lua's, looked up when asked:
--            it loads after this file).
--   tips     optional function(list, now) → title, lines: the words for
--            every moment merged on one spot together, one account of
--            them all (as a fight's stain tells its stops, 9 Nov 2026).
--            Where set it is used for every spot, a lone moment's too
--            (a list of one); where nil, each moment's `tip` is told in
--            turn.
--   label   optional function(rec, m) → the moment's words as a row of a
--            list beside its time ("Choose what's on this page", UI/Journey/
--            Choose.lua): short, one line, never its day or time (the list
--            has a column for that), the one thing that tells it apart kept
--            (a close call's health). `rec` is the moment's record as the
--            player may have edited it (Custom.Values), nil for none. Where
--            nil, the list takes the kind's card's `describe`, else `tip`'s
--            title.
--   keep    optional: the plate field its marks are kept in, a list of
--            { x, y (on the card), list (the moments on it), at = { px, py }
--            (on the page, for a margin card's leader), arg (draw's) }:
--            plate.<keep>. What the margin's note is chosen from, and so
--            only that: on a page whose plates show one moment twice, a
--            mark is kept here with the moments whose note is this plate's
--            to write (`arg` asked again of those), and a mark of none of
--            them is drawn, hovered and counted but not kept (one card a
--            page: DrawMoments' `elsewhere`). So a card chosen from
--            plate.<keep>, by `choose` or by a pass, needs no test of its
--            own; never choose one from anything else the plate drew.
--   join     optional function(m) → true where a moment on the mark is
--            someone's too (m.guid: something they gave you) and joins
--            their marks: kept in plate.where (its mark on the page) and
--            plate.people, as a person's own moments are, so it joins
--            their margin note (the moment's `person` says how: Core/
--            JourneyRecap.lua's RegisterMoment) and their note's leader
--            may come to this mark. Asked only of the moments kept
--            (`keep`).
--   chosen, choose   optional: plate[chosen] = choose(marks, plate), the
--            plate's one card of the kind, chosen as soon as its marks are
--            down (plate[chosen]). A card chosen
--            with the killer's, after every mark, is a pass's instead
--            (Plate.RegisterPass).
--
-- The kit a `draw` gets, one a plate (built in New, as a pass's over-kit
-- is), closed over the card's toolkit:
--   ink, inner, halo   the marks' pools: the ink (OVERLAY 0), the paper
--                      inside it (OVERLAY 1), the paper under it (ARTWORK
--                      7, the halos')
--   Dot(pool, x, y, size, colour, alpha), Box(pool, x, y, w, h, colour,
--   alpha, turn), Stroke(pool, x1, y1, x2, y2, width, colour, alpha)
--                      a disc, a box, a stroke, lit where they lie; each
--                      returns its texture (Stroke nil for no length)
--   Quad(texture, x1, y1, x2, y2, x3, y3, x4, y4)   flat ink with its
--                      corners on the card; false where the client cannot
--                      move corners, and the shape draws its fallback
--   Place(texture, x, y, w, h, turn), Fill(texture, r, g, b, a),
--   Light(x, y) (the card's light there, to multiply a colour by),
--   Clamp(v, lo, hi)
--   P, INK, INK_STRONG  the paper and the inks (Style's)
local ROAD_DEATHS = 60
local markKinds = ns.Registry.New({
    what = "Plate.RegisterMark(kind, { draw = function(kit, x, y, arg, rec) ... })",
    key = "kind", order = "order", default = 100,
    check = function(kind, spec) return type(spec.draw) == "function" end,
})
-- The core's own turns among them (DrawMoments says what each draws):
-- the doors, the levels' pins and the people's marks before every kind,
-- and the deaths on the road at ROAD_DEATHS, after any kind that shares
-- the number (none should: tests/kinds.lua) and before the first past it.
markKinds:Core("core", { order = -math.huge }, -1)
markKinds:Core("roadDeaths", { order = ROAD_DEATHS }, 1)
local MARKS, MARK_ORDER, MARK_ALL = markKinds.specs, markKinds.list, markKinds:Ordered()

function Plate.RegisterMark(kind, spec)
    markKinds:Add(kind, spec)
    if spec.count and spec.cap then Plate.CAP[spec.count] = spec.cap end
    return spec
end
-- Takes a kind's marks off every plate again (a test's own kind), its cap
-- with it.
function Plate.RemoveMark(kind)
    local old = markKinds:Remove(kind)
    if old and old.count and Plate.CAP[old.count] == old.cap then Plate.CAP[old.count] = nil end
end
-- For the tests: the registered kinds, and their order.
Plate.MARKS, Plate.MARK_ORDER, Plate.ROAD_DEATHS = MARKS, MARK_ORDER, ROAD_DEATHS

--------------------------------------------------------------------------
-- Passes after the marks (Plate.RegisterPass)
--------------------------------------------------------------------------

-- What a feature does on a plate once every mark is down, that is not a
-- mark of its own: say, what it learns from the death crosses (the
-- route's, drawn here) and the plate's one card it chooses from that; or
-- something it lays over the picture, on the frame the mat and the photo
-- corners are on (a slip glued across a light plate's print). The crosses
-- stay the plate's: their shape, their place, the deaths each counts; a
-- pass only reads them, puts its own fields on them and on the plate, and
-- may hang a tooltip over a cross.
--
-- `spec`:
--   order    a number, lowest first; equal orders in the order they
--            registered. A later pass reads what an earlier one left on
--            the plate (and may clear it: a witness's card takes the place
--            of the card it replaces). Each feature says its number where
--            it registers. Leave gaps.
--   draw     function(plate, c): `c`, one a drawing:
--              crosses   the death crosses drawn (plate.crosses): { x, y
--                        (on the card), segs (the stops or the road it
--                        marks), count (the deaths it counts), elsewhere
--                        (true where another plate of the page writes the
--                        note of every death it marks: one card a page,
--                        DrawMoments' `elsewhere`) }. A cross that is
--                        `elsewhere` keeps its shape and its tooltip here;
--                        a pass must not choose a card from it (nor from
--                        what it put on it: cross.deaths). The kept marks
--                        (RegisterMark's `keep`) are filtered already.
--              mapID, entry, now, opts   as plate:Draw has them
--              At(x, y)      a map point (0..1) on the card, nil off the
--                            window
--              OnPage(x, y)  a card point on the page (a margin card's
--                            leader ends there)
--              Tip(title, lines)  a tooltip as Style.Tooltip takes it
--              HoverCross(cross, fn)  a hover square over a cross, the
--                            cross's own size, fn() → Tip's list
--   new      optional function(plate, kit): once for each plate made after
--            it registered, while the plate is made (in the passes'
--            order), for a pass that draws over the picture: it makes its
--            pools and buttons there and keeps them (on the plate, or its
--            own table by plate). `kit`:
--              over      the frame over the picture (the mat, the neat
--                        line, the lifted corner's shade at OVERLAY 5 and
--                        the photo corners over it: a pass's layers go
--                        between, ARTWORK 4 to OVERLAY 4, under the shade)
--              Pool(layer, sublevel)  a pool of textures on `over`
--                        (pool:Next()), begun and finished with every
--                        drawing and counted in plate.counts.textures
--              TextPool(font, layer, sublevel)  a pool of font strings
--                        on `over`, likewise
--              Button()  a button on `over`, hidden, a press on it the
--                        plate's (click, drag); square, as it cannot turn
--              Place, Quad, PlaceButton   the card's toolkit (K's): a
--                        texture or a button placed on the card, a quad
--                        with its corners on the card
--              Tip(title, lines)  a tooltip as Style.Tooltip takes it
--            Its `draw` then draws through what it kept, every drawing,
--            and hides what it does not use (the pools hide the rest).
local passKinds = ns.Registry.New({
    what = "Plate.RegisterPass(key, { order, draw = function(plate, c) ... })",
    key = "key", order = "order", default = 100,
    check = function(key, spec) return type(spec.draw) == "function" end,
})
local PASSES, PASS_ORDER = passKinds.specs, passKinds.list

function Plate.RegisterPass(key, spec)
    return passKinds:Add(key, spec)
end
-- Takes a pass out again (a test's own).
function Plate.RemovePass(key)
    passKinds:Remove(key)
end
-- For the tests: the registered passes, and their order.
Plate.PASSES, Plate.PASS_ORDER = PASSES, PASS_ORDER

-- Who listens to the marks: nil, or function(plate, button, entered), asked
-- as the mouse comes over a mark's hover square (`entered` true) and leaves
-- it. The square says what it is over (`what`), where (`padAt`, on the card)
-- and, where it knows, the moments its mark stands for (`moments`: a
-- person's spot, a door's trips, a registered mark's spot); a pool, a pin
-- or a cross knows only where it is. One listener: the ticklist's
-- (UI/Journey/Choose.lua), which lights the mark's rows.
Plate.Hovered = nil

--------------------------------------------------------------------------
-- Windows (Decision 3)
--------------------------------------------------------------------------

-- A map's art size in its own pixels, remembered (it never changes), and
-- whether the client said; ART where it did not.
-- No map at all (the tour's plate, UI/Windows/Intro/Tour.lua: blank stock)
-- is ART's size, never asked.
local layers = {}
local function LayerSize(mapID)
    if mapID == nil then return ART.w, ART.h, false end
    local hit = layers[mapID]
    if hit == nil then
        local list = mapID and C_Map.GetMapArtLayers and C_Map.GetMapArtLayers(mapID)
        local layer = list and list[1]
        local LW, LH = layer and ns.Plain(layer.layerWidth), layer and ns.Plain(layer.layerHeight)
        hit = type(LW) == "number" and LW > 0 and type(LH) == "number" and LH > 0 and { LW, LH } or false
        layers[mapID] = hit
    end
    if hit then return hit[1], hit[2], true end
    return ART.w, ART.h, false
end
Plate.LayerSize = LayerSize

-- How much of `mapID`'s map (0..1 each way) a close-up of aw by ah pixels
-- covers: Recap.Plates's `cover`.
function Plate.Cover(mapID, aw, ah)
    local LW, LH = LayerSize(mapID)
    return aw / LW, ah / LH
end

-- The window { x0, y0, x1, y1 } (0..1 of the map) an aw by ah art box
-- shows, centred on cx, cy as far as the map's edges allow: at the art's
-- own size, or with `fit` the map's whole height (the full page).
function Plate.Window(mapID, cx, cy, aw, ah, fit)
    local LW, LH = LayerSize(mapID)
    local scale = fit and ah / LH or 1
    local w, h = aw / scale / LW, ah / scale / LH
    local x0 = w >= 1 and (1 - w) / 2 or Clamp((cx or 0.5) - w / 2, 0, 1 - w)
    local y0 = h >= 1 and (1 - h) / 2 or Clamp((cy or 0.5) - h / 2, 0, 1 - h)
    return { x0, y0, x0 + w, y0 + h }
end

-- The part of the line from (x1, y1) to (x2, y2) inside the box bx0..bx1
-- by by0..by1 (Liang-Barsky), and where along it that part starts and
-- ends (0..1); nil when none of it is.
local function Clip(x1, y1, x2, y2, bx0, by0, bx1, by1)
    local t0, t1 = 0, 1
    local dx, dy = x2 - x1, y2 - y1
    for _, edge in ipairs({ { -dx, x1 - bx0 }, { dx, bx1 - x1 }, { -dy, y1 - by0 }, { dy, by1 - y1 } }) do
        local p, q = edge[1], edge[2]
        if p == 0 then
            if q < 0 then return nil end
        else
            local r = q / p
            if p < 0 then
                if r > t1 then return nil end
                if r > t0 then t0 = r end
            else
                if r < t0 then return nil end
                if r < t1 then t1 = r end
            end
        end
    end
    return x1 + t0 * dx, y1 + t0 * dy, x1 + t1 * dx, y1 + t1 * dy, t0, t1
end
Plate.Clip = Clip

-- `road`'s pieces inside the window, onto `out`: the road itself when it
-- lies wholly inside, else one copy per stretch inside, its points cut at
-- the edge and its time shared out by length, so its pace stays its own
-- and only a piece that starts or ends where the road did joins a stop.
local function Pieces(road, w, out)
    local pts = ns.Journey.Points(road)
    local n = #pts / 2
    if n < 2 then return end
    local lx, hx, ly, hy = math.huge, -math.huge, math.huge, -math.huge
    for k = 1, #pts - 1, 2 do
        lx, hx = math.min(lx, pts[k]), math.max(hx, pts[k])
        ly, hy = math.min(ly, pts[k + 1]), math.max(hy, pts[k + 1])
    end
    if hx < w[1] or lx > w[3] or hy < w[2] or ly > w[4] then return end
    if lx >= w[1] and hx <= w[3] and ly >= w[2] and hy <= w[4] then
        out[#out + 1] = road
        return
    end
    local total = 0
    for k = 1, #pts - 3, 2 do total = total + math.sqrt((pts[k + 2] - pts[k]) ^ 2 + (pts[k + 3] - pts[k + 1]) ^ 2) end
    local from, to = road.from or 0, road.to or road.from or 0
    local function When(s) return total > 0 and from + (to - from) * s / total or from end
    local piece, start, s = nil, 0, 0
    local function Close(at)
        if piece and #piece >= 4 then
            out[#out + 1] = { kind = "road", mapID = road.mapID, from = When(start), to = When(at), act = road.act,
                levelFrom = road.levelFrom, levelTo = road.levelTo, pts = piece, of = road }
        end
        piece = nil
    end
    for k = 1, #pts - 3, 2 do
        local x1, y1, x2, y2 = pts[k], pts[k + 1], pts[k + 2], pts[k + 3]
        local len = math.sqrt((x2 - x1) ^ 2 + (y2 - y1) ^ 2)
        local cx1, cy1, cx2, cy2, t0, t1 = Clip(x1, y1, x2, y2, w[1], w[2], w[3], w[4])
        if cx1 then
            if not piece then piece, start = { cx1, cy1 }, s + t0 * len end
            piece[#piece + 1], piece[#piece + 2] = cx2, cy2
            if t1 < 1 then Close(s + t1 * len) end
        else
            Close(s)
        end
        s = s + len
    end
    Close(s)
end
Plate.Pieces = Pieces

-- The tooltip a mark shows: a title and lines (JourneyText's), the way
-- Style.Tooltip takes them.
local function Tip(title, lines)
    if not title or title == "" then return nil end
    local list = { { title } }
    for _, line in ipairs(lines or {}) do list[#list + 1] = { line, 1, 1, 1, true } end
    return list
end

--------------------------------------------------------------------------
-- A plate
--------------------------------------------------------------------------

-- `parent` is the frame the slots are measured on (the right page), `slot`
-- one of the page's LAYOUT entries: x, y (its top left), w, h, t (its turn
-- in degrees, clockwise), pad (the card's margin round the art), pc (the
-- corners' size), corners ({ "tl", ... }) and lift ("br", "bl" or nil);
-- and for a print lying loose on the page rather than glued (a stranger's
-- glimpse, UI/Journal/PersonPlate.lua's LOOSE; 5 Nov 2026): loose (no glue)
-- and height (px it stands off the page all round, its shadow further out
-- and paler for it).
local function New(parent, slot)
    -- The words, from UI/Journey/Text/, which loads after this file.
    local Text = ns.UI.JourneyText
    local P, INK, INK_STRONG = Style.PAPER, Style.INK, Style.INK_STRONG
    -- The marks' look, from Marks.lua, which loads after this file.
    local MARK = Plate.MARK

    local view, K = ns.UI.LooseSheet(parent, slot.w, slot.h,
        { glued = true, level = PLATE.level, paper = PLATE.stock, shadows = {} })
    local plate = view
    local S = view.sheet
    local Place, PlaceButton, PlaceText, Width = K.Place, K.PlaceButton, K.PlaceText, K.Width
    local Pool, Split, Bend, Quad, Light = K.Pool, K.Split, K.Bend, K.Quad, K.Light
    plate.counts = {}

    -- The picture's frames (ZOOM): `clip` over the box the turned art
    -- covers, taking the mouse for the hover and the click; `content` in
    -- it, holding the art, the ink and the marks, scaled to zoom (they are
    -- anchored to the card's middle, so they grow about it). `over` lies
    -- above both: the mat, the neat line, the lifted corner's shade and the
    -- photo corners, which do not zoom.
    local clip = CreateFrame("Frame", nil, S)
    clip:SetPoint("CENTER", S, "CENTER")
    clip:SetClipsChildren(true)
    local content = CreateFrame("Frame", nil, clip)
    content:SetAllPoints(clip)
    -- What the picture is placed about: the card's middle, shifted to pan
    -- (FULLZOOM). Unscaled, in the clip.
    local pivot = CreateFrame("Frame", nil, clip)
    pivot:SetSize(1, 1)
    pivot:SetPoint("CENTER", S, "CENTER")
    content.anchorTo = pivot
    plate.pivot = pivot
    local over = CreateFrame("Frame", nil, S)
    over:SetAllPoints(S)
    over:SetFrameLevel(S:GetFrameLevel() + 6)
    plate.clip, plate.content, plate.over = clip, content, over

    ----------------------------------------------------------------------
    -- Pools, from under the card up

    -- On the page under the card (the card's paper is BACKGROUND -5, its
    -- ink edge -6): the card's soft shadow, the glue's beads over it (the
    -- shadow swallowed them), and the shadow's core where the card touches.
    -- The glue's gloss lies outside the card, so it is drawn on the frame
    -- over the card (under everything there), sure to be over the core.
    local shadowPool = Pool("BACKGROUND", -8)
    local gluePool = Pool("BACKGROUND", -7)
    local corePool = Pool("BACKGROUND", -6)
    local backgroundPool = Pool("BORDER", 1, nil, content)
    local tilePool = Pool("BORDER", 2, nil, content)
    local exploredPool = Pool("BORDER", 3, nil, content)
    -- The print's darkened edges, over the art and under all the ink;
    -- placed about the card's middle, not the picture's, so they stay at
    -- the neat line while a full page pans (VIGNETTE).
    local vignettePool = Pool("BORDER", 4, function(t) t.anchorTo = nil end, content)
    plate.vignettes = vignettePool
    -- The trail: a pool of quads and one of discs for each of its layers
    -- (InkTrail's LAYER), quads and discs apart, so a texture is always the
    -- one thing.
    local trailQuads, trailDiscs, trailPools = {}, {}, {}
    for _, name in ipairs({ "wash", "halo", "road", "dab", "rim", "spatter", "nib" }) do
        local sublevel = Trail.LAYER[name]
        trailQuads[sublevel], trailDiscs[sublevel] = Pool("ARTWORK", sublevel, nil, content),
            Pool("ARTWORK", sublevel, nil, content)
        trailPools[#trailPools + 1] = trailQuads[sublevel]
        trailPools[#trailPools + 1] = trailDiscs[sublevel]
    end
    local dashPool = Pool("ARTWORK", 2, nil, content)
    local washPool = Pool("ARTWORK", 5, nil, content)
    local pinPool = Pool("ARTWORK", 6, nil, content)
    local leaderPool = Pool("ARTWORK", 6, nil, content)
    local markHaloPool = Pool("ARTWORK", 7, nil, content)
    local markPool = Pool("OVERLAY", 0, nil, content)
    local markInnerPool = Pool("OVERLAY", 1, nil, content)
    -- Over the picture: the mat on the margin, the neat line, a lifted
    -- corner's shade, and the photo corners holding the card down. The
    -- shade lies over all that a pass lays over the picture (OVERLAY 4 and
    -- under: its `new`, below), so a slip glued on it slopes away from the
    -- light with it.
    local glossPool = Pool("BACKGROUND", -8, nil, over)
    local matPool = Pool("BACKGROUND", 0, nil, over)
    local matGrainPool = Pool("BORDER", 0, nil, over)
    local edgePool = Pool("ARTWORK", 1, nil, over)
    local framePool = Pool("ARTWORK", 3, nil, over)
    local liftShadePool = Pool("OVERLAY", 5, nil, over)
    local cornerShadowPool = Pool("OVERLAY", 6, nil, over)
    local cornerPool = Pool("OVERLAY", 7, nil, over)
    -- The light on the corners' folds, over the pockets: a frame of its
    -- own a level up, as the pockets take the top sublevel.
    local folds = CreateFrame("Frame", nil, S)
    folds:SetAllPoints(S)
    folds:SetFrameLevel(S:GetFrameLevel() + 7)
    local foldPool = Pool("OVERLAY", 0, nil, folds)
    plate.folds = folds

    -- Font strings and hover squares, handed out like the textures. On the
    -- picture (placed about its pivot) unless given a `frame`, a `layer` and
    -- `sublevel` on it.
    local function TextPool(font, frame, layer, sublevel)
        local pool = { used = 0 }
        function pool:Begin() self.used = 0 end
        function pool:Next()
            self.used = self.used + 1
            local text = self[self.used]
            if not text then
                text = Style.Text(frame or content, font, layer)
                if sublevel then text:SetDrawLayer(layer, sublevel) end
                if not frame then text.anchorTo = pivot end
                self[self.used] = text
            end
            text:Show()
            return text
        end
        function pool:Finish()
            for i = self.used + 1, #self do self[i]:Hide() end
        end
        return pool
    end
    local numberPool = TextPool(Style.FONT.tag)

    -- A hover square passes a click on to the plate: a mark is part of it.
    -- `what` says what it is over (a registered kind, "person", "pin",
    -- "door", "flight", "cross", "pool"), kept on it with where it is on
    -- the card (`padAt`), so the pad finds the marks (plate:Marks).
    local hoverPool = { used = 0 }
    function hoverPool:Begin() self.used = 0 end
    function hoverPool:Next(x, y, tip, size, what)
        size = size or MARK.hover
        self.used = self.used + 1
        local button = self[self.used]
        if not button then
            button = CreateFrame("Button", nil, content)
            button.anchorTo = pivot
            button:EnableMouse(true)
            Style.Tooltip(button, function(b) return b.tip and b.tip() end)
            -- A press on a mark is a press on the plate: a click opens or
            -- goes back, a drag pans.
            button:SetScript("OnMouseDown", function(_, which) plate:Press(which) end)
            -- The right button is the plate's too (plate:Right), and says which
            -- mark it fell on: `spot`, which a registered mark's square carries
            -- and every other square, a pool's or a pin's, has nil.
            button:SetScript("OnMouseUp", function(self, which)
                plate:Release(which)
                if which == "RightButton" then plate:Right(self.spot) end
            end)
            -- Over a mark the plate stays leaned in (ZOOM).
            button:HookScript("OnEnter", function() plate:Lean() end)
            button:HookScript("OnLeave", function() plate:Lean() end)
            -- And whoever listens is told (Plate.Hovered: the ticklist lights
            -- the mark's rows, UI/Journey/Choose.lua).
            button:HookScript("OnEnter", function(b) if Plate.Hovered then Plate.Hovered(plate, b, true) end end)
            button:HookScript("OnLeave", function(b) if Plate.Hovered then Plate.Hovered(plate, b, false) end end)
            self[self.used] = button
        end
        button.tip, button.spot, button.moments = tip, nil, nil
        button.what, button.padAt = what, { x, y }
        PlaceButton(button, x - size / 2, y - size / 2, size, size)
        button:Show()
        return button
    end
    function hoverPool:Finish()
        for i = self.used + 1, #self do
            self[i].tip, self[i].spot, self[i].what, self[i].padAt, self[i].moments = nil, nil, nil, nil, nil
            self[i]:Hide()
        end
    end

    -- For the tests: the hover squares and their tooltips.
    plate.hover = hoverPool

    -- What the passes lay over the picture (Plate.RegisterPass's `new`):
    -- their pools on the frame over it, between the neat line and the
    -- lifted corner's shade, begun, finished and counted with the plate's
    -- own; and buttons there that take the mouse without leaning in
    -- (square, as they cannot turn), a press on them a press on the plate.
    -- Each pass's `new` is asked here, in the passes' order, as the plate
    -- is made.
    local overPools, overTexts = {}, {}
    -- (a button placed there keeps its middle on the card, `padAt`, and
    -- every one is listed in plate.overButtons: the pad finds them with
    -- the marks, plate:Marks)
    plate.overButtons = {}
    local overKit = { over = over, Place = Place, Quad = Quad, Tip = Tip }
    function overKit.PlaceButton(button, x, y, w, h)
        button.padAt = { x + w / 2, y + h / 2 }
        return PlaceButton(button, x, y, w, h)
    end
    function overKit.Pool(layer, sublevel)
        local pool = Pool(layer, sublevel, nil, over)
        overPools[#overPools + 1] = pool
        return pool
    end
    function overKit.TextPool(font, layer, sublevel)
        local pool = TextPool(font, over, layer, sublevel)
        overTexts[#overTexts + 1] = pool
        return pool
    end
    function overKit.Button()
        local button = CreateFrame("Button", nil, over)
        button:EnableMouse(true)
        button:SetScript("OnMouseDown", function(_, which) plate:Press(which) end)
        button:SetScript("OnMouseUp", function(_, which)
            plate:Release(which)
            if which == "RightButton" then plate:Right() end
        end)
        button:Hide()
        plate.overButtons[#plate.overButtons + 1] = button
        return button
    end
    for _, spec in ipairs(PASS_ORDER) do
        if spec.new then spec.new(plate, overKit) end
    end

    local TEXTURES = { gluePool, shadowPool, glossPool, corePool, backgroundPool, tilePool, exploredPool,
        vignettePool, dashPool, edgePool, framePool, liftShadePool, washPool, pinPool, leaderPool,
        markHaloPool, markPool, markInnerPool, cornerShadowPool, cornerPool, foldPool, matPool, matGrainPool }
    for _, pool in ipairs(trailPools) do TEXTURES[#TEXTURES + 1] = pool end
    for _, pool in ipairs(overPools) do TEXTURES[#TEXTURES + 1] = pool end
    local ALL = { numberPool, hoverPool }
    for _, pool in ipairs(TEXTURES) do ALL[#ALL + 1] = pool end
    for _, pool in ipairs(overTexts) do ALL[#ALL + 1] = pool end

    ----------------------------------------------------------------------
    -- Marking the card

    -- A flat colour; a reused texture may have been a disc, tinted.
    local function Fill(texture, r, g, b, a)
        texture:SetColorTexture(r, g, b, a)
        texture:SetVertexColor(1, 1, 1, 1)
    end

    -- A round mark of `size` at x, y, lit where it lies.
    local function Dot(pool, x, y, size, colour, alpha)
        local texture = pool:Next()
        local light = Light(x, y)
        -- Without the circle art a disc is a flat square, untinted.
        texture:SetVertexColor(1, 1, 1, 1)
        Style.Disc(texture, colour[1] * light, colour[2] * light, colour[3] * light, alpha)
        Place(texture, x - size / 2, y - size / 2, size, size)
        return texture
    end

    -- A box of w by h with its middle at x, y, turned `turn` more than
    -- the card.
    local function Box(pool, x, y, w, h, colour, alpha, turn)
        local texture = pool:Next()
        local light = Light(x, y)
        Fill(texture, colour[1] * light, colour[2] * light, colour[3] * light, alpha)
        Place(texture, x - w / 2, y - h / 2, w, h, turn)
        return texture
    end

    -- A straight stroke from one point of the card to another, `width`
    -- wide: a texture as long as the gap, turned to it. On the screen y runs
    -- up and SetRotation turns counter-clockwise, so the card's y (down) is
    -- negated. A hair longer than the gap, so strokes meet.
    local function Stroke(pool, x1, y1, x2, y2, width, colour, alpha)
        local dx, dy = x2 - x1, y2 - y1
        local length = math.sqrt(dx * dx + dy * dy)
        if length < 0.01 then return nil end
        local texture = pool:Next()
        local mx, my = (x1 + x2) / 2, (y1 + y2) / 2
        local light = Light(mx, my)
        Fill(texture, colour[1] * light, colour[2] * light, colour[3] * light, alpha)
        Place(texture, mx - (length + 0.6) / 2, my - width / 2, length + 0.6, width, math.atan2(-dy, dx))
        return texture
    end

    -- One of the trail's primitives (UI/Ink/Pen.lua) on `texture`. A quad
    -- is flat ink with its corners on the card (K.Quad), or, where the
    -- client cannot move corners, a turned rectangle along its middle line:
    -- false then. A disc is the circle art, turned with its footprint.
    local function DrawPrim(prim, texture)
        if prim.k == "q" then
            local light = Light((prim.x1 + prim.x2 + prim.x3 + prim.x4) / 4, (prim.y1 + prim.y2 + prim.y3 + prim.y4) / 4)
            local to = prim.to
            if to then
                -- (a wash's quad, UI/Ink/Wash.lua: `to` along its lower
                -- edge, its own colour along its upper; flat at the mean
                -- where the corners cannot move)
                Fill(texture, (prim.r + to[1]) / 2 * light, (prim.g + to[2]) / 2 * light, (prim.b + to[3]) / 2 * light,
                    (prim.a + to[4]) / 2)
            else
                Fill(texture, prim.r * light, prim.g * light, prim.b * light, prim.a)
            end
            if Quad(texture, prim.x1, prim.y1, prim.x2, prim.y2, prim.x3, prim.y3, prim.x4, prim.y4) then
                if to then
                    Style.Gradient(texture, "VERTICAL", { to[1] * light, to[2] * light, to[3] * light, to[4] },
                        { prim.r * light, prim.g * light, prim.b * light, prim.a })
                end
                return true
            end
            -- From the middle of its start (upper and lower left) to the
            -- middle of its end, as wide as it is on average.
            local sx, sy = (prim.x1 + prim.x4) / 2, (prim.y1 + prim.y4) / 2
            local ex, ey = (prim.x2 + prim.x3) / 2, (prim.y2 + prim.y3) / 2
            local dx, dy = ex - sx, ey - sy
            local length = math.sqrt(dx * dx + dy * dy)
            local width = (math.sqrt((prim.x1 - prim.x4) ^ 2 + (prim.y1 - prim.y4) ^ 2)
                + math.sqrt((prim.x2 - prim.x3) ^ 2 + (prim.y2 - prim.y3) ^ 2)) / 2
            local mx, my = (sx + ex) / 2, (sy + ey) / 2
            Place(texture, mx - length / 2, my - width / 2, length, width, math.atan2(-dy, dx))
            return false
        end
        local light = Light(prim.x, prim.y)
        -- Without the circle art a disc is a flat square, untinted.
        texture:SetVertexColor(1, 1, 1, 1)
        Style.Disc(texture, prim.r * light, prim.g * light, prim.b * light, prim.a)
        Place(texture, prim.x - prim.rx, prim.y - prim.ry, 2 * prim.rx, 2 * prim.ry, -prim.th)
        return true
    end

    -- A page point for a point of the card: through the card's turn, from
    -- its middle on the page.
    local function OnPage(x, y)
        local s = plate.slot
        local X, Y = K.Screen(x, y)
        return s.x + s.w / 2 + X, s.y + s.h / 2 - Y
    end
    plate.SheetToPage = function(_, x, y) return OnPage(x, y) end

    ----------------------------------------------------------------------
    -- The plate's other parts

    -- Each of the folder's other files builds its part of this plate from
    -- `shared`: what is made above, under the names it has here. In this
    -- order, as each makes its own textures, frames and scripts as it is
    -- asked; what Draw and the methods below need of them comes back on
    -- `shared`.
    local shared = {
        plate = plate, view = view, K = K, S = S, clip = clip, content = content, pivot = pivot,
        shadowPool = shadowPool, gluePool = gluePool, corePool = corePool, backgroundPool = backgroundPool,
        tilePool = tilePool, exploredPool = exploredPool, vignettePool = vignettePool,
        trailQuads = trailQuads, trailDiscs = trailDiscs, dashPool = dashPool, washPool = washPool,
        pinPool = pinPool, leaderPool = leaderPool, markHaloPool = markHaloPool, markPool = markPool,
        markInnerPool = markInnerPool, glossPool = glossPool, matPool = matPool, matGrainPool = matGrainPool,
        edgePool = edgePool, framePool = framePool, liftShadePool = liftShadePool,
        cornerShadowPool = cornerShadowPool, cornerPool = cornerPool, foldPool = foldPool,
        numberPool = numberPool, hoverPool = hoverPool,
        Fill = Fill, Dot = Dot, Box = Box, Stroke = Stroke, DrawPrim = DrawPrim, OnPage = OnPage,
    }
    Plate.Parts.Print(shared)
    Plate.Parts.Marks(shared)
    Plate.Parts.Interaction(shared)
    local DrawMount, DrawArt = shared.DrawMount, shared.DrawArt
    local DrawTrail, DrawFlights, DrawMoments, Passes = shared.DrawTrail, shared.DrawFlights, shared.DrawMoments,
        shared.Passes
    local DrawRing = shared.DrawRing
    local spots, crosses = plate.spots, plate.crosses

    -- Where it is glued: one of the page's slots.
    function plate:SetSlot(s)
        self.slot = s
        K.Mount(s.x, s.y, s.w, s.h, -math.rad(s.t or 0))
    end

    -- Draws `window` ({ x0, y0, x1, y1 }, 0..1 of the map, Plate.Window) of
    -- `sheet` (Recap.Sheet: one zone's road and meetings), the open
    -- `entry` (a level or a week: only its from..to is drawn). `opts`:
    -- moments (Recap.Moments of the entry: its marks), cap (the plate's
    -- share of the caps, Plate.Share), fights (Journey.FightIndex, built
    -- once), witnesses (Journey.WitnessIndex, built once), box (the full
    -- page's art box), elsewhere (the moments, by Recap.Key, whose margin
    -- note another plate of the page writes: marked here, kept out of what
    -- this plate's margin is chosen from; DrawMoments says how).
    function plate:Draw(sheet, entry, window, opts)
        opts = opts or {}
        local started = debugprofilestop and debugprofilestop()
        local now = opts.now or ns.Now()
        local fights = opts.fights or ns.Journey.FightIndex()
        local mapID = sheet.mapID
        self.mapID, self.entry, self.window, self.data = mapID, entry, window, sheet
        wipe(spots)
        wipe(crosses)
        self.counts = {}

        -- Drawn lying back, never leaned in.
        self.Settle()
        K.Lay()
        for _, pool in ipairs(ALL) do pool:Begin() end

        DrawMount()
        local At, fullW, fullH = DrawArt(mapID, window, opts.box, opts.under)
        -- (the wider window printed for a tick's motion, for the tests)
        self.under = opts.under

        -- Yards serve only stops saved before shapes were kept.
        local yards = ns.Journey.MapYards(mapID)
        if type(yards) ~= "number" or yards <= 0 then yards = Trail.FOOT.yards end
        local pools = DrawTrail(sheet, entry, At, fullW, fullH, fullW / yards, opts)
        DrawFlights(sheet.flights, mapID, At, entry, now, fullW, fullH)

        -- Hover squares over the pools, as wide as their footprints (within
        -- reason), droplets too; the marks over them are placed after, so
        -- theirs lie on top. The pool's ink in words (no key, Decision 7).
        local HS = HOVER.size
        local hovered = 0
        for _, pool in ipairs(pools) do
            if hovered >= HOVER.most then break end
            if pool.drawn then
                hovered = hovered + 1
                local size = pool.droplet and HS[1] or math.max(HS[1], math.min(HS[2], 2 * pool.e.a1))
                hoverPool:Next(pool.e.x, pool.e.y, function()
                    -- A stain (a fight's stops merged, and the fought roads
                    -- it took in) is told whole, from its account (9 Nov);
                    -- so is any pool, every stop drawn as it.
                    return Tip((pool.stains and Text.Fought or Text.Stayed)(Trail.Account(pool), now))
                end, size, "pool")
            end
        end

        DrawMoments(sheet, opts.moments, mapID, At, pools, entry, now, fights, opts.elsewhere)
        Passes(mapID, At, entry, now, opts)
        self.counts.labels = 0

        for _, pool in ipairs(ALL) do pool:Finish() end
        local textures = 0
        for _, pool in ipairs(TEXTURES) do textures = textures + pool.used end
        self.counts.textures = textures
        DrawRing()
        -- How long it took to draw (/sd journey reports it).
        if started then self.buildMs = debugprofilestop() - started end
    end

    -- A layer of its own over the picture, for what is drawn on the card
    -- from outside: the tour's made-up road, its pool and its marks
    -- (UI/Windows/Intro/Tour.lua), each on a layer so it can be faded on its
    -- own and shown a piece at a time. A frame `level` levels over the
    -- picture (under the mat, the neat line and the photo corners, which lie
    -- over everything on it), placed about the picture's middle as the
    -- plate's own ink is, and a kit to draw on it as the plate draws:
    --   kit.Pool(layer, sublevel)  textures on the layer, handed out in turn
    --   kit.Prim(prim, texture)    one of the trail's primitives (Ink.Build's),
    --                              placed and lit as the plate's own trail
    --   kit.Text(font)             a font string on the layer
    --   kit.Place, kit.Quad, kit.PlaceText, kit.Width  the card's toolkit
    -- Nothing on it is begun or finished with the plate: the caller's own.
    function plate:Layer(level)
        local frame = CreateFrame("Frame", nil, content)
        frame:SetAllPoints(content)
        frame:SetFrameLevel(content:GetFrameLevel() + (level or 1))
        frame.anchorTo = pivot
        local kit = { frame = frame, Place = Place, Quad = Quad, PlaceText = PlaceText, Width = Width }
        function kit.Pool(layer, sublevel) return Pool(layer, sublevel, nil, frame) end
        function kit.Prim(prim, texture) return DrawPrim(prim, texture) end
        function kit.Text(font)
            local text = Style.Text(frame, font)
            text.anchorTo = pivot
            return text
        end
        return frame, kit
    end

    -- Where a point of the map (0..1) lies on the page, through the card's
    -- window and turn: for a leader to it.
    function plate:OnPage(x, y)
        local px, py = self.At(x, y, true)
        return OnPage(px, py)
    end

    -- What the pad stands on (UI/Journey/Pad.lua, .claude/controller-plan.md
    -- step 4b), found here so a feature's mark needs no pad code:
    -- plate:Marks() → every mark shown with a tooltip, each { frame (its
    -- hover square or a pass's button), key (the same however often it is
    -- drawn again: what it is and where on the card), what, x, y (its
    -- middle on the page, y down) }. The trail's pools are left out: up to
    -- HOVER.most of them would bury the marks (they keep their tooltips
    -- under the mouse); on a plate with no other mark they are its marks. plate:Corners() → the card's four corners on the
    -- page, turned, for the pad's outline round it.
    function plate:Marks()
        local out = {}
        local function Take(button, what)
            local at = button.padAt
            if not (at and button:IsShown()) then return end
            local px, py = OnPage(at[1], at[2])
            out[#out + 1] = { frame = button, what = what, x = px, y = py,
                key = string.format("%s:%d:%d", tostring(what), math.floor(at[1] + 0.5), math.floor(at[2] + 0.5)) }
        end
        for i = 1, hoverPool.used do
            local button = hoverPool[i]
            if button.tip and button.what and button.what ~= "pool" then Take(button, button.what) end
        end
        for _, button in ipairs(self.overButtons) do Take(button, "over") end
        -- (8 Nov 2026, in the client: a plate a stay, an arrival or a road
        -- opened has no mark but its trail's pools, so "Show marks"
        -- found nothing and A did nothing. With no other mark to bury, the
        -- pools are what there is to look at: they are walked then.)
        if not out[1] then
            for i = 1, hoverPool.used do
                local button = hoverPool[i]
                if button.tip and button.what == "pool" then Take(button, "pool") end
            end
        end
        return out
    end
    -- Whether the pad has a mark to stand on here (its "Show marks"
    -- is offered only then: a print of the road alone has none).
    function plate:HasMarks() return self:Marks()[1] ~= nil end
    function plate:Corners()
        local s = self.slot
        local out = {}
        for i, c in ipairs({ { 0, 0 }, { s.w, 0 }, { s.w, s.h }, { 0, s.h } }) do
            local px, py = OnPage(c[1], c[2])
            out[i] = { px, py }
        end
        return out
    end

    plate:SetSlot(slot)
    plate:Hide()
    return plate
end

-- A registered mark's kit (RegisterMark's `kit`) for somewhere that is not a
-- plate: the kind's card in the picker (UI/Journey/CardSheet.lua), so the
-- picker shows the mark as the map draws it, from its own `draw`, not a copy of
-- its shape. Textures on `frame`, from three pools (kit:Begin, kit:Finish round
-- each drawing); no light (nothing is lit on the slip but the slip). `place` is
-- Place's (region, x, y of its middle, w, h, turn), `quad` Quad's, the caller's
-- plane; `paper` the colour under it (kit.P). A mark's `arg` comes of moments,
-- and there are none here: its draw is asked with none, so a kind in the picker
-- must draw without one.
function Plate.MarkKit(frame, place, quad, paper)
    local function Layer(sublevel)
        return ns.UI.Pool.New(function() return frame:CreateTexture(nil, "ARTWORK", nil, sublevel) end)
    end
    local kit = { ink = Layer(3), inner = Layer(4), halo = Layer(2), P = paper, Quad = quad,
        INK = Style.INK, INK_STRONG = Style.INK_STRONG, Clamp = ns.UI.Pen.Clamp }
    function kit.Light() return 1 end
    function kit.Fill(texture, r, g, b, a)
        texture:SetColorTexture(r, g, b, a)
        texture:SetVertexColor(1, 1, 1, 1)
    end
    function kit.Place(region, x, y, w, h, turn) place(region, x + w / 2, y + h / 2, w, h, turn) end
    function kit.Dot(pool, x, y, size, colour, alpha)
        local texture = pool:Next()
        texture:SetVertexColor(1, 1, 1, 1)
        Style.Disc(texture, colour[1], colour[2], colour[3], alpha)
        place(texture, x, y, size, size)
        return texture
    end
    function kit.Box(pool, x, y, w, h, colour, alpha, turn)
        local texture = pool:Next()
        kit.Fill(texture, colour[1], colour[2], colour[3], alpha)
        place(texture, x, y, w, h, turn)
        return texture
    end
    function kit.Stroke(pool, x1, y1, x2, y2, width, colour, alpha)
        local dx, dy = x2 - x1, y2 - y1
        local length = math.sqrt(dx * dx + dy * dy)
        if length < 0.01 then return nil end
        local texture = pool:Next()
        kit.Fill(texture, colour[1], colour[2], colour[3], alpha)
        place(texture, (x1 + x2) / 2, (y1 + y2) / 2, length + 0.6, width, math.atan2(-dy, dx))
        return texture
    end
    function kit:Begin()
        self.ink:Begin(); self.inner:Begin(); self.halo:Begin()
    end
    function kit:Finish()
        self.ink:Finish(); self.inner:Finish(); self.halo:Finish()
    end
    return kit
end

-- A plate's share of the trail's caps, by its area (SHARE).
function Plate.Share(slot)
    return math.min(1, math.max(SHARE.least, slot.w * slot.h / SHARE.area))
end

Plate.PLATE, Plate.SHARE = PLATE, SHARE

-- What the plate's other files (Print, Marks, Interaction) share with this
-- one: each adds the function New calls to build its part of a plate.
-- MARK_ALL is the registered marks with the core's own turns among them,
-- for DrawMoments (Marks.lua).
Plate.Parts = { Clamp = Clamp, Tip = Tip, MARK_ALL = MARK_ALL }

-- The window a full page shows at `f` (screen px a px of art) round cx, cy
-- in an art box aw by ah, and, with `over`, the window drawn round it and
-- its box on the card (x, y, w, h, the card's margin `pad` in): the
-- window plus `over` of itself each side, within the map.
function Plate.Frame(mapID, f, cx, cy, aw, ah, pad, over)
    local LW, LH = LayerSize(mapID)
    local w, h = aw / (f * LW), ah / (f * LH)
    local x0, y0 = cx - w / 2, cy - h / 2
    local window = { x0, y0, x0 + w, y0 + h }
    if not over or over <= 0 then return window, nil end
    local d = { math.max(0, x0 - w * over), math.max(0, y0 - h * over), math.min(1, x0 + w + w * over),
        math.min(1, y0 + h + h * over) }
    local box = { pad + (d[1] - x0) * f * LW, pad + (d[2] - y0) * f * LH, (d[3] - d[1]) * f * LW, (d[4] - d[2]) * f * LH }
    return d, box
end

ns.UI.JourneyPlate = setmetatable(Plate, { __call = function(_, parent, slot) return New(parent, slot) end })
