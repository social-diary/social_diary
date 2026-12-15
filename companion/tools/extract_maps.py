#!/usr/bin/env python3
"""Extract real zone-map images from an installed WoW (Forever) client, so The
Road's plates can show the actual map under the drawn route -- fully offline.

It needs no DB2 parsing: the addon already ships UiMapID -> map-tile FileDataIDs
in `UI/Map/OverlayData.lua` (generated from build 1.60.1, the Forever base), so
this script just pulls those tiles from the client's CASC storage, decodes them
(BLP, which Pillow reads natively), composites each zone, and writes
`companion/maps/<UiMapID>.jpg`. Then open the companion, choose **Local maps
folder** under "Maps & links", and the real maps appear.

    pip install Pillow          # the only dependency; CASC reading is casc.py

    python extract_maps.py --wow "G:/World of Warcraft" --one 1429  # just Elwynn
    python extract_maps.py --wow "G:/World of Warcraft"             # every zone
    python extract_maps.py --list                                  # list zones
    python extract_maps.py --wow <path> --selftest                 # check it opens

`--wow` is the install ROOT (the folder with .build.info and Data/), not the
`_forever_` flavour folder. CASC is read by casc.py, a pure-Python reader (no
compiler, no pyCASCLib) -- see casc.py.

`OverlayData.lua` is built from the Forever line, so it already includes the
custom zones (Zephras Isle, Riverglades, Shen'dralas, ...). The client streams
data on demand, so a zone you have not explored may have few or no tiles on
disk yet; that zone comes out mostly blank parchment (its unexplored look) or
is skipped, and fills in once you have been there. Nothing is uploaded.
"""
import argparse
import io
import math
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.normpath(os.path.join(HERE, "..", ".."))   # repo root, for bundled dungeon BLPs
OVERLAY_LUA = os.path.normpath(os.path.join(HERE, "..", "..", "UI", "Map", "OverlayData.lua"))
DEFAULT_OUT = os.path.normpath(os.path.join(HERE, "..", "maps"))
TILE = 256
PAPER = (219, 196, 148, 255)  # Style.PAPER, so unexplored edges read as parchment


def parse_overlay_data(path):
    """UI/Map/OverlayData.lua -> { uiMapID: {name, overlays:[(w,h,ox,oy,[fid,...])]} }."""
    zones, cur = {}, None
    zone_re = re.compile(r'^\s*\[(\d+)\]\s*=\s*\{\s*(?:--\s*(.*))?$')
    ov_re = re.compile(r'^\s*\{\s*(\d+),\s*(\d+),\s*(\d+),\s*(\d+),\s*\{([\d,\s]+)\}\s*\}')
    with open(path, encoding="utf-8") as f:
        for line in f:
            m = zone_re.match(line)
            if m:
                cur = int(m.group(1))
                zones[cur] = {"name": (m.group(2) or "").strip(), "overlays": []}
                continue
            m = ov_re.match(line)
            if m and cur is not None:
                w, h, ox, oy = (int(m.group(i)) for i in range(1, 5))
                fids = [int(x) for x in m.group(5).replace(" ", "").split(",") if x]
                zones[cur]["overlays"].append((w, h, ox, oy, fids))
    return zones


# ---- CASC -----------------------------------------------------------------
# A pure-Python reader (casc.py) is the default: no compiler, no dependencies.
# pyCASCLib is used instead when installed (faster), via the same interface.
class Casc:
    def __init__(self, path, product="wowf", cdn=False):
        self._h = self._pure = None
        if not cdn:  # pyCASCLib (if present) reads local only; --cdn needs casc.py
            try:
                from CASC import CASCHandler, FileOpenFlags, LocaleFlags
                self._flag = FileOpenFlags.CASC_OPEN_BY_FILEID
                self._h = CASCHandler(path, LocaleFlags.CASC_LOCALE_ENUS, False)
            except ImportError:
                pass
        if self._h is None:
            import casc
            self._pure = casc.Casc(path, product=product, cdn=cdn)

    def read(self, fid):
        try:
            if self._pure is not None:
                return self._pure.read_fdid(fid)
            with self._h.read_file(fid, self._flag) as f:
                return bytes(f.data)
        except Exception:
            return None

    def downloads(self):
        return self._pure.cdn_hits if self._pure is not None else 0

    def close(self):
        try:
            (self._pure or self._h).close()
        except Exception:
            pass


