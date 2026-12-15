// The companion's pages, each hung on a ribbon (UI/Journal/Pages.lua's
// registry). The People page is the heart -- the list on the left, a
// person's profile and the story so far on the right -- with Your Diary,
// the Guild Diary and Progress beside it.

(function (global) {
  "use strict";
  const SD = global.SD;
  const UI = SD.UI;
  const { Fmt, Format } = SD;
  const Book = UI.Book;

  function el(tag, cls, html) {
    const e = document.createElement(tag);
    if (cls) e.className = cls;
    if (html != null) e.innerHTML = html;
    return e;
  }
  function card(main, title, now, bodyNode) {
    const c = el("div", "card");
    let h = "";
    if (title != null) h = '<h3>' + SD.esc(title) + (now != null ? '<span class="now">' + SD.esc(now) + "</span>" : "") + "</h3>";
    c.innerHTML = h;
    if (bodyNode) c.appendChild(bodyNode);
    main.appendChild(c);
    return c;
  }

  // ======================================================================
  // People  (red ribbon)
  // ======================================================================
  const peopleQuery = { search: "", sort: "lastMet" };

  // What passed between you, in a line: "Traded 3 times, talked and grouped".
  const DEAL_VERB = {
    trade: "traded", say: "talked", yell: "talked", party: "talked",
    whisper_in: "whispered", whisper_out: "whispered", group_join: "grouped",
    campfire: "shared a campfire", duel_series: "duelled",
  };
  function dealingsText(dealings) {
    if (!dealings || !dealings.total) return null;
    const byVerb = {}, order = [];
    for (const k of dealings.kinds) {
      const verb = DEAL_VERB[k.type] || k.type.replace(/_/g, " ");
      if (!(verb in byVerb)) { byVerb[verb] = 0; order.push(verb); }
      byVerb[verb] += k.count;
    }
    const parts = order.map((verb) => byVerb[verb] > 1 ? Fmt("%1$s %2$s", verb, Format.Times(byVerb[verb])) : verb);
    const text = Format.List(parts, { oxford: true });
    return text ? text.charAt(0).toUpperCase() + text.slice(1) : null;
  }

  function profile(main, guid) {
    const entry = SD.Diary.Get(guid) || {};        // {} for a met-but-not-added person
    const inDiary = !!SD.Diary.Get(guid);
    const rec = SD.charRec(guid) || {};
    const info = {
      level: rec.level || entry.theirLevel, race: entry.race || rec.race,
      class: entry.class || rec.class, faction: entry.faction || rec.faction,
      guild: entry.guildAtAdd || rec.guild,
    };
    const name = SD.Characters.FullName(guid);

    const header = el("header", "who");
    header.innerHTML =
      '<h2 style="color:' + SD.classInk(info.class) + '">' + SD.esc(name) + "</h2>" +
      '<div class="sub">' + SD.esc(Format.WhoLine(info, info.guild)) + "</div>" +
      (entry.relationship ? '<div class="relation hand">' + SD.esc(entry.relationship) + "</div>" : "") +
      (inDiary ? "" : '<div class="profile-glimpse">Not in your diary — a glimpse from where your paths crossed.</div>');
    main.appendChild(header);

    // tags
    if (entry.tags && entry.tags.length) {
      const tags = el("div", "tags");
      for (const t of entry.tags) tags.appendChild(el("span", "tag tag-" + t, SD.esc(t)));
      main.appendChild(tags);
    }
    // the player's note, in their hand
    if (entry.note) {
      const note = el("div", "profile-note");
      note.innerHTML = '<span class="slip-tape"></span><span class="hand">' + SD.esc(entry.note) + "</span>";
      main.appendChild(note);
    }

    // facts line: last seen, what's on record, and the score with a foe
    const facts = [];
    if (rec.seen || entry.seen) facts.push(Format.SeenText(rec.seen || entry.seen));
    const onRecord = dealingsText(SD.Interactions.Dealings(guid));
    if (onRecord) facts.push(onRecord);
    const fights = SD.Interactions.Fights(guid);
    const fightsText = Format.FightsText(fights);
    if (fightsText) facts.push(fightsText);
    if (facts.length) {
      const f = el("div", "profile-facts");
      f.innerHTML = facts.map((t) => "<div>" + SD.esc(t) + "</div>").join("");
      main.appendChild(f);
    }

    // the story so far
    const story = el("div", "timeline");
    main.appendChild(story);
    UI.renderTimeline(story, guid);
  }

  UI.registerPage({
    key: "people", colour: "red", label: "People", order: 2,
    render(nav, main) {
      UI.pageHeading(nav, "People", null);
      // search + sort
      const controls = el("div", "list-controls");
      const search = el("input", "search");
      search.type = "search"; search.placeholder = "Search…"; search.value = peopleQuery.search;
      const sort = el("select", "sort");
      for (const s of SD.People.SORTS) {
        const o = document.createElement("option");
        o.value = s.key; o.textContent = s.label; if (s.key === peopleQuery.sort) o.selected = true;
        sort.appendChild(o);
      }
      controls.appendChild(search); controls.appendChild(sort);
      nav.appendChild(controls);

      const listHost = el("div", "nav-list");
      nav.appendChild(listHost);

      const sel = Book.sel.people;
      function fill() {
        listHost.innerHTML = "";
        const list = SD.People.Query(peopleQuery);
        const count = el("div", "list-count", SD.Plural(list.length, "%d in the diary|%d in the diary"));
        listHost.appendChild(count);
        for (const p of list) {
          const meta = [[p.level ? "Level " + p.level : null, p.race].filter(Boolean).join(" "),
            p.lastMet ? Format.Ago(p.lastMet) : null].filter(Boolean).join(", ");
          UI.navRow(listHost, { name: p.name, meta: meta, colour: SD.classInk(p.class), on: p.guid === sel },
            () => Book.select(p.guid));
        }
        if (!list.length) listHost.appendChild(el("div", "empty", peopleQuery.search ? "Nobody matches that." : "No one in the diary yet."));
      }
      fill();
      search.addEventListener("input", () => { peopleQuery.search = search.value; fill(); });
      sort.addEventListener("change", () => { peopleQuery.sort = sort.value; fill(); });

      // right page: the selected person (a diary entry, or a glimpse of anyone
      // you've met), else the first in the diary
      if (sel && SD.hasProfile(sel)) profile(main, sel);
      else {
        const list = SD.People.Query(peopleQuery);
        if (list.length) profile(main, list[0].guid);
        else main.appendChild(el("div", "empty", "Add someone to your diary in the game, then they appear here."));
      }
    },
  });

  // ======================================================================
  // Your Diary  (green ribbon) lives in ui/road.js now -- the faithful
  // in-game diary: level entries, prose, plates and dungeon runs.
  // ======================================================================
  function ownCharNav(nav, title, selKey) {
    UI.pageHeading(nav, title, null);
    const list = SD.JourneyCharacters();
    const sel = Book.sel[selKey] || (list[0] && list[0].guid);
    for (const c of list) {
      UI.navRow(nav, {
        name: c.name, colour: SD.classInk(c.class),
        meta: [c.level ? "Level " + c.level : null, c.race].filter(Boolean).join(" "),
        on: c.guid === sel,
      }, () => Book.select(c.guid));
    }
    if (!list.length) nav.appendChild(el("div", "empty", "No characters with a road yet."));
    return sel;
  }

  // ======================================================================
  // Progress  (amber ribbon) -- gold & skill over time, and the ledger
  // ======================================================================
  function progress(main, guid) {
    const j = (SD.db.journey && SD.db.journey[guid]) || {};
    const name = SD.Characters.FullName(guid);
    const info = SD.charRec(guid) || {};
    const header = el("header", "who");
    header.innerHTML = '<h2 style="color:' + SD.classInk(info.class) + '">' + SD.esc(name) + "</h2>" +
      '<div class="sub">Gold and skill over time — the curves the book leaves out.</div>';
    main.appendChild(header);

    const gold = global.Series.unpack(j.gold).map((p) => ({ t: p.t, v: p.v / 10000 }));
    const goldNow = gold.length ? gold[gold.length - 1].v : 0;
    const goldPeak = gold.reduce((m, p) => Math.max(m, p.v), 0);
    const gc = el("div", "card");
    gc.innerHTML = '<h3>Gold <span class="now">' + SD.esc(Format.Money(goldNow * 10000)) + "</span>" +
      (goldPeak ? ' <span class="peak">peak ' + SD.esc(Format.Money(goldPeak * 10000)) + "</span>" : "") + "</h3>" +
      UI.lineChart(gold, { colour: "#b58a3a", valueLabel: (v) => (v >= 1000 ? (v / 1000).toFixed(1) + "k" : Math.round(v) + "") + "g" });
    main.appendChild(gc);

    if (j.skills && typeof j.skills === "object") {
      const lines = Object.keys(j.skills).map((k) => j.skills[k]).filter((s) => s && s.s);
      lines.sort((a, b) => (a.name || "").localeCompare(b.name || ""));
      for (const s of lines) {
        const pts = global.Series.unpack(s.s);
        const now = pts.length ? pts[pts.length - 1].v : 0;
        const sc = el("div", "card");
        sc.innerHTML = '<h3>' + SD.esc(s.name || "A profession") + ' <span class="now">' + now + "</span></h3>" +
          UI.lineChart(pts, { colour: "#5f7a44", valueLabel: (v) => String(Math.round(v)) });
        main.appendChild(sc);
      }
    }

    const ms = SD.Milestones(j);
    const ledger = el("ul", "ledger");
    ledger.innerHTML = ms.length
      ? ms.map((m) => '<li class="' + m.cls + '"><span class="mt">' + SD.esc(m.text) + "</span>" +
          '<span class="md">' + SD.esc(UI.dateOf(m.when)) + "</span></li>").join("")
      : '<li class="empty">Nothing kept for this character yet.</li>';
    card(main, "Milestones", ms.length, ledger);
  }

  UI.registerPage({
    key: "progress", colour: "amber", label: "Progress", order: 5,
    render(nav, main) {
      const sel = ownCharNav(nav, "Your characters", "progress");
      if (sel) progress(main, sel);
      else main.appendChild(el("div", "empty", "No characters with a road yet."));
    },
  });

  // ======================================================================
  // Guild Diary  (blue ribbon)
  // ======================================================================
  UI.registerPage({
    key: "guild", colour: "blue", label: "Guild Diary", order: 4,
    render(nav, main) {
      UI.pageHeading(nav, "Guilds", null);
      const guilds = SD.Guilds.List();
      const people = SD.People.Index();
      const metGuids = new Set(people.map((p) => p.guid));
      const sel = Book.sel.guild || (guilds[0] && guilds[0].name);
      for (const g of guilds) {
        UI.navRow(nav, { name: g.name, meta: SD.Plural(g.members.length, "%d member|%d members"), on: g.name === sel },
          () => Book.select(g.name));
      }
      if (!guilds.length) { nav.appendChild(el("div", "empty", "No guild rosters kept yet.")); return; }

      const guild = guilds.find((g) => g.name === sel) || guilds[0];
      const header = el("header", "who");
      const met = guild.members.filter((m) => metGuids.has(m.guid)).length;
      const sub = [SD.Plural(guild.members.length, "%d member|%d members"),
        met ? met + " you've met" : null,
        guild.at ? "last seen " + UI.dateOf(guild.at) : null].filter(Boolean).join(", ");
      header.innerHTML = '<h2 class="display">' + SD.esc(guild.name) + "</h2>" +
        '<div class="sub">' + SD.esc(sub) + "</div>";
      main.appendChild(header);

      const roster = guild.members.slice().sort((a, b) => (b.level || 0) - (a.level || 0) || a.name.localeCompare(b.name));
      const ul = el("ul", "roster");
      ul.innerHTML = roster.map((m) =>
        '<li' + (metGuids.has(m.guid) ? ' class="met"' : "") + "><span class=\"rm-name\" style=\"color:" + SD.classInk(m.class) + "\">" +
        UI.classDot(m.class) + SD.esc(m.name) + "</span>" +
        '<span class="rm-level">' + (m.level ? "Level " + m.level : "") + "</span></li>").join("");
      card(main, "Roster", roster.length, ul);
    },
  });

  // ======================================================================
  // Recently nearby  (purple ribbon) -- who you crossed paths with, by day
  // ======================================================================
  function nearbyRows() {
    const idx = SD.People.NameIndex();
    const byGuid = {};
    const consider = (guid, time, zone, mapID) => {
      if (!time) return;
      const cur = byGuid[guid];
      if (!cur || time > cur.time) byGuid[guid] = { guid, time, zone, mapID };
    };
    const inter = SD.db.interactions || {};
    for (const guid of Object.keys(inter)) {
      let best = null;
      for (const r of inter[guid]) {
        const spec = SD.Rows.Get(r.type);
        if (spec.hidden) continue;
        if (!best || r.time > best.time) best = r;
      }
      if (best) consider(guid, best.time, best.zone, best.mapID);
    }
    for (const guid of Object.keys(SD.db.around || {})) {
      for (const st of SD.values(SD.db.around[guid])) consider(guid, st.last, (st.zones && st.zones[0]) || null);
    }
    // strangers the diary pencilled in (Core/Strangers.lua, unpacked at load)
    for (const guid of Object.keys(SD.strangerSeen || {})) {
      const s = SD.strangerSeen[guid];
      consider(guid, s.time, s.zone, null);
    }
    const rows = Object.values(byGuid).map((r) => {
      const entry = SD.Diary.Get(r.guid), i = idx[r.guid] || {};
      return {
        guid: r.guid, time: r.time, zone: r.zone,
        name: SD.Characters.FullName(r.guid) !== r.guid ? SD.Characters.FullName(r.guid) : (i.name || "Someone"),
        class: (entry && entry.class) || i.class || (SD.charRec(r.guid) || {}).class || null,
        inDiary: !!entry,
      };
    });
    rows.sort((a, b) => b.time - a.time);
    return rows;
  }

  UI.registerPage({
    key: "nearby", colour: "purple", label: "Recently nearby", order: 3,
    render(nav, main) {
      const rows = nearbyRows();
      // group by day
      const days = [];
      const seen = {};
      for (const r of rows) {
        const key = UI.dayKey(r.time);
        if (!seen[key]) { seen[key] = { key, time: r.time, rows: [] }; days.push(seen[key]); }
        seen[key].rows.push(r);
      }
      UI.pageHeading(nav, "Recently nearby", null);
      if (!days.length) { nav.appendChild(el("div", "empty", "No one crossed your path yet."));
        main.appendChild(el("div", "empty", "As you meet people in the game, they gather here by the day.")); return; }
      const sel = Book.sel.nearby || days[0].key;
      for (const d of days) {
        UI.navRow(nav, { name: Format.DayLabel(d.time), meta: SD.Plural(d.rows.length, "%d person|%d people"), on: d.key === sel },
          () => Book.select(d.key));
      }
      const day = days.find((d) => d.key === sel) || days[0];
      const header = el("header", "who");
      header.innerHTML = '<h2 class="display">' + SD.esc(Format.DayLabel(day.time)) + "</h2>" +
        '<div class="sub">' + SD.Plural(day.rows.length, "%d person crossed your path|%d people crossed your path") + "</div>";
      main.appendChild(header);
      const ul = el("ul", "nearby-list");
      ul.innerHTML = day.rows.map((r) =>
        '<li' + (r.inDiary ? ' class="in-diary"' : "") + "><span class=\"nb-name\" style=\"color:" + SD.classInk(r.class) + "\">" +
        UI.classDot(r.class) + SD.esc(r.name) + "</span>" +
        '<span class="nb-where">' + SD.esc([r.zone, Format.Clock(r.time)].filter(Boolean).join(", ")) + "</span></li>").join("");
      card(main, null, null, ul);
      // a diary person is clickable through to their page
      Array.from(ul.children).forEach((li, i) => {
        const r = day.rows[i];
        if (r.inDiary) { li.style.cursor = "pointer"; li.addEventListener("click", () => { Book.sel.people = r.guid; Book.show("people"); }); }
      });
    },
  });

})(typeof window !== "undefined" ? window : this);
