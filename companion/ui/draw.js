// The companion's drawing helpers: the timeline's inked glyphs (a browser
// cannot load the client's textures, so each icon key is drawn as a small
// ink glyph in the house palette), the line chart the Progress page uses,
// and the little pieces -- class dots and a dungeon medallion.

(function (global) {
  "use strict";
  const SD = global.SD;
  const UI = SD.UI || (SD.UI = {});

  const INK = "#3d2912", RUBRIC = "#801a0d", FADED = "#705936";

  // Each glyph is drawn in a 24x24 box, stroked in ink. Keys match the
  // timeline's icon keys (Core/Rows.lua, UI/Words/Timeline.lua).
  const GLYPHS = {
    together: '<circle cx="9" cy="10" r="4"/><circle cx="15" cy="10" r="4"/><path d="M3 20c0-3 3-5 6-5M21 20c0-3-3-5-6-5"/>',
    talk: '<path d="M4 5h16v11H11l-5 4v-4H4z"/>',
    whisper: '<path d="M4 5h16v11H11l-5 4v-4H4z"/><path d="M8 9h8M8 12h5"/>',
    party: '<path d="M4 6h16v10H4z"/><circle cx="9" cy="11" r="1.5"/><circle cx="15" cy="11" r="1.5"/>',
    trade: '<path d="M4 9h12l-3-3M20 15H8l3 3"/>',
    levelup: '<path d="M12 4l6 8h-4v8h-4v-8H6z"/>',
    death: '<circle cx="12" cy="10" r="6"/><circle cx="9.5" cy="9" r="1.2" fill="#3d2912"/><circle cx="14.5" cy="9" r="1.2" fill="#3d2912"/><path d="M8 20h8M10 16v4M14 16v4"/>',
    hostile: '<path d="M5 5l9 9M19 5l-9 9M4 18l4-4M20 18l-4-4"/>',
    duel: '<path d="M5 5l9 9M19 5l-9 9M4 18l4-4M20 18l-4-4"/>',
    match: '<path d="M5 5l9 9M19 5l-9 9M4 18l4-4M20 18l-4-4"/>',
    rare: '<path d="M12 3l2.5 5.5L20 9l-4 4 1 6-5-3-5 3 1-6-4-4 5.5-.5z"/>',
    around: '<path d="M3 12s3.5-6 9-6 9 6 9 6-3.5 6-9 6-9-6-9-6z"/><circle cx="12" cy="12" r="2.5" fill="#3d2912"/>',
    note: '<path d="M6 4h9l3 3v13H6z"/><path d="M9 10h6M9 13h6M9 16h4"/>',
    added: '<path d="M7 4h10v16l-5-4-5 4z"/>',
    dungeon: '<path d="M5 20V8l7-4 7 4v12M9 20v-6h6v6"/>',
    campfire: '<path d="M12 4c2 3 4 4 4 8a4 4 0 1 1-8 0c0-2 1-3 2-4 0 2 1 2 2 2 0-3-1-4-0-6z"/><path d="M5 20h14"/>',
  };

  UI.icon = function (key, size) {
    size = size || 14;
    const g = GLYPHS[key];
    if (!g) return "";
    return '<svg class="glyph" width="' + size + '" height="' + size + '" viewBox="0 0 24 24" ' +
      'fill="none" stroke="' + INK + '" stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round">' +
      g + "</svg>";
  };

  // A small class-coloured lozenge, for party lists and rosters.
  UI.classDot = function (token, size) {
    size = size || 10;
    return '<span class="class-dot" style="width:' + size + 'px;height:' + size + 'px;background:' +
      SD.classInk(token) + '"></span>';
  };

  // A dungeon run's medallion: a brass ring round a dark field (no boss
  // portrait in the browser), with the run's initial.
  UI.medallion = function (name, size) {
    size = size || 36;
    const initial = (name || "?").trim().charAt(0).toUpperCase();
    return '<span class="medallion" style="width:' + size + 'px;height:' + size + 'px">' +
      '<span class="medallion-face">' + SD.esc(initial) + "</span></span>";
  };

  // Boss pips: filled for each boss down, hollow for the rest.
  UI.pips = function (done, total) {
    if (!total && !done) return "";
    total = total || done;
    let s = '<span class="pips">';
    for (let i = 0; i < total; i++) s += '<span class="pip' + (i < done ? " on" : "") + '"></span>';
    return s + "</span>";
  };

  // ---- Line chart (inline SVG, the mirror of the old companion's) -------
  const dateOf = (t) => {
    t = Number(t);
    if (!t) return "";
    const d = new Date(t * 1000);
    return d.toLocaleDateString(undefined, { day: "numeric", month: "short", year: "numeric" });
  };
  UI.dateOf = dateOf;

  UI.lineChart = function (points, opts) {
    opts = opts || {};
    const W = 640, H = 200, padL = 64, padR = 16, padT = 16, padB = 28;
    if (!points || points.length < 2) return '<div class="empty">Not enough points yet to draw this.</div>';
    let tMin = Infinity, tMax = -Infinity, vMin = Infinity, vMax = -Infinity;
    for (const p of points) {
      if (p.t < tMin) tMin = p.t; if (p.t > tMax) tMax = p.t;
      if (p.v < vMin) vMin = p.v; if (p.v > vMax) vMax = p.v;
    }
    if (vMin === vMax) { vMin = Math.min(0, vMin); vMax += 1; }
    vMax += (vMax - vMin) * 0.05;
    const x = (t) => padL + (W - padL - padR) * (tMax === tMin ? 0.5 : (t - tMin) / (tMax - tMin));
    const y = (v) => H - padB - (H - padT - padB) * (v - vMin) / (vMax - vMin);
    const colour = opts.colour || "#b58a3a";
    let line = "", area = "";
    points.forEach((p, i) => {
      const px = x(p.t).toFixed(1), py = y(p.v).toFixed(1);
      line += (i ? "L" : "M") + px + " " + py + " ";
      area += (i ? "L" : "M") + px + " " + py + " ";
    });
    area += "L" + x(points[points.length - 1].t).toFixed(1) + " " + (H - padB) +
      " L" + x(points[0].t).toFixed(1) + " " + (H - padB) + " Z";
    const fmt = opts.valueLabel || ((v) => String(Math.round(v)));
    const ticks = [];
    for (let k = 0; k <= 3; k++) {
      const v = vMin + (vMax - vMin) * k / 3;
      ticks.push('<line x1="' + padL + '" y1="' + y(v).toFixed(1) + '" x2="' + (W - padR) +
        '" y2="' + y(v).toFixed(1) + '" class="grid"/>' +
        '<text x="' + (padL - 8) + '" y="' + (y(v) + 4).toFixed(1) + '" class="ylab">' + SD.esc(fmt(v)) + "</text>");
    }
    const last = points[points.length - 1];
    return '<svg viewBox="0 0 ' + W + " " + H + '" class="chart" preserveAspectRatio="none">' +
      ticks.join("") +
      '<path d="' + area + '" fill="' + colour + '" opacity="0.12"/>' +
      '<path d="' + line + '" fill="none" stroke="' + colour + '" stroke-width="2"/>' +
      '<circle cx="' + x(last.t).toFixed(1) + '" cy="' + y(last.v).toFixed(1) + '" r="3" fill="' + colour + '"/>' +
      '<text x="' + padL + '" y="' + (H - 8) + '" class="xlab">' + SD.esc(dateOf(tMin)) + "</text>" +
      '<text x="' + (W - padR) + '" y="' + (H - 8) + '" class="xlab" text-anchor="end">' + SD.esc(dateOf(tMax)) + "</text>" +
      "</svg>";
  };

})(typeof window !== "undefined" ? window : this);
