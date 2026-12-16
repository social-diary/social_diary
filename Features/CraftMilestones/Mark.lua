-- A first craft's mark on Your Diary's plates (Plate.RegisterMark,
-- UI/Journey/Plate/Plate.lua), drawn where it was made through the plate's
-- kit: a cut gem, in the ink of the item's own quality tinted part of the
-- way from the plain ink, so a blue or a purple only hints at its colour
-- (the firsts' pouch does the same, Features/Firsts/Mark.lua). Several
-- crafts on one spot share one gem, the best of them colouring it, their
-- tooltip telling them together.
--
-- Solid and faceted, so never the hollow lozenge of a first sighting nor
-- the ring of time together; a mass, never the death's thin cross; pointed,
-- never the pouch's round foot. A first draft of the glyph (14 Dec 2026):
-- the look is to be settled on a screenshot round through the proposal
-- tooling (.claude/skills/plates/tools/), as the skill asks for a new mark.

local addonName, ns = ...

local CraftMilestones = ns.CraftMilestones

-- A cut gem, about the other marks' height: a narrow crown at the top, a
-- wide girdle at `crown` above the middle, and a long point below. `tint`
-- of the way from plain ink towards the item's quality ink.
local GEM = { hw = 4.2, hh = 5.6, crown = 1.6, tint = 0.6, height = 11.2 }
CraftMilestones.GEM = GEM

local function Quality(m)
    local rec = m.craft or m
    return ns.Timeline.Quality(rec.link) or 0
end

-- Ranked right after the profession cap's stairs (20), both rank-2 trade
-- moments: find 5, finale 10, skill 20, craft 22, close 30, ... At most 6
-- a plate; kept (plate.craftMarks) with the ink each was drawn in (`arg`).
ns.UI.JourneyPlate.RegisterMark("craft", {
    -- Its row in "Choose what's on this page" (UI/Journey/Choose.lua): short.
    label = function(rec, m) return CraftMilestones.Row(rec or (m and m.craft)) end,
    order = 22, cap = 6, count = "crafts",
    radius = GEM.hw + 1, halo = GEM.height + 3, hover = GEM.height + 3,
    tip = function(m, now) return CraftMilestones.Tip(m.craft, now) end,
    -- Every craft on the spot told once together (CraftMilestones.Tips).
    tips = function(list, now) return CraftMilestones.Tips(list, now) end,
    keep = "craftMarks",
    -- The best of them first (by quality, then the oldest), and the ink the
    -- gem is drawn in: plain ink, or the best one's quality ink part way.
    arg = function(list)
        table.sort(list, function(a, b)
            local qa, qb = Quality(a), Quality(b)
            if qa ~= qb then return qa > qb end
            return (a.t or 0) < (b.t or 0)
        end)
        local INK = ns.Style.INK_STRONG
        local own = Quality(list[1]) >= 2 and ns.Style.QualityInk(Quality(list[1]))
        if not own then return INK end
        local t = GEM.tint
        return { INK[1] + (own[1] - INK[1]) * t, INK[2] + (own[2] - INK[2]) * t,
            INK[3] + (own[3] - INK[3]) * t }
    end,
    -- A cut gem in `colour`, lit where it lies: a kite of solid ink (top
    -- point, girdle corners, bottom point), with a sliver of paper across
    -- the crown for the table facet.
    draw = function(kit, x, y, colour)
        local G = GEM
        colour = colour or kit.INK_STRONG
        local light = kit.Light(x, y)
        local body = kit.ink:Next()
        kit.Fill(body, colour[1] * light, colour[2] * light, colour[3] * light, 1)
        if not kit.Quad(body, x, y - G.hh, x + G.hw, y - G.crown, x, y + G.hh, x - G.hw, y - G.crown) then
            kit.Box(kit.ink, x, y, G.hw * 1.4, G.hh * 1.4, colour, 1)
            return
        end
        local facet = kit.inner:Next()
        kit.Fill(facet, kit.P[1], kit.P[2], kit.P[3], 1)
        if not kit.Quad(facet, x, y - G.hh + 1.0, x + G.hw * 0.5, y - G.crown,
            x, y - G.crown + 0.6, x - G.hw * 0.5, y - G.crown) then
            facet:Hide()
        end
    end,
})
