# companion/tools — the map extractor (Python)

> **You probably don't need this.** The companion can now build the real maps
> **in the browser**, with nothing installed: open it, click **⚙ Maps & links →
> From my game folder**, and pick your WoW install. See `../extract/`. These
> Python tools remain for the "Local maps folder" option and for regenerating
> the bundled metadata.

`extract_maps.py` pulls real zone-map images out of your installed WoW
(Forever) client and writes them to `companion/maps/<UiMapID>.jpg`, so The Road
can show the actual map under the drawn route — **fully offline**. It reads your
local game files and writes images locally; nothing is uploaded.

It needs **no compiler and no special libraries** — just Pillow. CASC (the
client's storage) is read by `casc.py`, a small pure-Python reader written and
tested against a real 1.60.1 install.

## Setup

```
pip install -r requirements.txt     # just Pillow
```

## Use

```
# no client needed — list the zones OverlayData.lua covers (45, incl. custom)
python extract_maps.py --list

# check it can open your client and read/decode one tile
python extract_maps.py --wow "G:/World of Warcraft" --selftest

# one zone first (1429 = Elwynn Forest), then eyeball companion/maps/1429.jpg
python extract_maps.py --wow "G:/World of Warcraft" --one 1429

# every zone
python extract_maps.py --wow "G:/World of Warcraft"
```

`--wow` is the install **root** — the folder that holds `.build.info` and
`Data/` (e.g. `G:/World of Warcraft`), **not** the `_forever_` flavour folder.

Then open the companion, click **⚙ Maps & links → Local maps folder**, and the
real maps appear under the route on The Road. (The route is in each map's own
0..1 coordinates, so it lines up.)

## How it works

- The addon ships `UI/Map/OverlayData.lua`: for every zone, the **UiMapID → map
  tile FileDataIDs** (built from the Forever build line, so it includes the
  custom zones — Zephras Isle, Riverglades, Shen'dralas, ...).
- `casc.py` opens the client's local CASC storage and reads a file by
  FileDataID: `.build.info` → build config → the `.idx` indices → the `data.NNN`
  archives → BLTE decode, bridged by the encoding file (CKey→EKey) and the v2
  `TSFM` root (FileDataID→CKey). Pure Python, read-only, never writes game files.
- `extract_maps.py` builds each map by compositing the **base art layer** (the
  whole map, ocean and terrain, at its true pixel size) with the **exploration
  overlays** on top (the detailed, labelled, revealed areas), decodes the tiles
  (BLP, which Pillow reads natively), crops to the map's real dimensions so the
  route's 0..1 coordinates line up, and saves `maps/<UiMapID>.jpg`.

## Where the tile lists come from

Three tile sources, all metadata only; the actual art is pulled from your client
(or, for the bundled dungeon art, read from the addon's own folder):

- `UI/Map/OverlayData.lua` (shipped with the addon) — exploration-overlay tiles
  for the 45 outdoor zones (the coloured detail).
- `basemaps.json` — the base-art-layer tiles and true layer dimensions for every
  outdoor map, including cities, continents, battlegrounds and custom zones (the
  ocean and terrain, and what aligns the route). Regenerate with:
  ```
  python fetch_basemaps.py        # reads wago.tools' public DB2 exports
  ```
- `dungeonmaps.json` — **dungeon floor maps** from the vendored Dungeon Crawler
  Forever data (`Vendor/DungeonCrawlerForever/Data/Art*.lua`): standard dungeons
  (grids of CASC FileDataIDs), custom Forever dungeons (yard-positioned CASC
  tiles), and bundled fallback art (BLP files in the addon's `Art/` folder).
  Regenerate with:
  ```
  python gen_dungeonmaps.py       # parses the vendored Art*.lua, no network
  ```

Classic has no *world* map for dungeons, but that dataset ships the floor art, so
The Stockade, Deadmines, Hall of Thanes and the rest now come out as maps. Both
`.json` files are already generated for the current build.

## English maps, and streaming

Map tiles are localized — the same tile exists per language — so the reader
resolves each FileDataID to its **enUS** key (via the root's locale flags).
That both keeps labels in English and matches what the client actually
downloaded: the English world-map art is part of the base install, so in
practice every standard **and custom** zone comes out as a full map, fully
offline, with no CDN needed.

If a tile genuinely is not on disk (a streamed client that has not pulled it
yet), the zone comes out partly blank parchment, or you can fill it:

```
python extract_maps.py --wow "G:/World of Warcraft" --cdn
```

`--cdn` fetches any missing tile from Blizzard's **public CDN** — the exact same
file the game would stream — via its archive-group index (already on disk in
`Data/indices/`) and an HTTP Range request, then caches it in `tools/.cdncache`
so re-runs don't re-download. It only touches Blizzard's servers, and only for
tiles you don't already have.

