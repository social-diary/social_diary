# Social Diary — companion

A no-install web page that opens your **Social Diary** as the diary
itself: the leather book, its two parchment pages and its hanging ribbons,
read **outside the game**. Everything happens in your browser — nothing you
load is uploaded, sent, or stored anywhere. Open the page offline if you
like.

## Use it

**Just read the diary — open the file.** Double-click `index.html` (any
browser). Drag your `social_diary.lua` onto the page, or use **Open a file…**.
That's it; the whole diary reads from the file, no install and no server.

**Want the real zone maps too?** Double-click **`launch.cmd`** instead (Windows;
needs Python, which the Forever folks usually have). It opens the companion
through a tiny local server, which the map builder needs — browsers block the
folder picker on a bare `file://` page, so **maps don't work from a plain
double-click of `index.html`**. On Mac/Linux, run `python3 -m http.server 8000`
in this folder and open <http://localhost:8000/>.

Where the file lives:

```
World of Warcraft\<flavour>\WTF\Account\<ACCOUNT>\SavedVariables\social_diary.lua
```

`<flavour>` is your client folder (e.g. `_classic_`, `_forever_`). It is
written when you log out or `/reload`, so re-open it after that to see new data.

**Optional — point at your WoW folder** (Chrome/Edge) so you don't re-pick the
file each time. Click **Pick your WoW folder…** and choose your install (or its
`WTF` / `SavedVariables` folder); after an in-game `/reload` or logout,
**Refresh** re-reads the latest. The folder picker is most reliable when the
page is served from `localhost` rather than a bare `file://` page — if the
picker doesn't open on a double-click, run this once from this folder:

```
python -m http.server 8000
```

then open <http://localhost:8000/>. (This is only for the folder picker;
opening the file directly needs no server.)

The companion reads the **account-wide, shared diary** (`.shared` in the file).
If you keep a separate diary per character, drop that character's
`social_diary.lua` to read its own diary instead.

## What it shows

The same pages the in-game book has, turned by the ribbons at the foot of the
book:

- **Your Diary** (green) — each character's road, written the way the in-game
  diary reads it: **one page per level** (one per week once you are at the cap),
  in the diary's own voice — how the level opened, where the time went, who you
  were with, the fights and the notes you wrote — with the character's standing
  at the top, a ledger of the zones that level ran through, and the route drawn
  on its plates. Pick a character from the dropdown and a level from the rail on
  the left. The people you played with are **links** to their page, and a
  **plate opens larger** with what happened there and who was there. **Dungeon
  runs** are pulled out onto their own plates: the floor map with the **way
  through it drawn and the bosses numbered** (the ones you downed filled in), the
  party, and what **dropped**. A real zone map shows under the route once you
  build it from your client (see **Maps and links**); the dungeon floor art is
  built from your client too, and the custom Forever dungeons' art ships with the
  companion.
- **People** (red) — your diary, person by person: the list on the left, and
  on the right their portrait line, your note, the tags, and **the story so
  far** — the full timeline of days, together sessions, dungeon runs on taped
  cards, trades, deaths, levels and the notes you wrote, worded as the game
  words them.
- **Recently nearby** (purple) — who crossed your path, gathered by the day.
- **Guild Diary** (blue) — every guild's roster the diary has kept, and who in
  it you've met.
- **Progress** (amber) — the curves the book leaves out: **gold** and each
  profession's **skill** over time as charts, and the full milestone ledger.

## Maps and links

The companion is fully offline out of the box — nothing is fetched and no
request leaves the machine. The settings behind the **⚙ Maps and links** button
let you choose the map background and (optionally) Wowhead links:

