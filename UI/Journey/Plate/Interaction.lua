-- What the player does to a plate: the click, the lean under the mouse,
-- looking closer on a full page (the wheel, the pad's zoom), the drag
-- that pans it, the right button, the cursor, and the pencil ring while a
-- card is written. One of the plate's four files: the spec is the header
-- of Plate.lua in this folder, whose New asks Parts.Interaction here to
-- build this part of each plate.

local addonName, ns = ...

local Plate = ns.UI.JourneyPlate
local Parts = Plate.Parts
local Clamp = Parts.Clamp

-- Under the mouse a plate that opens a zone's full page leans in: its
-- picture (the art, the ink and the marks) grows to `scale` about the
-- card's middle over `time` seconds, eased out, and back on leaving; the
-- card, its corners, glue and turn stay as they are. The picture is held
-- in a frame clipped to the box the turned art covers, and a mat of the
-- card's own stock lies over the card's margin (MAT), so what grows past
-- the turned neat line is under card, never over it. Laid flat as well:
-- it is a way of saying "this opens", not wear.
local ZOOM = { scale = 1.16, time = 0.2 }
-- A zone's full page looks closer under the wheel (JRN-14): each notch
-- `step` times as close, toward the point under the cursor, eased over
-- `time` seconds, from the fitted view (the whole height of the zone) to
-- the art's own size (`native`, 1 screen px a px of art: closer only
-- blurs). Each notch draws the picture at once for where the wheel is
-- going (it takes a few ms), its marks and lines at that zoom's size, and
-- eases the drawing in from where it was shown, scaled and shifted, so
-- the ink is right once it is there. That is while a drawing is quick:
-- where the last one took more than `budget` ms (plate.buildMs; a zone
-- inked to the trail's caps is some 3,000 textures, and two notches in a
-- frame were two such drawings in it), a notch draws nothing. The picture
-- as it is drawn is eased toward the notch's view, scaled and shifted as
-- a drag shifts it, and drawn once, `settle` seconds after the wheel has
-- stood still. A notch that changes nothing (more wheel at either end of
-- the range, which a trackpad's momentum sends by the dozen) is not
-- heard at all. A drag only shifts the picture;
-- `settle` seconds after it lets go the picture is drawn again for the
-- new window. Either way the rest of the zone is drawn round it (under the card's
-- margin, clipped) so a drag never runs off the art. No closer than
-- `native`, the whole zone is no more than its art's own size (a zone's
-- 1002 by 668 px), not much more than a window and a margin round it.
local FULLZOOM = { step = 1.25, time = 0.15, settle = 0.25, native = 1, overscan = math.huge, budget = 8 }
-- Dragging a full page pans it, fitted too (the fit is the zone's whole
-- height, so most zones run past the card's sides); a press that moves
-- less than `threshold` px is a click, which goes back.
local DRAG = { threshold = 4 }

--------------------------------------------------------------------------
-- A plate's handling
--------------------------------------------------------------------------

-- `shared` is New's (Plate.lua): the plate, its frames and what it draws
-- with, under the names they have there. Gives back DrawRing on it; the
-- plate's methods and scripts here are looked up when called.
function Parts.Interaction(shared)
    local plate, view, S = shared.plate, shared.view, shared.S
    local clip, content, pivot = shared.clip, shared.content, shared.pivot
    local Pool = shared.K.Pool
    local vignettePool = shared.vignettePool
    local DrawPrim = shared.DrawPrim

    -- The dashed ring in pencil at a spot of the map, while a card is being
    -- written for it (UI/Journey/CardSheet.lua): plate:SetRing({ mapID, x, y,
    -- look }), nil to take it off. On the picture, so the card's turn, a lean
    -- and a pan take it along; drawn again with the plate, so a zoom finds it its
    -- new place. Its own pool, outside ALL, as it is drawn after the rest and
    -- also between drawings, as it is set and taken off. Each dash is the pen's
    -- (Resample, Mitres, Stroke: the leaders' pencil, `look`'s colour, nib and
    -- alpha), its arc and radius a little uneven, seeded by the spot so it does
    -- not shift when drawn again.
    local ringPool = Pool("OVERLAY", 2, nil, content)
    plate.ringPool = ringPool
    local function DrawRing()
        ringPool:Begin()
        local r = plate.ringAt
        plate.ringPoint = nil
        if r and r.mapID == plate.mapID and plate.At then
            local cx, cy = plate.At(r.x, r.y, true)
            plate.ringPoint = { cx, cy }
            -- (the dashes are the pen's, UI/Ink/Pen.lua's Ring, shared with
            -- the run's map, UI/Dungeon/NoteMenu.lua)
            local prims = ns.UI.Pen.Ring({}, cx, cy, r.look, 1 + (r.x * 7919 + r.y * 104729) * 1000)
            for _, prim in ipairs(prims) do DrawPrim(prim, ringPool:Next()) end
        end
        ringPool:Finish()
    end
    function plate:SetRing(r)
        self.ringAt = r
        DrawRing()
    end

    -- What a click on the card does (the full page); nil for nothing.
    -- What a click on the card does: `fn(plate)`, nil for nothing. With
    -- `lean` (the close-ups), it leans in under the mouse (ZOOM).
    function plate:SetClick(fn, lean)
        self.onClick, self.leans = fn, fn ~= nil and lean ~= false
        -- The left button's alone: the right is plate:Right's, and on the
        -- card's own margin, outside the picture, it does nothing.
        S:SetScript("OnMouseUp", fn and function(_, which)
            if which and which ~= "LeftButton" then return end
            fn(plate)
        end or nil)
        clip:EnableMouse(fn ~= nil)
        self:Lean()
    end

    -- Leaning in (ZOOM): `zoom` from 0 to 1, eased out, run by a short
    -- OnUpdate that stops itself once it gets there; it follows the mouse
    -- over the picture, its marks included, so moving onto a mark never
    -- lets it go. plate.onZoom(plate, scale) hears each step (the page's
    -- leaders follow their marks).
    plate.zoom, plate.scale = 0, 1
    -- (plate.padLean: the pad is among its marks, UI/Journey/Pad.lua, and
    -- it leans in as under the mouse)
    local function Want()
        -- (not while a tick's motion holds the picture, plate:Glimpse)
        if plate.held then return 0 end
        return (plate.leans and (clip:IsMouseOver() or plate.padLean)) and 1 or 0
    end
    local function Apply()
        local t = 1 - (1 - plate.zoom) ^ 4
        plate.scale = 1 + (ZOOM.scale - 1) * t
        content:SetScale(plate.scale)
        if plate.onZoom then plate.onZoom(plate, plate.scale) end
    end
    local function Step(_, elapsed)
        local target, step = Want(), (elapsed or 0) / ZOOM.time
        if target > plate.zoom then
            plate.zoom = math.min(target, plate.zoom + step)
        else
            plate.zoom = math.max(target, plate.zoom - step)
        end
        Apply()
        if plate.zoom == target then clip:SetScript("OnUpdate", nil) end
    end
    function plate:Lean()
        if Want() ~= self.zoom then clip:SetScript("OnUpdate", Step) end
    end

    ----------------------------------------------------------------------
    -- Looking closer (FULLZOOM, DRAG): a full page under the wheel

    -- `look`: the view shown, `f` (screen px a px of art), `cx`, `cy` (the
    -- map point at the card's middle, 0..1); `drawn`, the view the picture
    -- was drawn at; `goal`, where the wheel is taking it; `fit`, `c0` the
    -- fitted view; LW, LH the art's size; onSettle(f, cx, cy) draws again.
    local look

    -- The print's darkened edges are in the picture (under its ink) but
    -- stay at the neat line: scaled with it by `scale`, each band is put
    -- back where it was drawn, so the wheel does not take them with it.
    local function Unscale(scale)
        for i = 1, vignettePool.used do
            local t = vignettePool[i]
            local h = t.home
            if h then
                t:ClearAllPoints()
                t:SetPoint("CENTER", S, "CENTER", h[1] / scale, h[2] / scale)
                t:SetSize(h[3] / scale, h[4] / scale)
            end
        end
    end

    -- The picture shifted `lx`, `ly` card px (x right, y down, unturned) and
    -- scaled by `scale` about the card's middle, in the card's own turn, the
    -- print's edges kept at the neat line: the full page's view (Show) and a
    -- close-up's held view (plate:Glimpse).
    local function Picture(lx, ly, scale)
        local a = view.turn or 0
        local c, sn = math.cos(a), math.sin(a)
        pivot:ClearAllPoints()
        pivot:SetPoint("CENTER", S, "CENTER", lx * c + ly * sn, lx * sn - ly * c)
        content:SetScale(scale)
        Unscale(scale)
    end

    -- The picture placed for the view shown against the view drawn: scaled
    -- by their ratio about the card's middle and shifted, in the card's own
    -- turn, so the map point at the middle is the one wanted.
    local function Show()
        local d, f = look.drawn, look.f
        local lx, ly = (d.cx - look.cx) * f * look.LW, (d.cy - look.cy) * f * look.LH
        plate.scale = f / d.f
        Picture(lx, ly, plate.scale)
    end

    -- A close-up's picture held at another view than it was drawn at, for a
    -- tick's motion (UI/Journey/Glide.lua): the map point `cx`, `cy` (0..1)
    -- at the card's middle, at `ratio` times the drawn window's scale, as
    -- the full page's view is shown (Picture). plate:Glimpse() gives it back
    -- as drawn, exactly (the pivot on the card's middle, no scale, the
    -- edges where Vignette put them), and lets it lean in again. Nothing on
    -- the plate reads the held view: its window, At and marks are the
    -- drawing's. Not on a full page (its own view, look).
    function plate:Glimpse(cx, cy, ratio)
        if look then return end
        if not cx then
            if not self.held then return end
            self.held = nil
            pivot:ClearAllPoints()
            pivot:SetPoint("CENTER", S, "CENTER")
            content:SetScale(1)
            Unscale(1)
            self:Lean()
            return
        end
        local w, s = self.window, self.slot
        if not (w and s) then return end
        if not self.held then
            -- (lying back first: a lean under the mouse let go)
            self.held = true
            self.Settle()
        end
        local kx, ky = (s.w - 2 * s.pad) / (w[3] - w[1]), (s.h - 2 * s.pad) / (w[4] - w[2])
        Picture(((w[1] + w[3]) / 2 - cx) * ratio * kx, ((w[2] + w[4]) / 2 - cy) * ratio * ky, ratio)
    end

    -- A view kept on the map: no further than the fit, the middle no
    -- nearer an edge than half the window.
    local function Hold(f, cx, cy)
        f = Clamp(f, look.fit, FULLZOOM.native)
        local s = plate.slot
        local hw, hh = (s.w - 2 * s.pad) / 2 / (f * look.LW), (s.h - 2 * s.pad) / 2 / (f * look.LH)
        cx = hw >= 0.5 and 0.5 or Clamp(cx, hw, 1 - hw)
        cy = hh >= 0.5 and 0.5 or Clamp(cy, hh, 1 - hh)
        return f, cx, cy
    end

    -- The wheel's easing, then the wait to draw sharp again: one short
    -- OnUpdate on the pivot, stopping itself once it has drawn. Held, only
    -- a new zoom is drawn (a drag draws again once let go); the press is
    -- carried on over the drawing. A zoom the wheel left undrawn (over
    -- FULLZOOM's budget) is drawn here, once it has stood still: it is the
    -- view shown that differs from the one drawn then, held or not.
    local Drag
    local function Redraw()
        local pressed = look.pressed
        look.redraws = (look.redraws or 0) + 1
        local g = look.goal
        look.onSettle(g.f, g.cx, g.cy)
        if pressed and look then
            look.pressed = pressed
            clip:SetScript("OnUpdate", Drag)
        end
    end
    local function Tick(_, elapsed)
        local m = look.move
        if m then
            m.t = m.t + (elapsed or 0)
            local p = math.min(1, m.t / FULLZOOM.time)
            local e = 1 - (1 - p) ^ 4
            look.f = m.f + (look.goal.f - m.f) * e
            look.cx = m.cx + (look.goal.cx - m.cx) * e
            look.cy = m.cy + (look.goal.cy - m.cy) * e
            if p >= 1 then
                look.f, look.cx, look.cy, look.move = look.goal.f, look.goal.cx, look.goal.cy, nil
            end
            Show()
            return
        end
        look.still = look.still + (elapsed or 0)
        if look.still >= FULLZOOM.settle then
            pivot:SetScript("OnUpdate", nil)
            local d, pressed = look.drawn, look.pressed
            look.goal = { f = look.f, cx = look.cx, cy = look.cy }
            if d.f ~= look.f or (not pressed and (d.cx ~= look.cx or d.cy ~= look.cy)) then
                Redraw()
            end
        end
    end
    local function Wait()
        look.still = 0
        pivot:SetScript("OnUpdate", Tick)
    end

    -- The point under the cursor: on the screen (UI units), and on the card
    -- from its middle, unturned, y down. Fields, so the tests can say.
    function plate.CursorScreen()
        local x, y = GetCursorPosition()
        local scale = clip:GetEffectiveScale() or 1
        return x / scale, y / scale
    end
    function plate.CursorLocal()
        local x, y = plate.CursorScreen()
        local mx, my = S:GetCenter()
        local X, Y = x - (mx or 0), y - (my or 0)
        local a = view.turn or 0
        local c, sn = math.cos(a), math.sin(a)
        return X * c + Y * sn, X * sn - Y * c
    end

    -- A notch of the wheel at qx, qy on the card: closer (up) or further,
    -- the map point there staying under it. At either end of the range a
    -- notch further on changes nothing (the point under the cursor stays
    -- where it is at the same zoom), and is not heard: nothing drawn, an
    -- ease on its way not begun again, the wait to draw sharp not put off.
    function plate:Wheel(delta, qx, qy)
        if not look then return end
        if not qx then qx, qy = plate.CursorLocal() end
        local g = look.goal
        local mx, my = g.cx + qx / (g.f * look.LW), g.cy + qy / (g.f * look.LH)
        local f = Clamp(g.f * FULLZOOM.step ^ (delta or 0), look.fit, FULLZOOM.native)
        if f == g.f then return end
        local cx, cy = mx - qx / (f * look.LW), my - qy / (f * look.LH)
        f, cx, cy = Hold(f, cx, cy)
        local shown = { f = look.f, cx = look.cx, cy = look.cy }
        look.goal = { f = f, cx = cx, cy = cy }
        -- Drawn now for where it is going, the whole zone round it, and
        -- eased in from where it was; or, where the last drawing was past
        -- the budget, left as drawn and eased toward it (Show scales and
        -- shifts it), to be drawn once the wheel is still (Tick).
        local d = look.drawn
        local quick = (self.buildMs or 0) <= FULLZOOM.budget
        if quick and (d.f ~= f or d.cx ~= cx or d.cy ~= cy) then Redraw() end
        look.f, look.cx, look.cy = shown.f, shown.cx, shown.cy
        look.move = { t = 0, f = shown.f, cx = shown.cx, cy = shown.cy }
        Show()
        Wait()
    end
    clip:SetScript("OnMouseWheel", function(_, delta) plate:Wheel(delta) end)

    -- The pad's look closer (UI/Journey/Pad.lua, .claude/controller-plan.md
    -- step 4d), with no cursor to say where: the same arithmetic as the
    -- wheel's and the drag's, about a point of the map (0..1) instead.

    -- A notch about map point x, y (a mark the pad is on): it stays where
    -- it is on the card, as the point under the cursor does for the wheel.
    -- Nil x: about the card's middle. False back at either end (no closer
    -- than `native`, no further than the fit), where nothing moves.
    function plate:ZoomAt(delta, x, y)
        if not look then return false end
        local g = look.goal
        local f = Clamp(g.f * FULLZOOM.step ^ (delta or 0), look.fit, FULLZOOM.native)
        if math.abs(f - g.f) < 1e-9 then return false end
        local qx, qy = 0, 0
        if x then qx, qy = (x - g.cx) * g.f * look.LW, (y - g.cy) * g.f * look.LH end
        self:Wheel(delta, qx, qy)
        return true
    end

    -- How far it can go now: "in" and "out", each true while a notch that
    -- way would move it (the pad's prompts).
    function plate:Zooms()
        if not look then return false, false end
        local f = look.goal.f
        return f < FULLZOOM.native - 1e-9, f > look.fit + 1e-9
    end

    -- Map point x, y within the view it is going to (look.goal), `margin`
    -- card px inside the neat line; true on a close-up (no look: it shows
    -- what it shows).
    function plate:InView(x, y, margin)
        if not look then return true end
        local s, g = self.slot, look.goal
        margin = margin or 0
        return math.abs((x - g.cx) * g.f * look.LW) <= s.w / 2 - s.pad - margin
            and math.abs((y - g.cy) * g.f * look.LH) <= s.h / 2 - s.pad - margin
    end

    -- Map point x, y brought to the middle (held on the map), eased as the
    -- wheel eases; drawn sharp again once it has stood `settle` seconds
    -- (Tick), never at once: the pad's walk asks this as it lands on a
    -- mark, and a redraw then would hand the marks round under it.
    function plate:PanTo(x, y)
        if not look then return end
        local f, cx, cy = Hold(look.goal.f, x, y)
        look.goal = { f = f, cx = cx, cy = cy }
        look.move = { t = 0, f = look.f, cx = look.cx, cy = look.cy }
        Wait()
    end

    -- Moved by dx, dy card px (x right, y down: what comes into view from
    -- that side), as a drag moves it the other way, at once; drawn sharp
    -- again once it has stood `settle` seconds. The right stick's, a
    -- frame at a time.
    function plate:Pan(dx, dy)
        if not look or look.pressed then return end
        local f, cx, cy = Hold(look.f, look.cx + dx / (look.f * look.LW), look.cy + dy / (look.f * look.LH))
        look.f, look.cx, look.cy, look.move = f, cx, cy, nil
        look.goal = { f = f, cx = cx, cy = cy }
        Show()
        Wait()
    end

    -- A press on the picture: a click, or a drag that pans.
    function Drag()
        local p = look and look.pressed
        if not p then
            clip:SetScript("OnUpdate", nil)
            return
        end
        if IsMouseButtonDown and not IsMouseButtonDown("LeftButton") then
            plate:Release("LeftButton")
            return
        end
        local x, y = plate.CursorScreen()
        local X, Y = x - p.x, y - p.y
        if X * X + Y * Y > DRAG.threshold * DRAG.threshold then p.moved = true end
        if not p.moved then return end
        local a = view.turn or 0
        local c, sn = math.cos(a), math.sin(a)
        local lx, ly = X * c + Y * sn, X * sn - Y * c
        local f, cx, cy = Hold(look.f, p.cx - lx / (look.f * look.LW), p.cy - ly / (look.f * look.LH))
        look.f, look.cx, look.cy, look.move = f, cx, cy, nil
        look.goal = { f = f, cx = cx, cy = cy }
        Show()
    end
    plate.Drag = Drag

    function plate:Press(which)
        if which and which ~= "LeftButton" then return end
        if not look then return end
        local x, y = plate.CursorScreen()
        look.pressed = { x = x, y = y, cx = look.cx, cy = look.cy }
        clip:SetScript("OnUpdate", Drag)
    end

    function plate:Release(which)
        if which and which ~= "LeftButton" then return end
        if not look then
            if self.onClick then self.onClick(self) end
            return
        end
        local p = look.pressed
        look.pressed = nil
        clip:SetScript("OnUpdate", nil)
        if p and p.moved then
            Wait()
        elseif self.onClick then
            self.onClick(self)
        end
    end
    clip:SetScript("OnMouseDown", function(_, which) plate:Press(which) end)
    clip:SetScript("OnMouseUp", function(_, which)
        plate:Release(which)
        if which == "RightButton" then plate:Right() end
    end)

    -- A right click on the picture: plate.onRight(plate, spot), `spot` the
    -- registered mark it fell on ({ kind, list }, the moments merged there),
    -- nil for anywhere else. Press and Release never hear this button, so the
    -- left's click and drag are as they were; while the left is held in a
    -- drag it is ignored, as the picture is on its way somewhere.
    function plate:Right(spot)
        if look and look.pressed then return end
        if self.onRight then self.onRight(self, spot) end
    end

    -- The point of the map under the cursor (0..1), the reverse of
    -- plate:OnPage: nil off the picture, on the card's margin, or past the
    -- map's edge. CursorLocal takes off the card's turn and the window's
    -- scale. On a full page the view shown is the truth, not the one drawn
    -- (a wheel or a drag moves the picture before it is drawn again), so it
    -- reads as the wheel's does. On a close-up the picture is where it was
    -- drawn, but leaned in (ZOOM) under this very mouse, scaled about the
    -- card's middle.
    function plate:MapAtCursor()
        local s, window = self.slot, self.window
        if not (s and window and self.box) then return nil end
        local qx, qy = plate.CursorLocal()
        if math.abs(qx) > s.w / 2 - s.pad or math.abs(qy) > s.h / 2 - s.pad then return nil end
        local x, y
        if look then
            x, y = look.cx + qx / (look.f * look.LW), look.cy + qy / (look.f * look.LH)
        else
            local scale = self.scale or 1
            x = window[1] + (s.w / 2 + qx / scale - self.box[1]) / self.fullW
            y = window[2] + (s.h / 2 + qy / scale - self.box[2]) / self.fullH
        end
        if x < 0 or x > 1 or y < 0 or y > 1 then return nil end
        return x, y
    end

    -- The point of the map (0..1) at a point of the card (x right, y down
    -- from its top left, as a button's `padAt`): MapAtCursor without the
    -- cursor, for the pad (UI/Journey/CardSheet.lua's PadWhere: a card added
    -- at a mark). The picture as drawn, not leaned; nil off the picture or
    -- past the map's edge.
    function plate:MapAtCard(cx, cy)
        local s, window = self.slot, self.window
        if not (s and window and self.box) then return nil end
        local x, y
        if look then
            local d = look.drawn or look
            x, y = d.cx + (cx - s.w / 2) / (d.f * look.LW), d.cy + (cy - s.h / 2) / (d.f * look.LH)
        else
            x = window[1] + (cx - self.box[1]) / self.fullW
            y = window[2] + (cy - self.box[2]) / self.fullH
        end
        if x < 0 or x > 1 or y < 0 or y > 1 then return nil end
        return x, y
    end

    -- Looking closer at a full page drawn at `o` = { f, cx, cy, fit, c0 =
    -- { cx, cy }, LW, LH, onSettle }; nil for none (a close-up).
    function plate:Look(o)
        pivot:SetScript("OnUpdate", nil)
        look = o and { f = o.f, cx = o.cx, cy = o.cy, fit = o.fit, c0 = o.c0, LW = o.LW, LH = o.LH,
            onSettle = o.onSettle, drawn = { f = o.f, cx = o.cx, cy = o.cy },
            goal = { f = o.f, cx = o.cx, cy = o.cy }, still = 0, redraws = o.redraws } or nil
        self.look = look
        clip:EnableMouseWheel(look ~= nil)
        pivot:ClearAllPoints()
        pivot:SetPoint("CENTER", S, "CENTER")
    end

    -- As it was, at once: drawn again, or put away mid-lean, mid-wheel or
    -- mid-drag: nothing left running or held, the picture at its place.
    local function Settle()
        plate.zoom = 0
        clip:SetScript("OnUpdate", nil)
        pivot:SetScript("OnUpdate", nil)
        if look then look.pressed, look.move = nil, nil end
        pivot:ClearAllPoints()
        pivot:SetPoint("CENTER", S, "CENTER")
        Apply()
        if look then Unscale(plate.scale) end
    end
    plate.Settle = Settle
    clip:SetScript("OnEnter", function() plate:Lean() end)
    clip:SetScript("OnLeave", function() plate:Lean() end)
    view:HookScript("OnHide", function()
        Settle()
        plate:Look(nil)
    end)

    shared.DrawRing = DrawRing
end

Plate.ZOOM, Plate.FULLZOOM, Plate.DRAG = ZOOM, FULLZOOM, DRAG
