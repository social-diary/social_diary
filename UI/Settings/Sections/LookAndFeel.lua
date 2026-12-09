-- Settings: Look and Feel, Interface's first subpage (UI/Settings/Page.lua
-- lists the sections; the controls are UI/Settings/Kit.lua's): paper grain,
-- the diary's size, page turns, flat sheets and the map sheets' fog.

local addonName, ns = ...

local L = ns.L

local Style = ns.Style
local SettingsUI = ns.UI.Settings
local Kit = SettingsUI.Kit
local Switch = Kit.Switch

-- The paper's grain, in percent of its designed strength.
local GRAIN = { min = 0, max = 200, step = 25, unit = "%", mark = 100 }
-- The diary's size, in percent (UI/Kit/Scale.lua). Settled: the book it
-- lies in grows once the mouse lets go, not under the drag.
local RANGE = ns.UI.Scale.RANGE
local SIZE = { min = RANGE.min, max = RANGE.max, step = RANGE.step, unit = "%", mark = 100, settle = true }

local function BuildLookAndFeel(pane, c)
    local page = SettingsUI.page

    page.paperGrain = Kit.Slider(c, L["Paper Texture Intensity"], "paperGrain", GRAIN, Style.SetGrain)
    page.diaryScale = Kit.Slider(c, L["Diary Size"], "diaryScale", SIZE,
        function() ns.UI.Scale.Apply() end,
        L["On a smaller screen, the diary grows only as large as fits. Applies to every character."])
    page.bookStack = Switch(c, L["Simulate Page Turns"], "bookStack", nil,
        function() ns.UI.Journal.TurnStack() end,
        L["New Diary entries add pages, and the book turns to the new page."])
    page.flatSheets = Switch(c, L["Flat paper only"], "flatSheets", nil, nil,
        L["No folds or bends on the sheets, and a person’s name sits straight on their page."])
    page.revealMap = Switch(c, L["Use fully discovered map for map sheets"], "revealMap", nil, nil,
        nil)
end

SettingsUI.RegisterSection("look", { order = 21, label = L["Look and Feel"], parent = "interface",
    build = BuildLookAndFeel })

-- The saved grain, as soon as the saved settings are there (Core/Events.lua
-- loads first, so its handler has run) and before anything is built with it.
ns.On("ADDON_LOADED", function(_, loaded)
    if loaded ~= addonName then return end
    Style.SetGrain(Style.OnScale(Kit.Saved().paperGrain, GRAIN.min, GRAIN.max, GRAIN.step))
end)