- **Map background for Your Diary.** The default is **From my game folder**: the
  **real** zone and dungeon maps under the route, built from your own client —
  **no Python, no network, nothing uploaded**. Click **Choose WoW folder and build
  maps** and pick your WoW install (the folder with `.build.info` and `Data/`);
  the companion reads the client's CASC storage, decodes the map art and builds
  each map **in your browser**, remembers the folder and caches each map so it is
  built only once. (Needs Chrome or Edge, for the folder picker.) Until you
  build, plates are **hand-drawn on parchment** — still fully offline. The art
  for the **custom Forever dungeons** (Hall of Thanes, Ruins of Lordaeron, ...)
  ships with the companion, so those show without a build. Other sources, for
  special cases: *Hand-drawn* (never show a real map), *Local maps folder* (reads
  `maps/<UiMapID>.jpg`, filled by the Python extractor `tools/`), and *From a
  URL* (fetches each map from a host you give — the only option that reaches the
  network; that host sees your IP and which zone you view). The client streams
  data on demand, so zones you have explored come out as full maps and ones you
  have not visited yet come out as blank parchment until you have been there.
- **Wowhead links on item names.** Turns the item names in your trades and
  rewards into links to Wowhead, with hover tooltips, so you can see the real
  item. This loads Wowhead's tooltip script, and the items you hover are sent
  to Wowhead.

Either way, **your diary itself never leaves this computer** — these only
affect fetched *maps* and *item tooltips*, not the diary.

## How it works

No frameworks, no build step, no dependencies — plain `<script>`s in order,
the mirror of the addon's own layers:

- `lua.js` — a parser for WoW SavedVariables (pure data, no code run).
- `series.js` — unpacks the addon's delta-encoded time series (gold, skills).
- `core/` — the diary's logic ported to the browser: `base.js` (helpers, text
  formatting, the row-kind registry), `read.js` (readers over the loaded
  diary — people, sessions, interactions, visits, notes, guilds),
  `journey.js` (decoding the saved road), `recap.js` and `prose.js` (Your
  Diary's level entries and their wording, the mirror of `Core/JourneyRecap.lua`
  and `UI/Journey/Text/Prose.lua`), `timeline.js` (the timeline assembly, the
  mirror of `Core/Timeline.lua`), `words.js` (what each timeline item says) and
  `kinds.js` (every People row kind and its wording).
- `ui/` — the book itself: `draw.js` (inked glyphs, the line chart, the
  medallion), `timeline.js` (the timeline renderer), `book.js` (the ribbons
  and page routing), `pages.js` (People, Recently nearby, Guild Diary, Progress)
  and `road.js` (Your Diary — the level entries, prose and map plates).
- `extract/` — building the real zone maps from your installed client, in the
  browser: `casc.js` (a read-only CASC reader), `blp.js` (a BLP2/DXT texture
  decoder), `maps.js` (the canvas compositor), `store.js` (the built maps and
  the remembered folder) and `run.js` (the glue). See `extract/README.md`.
- `style.css` — the game's own palette (from `UI/Style/Tokens.lua` and
  `Cover.lua`): the leather cover, parchment pages, stitched gutter, brass
  corner guards and hanging ribbons.
- `fonts/` — Goodmountain (its own EULA permits web embedding) and Neuton
  Italic (OFL), the two faces the addon ships that it is free to carry. The
  book and body faces are Blizzard's (Morpheus, Friz Quadrata) and cannot
  ship, so a serif stack stands in for them.

A small API is exposed for power users and tests: `SD.load(savedVariablesText)`.

### What a browser cannot do

The companion reproduces the diary as closely as a browser allows. Your Diary
is rebuilt the same way the game builds it — one page per level, in the diary's
own voice — and the real zone maps can be drawn under the route, built from your
own client (see **Maps and links**). A couple of things still need the live game
and so read a little plainer here: battleground joins are not reworded in the
heat of a match, and the prose is English only (a browser has no locale grammar
to call on). Everything is computed per read from your data, so it follows the
same rules the addon does — the words are the game's words.

## Development

`dev/make_fixture.py` writes a synthetic `social_diary.lua` and a
`preview.html` harness, so the companion can be rendered and screenshotted
without the game. `dev/dump.html` prints the timeline text for checking the
wording. These are dev tools, not part of the shipped companion.

## Status

A standalone companion tool, kept in the addon repo for convenience; it reads
a read-only snapshot of your data and never writes the game's files. It can be
split into its own repo later.
