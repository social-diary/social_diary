#!/usr/bin/env python3
"""Read the dungeon map tiles the addon vendors (DungeonCrawlerForever) and
write companion/tools/dungeonmaps.json, so extract_maps.py produces the dungeon
floor maps too (The Stockade, Deadmines, Hall of Thanes, ...). Classic has no
*world* map for dungeons, but this dataset ships the floor art.

Two formats are handled, both a plain grid of tiles cropped to w x h:
  - Data/Art.lua       -- grid of CASC FileDataIDs (pulled from the client)
  - Data/ArtCustom.lua -- grid of BLP files bundled in the addon's Art/ folder
(Data/ArtForever.lua is yard-positioned, not a grid -- left for later.)

    python gen_dungeonmaps.py
"""
import json
import os
import re

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.normpath(os.path.join(HERE, "..", ".."))
DCF = os.path.join(ROOT, "Vendor", "DungeonCrawlerForever", "Data")
OUT = os.path.join(HERE, "dungeonmaps.json")


def resolve(path):
    # "Interface\\AddOns\\social_diary\\Vendor\\...\\3065_1_1_1" -> a repo-
    # relative BLP path the extractor reads from disk.
    p = path.replace("\\\\", "\\").replace("\\", "/")
    p = re.sub(r"^Interface/AddOns/social_diary/", "", p, flags=re.I)
    return p if p.lower().endswith(".blp") else p + ".blp"


def _floors(path):
    if not os.path.exists(path):
        return
    with open(path, encoding="utf-8") as f:
        for line in f:
            m = re.search(r"uiMapID\s*=\s*(\d+)", line)
            wm = re.search(r"[,{\s]w\s*=\s*([\d.]+)", line)
            hm = re.search(r"[,{\s]h\s*=\s*([\d.]+)", line)
            ti = line.find("tiles")
            if not (m and wm and hm) or ti < 0:
                continue
            name = re.search(r'name\s*=\s*"([^"]+)"', line)
            yield (int(m.group(1)), float(wm.group(1)), float(hm.group(1)),
                   name.group(1) if name else None, re.findall(r"\{([^{}]+)\}", line[ti:]),
                   "yards = true" in line)


# Art.lua / ArtCustom.lua: a plain grid of CASC FileDataIDs or bundled BLP paths.
def parse_grid(path):
    out = {}
    for uimap, w, h, name, rows, _ in _floors(path):
        grid, ok = [], True
        for row in rows:
            if '"' in row:
                grid.append([resolve(p) for p in re.findall(r'"([^"]+)"', row)])
            else:
                parts = [x.strip() for x in row.split(",") if x.strip()]
                if not all(x.isdigit() for x in parts):
                    ok = False
                    break
                grid.append([int(x) for x in parts])
        if not ok or not grid or any(len(r) != len(grid[0]) for r in grid):
            continue
        out[uimap] = {"name": name, "cols": len(grid[0]), "rows": len(grid),
                      "tiles": [t for r in grid for t in r], "w": int(w), "h": int(h)}
    return out


# ArtForever.lua: tiles placed by yard offset -- { FileDataID, x, y [, size | w, h] }.
def parse_yards(path):
    out = {}
    for uimap, w, h, name, rows, is_yards in _floors(path):
        if not is_yards:
            continue
        tiles, ok = [], True
        for row in rows:
            parts = [p.strip() for p in row.split(",") if p.strip()]
            if len(parts) < 3 or not parts[0].isdigit():
                ok = False
                break
            fd, x, y = int(parts[0]), float(parts[1]), float(parts[2])
            extra = [float(p) for p in parts[3:]]
            tw, th = (extra + [128.0, 128.0])[:2] if len(extra) >= 2 else [extra[0]] * 2 if extra else [128.0, 128.0]
            tiles.append([fd, x, y, tw, th])
        if ok and tiles:
            out[uimap] = {"name": name, "yards": True, "w": w, "h": h, "tiles": tiles}
    return out


def main():
    maps = {}
    for fname, fn in (("Art.lua", parse_grid), ("ArtCustom.lua", parse_grid), ("ArtForever.lua", parse_yards)):
        got = fn(os.path.join(DCF, fname))
        maps.update(got)
        print("%s: %d floors" % (fname, len(got)))
    with open(OUT, "w", encoding="utf-8") as f:
        json.dump(maps, f)
    print("wrote %s: %d dungeon floor maps" % (os.path.relpath(OUT), len(maps)))


if __name__ == "__main__":
    main()
