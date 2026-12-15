// The companion's core: Your Diary's prose -- a port of UI/Journey/Text/
// Prose.lua. Pure functions over a recap entry (core/recap.js): the prologue,
// the rubric title, and the paragraphs in the diary's own voice -- how the
// level opened, where the time went (stops, flights), and who was there
// (people, fights). English only, as a browser has no locale grammar.

(function (global) {
  "use strict";
  const SD = global.SD;
  const { Fmt, Format } = SD;
  const List = Format.List;

  const Prose = {};
  SD.Prose = Prose;

  // ---- helpers -----------------------------------------------------------
  let _zoneNames = null;
  function zoneName(mapID) {
    if (!mapID) return null;
    if (!_zoneNames) _zoneNames = SD.Journey.zoneNames();
    return _zoneNames[mapID] || null;
  }
  Prose.resetNames = function () { _zoneNames = null; };   // call when the data changes

  function capital(s) { return s ? s.charAt(0).toUpperCase() + s.slice(1) : s; }
  function upper(s) { return s ? s.toUpperCase() : s; }
  const Who = (guid) => SD.Characters.FullName(guid);
  const Short = (guid) => SD.Characters.Name(guid);

  // "an hour and a half", "two hours", "45 minutes" -- a duration in words,
  // to the nearest half hour, the way the diary speaks it.
  const NUM = ["zero", "one", "two", "three", "four", "five", "six", "seven", "eight",
    "nine", "ten", "eleven", "twelve"];
  function spoken(seconds) {
    const m = Math.round((seconds || 0) / 60);
    if (m < 60) return m <= 1 ? "a minute" : m + " minutes";
    const halves = Math.round(m / 30), h = halves / 2;
    if (h === 1) return "an hour";
    if (h === 1.5) return "an hour and a half";
    const whole = Math.floor(h), word = NUM[whole] || String(whole);
    return h === whole ? (word + " hours") : (word + " and a half hours");
  }

  // The day a plate reads as: today / yesterday / a weekday within the week /
  // the date (Caption.lua's PlateDay).
  function plateDay(t, now) {
    now = now || SD.Now();
    if (sameDay(t, now)) return "today";
    if (sameDay(t, now - SD.DAY)) return "yesterday";
    if (now - t < 6 * SD.DAY) return Format.Weekday(t);
    return Format.DayMonth(t, now);
  }

  function sameDay(a, b) { const x = new Date(a * 1000), y = new Date(b * 1000); return x.toDateString() === y.toDateString(); }
  function day(t, now) {
    now = now || SD.Now();
    if (sameDay(t, now)) return "today";
    if (sameDay(t, now - SD.DAY)) return "yesterday";
    return Format.DayMonth(t, now);
  }

  const PREP = { in: "in", at: "at", to: "to", into: "into", near: "near", round: "round", from: "from" };
  function zoneIn(mapID, name, role) {
    if (!name) return null;
    return (PREP[role || "in"] || "in") + " " + name;
  }
  function dungeonIn(id, name, role) {
    if (!name) return null;
    const article = /^the\b/i.test(name) ? "" : "the ";
    return (PREP[role || "in"] || "in") + " " + article + name;
  }
  function zonesIn(names, role, listFn) {
    return (PREP[role || "in"] || "in") + " " + listFn(names);
  }

  // A foe a mark kept the measure of: "a level 16 Dwarf Hunter".
  function foeName(foe) {
    if (!foe) return null;
    const bits = [];
    if (foe.level) bits.push("level " + foe.level);
    const race = Format.RaceName(foe); if (race) bits.push(race);
    const cls = Format.ClassName(foe); if (cls) bits.push(cls);
    if (!bits.length) return null;
    return "a " + bits.join(" ");
  }

  // ---- prologue & title --------------------------------------------------
  Prose.prologue = function (prologue) {
    if (!prologue) return null;
    const zone = zoneName(prologue.mapID);
    if (zone) return Fmt("This diary began at level %1$d, %2$s, on %3$s.", prologue.level, zoneIn(prologue.mapID, zone), day(prologue.at));
    return Fmt("This diary began at level %1$d, on %2$s.", prologue.level, day(prologue.at));
  };

  Prose.title = function (e, now) {
    if (e.kind === "week") return upper(Fmt("Week of %s", day(e.week, now)));
    return upper(Fmt("Level %d", e.level));
  };
  Prose.current = function (e) { return e.current ? "so far" : null; };

  // ---- opening -----------------------------------------------------------
  function where(r) {
    if (r.dungeon) return [dungeonIn(r.instanceID, r.dungeon), null];
    const zone = zoneName(r.mapID);
    if (r.subZone && r.subZone !== "" && r.subZone !== zone) return [zoneIn(null, r.subZone), zone];
    if (zone) return [zoneIn(r.mapID, zone), null];
    return [null, null];
  }

  function opening(e, now) {
    if (e.kind === "week") {
      const r = e.reached;
      if (!r) return null;
      const [w, zone] = where(r);
      if (zone) return Fmt("Reached level %1$d %2$s, %3$s, on %4$s. The road goes on.", e.level || 0, w, zone, day(r.at, now));
      if (w) return Fmt("Reached level %1$d %2$s, on %3$s. The road goes on.", e.level || 0, w, day(r.at, now));
      return Fmt("Reached level %1$d, on %2$s. The road goes on.", e.level || 0, day(r.at, now));
    }
    if (!e.known) return null;
    if (e.first) {
      const first = e.places[0];
      const place = first && (first.name || zoneName(first.mapID));
      if (place) {
        const d = first.dungeon;
        const id = d && ((d.seg && d.seg.instanceID) || (d.visit && d.visit.instanceID));
        const phrase = d ? dungeonIn(id, place) : zoneIn(first.mapID, place);
        return Fmt("Your road begins here, on %1$s, %2$s.", day(e.from, now), phrase);
      }
      return Fmt("Your road begins here, on %s.", day(e.from, now));
    }
    const r = e.reached;
    if (!r) return null;
    const [w, zone] = where(r);
    if (zone) return Fmt("Reached on %1$s %2$s, %3$s.", day(r.at, now), w, zone);
    if (w) return Fmt("Reached on %1$s %2$s.", day(r.at, now), w);
    return Fmt("Reached on %s.", day(r.at, now));
  }

  // ---- stops & flights ---------------------------------------------------
  const STOPS = {
    first: {
      fighting: [["%1$s of fighting %3$s.", "at"], ["%3$s kept you fighting for %2$s."]],
      questing: [["%1$s of quests %3$s.", "round"], ["Quests kept you %3$s for %2$s.", "at"]],
      resting: [["%1$s resting %3$s.", "at"], ["You rested %2$s %3$s.", "at"]],
      none: [["%1$s %3$s.", "at"], ["You lingered %3$s for %2$s.", "at"]],
    },
    later: { fighting: ["fighting %s", "near"], questing: ["quests %s", "at"], resting: ["a rest %s", "at"] },
    openers: ["Later, %s.", "Then %s.", "After that, %s."],
  };
  function seed(e) { return (e.level || 0) + Math.floor((e.week || 0) / SD.DAY); }
  function stopPlace(seg, name, role) { return role ? zoneIn(seg.subZone ? null : seg.mapID, name, role) : name; }

  function stops(e) {
    const first = e.stops[0];
    if (!first) return null;
    const s = seed(e);
    const place = first.seg.subZone || zoneName(first.seg.mapID);
    if (!place) return null;
    const ways = STOPS.first[first.main || "none"] || STOPS.first.none;
    const way = ways[s % ways.length];
    const d = spoken(first.seconds);
    let text = Fmt(way[0], capital(d), d, stopPlace(first.seg, place, way[1]));

    const later = [], seen = { [place]: true };
    for (let i = 1; i < e.stops.length; i++) {
      const stop = e.stops[i];
      const name = stop.seg.subZone;
      if (name && !seen[name]) {
        seen[name] = true;
        const deed = stop.main !== first.main && stop.main && STOPS.later[stop.main];
        later.push(deed ? Fmt(deed[0], stopPlace(stop.seg, name, deed[1])) : name);
      }
    }
    if (later.length) text += " " + Fmt(STOPS.openers[s % STOPS.openers.length], List(later));
    return text;
  }

  function flights(e) {
    const names = [], seen = {}, ids = {};
    for (const seg of e.flights) {
      const name = zoneName(seg.mapID2);
      if (name && !seen[name]) { seen[name] = true; names.push(name); ids[name] = seg.mapID2; }
    }
    if (names.length === 0) return null;
    if (names.length === 1) return Fmt("Flew %s.", zoneIn(ids[names[0]], names[0], "to"));
    const listed = (them) => List(them, { max: 3, shown: 2 });
    return Fmt("Flew %s.", zonesIn(names, "to", listed));
  }

  // ---- people & fights ---------------------------------------------------
  const PEOPLE = { max: 4, shown: 3, more: Format.OTHERS };
  function people(e) {
    const parts = [];
    for (const person of e.people) {
      const name = Who(person.guid);
      if (name) parts.push(person.seconds >= 300 ? Fmt("%1$s for %2$s", name, spoken(person.seconds)) : Fmt("%s briefly", name));
    }
    const list = List(parts, PEOPLE);
    return list ? Fmt("With %s.", list) : null;
  }

  function fightText(mark) {
    const guid = mark.guid && SD.Diary.IsDiary(mark.guid) ? mark.guid : null;
    const name = guid && Who(guid);
    const foe = !name ? foeName(mark.foe) : null;
    if (mark.outcome === "won") return name ? Fmt("beat %s", name) : foe ? Fmt("beat %s", foe) : "won a fight";
    return name ? Fmt("lost to %s", name) : foe ? Fmt("lost to %s", foe) : "lost a fight";
  }
  function fights(e) {
    const parts = e.fights.map(fightText);
    const list = List(parts, { max: 4, shown: 3 });
    return list ? Fmt("%s.", capital(list)) : null;
  }

  function join(a, b) { return (a && b) ? a + " " + b : (a || b); }
  function quiet(e) {
    if (e.kind === "week") return null;
    if (e.seconds <= 0) return "Nothing on the road at this level.";
    return null;
  }

  // The entry's paragraphs, in the diary's order.
  Prose.lines = function (e, now) {
    const lines = [];
    const add = (t) => { if (t) lines.push(t); };
    add(opening(e, now));
    add(join(stops(e), flights(e)));
    add(join(people(e), fights(e)));
    if (lines.length === 0) add(quiet(e));
    return lines;
  };

  Prose.hindsight = function (f) {
    const name = Short(f.guid) || "someone";
    const zone = zoneName(f.mapID);
    let line = zone ? Fmt("You first saw %1$s %2$s.", name, zoneIn(f.mapID, zone)) : Fmt("You first saw %s.", name);
    if (f.metLevel && f.level && f.metLevel > f.level) return line + " " + Fmt("You'd meet again at level %d.", f.metLevel);
    return line + " " + "You'd meet again before the level was out.";
  };

  // The zone-ledger row's detail: "levels 10 to 14, 3 h 20 min".
  Prose.zoneLine = function (place) {
    const bits = [];
    if (place.seconds && place.seconds >= 60) bits.push(Format.Duration(place.seconds));
    return bits.join(", ");
  };
  // A plate's heading, like the in-game captions (Text/Caption.lua PlateHeading):
  // "Wetlands, today", or when the ground changed "An hour and a half later, in
  // Ironforge", or just "An hour and a half later" when it is the same zone.
  Prose.plateHeading = function (plate, before, now) {
    const zone = zoneName(plate.mapID) || "Somewhere";
    if (before && before.t != null && plate.t != null && before.mapID) {
      const later = capital(Fmt("%s later", spoken(plate.t - before.t)));
      if (plate.mapID === before.mapID) return later;
      return Fmt("%1$s, %2$s", later, zoneIn(plate.mapID, zone, "in"));
    }
    return Fmt("%1$s, %2$s", zone, plateDay(plate.t, now));
  };

  // A death keepsake: "a Dark Iron Dwarf killed you", "a level 16 Dwarf Hunter
  // killed you", or just "A death".
  Prose.killedYou = function (kill) {
    const who = kill.killer || (kill.foe && foeName(kill.foe));
    if (!who) return "A death";
    const named = /^(a |an |the )/i.test(who) ? who : ("a " + who);
    return Fmt("%s killed you", named);
  };

  // A profession milestone: "Leatherworking at 150", and the tier it caps
  // ("as far as a Journeyman goes").
  const TIER = { 75: "an Apprentice", 150: "a Journeyman", 225: "an Expert", 300: "an Artisan", 375: "a Master", 450: "a Grand Master" };
  Prose.skillCaption = function (cap) { return Fmt("%1$s at %2$d", cap.name || "A profession", cap.rank || 0); };
  Prose.skillTier = function (cap) { const t = TIER[cap.rank]; return t ? Fmt("as far as %s goes", t) : null; };

  Prose.capital = capital;
  Prose.spoken = spoken;
  Prose.day = day;
  Prose.plateDay = plateDay;
  Prose.zoneName = zoneName;

})(typeof window !== "undefined" ? window : this);
