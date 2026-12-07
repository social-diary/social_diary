-- The in-game changelog (Settings > About > Changelog,
-- UI/Settings/Sections/Changelog.lua): the newest releases of CHANGELOG.md.
-- Written by Dev/changelog.lua; do not edit by hand. Run it again after
-- CHANGELOG.md changes (tests/changelog.lua fails until you do).

local addonName, ns = ...

ns.Changelog = {
    {
        version = "5.1.4",
        summary = "This update brings in save file improvements and a new view to see exactly what parts make up your save file.",
        groups = {
            { heading = "Shiny new Things", entries = {
                { text = "_Settings > Memory_ now shows how full your save file is broken down by addon section" },
            } },
            { heading = "Changes", entries = {
                { text = "Strangers are now saved far more compactly" },
                { text = "_Keep at most this many strangers_ (Settings > Memory) now goes up to 200,000" },
            } },
        },
    },
    {
        version = "5.1.3",
        summary = "This small update brings Korean language support as well as a more clear interface for player heatmaps, as well as minor fixes.",
        groups = {
            { heading = "Shiny new Things", entries = {
                { text = "Added Korean Language Support" },
                { text = "Clicking a stranger in _Recently Nearby_ now opens up their preview diary page" },
            } },
            { heading = "Changes", entries = {
                { text = "The Heatmap of a diary entry now lists available zones on a separate sheet" },
            } },
            { heading = "Fixes", entries = {
                { text = "Margin cards in _Your Diary_ can no longer be drawn twice" },
            } },
        },
    },
    {
        version = "5.1.2",
        summary = "A small Update: a very large diary now forgets its oldest strangers when you log out, so the game can always load it, and place names read more naturally in Brazilian Portuguese.",
        groups = {
            { heading = "Changes", entries = {
                { text = "Zone and dungeon names now read with their article in Brazilian Portuguese" },
            } },
            { heading = "Fixes", entries = {
                { text = "A very large diary no longer grows too big to load" },
            } },
        },
    },
    {
        version = "5.1.1",
        summary = "This update keeps your diary safer and more accurate: it warns you when a save file didn't load, and dungeon runs, boat rides, close calls as well as deaths by your own spells are recorded more faithfully.",
        groups = {
            { heading = "Changes", entries = {
                { text = "The diary warns you in chat when a save file didn't load" },
                { text = "A death to your own Hellfire, Demonic Rune or Sapper Charge now says so" },
            } },
            { heading = "Fixes", entries = {
                { text = "A second dungeon clear is no longer merged into the first run" },
                { text = "Time logged out no longer counts as time inside a dungeon" },
                { text = "Boat and zeppelin rides no longer draw a road across the sea" },
                { text = "_Close calls_ are no longer recorded for fights that never got low" },
                { text = "Dying to your own spell no longer counts as a fight with a player" },
            } },
        },
    },
    {
        version = "5.1.0",
        summary = "This Update brings Arathi Basin into _Your Diary_: every match gets its own hand-drawn map, placing the fights where you likely fought them. The people you meet in battlegrounds now show up in _Recently Nearby_, so you'll spot the same opponents coming back more easily.",
        groups = {
            { heading = "Shiny new Things", entries = {
                { text = "Each Arathi Basin match gets its own hand-drawn map page", sub = { { text = "It shows where you fought, fell, and took or held bases" }, { text = "Margin strips pick out the moments you'd remember, like a nemesis" } } },
                { text = "Opening the diary during a battleground shows that match's page directly" },
                { text = "Names on a battleground's scoreboard can be clicked to open their page" },
                { text = "Everyone on a battleground's scoreboard now shows up in _Recently nearby_" },
                { text = "_Recently nearby_ now also works in dungeons and battlegrounds" },
                { text = "_Auto-Add Rules_ can now count battleground groups", sub = { { text = "Tick the new _Battlegrounds_ place in your existing rules" } } },
            } },
            { heading = "Changes", entries = {
                { text = "Battleground teammates now show as fought with, in the battleground itself", sub = { { text = "This also updates people already in your diary" } } },
            } },
            { heading = "Fixes", entries = {
                { text = "The diary no longer names you as your own killer if you added yourself to your Diary (why though?)" },
            } },
        },
    },
}
