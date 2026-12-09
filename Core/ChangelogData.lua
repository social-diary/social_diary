-- The in-game changelog (Settings > About > Changelog,
-- UI/Settings/Sections/Changelog.lua): the newest releases of CHANGELOG.md.
-- Written by Dev/changelog.lua; do not edit by hand. Run it again after
-- CHANGELOG.md changes (tests/changelog.lua fails until you do).

local addonName, ns = ...

ns.Changelog = {
    {
        version = "5.2.0",
        summary = "With this update, the diary now marks players you've already met in the Dungeon Finder window with a paper strip, so you can see who you know in a group before you join. Also, Searching _Recently nearby_ now searches all days instead of just the selected one, and the look and feel settings get a page of their own.",
        groups = {
            { heading = "Shiny new Things", entries = {
                { text = "Group finder listings of people you know now are marked with a paper strip", sub = { { text = "Pointing at a listing names everyone in it you know" }, { text = "Run mates and people you dealt with lately get a fainter strip" }, { text = "Your labels (e.g. \"avoid\") are defining the style of the paper strip" }, { text = "You can turn this off in the settings." } } },
            } },
            { heading = "Changes", entries = {
                { text = "Searching _Recently nearby_ now looks through every day, not just one" },
                { text = "_Settings > Look and Feel_ is now a page of its own" },
            } },
            { heading = "Fixes", entries = {
                { text = "Stranger preview pages now show more relevant moments, such as dungeon runs" },
            } },
        },
    },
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
}
