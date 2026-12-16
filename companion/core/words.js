// The companion's core, part 4: the timeline's words -- a port of
// UI/Words/Timeline.lua. Pure functions over the items Timeline.For builds;
// SD.DescribeItem(item, guid) is what the page calls, returning
// { when, text, sub, icon, full } for a line.
//
// English only (a browser has no locale grammar), and the few live lookups a
// browser cannot do are stubbed in read.js (battleground rewording, the
// user's road); everything else reads as it does in the game.

(function (global) {
  "use strict";
  const SD = global.SD;
  const { Fmt, Plural, Format, values } = SD;
  const Characters = SD.Characters;
  const Timeline = SD.Timeline;
  const Tally = Timeline.Tally;

  // ---- small shared helpers ---------------------------------------------
  function Join(list, template) {
    let text = list[0];
    for (let i = 1; i < list.length; i++) text = Fmt(template || "%1$s, %2$s", text, list[i]);
    return text || "";
  }
  function Items(list) {
    const parts = [];
    for (const item of values(list)) {
      parts.push((item.count && item.count > 1) ? Fmt("%1$dx %2$s", item.count, item.link) : item.link);
    }
    return Join(parts);
  }
  function Quote(text, fallback) {
    if (!text) return fallback;
    return Fmt('%1$s: "%2$s"', fallback, text);
  }
  function Place(row, unplaced) {
    if (unplaced || !row.zone) return null;
    return SD.ZoneIn(row.mapID, row.zone);
  }

  // A creature as Your Diary names a killer ("a Sunscale Lashtail",
  // "Mor'Ladim"): a named rare keeps its name; ordinary creatures take an
  // article. A rough English stand-in for ns.UI.JourneyText.KillerName.
  function KillerName(info) {
    if (!info || !info.name) return null;
    const name = info.name;
    const rank = info.rank;
    if (rank === "rare" || rank === "rareelite" || rank === "worldboss" || /['’]/.test(name)) return name;
    const article = /^[aeiouAEIOU]/.test(name) ? "an " : "a ";
    return article + name;
  }
  function Foe(row) {
    const c = row.context || {};
    return KillerName({ name: c.name, rank: c.rank });
  }

  // Battleground rewording a browser cannot replay: a join reads plainly.
  function MatchAt() { return null; }
  function MatchOfFirst() { return null; }

  const MATCH_MAPS = { warsong: "Warsong Gulch", arathi: "Arathi Basin", alterac: "Alterac Valley" };
  function MatchName(m) {
    const map = SD.Matches.MAPS[m.map];
    if (map && MATCH_MAPS[map.key]) return MATCH_MAPS[map.key];
    if (m.mapName && m.mapName !== "") return m.mapName;
    return "A battleground";
  }
  function Battleground(m) {
    const named = SD.Matches.MAPS[m.map] || (m.mapName && m.mapName !== "");
    if (named) return Fmt("Fought together %s", SD.ZoneIn(null, MatchName(m)));
    return "Fought together in a battleground";
  }
  function Nth(n) { return n <= 10 ? Format.Nth(n, Format.NTH_MATCH) : Format.Ordinal(n); }

  // ---- places ------------------------------------------------------------
  function Places(zones, role) {
    const named = Timeline.Unique(zones);
    if (named.length === 0) return [null, 0];
    let first = named[0];
    if (role) first = SD.ZoneIn(null, first, role(named.length));
    if (named.length === 1) return [first, 1];
    if (named.length === 2) return [Fmt("%1$s and %2$s", first, named[1]), 2];
    return [Fmt("%s and around", first), named.length];
  }
  const Through = (count) => (count === 2 ? "through" : "in");
  const Around = () => "around";

  function IsEpisode(item) { return item != null && item.all != null; }

  // ---- deaths ------------------------------------------------------------
  const ENVIRONMENT = { falling: "falling", drowning: "drowning", fatigue: "fatigue", fire: "fire", lava: "lava", slime: "slime" };
  const DIED = {
    theirs: {
      plain: { alone: "%s died", there: "%s died there", near: "%1$s died %2$s" },
      env: { alone: "%1$s died (%2$s)", there: "%1$s died (%2$s) there", near: "%1$s died (%2$s) %3$s" },
      to: { alone: "%1$s died to %2$s", there: "%1$s died to %2$s there", near: "%1$s died to %2$s %3$s" },
      probably: { alone: "%1$s died, probably to %2$s", there: "%1$s died, probably to %2$s there", near: "%1$s died, probably to %2$s %3$s" },
      own: { alone: "%1$s died to their own %2$s", there: "%1$s died to their own %2$s there", near: "%1$s died to their own %2$s %3$s" },
      hand: { alone: "%s died to their own handiwork", there: "%s died to their own handiwork there", near: "%1$s died to their own handiwork %2$s" },
    },
    you: {
      plain: { alone: "{You} died", there: "{You} died there", near: "{You} died %s" },
      env: { alone: "{You} died (%s)", there: "{You} died (%s) there", near: "{You} died (%1$s) %2$s" },
      to: { alone: "{You} died to %s", there: "{You} died to %s there", near: "{You} died to %1$s %2$s" },
      probably: { alone: "{You} died, probably to %s", there: "{You} died, probably to %s there", near: "{You} died, probably to %1$s %2$s" },
      own: { alone: "{You} died to {your} own %s", there: "{You} died to {your} own %s there", near: "{You} died to {your} own %1$s %2$s" },
      hand: { alone: "{You} died to {your} own handiwork", there: "{You} died to {your} own handiwork there", near: "{You} died to {your} own handiwork %s" },
    },
  };

  function DeathText(death, guid, there) {
    let how = "plain", what = null;
    const killer = death.killer;
    const name = killer && (killer.player && killer.guid && Characters.FullName(killer.guid) || killer.name);
    if (killer && killer.self) {
      if (killer.spell && killer.spell !== "") { how = "own"; what = killer.spell; }
      else how = "hand";
    } else if (killer && killer.environment && !name) {
      const env = String(killer.environment).toLowerCase();
      how = "env"; what = ENVIRONMENT[env] || env;
    } else if (name) {
      what = killer.spell ? Fmt("%1$s's %2$s", name, killer.spell) : name;
      if ((killer.attackers || 0) > 1) {
        what = Plural(killer.attackers, "%1$s (%2$d attacker)|%1$s (%2$d attackers)", what, killer.attackers);
      }
      how = killer.source === "recap" ? "to" : "probably";
    }
    let sub = death.subZone;
    if (sub === "" || sub === death.zone) sub = null;
    const place = sub || death.zone;
    let where = "alone", zone = null;
    if (there && place) where = "there";
    else if (place) { where = "near"; zone = SD.ZoneIn(null, place, "near"); }

    const values2 = [];
    const theirs = death.guid === guid;
    if (theirs) values2.push(Characters.Name(guid) || "They");
    if (what) values2.push(what);
    if (zone) values2.push(zone);
    let template = DIED[theirs ? "theirs" : "you"][how][where];
    if (!theirs) template = Format.You(death.guid, template);
    return Fmt(template, ...values2);
  }

  // ---- rares -------------------------------------------------------------
  function RareNames(rares, max) {
    const names = [];
    for (let i = 0; i < rares.length; i++) names[i] = rares[i].name || "a rare";
    return Format.List(names, max ? { max: max } : undefined) || "";
  }
  function Rares(episode) {
    const kills = (episode.participant && episode.participant.rares) || [];
    const rares = [], seen = {};
    const arr = values(kills);
    for (let i = 0; i < arr.length; i++) {
      const kill = arr[i];
      const key = kill.npcID || kill.name || i;
      if (!seen[key]) { seen[key] = true; rares.push(kill); }
    }
    return rares;
  }

  // ---- episode headline (generic, from activities) ----------------------
  const LEAD = { quest: "Quested together", rare: "Hunted together", group: "Grouped", trade: "Traded", chat: "Chatted", other: "Crossed paths" };
  const EXTRA = {
    quest: "quested together", group: "grouped", trade: "traded", chat: "chatted", other: "crossed paths",
    rare: (episode) => Fmt("killed %s", RareNames(Rares(episode), 1)),
  };
  const ACTIVITY_ICON = { quest: "together", rare: "rare", group: "together", trade: "trade", chat: "talk", other: "talk" };

  function Headline(episode, activities) {
    activities = activities || [];
    const lead = LEAD[activities[0]] || "Together";
    const timed = episode.kind === "session" || episode.seconds >= 60;
    const [places] = Places(episode.zones, Through);
    let text;
    if (timed && places) text = Fmt("%1$s for %2$s %3$s", lead, Format.Duration(episode.seconds), places);
    else if (timed) text = Fmt("%1$s for %2$s", lead, Format.Duration(episode.seconds));
    else if (places) text = Fmt("%1$s %2$s", lead, places);
    else text = lead;
    const clauses = [text];
    for (let i = 1; i < activities.length; i++) {
      const extra = EXTRA[activities[i]];
      clauses.push(typeof extra === "function" ? extra(episode) : extra);
    }
    return Format.List(clauses, { oxford: true });
  }

  // ---- a together session's strongest story -----------------------------
  const SHORT = 15 * 60, SECOND = 60 * 60;
  const ROUGH = 3, ROUGH_PAIR = 2, ROUGH_GAP = 10 * 60;
  const SETTLED = 0.60;
  const CAPITALS = { "Stormwind City": true, "Orgrimmar": true, "Ironforge": true, "Thunder Bluff": true, "Darnassus": true, "Undercity": true };
  const TRAM = "Deeprun Tram";
  function IsCity(name) {
    if (name === TRAM || CAPITALS[name]) return true;
    const cities = (SD.db && SD.db.settings && SD.db.settings.cities) || {};
    return !!cities[name];
  }
  function Curly(text) { return String(text).replace(/'/g, "’"); }
  const Times = Format.Times;
  function Pick(list, seed) { return list[(seed || 0) % list.length]; }

  function DeathsOf(episode, guid) {
    let mine = 0, theirs = 0; const times = [];
    let logged = false;
    for (const child of episode.all) {
      if (child.kind === "death") {
        logged = true;
        if (child.death.guid === guid) theirs++; else mine++;
        times.push(child.time);
      }
    }
    const session = episode.session;
    if (!logged && session && session.deaths) {
      mine = Math.max(0, (session.deaths[session.me] || 0) - (episode.runDeaths || 0));
      theirs = session.deaths[guid] || 0;
    }
    times.sort((a, b) => a - b);
    let close = false;
    for (let i = 1; i < times.length; i++) if (times[i] - times[i - 1] <= ROUGH_GAP) close = true;
    return [mine, theirs, close];
  }

  function Where(episode) {
    const z = Timeline.Zones(episode.session, episode.zones, episode.participant);
    const where = { zones: z, names: [] };
    const list = z.zones;
    if (list.length === 0) return where;
    where.top = list[0].name;
    where.share = (list.length === 1) ? 1 : 0;
    let city = true;
    for (const zone of list) if (!IsCity(zone.name)) city = false;
    where.city = city;
    for (let i = 0; i < Math.min(2, list.length); i++) where.names[i] = list[i].name;
    where.count = list.length;
    return where;
  }
  function In(where) {
    if (!where.top) return null;
    if (where.count === 1 || where.share >= SETTLED) return SD.ZoneIn(null, where.top);
    const first = SD.ZoneIn(null, where.names[0]);
    if (where.count === 2) return Fmt("%1$s and %2$s", first, where.names[1]);
    return Fmt("%s and around", first);
  }
  function WithIn(text, where) {
    const place = In(where);
    return place ? Fmt("%1$s %2$s", text, place) : text;
  }

  function RunWords(runs) {
    let dungeons = 0, raids = 0;
    for (const run of runs) { if (run.raid) raids++; else dungeons++; }
    if (runs.length >= 3) {
      const ran = Plural(dungeons, "%d dungeon|%d dungeons");
      if (raids === 0) return Fmt("ran %s", ran);
      if (dungeons === 0) return Fmt("raided %s", Times(raids));
      return Fmt("ran %1$s and %2$s", ran, Plural(raids, "%d raid|%d raids"));
    }
    const first = runs[0], second = runs[1];
    if (!second) return Fmt(first.raid ? "raided %s" : "ran %s", first.name);
    if (first.raid !== second.raid) return Fmt(first.raid ? "raided %1$s and ran %2$s" : "ran %1$s and raided %2$s", first.name, second.name);
    if (first.name === second.name) return Fmt(first.raid ? "raided %s twice" : "ran %s twice", first.name);
    return Fmt(first.raid ? "raided %1$s and %2$s" : "ran %1$s and %2$s", first.name, second.name);
  }
  function capital(text) { return text.charAt(0).toUpperCase() + text.slice(1); }

  function RunStory(episode) {
    const runs = [];
    for (const child of episode.all) {
      if (child.kind === "visit" && child.visit) {
        runs.push({ name: child.visit.name || "a dungeon", time: child.time || 0, raid: child.visit.instanceType === "raid" });
      }
    }
    if (runs.length === 0) return null;
    runs.sort((a, b) => a.time - b.time);
    const words = RunWords(runs);
    return { said: "dungeon", placed: true, words: words, lead: [capital(Fmt("%s together", words))], tail: words };
  }

  function LevelWords(me, name, lead, theirs, mine) {
    const You = (template, ...a) => Fmt(Format.You(me, template), ...a);
    if (theirs && mine) {
      if (theirs === mine) return { said: "level", lead: [Fmt("Reached lv %d together", mine)], tail: You("{you} both reached lv %d", mine) };
      return { said: "level", lead: [You("{You} reached lv %1$d, %2$s lv %3$d", mine, name, theirs)], tail: You("{you} reached lv %1$d, %2$s lv %3$d", mine, name, theirs) };
    }
    if (theirs) {
      return { said: "level", lead: [You("%1$s reached lv %2$d at {your} side", name, theirs), You("%1$s reached lv %2$d with {you}", name, theirs)], tail: Fmt("%1$s reached lv %2$d", name, theirs) };
    }
    const withT = lead === "quest" ? "{You} reached lv %1$d while questing with %2$s" : "{You} reached lv %1$d with %2$s";
    return { said: "level", lead: [You(withT, mine, name)], tail: You("{you} reached lv %d", mine) };
  }
  function LevelStory(episode, guid, name, lead) {
    const session = episode.session, p = episode.participant;
    const theirs = p && p.levelStart && p.levelEnd && p.levelEnd > p.levelStart && p.levelEnd;
    const mine = session.myLevelStart && session.myLevelEnd && session.myLevelEnd > session.myLevelStart && session.myLevelEnd;
    if (!(theirs || mine)) return null;
    const story = LevelWords(session.me, name, lead, theirs, mine);
    story.said = "level"; story.over = true;
    return story;
  }

  function RoughStory(episode, guid, name) {
    const [mine, theirs, close] = DeathsOf(episode, guid);
    const total = mine + theirs;
    if (!(total >= ROUGH || (total >= ROUGH_PAIR && close))) return null;
    const me = episode.session.me;
    const You = (template, ...a) => Fmt(Format.You(me, template), ...a);
    let lead;
    if (theirs === 0) lead = [You("{You} died %1$s with %2$s close by", Times(mine), name)];
    else if (mine === 0) lead = [You("%1$s died %2$s at {your} side", name, Times(theirs)), You("%1$s died %2$s with {you} close by", name, Times(theirs))];
    else {
      lead = [You("{You} and %1$s died %2$s between you", name, Times(total))];
      if (total >= ROUGH) lead[1] = You("%1$d deaths between {you} and %2$s", total, name);
    }
    return { said: "deaths", lead: lead, over: true };
  }
  function RareStory(episode) {
    const rares = Rares(episode);
    if (rares.length === 0) return null;
    const names = [];
    for (let i = 0; i < Math.min(2, rares.length); i++) names[i] = Curly(rares[i].name || "a rare");
    const hunted = names[1] ? Fmt("%1$s and %2$s", names[0], names[1]) : names[0];
    return { said: "rare", lead: [Fmt("Hunted %s together", hunted)], over: true };
  }
  function PlaceStory(episode, where, lead) {
    const verb = LEAD[lead] || "Together";
    if (where.city && where.top) {
      const only = where.top === TRAM && where.count === 1;
      let place = only ? "on the Deeprun Tram" : SD.ZoneIn(null, where.top === TRAM ? where.names[0] : where.top);
      return { lead: [Fmt("Kept company %s", place), Fmt("Kept each other company %s", place)], placed: true };
    }
    if (where.top && where.share >= SETTLED) {
      return { lead: [Fmt("%1$s %2$s", verb, SD.ZoneIn(null, where.top))], placed: true };
    }
    return { lead: [WithIn(verb, where)], placed: true };
  }

  function SessionHeadline(episode, guid) {
    const seed = (episode.session && episode.session.id) || 0;
    const name = (guid && Characters.Name(guid)) || "They";
    const lead = episode.activities && episode.activities[0];
    const where = Where(episode);
    const said = {};
    let strong = RunStory(episode) || LevelStory(episode, guid, name, lead);
    let story;
    if (strong && episode.seconds < SECOND) { story = strong; strong = null; }
    else story = RoughStory(episode, guid, name) || RareStory(episode) || PlaceStory(episode, where, lead);

    let text = Pick(story.lead, seed);
    if (story.said) said[story.said] = true;
    if (!story.placed) text = WithIn(text, where);
    if (episode.seconds >= SHORT) {
      if (story.words) text = Fmt("Together for %1$s; %2$s", Format.Duration(episode.seconds), story.words);
      else text = Fmt(story.over ? "%1$s over %2$s" : "%1$s for %2$s", text, Format.Duration(episode.seconds));
    }
    if (strong) { text = Fmt("%1$s; %2$s", text, strong.tail); said[strong.said] = true; }
    return [text, said];
  }

  // ---- visits / matches --------------------------------------------------
  function OtherMembers(visit, guid) {
    const others = [];
    for (const member of values(visit.members)) {
      if (member.guid !== guid && member.guid !== SD.ownGUID && member.guid !== visit.me) others.push(member);
    }
    return others;
  }
  const MEMBERS = { max: 3, shown: 2, more: Format.OTHERS };
  function Members(visit, guid) {
    const names = [];
    for (const member of OtherMembers(visit, guid)) names.push(member.first || "someone");
    const list = Format.List(names, MEMBERS);
    return list ? Fmt("with %s", list) : null;
  }

  const DEATHS = "%d death|%d deaths";
  const TRADES = "%d trade|%d trades";

  function VisitText(episode, guid) {
    const visit = episode.visit;
    let text = Fmt("%1$s, %2$s", visit.name || "An instance", Format.Duration(episode.seconds));
    if (visit.difficulty && visit.difficulty !== "Normal") text = Fmt("%1$s (%2$s)", text, visit.difficulty);
    const bosses = values(visit.bossesKilled);
    if (visit.bossTotal) text = Fmt("%1$s, %2$s", text, Plural(visit.bossTotal, "%1$d of %2$d boss|%1$d of %2$d bosses", bosses.length, visit.bossTotal));
    else if (bosses.length > 0) text = Fmt("%1$s, %2$s", text, Plural(bosses.length, "%d boss|%d bosses"));
    const facts = [];
    if ((visit.deaths || 0) > 0) facts.push(Plural(visit.deaths, DEATHS));
    const wipes = SD.DungeonRun.Wipes(visit);
    if (wipes > 0) facts.push(Plural(wipes, "%d wipe|%d wipes"));
    const m = Members(visit, guid); if (m) facts.push(m);
    if (bosses.length > 0) facts.push(Fmt("killed %s", Format.List(bosses)));
    return [text, facts];
  }

  const MATCH_SIDE = { with: "%s, on {your} side", against: "%s, against {you}" };
  const MATCH_AGAIN = { with: "{your} %s match together", against: "{your} %s match against them" };
  function MatchText(episode, guid) {
    const m = episode.match, row = episode.row || {};
    const side = MATCH_SIDE[episode.side];
    let text = side ? Fmt(Format.You(m.me, side), MatchName(m)) : MatchName(m);
    const facts = [];
    const won = SD.Matches.Won(m);
    if (m.state === "left") facts.push(Format.You(m.me, "{you} left before the end"));
    else if (won === true) facts.push(Format.You(m.me, "{you} won"));
    else if (won === false) facts.push(Format.You(m.me, "{you} lost"));
    const n = episode.side ? SD.Matches.Meetings(guid, m, episode.side) : 0;
    if (n > 1) facts.push(Fmt(Format.You(m.me, episode.side === "with" ? MATCH_AGAIN.with : MATCH_AGAIN.against), Nth(n)));
    if (m.state !== "open" && (episode.seconds || 0) >= 60) facts.push(Format.Duration(episode.seconds));
    if ((row.kb || 0) > 0) facts.push(Plural(row.kb, "%d killing blow|%d killing blows"));
    if (m.state === "open") facts.push("still going");
    return [text, facts];
  }

  function TradeFact(t) {
    const parts = [];
    if (t.given.length > 0) parts.push(Fmt("gave %s", Items(t.given)));
    if (t.moneyGiven > 0) parts.push(Fmt("gave %s", Format.Money(t.moneyGiven)));
    if (t.received.length > 0) parts.push(Fmt("got %s", Items(t.received)));
    if (t.moneyReceived > 0) parts.push(Fmt("got %s", Format.Money(t.moneyReceived)));
    if (parts.length === 0) return t.trades > 1 ? Plural(t.trades, TRADES) : null;
    const text = Join(parts, "%1$s; %2$s");
    return t.trades > 1 ? Plural(t.trades, "%1$d trade: %2$s|%1$d trades: %2$s", t.trades, text) : text;
  }
  function QuestFact(quests) {
    quests = values(quests);
    return quests.length > 0 ? Plural(quests.length, "%d quest|%d quests") : null;
  }

  function Facts(episode, guid, said) {
    said = said || {};
    const t = Tally(episode);
    const p = episode.participant;
    const named = episode.named || {};
    const facts = [];
    const Add = (f) => { if (f) facts.push(f); };

    if (named.quest && p) Add(QuestFact(p.quests || []));
    if (named.rare && !said.rare && Rares(episode).length > 0) Add(Fmt("killed %s", RareNames(Rares(episode))));
    if (!said.level && p && p.levelStart && p.levelEnd && p.levelEnd > p.levelStart) {
      Add(Fmt("%1$s reached lv %2$d", (guid && Characters.Name(guid)) || "They", p.levelEnd));
    }
    if (named.trade) Add(TradeFact(t));
    else if (t.chatterTrades > 0) Add(Plural(t.chatterTrades, TRADES));

    const session = episode.session;
    if (session && !said.deaths && session.deaths) {
      let deaths = (session.deaths[guid] || 0) + (session.deaths[session.me] || 0) - (episode.runDeaths || 0);
      for (const c of episode.all) if (c.kind === "death") deaths--;
      if (deaths > 0) Add(Plural(deaths, DEATHS));
    }

    let dungeons = 0, raids = 0;
    for (const child of episode.all) {
      if (child.kind === "visit" && !said.dungeon) {
        if (child.visit.instanceType === "raid") raids++; else dungeons++;
      }
    }
    if (dungeons > 0) Add(Plural(dungeons, "%d dungeon|%d dungeons"));
    if (raids > 0) Add(Plural(raids, "%d raid|%d raids"));

    if (t.chat >= 3) Add(Plural(t.chat, "%d message|%d messages"));
    if (t.other > 0) Add(Plural(t.other, "%d other interaction|%d other interactions"));
    return facts;
  }

  function EpisodeText(episode, guid) {
    let visitText = null, facts, sessionText = null, said;
    if (episode.kind === "visit") {
      [visitText, facts] = VisitText(episode, guid);
      for (const f of Facts(episode, guid)) facts.push(f);
    } else if (episode.kind === "match") {
      [visitText, facts] = MatchText(episode, guid);
      for (const f of Facts(episode, guid)) facts.push(f);
    } else if (episode.kind === "session" && episode.session) {
      [sessionText, said] = SessionHeadline(episode, guid);
      facts = Facts(episode, guid, said);
    } else {
      facts = Facts(episode, guid);
    }
    const budget = Timeline.Budget(episode.seconds)[1];
    const shown = facts.slice(0, budget);
    if (episode.session && !episode.session.endedAt) { shown.push("still going"); facts.push("still going"); }

    const text = visitText || sessionText || Headline(episode, episode.headline);
    const sub = shown.length > 0 ? shown.join(", ") : null;
    let full = visitText || sessionText || Headline(episode, episode.activities);
    if (facts.length > 0) full = full + "\n" + facts.join("\n");

    const icon = (episode.kind === "session" && "together") || (episode.kind === "visit" && "dungeon")
      || (episode.kind === "match" && "match") || ACTIVITY_ICON[episode.headline[0]] || "talk";
    return [text, sub, icon, full];
  }

  function DescribeNote(note, guid) {
    const text = note.text.replace(/\s*\n\s*/g, " ");
    const full = [note.text];
    const others = [];
    for (const other of SD.Notes.Others(note, guid)) others.push(Characters.FullName(other) || "someone");
    if (others.length > 0) full.push(Fmt("Also about %s.", Format.List(others)));
    const clock = Format.Clock(note.time);
    full.push(note.zone ? Fmt("Written at %1$s %2$s.", clock, SD.ZoneIn(note.mapID, note.zone)) : Fmt("Written at %s.", clock));
    return [text, full.join("\n")];
  }
  function DescribeAside(item, guid) {
    const spec = Timeline.Aside(item.aside);
    if (!spec) return ["", null, null];
    let text, sub;
    if (spec.describe) [text, sub] = spec.describe(item.of, guid);
    const tip = (spec.tip && spec.tip(item.of, guid)) || [[text || ""]];
    return [text || "", sub, tip];
  }

  // ---- the entry point ---------------------------------------------------
  SD.DescribeItem = function (item, guid) {
    const when = Format.HM(item.time);

    if (IsEpisode(item)) {
      const [text, sub, icon, full] = EpisodeText(item, guid);
      return { when, text, sub, icon, full };
    }
    if (item.kind === "climb") {
      const ups = item.ups;
      const first = ups[0].row.context || {}, last = ups[ups.length - 1].row.context || {};
      const from = first.from != null ? first.from : ((first.level || 1) - 1), to = last.level != null ? last.level : "?";
      const name = guid && Characters.Name(guid);
      const text = name ? Fmt("%1$s went from level %2$s to %3$s", name, from, to) : Fmt("Went from level %1$s to %2$s", from, to);
      const full = [text];
      for (const up of ups) full.push(Fmt("%1$s  level %2$s", Format.HM(up.time), String((up.row.context && up.row.context.level) || "?")));
      return { when, text, sub: null, icon: "levelup", full: full.join("\n") };
    }
    if (item.kind === "deaths") {
      let mine = 0, theirs = 0, me = null;
      const full = [];
      for (const d of item.deaths) {
        if (d.death.guid === guid) theirs++; else { mine++; me = d.death.guid; }
        full.push(Format.HM(d.time) + "  " + DeathText(d.death, guid));
      }
      const parts = [];
      if (mine > 0) parts.push(Fmt(Format.You(me, "{You} died %s"), Times(mine)));
      if (theirs > 0) {
        const name = Characters.Name(guid) || "They";
        parts.push(Fmt(mine > 0 ? "%1$s %2$s" : "%1$s died %2$s", name, Times(theirs)));
      }
      const text = Join(parts);
      full.unshift(text);
      return { when, text, sub: null, icon: "death", full: full.join("\n") };
    }
    if (item.kind === "rare") return { when, text: Fmt("Killed %s", item.rare.name || "a rare"), sub: null, icon: "rare" };
    if (item.kind === "death") {
      return { when, text: DeathText(item.death, guid, item.there), sub: null, icon: "death", full: item.there ? DeathText(item.death, guid) : null };
    }
    if (item.kind === "around") {
      const stretch = item.around;
      const [places] = Places(stretch.zones, Around);
      const seconds = stretch.last - stretch.start;
      const long = seconds >= 60 && Format.Duration(seconds);
      let text;
      if (places && long) text = Fmt("Seen %1$s for %2$s", places, long);
      else if (places) text = Fmt("Seen %s", places);
      else if (long) text = Fmt("Seen around for %s", long);
      else text = "Seen around";
      return { when, text, sub: null, icon: "around" };
    }
    if (item.kind === "note") {
      const [text, full] = DescribeNote(item.note, guid);
      return { when, text, sub: null, icon: "note", full };
    }
    if (item.kind === "aside") {
      const [text, sub] = DescribeAside(item, guid);
      const spec = Timeline.Aside(item.aside);
      return { when, text, sub, icon: (spec && spec.art) || null };
    }
    if (item.kind === "first") {
      const first = item.first;
      const zone = first.mapID && SD.MapName(first.mapID) || first.zone || null;
      let sub = first.subZone || null;
      if (sub === "" || sub === zone) sub = null;
      const place = sub ? SD.ZoneIn(null, sub, "at") : (zone ? SD.ZoneIn(first.mapID, zone, "at") : null);
      let text;
      if (sub && zone && first.level) text = Fmt("First seen %1$s, %2$s, level %3$s", place, zone, first.level);
      else if (sub && zone) text = Fmt("First seen %1$s, %2$s", place, zone);
      else if (place && first.level) text = Fmt("First seen %1$s, level %2$s", place, first.level);
      else if (place) text = Fmt("First seen %s", place);
      else if (first.level) text = Fmt("First seen, level %s", first.level);
      else text = "First seen";
      return { when, text, sub: null, icon: "added" };
    }
    if (item.kind === "added") {
      const context = item.entry.addedContext;
      const zone = context && context.zone;
      return { when, text: zone ? Fmt("Added to the diary %s", SD.ZoneIn(context.mapID, zone)) : "Added to the diary", sub: null, icon: "added" };
    }

    const kind = SD.Rows.Get(item.row.type);
    return { when, text: (kind.text && kind.text(item.row, guid)) || item.row.type, sub: null, icon: kind.icon };
  };

  // Exposed for the kinds file and the page.
  SD.TimelineText = {
    IsEpisode, OtherMembers, DescribeNote, DescribeAside,
    Items, Quote, Place, Join, Foe, MatchName, Nth, Battleground, MatchAt, MatchOfFirst,
  };
  SD.ROW_TEXT = { Join, Items, Quote, Place, Foe };

})(typeof window !== "undefined" ? window : this);
