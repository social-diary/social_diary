-- The in-game changelog (Settings > About > Changelog,
-- UI/Settings/Sections/Changelog.lua): the newest releases of CHANGELOG.md.
-- Written by Dev/changelog.lua; do not edit by hand. Run it again after
-- CHANGELOG.md changes (tests/changelog.lua fails until you do).

local addonName, ns = ...

ns.Changelog = {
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
    {
        version = "4.2.6",
        summary = "This Update makes your save files around 60 to 80% smaller, and a new _Memory_ setting caps how many strangers the diary keeps.",
        groups = {
            { heading = "Shiny new Things", entries = {
                { text = "_Memory_ settings can now cap how many strangers are kept" },
            } },
            { heading = "Changes", entries = {
                { text = "Strangers now take far less room in your save files" },
            } },
        },
    },
    {
        version = "4.2.5",
        summary = "This Update brings five more dungeons to the _Dungeon View_. A quest item everyone in your group loots, like a boss's head, no longer counts as a lucky drop in _Your Diary_.",
        groups = {
            { heading = "Changes", entries = {
                { text = "_Dungeon View_ now knows five more dungeons and more default routes", sub = { { text = "Blackmaw Hold and The Shaper's Terrace maps are in beta" } } },
            } },
            { heading = "Fixes", entries = {
                { text = "_Your Diary_ no longer calls quest items the whole group loots lucky" },
            } },
        },
    },
}
