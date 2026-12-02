-- The in-game changelog (Settings > About > Changelog,
-- UI/Settings/Sections/Changelog.lua): the newest releases of CHANGELOG.md.
-- Written by Dev/changelog.lua; do not edit by hand. Run it again after
-- CHANGELOG.md changes (tests/changelog.lua fails until you do).

local addonName, ns = ...

ns.Changelog = {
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
    {
        version = "5.0.1",
        summary = "This Update lets you import your Road to Sixty data into the diary, and Chinese, Japanese, Korean and Thai first letters no longer show as boxes.",
        groups = {
            { heading = "Shiny new Things", entries = {
                { text = "You can now import your Road to Sixty data into the Diary" },
            } },
            { heading = "Fixes", entries = {
                { text = "Chinese, Japanese, Korean and Thai first letters no longer show as boxes (#71, #79)" },
            } },
        },
    },
    {
        version = "5.0.0",
        summary = "v5 is Social Diary's biggest update yet! This is the _customization_ update. It allows you to finally choose what each page of _Your Diary_ shows! Just right-click the map and select `Choose what's on this page...` and you can select or deselect to your heart's content.\n\nAlso new is the option to design _your own Cards_. Again, right-click the map in _Your Diary_ and select `Add custom Event` and then choose `Other`. Now you can design the card exactly how you want to, to have it fit the memorable event you want to jot down.\n\nLastly, you can now design _Auto-Add Rules_ to automatically add players that fit certain criteria (trading, grouping, ...).\n\nUnrelated, but still really cool: The Diary now finds players that wear your crafted items and notifies you about that!\n\nComing in a later `5.x` Update: Note Pages for diary entries – a page where you can freely write about the player without it having to fit into some timeline or map.\n\nI hope you enjoy these new features! Thanks for all your warm words, and thanks to all contributors on GitHub!",
        groups = {
            { heading = "Shiny new Things", entries = {
                { text = "You can now choose what each page of _Your Diary_ shows", sub = { { text = "Right-click a _Plate_ or a person to leave it out" } } },
                { text = "Add or edit your own cards on _Your Diary_'s _Plates_", sub = { { text = "They also show on that person's page" }, { text = "Turn a note on someone's page into a card" } } },
                { text = "_Auto-Add Players_ now follows rules you create yourself", sub = { { text = "A rule can also tag the people it adds" } } },
                { text = "_Your Diary_ now remembers your city trips" },
                { text = "_Your Diary_ notices people wearing gear you made them", sub = { { text = "It also remembers who gave or sold you your gear" } } },
                { text = "_Toasts_ can now all be switched off at once" },
                { text = "Write your own notes on a run's map in the _Dungeon View_", sub = { { text = "Notes can be pinned to a boss" }, { text = "Anyone you name on a note finds it on their timeline" } } },
            } },
            { heading = "Changes", entries = {
                { text = "_Dungeon View_ maps and bosses are up to date with Dungeon Crawler Forever" },
            } },
            { heading = "Fixes", entries = {
                { text = "Lucky and unlucky quest drops in _Your Diary_ are judged fairly now" },
                { text = "A death to another player is no longer written down twice (#74)" },
            } },
        },
    },
}
