-- The Professions page: a character's trade life as the diary tells it, a
-- ledger newest first -- a profession come of age (its tiers), the first
-- crafts of each quality and the recipes found in dungeons. It is a recap,
-- not a tracker: written lines, no graphs or scores (the diary's rule, which
-- Your Diary's own page keeps too). A character picker chooses whose, like
-- Your Diary's; any of the user's characters with a road can be read.
--
-- A row opens the plate it sits on: Your Diary turns to that character at the
-- level where the moment happened, where its gem or stairs is on the map. So
-- the pictures are Your Diary's own, reached from here. Levels belong to Your
-- Diary and the purse to its prose (Features/Wealth), so neither is here.
--
-- The lines come from the character's road (Core/Journey.lua's skillCaps) and
-- the crafting milestones features register (Core/Milestones.lua). Read-only,
-- brought up to date as it opens. The ribbon's key stays "progress" (the page
-- registry, the pad scope); only what the player reads says Professions.

local addonName, ns = ...

local L, Fmt = ns.L, ns.Fmt
local Style = ns.Style
local FONT = Style.FONT
local J = ns.UI.Journal
local BOOK = J.BOOK

local ROW_H, ROWS = 20, 15
local LIST_TOP = 60

local page
local selected   -- nil = the logged-in character

-- Profession tiers by the rank that reaches them (the trainer caps).
local TIER = { [75] = "Journeyman", [150] = "Expert", [225] = "Artisan", [300] = "Master" }
-- A fallback profession icon by skill line where the live one was not kept
-- (Features/ProfessionCaps keeps the real one once the character plays).
local ICONS = {
    [171] = "Interface\\Icons\\Trade_Alchemy", [164] = "Interface\\Icons\\Trade_BlackSmithing",
    [333] = "Interface\\Icons\\Trade_Engraving", [202] = "Interface\\Icons\\Trade_Engineering",
    [182] = "Interface\\Icons\\Trade_Herbalism", [165] = "Interface\\Icons\\Trade_LeatherWorking",
    [186] = "Interface\\Icons\\Trade_Mining", [197] = "Interface\\Icons\\Trade_Tailoring",
    [356] = "Interface\\Icons\\Trade_Fishing", [185] = "Interface\\Icons\\INV_Misc_Food_15",
    [129] = "Interface\\Icons\\Spell_Holy_SealOfSacrifice", [393] = "Interface\\Icons\\INV_Misc_Pelt_Wolf_01",
}

local function Selected()
    return selected or ns.ownGUID
end

local function ClassColour(guid, token)
    if token and RAID_CLASS_COLORS and RAID_CLASS_COLORS[token] then
        local c = RAID_CLASS_COLORS[token]
        if c.GenerateHexColor then return "|c" .. c:GenerateHexColor() end
    end
    local f = ns.UI.Format
    return (f and f.ClassColor and f.ClassColor(guid)) or "|cffffffff"
end

-- The character's name as the account keeps it (the diary record may not hold
-- one's own character).
local function DisplayName(guid)
    local own = ns.OwnCharacters()
    local rec = own and own[guid]
    if rec and ns.JoinName then
        local n = ns.JoinName(rec.first, rec.surname)
        if n and n ~= "" then return n end
    end
    if ns.Characters and ns.Characters.FullName then
        local n = ns.Characters.FullName(guid)
        if n and n ~= "" then return n end
    end
    return rec and rec.first or guid
end

-- A date the diary's way ("6 October"), through the shared formatter.
local function When(t)
    t = tonumber(t)
    if not t then return "" end
    local F = ns.UI.Format
    if F and F.DayMonth then
        local ok, s = pcall(F.DayMonth, t)
        if ok and type(s) == "string" and s ~= "" then return s end
    end
    return date("%d %b", t)
end

--------------------------------------------------------------------------
-- The character picker
--------------------------------------------------------------------------

local function CharacterMenu(_, root)
    root:CreateTitle(L["Whose professions"])
    for _, c in ipairs(ns.UI.YourDiary.Characters()) do
        local guid = c.guid
        root:CreateRadio(ClassColour(guid, c.class) .. c.name .. "|r",
            function() return Selected() == guid end,
            function()
                selected = (guid ~= ns.ownGUID) and guid or nil
                ns.UI.RefreshProgressPage()
            end)
    end
end

--------------------------------------------------------------------------
-- The milestones
--------------------------------------------------------------------------

