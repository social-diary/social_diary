// The companion's core, part 3: the timeline assembly -- a faithful port of
// Core/Timeline.lua. It turns a person's sessions, interactions, visits,
// matches and notes into the layered list the page draws: diary events,
// episodes (sessions / visits / matches / exchanges / seen-around), the
// moments inside them, and the notes written during a run.
//
// Everything is computed per read; nothing is saved, so older history
// follows any change to these rules -- the same contract as the addon.

(function (global) {
  "use strict";
  const SD = global.SD;
  const { values } = SD;

  const Timeline = {};
  SD.Timeline = Timeline;

  const EXCHANGE_GAP = 10 * 60;
  const EXCHANGE_MIN = 3;
  Timeline.EXCHANGE_GAP = EXCHANGE_GAP;
  Timeline.EXCHANGE_MIN = EXCHANGE_MIN;

  const RANK = ["quest", "rare", "group", "trade", "chat", "other"];
  const RANK_OF = {};
  RANK.forEach((k, i) => (RANK_OF[k] = i));

  const UNCOMMON = 2;
  Timeline.UNCOMMON = UNCOMMON;

  const OTHER = { activity: "other" };
  function TypeOf(row) {
    const kind = SD.Rows.Get(row.type);
    if (kind.activity || kind.moment || kind.hidden) return kind;
    return OTHER;
  }

  // ---- Item quality (TLN-5) ---------------------------------------------
  const QUALITY_COLOUR = {
    "9d9d9d": 0, "ffffff": 1, "1eff00": 2, "0070dd": 3,
    "a335ee": 4, "ff8000": 5, "e6cc80": 6, "00ccff": 7,
  };
  Timeline.Quality = function (link) {
    if (typeof link !== "string") return null;
    let m = link.match(/\|cn[^:|]*?IQ(\d+):/);
    if (m) return Number(m[1]);
    m = link.match(/\|c[0-9a-fA-F]{2}([0-9a-fA-F]{6})/);
    if (m) { const c = QUALITY_COLOUR[m[1].toLowerCase()]; return c == null ? null : c; }
    return null;
  };
  Timeline.TradeQuality = function (row) {
    let best = -1;
    const c = row.context || {};
    for (const side of [c.given || [], c.received || []]) {
      for (const it of values(side)) {
        const q = Timeline.Quality(it.link);
        if (q != null && q > best) best = q;
      }
    }
    return best;
  };

  // Each zone once, in order first reached, dropping the client's "".
  Timeline.Unique = function (zones) {
    const out = [], seen = {};
    for (const zone of values(zones)) {
      if (typeof zone === "string" && /\S/.test(zone) && !seen[zone]) { seen[zone] = true; out.push(zone); }
    }
    return out;
  };

  // A browser cannot replay the user's road, so zones are the untimed list
  // (the fallback branch of the addon's Timeline.Zones): names in order,
  // timed = false. The place stories read these for "in X" / "through X".
  Timeline.Zones = function (session, zones, participant) {
    const names = Timeline.Unique((participant && participant.zones) || zones || (session && session.zones));
    const out = { zones: [], total: 0, travel: 0, timed: false, first: null, last: null };
    for (const name of names) out.zones.push({ name: name, seconds: 0, sub: {} });
    out.first = out.zones[0] && out.zones[0].name;
    out.last = out.zones.length ? out.zones[out.zones.length - 1].name : null;
    return out;
  };

  // ---- Budget / tally ----------------------------------------------------
  Timeline.Budget = function (seconds) {
    seconds = seconds || 0;
    if (seconds >= 2 * 60 * 60) return [3, 6];
    if (seconds >= 30 * 60) return [2, 4];
    return [1, 3];
  };

  function AddItems(into, list) {
    for (const item of values(list)) {
      const seen = into.byLink[item.link];
      if (seen) { seen.count += (item.count || 1); }
      else { const rec = { link: item.link, count: item.count || 1 }; into.byLink[item.link] = rec; into.push(rec); }
    }
  }

  Timeline.Tally = function (episode) {
    const t = {
      chat: 0, trades: 0, chatterTrades: 0, other: 0,
      given: Object.assign([], { byLink: {} }), received: Object.assign([], { byLink: {} }),
      moneyGiven: 0, moneyReceived: 0,
    };
    for (const item of episode.all) {
      if (item.kind === "row") {
        if (item.activity === "chat") t.chat++;
        else if (item.activity === "trade") {
          const c = item.row.context || {};
          t.trades++;
          if (!item.moment) t.chatterTrades++;
          AddItems(t.given, c.given);
          AddItems(t.received, c.received);
          t.moneyGiven += (c.moneyGiven || 0);
          t.moneyReceived += (c.moneyReceived || 0);
        } else if (item.activity === "other") t.other++;
      }
    }
    return t;
  };

  // ---- Episodes ----------------------------------------------------------
  function byTime(a, b) { return a.time - b.time; }

  function Climbing(item) {
    return item.kind === "row" && SD.Rows.Get(item.row.type).climb === true;
  }
  function Climbs(lines) {
    const out = [];
    let i = 0;
    while (i < lines.length) {
      let k = i;
      while (lines[k + 1] && Climbing(lines[i]) && Climbing(lines[k + 1])) k++;
      if (k > i) {
        const ups = lines.slice(i, k + 1);
        out.push({ kind: "climb", time: ups[0].time, ups: ups, depth: ups[0].depth, moment: true });
      } else out.push(lines[i]);
      i = k + 1;
    }
    return out;
  }

  const DEATH_FOLD = 3;
  function Deaths(lines) {
    const deaths = lines.filter((l) => l.kind === "death");
    if (deaths.length < DEATH_FOLD) return lines;
    const out = [];
    for (const line of lines) {
      if (line === deaths[0]) out.push({ kind: "deaths", time: line.time, deaths: deaths, depth: line.depth, moment: true });
      else if (line.kind !== "death") out.push(line);
    }
    return out;
  }

  function Finish(episode, present, depth) {
    present = present || {};
    if (present.quest || present.rare) present.group = null;
    const activities = [];
    for (const key in present) if (present[key]) activities.push(key);
    activities.sort((a, b) => RANK_OF[a] - RANK_OF[b]);

    const count = Timeline.Budget(episode.seconds)[0];
    const headline = [], named = {};
    for (let i = 0; i < Math.min(count, activities.length); i++) { headline[i] = activities[i]; named[activities[i]] = true; }

    const all = episode.all;
    all.sort(byTime);

    let lines = [];
    for (const child of all) {
      child.depth = (depth || 0) + 1;
      if (child.moment && !named[child.activity]) lines.push(child);
    }
    lines = Deaths(Climbs(lines));

    episode.activities = activities;
    episode.headline = headline;
    episode.named = named;
    episode.lines = lines;
    episode.hidden = all.length - lines.length;
    episode.depth = depth;
    return episode;
  }

  function RowItem(row) {
    const t = TypeOf(row);
    return { kind: "row", time: row.time, row: row, activity: t.activity, moment: (t.moment && t.moment(row)) || false };
  }

  function NewSession(session, guid) {
    const p = session.participants[guid];
    const episode = {
      kind: "session", time: session.startedAt, session: session,
      participant: p, seconds: (p && p.seconds) || 0,
      zones: Timeline.Unique((p && p.zones) || session.zones), rows: [], all: [], key: session,
    };
    const present = {};
    if (session.source === "group") present.group = true;
    if (p && p.quests && values(p.quests).length > 0) present.quest = true;
    for (const rare of values(p && p.rares)) {
      present.rare = true;
      episode.all.push({ kind: "rare", time: rare.time || session.startedAt, rare: rare, activity: "rare", moment: true });
    }
    for (const death of values(session.deathLog)) {
      if (death.guid === guid || death.guid === session.me) {
        episode.all.push({ kind: "death", time: death.time, death: death, moment: true });
      }
    }
    episode.present = present;
    return episode;
  }

  function AddToSession(episode, row) {
    if (row.type === "group_join") return;
    const item = RowItem(row);
    episode.rows.push(row);
    episode.all.push(item);
    if (item.activity) episode.present[item.activity] = true;
  }

  function NewExchange(run) {
    const episode = {
      kind: "exchange", time: run[run.length - 1].time, last: run[0].time,
      rows: [], all: [], zones: [], key: run[run.length - 1].row,
    };
    episode.seconds = episode.last - episode.time;
    const present = {}, seenZone = {};
    for (let i = run.length - 1; i >= 0; i--) {
      const item = run[i];
      episode.rows.push(item.row);
      episode.all.push(item);
      if (item.activity) present[item.activity] = true;
      const zone = item.row.zone;
      if (zone && !seenZone[zone]) { seenZone[zone] = true; episode.zones.push(zone); }
    }
    return Finish(episode, present);
  }

  function Fold(items) {
    const out = [];
    let run = [], seq = [];
    function Flush() {
      let done = 0;
      for (const r of run) if (r.activity) done++;
      if (done >= EXCHANGE_MIN) {
        const oldest = run[run.length - 1].time;
        const after = [];
        for (const item of seq) {
          if (item.kind !== "row") {
            if (item.time >= oldest) out.push(item); else after.push(item);
          }
        }
        out.push(NewExchange(run));
        for (const a of after) out.push(a);
      } else {
        for (const s of seq) out.push(s);
      }
      run = []; seq = [];
    }
    for (const item of items) {
      const prev = run[run.length - 1];
      if (item.kind === "row") {
        if (!(prev && Math.abs(prev.time - item.time) <= EXCHANGE_GAP)) Flush();
        run.push(item); seq.push(item);
      } else if (item.kind === "added" && prev) {
        seq.push(item);
      } else {
        Flush();
        out.push(item);
      }
    }
    Flush();
    return out;
  }

  // ---- Visits (TLN-4) ----------------------------------------------------
  const VISIT_SLACK = 10 * 60;
  function NewVisit(visit) {
    return { kind: "visit", time: visit.startedAt, visit: visit, key: visit,
      seconds: (visit.endedAt || SD.Now()) - visit.startedAt, all: [], moment: true };
  }
  function JustTheVisit(session, visit) {
    return session.startedAt >= visit.startedAt - VISIT_SLACK
      && (session.endedAt || SD.Now()) <= (visit.endedAt || SD.Now()) + VISIT_SLACK;
  }

  // ---- Matches -----------------------------------------------------------
  const MATCH_SLACK = VISIT_SLACK;
  function MatchEnd(m) { return m.endedAt || (m.state === "open" && SD.Now()) || m.startedAt; }
  function NewMatch(hit) {
    const m = hit.match;
    return { kind: "match", time: m.startedAt, match: m, row: hit.row, side: hit.side, key: m,
      seconds: m.duration || (MatchEnd(m) - m.startedAt), all: [], moment: true };
  }
  function MatchHost(order, m) {
    const from = m.startedAt, to = MatchEnd(m);
    for (const episode of order) {
      const s = episode.session;
      const sFrom = s.startedAt, sTo = s.endedAt || SD.Now();
      if (!episode.replaced && sFrom <= from + MATCH_SLACK && sTo >= to - MATCH_SLACK) {
        const just = Math.abs(sFrom - from) <= MATCH_SLACK && Math.abs(sTo - to) <= MATCH_SLACK;
        return [episode, just];
      }
    }
    return [null, false];
  }

  // ---- Notes (TLN-10) ----------------------------------------------------
  function Span(episode) {
    let from, to;
    if (episode.kind === "session") { from = episode.session.startedAt; to = episode.session.endedAt || SD.Now(); }
    else if (episode.kind === "visit") {
      from = episode.visit.startedAt; to = episode.visit.endedAt || SD.Now();
      const session = episode.replacing;
      if (session) { from = Math.min(from, session.startedAt); to = Math.max(to, session.endedAt || SD.Now()); }
    } else if (episode.kind === "match") {
      from = episode.match.startedAt; to = MatchEnd(episode.match);
      const session = episode.replacing;
      if (session) { from = Math.min(from, session.startedAt); to = Math.max(to, session.endedAt || SD.Now()); }
    } else if (episode.kind === "exchange") { from = episode.time; to = episode.last + EXCHANGE_GAP; }
    return [from, to];
  }
  function Runs(items, into) {
    for (const item of items) {
      if (Span(item)[0] != null) into.push(item);
      if (item.kind === "session") Runs(item.all, into);
    }
    return into;
  }
  function RunAt(runs, time) {
    let best = null, bestFrom = null;
    for (const run of runs) {
      const [from, to] = Span(run);
      if (from != null && time >= from && time <= to) {
        if (!best || from > bestFrom || (from === bestFrom && (run.depth || 0) > (best.depth || 0))) {
          best = run; bestFrom = from;
        }
      }
    }
    return best;
  }
  function Insert(items, item) {
    let at = items.length;
    for (let i = 0; i < items.length; i++) { if (items[i].time < item.time) { at = i; break; } }
    items.splice(at, 0, item);
  }
  function PlaceNotes(items, guid, asides) {
    const runs = Runs(items, []);
    for (const note of SD.Notes.For(guid)) {
      const run = RunAt(runs, note.time);
      if (run) { run.notes = run.notes || []; run.notes.push(note); }
      else Insert(items, { kind: "note", time: note.time, note: note });
    }
    for (const aside of asides) {
      const run = RunAt(runs, aside.time);
      if (run) { run.asides = run.asides || []; run.asides.push(aside); }
      else Insert(items, aside);
    }
  }

  // ---- Asides (feature cards laid on the timeline) ----------------------
  const asides = [];
  Timeline.RegisterAside = function (key, spec) { asides.push(Object.assign({ key: key, order: 100 }, spec)); };
  Timeline.Aside = function (key) { return asides.find((a) => a.key === key) || null; };
  function Asides(guid) {
    const out = [];
    for (const spec of asides.slice().sort((a, b) => a.order - b.order)) {
      for (const of of (spec.lines ? spec.lines(guid) || [] : [])) {
        if (of && typeof of.time === "number") out.push({ kind: "aside", time: of.time, aside: spec.key, of: of, order: spec.order, key: of.key || of });
      }
    }
    out.sort((a, b) => (a.time - b.time) || (a.order - b.order));
    return out;
  }

  // ---- The timeline ------------------------------------------------------
  Timeline.For = function (guid) {
    guid = SD.SafeGUID(guid);
    const entry = guid && SD.Diary.Get(guid);
    if (!entry) return [];

    const top = [], sessions = {}, order = [];

    for (const session of SD.Sessions.For(guid)) {
      const episode = NewSession(session, guid);
      sessions[session.id] = episode;
      order.push(episode);
    }

    const rows = SD.Interactions.For(guid) || [];
    for (const row of rows) {
      if (!TypeOf(row).hidden) {
        const episode = row.session && sessions[row.session];
        if (episode) AddToSession(episode, row);
        else top.push(RowItem(row));
      }
    }

    for (const visit of SD.Instances.For(guid)) {
      const episode = NewVisit(visit);
      let host = null;
      for (const id of values(visit.sessionIds)) host = host || sessions[id];
      if (host && JustTheVisit(host.session, visit)) {
        host.replaced = true;
        episode.replacing = host.session;
        for (const c of host.all) if (c.kind === "row") episode.all.push(c);
        top.push(Finish(episode, {}));
      } else if (host) {
        const kept = [], ended = visit.endedAt || SD.Now();
        for (const child of host.all) {
          const during = child.time >= visit.startedAt && child.time <= ended;
          if (child.kind === "row" && during) episode.all.push(child);
          else if (child.kind === "death" && during) host.runDeaths = (host.runDeaths || 0) + 1;
          else kept.push(child);
        }
        host.all = kept;
        host.all.push(Finish(episode, {}, 1));
      } else {
        top.push(Finish(episode, {}));
      }
    }

    for (const hit of SD.Matches.For(guid)) {
      const episode = NewMatch(hit);
      let host = null, just = false;
      if (hit.side !== "against") [host, just] = MatchHost(order, hit.match);
      if (host && just) {
        host.replaced = true;
        episode.replacing = host.session;
        for (const c of host.all) if (c.kind === "row") episode.all.push(c);
        top.push(Finish(episode, {}));
      } else if (host) {
        host.all.push(Finish(episode, {}, 1));
      } else {
        top.push(Finish(episode, {}));
      }
    }

    for (const episode of order) if (!episode.replaced) top.push(Finish(episode, episode.present));

    for (const stretch of SD.Sessions.AroundFor(guid)) {
      top.push({ kind: "around", time: stretch.start, around: stretch });
    }

    top.push({ kind: "added", time: entry.addedAt, entry: entry });

    const first = SD.JourneyRecap.FirstSightingOf(guid);
    if (first) top.push({ kind: "first", time: first.t, first: first });

    top.sort((a, b) => b.time - a.time);
    const out = Fold(top);
    PlaceNotes(out, guid, Asides(guid));
    return out;
  };

})(typeof window !== "undefined" ? window : this);
