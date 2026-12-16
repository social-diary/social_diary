-- Crafting milestones capture: the player's own "You create: ..." loot lines
-- (the first craft of each quality), and recipes learned inside a dungeon
-- (NEW_RECIPE_LEARNED while in a party or raid instance). Watching is the
-- route's (ns.Journey.Kept), as the firsts' and the caps' are.
--
-- CHAT_MSG_LOOT is shared with Features/Firsts, the dungeons and the hunts;
-- each keeps its own state and reads the line itself, so no order with them
-- matters. NEW_RECIPE_LEARNED is also Features/CityTrips', which keeps its
-- own count; independent. This file sits with the other feature captures.

local addonName, ns = ...

local CraftMilestones = ns.CraftMilestones

local function Level()
    local level = ns.Plain(UnitLevel("player"))
    return type(level) == "number" and level or nil
end

local function ItemID(link)
    return tonumber(type(link) == "string" and link:match("item:(%d+)") or nil)
end

-- An item's quality, by whatever the client offers.
local function Quality(link)
    local id = ItemID(link)
    if not id then return nil end
    if C_Item and C_Item.GetItemQualityByID then
        local q = ns.Plain(C_Item.GetItemQualityByID(id))
        if type(q) == "number" then return q end
    end
    if GetItemInfo then
        local _, _, q = GetItemInfo(id)
        return ns.Plain(q)
    end
end

-- "You create: [link]" (one or many): the player crafted it.
local CREATE = { "LOOT_ITEM_CREATED_SELF_MULTIPLE", "LOOT_ITEM_CREATED_SELF" }
ns.OnChat("CHAT_MSG_LOOT", function(text)
    local j = ns.Journey.Kept()
    if not j then return end
    text = ns.Plain(text)
    if type(text) ~= "string" then return end
    for _, g in ipairs(CREATE) do
        local args = ns.ReadString(_G[g], text)
        if args then
            local link = args[1]
            local q = Quality(link)
            if type(q) == "number" then
                CraftMilestones.RecordCraft(j, q, ns.Plain(link), Level(), ns.Where and ns.Where())
            end
            return
        end
    end
end)

-- A recipe learned inside a dungeon or raid: its name kept (not a bare id).
ns.On("NEW_RECIPE_LEARNED", function(_, recipeID)
    local j = ns.Journey.Kept()
    if not j then return end
    local inInstance, kind
    if IsInInstance then inInstance, kind = IsInInstance() end
    inInstance, kind = ns.Plain(inInstance), ns.Plain(kind)
    if not (inInstance and (kind == "party" or kind == "raid")) then return end
    local name = recipeID and GetSpellInfo and ns.Plain((GetSpellInfo(recipeID)))
    if type(name) ~= "string" or name == "" then return end
    local where = ns.Where and ns.Where()
    local mapID = type(where) == "table" and where.mapID or nil
    CraftMilestones.RecordDungeonRecipe(j, name, mapID, Level())
end)
