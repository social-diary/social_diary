// The companion's core, part 2: readers over the loaded diary -- the mirror
// of Core/Diary.lua, Sessions.lua, Interactions.lua, Instances.lua,
// Notes.lua and a slim Matches.lua. Each is a plain index into SD.db, the
// same shape the addon reads at render time (nothing is cached).
//
// Also the People list index, guild rosters and the per-character
// milestones the Progress page draws.

(function (global) {
  "use strict";
  const SD = global.SD;
  const { SafeGUID, values } = SD;

  // ---- Diary (Core/Diary.lua) -------------------------------------------
  const Diary = {};
  SD.Diary = Diary;
  Diary.Get = (guid) => { guid = SafeGUID(guid); return guid && SD.db.diary ? SD.db.diary[guid] : null; };
  Diary.IsDiary = (guid) => Diary.Get(guid) != null;
  Diary.Count = () => SD.CountKeys(SD.db.diary);
  Diary.Each = () => Object.keys(SD.db.diary || {});

  // ---- Sessions (Core/Sessions.lua) -------------------------------------
  const Sessions = {};
  SD.Sessions = Sessions;

  Sessions.For = function (guid) {
    guid = SafeGUID(guid);
    const list = [];
    if (!guid) return list;
    for (const s of values(SD.db.sessions)) {
      if (s && s.participants && s.participants[guid]) list.push(s);
    }
    list.sort((a, b) => (b.startedAt || 0) - (a.startedAt || 0));
    return list;
  };

  // The merged "near" stretches of a participant, or of everyone when none
  // is given (used only by the simplified Timeline.Zones below).
  Sessions.NearStretches = function (session, p) {
    if (p) return p.near || null;
    return null;
  };

  // "Seen around" stretches kept for a person (SES-9).
  const AROUND_MIN = 2;
  Sessions.AroundFor = function (guid) {
    guid = SafeGUID(guid);
    const out = [];
    const stored = guid && SD.db.around && SD.db.around[guid];
    if (!stored) return out;
    const arr = values(stored);
    for (let i = arr.length - 1; i >= 0; i--) {
      if ((arr[i].count || 0) >= AROUND_MIN) out.push(arr[i]);
    }
    return out;
  };

  // ---- Interactions (Core/Interactions.lua) -----------------------------
  const Interactions = {};
  SD.Interactions = Interactions;

  Interactions.For = function (guid) {
    guid = SafeGUID(guid);
    if (!guid) return null;
    return (SD.db.interactions && SD.db.interactions[guid]) || null;
  };

  Interactions.IsDealing = function (kind) {
    const spec = SD.Rows.Get(kind);
    if (spec.observed === true || spec.hidden === true) return false;
    return !(spec.chat === true && spec.proximity === true);
  };

  Interactions.Count = function (guid) {
    const rows = Interactions.For(guid) || [];
    let n = 0;
    for (const r of rows) if (!SD.Rows.Get(r.type).observed) n++;
    return n;
  };

  // The fights with someone (Core/Rows.lua's `fight`): kills, the user's
  // own, deaths, and where/when the latest was.
  Interactions.Fights = function (guid) {
    const rows = Interactions.For(guid);
    if (!rows) return null;
    const t = { kills: 0, yours: 0, deaths: 0 };
    for (const row of rows) {
      const fight = SD.Rows.Get(row.type).fight;
      if (fight === "kill" || fight === "death") {
        if (fight === "kill") {
          t.kills++;
          if (!(row.context && row.context.by)) t.yours++;
        } else { t.deaths++; }
        if (!t.last || row.time >= t.last) { t.last = row.time; t.zone = row.zone; t.mapID = row.mapID; }
      }
    }
    return t.last ? t : null;
  };

  // What there is on record with someone, by kind (the profile's dealings).
  Interactions.Dealings = function (guid) {
    const dealings = { total: 0, last: null, kinds: [] };
    const rows = Interactions.For(guid);
    if (!rows) return dealings;
    const byType = {};
    for (const row of rows) {
      if (Interactions.IsDealing(row.type)) {
        const at = row.time || 0;
        let kind = byType[row.type];
        if (!kind) { kind = { type: row.type, count: 0, last: at }; byType[row.type] = kind; dealings.kinds.push(kind); }
        kind.count++;
        if (at > kind.last) kind.last = at;
        dealings.total++;
        if (dealings.last == null || at > dealings.last) dealings.last = at;
      }
    }
    dealings.kinds.sort((a, b) => (b.last - a.last) || (b.count - a.count) || (a.type < b.type ? -1 : 1));
    return dealings;
  };

  // ---- Instances / visits (Core/Instances.lua) --------------------------
  const Instances = {};
  SD.Instances = Instances;

  Instances.For = function (guid) {
    guid = SafeGUID(guid);
    const list = [];
    if (!guid) return list;
    for (const visit of values(SD.db.instances)) {
      for (const member of (visit.members || [])) {
        if (member.guid === guid) { list.push(visit); break; }
      }
    }
    return list;
  };

  // Deaths-and-wipes: the addon computes wipes from the run; here the stored
  // count stands (a browser has no live roster to recount from).
  const DungeonRun = { Wipes: (visit) => visit && (visit.wipes || 0) };
  SD.DungeonRun = DungeonRun;

  // ---- Notes (Core/Notes.lua) -------------------------------------------
  const Notes = {};
  SD.Notes = Notes;
  Notes.For = function (guid) {
    guid = SafeGUID(guid);
    const list = [];
    if (!guid) return list;
    for (const note of values(SD.db.notes)) {
      if (note && note.about && note.about[guid]) list.push(note);
    }
    list.sort((a, b) => (a.time || 0) - (b.time || 0));
    return list;
  };
  Notes.Others = function (note, guid) {
    const list = [];
    for (const other in (note.about || {})) if (other !== guid) list.push(other);
    list.sort();
    return list;
  };

  // ---- Matches (a slim mirror of Core/Matches.lua) ----------------------
  //
  // Enough for the timeline's match line: the map, the result, how many
  // times you have met on this side, and the duration. The battleground
  // raid-rewording (Around/MatchAt) a browser cannot do is left off: a join
  // inside a match reads "Grouped" rather than "Fought together".
  const Matches = {};
  SD.Matches = Matches;
  Matches.MAPS = {};  // map token -> { key }; the diary stores names directly

  Matches.Around = () => null;
  Matches.Current = () => null;
  Matches.OnBoard = function (m, guid) {
    for (const row of (m.board || [])) if (row.guid === guid) return true;
    return false;
  };
  Matches.Won = function (m) {
    if (m.won === true || m.result === "won") return true;
    if (m.won === false || m.result === "lost") return false;
    return null;
  };

  // Which matches name `guid` (on a side), newest first.
  Matches.For = function (guid) {
    guid = SafeGUID(guid);
    const out = [];
    if (!guid) return out;
    for (const m of values(SD.db.matches)) {
      if (!m) continue;
      let side = null, row = null;
      const board = (m.board && typeof m.board === "object") ? values(m.board) : [];
      for (const r of board) {
        if (r && r.guid === guid) { side = r.side || (r.enemy ? "against" : "with"); row = r; break; }
      }
      if (side) out.push({ match: m, row: row, side: side });
    }
    out.sort((a, b) => (b.match.startedAt || 0) - (a.match.startedAt || 0));
    return out;
  };
  Matches.Meetings = function (guid, m, side) {
    let n = 0;
    for (const hit of Matches.For(guid)) {
      if (hit.side === side && (hit.match.startedAt || 0) <= (m.startedAt || 0)) n++;
    }
    return n;
  };

  // ---- JourneyRecap first-sighting (not reconstructable in a browser) ---
  SD.JourneyRecap = { FirstSightingOf: () => null };

  // ---- People list index -------------------------------------------------
  //
  // One row per diary entry, with the facts the list sorts and shows: name,
  // class, level, guild, when last met, how many times, tags and note.
  const People = {};
  SD.People = People;

  // The time two met: the newest "meeting" row (Core/Rows.lua's `meeting`)
  // or, failing that, the newest dealing.
  function lastMet(guid) {
    const rows = Interactions.For(guid) || [];
    let met = null, dealt = null;
    for (const r of rows) {
      const spec = SD.Rows.Get(r.type);
      if (spec.meeting) { if (!met || r.time > met) met = r.time; }
      if (Interactions.IsDealing(r.type)) { if (!dealt || r.time > dealt) dealt = r.time; }
    }
    return met || dealt || null;
  }
  function timesMet(guid) {
    const rows = Interactions.For(guid) || [];
    let n = 0;
    for (const r of rows) if (SD.Rows.Get(r.type).meeting) n++;
    return n;
  }

  People.Index = function () {
    const out = [];
    for (const guid of Diary.Each()) {
      const entry = Diary.Get(guid);
      const rec = SD.charRec(guid) || {};
      out.push({
        guid: guid,
        name: SD.Characters.FullName(guid),
        first: SD.Characters.Name(guid),
        class: entry.class || rec.class || null,
        level: Number(rec.level) || Number(entry.theirLevel) || 0,
        race: entry.race || rec.race || null,
        faction: entry.faction || rec.faction || null,
        guild: entry.guildAtAdd || rec.guild || null,
        tags: entry.tags || [],
        relationship: entry.relationship || null,
        note: entry.note || null,
        addedAt: entry.addedAt || 0,
        seen: rec.seen || entry.seen || null,
        lastMet: lastMet(guid),
        timesMet: timesMet(guid),
      });
    }
    return out;
  };

  const SORTS = {
    lastMet: (a, b) => (b.lastMet || 0) - (a.lastMet || 0) || a.name.localeCompare(b.name),
    name: (a, b) => a.name.localeCompare(b.name),
    added: (a, b) => (b.addedAt || 0) - (a.addedAt || 0) || a.name.localeCompare(b.name),
    level: (a, b) => (b.level - a.level) || a.name.localeCompare(b.name),
    timesMet: (a, b) => (b.timesMet - a.timesMet) || a.name.localeCompare(b.name),
  };
  People.SORTS = [
    { key: "lastMet", label: "Last met" },
    { key: "name", label: "Name" },
    { key: "added", label: "Recently added" },
    { key: "level", label: "Level" },
    { key: "timesMet", label: "Times met" },
  ];

  People.Query = function (query) {
    query = query || {};
    let list = People.Index();
    const search = (query.search || "").trim().toLowerCase();
    if (search) {
      list = list.filter((p) =>
        (p.name && p.name.toLowerCase().includes(search)) ||
        (p.guild && p.guild.toLowerCase().includes(search)) ||
        (p.note && p.note.toLowerCase().includes(search)) ||
        (p.relationship && p.relationship.toLowerCase().includes(search)) ||
        (p.tags && p.tags.some((t) => t.toLowerCase().includes(search))));
    }
    list.sort(SORTS[query.sort] || SORTS.lastMet);
    return list;
  };

  // ---- Guilds (Core/Progress/GuildRoster.lua packed roster) -------------
  const Guilds = {};
  SD.Guilds = Guilds;

  Guilds.parseRoster = function (packed) {
    const out = [];
    if (typeof packed !== "string") return out;
    for (const rec of packed.split(";")) {
      const m = rec.match(/^([^|]*)\|([^|]*)\|([^|]*)\|([^|]*)$/);
      if (m && m[2]) out.push({ guid: m[1] || null, name: m[2], class: m[3] || null, level: Number(m[4]) || null });
    }
    return out;
  };

  Guilds.List = function () {
    const g = SD.db && SD.db.guilds, out = [];
    if (g && typeof g === "object") {
      for (const name of Object.keys(g)) {
        out.push({ name: name, at: (g[name] || {}).at || null, members: Guilds.parseRoster((g[name] || {}).members) });
      }
    }
    out.sort((a, b) => b.members.length - a.members.length || a.name.localeCompare(b.name));
    return out;
  };

  // guid -> { name, class, guild }, from guild rosters and the diary's name
  // history, so a person seen in a session can be named.
  People.NameIndex = function () {
    const idx = {};
    for (const gl of Guilds.List()) {
      for (const m of gl.members) {
        if (m.guid && !idx[m.guid]) idx[m.guid] = { name: m.name, class: m.class, guild: gl.name };
      }
    }
    for (const guid of Object.keys((SD.db && SD.db.characters) || {})) {
      const c = SD.db.characters[guid]; if (!c) continue;
      const i = idx[guid] || (idx[guid] = {});
      if (!i.class && c.class) i.class = c.class;
      if (!i.guild && c.guild) i.guild = c.guild;
      if (!i.name) { const n = SD.Characters.FullName(guid); if (n && n !== guid) i.name = n; }
    }
    return idx;
  };

  // ---- Own characters & journeys ----------------------------------------
  SD.OwnCharacters = function () { return SD.own || {}; };

  // The characters with a road (Your Diary / Progress), best first.
  // The character's current level: the highest of the stored snapshots and the
  // journey's own level record, so the picker isn't stuck at a stale snapshot.
  SD.currentLevel = function (guid) {
    const c = SD.charRec(guid) || {}, o = SD.ownRec(guid) || {};
    let lvl = Math.max(Number(c.level) || 0, Number(o.level) || 0);
    const j = SD.db && SD.db.journey && SD.db.journey[guid];
    if (j && j.levels) for (const k of Object.keys(j.levels)) { const n = Number(k); if (n > lvl) lvl = n; }
    return lvl || 0;
  };

  // Whether the companion has anything to show about a person: in the diary,
  // seen in the world, interacted with, or met in a group. Lets the People page
  // open a basic "glimpse" for someone you grouped with but never added.
  SD.hasProfile = function (guid) {
    guid = SafeGUID(guid);
    if (!guid) return false;
    if (Diary.IsDiary(guid)) return true;
    if (SD.charRec(guid)) return true;
    if (SD.db.interactions && SD.db.interactions[guid]) return true;
    if (SD.Instances.For(guid).length) return true;
    return false;
  };

  SD.JourneyCharacters = function () {
    if (!SD.db || typeof SD.db.journey !== "object") return [];
    const list = [];
    for (const guid of Object.keys(SD.db.journey)) {
      const c = SD.charRec(guid) || {}, o = SD.ownRec(guid) || {};
      list.push({
        guid: guid, name: SD.Characters.FullName(guid),
        class: c.class || o.class || null,
        level: SD.currentLevel(guid),
        race: (c.race || o.race) || null,
        guild: (c.guild || o.guild) || null,
      });
    }
    list.sort((a, b) => (b.level - a.level) || a.name.localeCompare(b.name));
    return list;
  };

  // ---- Milestones per character (the Progress ledger) -------------------
  const QUALITY_WORD = { 2: "green", 3: "blue", 4: "purple", 5: "orange" };
  const TIER = { 75: "Journeyman", 150: "Expert", 225: "Artisan", 300: "Master" };
  function itemName(link) {
    const m = typeof link === "string" && link.match(/\[([^\]]+)\]/);
    return m ? m[1] : null;
  }

  SD.Milestones = function (j) {
    const out = [];
    const add = (when, text, cls) => { if (when) out.push({ when: Number(when), text, cls }); };
    if (j.startedAt && j.startLevel) add(j.startedAt, "This road began at level " + j.startLevel, "faded");

    if (j.levels && typeof j.levels === "object") {
      let maxLvl = 0, maxAt = 0;
      for (const k of Object.keys(j.levels)) {
        const lvl = Number(k), info = j.levels[k];
        if (!lvl || !info || !info.at) continue;
        if (lvl % 10 === 0) add(info.at, "Reached level " + lvl, "level");
        if (lvl > maxLvl) { maxLvl = lvl; maxAt = info.at; }
      }
      if (maxLvl && maxLvl % 10 !== 0) add(maxAt, "Reached level " + maxLvl, "level");
    }
    if (Array.isArray(j.skillCaps)) {
      for (const c of j.skillCaps) {
        if (!c || !c.t || !c.name) continue;
        const tier = TIER[c.rank] ? (c.name + " reached " + TIER[c.rank]) : (c.name + " at " + c.rank);
        add(c.t, tier, "skill");
      }
    }
    if (j.crafts && j.crafts.made && typeof j.crafts.made === "object") {
      for (const q of Object.keys(j.crafts.made)) {
        const rec = j.crafts.made[q];
        if (!rec || !rec.t) continue;
        const name = itemName(rec.link), word = QUALITY_WORD[q] || ("quality " + q);
        add(rec.t, "First " + word + (name ? ", " + name : "") + " crafted", "craft q" + q);
      }
    }
    if (j.crafts && Array.isArray(j.crafts.dungeon)) {
      for (const rec of j.crafts.dungeon) {
        if (rec && rec.t && rec.recipe) add(rec.t, "Learned " + rec.recipe + " in a dungeon", "craft");
      }
    }
    const gold = (global.Series ? global.Series.unpack(j.gold) : []);
    if (gold.length) {
      const steps = [10, 50, 100, 500, 1000, 5000, 10000, 50000], hit = {};
      for (const p of gold) {
        const g = Math.floor(p.v / 10000);
        for (const s of steps) if (g >= s && !hit[s]) { hit[s] = 1; add(p.t, "Purse passed " + s.toLocaleString() + " gold", "gold"); }
      }
    }
    out.sort((a, b) => b.when - a.when);
    return out;
  };

})(typeof window !== "undefined" ? window : this);
