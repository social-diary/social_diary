#!/usr/bin/env python3
"""Fetch the base-layer map art tiles (UiMapArtTile) for the maps that are NOT
in UI/Map/OverlayData.lua -- the cities, continents and battlegrounds, which
draw from the base art layer rather than the exploration overlays. Writes
companion/tools/basemaps.json, which extract_maps.py then uses to produce those
maps too.

    python fetch_basemaps.py [build]      # default: 1.60.1.71346 (the Forever build)

This reads the public DB2 exports at wago.tools (the same source the addon's
Dev/map_overlays.py uses) -- metadata only, no game assets and nothing of
yours. The tile FileDataIDs it records are then pulled from your own client by
extract_maps.py. (Vanilla/Classic has no in-dungeon maps, so dungeons are not
here -- they do not exist as maps in the client.)
"""
import csv
import io
import json
import os
import sys
import urllib.request

import extract_maps

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "basemaps.json")
DEFAULT_BUILD = "1.60.1.71346"


def fetch(table, build):
    url = "https://wago.tools/db2/%s/csv?build=%s" % (table, build)
    req = urllib.request.Request(url, headers={"User-Agent": "social_diary fetch_basemaps.py"})
    with urllib.request.urlopen(req, timeout=60) as r:
        return list(csv.DictReader(io.StringIO(r.read().decode("utf-8"))))


def main(build):
    xma = fetch("UiMapXMapArt", build)
    tiles = fetch("UiMapArtTile", build)
    names = {m["ID"]: m.get("Name_lang") for m in fetch("UiMap", build)}
    art = {a["ID"]: a for a in fetch("UiMapArt", build)}
    # UiMapArtStyleID -> (layerWidth, layerHeight) of layer 0 (the whole map's
    # logical pixel size, which the route's 0..1 coordinates map onto).
    dims = {}
    for s in fetch("UiMapArtStyleLayer", build):
        if s["LayerIndex"] == "0":
            dims[s["UiMapArtStyleID"]] = (int(s["LayerWidth"]), int(s["LayerHeight"]))

    by_art = {}
    for t in tiles:
        if t["LayerIndex"] == "0":
            by_art.setdefault(t["UiMapArtID"], {})[(int(t["RowIndex"]), int(t["ColIndex"]))] = int(t["FileDataID"])

    # The base art layer is the whole map -- land and ocean, at full size -- so
    # the route (in the map's 0..1 coordinates) lines up and oceans render as
    # oceans. Produced for every map, with the exact layer dimensions to crop to.
    out = {}
    for x in xma:
        if x.get("PhaseID", "0") != "0":
            continue
        uimap = int(x["UiMapID"])
        if uimap in out:
            continue
        aid = x["UiMapArtID"]
        grid = by_art.get(aid)
        if not grid:
            continue
        rows = max(r for (r, c) in grid) + 1
        cols = max(c for (r, c) in grid) + 1
        fds = [grid.get((r, c)) for r in range(rows) for c in range(cols)]
        if None in fds:
            continue
        w, h = dims.get(art.get(aid, {}).get("UiMapArtStyleID"), (cols * 256, rows * 256))
        out[uimap] = {"name": names.get(str(uimap)), "cols": cols, "rows": rows, "tiles": fds, "w": w, "h": h}

    with open(OUT, "w", encoding="utf-8") as f:
        json.dump(out, f)
    print("wrote %s: %d maps (%s)" % (os.path.relpath(OUT), len(out),
          ", ".join(sorted((v["name"] or str(k)) for k, v in out.items()))[:200]))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else DEFAULT_BUILD)
