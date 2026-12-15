# companion/extract — building the real maps in the browser

This is the self-contained version of the map extractor: it builds the real
zone maps from your installed WoW (Forever) client **in the browser**, with no
Python, no pip, no shell — nothing uploaded. It only reads your local game
files, through the folder you pick.

Open the companion, click **⚙ Maps and links → From my game folder → Choose WoW
folder and build maps**, and pick your install root (the folder with `.build.info`
and `Data/`). The companion reads the client's CASC storage, decodes the map
art, and draws the real ground under the route on Your Diary. The folder is
remembered, so a refresh doesn't ask again, and each map is cached so it's only
built once.

## The pieces

- `casc.js` — a read-only CASC reader (port of `tools/casc.py`): `.build.info` →
  build config → `.idx` indices → `data.NNN` archives → BLTE decode, bridged by
  the encoding file (CKey→EKey) and the v2 TSFM root (FileDataID→CKey). It reads
  bytes through a *source* the caller supplies, so the same code runs off the
  File System Access directory handle (the app) and off a localhost server
  (the tests). BLTE's zlib chunks are inflated with the browser's
  `DecompressionStream`.
- `blp.js` — a BLP2 decoder (what Pillow did in Python): palettized, DXT
  (BC1/2/3) and raw BGRA → RGBA pixels.
- `maps.js` — the compositor (port of `extract_maps.py`): base art layer +
  exploration overlays, drawn on a canvas and cropped to the map's true size so
  the route's 0..1 coordinates line up. Also the yard-positioned dungeon floors.
- `store.js` — the built maps (blobs in IndexedDB + object URLs) and the
  remembered install-folder handle.
- `run.js` — ties it together: the directory-handle byte source, picking and
  remembering the folder, working out which maps the diary actually needs, and
  building them.
- `data/metadata.js` — all the bundled map metadata as one `window.SD_MAPDATA`
  `<script>` global (so it loads on a plain `file://` double-click, where
  `fetch()` of local files is blocked). It holds: `base` (the base-art tiles and
  dimensions for every outdoor and dungeon map, merged from `basemaps.json` +
  `dungeonmaps.json`), `overlays` (exploration overlays, from
  `UI/Map/OverlayData.lua`), `dungeons` (each dungeon **instance → its floor
  UiMapIDs**, from `Vendor/DungeonCrawlerForever/Data/Art*.lua` — the journey
  stores the same instanceID, so a run resolves to its floor exactly), `routes`
  (each dungeon's **way through** and its boss waypoints, from `Routes.lua`,
  drawn on the floor plate), and `shippedArt` (the ids below).
- `art/<UiMapID>.jpg` — the **custom Forever dungeons' floor maps** (Hall of
  Thanes, Ruins of Lordaeron, ...). Their art is bundled inside the addon
  (`Vendor/DungeonCrawlerForever/Art/`), not the game files, so the in-browser
  builder can't read it; these jpgs are pre-built (by `tools/`) and ship with the
  companion so those dungeons show a map with no build and no game folder. To add
  more, build their floor jpgs into `art/` and re-run the metadata generator so
  they land in `shippedArt`.

The Python tools in `../tools/` still work and write `../maps/<UiMapID>.jpg` for
the "Local maps folder" option; the in-browser path above is the one that needs
nothing installed. The standard dungeons' floor maps build in-browser from the
game files; the custom Forever ones come from `art/` above.

## Tests (`dev/`)

The CASC/BLP/compositor code is the same whether it reads from a picked folder
or over HTTP, so the tests run it against a real install through a tiny
Range-capable server (the File System Access picker needs a user gesture, which
a headless browser can't give):

```
python dev/range_server.py "G:/World of Warcraft" 8732      # serve the install (read-only, Range + CORS)
#   then open these over a localhost server (file:// blocks the fetches):
#   dev/test_casc.html  — read known FileDataIDs, confirm BLP2
#   dev/test_maps.html  — build 947 / 1429 / 310, diff against tools' golden JPGs
#   dev/test_app.html   — the full app path: build the diary's maps, show them under the route
```

Note: IndexedDB stalls under Chrome's `--virtual-time-budget`, so the headless
app test swaps `MapStore` for an in-memory one; the real app uses IndexedDB.
