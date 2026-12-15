#!/usr/bin/env python3
"""Generate a realistic social_diary.lua fixture and a preview harness for the
companion, so it can be rendered and screenshotted without the game.

Writes:
  companion/dev/fixture.lua   -- a SavedVariables file shaped like the real one
  companion/dev/fixture.js    -- window.FIXTURE = <the file as a JS string>
  companion/dev/preview.html  -- loads every companion script + the fixture

This is a dev tool; it is not part of the shipped companion.
"""
import json
import os
import time

HERE = os.path.dirname(os.path.abspath(__file__))

# A fixed "recent" base so Today/Yesterday land, near the project's date.
NOW = int(time.mktime(time.strptime("2026-12-14 20:00:00", "%Y-%m-%d %H:%M:%S")))
DAY = 86400
HOUR = 3600


def pack(points):
    """Delta-encode [(t, v)] as the addon's Series does: 'dt,dv;...'."""
    out, pt, pv, first = [], 0, 0, True
    for t, v in points:
        if first:
            out.append("%d,%d" % (t, v)); pt, pv, first = t, v, False
        else:
            out.append("%d,%d" % (t - pt, v - pv)); pt, pv = t, v
    return ";".join(out)


def lua(value, indent=0):
    """Serialise a Python value to a Lua table literal."""
    pad = "\t" * indent
    pad2 = "\t" * (indent + 1)
    if isinstance(value, bool):
        return "true" if value else "false"
    if isinstance(value, (int, float)):
        return repr(value) if isinstance(value, float) else str(value)
    if isinstance(value, str):
        return '"' + value.replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n") + '"'
    if isinstance(value, list):
        if not value:
            return "{\n%s}" % pad
        items = ",\n".join(pad2 + lua(v, indent + 1) for v in value)
        return "{\n%s,\n%s}" % (items, pad) if False else "{\n%s\n%s}" % (items, pad)
    if isinstance(value, dict):
        if not value:
            return "{\n%s}" % pad
        parts = []
        for k, v in value.items():
            key = "[%d]" % k if isinstance(k, int) else '["%s"]' % k
            parts.append("%s%s = %s" % (pad2, key, lua(v, indent + 1)))
        return "{\n%s,\n%s}" % (",\n".join(parts), pad)
    if value is None:
        return "nil"
    raise TypeError(type(value))


# ---- GUIDs ----------------------------------------------------------------
BRAM = "Player-4701-00000001"
LYRA = "Player-4701-00000002"
THORN = "Player-4701-10000001"
KAEL = "Player-4701-10000002"
GARR = "Player-4701-10000003"
MIRA = "Player-4701-10000004"

# ---- journeys (own characters' roads) -------------------------------------
def gold_series(start_days, start_copper, end_copper, n=24):
    pts = []
    for i in range(n):
        t = NOW - start_days * DAY + int(i * (start_days * DAY) / (n - 1))
        frac = i / (n - 1)
        v = int(start_copper + (end_copper - start_copper) * (frac ** 1.3))
        pts.append((t, v))
    return pack(pts)


def skill_series(start_days, cap, n=18):
    pts = []
    for i in range(n):
        t = NOW - start_days * DAY + int(i * (start_days * DAY) / (n - 1))
        v = int(5 + (cap - 5) * (i / (n - 1)))
        pts.append((t, v))
    return pack(pts)


# ---- the road, packed (Core/Journey.lua's segment format) -----------------
_DIGITS = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_"