def blp_to_image(data):
    from PIL import Image
    return Image.open(io.BytesIO(data)).convert("RGBA")


def build_overlay(casc, w, h, fids, misses):
    """A single explored-area overlay: its 256px tiles row by row, cropped to w,h."""
    from PIL import Image
    cols = max(1, math.ceil(w / TILE))
    rows = max(1, math.ceil(h / TILE))
    canvas = Image.new("RGBA", (cols * TILE, rows * TILE), (0, 0, 0, 0))
    for i, fid in enumerate(fids):
        data = casc.read(fid)
        if not data:
            misses.append(fid)
            continue
        try:
            tile = blp_to_image(data)
        except Exception:
            misses.append(fid)
            continue
        canvas.paste(tile, ((i % cols) * TILE, (i // cols) * TILE))
    return canvas.crop((0, 0, w, h))


def build_zone(casc, zone):
    from PIL import Image
    overlays = zone["overlays"]
    if not overlays:
        return None, []
    width = max(ox + w for (w, h, ox, oy, _) in overlays)
    height = max(oy + h for (w, h, ox, oy, _) in overlays)
    base = Image.new("RGBA", (width, height), PAPER)
    misses = []
    for (w, h, ox, oy, fids) in overlays:
        ov = build_overlay(casc, w, h, fids, misses)
        base.alpha_composite(ov, (ox, oy))
    return base.convert("RGB"), misses


# A full map: the base art layer (the whole map -- ocean and terrain) with the
# detailed exploration overlays composited on top, cropped to the map's true
# pixel size so the route's 0..1 coordinates line up.
def build_full(casc, info, overlays):
    from PIL import Image
    cols, rows = info["cols"], info["rows"]
    canvas = Image.new("RGBA", (cols * TILE, rows * TILE), PAPER)
    misses = []
    for i, tile in enumerate(info["tiles"]):
        if isinstance(tile, int):          # a CASC FileDataID
            data = casc.read(tile)
        else:                              # a BLP file bundled in the addon
            p = os.path.join(ROOT, tile)
            data = open(p, "rb").read() if os.path.exists(p) else None
        if not data:
            misses.append(tile)
            continue
        try:
            canvas.alpha_composite(blp_to_image(data), ((i % cols) * TILE, (i // cols) * TILE))
        except Exception:
            misses.append(tile)
    for (w, h, ox, oy, fids) in (overlays or []):
        canvas.alpha_composite(build_overlay(casc, w, h, fids, misses), (ox, oy))
    lw, lh = info.get("w"), info.get("h")
    if lw and lh:
        canvas = canvas.crop((0, 0, lw, lh))
    return canvas.convert("RGB"), misses


# A yard-positioned floor (ArtForever): tiles placed by yard offset, each sized
# in yards. The art is ~2 px per yard (a 128-yd tile is a 256-px texture).
YARD_SCALE = 2


def build_yards(casc, info):
    from PIL import Image
    W, H = round(info["w"] * YARD_SCALE), round(info["h"] * YARD_SCALE)
    canvas = Image.new("RGBA", (max(1, W), max(1, H)), PAPER)
    misses = []
    for fd, x, y, tw, th in info["tiles"]:
        data = casc.read(int(fd))
        if not data:
            misses.append(fd)
            continue
        try:
            img = blp_to_image(data).resize((max(1, round(tw * YARD_SCALE)), max(1, round(th * YARD_SCALE))))
            canvas.alpha_composite(img, (round(x * YARD_SCALE), round(y * YARD_SCALE)))
        except Exception:
            misses.append(fd)
    return canvas.convert("RGB"), misses


def _ascii(s):
    return (s or "").encode("ascii", "replace").decode()


def _save(img, misses, total, mid, name, out):
    if misses and len(misses) == total:
        print("  [%d] %s -- not downloaded yet (%d tiles not in local storage); skipped" % (mid, _ascii(name), len(misses)))
        return False
    path = os.path.join(out, "%d.jpg" % mid)
    img.save(path, "JPEG", quality=88)
    print("  [%d] %s -> %s%s" % (mid, _ascii(name), os.path.relpath(path),
                                 ("  (%d tiles not downloaded)" % len(misses)) if misses else ""))
    return True


def extract(zones, basemaps, casc, out, only=None):
    os.makedirs(out, exist_ok=True)
    basemaps = basemaps or {}
    done = failed = 0
    for mid in sorted(set(basemaps) | set(zones)):
        if only and mid != only:
            continue
        if mid in basemaps:   # base/dungeon art (+ overlays for outdoor zones)
            info = basemaps[mid]
            if info.get("yards"):
                img, misses = build_yards(casc, info)
                total, name = len(info["tiles"]), info.get("name")
            else:
                overlays = zones.get(mid, {}).get("overlays")
                img, misses = build_full(casc, info, overlays)
                total = len(info["tiles"]) + sum(len(o[4]) for o in (overlays or []))
                name = info.get("name") or (zones.get(mid, {}).get("name"))
        else:                 # no base art (no basemaps.json): overlays alone
            zone = zones[mid]
            img, misses = build_zone(casc, zone)
            if img is None:
                continue
            total, name = sum(len(o[4]) for o in zone["overlays"]), zone["name"]
        if _save(img, misses, total, mid, name, out):
            done += 1
        else:
            failed += 1
    return done, failed


def load_basemaps():
    import json
    out = {}
    for fname in ("basemaps.json", "dungeonmaps.json"):
        path = os.path.join(HERE, fname)
        if os.path.exists(path):
            with open(path, encoding="utf-8") as f:
                out.update({int(k): v for k, v in json.load(f).items()})
    return out


def main():
    ap = argparse.ArgumentParser(description="Extract WoW zone maps for the Social Diary companion.")
    ap.add_argument("--wow", help="path to the WoW (Forever) install folder")
    ap.add_argument("--out", default=DEFAULT_OUT, help="output folder (default: companion/maps)")
    ap.add_argument("--one", type=int, help="only this UiMapID")
    ap.add_argument("--cdn", action="store_true",
                    help="fill tiles you haven't downloaded by fetching them from Blizzard's CDN")
    ap.add_argument("--list", action="store_true", help="list the zones in OverlayData.lua and exit")
    ap.add_argument("--selftest", action="store_true", help="open the CASC and read one zone's first tile")
    args = ap.parse_args()

    if not os.path.exists(OVERLAY_LUA):
        sys.exit("Cannot find %s" % OVERLAY_LUA)
    zones = parse_overlay_data(OVERLAY_LUA)
    print("OverlayData.lua: %d zones, %d overlays, %d tiles"
          % (len(zones), sum(len(z["overlays"]) for z in zones.values()),
             sum(len(o[4]) for z in zones.values() for o in z["overlays"])))

    if args.list:
        for mid, z in sorted(zones.items()):
            print("  [%d] %s (%d overlays)" % (mid, z["name"], len(z["overlays"])))
        return

    if not args.wow:
        sys.exit("Give --wow <install path> to extract (or --list to just see the zones).")

    try:
        casc = Casc(args.wow, cdn=args.cdn)
    except Exception as e:
        sys.exit("Could not open the CASC storage at %s:\n  %s\n"
                 "Point --wow at the install root (the folder with .build.info and Data/)." % (args.wow, e))
    if args.cdn:
        print("CDN fallback on: tiles not downloaded locally will be fetched from Blizzard's CDN.")

    try:
        if args.selftest:
            mid, z = next(iter(sorted(zones.items())))
            fid = z["overlays"][0][4][0]
            data = casc.read(fid)
            print("selftest: zone [%d] %s, FileDataID %d -> %s"
                  % (mid, z["name"], fid, ("%d bytes OK" % len(data)) if data else "NOT FOUND"))
            if data:
                try:
                    img = blp_to_image(data)
                    print("  decoded BLP: %dx%d" % img.size)
                except Exception as e:
                    print("  BLP decode failed:", e)
            return
        done, failed = extract(zones, load_basemaps(), casc, args.out, only=args.one)
        print("Done: %d map(s) written to %s%s%s"
              % (done, args.out, (", %d skipped" % failed) if failed else "",
                 (", %d tiles fetched from CDN" % casc.downloads()) if casc.downloads() else ""))
    finally:
        casc.close()


if __name__ == "__main__":
    main()