-- The trade life only: professions come of age, and the crafting milestones
-- features register (first crafts, dungeon recipes, Core/Milestones.lua).
-- Levels belong to Your Diary's own page and the purse to its prose
-- (Features/Wealth), so neither is repeated here.
local function Milestones(j)
    local out = {}
    if not j then return out end

    if type(j.skillCaps) == "table" then
        local skills = type(j.skills) == "table" and j.skills or {}
        for _, c in ipairs(j.skillCaps) do
            if type(c) == "table" and tonumber(c.t) and c.name then
                local rec = c.skillLine and skills[c.skillLine]
                local icon = (rec and rec.icon) or ICONS[c.skillLine]
                local tier = TIER[c.rank] and L[TIER[c.rank]] or tostring(c.rank)
                out[#out + 1] = { when = tonumber(c.t), icon = icon,
                    text = Fmt(L["%1$s reached %2$s##profession tier"], c.name, tier) }
            end
        end
    end

    -- Crafting milestones a feature registers (first crafts, dungeon recipes),
    -- added without the page naming the feature (Core/Milestones.lua).
    if ns.Milestones then
        for _, line in ipairs(ns.Milestones.Lines(j)) do out[#out + 1] = line end
    end

    table.sort(out, function(a, b) return (a.when or 0) > (b.when or 0) end)
    return out
end

--------------------------------------------------------------------------
-- The list
--------------------------------------------------------------------------

-- Opens the plate a milestone sits on: Your Diary, at the selected character,
-- on the level that holds the moment's time (YourDiary.OpenAt). A row with no
-- time (none today) simply does nothing.
local function Open(item)
    if not (item and item.when and ns.UI.YourDiary) then return end
    J.TurnTo("journey")
    ns.UI.YourDiary.SetViewing(Selected())
    if ns.UI.YourDiary.OpenAt then ns.UI.YourDiary.OpenAt(item.when) end
end

local function BuildRow(list)
    local row = Style.GroupedRow(list, function(row)
        row.icon = row:CreateTexture(nil, "ARTWORK")
        row.icon:SetSize(14, 14)
        row.icon:SetPoint("LEFT", 6, 0)
        if row.icon.SetTexCoord then row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92) end

        row.label = Style.Text(row, FONT.body)
        row.label:SetPoint("LEFT", 26, 0)
        row.label:SetWordWrap(false)

        row.date = Style.Text(row, FONT.small)
        row.date:SetPoint("RIGHT", -6, 0)
        row.date:SetJustifyH("RIGHT")
        return { row.icon, row.label, row.date }
    end)
    row:SetScript("OnClick", function(self) Open(self.item) end)
    return row
end

local function UpdateRow(row, item)
    if row:SetHeading(item) then return end
    if item.icon then
        row.icon:SetTexture(item.icon)
        row.icon:Show()
        row.label:SetPoint("LEFT", 26, 0)
    else
        row.icon:Hide()
        row.label:SetPoint("LEFT", 6, 0)
    end
    row.label:SetFontObject(item.prose and FONT.faded or FONT.body)
    row.label:SetText(item.text)
    row.date:SetText(When(item.when))
    if row.selected then row.selected:SetShown(false) end
end

--------------------------------------------------------------------------
-- The page
--------------------------------------------------------------------------

local function BuildPage(parent)
    page = {}
    page.count, page.heading = J.PageHeading(parent, L["Professions"])

    page.pick = Style.Link(parent, FONT.body, function(self)
        if MenuUtil and MenuUtil.CreateContextMenu then MenuUtil.CreateContextMenu(self, CharacterMenu) end
    end)
    page.pick:SetPoint("TOPLEFT", BOOK.LEFT_X, -36)
    -- The pad runs the same menu generator and opens a line the same way
    -- (UI/Progress/ProgressPad.lua); kept off the page table so the page stays
    -- data, not a module (tests/ui_layout.lua).
    J.Progress = { Menu = CharacterMenu, Open = Open }

    page.empty = Style.Text(parent, FONT.faded)
    page.empty:SetPoint("TOPLEFT", BOOK.LEFT_X, -LIST_TOP - 6)
    page.empty:SetWidth(BOOK.LEFT_W)
    page.empty:SetJustifyH("LEFT")

    page.list = J.List(parent, ROW_H, ROWS, BuildRow, UpdateRow,
        BOOK.RIGHT_W + BOOK.RIGHT_X - BOOK.LEFT_X, "TOPLEFT", BOOK.LEFT_X, -LIST_TOP)

    ns.UI.ProgressPage = page   -- test hook
    return page
end

function ns.UI.RefreshProgressPage()
    if not page then return end
    local guid = Selected()
    local token = ns.UI.YourDiary and ns.UI.YourDiary.ClassToken and ns.UI.YourDiary.ClassToken(guid)
    page.pick:SetText(ClassColour(guid, token) .. DisplayName(guid) .. "|r")

    local items = Milestones(guid and ns.Journey.For(guid))
    page.list:SetData(items)
    page.count:SetText(#items > 0 and tostring(#items) or "")
    page.empty:SetShown(#items == 0)
    page.empty:SetText(L["Nothing of this character's trades is kept yet."])
end

-- The amber ribbon's page, after Your Diary (UI/Journal/Pages.lua). Live
-- data, brought up to date as it opens.
J.RegisterPage("progress", {
    order = 15, ribbon = { colour = "amber", label = L["Professions"] }, leaf = 3, buildOrder = 45,
    build = function(container) BuildPage(container) end,
    refresh = function() ns.UI.RefreshProgressPage() end,
    title = function() return page and page.heading end,
})