def _enc(v):
    n = int(max(0, min(1, v)) * 1000 + 0.5)
    return _DIGITS[n // 64] + _DIGITS[n % 64]


def pack_points(pts):
    return "".join(_enc(x) + _enc(y) for (x, y) in pts)


def _milli(v):
    return str(int(v * 1000 + 0.5)) if v is not None else ""


def _int(v):
    return str(int(v + 0.5)) if v is not None else ""


def seg_stop(frm, dur, mapID, lf, lt, x, y, r, seconds, sdx, sdy, rho, act, subZone):
    # S line (shaped stop)
    fields = ["S", _int(frm), _int(dur), _int(mapID), _int(lf), _int(lt) if lt != lf else "",
              _milli(x), _milli(y), _int(r), _int(seconds) if seconds != dur else "",
              _int(sdx * 100000), _int(sdy * 100000), _int((rho or 0) * 100), act or "", subZone or ""]
    return ";".join(fields)


def seg_road(frm, dur, mapID, lf, lt, pts, act=None):
    letter = "R" if act else "r"
    fields = [letter, _int(frm), _int(dur), _int(mapID), _int(lf), _int(lt) if lt != lf else ""]
    if act:
        fields.append(act)
    fields.append(pack_points(pts))
    return ";".join(fields)


def seg_flight(frm, dur, mapID, lf, lt, m1, x1, y1, m2, x2, y2):
    return ";".join(["f", _int(frm), _int(dur), _int(mapID), _int(lf), _int(lt) if lt != lf else "",
                     _int(m1), _milli(x1), _milli(y1), _int(m2), _milli(x2), _milli(y2)])


def seg_dungeon(frm, dur, mapID, lf, lt, instanceID, instanceType, x, y, seconds, name, act=None):
    letter = "D" if act else "d"
    fields = [letter, _int(frm), _int(dur), _int(mapID), _int(lf), _int(lt) if lt != lf else "",
              _int(instanceID), instanceType or "", _milli(x), _milli(y), _int(seconds)]
    if act:
        fields.append(act)
    fields.append(name or "")
    return ";".join(fields)


# Real 1.60.1 UiMapIDs, so the extracted maps/<id>.jpg line up under the route.
ELWYNN, WESTFALL, DEADMINES_MAP = 1429, 1436, 36
BASE = NOW - 60 * DAY
bram_segments = [
    seg_stop(BASE, 3600, ELWYNN, 1, 3, 0.42, 0.65, 40, 3200, 0.03, 0.02, 10, "c900i4d1r600", "Northshire Valley"),
    seg_road(BASE + 3700, 600, ELWYNN, 3, 4, [(0.42, 0.64), (0.45, 0.6), (0.49, 0.58), (0.52, 0.55)], "c120"),
    seg_stop(BASE + 4400, 5400, ELWYNN, 4, 8, 0.54, 0.52, 55, 5000, 0.05, 0.04, -20, "c1800i9o9d2", "Goldshire"),
    seg_road(BASE + 10000, 900, ELWYNN, 8, 9, [(0.54, 0.52), (0.5, 0.46), (0.44, 0.4), (0.38, 0.36)], "c240d1"),
    seg_stop(BASE + 11000, 4200, ELWYNN, 9, 10, 0.37, 0.34, 48, 4000, 0.04, 0.05, 5, "c1500i7o7", "Fargodeep Mine"),
    # off to Westfall by road, then a flight back later
    seg_road(BASE + 15500, 1200, WESTFALL, 10, 11, [(0.62, 0.2), (0.58, 0.28), (0.52, 0.36), (0.46, 0.45)], "c300"),
    seg_stop(BASE + 16800, 7200, WESTFALL, 11, 14, 0.44, 0.47, 60, 6800, 0.06, 0.05, 0, "c2400i10o10d3", "Sentinel Hill"),
    seg_dungeon(BASE + 24200, 3900, WESTFALL, 14, 15, DEADMINES_MAP, "party", 0.2, 0.72, 3600, "The Deadmines", "c1800d3"),
    seg_flight(BASE + 28500, 420, WESTFALL, 15, 15, WESTFALL, 0.46, 0.45, ELWYNN, 0.54, 0.52),
]
bram_marks = [
    {"t": BASE + 5000, "kind": "fight", "outcome": "lost", "mapID": ELWYNN, "x": 0.55, "y": 0.5},
    {"t": BASE + 17000, "kind": "fight", "outcome": "won", "mapID": WESTFALL, "x": 0.45, "y": 0.46},
    {"t": BASE + 18000, "kind": "fight", "outcome": "lost", "mapID": WESTFALL, "x": 0.43, "y": 0.49},
]

bram_journey = {
    "startedAt": NOW - 60 * DAY, "startLevel": 1, "startMapID": ELWYNN,
    "segments": bram_segments,
    "marks": bram_marks,
    "gold": gold_series(60, 1500, 1830000),  # ~183g
    "skills": {
        "mining": {"name": "Mining", "s": skill_series(55, 210)},
        "blacksmithing": {"name": "Blacksmithing", "s": skill_series(50, 185)},
    },
    "levels": {
        "5": {"at": BASE + 4400, "mapID": ELWYNN, "x": 0.54, "y": 0.52, "subZone": "Goldshire"},
        "10": {"at": BASE + 15000, "mapID": ELWYNN, "x": 0.38, "y": 0.36, "subZone": "Fargodeep Mine"},
        "14": {"at": BASE + 24000, "mapID": WESTFALL, "x": 0.44, "y": 0.47, "subZone": "Sentinel Hill"},
        "20": {"at": NOW - 40 * DAY}, "30": {"at": NOW - 30 * DAY}, "42": {"at": NOW - 18 * DAY},
    },
    "skillCaps": [
        {"t": NOW - 40 * DAY, "name": "Mining", "rank": 75},
        {"t": NOW - 22 * DAY, "name": "Mining", "rank": 150},
        {"t": NOW - 18 * DAY, "name": "Blacksmithing", "rank": 150},
    ],
    "crafts": {
        "made": {
            "2": {"t": NOW - 30 * DAY, "link": "|cnIQ2:|Hitem:1|h[Rough Bronze Cuirass]|h|r"},
            "3": {"t": NOW - 12 * DAY, "link": "|cnIQ3:|Hitem:2|h[Ironforge Breastplate]|h|r"},
        },
        "dungeon": [{"t": NOW - 9 * DAY, "recipe": "Plans: Heavy Mithril Breastplate"}],
    },
}
lyra_journey = {
    "startedAt": NOW - 20 * DAY, "startLevel": 1,
    "gold": gold_series(20, 500, 240000),
    "skills": {"tailoring": {"name": "Tailoring", "s": skill_series(18, 120)},
               "enchanting": {"name": "Enchanting", "s": skill_series(15, 95)}},
    "levels": {str(l): {"at": NOW - (20 - int(l / 2)) * DAY} for l in (10, 20, 24)},
    "skillCaps": [{"t": NOW - 10 * DAY, "name": "Tailoring", "rank": 75}],
    "crafts": {"made": {"2": {"t": NOW - 14 * DAY, "link": "|cnIQ2:|Hitem:3|h[Brown Linen Robe]|h|r"}}},
}

# ---- diary people, with their histories -----------------------------------
GL, item = "The Emberguard", lambda q, n: '|cnIQ%d:|Hitem:%d|h[%s]|h|r' % (q, hash(n) % 9999, n)

characters = {
    THORN: {"class": "PRIEST", "race": "Human", "level": 40, "faction": "Alliance", "guild": GL,
            "names": [{"first": "Thornwell", "surname": "Hale"}],
            "seen": {"time": NOW - 2 * HOUR, "zone": "Westfall", "subZone": "Sentinel Hill", "mapID": 1436}},
    KAEL: {"class": "MAGE", "race": "Gnome", "level": 44, "faction": "Alliance", "guild": "Arclight",
           "names": [{"first": "Kaelith", "surname": "Sparkcoil"}],
           "seen": {"time": NOW - 1 * DAY, "zone": "Stormwind City", "mapID": 84}},
    GARR: {"class": "WARRIOR", "race": "Orc", "level": 41, "faction": "Horde",
           "names": [{"first": "Garrosh", "surname": "Redfang"}],
           "seen": {"time": NOW - 3 * DAY, "zone": "Hillsbrad Foothills", "mapID": 25}},
    MIRA: {"class": "ROGUE", "race": "Human", "level": 38, "faction": "Alliance", "guild": GL,
           "names": [{"first": "Mirabel", "surname": "Quickfix"}]},
}

diary = {
    THORN: {"guid": THORN, "addedAt": NOW - 20 * DAY,
            "addedContext": {"zone": "The Deadmines", "mapID": 36},
            "tags": ["friend", "helper"], "relationship": "my steady dungeon healer",
            "note": "Carried the whole group through the Deadmines without a single complaint.\nAlways has a fresh Fortitude up.",
            "class": "PRIEST", "race": "Human", "faction": "Alliance", "guildAtAdd": GL},
    KAEL: {"guid": KAEL, "addedAt": NOW - 15 * DAY, "addedContext": {"zone": "Stormwind City", "mapID": 84},
           "tags": ["friend"], "relationship": "trade regular",
           "note": "Sells cheap Mageweave. Good for a laugh.",
           "class": "MAGE", "race": "Gnome", "faction": "Alliance", "guildAtAdd": "Arclight"},
    GARR: {"guid": GARR, "addedAt": NOW - 8 * DAY, "addedContext": {"zone": "Hillsbrad Foothills", "mapID": 25},
           "tags": ["foe"], "relationship": "ganked me twice at the crossroads",
           "class": "WARRIOR", "race": "Orc", "faction": "Horde"},
}

interactions = {
    THORN: [
        {"type": "group_join", "time": NOW - 20 * DAY - 2 * HOUR, "me": BRAM, "context": {"raid": False},
         "zone": "The Deadmines", "session": 1},
        {"type": "say", "time": NOW - 20 * DAY - 90 * 60, "me": BRAM, "excerpt": "ready when you are",
         "zone": "The Deadmines", "session": 1},
        {"type": "trade", "time": NOW - 20 * DAY - 40 * 60, "me": BRAM, "session": 1,
         "context": {"received": [{"link": item(3, "Cloak of the Scarlet Crusade"), "count": 1}], "moneyGiven": 0}},
        {"type": "whisper_in", "time": NOW - 4 * DAY, "me": BRAM, "excerpt": "thanks again for the run!"},
        {"type": "whisper_out", "time": NOW - 4 * DAY + 60, "me": BRAM, "excerpt": "any time, same tomorrow?"},
        {"type": "trade", "time": NOW - 26 * HOUR, "me": BRAM,
         "context": {"given": [{"link": item(2, "Heavy Mithril Gloves"), "count": 1}], "received": [], "moneyReceived": 5000},
         "zone": "Ironforge"},
        {"type": "say", "time": NOW - 3 * HOUR, "me": BRAM, "excerpt": "see you at the stockades", "zone": "Stormwind City"},
    ],
    KAEL: [
        {"type": "trade", "time": NOW - 15 * DAY, "me": BRAM, "zone": "Stormwind City",
         "context": {"received": [{"link": item(2, "Bolt of Mageweave"), "count": 8}], "moneyGiven": 12000}},
        {"type": "level_up", "time": NOW - 10 * DAY, "me": BRAM, "context": {"from": 41, "level": 42}},
        {"type": "level_up", "time": NOW - 10 * DAY + 300, "me": BRAM, "context": {"from": 42, "level": 43}},
        {"type": "level_up", "time": NOW - 10 * DAY + 900, "me": BRAM, "context": {"from": 43, "level": 44}},
        {"type": "say", "time": NOW - 10 * DAY + 1200, "me": BRAM, "excerpt": "ding! thanks for the ports", "zone": "Elwynn Forest", "mapID": 1429},
        {"type": "whisper_in", "time": NOW - 2 * DAY, "me": BRAM, "excerpt": "got any spare runecloth?"},
        {"type": "party", "time": NOW - 2 * DAY + 120, "me": BRAM, "excerpt": "heading to IF, brb"},
    ],
    GARR: [
        {"type": "pvp_death", "time": NOW - 8 * DAY, "me": BRAM, "hostile": True,
         "context": {"probable": False}, "zone": "Hillsbrad Foothills", "mapID": 25},
        {"type": "pvp_death", "time": NOW - 8 * DAY + 400, "me": BRAM, "hostile": True,
         "context": {"spell": "Mortal Strike"}, "zone": "Hillsbrad Foothills", "mapID": 25},
        {"type": "pvp_kill", "time": NOW - 3 * DAY, "me": BRAM, "context": {"group": False},
         "zone": "Hillsbrad Foothills", "mapID": 25},
    ],
}

sessions = {
    1: {"id": 1, "startedAt": NOW - 20 * DAY - 2 * HOUR, "endedAt": NOW - 20 * DAY - 20 * 60,
        "me": BRAM, "source": "group", "zones": ["The Deadmines", "Westfall"],
        "deaths": {THORN: 1, BRAM: 2, KAEL: 1},
        "deathLog": [
            {"time": NOW - 20 * DAY - 80 * 60, "guid": BRAM,
             "killer": {"name": "Defias Pillager", "rank": "normal", "source": "recap", "attackers": 2},
             "zone": "The Deadmines", "subZone": "The Mast Room"},
            {"time": NOW - 20 * DAY - 78 * 60, "guid": THORN,
             "killer": {"name": "Defias Pillager", "rank": "normal", "source": "recap"},
             "zone": "The Deadmines", "subZone": "The Mast Room"},
        ],
        "myLevelStart": 18, "myLevelEnd": 19,
        "participants": {
            THORN: {"seconds": 5400, "zones": ["The Deadmines", "Westfall"], "quests": [101, 102],
                    "levelStart": 18, "levelEnd": 19,
                    "rares": [{"name": "Foe Reaper 4000", "npcID": 644, "time": NOW - 20 * DAY - 50 * 60}]},
        }},
    2: {"id": 2, "startedAt": NOW - 2 * DAY - 90 * 60, "endedAt": NOW - 2 * DAY,
        "me": BRAM, "source": "group", "zones": ["Stormwind City", "Elwynn Forest"],
        "deaths": {}, "deathLog": [],
        "participants": {KAEL: {"seconds": 5400, "zones": ["Stormwind City", "Elwynn Forest"]}}},
}

instances = {
    1: {"startedAt": NOW - 20 * DAY - 110 * 60, "endedAt": NOW - 20 * DAY - 45 * 60,
        "name": "The Deadmines", "instanceID": 36, "instanceType": "party", "difficulty": "Normal",
        "bossesKilled": ["Rhahk'Zor", "Sneed", "Gilnid", "Mr. Smite"], "bossTotal": 5,
        "deaths": 3, "wipes": 1, "sessionIds": [1],
        "members": [
            {"guid": BRAM, "first": "Bram", "class": "WARRIOR"},
            {"guid": THORN, "first": "Thornwell", "class": "PRIEST"},
            {"guid": KAEL, "first": "Kaelith", "class": "MAGE"},
            {"guid": MIRA, "first": "Mirabel", "class": "ROGUE"},
        ]},
}

notes = {
    1: {"text": "Thornwell carried me through the Deadmines. I owe them a good blade.",
        "time": NOW - 20 * DAY - 60 * 60, "zone": "The Deadmines", "mapID": 36, "about": {THORN: True}},
    2: {"text": "Must repay Kaelith for all those free ports.", "time": NOW - 9 * DAY,
        "zone": "Stormwind City", "mapID": 84, "about": {KAEL: True}},
}

around = {
    MIRA: [{"start": NOW - 5 * DAY, "last": NOW - 5 * DAY + 2400, "zones": ["Stormwind City"], "count": 5}],
}

guilds = {
    GL: {"at": NOW - 6 * HOUR,
         "members": ";".join([
             "%s|Bram Stonefist|WARRIOR|42" % BRAM,
             "%s|Thornwell Hale|PRIEST|40" % THORN,
             "%s|Mirabel Quickfix|ROGUE|38" % MIRA,
             "x1|Doran Ironhand|PALADIN|45",
             "x2|Eliza Dawnmere|MAGE|39",
         ])},
}

# ---- strangers, packed (Core/Strangers.lua's format) ----------------------
STR_CLASS = {"WARRIOR": 1, "PALADIN": 2, "HUNTER": 3, "ROGUE": 4, "PRIEST": 5, "DEATHKNIGHT": 6,
             "SHAMAN": 7, "MAGE": 8, "WARLOCK": 9, "MONK": 10, "DRUID": 11, "DEMONHUNTER": 12, "EVOKER": 13}
STR_RACE = {"Human": 1, "Orc": 2, "Dwarf": 3, "NightElf": 4, "Scourge": 5, "Tauren": 6, "Gnome": 7,
            "Troll": 8, "Goblin": 9, "BloodElf": 10, "Draenei": 11}
STR_FAC = {"Alliance": "A", "Horde": "H", "Neutral": "N"}
STR_SRC = {"plate": "p", "sweep": "w", "target": "t", "focus": "f", "mouse": "m", "say": "s", "yell": "y", "emote": "e"}


def _esc(s):
    import re
    return re.sub(r'[%;,/:=!\t\n]', lambda m: '%%%02X' % ord(m.group()), s)


def pack_stranger(guid, first, last, faction, cls, race, sex, level, guild, names, rows):
    head = ",".join([str(first), str(last - first), STR_FAC[faction], str(STR_CLASS[cls]),
                     str(STR_RACE[race]), str(sex), str(level), _esc(guild) if guild else ""])
    nparts = [_esc(fn) + "," + (_esc(sn) if sn else "") for (fn, sn) in names]
    rparts = []
    for r in rows:
        rparts.append(",".join([str(r["time"] - first), "", str(r["level"]) if r.get("level") else "",
                                str(r.get("mapID") or ""), "", "", "1", STR_SRC[r["src"]],
                                "1" if r.get("hostile") else "", _esc(r.get("zone", "")), _esc(r.get("subZone", ""))]))
    return guid + "\t" + head + ";" + "/".join(nparts) + ";" + "/".join(rparts)


stranger_lines = [
    pack_stranger("Player-4701-20000001", NOW - 2 * DAY, NOW - 2 * DAY, "Alliance", "ROGUE", "Human", 2, 30, None,
                  [("Wanderlin", None)],
                  [{"time": NOW - 2 * DAY, "mapID": 84, "zone": "Stormwind City", "subZone": "Trade District", "src": "plate"}]),
    pack_stranger("Player-4701-20000002", NOW - 6 * HOUR, NOW - 6 * HOUR, "Horde", "SHAMAN", "Tauren", 3, 33, "Red Horns",
                  [("Bractosh", None)],
                  [{"time": NOW - 6 * HOUR, "mapID": 25, "zone": "Hillsbrad Foothills", "src": "target", "hostile": True}]),
    pack_stranger("Player-4701-20000003", NOW - 1 * DAY - 2 * HOUR, NOW - 1 * DAY - 2 * HOUR, "Alliance", "HUNTER", "NightElf", 3, 28, None,
                  [("Sylvara", None)],
                  [{"time": NOW - 1 * DAY - 2 * HOUR, "mapID": 12, "zone": "Elwynn Forest", "subZone": "Goldshire", "src": "say"}]),
]
stranger_page = "\n".join(stranger_lines)

DB = {
    "own": {
        BRAM: {"first": "Bram", "surname": "Stonefist", "level": 42, "class": "WARRIOR", "race": "Dwarf", "guild": GL},
        LYRA: {"first": "Lyra", "surname": "Emberfall", "level": 24, "class": "MAGE", "race": "Human", "guild": "Arclight"},
    },
    "shared": {
        "schema": 10,
        "journey": {BRAM: bram_journey, LYRA: lyra_journey},
        "characters": characters,
        "diary": diary,
        "interactions": interactions,
        "sessions": sessions,
        "instances": instances,
        "notes": notes,
        "around": around,
        "guilds": guilds,
        "strangerPages": [stranger_page],
        "strangerMe": [BRAM],
        "settings": {"cities": {"Stormwind City": True, "Ironforge": True}},
    },
}

content = "SocialDiaryDB = " + lua(DB) + "\n"

with open(os.path.join(HERE, "fixture.lua"), "w", encoding="utf-8") as f:
    f.write(content)
with open(os.path.join(HERE, "fixture.js"), "w", encoding="utf-8") as f:
    f.write("window.FIXTURE = " + json.dumps(content) + ";\n")

preview = """<!DOCTYPE html><html><head><meta charset="utf-8">
<title>companion preview</title></head><body>
<div id="err" style="position:fixed;top:0;left:0;right:0;z-index:999;background:#c00;color:#fff;
font:13px monospace;padding:6px;white-space:pre-wrap;display:none"></div>
<div class="wrap"><div class="bar"><span id="status"></span></div>
<div id="drop"></div>
<div id="book" class="hidden">
  <span class="brass tl"></span><span class="brass tr"></span>
  <span class="brass bl"></span><span class="brass br"></span>
  <div id="spread">
    <section id="page-left" class="page"><nav id="nav"></nav></section>
    <div id="gutter"></div>
    <section id="page-right" class="page"><div id="main"></div></section>
  </div>
  <nav id="ribbons"></nav>
</div></div>
<link rel="stylesheet" href="../style.css">
<script>window.onerror=function(m,s,l,c){var e=document.getElementById('err');
e.style.display='block';e.textContent+='ERROR: '+m+' @'+l+':'+c+'\\n';};</script>
<script src="../lua.js"></script><script src="../series.js"></script>
<script src="../core/settings.js"></script>
<script src="../core/base.js"></script><script src="../core/read.js"></script>
<script src="../core/strangers.js"></script><script src="../core/journey.js"></script>
<script src="../core/timeline.js"></script><script src="../core/words.js"></script>
<script src="../core/kinds.js"></script><script src="../ui/draw.js"></script>
<script src="../ui/timeline.js"></script><script src="../ui/book.js"></script>
<script src="../ui/pages.js"></script><script src="../ui/road.js"></script><script src="../ui/options.js"></script><script src="../app.js"></script><script src="fixture.js"></script>
<script>
document.addEventListener('DOMContentLoaded', function(){
  try {
    if (/maps=local/.test(location.search) && SD.Settings) {
      SD.Settings.set('mapSource','url'); SD.Settings.set('mapUrlTemplate','../maps/{mapID}.jpg'); }
    SD.load(window.FIXTURE, 'fixture'); if (location.hash) SD.UI.Book.show(location.hash.slice(1)); }
  catch(e){ var el=document.getElementById('err'); el.style.display='block'; el.textContent+='THROW: '+e.stack; }
});
</script>
</body></html>"""
with open(os.path.join(HERE, "preview.html"), "w", encoding="utf-8") as f:
    f.write(preview)

print("wrote fixture.lua (%d bytes), fixture.js, preview.html" % len(content))
