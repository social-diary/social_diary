// The companion's "Your Diary" page -- the in-game character diary, as faithful
// as a browser allows: ONE ENTRY PER LEVEL (one per week past the cap), each in
// the diary's own voice (core/prose.js over core/recap.js), with the zones that
// level ran through, the route drawn on its plates, and dungeon runs pulled out
// onto their own keepsake cards -- never a per-zone chapter.
//
// The route is saved in each zone map's own 0..1 coordinates (core/journey.js),
// so the companion traces it on parchment: roads as ink lines, stops as soft
// rings, deaths as crosses, flights as dashed stubs, levels as pins. A real
// zone map shows through underneath when one is available (maps/<mapID>.jpg, or
// an opt-in online source), since the coordinates line up either way.
//
// This is a separate page on its own ribbon, so it can be removed cleanly if it
// is not wanted.

(function (global) {
  "use strict";
  const SD = global.SD;
  const UI = SD.UI;
  const { Fmt, Format } = SD;
  const Book = UI.Book;
  const Journey = SD.Journey;
  const Recap = SD.Recap;
  const Prose = SD.Prose;

  function el(tag, cls, html) { const e = document.createElement(tag); if (cls) e.className = cls; if (html != null) e.innerHTML = html; return e; }

  // A plate is drawn in this viewBox; zones are wider than tall, so a 3:2 box
  // keeps the route roughly shaped without the real map's aspect.
  const VW = 1000, VH = 667;
  function X(x) { return (x * VW).toFixed(1); }
  function Y(y) { return (y * VH).toFixed(1); }

  function roadPath(seg) {
    const p = Journey.points(seg);
    if (p.length < 4) return "";
    let d = "M" + X(p[0]) + " " + Y(p[1]);
    for (let i = 2; i < p.length - 1; i += 2) d += " L" + X(p[i]) + " " + Y(p[i + 1]);
    return d;
  }

  // ---- one zone plate as SVG (route over an optional real map) -----------
  function plateSVG(c, labels) {
    labels = labels !== false;
    const parts = [];
    const bg = SD.Settings && SD.Settings.mapImage(c.mapID);
    if (bg) {
      parts.push('<image x="0" y="0" width="' + VW + '" height="' + VH + '" href="' + SD.esc(bg) + '" ' +
        'preserveAspectRatio="xMidYMid meet" onerror="this.remove()" opacity="0.95"/>');
    }

    let roads = "";
    for (const seg of c.roads) { const d = roadPath(seg); if (d) roads += '<path d="' + d + '"/>'; }
    if (roads) parts.push('<g class="rd-roads-casing">' + roads + "</g><g class=\"rd-roads\">" + roads + "</g>");

    let stops = "";
    for (const seg of c.stops) {
      if (seg.x == null) continue;
      const rx = seg.sdx != null ? Math.max(10, Math.min(140, seg.sdx * VW * 2.2)) : 24;
      const ry = seg.sdy != null ? Math.max(8, Math.min(100, seg.sdy * VH * 2.2)) : 17;
      stops += '<ellipse cx="' + X(seg.x) + '" cy="' + Y(seg.y) + '" rx="' + rx.toFixed(1) + '" ry="' + ry.toFixed(1) + '" class="rd-stop"/>';
      stops += '<circle cx="' + X(seg.x) + '" cy="' + Y(seg.y) + '" r="2.6" class="rd-dot"/>';
    }
    if (stops) parts.push('<g>' + stops + "</g>");

    let flights = "";
    for (const fl of c.flights) {
      if (fl.x == null) continue;
      flights += '<circle cx="' + X(fl.x) + '" cy="' + Y(fl.y) + '" r="4" class="rd-flight"/>' +
        '<path d="M' + X(fl.x) + ' ' + Y(fl.y) + ' l' + (fl.out ? 36 : -36) + ' -24" class="rd-flightline"/>';
    }
    if (flights) parts.push('<g>' + flights + "</g>");

    let fights = "";
    for (const m of (c.marks || [])) {
      if (m.x == null) continue;
      const px = Number(X(m.x)), py = Number(Y(m.y));
      const kind = m.outcome === "lost" ? "rd-death" : "rd-kill";
      fights += '<g class="' + kind + '" transform="translate(' + px + ',' + py + ')"><path d="M-5 -5 L5 5 M5 -5 L-5 5"/></g>';
    }
    if (fights) parts.push('<g>' + fights + "</g>");

    let pins = "";
    for (const lv of (c.levels || [])) {
      if (lv.x == null) continue;
      const px = Number(X(lv.x)), py = Number(Y(lv.y));
      pins += '<g class="rd-pin" transform="translate(' + px + ',' + py + ')"><circle r="9"/>' +
        '<text y="3.5" text-anchor="middle" class="rd-pinnum">' + lv.level + "</text></g>";
    }
    if (pins) parts.push('<g>' + pins + "</g>");

    // a dungeon's route (the way through) and its bosses, numbered
    if (c.route && c.route.length > 1) {
      let d = "M" + X(c.route[0][0]) + " " + Y(c.route[0][1]);
      for (let i = 1; i < c.route.length; i++) d += " L" + X(c.route[i][0]) + " " + Y(c.route[i][1]);
      parts.push('<g class="rd-route-casing"><path d="' + d + '"/></g><g class="rd-route"><path d="' + d + '"/></g>');
    }
    if (c.bosses && c.bosses.length) {
      let bs = "";
      for (const b of c.bosses) {
        const px = Number(X(b.x)), py = Number(Y(b.y));
        bs += '<g class="rd-boss' + (b.killed ? " killed" : "") + '" transform="translate(' + px + ',' + py + ')">' +
          '<circle r="11"/><text y="4" text-anchor="middle" class="rd-bossnum">' + b.n + "</text></g>";
      }
      parts.push('<g>' + bs + "</g>");
    }

    return '<svg viewBox="0 0 ' + VW + ' ' + VH + '" class="road-plate" preserveAspectRatio="xMidYMid meet">' + parts.join("") + "</svg>";
  }

  // ---- the plates one entry earns (one per zone it ran through) ----------
  function platesFor(e) {
    const j = e.journey;
    const names = Journey.zoneNames();
    const byMap = {}, order = [];
    function plate(mapID) {
      if (!mapID) return null;
      let c = byMap[mapID];
      if (!c) { c = { mapID: mapID, name: names[mapID] || null, roads: [], stops: [], flights: [], marks: [], levels: [], seconds: 0, t: Infinity }; byMap[mapID] = c; order.push(c); }
      return c;
    }
    const at = (c, t) => { if (c && t != null && t < c.t) c.t = t; };
    for (const seg of Journey.segments(j)) {
      if (!(seg.from < e.to && seg.to >= e.from)) continue;
      if (seg.kind === "road") { const c = plate(seg.mapID); if (c) { c.roads.push(seg); at(c, seg.from); } }
      else if (seg.kind === "stop") { const c = plate(seg.mapID); if (c) { c.stops.push(seg); c.seconds += seg.seconds || 0; at(c, seg.from); } }
      else if (seg.kind === "flight") {
        const a = plate(seg.mapID1), b = plate(seg.mapID2);
        if (a) { a.flights.push({ x: seg.x1, y: seg.y1, out: true }); at(a, seg.from); }
        if (b) { b.flights.push({ x: seg.x2, y: seg.y2, out: false }); at(b, seg.to); }
      }
    }
    for (const m of Journey.marks(j)) if (m.t >= e.from && m.t < e.to && m.mapID && m.x != null) { const c = plate(m.mapID); if (c) c.marks.push(m); }
    for (const lv of Journey.levels(j)) if (lv.at >= e.from && lv.at < e.to && lv.mapID && lv.x != null) { const c = plate(lv.mapID); if (c) c.levels.push(lv); }
    for (const c of order) { if (!c.name) c.name = "Map " + c.mapID; if (c.t === Infinity) c.t = e.from; }
    order.sort((a, b) => b.seconds - a.seconds);
    return order;
  }

  // ---- a dungeon run: its floor map, the way in, and the bosses ----------
  function dungeonBosses(d) {
    const visit = d.visit;
    if (visit && visit.bossesKilled) {
      const names = SD.values(visit.bossesKilled).map((b) => (b && (b.name || b)) || null).filter(Boolean);
      if (names.length) return Fmt("Defeated %s", Format.List(names, { max: 4, shown: 3 }));
    }
    return null;
  }

  function dungeonCard(d, e) {
    const instanceID = d.seg && d.seg.instanceID;
    const floor = dungeonFloor(instanceID, d.name);
    const bosses = dungeonBosses(d);
    const heading = Fmt("The way into %s", d.name || "a dungeon");
    const dur = d.seconds >= 60 ? Format.Duration(d.seconds) : null;

    // a plate when there's a floor map to show OR a route to draw on it
    const plate = dungeonPlate(floor, instanceID, d.visit);
    plate.name = d.name;
    const hasContent = (plate.route && plate.route.length) || (floor && SD.Settings && SD.Settings.mapImage(floor));
    if (hasContent) {
      const card = el("div", "road-plate-card");
      card.innerHTML =
        '<div class="rd-plate-head">' + SD.esc(heading) + (dur ? '<span class="rd-plate-tail">' + SD.esc(dur) + "</span>" : "") + "</div>" +
        '<div class="road-frame rd-plate-click">' + plateSVG(plate) + '<div class="road-frame-name">' + SD.esc(d.name || "") + "</div></div>" +
        (bosses ? '<div class="rd-dungeon-bosses">' + SD.esc(bosses) + "</div>" : "");
      card.querySelector(".rd-plate-click").addEventListener("click", () => openDungeon(d, floor, e));
      return card;
    }

    // otherwise the little door card (no floor map built yet) -- still opens
    const card = el("button", "road-dungeon rd-dungeon-open" + (Recap.runWorthy(d.visit) ? " worthy" : ""));
    card.innerHTML =
      '<div class="rd-door-badge"><svg viewBox="-12 -14 24 28"><path d="M-7 10 V-5 a7 7 0 0 1 14 0 V10 Z"/><line x1="0" y1="-2" x2="0" y2="8"/></svg></div>' +
      '<div class="rd-dungeon-body"><div class="rd-dungeon-name display">' + SD.esc(d.name || "a dungeon") + "</div>" +
        (dur ? '<div class="road-sub">' + SD.esc(dur) + "</div>" : "") +
        (bosses ? '<div class="rd-dungeon-bosses">' + SD.esc(bosses) + "</div>" : "") + "</div>";
    card.addEventListener("click", () => openDungeon(d, floor, e));
    return card;
  }

  // ---- people as links, dungeon maps, and the memory pop-up --------------
  // open a person on the People page -- a diary entry, or a glimpse of anyone
  // you've met (grouped with, interacted with, or seen)
  function toPerson(guid) {
    if (!guid || !SD.hasProfile || !SD.hasProfile(guid)) return false;
    Book.sel.people = guid;
    Book.show("people");
    return true;
  }

  // the diary people named in an entry, longest name first (for linkifying)
  function peoplePairs(e) {
    const seen = {}, pairs = [];
    const add = (guid) => {
      if (!guid || !SD.hasProfile || !SD.hasProfile(guid) || seen[guid]) return;
      const name = SD.Characters.FullName(guid);
      if (name) { seen[guid] = true; pairs.push({ name: name, guid: guid }); }
    };
    for (const p of e.people) add(p.guid);
    for (const m of e.fights) add(m.guid);
    for (const h of (e.hindsight || [])) add(h.guid);
    return pairs;
  }

  function reEscape(s) { return s.replace(/[.*+?^${}()|[\]\\]/g, "\\$&"); }
  // Turn a plain prose line into HTML with each known person's name a link.
  function linkifyNames(text, pairs) {
    const html = SD.esc(text);
    if (!pairs.length) return html;
    const map = {}, names = [];
    for (const p of pairs) { const en = SD.esc(p.name); map[en] = p.guid; names.push(en); }
    names.sort((a, b) => b.length - a.length);
    const re = new RegExp("(" + names.map(reEscape).join("|") + ")", "g");
    return html.replace(re, (m) => '<button class="rd-link" data-guid="' + SD.esc(map[m]) + '">' + m + "</button>");
  }

  // Click handling for the person links inside a container.
  function wireLinks(container) {
    container.addEventListener("click", (ev) => {
      const b = ev.target.closest && ev.target.closest(".rd-link");
      if (b && b.dataset.guid) { ev.preventDefault(); ev.stopPropagation(); toPerson(b.dataset.guid); }
    });
  }

  // A dungeon's floor-map UiMapID, by name, from the bundled map metadata. The
  // saved dungeon name ("Deadmines") and the floor name ("The Deadmines") differ
  // in the article, so match on the name with a leading "the" stripped, then by
  // one containing the other.
  let _dungeonByName = null;
  function normDungeon(s) { return (s || "").toLowerCase().replace(/^the\s+/, "").trim(); }
  function dungeonMapID(name) {
    if (!name) return null;
    if (!_dungeonByName) {
      _dungeonByName = {};
      const base = (global.SD_MAPDATA && global.SD_MAPDATA.base) || {};
      for (const id of Object.keys(base)) {
        const n = base[id] && base[id].name;
        if (n) { const k = normDungeon(n); if (!(k in _dungeonByName)) _dungeonByName[k] = Number(id); }
      }
    }
    const key = normDungeon(name);
    if (!key) return null;
    if (_dungeonByName[key]) return _dungeonByName[key];
    for (const k in _dungeonByName) { if (k.indexOf(key) >= 0 || key.indexOf(k) >= 0) return _dungeonByName[k]; }
    return null;
  }

  // The floor map for a dungeon run: by its instanceID (exact, from the
  // DungeonCrawlerForever instance->floors map), picking the first floor the
  // browser can build from the game files; else by name. Used both to show the
  // floor and to know which floor to build.
  function dungeonFloor(instanceID, name) {
    const data = global.SD_MAPDATA;
    const base = (data && data.base) || {};
    const buildable = (id) => { const b = base[String(id)]; return !!(b && b.tiles && b.tiles.length && typeof b.tiles[0] === "number"); };
    const dungeons = data && data.dungeons;
    if (dungeons && instanceID != null) {
      const inst = dungeons[String(instanceID)];
      if (inst && inst.floors && inst.floors.length) {
        for (const f of inst.floors) if (buildable(f)) return f;
        return inst.floors[0];        // a bundled-art-only dungeon: id known, but won't build in-browser
      }
    }
    return dungeonMapID(name);
  }
  SD.dungeonMapID = dungeonMapID;
  SD.dungeonFloor = dungeonFloor;     // the map builder uses this to build floors too

  // A dungeon plate for a floor: the floor map, the route through it, and the
  // bosses (numbered in route order, the ones you downed marked). The route and
  // bosses come from the bundled DungeonCrawlerForever data.
  function dungeonPlate(floor, instanceID, visit) {
    const c = { mapID: floor, roads: [], stops: [], flights: [], marks: [], levels: [], route: [], bosses: [] };
    const routes = global.SD_MAPDATA && global.SD_MAPDATA.routes;
    const pts = routes && instanceID != null && routes[String(instanceID)];
    if (!pts) return c;
    const killed = {};
    if (visit && visit.bossesKilled) for (const b of SD.values(visit.bossesKilled)) { const n = b && (b.name || b); if (n) killed[String(n).toLowerCase()] = true; }
    let bossN = 0;
    for (const p of pts) {
      const f = p[0], boss = p[3];
      if (boss) bossN++;
      if (f !== floor) continue;
      c.route.push([p[1], p[2]]);
      if (boss) c.bosses.push({ x: p[1], y: p[2], n: bossN, name: boss, killed: !!killed[String(boss).toLowerCase()] });
    }
    return c;
  }

  const SKULL = '<div class="rd-silhouette"><svg viewBox="0 0 24 24"><path d="M12 2a7 7 0 0 0-7 7c0 2.4 1.2 4.3 3 5.5V17a1 1 0 0 0 1 1h.5v2.5h1V18h1.5v2.5h1V18H15a1 1 0 0 0 1-1v-2.5c1.8-1.2 3-3.1 3-5.5a7 7 0 0 0-7-7Zm-2.5 7.5a1.5 1.5 0 1 1 0 3 1.5 1.5 0 0 1 0-3Zm5 0a1.5 1.5 0 1 1 0 3 1.5 1.5 0 0 1 0-3Z"/></svg></div>';
  function deathCard(kill) {
    const card = el("div", "rd-keepsake rd-death-card");
    card.innerHTML = SKULL + '<div class="rd-keepsake-cap">' + SD.esc(Prose.capital(Prose.killedYou(kill))) + "</div>";
    return card;
  }
  // solo deaths carry only a count (no killer); show them as "A death" / "N deaths"
  function deathsCard(n) {
    const card = el("div", "rd-keepsake rd-death-card");
    card.innerHTML = SKULL + '<div class="rd-keepsake-cap">' + SD.esc(SD.Plural(n, "A death|%d deaths")) + "</div>";
    return card;
  }

  function skillCard(cap) {
    const tier = Prose.skillTier(cap);
    const card = el("div", "rd-keepsake rd-skill-card");
    card.innerHTML =
      '<div class="rd-skill-badge"><svg viewBox="0 0 24 24"><path d="M3 17l6-6 2 2 7-7 3 3-7 7-2-2-6 6z"/><rect x="2" y="19" width="20" height="2.4" rx="1"/></svg></div>' +
      '<div class="rd-keepsake-body"><div class="rd-keepsake-cap">' + SD.esc(Prose.skillCaption(cap)) + "</div>" +
      (tier ? '<div class="road-sub">' + SD.esc(tier) + "</div>" : "") + "</div>";
    return card;
  }

  function flightCard(seg) {
    const to = Prose.zoneName(seg.mapID2);
    const card = el("div", "rd-keepsake rd-flight-card");
    card.innerHTML =
      '<div class="rd-flight-badge"><svg viewBox="0 0 24 24"><path d="M2 14l20-9-6 17-3-7-7-1z"/></svg></div>' +
      '<div class="rd-keepsake-cap">' + SD.esc(to ? Fmt("Flew to %s", to) : "Took a flight") + "</div>";
    return card;
  }

  function personCard(p) {
    const name = SD.Characters.FullName(p.guid);
    const card = el("button", "rd-keepsake rd-person-card");
    const when = p.seconds >= 300 ? Fmt("for %s", Prose.spoken(p.seconds)) : "briefly";
    card.innerHTML =
      '<div class="rd-face" style="background:' + SD.classInk((SD.charRec(p.guid) || {}).class) + '"></div>' +
      '<div class="rd-keepsake-body"><div class="rd-keepsake-cap">' + SD.esc(name || "Someone") + "</div>" +
      '<div class="road-sub">' + SD.esc(when) + "</div></div>";
    card.addEventListener("click", () => toPerson(p.guid));
    return card;
  }

  // The memory pop-up: a plate large, what the ground there remembers, and who
  // was there (each a link to their page).
  function showModal(opts) {
    const back = el("div", "rd-modal-back");
    const modal = el("div", "rd-modal");
    const hasMap = !!(opts.plate || opts.mapID);
    const plate = opts.plate || { mapID: opts.mapID, roads: [], stops: [], flights: [], marks: [], levels: [] };
    let html = '<div class="rd-modal-head display">' + SD.esc(opts.heading) + "</div>";
    if (hasMap) html += '<div class="road-frame rd-modal-frame">' + plateSVG(plate) + '<div class="road-frame-name">' + SD.esc(opts.name || plate.name || "") + "</div></div>";
    if (opts.legend && opts.legend.length) html += '<div class="rd-modal-legend">' + opts.legend.map((l) => "<span>" + SD.esc(l) + "</span>").join("") + "</div>";
    if (opts.people && opts.people.length) {
      const bits = opts.people.map((p) => (p.guid && SD.hasProfile && SD.hasProfile(p.guid))
        ? '<button class="rd-link" data-guid="' + SD.esc(p.guid) + '">' + SD.esc(p.name) + "</button>"
        : SD.esc(p.name));
      html += '<div class="rd-modal-people"><span class="rd-modal-label">Who was there</span> ' + bits.join(", ") + "</div>";
    }
    if (opts.loot && opts.loot.length) {
      html += '<div class="rd-modal-loot"><span class="rd-modal-label">What dropped</span> ' + SD.inkify(opts.loot.join("   ")) + "</div>";
    }
    html += '<div class="rd-modal-close">Click anywhere to close</div>';
    modal.innerHTML = html;
    modal.addEventListener("click", (ev) => {
      ev.stopPropagation();
      const b = ev.target.closest && ev.target.closest(".rd-link");
      if (b && b.dataset.guid) { back.remove(); toPerson(b.dataset.guid); }
    });
    back.appendChild(modal);
    back.addEventListener("click", () => back.remove());
    document.body.appendChild(back);
  }

  // clicking a plate opens it large, with what happened there and the company
  function openPlate(c, heading, e) {
    const legend = [];
    const place = (e.places || []).find((p) => p.mapID === c.mapID);
    if (place && place.seconds >= 60) legend.push(Fmt("%s here", Format.Duration(place.seconds)));
    for (const lv of c.levels) legend.push(Fmt("Reached level %d here", lv.level));
    const lost = c.marks.filter((m) => m.outcome === "lost").length;
    const won = c.marks.filter((m) => m.outcome === "won").length;
    if (lost) legend.push(SD.Plural(lost, "A death here|%d deaths here"));
    else if (e.deathMaps && e.deathMaps[c.mapID]) legend.push("A death here");
    if (won) legend.push(SD.Plural(won, "A fight won here|%d fights won here"));
    showModal({ heading: heading, plate: c, name: c.name, legend: legend,
      people: e.people.map((p) => ({ guid: p.guid, name: SD.Characters.FullName(p.guid) })).filter((p) => p.name) });
  }

  // clicking a dungeon opens its floor map (if built), bosses and the party
  function openDungeon(d, floor, e) {
    const legend = [];
    if (d.seconds >= 60) legend.push(Fmt("%s inside", Format.Duration(d.seconds)));
    const visit = d.visit;
    if (visit && visit.bossesKilled) {
      const names = SD.values(visit.bossesKilled).map((b) => (b && (b.name || b)) || null).filter(Boolean);
      if (names.length) legend.push(Fmt("Defeated %s", Format.List(names, { max: 6, shown: 5 })));
    } else if (!visit) {
      legend.push("Not much kept of this run");
    }
    // the whole party, self aside; the diary members among them link to a page
    const self = viewingGuid;
    let people = [];
    if (visit && visit.members) {
      people = SD.values(visit.members)
        .filter((m) => m.guid && m.guid !== self)
        .map((m) => ({ guid: m.guid, name: SD.Characters.FullName(m.guid) || m.first }))
        .filter((p) => p.name);
    }
    if (!people.length) people = e.people.map((p) => ({ guid: p.guid, name: SD.Characters.FullName(p.guid) })).filter((p) => p.name);
    // what dropped on the run (no map positions are kept, so a list)
    const loot = (visit && visit.loot) ? SD.values(visit.loot).map((l) => l && l.item).filter(Boolean) : [];
    // show the floor map with its route drawn, when there's a map or a route;
    // otherwise just the bosses + party (no blank parchment)
    const plate = dungeonPlate(floor, d.seg && d.seg.instanceID, d.visit);
    plate.name = d.name;
    const hasContent = (plate.route && plate.route.length) || (floor && SD.Settings && SD.Settings.mapImage(floor));
    showModal({ heading: Fmt("The way into %s", d.name || "a dungeon"), plate: hasContent ? plate : null, name: d.name, legend: legend, people: people, loot: loot });
  }

  // a short tail for a plate's caption -- what the ground remembers
  function plateTail(c, e) {
    if (c.marks.some((m) => m.outcome === "lost") || (e && e.deathMaps && e.deathMaps[c.mapID])) return "A death";
    if (c.levels.length) return Fmt("Level %d reached", c.levels[0].level);
    if (c.marks.some((m) => m.outcome === "won")) return "A fight, won";
    return null;
  }

  // ---- the selected level's page (the right page) ------------------------
  function levelPage(main, recap, e, idx, now) {
    const rubric = el("div", "road-cap rd-rubric");
    const sub = Prose.current(e) || (e.out ? Fmt("to level %d", e.out.level) : null);
    rubric.innerHTML = '<span class="road-zone display">' + SD.esc(Prose.title(e, now)) + "</span>" +
      (sub ? '<span class="road-sub">' + SD.esc(sub) + "</span>" : "");
    main.appendChild(rubric);

    if (idx === 0 && recap.prologue) {
      const p = Prose.prologue(recap.prologue);
      if (p) main.appendChild(el("p", "road-prologue", SD.esc(p)));
    }

    const lines = Prose.lines(e, now);
    if (lines.length) {
      const prose = el("div", "road-prose");
      const pairs = peoplePairs(e);        // the people to turn into links
      for (const line of lines) {
        const p = el("p");
        p.innerHTML = linkifyNames(line, pairs);
        prose.appendChild(p);
      }
      wireLinks(prose);
      main.appendChild(prose);
    }

    const zones = e.places.filter((p) => !p.dungeon && p.seconds >= 60).sort((a, b) => b.seconds - a.seconds);
    if (zones.length) {
      const ledger = el("div", "road-ledger");
      for (const p of zones) {
        const name = Prose.zoneName(p.mapID) || ("Map " + p.mapID);
        ledger.appendChild(el("div", "rd-ledger-row",
          '<span class="rd-ledger-zone">' + SD.esc(name) + "</span>" +
          '<span class="rd-ledger-time">' + SD.esc(Format.Duration(p.seconds)) + "</span>"));
      }
      main.appendChild(ledger);
    }

    // the plates: the route this level drew, in time order, each with the
    // diary's caption ("Wetlands, today", "An hour and a half later, in …")
    const plates = platesFor(e).slice().sort((a, b) => a.t - b.t);
    if (plates.length) {
      const frames = el("div", "road-plates");
      let before = null;
      for (const c of plates) {
        const heading = Prose.plateHeading({ mapID: c.mapID, t: c.t }, before, now);
        const tail = plateTail(c, e);
        const frame = el("div", "road-plate-card");
        frame.innerHTML =
          '<div class="rd-plate-head">' + SD.esc(heading) + (tail ? '<span class="rd-plate-tail">' + SD.esc(tail) + "</span>" : "") + "</div>" +
          '<div class="road-frame rd-plate-click">' + plateSVG(c) + '<div class="road-frame-name">' + SD.esc(c.name) + "</div></div>";
        const plate = c, head = heading;
        frame.querySelector(".rd-plate-click").addEventListener("click", () => openPlate(plate, head, e));
        frames.appendChild(frame);
        before = { mapID: c.mapID, t: c.t };
      }
      main.appendChild(frames);
    }

    // dungeons as their own plates in the collage -- the floor map, the way in
    if (e.dungeons.length) {
      const runs = el("div", "road-plates");
      for (const d of e.dungeons) runs.appendChild(dungeonCard(d, e));
      main.appendChild(runs);
    }

    // the keepsake cards: deaths, skills, flights, the company
    const cards = [];
    for (const k of e.kills) cards.push(deathCard(k));
    const unnamedDeaths = (e.deathCount || 0) - e.kills.length;
    if (unnamedDeaths > 0) cards.push(deathsCard(unnamedDeaths));
    for (const s of e.skills) cards.push(skillCard(s));
    for (const f of e.flights) cards.push(flightCard(f));
    for (const p of e.people.slice(0, 4)) cards.push(personCard(p));
    if (cards.length) {
      const grid = el("div", "road-keepsakes");
      for (const card of cards) grid.appendChild(card);
      main.appendChild(grid);
    }

    if (e.notes.length) {
      const notes = el("div", "road-notes");
      for (const nt of e.notes) if (nt.text) notes.appendChild(el("blockquote", "rd-note", SD.esc(nt.text)));
      if (notes.childNodes.length) main.appendChild(notes);
    }
  }

  // the character whose diary is open (so a run's party can leave "you" out)
  let viewingGuid = null;

  // which level a character is looking at (defaults to the current level)
  const chosen = {};
  function chosenIndex(guid, entries) {
    let i = chosen[guid];
    if (i == null || i < 0 || i >= entries.length) i = entries.length - 1;
    return i;
  }

  // ---- the left page: the character, and the rail of levels --------------
  function levelRail(nav, guid, entries, idx, now) {
    const rail = el("div", "road-rail");
    for (let i = 0; i < entries.length; i++) {
      const e = entries[i];
      const meta = e.current ? "so far" : (e.reached ? Prose.day(e.reached.at, now) : null);
      const row = el("button", "rd-rail-row" + (i === idx ? " on" : "") + (e.current ? " current" : ""));
      row.innerHTML = '<span class="rd-rail-level">' + SD.esc(Prose.title(e, now)) + "</span>" +
        (meta ? '<span class="rd-rail-meta">' + SD.esc(meta) + "</span>" : "");
      row.addEventListener("click", () => { chosen[guid] = i; Book.rerender(); });
      rail.appendChild(row);
    }
    nav.appendChild(rail);
  }

  // ---- the page ----------------------------------------------------------
  UI.registerPage({
    key: "journey", colour: "green", label: "Your Diary", order: 1,
    render(nav, main) {
      Prose.resetNames();   // the data may have changed since last render
      const list = SD.JourneyCharacters();
      UI.pageHeading(nav, "Your Diary", null);
      const sel = Book.sel.journey || (list[0] && list[0].guid);
      viewingGuid = sel;

      // a character switcher, only when there's more than one -- a dropdown
      if (list.length > 1) {
        const pick = el("select", "rd-charpick");
        for (const ch of list) {
          const opt = document.createElement("option");
          opt.value = ch.guid;
          opt.textContent = ch.name + (ch.level ? ", Level " + ch.level : "");
          if (ch.guid === sel) opt.selected = true;
          pick.appendChild(opt);
        }
        pick.addEventListener("change", () => Book.select(pick.value));
        nav.appendChild(pick);
      }
      if (!list.length) { nav.appendChild(el("div", "empty", "No characters with a road yet."));
        main.appendChild(el("div", "empty", "Walk the world on a character in the game, and the diary writes itself here.")); return; }

      const recap = Recap.build(sel);
      const j = (SD.db.journey && SD.db.journey[sel]) || {};
      const c = SD.charRec(sel) || {}, o = SD.ownRec(sel) || {};
      const info = { level: SD.currentLevel(sel), race: c.race || o.race, class: c.class || o.class,
        faction: c.faction || o.faction, guild: c.guild || o.guild };
      const entries = (recap && recap.entries) || [];

      // the character, atop the left page
      const who = el("div", "rd-rail-who");
      who.innerHTML = '<div class="rd-rail-name display" style="color:' + SD.classInk(info.class) + '">' + SD.esc(SD.Characters.FullName(sel)) + "</div>" +
        '<div class="rd-rail-sub">' + SD.esc(Format.WhoLine(info, info.guild)) + "</div>";
      nav.appendChild(who);

      if (!entries.length) {
        nav.appendChild(el("div", "empty", "No road yet."));
        main.appendChild(el("div", "empty", "No road is saved for this character yet. It is captured as you play, and appears after a logout or /reload."));
        return;
      }

      const now = SD.Now();
      const idx = chosenIndex(sel, entries);
      levelRail(nav, sel, entries, idx, now);
      standing(main, info, j);
      levelPage(main, recap, entries[idx], idx, now);
    },
  });

  // the character's standing (level, purse, professions), atop the page
  function standing(main, info, j) {
    const gold = global.Series.unpack(j.gold);
    const goldNow = gold.length ? gold[gold.length - 1].v : 0;
    const strip = el("div", "standing");
    let html = '<div class="stat"><span class="stat-k">Level</span><span class="stat-v">' + (info.level || "—") + "</span></div>" +
      '<div class="stat"><span class="stat-k">Purse</span><span class="stat-v">' + SD.esc(Format.Money(goldNow)) + "</span></div>";
    if (j.skills && typeof j.skills === "object") {
      const skills = Object.keys(j.skills).map((k) => j.skills[k]).filter((s) => s && s.s)
        .sort((a, b) => (a.name || "").localeCompare(b.name || ""));
      for (const s of skills) {
        const pts = global.Series.unpack(s.s);
        html += '<div class="stat"><span class="stat-k">' + SD.esc(s.name || "Skill") + '</span><span class="stat-v">' +
          (pts.length ? pts[pts.length - 1].v : 0) + "</span></div>";
      }
    }
    strip.innerHTML = html;
    main.appendChild(strip);
  }

})(typeof window !== "undefined" ? window : this);
