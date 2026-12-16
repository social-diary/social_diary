// The companion's core: Your Diary's recap -- a port of Core/JourneyRecap.lua.
// It turns a character's road (journey segments, marks, levels) into entries,
// ONE PER LEVEL (one per week past the cap), the way the in-game diary reads:
// never a per-zone chapter. Each entry gathers what happened in its stretch of
// time -- the zones and the time in each, the longest stops, dungeons, flights,
// who you were with, fights and notes -- for the prose (core/prose.js) and the
// plates to draw.

(function (global) {
  "use strict";
  const SD = global.SD;
  const { values } = SD;
  const Journey = SD.Journey;

  const Recap = {};
  SD.Recap = Recap;

  const MAX_LEVEL = 60;           // Classic
  const STOPS_MAX = 3;
  const DAY = SD.DAY;

  function overlap(from, to, a, b) { return Math.max(0, Math.min(to, b) - Math.max(from, a)); }
  function touches(seg, a, b) { return seg.from < b && seg.to >= a; }
  function inside(seg, a, b) {
    const span = overlap(seg.from, seg.to, a, b);
    if (span <= 0) return 0;
    const whole = seg.to - seg.from;
    if ((seg.kind === "stop" || seg.kind === "dungeon") && seg.seconds && whole > 0) return seg.seconds * span / whole;
    return span;
  }

  // "fighting", "questing" or "resting", if one stands out in a stop.
  Recap.mainActivity = function (seg) {
    const act = seg.act, seconds = seg.seconds || (seg.to - seg.from);
    if (!act || seconds <= 0) return null;
    if ((act.combat || 0) >= 0.25 * seconds) return "fighting";
    if ((act.questsOut || 0) + (act.questsIn || 0) >= 2) return "questing";
    if ((act.resting || 0) >= 0.5 * seconds) return "resting";
    if ((act.combat || 0) > 0) return "fighting";
    return null;
  };

  function dayStart(t) { const d = new Date(t * 1000); d.setHours(0, 0, 0, 0); return Math.floor(d.getTime() / 1000); }
  function weekStart(t) { const back = (new Date(t * 1000).getDay() + 6) % 7; return dayStart(dayStart(t) - back * DAY + 12 * 3600); }
  function nextWeek(start) { return dayStart(start + 7 * DAY + 12 * 3600); }

  // The instance visit a dungeon segment was, if recorded.
  function visitFor(seg, visits) {
    for (const v of (visits || [])) {
      if (v.instanceID === seg.instanceID && overlap(v.startedAt || 0, v.endedAt || Infinity, seg.from - 60, seg.to + 60) > 0) return v;
    }
    return null;
  }

  // A run earns its own keepsake page when a boss was killed.
  Recap.runWorthy = function (visit) {
    return !!(visit && ((visit.bossesKilled && values(visit.bossesKilled).length > 0) ||
      (visit.inferred && typeof visit.inferred === "object" && Object.keys(visit.inferred).length > 0)));
  };

  // A session participant who counts as company: a diary entry, not the user.
  function companion(session, guid) {
    return guid !== session.me && guid !== SD.ownGUID && SD.Diary.IsDiary(guid);
  }

  // Everything between a and b.
  function gather(j, a, b, ctx) {
    const segs = Journey.segments(j);
    const e = { from: a, to: b, journey: j, places: [], stops: [], dungeons: [], flights: [],
      people: [], fights: [], notes: [], deaths: [], roads: [], seconds: 0 };
    const byMap = {};
    for (const seg of segs) {
      if (!touches(seg, a, b)) continue;
      const kind = seg.kind;
      if (kind === "stop" || kind === "road") {
        const seconds = inside(seg, a, b);
        e.seconds += seconds;
        if (seg.mapID) {
          let place = byMap[seg.mapID];
          if (!place) { place = { mapID: seg.mapID, seconds: 0, first: seg.from }; byMap[seg.mapID] = place; e.places.push(place); }
          place.seconds += seconds;
        }
        if (kind === "stop" && seconds > 0) e.stops.push({ seg: seg, seconds: seconds, main: Recap.mainActivity(seg) });
        else if (kind === "road" && seconds > 0) e.roads.push({ seg: seg, seconds: seconds });
        if (seg.act && (seg.act.deaths || 0) > 0 && seg.from >= a) e.deaths.push(seg);
      } else if (kind === "dungeon") {
        const seconds = inside(seg, a, b);
        e.seconds += seconds;
        const d = { seg: seg, name: seg.name, seconds: seconds, visit: visitFor(seg, ctx.visits) };
        e.dungeons.push(d);
        e.places.push({ dungeon: d, name: seg.name, seconds: seconds, first: seg.from });
      } else if (kind === "flight") {
        e.flights.push(seg);
      }
    }
    e.stops.sort((x, y) => y.seconds - x.seconds);
    e.stops = e.stops.slice(0, STOPS_MAX);
    e.stops.sort((x, y) => x.seg.from - y.seg.from);
    e.roads.sort((x, y) => y.seconds - x.seconds);
    e.longestRoad = e.roads[0];
    e.roads = null;

    // Who you were with (together time within the stretch).
    const people = {}, order = [];
    for (const session of (ctx.sessions || [])) {
      const s1 = session.startedAt;
      const s2 = session.endedAt || s1;
      const span = overlap(s1, s2, a, b);
      if (span > 0 || (s1 >= a && s1 < b)) {
        const whole = Math.max(s2 - s1, 1);
        for (const guid of Object.keys(session.participants || {})) {
          if (companion(session, guid)) {
            let person = people[guid];
            if (!person) { person = { guid: guid, seconds: 0, sessions: 0 }; people[guid] = person; order.push(person); }
            person.seconds += (session.participants[guid].seconds || 0) * span / whole;
            person.sessions += 1;
          }
        }
      }
    }
    order.sort((x, y) => (y.seconds - x.seconds) || (x.guid < y.guid ? -1 : 1));
    e.people = order;

    for (const mark of Journey.marks(j)) {
      if (mark.kind === "fight" && mark.t >= a && mark.t < b) e.fights.push(mark);
    }
    e.fights.sort((x, y) => x.t - y.t);

    for (const note of (ctx.notes || [])) {
      if (note.time >= a && note.time < b) e.notes.push(note);
    }
    e.notes.sort((x, y) => x.time - y.time);

    // deaths with a named killer (keepsake cards: "X killed you"), from any
    // session's death log (a death can be logged by a groupmate's session),
    // plus any lost fight to a stranger (PvP)
    e.kills = [];
    const deathSeen = {};
    for (const session of (ctx.allSessions || ctx.sessions || [])) {
      for (const d of values(session.deathLog)) {
        if (d && d.guid === ctx.self && d.time >= a && d.time < b && !deathSeen[d.time]) {
          deathSeen[d.time] = true;
          const killer = d.killer && (d.killer.name || d.killer);
          e.kills.push({ t: d.time, killer: killer || null, zone: d.zone, subZone: d.subZone });
        }
      }
    }
    for (const mark of e.fights) {
      if (mark.outcome === "lost" && mark.foe) e.kills.push({ t: mark.t, foe: mark.foe, mapID: mark.mapID, x: mark.x, y: mark.y });
    }
    e.kills.sort((x, y) => x.t - y.t);
    // total deaths this level (solo deaths carry only a count, no killer), and
    // the maps they fell on, so a plate can read "A death"
    e.deathCount = e.deaths.reduce((n, s) => n + ((s.act && s.act.deaths) || 0), 0);
    e.deathMaps = {};
    for (const s of e.deaths) if (s.mapID) e.deathMaps[s.mapID] = true;

    // profession milestones reached this level (j.skillCaps: { t, name, rank })
    e.skills = [];
    for (const cap of (j.skillCaps || [])) {
      if (cap.t >= a && cap.t < b) e.skills.push(cap);
    }
    e.skills.sort((x, y) => x.t - y.t);
    return e;
  }
  Recap.gather = gather;

  // Where a level was reached, with the dungeon it was reached in, if any.
  function reached(j, n) {
    const levels = j.levels || {};
    const rec = levels[n] || levels[String(n)];
    if (!rec) return null;
    const r = { at: rec.at, mapID: rec.mapID, x: rec.x, y: rec.y, subZone: rec.subZone };
    if (!rec.mapID) {
      for (const seg of Journey.segments(j)) {
        if (seg.kind === "dungeon" && seg.from <= rec.at && rec.at <= seg.to) { r.dungeon = seg.name; r.instanceID = seg.instanceID; break; }
      }
    }
    return r;
  }

  function anything(e) {
    return e.seconds > 0 || e.people.length > 0 || e.fights.length > 0 || e.notes.length > 0 || e.flights.length > 0;
  }

  // The character's own sessions / notes / visits, for the gather's context.
  function contextFor(guid) {
    const allSessions = values(SD.db.sessions);
    const sessions = allSessions.filter((s) => s && s.me === guid);
    const notes = values(SD.db.notes);
    const visits = SD.Instances.For(guid);
    return { sessions, allSessions, notes, visits, self: guid };
  }

  // The recap: entries oldest first, one per level, one per week past the cap.
  Recap.build = function (guid) {
    const j = (SD.db.journey && SD.db.journey[guid]) || null;
    if (!j) return null;
    const now = SD.Now();
    const levels = j.levels || {};
    const ctx = contextFor(guid);
    const first = j.startLevel || 1;
    const level = (SD.charRec(guid) || {}).level || (SD.ownRec(guid) || {}).level || first;
    let top = Math.max(first, level);
    for (const n of Object.keys(levels)) { const v = Number(n); if (v > top) top = v; }

    const recap = { entries: [], startedAt: j.startedAt, prologue: null };
    if (first > 1) recap.prologue = { level: first, mapID: j.startMapID, at: j.startedAt };

    const starts = { [first]: j.startedAt };
    for (const n of Object.keys(levels)) { const v = Number(n); if (v > first && levels[n].at) starts[v] = levels[n].at; }
    for (const seg of Journey.segments(j)) {
      const n = seg.levelFrom;
      if (n && n > first && !(levels[n] || levels[String(n)]) && (!starts[n] || seg.from < starts[n])) starts[n] = seg.from;
    }

    for (let n = first; n <= Math.min(top, MAX_LEVEL - 1); n++) {
      let to = now, out = null;
      for (let m = n + 1; m <= Math.min(top, MAX_LEVEL); m++) { if (starts[m]) { to = starts[m]; out = m; break; } }
      const from = starts[n];
      if (from != null || n === top) {
        const e = gather(j, from != null ? from : to, to, ctx);
        if (n === top || n > first || anything(e)) {
          e.kind = "level"; e.level = n; e.known = from != null; e.current = (n === top);
          e.reached = n > first ? reached(j, n) : null;
          e.out = (from != null && out) ? reached(j, out) : null;
          if (e.out) e.out.level = out;
          e.first = recap.entries.length === 0;
          recap.entries.push(e);
        }
      }
    }
    if (top >= MAX_LEVEL) {
      let capAt = starts[MAX_LEVEL];
      if (capAt == null) {
        capAt = j.startedAt;
        for (const seg of Journey.segments(j)) { if ((seg.levelTo || 0) >= MAX_LEVEL) { capAt = seg.from; break; } }
      }
      let week = weekStart(capAt), guard = 0;
      while (week <= now && guard < 1000) {
        guard++;
        const nw = nextWeek(week);
        const a = Math.max(week, capAt);
        const e = gather(j, a, Math.min(nw, now + 1), ctx);
        e.kind = "week"; e.week = week;
        if (anything(e)) {
          if (a === capAt && first < MAX_LEVEL) { e.reached = reached(j, MAX_LEVEL); e.level = MAX_LEVEL; }
          recap.entries.push(e);
        }
        week = nw;
      }
    }

    for (const e of recap.entries) { e.hindsight = []; e.faces = []; }
    return recap;
  };

})(typeof window !== "undefined" ? window : this);
