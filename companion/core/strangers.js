// The companion's core: unpacking strangers (the mirror of Core/Strangers.lua).
//
// Nearly everyone the diary has seen is a stranger who walked past once --
// kept packed, record and sightings together on one line of text, to spare
// the save file. This decodes those lines so the people pencilled in appear
// in Recently nearby and can be named, exactly as the game unpacks them on
// demand. Only the reading half is ported; the companion never writes.
//
//   db.strangers[guid]   = "identity;names;rows[;summary]"   (in memory)
//   db.strangerPages     = list of "guid\tline" records, joined by "\n"
//   db.strangerMe        = the user's characters a row's `me` indexes into

(function (global) {
  "use strict";
  const SD = global.SD;

  const CLASS = { 1: "WARRIOR", 2: "PALADIN", 3: "HUNTER", 4: "ROGUE", 5: "PRIEST", 6: "DEATHKNIGHT",
    7: "SHAMAN", 8: "MAGE", 9: "WARLOCK", 10: "MONK", 11: "DRUID", 12: "DEMONHUNTER", 13: "EVOKER" };
  const RACE = { 1: "Human", 2: "Orc", 3: "Dwarf", 4: "NightElf", 5: "Scourge", 6: "Tauren", 7: "Gnome",
    8: "Troll", 9: "Goblin", 10: "BloodElf", 11: "Draenei" };
  const FACTION = { Alliance: "A", Horde: "H", Neutral: "N" };
  const SOURCE = { plate: "p", sweep: "w", target: "t", focus: "f", mouse: "m", say: "s", yell: "y", emote: "e" };
  const flip = (c) => { const o = {}; for (const k in c) o[c[k]] = k; return o; };
  const FACTION_OF = flip(FACTION), SOURCE_OF = flip(SOURCE);

  function unescape(s) { return s.replace(/%([0-9A-Fa-f]{2})/g, (_, h) => String.fromCharCode(parseInt(h, 16))); }
  function N(s) { return s !== "" ? Number(s) : null; }
  function S(s) { return s !== "" ? unescape(s) : null; }
  function uncoded(text, words) {
    if (text === "") return null;
    if (text.charCodeAt(0) === 61) return unescape(text.slice(1));  // '='
    return words[text] || null;
  }
  function unpair(text, known) {
    if (text === "") return [null, null];
    const m = text.match(/^(-?\d*):(.*)$/);
    if (!m) { const id = Number(text); return [known[id] || null, id]; }
    const id = m[1] !== "" ? Number(m[1]) : null;
    const token = m[2];
    if (token === "!") return [null, id];
    return [unescape(token), id];
  }

  function summaryFromLine(text, first) {
    const f = text.split(",");
    const from = (s) => { const n = N(s); return n != null ? first + n : null; };
    const summary = { first: from(f[0]), last: from(f[1]), count: N(f[2]), levelMin: N(f[3]),
      levelMax: N(f[4]), hostile: N(f[5]), days: N(f[6]), lastDay: from(f[7]) };
    if (f[8] && f[8] !== "") {
      summary.zones = {};
      for (const entry of f[8].split("/")) {
        const m = entry.match(/^(.*):(-?\d+)$/);
        if (!m) continue;
        let key = m[1];
        key = key.charCodeAt(0) === 61 ? unescape(key.slice(1)) : Number(key);
        summary.zones[key] = Number(m[2]);
      }
    }
    return summary;
  }

  // A line as the record and its rows (rows null where there were none).
  function fromLine(guid, line, hands) {
    const part = line.split(";");
    const h = part[0].split(",");
    const first = Number(h[0]);
    const record = { guid: guid, firstSeen: first, lastSeen: first + Number(h[1]), names: [] };
    record.faction = uncoded(h[2], FACTION_OF);
    [record.class, record.classID] = unpair(h[3], CLASS);
    [record.race, record.raceID] = unpair(h[4], RACE);
    record.sex = N(h[5]); record.level = N(h[6]); record.guild = S(h[7]);

    if (part[1] && part[1] !== "") {
      part[1].split("/").forEach((entry) => {
        const f = entry.split(",");
        record.names.push({
          first: unescape(f[0]), surname: S(f[1]),
          firstSeen: f[2] ? first + Number(f[2]) : record.firstSeen,
          lastSeen: f[3] ? first + Number(f[3]) : record.lastSeen,
        });
      });
    }

    let rows = null;
    if (part[2] && part[2] !== "") {
      rows = [];
      part[2].split("/").forEach((entry) => {
        const f = entry.split(",");
        const time = first + Number(f[0]);
        const x = N(f[4]), y = N(f[5]);
        rows.push({
          time: time, last: f[1] !== "" ? time + Number(f[1]) : null, level: N(f[2]), mapID: N(f[3]),
          x: x != null ? x / 1000 : null, y: y != null ? y / 1000 : null,
          me: hands[Number(f[6]) - 1], src: uncoded(f[7], SOURCE_OF), hostile: f[8] === "1" || null,
          zone: S(f[9]), subZone: S(f[10]),
        });
      });
    }
    if (part[3] != null) record.sightingSummary = summaryFromLine(part[3], first);
    return [record, rows];
  }
  SD.Strangers = { fromLine: fromLine };

  // Unpack every stranger into the characters table (so they can be named)
  // and build SD.strangerSeen { guid: { time, zone, class } } for Recently
  // nearby. Called once by the loader, after SD.db is set.
  SD.Strangers.unpack = function () {
    const d = SD.db;
    SD.strangerSeen = {};
    if (!d) return;
    if (!d.characters) d.characters = {};
    const hands = SD.values(d.strangerMe || []);

    function take(guid, line) {
      if (!guid || typeof line !== "string" || line === "") return;
      let record, rows;
      try { [record, rows] = fromLine(guid, line, hands); }
      catch (e) { return; }
      if (!d.characters[guid]) d.characters[guid] = record;
      let time = record.lastSeen, zone = null;
      if (rows && rows.length) {
        const last = rows[rows.length - 1];
        time = last.time; zone = last.subZone || last.zone;
      } else if (record.sightingSummary && record.sightingSummary.last) {
        time = record.sightingSummary.last;
      }
      SD.strangerSeen[guid] = { time: time, zone: zone, class: record.class };
    }

    for (const guid in (d.strangers || {})) {
      const line = d.strangers[guid];
      if (typeof line === "string") take(guid, line);
    }
    let pages = d.strangerPages;
    if (typeof pages === "string") pages = [pages];
    for (const page of SD.values(pages || [])) {
      if (typeof page !== "string") continue;
      for (const rec of page.split("\n")) {
        const tab = rec.indexOf("\t");
        if (tab < 0) continue;
        take(rec.slice(0, tab), rec.slice(tab + 1));
      }
    }
  };

})(typeof window !== "undefined" ? window : this);
