-- Crafting milestones (Features/CraftMilestones/): the first craft of each
-- quality is kept once (uncommon, rare, epic), a later craft of the same
-- quality does not replace it, a recipe learned inside a dungeon is kept (and
-- one learned outside is not), and the Progress ledger shows a line for each
-- through ns.Milestones.

local T = ...
local mock = T.mock
local Section, Check, Eq = T.Section, T.Check, T.Eq
local ns = T.Boot()

-- The client's words and the items' qualities. Saved here and restored at the
-- end, so these do not leak into later test files (tests/ guidance: never
-- leave a client global the whole mock feature-tests for).
local orig = {
    create1 = _G.LOOT_ITEM_CREATED_SELF, createN = _G.LOOT_ITEM_CREATED_SELF_MULTIPLE,
    q2 = _G.ITEM_QUALITY2_DESC, q3 = _G.ITEM_QUALITY3_DESC, q4 = _G.ITEM_QUALITY4_DESC,
    getQ = _G.C_Item and _G.C_Item.GetItemQualityByID,
    getIcon = _G.C_Item and _G.C_Item.GetItemIconByID,
    spell = _G.GetSpellInfo, inInstance = _G.IsInInstance,
}
_G.LOOT_ITEM_CREATED_SELF = "You create: %s."
_G.LOOT_ITEM_CREATED_SELF_MULTIPLE = "You create: %sx%d."
_G.ITEM_QUALITY2_DESC, _G.ITEM_QUALITY3_DESC, _G.ITEM_QUALITY4_DESC = "Uncommon", "Rare", "Epic"
local QUAL = { [2996] = 2, [3000] = 2, [4238] = 3, [5000] = 4 }
_G.C_Item = _G.C_Item or {}
_G.C_Item.GetItemQualityByID = function(id) return QUAL[id] end
_G.C_Item.GetItemIconByID = _G.C_Item.GetItemIconByID or function() return 134400 end

local function Settle()
    mock.fire("PLAYER_ENTERING_WORLD")
    mock.RunTimers()
end

mock.position = { x = 0.5, y = 0.6 }
mock.mapID = 1412
Settle()
local j = ns.db.journey[ns.ownGUID]
Check(j, "setup: no route kept")

local function Create(name, id, n)
    local link = ("|cffffffff|Hitem:%d::::::::16:::::|h[%s]|h|r"):format(id, name)
    local text = n and ("You create: %sx%d."):format(link, n) or ("You create: %s."):format(link)
    mock.fire("CHAT_MSG_LOOT", text, "", "", "", "", "", 0, 0, "", 0, 1, ns.ownGUID)
end
local function Made() return (j.crafts or {}).made or {} end

--------------------------------------------------------------------------
Section("the first craft of each quality, kept once")

Create("Bolt of Linen Cloth", 2996)        -- uncommon
Check(Made()[2], "the first uncommon craft was not kept")
Eq(Made()[2].link:match("%[(.-)%]"), "Bolt of Linen Cloth", "the wrong item kept")
local firstT = Made()[2].t

Create("Coarse Thread Wrap", 3000)          -- another uncommon
Eq(Made()[2].t, firstT, "a later uncommon craft replaced the first")

Create("Smith's Hammer", 4238)              -- rare
Check(Made()[3], "the first rare craft was not kept")
Create("Dreadblade", 5000)                  -- epic
Check(Made()[4], "the first epic craft was not kept")

-- Grey (not tracked): no crash, nothing kept.
QUAL[1111] = 1
Create("Cracked Egg", 1111)
Eq(Made()[1], nil, "a grey craft was kept as a milestone")

--------------------------------------------------------------------------
Section("a recipe learned inside a dungeon, not outside")

_G.GetSpellInfo = function(id) return (id == 700 and "Recipe: Mageweave Bag") or ("Spell " .. id) end
_G.IsInInstance = function() return true, "party" end
mock.fire("NEW_RECIPE_LEARNED", 700)
Eq(#((j.crafts or {}).dungeon or {}), 1, "a recipe learned in a dungeon was not kept")
Eq(j.crafts.dungeon[1].recipe, "Recipe: Mageweave Bag", "the recipe's name not kept")

mock.fire("NEW_RECIPE_LEARNED", 700)         -- the same one again
Eq(#j.crafts.dungeon, 1, "the same recipe was kept twice")

_G.IsInInstance = function() return false end
mock.fire("NEW_RECIPE_LEARNED", 701)
Eq(#j.crafts.dungeon, 1, "a recipe learned outside a dungeon was kept")

--------------------------------------------------------------------------
Section("the Progress ledger shows a line for each milestone")

local lines = ns.Milestones.Lines(j)
Eq(#lines, 4, "not one ledger line per milestone (3 crafts + 1 recipe)")
local joined = {}
for _, l in ipairs(lines) do joined[#joined + 1] = l.text end
joined = table.concat(joined, " | ")
Check(joined:find("Epic", 1, true), "the epic craft has no line")
Check(joined:find("Dreadblade", 1, true), "the epic craft's item not named")
Check(joined:find("Mageweave", 1, true), "the dungeon recipe has no line")

--------------------------------------------------------------------------
Section("nothing is written while the route is not kept")

ns.db.settings.keepRoute = false
Create("Runecloth Bag", 4238)
Eq(#j.crafts.dungeon, 1, "setup unchanged")  -- sanity
Check(Made()[3].link:match("%[(.-)%]") == "Smith's Hammer", "a craft off the kept route replaced the first rare")
ns.db.settings.keepRoute = true

-- Restore the client globals this file set, so nothing leaks into later files.
_G.LOOT_ITEM_CREATED_SELF, _G.LOOT_ITEM_CREATED_SELF_MULTIPLE = orig.create1, orig.createN
_G.ITEM_QUALITY2_DESC, _G.ITEM_QUALITY3_DESC, _G.ITEM_QUALITY4_DESC = orig.q2, orig.q3, orig.q4
if _G.C_Item then _G.C_Item.GetItemQualityByID, _G.C_Item.GetItemIconByID = orig.getQ, orig.getIcon end
_G.GetSpellInfo, _G.IsInInstance = orig.spell, orig.inInstance
