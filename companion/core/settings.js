// The companion's settings, kept in the browser's localStorage (never sent
// anywhere). Out of the box the companion stays fully offline: nothing is
// fetched and no request leaves the machine. The map background defaults to
// "from your game folder" -- which shows the real maps you have built from your
// own install and is still fully offline (it reads local game files, and only
// when you ask it to build; until then plates are drawn on parchment).
//
// The one setting that can reach the network is opt-in and labelled as such in
// the options panel (ui/options.js): Wowhead links/tooltips on item names (and
// the "From a URL" map source, if you choose it).

(function (global) {
  "use strict";
  const SD = global.SD || (global.SD = {});

  const KEY = "sd.companion.settings";
  const DEFAULTS = {
    mapSource: "game",      // "game" (built from your install, default) | "drawn" (parchment) | "local" (maps/<id>.jpg) | "url"
    mapUrlTemplate: "",     // e.g. "https://host/maps/{mapID}.jpg" — {mapID} is the zone's UiMapID
    wowhead: false,         // item names link to Wowhead, with hover tooltips
    wowheadFlavor: "classic",
  };

  let store = {};
  try { store = JSON.parse(global.localStorage.getItem(KEY)) || {}; } catch (e) { store = {}; }

  const Settings = {};
  SD.Settings = Settings;

  Settings.get = function (key) { return key in store ? store[key] : DEFAULTS[key]; };
  Settings.all = function () { const o = {}; for (const k in DEFAULTS) o[k] = Settings.get(k); return o; };
  Settings.set = function (key, value) {
    store[key] = value;
    try { global.localStorage.setItem(KEY, JSON.stringify(store)); } catch (e) { /* private mode: in-memory only */ }
  };
  Settings.DEFAULTS = DEFAULTS;

  // The map image for a zone, by the chosen source, or null for hand-drawn.
  Settings.mapImage = function (mapID) {
    // dungeon floors whose art the companion ships (custom Forever dungeons the
    // in-browser builder can't read from the game files) -- always available,
    // fully offline, whatever the source
    const bundled = global.SD_MAPDATA && global.SD_MAPDATA.shippedArt;
    if (bundled && bundled.indexOf(Number(mapID)) >= 0) return "extract/art/" + mapID + ".jpg";
    const src = Settings.get("mapSource");
    if (src === "game") return (SD.MapStore && SD.MapStore.url(mapID)) || null;
    if (src === "local") return "maps/" + mapID + ".jpg";
    if (src === "url") {
      const t = Settings.get("mapUrlTemplate");
      return t ? t.replace(/\{map(ID)?\}/gi, String(mapID)) : null;
    }
    return null;
  };

  // Wowhead's tooltip script, loaded once and only when the user turns the
  // feature on (so it never reaches the network otherwise).
  let whLoaded = false;
  Settings.ensureWowhead = function () {
    if (whLoaded || typeof document === "undefined") return;
    whLoaded = true;
    global.whTooltips = { colorLinks: true, iconizeLinks: true, renameLinks: false };
    const s = document.createElement("script");
    s.src = "https://wow.zamimg.com/widgets/power.js";
    s.async = true;
    document.head.appendChild(s);
  };

  // A Wowhead URL for a hyperlink body like "item:19019:0:..." → the right
  // page for the chosen game flavour. Returns null for a type Wowhead has no
  // simple page for.
  const WH_TYPE = { item: "item", spell: "spell", quest: "quest", unit: "npc", creature: "npc", achievement: "achievement", enchant: "spell" };
  Settings.wowheadURL = function (hbody) {
    const m = /^([a-z]+):(\d+)/i.exec(hbody || "");
    if (!m) return null;
    const type = WH_TYPE[m[1].toLowerCase()];
    if (!type) return null;
    const flavor = Settings.get("wowheadFlavor");
    const prefix = flavor === "retail" ? "" : (flavor + "/");
    return "https://www.wowhead.com/" + prefix + type + "=" + m[2];
  };

})(typeof window !== "undefined" ? window : this);
