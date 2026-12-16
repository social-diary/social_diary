// The companion's core, part 1: the namespace, the small helpers the rest
// lean on, text formatting (the mirror of UI/Words/Format.lua) and the row
// kind registry (Core/Rows.lua). Everything hangs off a single global `SD`,
// the way the addon hangs off its `ns`.
//
// Pure browser JavaScript, no build step and no dependencies -- loaded as
// plain <script>s in order (see index.html). This file first.

(function (global) {
  "use strict";

  const SD = global.SD || (global.SD = {});

  // The loaded diary (the account-wide `shared` table, Core/DB.lua's DIARY)
  // and the account's own-character records (SocialDiaryDB.own). Set by the
  // loader (app.js) once a file is parsed; every reader goes through these.
  SD.db = null;
  SD.own = null;
  // The companion shows an account-wide diary with no one "playing", so a
  // record's "you" is named by the character that wrote it (Format.You).
  SD.diaryShared = true;
  SD.ownGUID = null;

  SD.DAY = 24 * 60 * 60;

  // Server epoch "now". The browser's clock is close enough to the realm's
  // for "today"/"yesterday" and the length of a session still open.
  SD.Now = function () { return Math.floor(Date.now() / 1000); };

  SD.SafeGUID = function (guid) {
    return (typeof guid === "string" && guid !== "") ? guid : null;
  };

  SD.CountKeys = function (t) {
    let n = 0;
    for (const _ in (t || {})) n++;
    return n;
  };

  // A Lua table saved as an array, a map, or empty -- normalise to an array
  // of values in a stable order (numeric keys first, by key).
  SD.values = function (t) {
    if (Array.isArray(t)) return t.slice();
    if (!t || typeof t !== "object") return [];
    const keys = Object.keys(t);
    keys.sort((a, b) => {
      const na = Number(a), nb = Number(b);
      if (!isNaN(na) && !isNaN(nb)) return na - nb;
      return a < b ? -1 : a > b ? 1 : 0;
    });
    return keys.map((k) => t[k]);
  };

  SD.esc = function (s) {
    return String(s == null ? "" : s).replace(/[&<>"]/g, (c) =>
      ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" }[c]));
  };

  // ---- Fmt / Plural (the mirror of ns.Fmt and ns.Plural) ----------------
  //
  // Templates carry a "##..." disambiguation suffix the game strips before
  // showing; positional "%1$s"/"%2$d" or sequential "%s"/"%d" are filled
  // from the arguments. Good enough for every template the timeline uses.

  function strip(template) {
    const i = template.indexOf("##");
    return i === -1 ? template : template.slice(0, i);
  }

  function Fmt(template, ...args) {
    let t = strip(template);
    // positional first
    t = t.replace(/%(\d+)\$([sd])/g, (_, n, kind) => {
      const v = args[Number(n) - 1];
      return v == null ? "" : String(v);
    });
    // then sequential
    let i = 0;
    t = t.replace(/%[sd]/g, () => {
      const v = args[i++];
      return v == null ? "" : String(v);
    });
    return t.replace(/%%/g, "%");
  }
  SD.Fmt = Fmt;

  // The key is "singular|plural"; `n` chooses. Extra args fill the chosen
  // form; with none, `n` itself fills it (so "%d deaths" just works).
  function Plural(n, key, ...args) {
    const forms = strip(key).split("|");
    const form = n === 1 ? forms[0] : (forms[1] || forms[0]);
    return args.length ? Fmt(form, ...args) : Fmt(form, n);
  }
  SD.Plural = Plural;

  // ---- Characters & places ----------------------------------------------

  // A character's stored record (observed), under the diary's `characters`.
  SD.charRec = function (guid) {
    return (SD.db && SD.db.characters && SD.db.characters[guid]) || null;
  };
  SD.ownRec = function (guid) {
    return (SD.own && SD.own[guid]) || null;
  };
  SD.diaryEntry = function (guid) {
    return (SD.db && SD.db.diary && SD.db.diary[guid]) || null;
  };

  function join(first, surname) {
    return [first, surname].filter(Boolean).join(" ").trim();
  }
  SD.joinName = join;

  const Characters = {};
  SD.Characters = Characters;

  // The last-known name history entry for a stored character.
  function lastName(rec) {
    if (rec && Array.isArray(rec.names) && rec.names.length) {
      return rec.names[rec.names.length - 1];
    }
    return rec || null;
  }

  // A full name: own record first, then the diary entry's snapshot, then the
  // observed character's name history, else the GUID.
  Characters.FullName = function (guid) {
    guid = SD.SafeGUID(guid);
    if (!guid) return null;
    const o = SD.ownRec(guid);
    let n = o && join(o.first, o.surname);
    if (n) return n;
    const c = SD.charRec(guid);
    const last = lastName(c);
    if (last) {
      n = join(last.first, last.surname);
      if (n) return n;
    }
    if (c) { n = join(c.first, c.surname); if (n) return n; }
    return guid;
  };

  // The first name alone, for the hand-written "you" and party lists.
  Characters.Name = function (guid) {
    guid = SD.SafeGUID(guid);
    if (!guid) return null;
    const o = SD.ownRec(guid);
    if (o && o.first) return o.first;
    const last = lastName(SD.charRec(guid));
    if (last && last.first) return last.first;
    const full = Characters.FullName(guid);
    return full ? full.split(" ")[0] : null;
  };

  Characters.Get = function (guid) {
    return SD.charRec(guid);
  };

  // A map name. Rows and sessions store zone names directly, so a numeric
  // mapID is rarely the only thing to hand; when it is, there is no atlas in
  // the browser, so the caller's stored name stands.
  SD.MapName = function (mapID) { return null; };

  // "in Hillsbrad Foothills" and the other prepositional phrases a "##zone"
  // template takes (ns.ZoneIn). English only; a locale's own is lost outside
  // the game, which is the price of reading the diary in a browser.
  const PREP = {
    "in": "in", "through": "through", "at": "at", "from": "from",
    "to": "to", "near": "near", "on": "on",
  };
  SD.ZoneIn = function (mapID, zone, role) {
    const name = zone || (mapID && SD.MapName(mapID)) || null;
    if (!name) return null;
    const prep = PREP[role || "in"] || "in";
    return prep + " " + name;
  };

  // ---- Format (UI/Words/Format.lua) -------------------------------------

  const MONTHS = ["January", "February", "March", "April", "May", "June", "July",
    "August", "September", "October", "November", "December"];
  const MONTHS_SHORT = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul",
    "Aug", "Sep", "Oct", "Nov", "Dec"];
  const WEEKDAYS = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"];

  function D(time) { return new Date(Number(time) * 1000); }
  function pad2(n) { return (n < 10 ? "0" : "") + n; }

  const Format = {};
  SD.Format = Format;

  Format.Month = (t) => MONTHS[D(t).getMonth()];
  Format.MonthShort = (t) => MONTHS_SHORT[D(t).getMonth()];
  Format.Weekday = (t) => WEEKDAYS[D(t).getDay()];

  function ordinal(n) {
    const tail = n % 100;
    if (tail >= 11 && tail <= 13) return n + "th";
    const last = n % 10;
    return n + (last === 1 ? "st" : last === 2 ? "nd" : last === 3 ? "rd" : "th");
  }
  Format.Ordinal = ordinal;
  Format.Day = (n) => String(n);

  Format.Clock = (t) => { const d = D(t); return pad2(d.getHours()) + ":" + pad2(d.getMinutes()); };
  Format.HM = Format.Clock;

  Format.Decimal = (n, places) => Number(n).toFixed(places == null ? 1 : places);

  Format.ShortDate = function (time, withYear) {
    const d = D(time);
    const day = Format.Day(d.getDate());
    if (withYear) return day + " " + Format.MonthShort(time) + " " + d.getFullYear();
    return day + " " + Format.MonthShort(time);
  };

  Format.Duration = function (seconds) {
    const minutes = Math.floor((seconds || 0) / 60);
    if (minutes < 60) return Fmt("%d min", minutes);
    const hours = Math.floor(minutes / 60);
    const rest = minutes % 60;
    if (rest === 0) return Fmt("%d h", hours);
    return Fmt("%d h %d min", hours, rest);
  };

  function sameDay(a, b) {
    const da = D(a), db = D(b);
    return da.getFullYear() === db.getFullYear() && da.getMonth() === db.getMonth()
      && da.getDate() === db.getDate();
  }
  function daysBack(time, now) {
    if (sameDay(time, now)) return 0;
    if (sameDay(time, now - SD.DAY)) return 1;
    return null;
  }

  Format.Ago = function (time, now) {
    if (!time) return "never";
    now = now || SD.Now();
    const days = Math.floor((now - time) / SD.DAY);
    if (days < 1) return "today";
    if (days < 2) return "yesterday";
    if (days < 14) return Plural(days, "%d day ago|%d days ago");
    if (days < 60) return Plural(Math.floor(days / 7), "%d week ago|%d weeks ago");
    return Format.ShortDate(time, true);
  };

  function commas(names, last) {
    let text = names[0];
    for (let i = 1; i < last; i++) text = Fmt("%1$s, %2$s", text, names[i]);
    return text;
  }
  Format.MORE = "%1$s and %2$d more|%1$s and %2$d more";
  Format.OTHERS = "%1$s and %2$d other|%1$s and %2$d others";

  // "Mulgore", "Mulgore and Durotar", "Mulgore, Durotar and 2 more".
  Format.List = function (names, opts) {
    names = (names || []).filter((x) => x != null && x !== "");
    const n = names.length;
    if (n === 0) return null;
    opts = opts || {};
    if (opts.max && n > opts.max) {
      const shown = opts.shown || opts.max;
      const head = commas(names, shown), rest = n - shown;
      return Plural(rest, opts.more || Format.MORE, head, rest);
    }
    if (n === 1) return names[0];
    const oxford = opts.oxford && n > 2;
    return Fmt(oxford ? "%1$s, and %2$s" : "%1$s and %2$s", commas(names, n - 1), names[n - 1]);
  };

  Format.DayMonth = function (time, now) {
    const d = D(time);
    const day = Format.Day(d.getDate());
    if (now && d.getFullYear() !== D(now).getFullYear()) {
      return Fmt("%1$s %2$s %3$s", day, Format.Month(time), d.getFullYear());
    }
    return Fmt("%1$s %2$s", day, Format.Month(time));
  };

  Format.DayLabel = function (time, now) {
    now = now || SD.Now();
    const back = daysBack(time, now);
    if (back === 0) return "Today";
    if (back === 1) return "Yesterday";
    return Fmt("%1$s, %2$s", Format.Weekday(time), Format.DayMonth(time, now));
  };

  Format.At = function (time, now) {
    now = now || SD.Now();
    const clock = Format.Clock(time);
    const back = daysBack(time, now);
    if (back === 0) return Fmt("today at %s", clock);
    if (back === 1) return Fmt("yesterday at %s", clock);
    const sameYear = D(time).getFullYear() === D(now).getFullYear();
    return Fmt("on %1$s at %2$s", Format.ShortDate(time, !sameYear), clock);
  };

  Format.SeenText = function (seen, now) {
    if (!seen) return "Not seen nearby yet.";
    const at = Format.At(seen.time, now);
    if (seen.zone && seen.subZone && seen.subZone !== seen.zone) {
      return Fmt("Last seen %1$s %2$s, %3$s", at, SD.ZoneIn(null, seen.subZone), seen.zone);
    }
    if (seen.zone) return Fmt("Last seen %1$s %2$s", at, SD.ZoneIn(seen.mapID, seen.zone));
    return Fmt("Last seen %s", at);
  };

  const NTH_MATCH = ["first", "second", "third", "fourth", "fifth", "sixth", "seventh",
    "eighth", "ninth", "tenth", "eleventh", "twelfth"];
  Format.NTH_MATCH = NTH_MATCH;
  Format.Nth = function (n, words) { return (words && words[n - 1]) || ordinal(n); };

  Format.Times = function (n) {
    if (n === 2) return "twice";
    return Plural(n, "once|%d times");
  };

  Format.Money = function (copper) {
    copper = Math.max(0, Math.floor(copper || 0));
    const gold = Math.floor(copper / 10000);
    const silver = Math.floor(copper / 100) % 100;
    const rest = copper % 100;
    const parts = [];
    if (gold > 0) parts.push(Fmt("%dg", gold));
    if (silver > 0) parts.push(Fmt("%ds", silver));
    if (rest > 0 || parts.length === 0) parts.push(Fmt("%dc", rest));
    return parts.join(" ");
  };

  Format.FightsText = function (fights, short) {
    if (!fights) return null;
    let kills = null;
    if (fights.kills > 0) {
      const who = (short || fights.yours === fights.kills) ? "You've killed them %s"
        : fights.yours === 0 ? "Your group has killed them %s"
          : "You and your group have killed them %s";
      kills = Fmt(who, Format.Times(fights.kills));
    }
    const deaths = fights.deaths > 0 ? Format.Times(fights.deaths) : null;
    if (kills && deaths) {
      return Fmt(short ? "%1$s, they've killed you %2$s." : "%1$s and they've killed you %2$s.", kills, deaths);
    }
    if (kills) return Fmt("%s.", kills);
    if (deaths) return Fmt("They've killed you %s.", deaths);
    return null;
  };

  // The "{You}" braces, named by the character `me` that wrote the record
  // (Format.You). In the account-wide companion there is no single player,
  // so a record always names its author when the name is known.
  const YOU_FOR = {
    "you": (n) => n, "your": (n) => n + "'s", "yours": (n) => n + "'s",
    "you've": (n) => n + " has", "you're": (n) => n + " is", "you were": (n) => n + " was",
  };
  Format.YouName = function (me) {
    const own = me && SD.ownRec(me);
    return (own && own.first) || (me && Characters.Name(me)) || null;
  };
  Format.IsYou = function (me) {
    return !SD.diaryShared || me == null || me === SD.ownGUID || Format.YouName(me) == null;
  };
  Format.You = function (me, text) {
    if (Format.IsYou(me)) return text.replace(/{(.*?)}/g, "$1");
    const name = Format.YouName(me);
    return text.replace(/{(.*?)}/g, (_, word) => {
      const form = YOU_FOR[word.toLowerCase()];
      return form ? form(name) : word;
    });
  };

  const RACE_NAMES = { Scourge: "Undead", NightElf: "Night Elf" };
  Format.RaceName = function (rec) {
    return rec && rec.race && (RACE_NAMES[rec.race] || rec.race);
  };
  Format.ClassName = function (rec) {
    const token = rec && rec.class;
    if (!token) return null;
    return token.charAt(0) + token.slice(1).toLowerCase();
  };

  // "Level 6 Tauren Druid, Horde <Guild>" as plain text (the companion inks
  // it with CSS, not colour codes).
  Format.WhoLine = function (rec, guild) {
    rec = rec || {};
    const parts = [];
    if (rec.level) parts.push(Fmt("Level %d", rec.level));
    const race = Format.RaceName(rec);
    if (race) parts.push(race);
    const cls = Format.ClassName(rec);
    if (cls) parts.push(cls);
    let text = parts.join(" ");
    if (rec.faction === "Horde" || rec.faction === "Alliance") {
      text = text ? Fmt("%1$s, %2$s", text, rec.faction) : rec.faction;
    }
    if (guild) text += "  <" + guild + ">";
    return text;
  };

  // ---- Class colours (companion palette: the WoW class colours) ---------
  SD.CLASS_COLOUR = {
    WARRIOR: "C69B6D", PALADIN: "F48CBA", HUNTER: "AAD372", ROGUE: "FFF468",
    PRIEST: "FFFFFF", DEATHKNIGHT: "C41E3A", SHAMAN: "0070DD", MAGE: "3FC7EB",
    WARLOCK: "8788EE", MONK: "00FF98", DRUID: "FF7C0A", DEMONHUNTER: "A330C9", EVOKER: "33937F",
  };
  // Darkened for reading on parchment.
  SD.classInk = function (token) {
    const hex = SD.CLASS_COLOUR[token];
    if (!hex) return "#3d2912";
    let r = parseInt(hex.slice(0, 2), 16), g = parseInt(hex.slice(2, 4), 16), b = parseInt(hex.slice(4, 6), 16);
    const light = (0.3 * r + 0.59 * g + 0.11 * b) / 255;
    if (light > 0.55) { r *= 0.62; g *= 0.62; b *= 0.62; }   // whites/yellows down
    else if (light > 0.4) { r *= 0.78; g *= 0.78; b *= 0.78; }
    const h = (x) => Math.round(x).toString(16).padStart(2, "0");
    return "#" + h(r) + h(g) + h(b);
  };

  // ---- Item links on parchment (the mirror of Style.Inkify) -------------
  //
  // Timeline text carries WoW item links ("|cnIQ2:|Hitem:…|h[Name]|h|r").
  // On the page they read as the bracketed name alone, inked by quality.
  const QUALITY_INK = { 0: "#6e6252", 1: "#211408", 2: "#1d5d12", 3: "#0a3d8f", 4: "#5a1f8a", 5: "#8a4500", 6: "#7a5a10", 7: "#0a5a7a" };
  const COLOUR_Q = { "9d9d9d": 0, "ffffff": 1, "1eff00": 2, "0070dd": 3, "a335ee": 4, "ff8000": 5, "e6cc80": 6, "00ccff": 7 };
  const LINK_RE = /\|c([nf][^|]*)\|H([^|]*)\|h(\[[^\]]*\])\|h\|r/g;

  function linkQuality(colour) {
    let m = colour.match(/^nIQ(\d)/i);
    if (m) return Number(m[1]);
    m = colour.match(/([0-9a-fA-F]{6})$/);
    if (m) { const q = COLOUR_Q[m[1].toLowerCase()]; if (q != null) return q; }
    return null;
  }

  // Safe HTML: plain text escaped, links turned into inked names.
  SD.inkify = function (text) {
    if (text == null) return "";
    const s = String(text);
    let out = "", last = 0, m;
    LINK_RE.lastIndex = 0;
    const wowhead = SD.Settings && SD.Settings.get("wowhead");
    while ((m = LINK_RE.exec(s))) {
      out += SD.esc(s.slice(last, m.index));
      const q = linkQuality(m[1]);
      const colour = QUALITY_INK[q == null ? 1 : q];
      const label = SD.esc(m[3]);
      const url = wowhead && SD.Settings.wowheadURL(m[2]);
      if (url) {
        out += '<a class="ilink wh" href="' + url + '" target="_blank" rel="noopener" style="color:' + colour + '">' + label + "</a>";
      } else {
        out += '<span class="ilink" style="color:' + colour + '">' + label + "</span>";
      }
      last = LINK_RE.lastIndex;
    }
    out += SD.esc(s.slice(last));
    return out;
  };

  // Plain text (for tooltips/title attributes): links reduced to their name.
  SD.plainLinks = function (text) {
    if (text == null) return "";
    LINK_RE.lastIndex = 0;
    return String(text).replace(LINK_RE, "$3");
  };

  // ---- Rows registry (Core/Rows.lua) ------------------------------------
  const KINDS = {};
  const NONE = {};
  const Rows = {};
  SD.Rows = Rows;
  Rows.Register = function (kind, spec) {
    const k = KINDS[kind] || (KINDS[kind] = { type: kind });
    Object.assign(k, spec || {});
    return k;
  };
  Rows.Get = function (kind) { return KINDS[kind] || NONE; };
  Rows.All = function () { return Object.keys(KINDS).sort(); };

})(typeof window !== "undefined" ? window : this);
