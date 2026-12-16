// Where the companion keeps the maps it builds from your game folder, so it
// only has to build them once. Blobs live in IndexedDB (nothing leaves the
// machine); each is also handed out as an object URL so a plate can show it
// straight away. The WoW install folder you pick is remembered here too (as a
// File System Access handle), so a refresh does not ask again.

(function (global) {
  "use strict";
  const SD = global.SD || (global.SD = {});

  const DB = "sd-maps", MAPS = "maps", META = "meta";

  function open() {
    return new Promise((res, rej) => {
      if (!global.indexedDB) return rej(new Error("no indexedDB"));
      const r = global.indexedDB.open(DB, 1);
      r.onupgradeneeded = () => { const db = r.result; db.createObjectStore(MAPS); db.createObjectStore(META); };
      r.onsuccess = () => res(r.result);
      r.onerror = () => rej(r.error);
    });
  }
  function tx(db, store, mode) { return db.transaction(store, mode).objectStore(store); }
  function wrap(req) { return new Promise((res, rej) => { req.onsuccess = () => res(req.result); req.onerror = () => rej(req.error); }); }

  const urls = new Map();       // mapID -> object URL (in memory, for synchronous lookup)
  let loaded = false;
  const Store = {};
  SD.MapStore = Store;

  Store.onchange = null;        // set by the UI to re-render when maps arrive

  // Load every built map's blob into object URLs, so plates can show them at
  // once. Called on start; safe to call again.
  Store.load = async function () {
    if (loaded) return;
    loaded = true;
    let db;
    try { db = await open(); } catch (e) { return; }
    const keys = await wrap(tx(db, MAPS, "readonly").getAllKeys());
    const vals = await wrap(tx(db, MAPS, "readonly").getAll());
    keys.forEach((k, i) => { if (vals[i]) urls.set(Number(k), URL.createObjectURL(vals[i])); });
    if (urls.size && Store.onchange) Store.onchange();
  };

  Store.url = function (mapID) { return urls.get(Number(mapID)) || null; };
  Store.count = function () { return urls.size; };
  Store.builtIDs = function () { return Array.from(urls.keys()); };

  Store.put = async function (mapID, blob) {
    mapID = Number(mapID);
    const db = await open();
    await wrap(tx(db, MAPS, "readwrite").put(blob, mapID));
    const old = urls.get(mapID);
    if (old) URL.revokeObjectURL(old);
    urls.set(mapID, URL.createObjectURL(blob));
  };

  Store.clear = async function () {
    const db = await open();
    await wrap(tx(db, MAPS, "readwrite").clear());
    for (const u of urls.values()) URL.revokeObjectURL(u);
    urls.clear();
  };

  // The remembered WoW install folder (a directory handle).
  Store.getRoot = async function () {
    try { const db = await open(); return await wrap(tx(db, META, "readonly").get("wowRoot")); }
    catch (e) { return null; }
  };
  Store.setRoot = async function (handle) {
    const db = await open();
    await wrap(tx(db, META, "readwrite").put(handle, "wowRoot"));
  };

})(typeof window !== "undefined" ? window : this);
