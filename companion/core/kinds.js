// The companion's core, part 5: every People row kind and how it reads on
// the timeline. In the addon each feature registers its own kind in its
// folder; here they are gathered in one place, worded to match
// Features/<Name>/Kind.lua and UI/Words/Timeline.lua.
//
// Loaded after words.js (for the shared helpers) and timeline.js (for
// TradeQuality). Each `text(row, guid, unplaced)` returns the line; `icon`
// is a key the UI maps to a small inked glyph.

(function (global) {
  "use strict";
  const SD = global.SD;
  const { Fmt, Format, Plural, values } = SD;
  const Rows = SD.Rows;
  const Timeline = SD.Timeline;
  const { Quote, Items, Place, Foe } = SD.ROW_TEXT;
  const Name = SD.Characters.Name;

  // ---- core (Core/Rows.lua + UI/Words/Timeline.lua) ---------------------
  Rows.Register("group_join", {
    structural: true, meeting: true, dealt: "together", matters: true, activity: "group",
    icon: "together",
    text: (row) => (row.context && row.context.raid) ? "Raided together" : "Grouped",
  });
  Rows.Register("group_leave", { structural: true, hidden: true });

  // ---- Chat (Features/Chat) ---------------------------------------------
  Rows.Register("whisper_in", { chat: true, dealt: "talk", matters: true, activity: "chat", icon: "whisper",
    text: (row) => Quote(row.excerpt, "They whispered") });
  Rows.Register("whisper_out", { chat: true, dealt: "talk", matters: true, activity: "chat", icon: "whisper",
    text: (row) => Quote(row.excerpt, Format.You(row.me, "{You} whispered")) });
  Rows.Register("say", { chat: true, proximity: true, opens: true, dealt: "talk", matters: true, activity: "chat", icon: "talk",
    text: (row) => Quote(row.excerpt, "Said") });
  Rows.Register("yell", { chat: true, proximity: true, opens: true, dealt: "talk", matters: true, activity: "chat", icon: "talk",
    text: (row) => Quote(row.excerpt, "Yelled") });
  Rows.Register("party", { chat: true, dealt: "talk", activity: "chat", icon: "party",
    text: (row) => Quote(row.excerpt, "Said in party") });

  // ---- Trade (Features/Trade) -------------------------------------------
  Rows.Register("trade", {
    proximity: true, opens: true, meeting: true, dealt: "trade", matters: true, activity: "trade", icon: "trade",
    moment: (row) => Timeline.TradeQuality(row) >= Timeline.UNCOMMON,
    text: (row) => {
      const c = row.context || {};
      const parts = [];
      if (values(c.given).length) parts.push(Fmt("gave %s", Items(c.given)));
      if (c.moneyGiven > 0) parts.push(Fmt("gave %s", Format.Money(c.moneyGiven)));
      if (values(c.received).length) parts.push(Fmt("got %s", Items(c.received)));
      if (c.moneyReceived > 0) parts.push(Fmt("got %s", Format.Money(c.moneyReceived)));
      if (parts.length === 0) return "Traded";
      let text = parts[0];
      for (let i = 1; i < parts.length; i++) text = Fmt("%1$s; %2$s", text, parts[i]);
      return text;
    },
  });

  // ---- Level-ups (Features/LevelUps) ------------------------------------
  Rows.Register("level_up", {
    observed: true, climb: true, moment: () => true, icon: "levelup",
    text: (row, guid) => {
      const level = (row.context && row.context.level) || "?";
      const name = guid && Name(guid);
      return name ? Fmt("%1$s is now level %2$s", name, level) : Fmt("Now level %s", level);
    },
  });

  // ---- Campfire (Features/Campfire) -------------------------------------
  Rows.Register("campfire", {
    proximity: true, moment: () => true, icon: "campfire", reason: "sat by a campfire together",
    text: (row, guid, unplaced) => {
      const name = guid && Name(guid);
      let base = Format.You(row.me, name ? "{You} and %s sat by a campfire together" : "{You} sat by a campfire together");
      base = name ? Fmt(base, name) : base;
      const place = Place(row, unplaced);
      return place ? base + " " + place : base;
    },
  });

  // ---- World PvP (Features/WorldPvP) ------------------------------------
  Rows.Register("pvp_kill", {
    fight: "kill", moment: () => true, icon: "hostile", reason: "you killed them",
    text: (row, guid, unplaced) => {
      const c = row.context || {};
      const them = (guid && Name(guid)) || "them";
      const place = Place(row, unplaced);
      let base;
      if (c.by) base = Fmt(Format.You(row.me, "{Your} group killed %1$s (%2$s's killing blow)"), them, c.by);
      else if (c.group) base = Fmt(Format.You(row.me, "{Your} group killed %s"), them);
      else base = Fmt(Format.You(row.me, "{You} killed %s"), them);
      return place ? base + " " + place : base;
    },
  });
  Rows.Register("pvp_death", {
    fight: "death", moment: () => true, icon: "death", reason: "they killed you",
    text: (row, guid, unplaced) => {
      const c = row.context || {};
      const name = guid && Name(guid);
      const place = Place(row, unplaced);
      let base;
      const spell = c.spell;
      if (name) {
        const verb = c.probable ? "%1$s probably killed {you}" : "%1$s killed {you}";
        base = spell ? Fmt(Format.You(row.me, c.probable ? "%1$s probably killed {you} with %2$s" : "%1$s killed {you} with %2$s"), name, spell)
          : Fmt(Format.You(row.me, verb), name);
      } else {
        base = Format.You(row.me, c.probable ? "They probably killed {you}" : "They killed {you}");
      }
      return place ? base + " " + place : base;
    },
  });

  // ---- Crafter detection (Features/CrafterDetection) --------------------
  Rows.Register("crafted", {
    proximity: true, matters: true, moment: () => true, icon: "trade", reason: "wore what changed hands between you",
    text: (row) => {
      const c = row.context || {};
      const link = c.link;
      if (c.dir === "theirs") return Format.You(row.me, link ? Fmt("Wore the %s {you} made them", link) : "Wore what {you} made them");
      const how = c.how === "auction" ? "sold" : "gave";
      return Format.You(row.me, link ? Fmt("{You} wore the %s they " + how + " {you}", link) : "{You} wore what they " + how + " {you}");
    },
  });

  // ---- Upgrades (Features/Upgrades) -------------------------------------
  Rows.Register("gift_worn", {
    observed: true, moment: () => true, icon: "trade",
    text: (row) => {
      const link = row.context && row.context.link;
      return Format.You(row.me, link ? Fmt("{You} wore their gift: %s", link) : "{You} wore their gift");
    },
  });

  // ---- Duels (Features/Duels) -------------------------------------------
  Rows.Register("duel_series", {
    proximity: true, moment: () => true, icon: "duel", reason: "you duelled them",
    text: (row, guid, unplaced) => {
      const c = row.context || {};
      const them = (guid && Name(guid)) || "them";
      const won = c.won || 0, lost = c.lost || 0;
      const place = Place(row, unplaced);
      let base;
      if (won + lost <= 1 && !c.fled && !c.theyFled) {
        base = won ? Fmt("Won a duel against %s", them) : lost ? Fmt("Lost a duel to %s", them) : Fmt("Duelled %s", them);
      } else {
        base = Fmt("Won %1$d duels against %2$s and lost %3$d", won, them, lost);
      }
      return place ? base + " " + place : base;
    },
  });

  // ---- Witnesses (Features/Witnesses) -----------------------------------
  Rows.Register("watched_death", {
    witness: "watched", moment: () => true, icon: "around", reason: "they watched you die",
    text: (row, guid, unplaced) => {
      const c = row.context || {};
      const watched = c.watched || 0;
      const verb = watched >= 5 ? "mercilessly watched {you} die" : watched >= 1.5 ? "watched {you} die" : "saw {you} die";
      const foe = Foe(row);
      let base = Format.You(row.me, verb);
      if (foe) base += " to " + foe;
      const place = Place(row, unplaced);
      return place ? base + " " + place : base;
    },
  });
  Rows.Register("tried_to_help", {
    witness: "helped", moment: () => true, icon: "together", reason: "they tried to save you",
    text: (row, guid, unplaced) => {
      const foe = Foe(row);
      let base = Format.You(row.me, foe ? "tried to save {you} from " + foe : "tried to save {you}");
      const place = Place(row, unplaced);
      return place ? base + " " + place : base;
    },
  });
  Rows.Register("saved_you", {
    witness: "helped", moment: () => true, icon: "together", reason: "they saved you",
    text: (row, guid, unplaced) => {
      const c = row.context || {};
      const foe = Foe(row);
      let base = Format.You(row.me, foe ? "saved {you} from " + foe : "saved {you}");
      if (c.pct != null) base += Fmt(" at %s%% health", c.pct);
      const place = Place(row, unplaced);
      return place ? base + " " + place : base;
    },
  });

})(typeof window !== "undefined" ? window : this);
