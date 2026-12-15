// The Social Diary companion: reads a social_diary.lua SavedVariables file
// (entirely in the browser, nothing uploaded) and opens it as the diary --
// the leather book, its pages and its ribbons. This file is the loader and
// the wiring; the diary itself is read and drawn by the core/ and ui/
// modules (loaded before it), the mirror of the addon's own layers.

(function (global) {
  "use strict";
  const SD = global.SD;

  let parsed = null;
  let dirHandle = null, fileHandle = null;

  const $ = (sel) => document.querySelector(sel);

  // ---- remembering the folder across refreshes --------------------------
  //
  // A browser never gives a page a real filesystem path (a cookie couldn't
  // hold one anyway), but the folder you pick comes back as a handle, and a
  // handle can be kept in IndexedDB. On the next load the browser has dropped
  // the permission grant for safety, so reading again needs either a grant it
  // chose to remember (then it is silent) or one click to re-allow. Either
  // way you never navigate the picker twice. Nothing here leaves the machine.
  function idb() {
    return new Promise((res, rej) => {
      if (!global.indexedDB) return rej(new Error("no indexedDB"));
      const r = global.indexedDB.open("sd-companion", 1);
      r.onupgradeneeded = () => r.result.createObjectStore("handles");
      r.onsuccess = () => res(r.result);
      r.onerror = () => rej(r.error);
    });
  }
  async function idbSet(key, val) {
    const db = await idb();
    return new Promise((res, rej) => {
      const tx = db.transaction("handles", "readwrite");
      tx.objectStore("handles").put(val, key);
      tx.oncomplete = () => res();
      tx.onerror = () => rej(tx.error);
    });
  }
  async function idbGet(key) {
    const db = await idb();
    return new Promise((res, rej) => {
      const tx = db.transaction("handles", "readonly");
      const g = tx.objectStore("handles").get(key);
      g.onsuccess = () => res(g.result);
      g.onerror = () => rej(g.error);
    });
  }

  function remember() {
    if (!fileHandle || !global.indexedDB) return;
    idbSet("last", { file: fileHandle, dir: dirHandle || null,
      name: fileHandle.name, dirName: dirHandle && dirHandle.name }).catch(() => {});
  }

  async function perm(handle, request) {
    if (!handle || !handle.queryPermission) return "granted"; // older browsers: just try
    const opts = { mode: "read" };
    let p = await handle.queryPermission(opts);
    if (p !== "granted" && request && handle.requestPermission) p = await handle.requestPermission(opts);
    return p;
  }

  // On load, offer the last folder again: read it straight away if the grant
  // survived, else a single button to re-allow (a click the browser requires).
  async function restore() {
    if (!global.indexedDB || !global.showDirectoryPicker) return;
    let rec;
    try { rec = await idbGet("last"); } catch (e) { return; }
    if (!rec || !rec.file) return;
    fileHandle = rec.file; dirHandle = rec.dir || null;
    SD.gameDir = dirHandle;   // the map builder can reuse this if it's the install root
    const label = (rec.dirName ? rec.dirName + " / " : "") + (rec.name || "social_diary.lua");
    let p = "prompt";
    try { p = await perm(fileHandle, false); } catch (e) { /* fall through to the button */ }
    if (p === "granted") { await refresh(); return; }
    showReconnect(label);
  }

  function showReconnect(label) {
    const drop = $("#drop");
    if (!drop || $("#reconnect")) return;
    const banner = document.createElement("div");
    banner.id = "reconnect";
    banner.innerHTML = '<span>Last opened <b>' + SD.esc(label) + "</b></span>";
    const b = document.createElement("button");
    b.className = "btn";
    b.textContent = "Reconnect";
    b.addEventListener("click", async () => {
      try {
        const p = await perm(fileHandle, true);
        if (p === "granted") { banner.remove(); await refresh(); }
        else status("Permission to read that folder was declined.", true);
      } catch (e) { status("Could not reopen it: " + SD.esc(e.message), true); }
    });
    banner.appendChild(b);
    drop.insertBefore(banner, drop.firstChild);
  }

  function status(html, bad) {
    const el = $("#status");
    if (!el) return;
    el.innerHTML = html;
    el.className = bad ? "bad" : "";
  }

  // Parse a SavedVariables file and open the book on it. The diary lives
  // under `.shared` (an account-wide, shared diary); a file that keeps it at
  // the root (a per-character diary, or a test fixture) is read there too.
  function load(text, label) {
    let data;
    try { data = LuaSV.parse(text); }
    catch (e) { status("Could not read that file: " + SD.esc(e.message), true); return; }
    const db = data.SocialDiaryDB || data.SocialDiaryCharDB || null;
    if (!db || typeof db !== "object") { status("That file is not a Social Diary file.", true); return; }

    // The diary lives under `.shared` (an account-wide, shared diary) or
    // `.data` (a character's own diary in SocialDiaryCharDB); a test fixture
    // may keep it at the root. Pick whichever sub-table holds the diary.
    const looksLikeDiary = (t) => t && typeof t === "object" && (t.diary || t.journey || t.characters || t.sessions);
    const root = looksLikeDiary(db.shared) ? db.shared
      : looksLikeDiary(db.data) ? db.data
      : looksLikeDiary(db) ? db : (db.shared || db.data || db);
    SD.db = root;
    // Own-character records are account-wide (SocialDiaryDB.own); a per-
    // character file has none, and names fall back to the diary's records.
    SD.own = (data.SocialDiaryDB && data.SocialDiaryDB.own) || db.own || null;
    if (SD.Strangers && SD.Strangers.unpack) SD.Strangers.unpack();
    parsed = data;

    const people = SD.Diary.Count();
    const chars = SD.JourneyCharacters().length;
    status((label ? SD.esc(label) + " &middot; " : "") +
      SD.Plural(people, "%d person|%d people") + ", " +
      SD.Plural(chars, "%d character|%d characters") + ". Nothing left your computer.");

    // Open on People when there is a diary, else on Your Diary.
    SD.UI.Book.open(people > 0 ? "people" : "journey");
  }
  // A tiny API for power users and tests.
  SD.load = load;

  function readFile(file) {
    if (!file) return;
    file.text().then((t) => load(t, file.name));
  }

  async function pickFolder() {
    if (!global.showDirectoryPicker) { status("This browser has no folder picker; drop the file instead.", true); return; }
    try { dirHandle = await global.showDirectoryPicker(); }
    catch (e) { return; }
    SD.gameDir = dirHandle;   // the map builder can reuse this if it's the install root
    const found = [];
    await walk(dirHandle, "", 0, found);
    if (!found.length) { status("No social_diary.lua under that folder.", true); return; }
    if (found.length === 1) { fileHandle = found[0].handle; await refresh(); return; }
    // more than one account: list them in place of the book
    status("Found " + found.length + " files — pick one:", false);
    document.getElementById("drop").innerHTML = found.map((f, i) =>
      '<button class="btn pickone" data-i="' + i + '">' + SD.esc(f.path) + "</button>").join("<br>");
    for (const b of document.querySelectorAll(".pickone")) {
      b.addEventListener("click", async () => { fileHandle = found[Number(b.dataset.i)].handle; await refresh(); });
    }
  }
  async function walk(handle, path, depth, out) {
    if (depth > 5) return;
    for await (const [name, child] of handle.entries()) {
      if (child.kind === "file" && name === "social_diary.lua") out.push({ path: path + name, handle: child });
      else if (child.kind === "directory") await walk(child, path + name + "/", depth + 1, out);
    }
  }
  async function refresh() {
    if (!fileHandle) { status("Nothing to refresh; load a file first.", true); return; }
    const file = await fileHandle.getFile();
    load(await file.text(), fileHandle.name + " (" + UI_dateOf(Math.floor(file.lastModified / 1000)) + ")");
    remember();  // keep this folder for the next visit
  }
  function UI_dateOf(t) { return SD.UI && SD.UI.dateOf ? SD.UI.dateOf(t) : ""; }

  document.addEventListener("DOMContentLoaded", () => {
    const file = $("#file"), pick = $("#pick"), refreshBtn = $("#refresh"), drop = $("#drop");
    if (!file || !drop) return;   // a bare harness (dev/preview.html) wires its own load
    file.addEventListener("change", (e) => readFile(e.target.files[0]));
    if (global.showDirectoryPicker) pick.addEventListener("click", pickFolder);
    else if (pick) pick.classList.add("hidden");
    if (refreshBtn) refreshBtn.addEventListener("click", refresh);

    ["dragenter", "dragover"].forEach((ev) => drop.addEventListener(ev, (e) => { e.preventDefault(); drop.classList.add("over"); }));
    ["dragleave", "drop"].forEach((ev) => drop.addEventListener(ev, (e) => { e.preventDefault(); drop.classList.remove("over"); }));
    drop.addEventListener("drop", (e) => { if (e.dataTransfer.files[0]) readFile(e.dataTransfer.files[0]); });
    document.addEventListener("drop", (e) => { e.preventDefault(); if (parsed && e.dataTransfer.files[0]) readFile(e.dataTransfer.files[0]); });
    document.addEventListener("dragover", (e) => e.preventDefault());

    // Offer last time's folder again (silently if the browser kept the grant).
    restore();
  });

})(typeof window !== "undefined" ? window : this);
