// Building the real zone maps from your installed game, in the browser. This
// ties the pieces together: it reads the client's files through the folder you
// pick (the File System Access API), runs the CASC reader + BLP decoder +
// compositor (extract/casc.js, blp.js, maps.js), and stores each finished map
// (extract/store.js) so the diary's plates show the real ground. No Python, no
// shell, nothing uploaded -- it only reads your game files.

(function (global) {
  "use strict";
  const SD = global.SD || (global.SD = {});

  const Extract = {};
  SD.Extract = Extract;

  // ---- a byte source backed by a picked install folder ------------------
  function dirSource(root) {
    const dirCache = new Map();           // "a/b" -> DirectoryHandle
    async function dirOf(parts) {
      const key = parts.join("/");
      if (dirCache.has(key)) return dirCache.get(key);
      let dir = root;
      for (const p of parts) dir = await dir.getDirectoryHandle(p);
      dirCache.set(key, dir);
      return dir;
    }
    async function fileOf(path) {
      const parts = path.split("/").filter(Boolean);
      const dir = await dirOf(parts.slice(0, -1));
      const fh = await dir.getFileHandle(parts[parts.length - 1]);
      return fh.getFile();
    }
    return {
      async read(path) { return new Uint8Array(await (await fileOf(path)).arrayBuffer()); },
      async readRange(path, off, len) { return new Uint8Array(await (await fileOf(path)).slice(off, off + len).arrayBuffer()); },
      async list(dirPath) {
        const dir = await dirOf(dirPath.split("/").filter(Boolean));
        const names = [];
        for await (const [name, h] of dir.entries()) if (h.kind === "file") names.push(name);
        return names;
      },
    };
  }
  Extract.dirSource = dirSource;

  // ---- metadata (bundled with the companion) ----------------------------
  let META = null;
  async function meta() {
    if (META) return META;
    // Prefer the bundled <script> global (works on a plain file:// double-click,
    // where fetch() of local files is blocked); fall back to fetch when served.
    if (global.SD_MAPDATA) { META = { base: global.SD_MAPDATA.base || {}, overlays: global.SD_MAPDATA.overlays || {} }; return META; }
    const base = {}, dir = "extract/data/";
    for (const f of ["basemaps.json", "dungeonmaps.json"]) {
      try { Object.assign(base, await (await fetch(dir + f)).json()); } catch (e) { /* missing: fewer maps */ }
    }
    let overlays = {};
    try { overlays = await (await fetch(dir + "overlays.json")).json(); } catch (e) { /* no overlays */ }
    META = { base, overlays };
    return META;
  }

  // ---- what the diary actually draws ------------------------------------
  // Only the maps a character's road touches, that we have metadata for -- no
  // point building all 160 when a diary uses a handful.
  Extract.neededMapIDs = async function () {
    const m = await meta();
    const want = new Set();
    const add = (id) => { if (id && m.base[String(id)]) want.add(Number(id)); };
    const journeys = (SD.db && SD.db.journey) || {};
    for (const guid of Object.keys(journeys)) {
      const j = journeys[guid];
      for (const seg of SD.Journey.segments(j)) {
        add(seg.mapID); add(seg.mapID1); add(seg.mapID2);
        // a dungeon's floor map isn't on the segment (that's the entrance zone);
        // resolve it by instanceID (exact) so the floor gets built too
        if (seg.kind === "dungeon" && SD.dungeonFloor) add(SD.dungeonFloor(seg.instanceID, seg.name));
      }
      for (const lv of SD.Journey.levels(j)) add(lv.mapID);
    }
    return Array.from(want).sort((a, b) => a - b);
  };

  // ---- permission on the remembered folder ------------------------------
  async function permit(handle, request) {
    if (!handle || !handle.queryPermission) return "granted";
    const opts = { mode: "read" };
    let p = await handle.queryPermission(opts);
    if (p !== "granted" && request && handle.requestPermission) p = await handle.requestPermission(opts);
    return p;
  }

  // Is this handle a WoW install root we can read (has .build.info)?
  async function usableRoot(handle, request) {
    if (!handle) return false;
    if (await permit(handle, request) !== "granted") return false;
    try { await handle.getFileHandle(".build.info"); return true; }
    catch (e) { return false; }
  }

  // The install folder to build from, without asking again when we can help it:
  // the one remembered from a previous build, or -- if the folder you already
  // picked for the diary is the install root -- that same folder.
  Extract.folder = async function (request) {
    const remembered = await SD.MapStore.getRoot();
    if (await usableRoot(remembered, request)) return remembered;
    const picked = global.SD && SD.gameDir;
    if (picked && await usableRoot(picked, request)) { await SD.MapStore.setRoot(picked); return picked; }
    return null;
  };

  // Pick the WoW install folder (the one with .build.info and Data/).
  Extract.pickFolder = async function () {
    if (!global.showDirectoryPicker) throw new Error("This browser has no folder picker. Use Chrome or Edge.");
    const handle = await global.showDirectoryPicker({ id: "wow-install", mode: "read" });
    // sanity: it should hold .build.info
    try { await handle.getFileHandle(".build.info"); }
    catch (e) { throw new Error("That folder has no .build.info — pick the install root (the folder with .build.info and Data/), not the _forever_ folder."); }
    await SD.MapStore.setRoot(handle);
    return handle;
  };

  function toBlob(canvas) {
    return new Promise((res) => canvas.toBlob((b) => res(b), "image/jpeg", 0.88));
  }

  // Build the given maps (or every needed one) from the folder, storing each.
  // onProgress(done, total, label) is called as it goes.
  Extract.build = async function (opts) {
    opts = opts || {};
    let source = opts.source;               // a test harness may supply its own byte source
    if (!source) {
      const handle = opts.handle || await Extract.folder(true);
      if (!handle) throw new Error("No game folder chosen.");
      source = dirSource(handle);
    }
    const m = await meta();
    const ids = opts.mapIDs || await Extract.neededMapIDs();
    const onProgress = opts.onProgress || function () {};
    const casc = new SD.Casc(source);
    await casc.open();
    let done = 0, built = 0;
    for (const mid of ids) {
      const info = m.base[String(mid)];
      if (!info) { onProgress(++done, ids.length, null); continue; }
      const overlays = (m.overlays[String(mid)] || {}).overlays;
      onProgress(done, ids.length, info.name || ("Map " + mid));
      try {
        const { canvas, misses, total } = await SD.MapBuilder.build(casc, info, overlays);
        if (misses.length < total) { await SD.MapStore.put(mid, await toBlob(canvas)); built++; }
      } catch (e) { /* skip a map that will not build; the rest still do */ }
      onProgress(++done, ids.length, info.name || ("Map " + mid));
    }
    return { built, total: ids.length };
  };

})(typeof window !== "undefined" ? window : this);
