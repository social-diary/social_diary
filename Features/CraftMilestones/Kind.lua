-- Crafting milestones (the progression plan): the first time the character
-- crafts an item of each quality -- uncommon, rare, epic -- and a recipe
-- learned inside a dungeon. Kept on the road (j.crafts) and shown as lines on
-- the Progress page through the milestone registry (Core/Milestones.lua).
-- Nothing here goes on the diary's timeline or plates.
--
--   j.crafts = {
--     made    = { [quality] = { t, level, link, mapID, x, y } },  -- the first of 2, 3, 4
--     dungeon = { { t, level, recipe = <name>, instance = <mapID> }, ... },  -- newest-capped
--   }
--
-- A made craft keeps where it was made (ns.Where's shape), so it can be
-- placed on Your Diary's plates like a profession cap; a dungeon recipe keeps
-- only the instance's mapID (nowhere inside, placed by the route at its time).
--
-- The folder is Kind.lua (this: the record and the ledger lines) and
-- Capture.lua (the client events). Core never names it.

local addonName, ns = ...

local CraftMilestones = {}
ns.CraftMilestones = CraftMilestones

-- Qualities worth a milestone: uncommon (2) and up. Grey and white are not.
local QUALITIES = { [2] = true, [3] = true, [4] = true, [5] = true }
local DUNGEON_CAP = 25

-- The first craft of `quality`, if not kept yet. `where` is where it was
-- made (ns.Where's shape), kept so it can sit on a plate. Returns the record,
-- or nil.
function CraftMilestones.RecordCraft(j, quality, link, level, where)
    if not (type(j) == "table" and QUALITIES[quality]) then return nil end
    if type(j.crafts) ~= "table" then j.crafts = {} end
    if type(j.crafts.made) ~= "table" then j.crafts.made = {} end
    if j.crafts.made[quality] then return nil end
    local rec = { t = ns.Now(), level = level, link = link }
    if type(where) == "table" then rec.mapID, rec.x, rec.y = where.mapID, where.x, where.y end
    j.crafts.made[quality] = rec
    return rec
end

-- A recipe learned in a dungeon, once each, newest kept. Returns the record.
function CraftMilestones.RecordDungeonRecipe(j, recipe, instance, level)
    if type(j) ~= "table" or not recipe then return nil end
    if type(j.crafts) ~= "table" then j.crafts = {} end
    if type(j.crafts.dungeon) ~= "table" then j.crafts.dungeon = {} end
    local list = j.crafts.dungeon
    for _, rec in ipairs(list) do if rec.recipe == recipe then return nil end end
    list[#list + 1] = { t = ns.Now(), level = level, recipe = recipe, instance = instance }
    while #list > DUNGEON_CAP do table.remove(list, 1) end
    return list[#list]
end

-- The quality's name as the client gives it ("Rare"); its number as a
-- fallback. Game text, left in the client's words (the copywriter, §2).
local function QualityName(q)
    local desc = _G["ITEM_QUALITY" .. tostring(q) .. "_DESC"]
    return type(desc) == "string" and desc or tostring(q)
end

local function ItemName(link)
    return type(link) == "string" and link:match("%[(.-)%]") or nil
end

local function ItemIcon(link)
    local id = type(link) == "string" and tonumber(link:match("item:(%d+)"))
    if id and C_Item and C_Item.GetItemIconByID then return C_Item.GetItemIconByID(id) end
end

-- The Progress ledger's crafting lines for a road.
ns.Milestones.Register(function(j)
    local out = {}
    local crafts = type(j) == "table" and j.crafts
    if type(crafts) ~= "table" then return out end

    for q, rec in pairs(type(crafts.made) == "table" and crafts.made or {}) do
        if type(rec) == "table" and tonumber(rec.t) then
            local name = ItemName(rec.link)
            local text = name
                and ns.Fmt(ns.L["Crafted your first %1$s: %2$s##craft"], QualityName(q), name)
                or ns.Fmt(ns.L["Crafted your first %s##craft"], QualityName(q))
            out[#out + 1] = { when = tonumber(rec.t), icon = ItemIcon(rec.link), text = text }
        end
    end

    for _, rec in ipairs(type(crafts.dungeon) == "table" and crafts.dungeon or {}) do
        if type(rec) == "table" and tonumber(rec.t) and rec.recipe then
            out[#out + 1] = { when = tonumber(rec.t),
                text = ns.Fmt(ns.L["Discovered %s in a dungeon"], rec.recipe) }
        end
    end

    return out
end)

--------------------------------------------------------------------------
-- The recap's moment: a first craft on Your Diary's plates
--------------------------------------------------------------------------
--
-- The first craft of each quality is placed where it was made (its mapID,
-- x, y, kept by RecordCraft), and shown as a cut gem on the plate
-- (Mark.lua), with a word in the level's prose and the plate's caption
-- (Text.lua). A dungeon recipe is not placed: it happens inside an
-- instance, with no spot of its own, so it stays as a Progress line (above)
-- until the professions page gathers it.
--
-- Rank 2 and light, beside a profession cap (60) and a first found (10):
-- after the people you were with, before a death, a close call and luck,
-- and well before the level's pin. Light, because its words are all it has
-- and nothing goes in the margin, so a plate of crafts and places alone is
-- given a print, not a full slot. Order 70 puts it after the caps among
-- the features' moments.
ns.JourneyRecap.RegisterMoment("craft", { order = 62, entry = "crafts", field = "craft", rank = 2, light = true,
    gather = function(j, a, b, e)
        local made = type(j.crafts) == "table" and type(j.crafts.made) == "table" and j.crafts.made or {}
        for _, rec in pairs(made) do
            if type(rec) == "table" and tonumber(rec.t) and rec.t >= a and rec.t < b then
                e.crafts[#e.crafts + 1] = rec
            end
        end
        table.sort(e.crafts, function(p, q) return (p.t or 0) < (q.t or 0) end)
    end,
    moment = function(j, rec, Own)
        local map, x, y = Own(j, rec.mapID, rec.x, rec.y, rec.t)
        return { kind = "craft", t = rec.t, craft = rec }, map, x, y
    end })
