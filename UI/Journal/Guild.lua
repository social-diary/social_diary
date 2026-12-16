-- The Guild Diary page (the guild-diary plan): time spent with guild-mates,
-- account-wide, drawn from Core/GuildDiary.lua's ledger. The left page lists
-- the guild's members the user has been with, longest time first; a link
-- under the heading picks which guild (the current one by default). The
-- right page sums it up. Read-only, brought up to date as it opens, like the
-- other live pages (UI/Journal/Nearby.lua).

local addonName, ns = ...

local L, Fmt = ns.L, ns.Fmt
local Style = ns.Style
local FONT = Style.FONT
local J = ns.UI.Journal
local BOOK = J.BOOK

local ROW_H, ROWS = 18, 16
local LIST_TOP = 60

local page
local selectedGuild   -- nil = the current guild (GuildDiary.MyGuild)

local function Dur(sec)
    sec = tonumber(sec) or 0
    if sec >= 3600 then return string.format("%.1f h", sec / 3600) end
    if sec >= 60 then return string.format("%d min", math.floor(sec / 60)) end
    return string.format("%d sec", math.floor(sec))
end

local function ClassColour(guid, token)
    if token and RAID_CLASS_COLORS and RAID_CLASS_COLORS[token] then
        local c = RAID_CLASS_COLORS[token]
        if c.GenerateHexColor then return "|c" .. c:GenerateHexColor() end
        return ("|cff%02x%02x%02x"):format((c.r or 1) * 255, (c.g or 1) * 255, (c.b or 1) * 255)
    end
    local f = ns.UI.Format
    return (f and f.ClassColor and f.ClassColor(guid)) or "|cffffffff"
end

--------------------------------------------------------------------------
-- The guild picker (a link under the heading)
--------------------------------------------------------------------------

local function Current()
    return selectedGuild or ns.GuildDiary.MyGuild()
end

local function GuildMenu(_, root)
    root:CreateTitle(L["Which guild"])
    local guilds = ns.GuildDiary.Guilds()
    if #guilds == 0 then return end
    for _, g in ipairs(guilds) do
        root:CreateRadio(g, function() return Current() == g end,
            function() selectedGuild = g; ns.UI.RefreshGuildPage() end)
    end
end

--------------------------------------------------------------------------
-- The list
--------------------------------------------------------------------------

local function BuildRow(list)
    local row = Style.GroupedRow(list, function(row)
        row.label = Style.Text(row, FONT.body)
        row.label:SetPoint("LEFT", 6, 0)
        row.label:SetWordWrap(false)
        row.value = Style.Text(row, FONT.small)
        row.value:SetPoint("RIGHT", -6, 0)
        row.value:SetJustifyH("RIGHT")
        return { row.label, row.value }
    end)
    row:SetScript("OnClick", function(self)
        local it = self.item
        if it and it.guid and J.Route(it.guid) then
            J.TurnTo("people")
            ns.UI.SelectPerson(it.guid)
        end
    end)
    return row
end

local function UpdateRow(row, item)
    if row:SetHeading(item) then return end
    row.label:SetText(ClassColour(item.guid, item.class) .. (item.name or "") .. "|r")
    row.value:SetText((item.seconds and item.seconds > 0) and Dur(item.seconds) or "-")
    if row.selected then row.selected:SetShown(false) end
end

--------------------------------------------------------------------------
-- The page
--------------------------------------------------------------------------

local function BuildPage(parent)
    page = {}
    page.count, page.heading = J.PageHeading(parent, L["Guild Diary"])

    page.pick = Style.Link(parent, FONT.body, function(self)
        if MenuUtil and MenuUtil.CreateContextMenu then MenuUtil.CreateContextMenu(self, GuildMenu) end
    end)
    page.pick:SetPoint("TOPLEFT", BOOK.LEFT_X, -36)
    J.Guild = { Menu = GuildMenu }  -- the pad's menu runs the same generator (UI/Journal/GuildPad.lua)

    page.list = J.List(parent, ROW_H, ROWS, BuildRow, UpdateRow,
        BOOK.LEFT_W + 20, "TOPLEFT", BOOK.LEFT_X - 6, -LIST_TOP)

    page.empty = Style.Text(parent, FONT.faded)
    page.empty:SetPoint("TOPLEFT", BOOK.LEFT_X, -LIST_TOP - 6)
    page.empty:SetWidth(BOOK.LEFT_W)
    page.empty:SetJustifyH("LEFT")

    -- Right page: a short summary.
    local r = CreateFrame("Frame", nil, parent)
    r:SetPoint("TOPLEFT", BOOK.RIGHT_X, -BOOK.TOP)
    r:SetSize(BOOK.RIGHT_W, BOOK.RIGHT_H)
    page.right = r
    page.sumTitle = Style.Text(r, FONT.title)
    page.sumTitle:SetPoint("TOPLEFT", 0, 0)
    page.sumTitle:SetWidth(BOOK.RIGHT_W)
    page.sum = Style.Text(r, FONT.body)
    page.sum:SetPoint("TOPLEFT", 0, -44)
    page.sum:SetWidth(BOOK.RIGHT_W)
    page.sum:SetJustifyH("LEFT")

    ns.UI.GuildPage = page  -- test hook
    return page
end

function ns.UI.RefreshGuildPage()
    if not page then return end
    local ledger, guild = ns.GuildDiary.Ledger(selectedGuild)
    ledger = ledger or {}

    page.pick:SetText(guild or L["No guild"])

    local total, withTime = 0, 0
    for _, row in ipairs(ledger) do
        total = total + (row.seconds or 0)
        if (row.seconds or 0) > 0 then withTime = withTime + 1 end
    end
    local mates = #ledger

    page.list:SetData(ledger)
    page.count:SetText(mates > 0 and tostring(mates) or "")

    local none = mates == 0
    page.empty:SetShown(none)
    page.empty:SetText(guild and L["No guild-mates recorded yet."]
        or L["You are not in a guild."])

    page.sumTitle:SetText(guild or "")
    page.sum:SetText(mates > 0
        and string.format("%d members\n%d you've spent time with\n%s together", mates, withTime, Dur(total))
        or "")
end

-- The blue ribbon's page, between People and the back (UI/Journal/Pages.lua).
-- It reads live data, so it is brought up to date as it opens.
J.RegisterPage("guild", {
    order = 25, ribbon = { colour = "blue", label = L["Guild Diary"] }, leaf = -3, buildOrder = 55,
    build = function(container) BuildPage(container) end,
    refresh = function() ns.UI.RefreshGuildPage() end,
    title = function() return page and page.heading end,
})
