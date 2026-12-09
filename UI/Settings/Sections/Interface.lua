-- Settings: Interface (UI/Settings/Page.lua lists the sections; the
-- controls are UI/Settings/Kit.lua's): tooltips, the group finder slips, the
-- minimap button, the hints on the pages and the one after a major update.
-- Its subpages are LookAndFeel.lua, Toasts.lua, Shortcuts.lua, Dungeons.lua
-- and Language.lua beside it, always listed under it.

local addonName, ns = ...

local L, Fmt = ns.L, ns.Fmt

local Style = ns.Style
local FONT = Style.FONT
local SettingsUI = ns.UI.Settings
local Kit = SettingsUI.Kit
local Switch, DependsOn = Kit.Switch, Kit.DependsOn
local INDENT = Kit.INDENT

local function BuildInterface(pane, c)
    local page = SettingsUI.page

    c:Heading(L["Tooltips"])
    page.tooltips = Switch(c, L["Add diary lines to player tooltips"], "tooltips")
    page.tooltipSeen = Switch(c, L["For everyone else, how often you have seen them"], "tooltipSeen", INDENT)
    DependsOn(page.tooltipSeen, "tooltips")

    -- The slips on the game's group finder (UI/Blizzard/GroupFinder.lua,
    -- which hears the setting change itself): one switch for the strip on
    -- a listing and the leaf beside its hover. The label is the tooltip
    -- switch's twin; the small print says which listings get a slip, what
    -- the hover adds, and that nobody else sees it.
    c:Heading(L["Group finder"])
    page.groupFinder = Switch(c, L["Add diary slips to the group finder"], "groupFinder", nil, nil,
        L["A listing with someone from your diary gets a slip with their tags and the dungeons you ran together. Point at it to read about everyone you know in that group. Nobody else sees the slips."])
    -- Stage 2: the same for people the diary knows without holding them
    -- (ran a dungeon with you, or dealt with you lately).
    -- "People outside the diary" is the Memory page's name for them; the
    -- small print says who, and who not (seen in passing only).
    page.groupFinderStrangers = Switch(c, L["Also for people outside the diary"], "groupFinderStrangers",
        INDENT, nil,
        L["A plainer slip for anyone you ran a dungeon or raid with, and anyone you grouped, traded, talked or fought with lately. Not for people you only saw in passing."])
    DependsOn(page.groupFinderStrangers, "groupFinder")

    c:Heading(L["Minimap"])
    page.minimapButton = Switch(c, L["Show a button on the minimap"], "minimapButton", nil,
        function() ns.UI.MinimapButton.Refresh() end)

    -- HNT-10: the hints on the pages (Core/Hints.lua). About the person at
    -- the keyboard, not the character, so an account setting, and it says so.
    c:Heading(L["Hints"])
    page.showHints = Switch(c, L["Show hints about things you may have missed"], "showHints", nil,
        function(on) if not on and ns.UI.HintSlip then ns.UI.HintSlip.Hide() end end,
        L["Now and then a small note on the page points something out. Applies to every character."])
    page.hintsAgain = Style.Link(pane, FONT.body, function()
        ns.Hints.Reset()
        ns.Print(L["the hints come again, each the next time its page is open."])
    end)
    page.hintsAgain:SetText(L["Show hints again"])
    c:Place(page.hintsAgain, 18, 0, 8)
    -- The notice after a major update (Core/Hints.lua, the major-update
    -- hint): its own switch, not under showHints, as it tells of the
    -- update rather than of something on a page. The account's too.
    page.showUpdateHint = Switch(c, L["Show a hint after a big update"], "showUpdateHint", nil, nil,
        L["When a new major version such as 3.0 is installed, the book points you to what changed. Applies to every character."])
end

SettingsUI.RegisterSection("interface", { order = 20, label = L["Interface"],
    build = BuildInterface })
