-- Crafting milestones' part of /sd testdata (Dev/TestData.lua,
-- TestData.Register): the made-up route's first crafts, a green at level 11
-- and a blue at level 12, each on the plate of the zone it was made in (the
-- same stops the profession caps use, Features/ProfessionCaps/Dev.lua, so
-- the gem and the stairs share a plate). Development tooling: listed in the
-- TOC's do-not-package block, and left out by .pkgmeta.

local addonName, ns = ...

local TestData = ns.TestData
local BARRENS = 1413

-- An item link whose quality the diary reads from its colour (Core/Timeline's
-- Quality): green 1eff00, blue 0070dd, purple a335ee.
local function Link(hex, id, name)
    return ("|cff%s|Hitem:%d::::::::16:::::|h[%s]|h|r"):format(hex, id, name)
end
local GREEN, BLUE = "1eff00", "0070dd"

-- The route's first crafts (ns.CraftMilestones.RecordCraft's records), kept by
-- quality, at the level of the stop they are timed by. Both at the pretend
-- cap (level 16, the Lushwater Oasis in The Barrens), a little apart from the
-- oasis's own marks, so the gems share that plate without crowding the
-- campfire-tuned pages below.
TestData.Register("route", function(c)
    local j, Stop = c.j, c.Stop
    local stop = Stop(16, "Lushwater Oasis")
    if not stop then return end
    j.crafts = j.crafts or {}
    j.crafts.made = {}
    local function Made(quality, ago, x, y, hex, id, name)
        j.crafts.made[quality] = { t = stop.to - ago, level = stop.level,
            link = Link(hex, id, name), mapID = BARRENS, x = x, y = y }
    end
    -- A first green, then a first blue, both made at the oasis.
    Made(2, 900, 0.47, 0.49, GREEN, 4238, "Rough Weightstone")
    Made(3, 400, 0.50, 0.52, BLUE, 7005, "Gemmed Copper Gear")
end)
