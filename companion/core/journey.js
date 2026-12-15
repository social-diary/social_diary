// The companion's core: decoding the road (the mirror of Core/Journey.lua's
// save format). Your Diary keeps each character's route through the world as
// packed segments -- stops, roads, flights and dungeons, each a line of text
// whose positions are the zone map's own 0..1 coordinates. The in-game view
// draws them over Blizzard's zone maps, which a browser cannot load; the
// companion draws the route itself, hand-drawn on parchment (ui/road.js).
//
// This file only decodes. It reads what the addon saved and never writes.

(function (global) {
  "use strict";
  const SD = global.SD;

  const KIND_OF = { s: "stop", S: "stop", r: "road", R: "road", f: "flight", d: "dungeon", D: "dungeon" };
  const FIELDS = { s: 12, S: 15, r: 7, R: 8, f: 12, d: 12, D: 13 };
  const ACT_OF = { c: "combat", i: "questsIn", o: "questsOut", d: "deaths", r: "resting" };

  function unpackAct(text) {
    if (!text) return null;
    const act = {};
    const re = /([a-zA-Z])(\d+)/g;
    let m;
    while ((m = re.exec(text))) { const k = ACT_OF[m[1]]; if (k) act[k] = Number(m[2]); }
    return act;
  }

  // A packed line to a segment table (the shape prd.md section 7 describes).
  function unpack(line) {
    if (typeof line !== "string") return null;
    const letter = line[0];
    const kind = KIND_OF[letter];
    if (!kind) return null;
    const count = FIELDS[letter];
    const f = [];
    let at = 0;
    for (let i = 0; i < count - 1; i++) {
      const stop = line.indexOf(";", at);
      if (stop < 0) { f.push(line.slice(at)); at = line.length + 1; break; }
      f.push(line.slice(at, stop)); at = stop + 1;
    }
    if (f.length === count - 1) f.push(line.slice(at));
    const N = (i) => { const v = f[i - 1]; return v !== undefined && v !== "" ? Number(v) : null; };
    const M = (i) => { const n = N(i); return n != null ? n / 1000 : null; };
    const S = (i) => { const v = f[i - 1]; return v !== undefined && v !== "" ? v : null; };

    const from = N(2) || 0;
    const seg = { kind: kind, from: from, to: from + (N(3) || 0), mapID: N(4), levelFrom: N(5) };
    seg.levelTo = N(6) != null ? N(6) : seg.levelFrom;
    if (kind === "stop") {
      seg.x = M(7); seg.y = M(8); seg.r = N(9);
      seg.seconds = N(10) != null ? N(10) : (seg.to - seg.from);
      let a = 11;
      if (letter === "S") {
        const sdx = N(11), sdy = N(12), rho = N(13);
        if (sdx != null && sdy != null) { seg.sdx = sdx / 100000; seg.sdy = sdy / 100000; seg.rho = (rho || 0) / 100; }
        a = 14;
      }
      seg.act = unpackAct(f[a - 1]);
      seg.subZone = S(a + 1);
    } else if (kind === "road") {
      if (letter === "R") { seg.act = unpackAct(f[6]); seg.pts = f[7] || ""; }
      else { seg.pts = f[6] || ""; }
    } else if (kind === "flight") {
      seg.mapID1 = N(7); seg.x1 = M(8); seg.y1 = M(9);
      seg.mapID2 = N(10); seg.x2 = M(11); seg.y2 = M(12);
    } else {
      seg.instanceID = N(7); seg.instanceType = S(8);
      seg.x = M(9); seg.y = M(10); seg.seconds = N(11) || 0;
      if (letter === "D") { seg.act = unpackAct(f[11]); seg.name = S(13); }
      else { seg.name = S(12); }
    }
    return seg;
  }

  // A road's points, flat: [x1, y1, x2, y2, ...] on its zone map.
  const DIGITS = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_";
  const VALUE = {};
  for (let i = 0; i < DIGITS.length; i++) VALUE[DIGITS.charCodeAt(i)] = i;

  function points(seg) {
    const pts = seg.pts;
    if (typeof pts !== "string") return pts || [];
    const list = [];
    for (let i = 0; i < pts.length - 1; i += 2) {
      const hi = VALUE[pts.charCodeAt(i)], lo = VALUE[pts.charCodeAt(i + 1)];
      if (hi != null && lo != null) list.push((hi * 64 + lo) / 1000);
    }
    return list;
  }

  const Journey = {};
  SD.Journey = Journey;
  Journey.unpack = unpack;
  Journey.points = points;

  // Every segment of a character's road, decoded, oldest first.
  Journey.segments = function (j) {
    if (!j || !j.segments) return [];
    return SD.values(j.segments).map((it) => (it && typeof it === "object") ? it : unpack(it)).filter(Boolean);
  };

  // A zone's fight marks placed on its map ({ t, outcome, mapID, x, y, guid, foe }).
  Journey.marks = function (j) { return (j && SD.values(j.marks)) || []; };

  // The levels reached, with where: [{ level, at, mapID, x, y, subZone }], low first.
  Journey.levels = function (j) {
    const out = [];
    if (!j || !j.levels) return out;
    for (const k of Object.keys(j.levels)) {
      const info = j.levels[k];
      if (info) out.push({ level: Number(k), at: info.at, mapID: info.mapID, x: info.x, y: info.y, subZone: info.subZone });
    }
    out.sort((a, b) => a.level - b.level);
    return out;
  };

  // mapID -> zone name, learned from any record that pairs the two
  // (interactions, notes, the diary's added-context). The road stores only a
  // numeric mapID; this is how a plate gets its name offline.
  Journey.zoneNames = function () {
    const idx = {};
    const add = (mapID, zone) => { if (mapID && zone && !idx[mapID]) idx[mapID] = zone; };
    const inter = (SD.db && SD.db.interactions) || {};
    for (const guid of Object.keys(inter)) for (const r of inter[guid]) add(r.mapID, r.zone);
    for (const note of SD.values(SD.db && SD.db.notes)) add(note.mapID, note.zone);
    for (const guid of Object.keys((SD.db && SD.db.diary) || {})) {
      const c = SD.db.diary[guid].addedContext;
      if (c) add(c.mapID, c.zone);
    }
    // character sightings carry a zone and its mapID too
    for (const guid of Object.keys((SD.db && SD.db.characters) || {})) {
      const s = SD.db.characters[guid].seen;
      if (s) add(s.mapID, s.zone);
    }
    for (const guid of Object.keys((SD.db && SD.db.journey) || {})) {
      for (const lv of Journey.levels(SD.db.journey[guid])) add(lv.mapID, null); // (levels carry subZone, not zone)
    }
    return idx;
  };

})(typeof window !== "undefined" ? window : this);
