// The companion's options popover: the two settings that can reach the
// network (a real map background for The Road, and Wowhead links on item
// names), both off by default and labelled with exactly what leaves the
// machine when they are on. Everything else stays fully offline.

(function (global) {
  "use strict";
  const SD = global.SD;
  const UI = SD.UI;

  function rerender() { if (UI.Book && UI.Book.view) UI.Book.rerender(); }

  function build() {
    const bar = document.querySelector(".bar");
    if (!bar || !SD.Settings) return;

    const btn = document.createElement("button");
    btn.id = "optbtn";
    btn.type = "button";
    btn.textContent = "⚙ Maps and links";

    const pop = document.createElement("div");
    pop.id = "optpop";
    pop.className = "hidden";
    pop.innerHTML =
      '<h4>Map background <span class="opt-off">(Your Diary)</span></h4>' +
      '<label class="opt-row"><input type="radio" name="mapSource" value="drawn"> Hand-drawn on parchment <span class="opt-note">— fully offline (default)</span></label>' +
      '<label class="opt-row"><input type="radio" name="mapSource" value="game"> From my game folder <span class="opt-note">— builds the real zone maps from your WoW install, here in the browser. No Python, no network.</span></label>' +
      '<div class="opt-indent opt-build"><button type="button" id="mapBuild" class="btn">Choose WoW folder and build maps</button> <span id="mapBuildStatus" class="opt-note"></span></div>' +
      '<label class="opt-row"><input type="radio" name="mapSource" value="local"> Local maps folder <span class="opt-note">— reads <code>maps/&lt;UiMapID&gt;.jpg</code>; no network. Fill it from your client with <code>tools/extract_maps.py</code></span></label>' +
      '<label class="opt-row"><input type="radio" name="mapSource" value="url"> From a URL <span class="opt-note warn">— fetches each zone map from that host, which sees your IP and the zone you are viewing</span></label>' +
      '<input type="text" id="mapUrl" class="opt-text" placeholder="https://host/maps/{mapID}.jpg  —  {mapID} is the zone\'s UiMapID">' +
      '<h4>Item names</h4>' +
      '<label class="opt-row"><input type="checkbox" id="wowhead"> Link item names to Wowhead, with hover tooltips ' +
        '<span class="opt-note warn">— loads Wowhead\'s script; the items you hover are sent to Wowhead</span></label>' +
      '<label class="opt-row opt-indent">Game version: <select id="whflavor">' +
        '<option value="classic">Vanilla / Classic Era (Forever)</option>' +
        '<option value="wotlk">Wrath 3.3.5</option>' +
        '<option value="retail">Retail</option></select>' +
        '<span class="opt-note"> — Forever is Vanilla-based; standard items resolve, its custom items won\'t.</span></label>' +
      '<p class="opt-foot">Your diary data never leaves this computer either way. These two only affect fetched <em>maps</em> and <em>item tooltips</em>.</p>';

    const status = document.getElementById("status");
    if (status) bar.insertBefore(btn, status); else bar.appendChild(btn);
    bar.appendChild(pop);

    // reflect current values
    const s = SD.Settings.all();
    for (const r of pop.querySelectorAll('input[name="mapSource"]')) r.checked = (r.value === s.mapSource);
    pop.querySelector("#mapUrl").value = s.mapUrlTemplate;
    pop.querySelector("#mapUrl").style.display = s.mapSource === "url" ? "" : "none";
    pop.querySelector("#wowhead").checked = s.wowhead;
    pop.querySelector("#whflavor").value = s.wowheadFlavor;

    function place() {
      const r = btn.getBoundingClientRect();
      pop.style.top = Math.round(r.bottom + 6) + "px";
      pop.style.left = Math.round(Math.max(8, Math.min(r.left, global.innerWidth - pop.offsetWidth - 10))) + "px";
    }
    btn.addEventListener("click", (e) => {
      e.stopPropagation();
      pop.classList.toggle("hidden");
      if (!pop.classList.contains("hidden")) place();
    });
    document.addEventListener("click", (e) => { if (!pop.contains(e.target) && e.target !== btn) pop.classList.add("hidden"); });

    for (const r of pop.querySelectorAll('input[name="mapSource"]')) {
      r.addEventListener("change", () => {
        SD.Settings.set("mapSource", r.value);
        pop.querySelector("#mapUrl").style.display = r.value === "url" ? "" : "none";
        rerender();
      });
    }
    pop.querySelector("#mapUrl").addEventListener("change", (e) => { SD.Settings.set("mapUrlTemplate", e.target.value.trim()); rerender(); });
    pop.querySelector("#wowhead").addEventListener("change", (e) => {
      SD.Settings.set("wowhead", e.target.checked);
      if (e.target.checked) SD.Settings.ensureWowhead();
      rerender();
    });
    pop.querySelector("#whflavor").addEventListener("change", (e) => { SD.Settings.set("wowheadFlavor", e.target.value); rerender(); });

    if (s.wowhead) SD.Settings.ensureWowhead();

    // Building the real maps from the game folder (in the browser).
    const buildBtn = pop.querySelector("#mapBuild");
    const buildStatus = pop.querySelector("#mapBuildStatus");
    function showBuilt() {
      const n = SD.MapStore ? SD.MapStore.count() : 0;
      if (n && !buildStatus.dataset.busy) buildStatus.textContent = SD.Plural(n, "%d map ready|%d maps ready");
    }
    if (buildBtn && SD.Extract) {
      if (!global.showDirectoryPicker) {
        buildBtn.disabled = true;
        buildStatus.textContent = "needs Chrome or Edge";
      }
      buildBtn.addEventListener("click", async () => {
        buildStatus.dataset.busy = "1";
        try {
          buildStatus.textContent = "Opening folder…";
          // reuse the folder already picked for the diary (or a remembered one)
          // when it's the install root, so there's no second pick
          let handle = await SD.Extract.folder(true);
          if (!handle) handle = await SD.Extract.pickFolder();
          SD.Settings.set("mapSource", "game");
          for (const r of pop.querySelectorAll('input[name="mapSource"]')) r.checked = (r.value === "game");
          pop.querySelector("#mapUrl").style.display = "none";
          const res = await SD.Extract.build({ handle, onProgress: (done, total, label) => {
            buildStatus.textContent = "Building " + done + "/" + total + (label ? " — " + label : "…");
          } });
          delete buildStatus.dataset.busy;
          buildStatus.textContent = SD.Plural(res.built, "%d map built.|%d maps built.");
          rerender();
        } catch (e) {
          delete buildStatus.dataset.busy;
          buildStatus.textContent = (e && e.name === "AbortError") ? "" : ("Couldn’t build: " + (e && e.message || e));
        }
      });
      showBuilt();
    }

    // Show already-built maps as soon as they load, and keep the diary fresh.
    if (SD.MapStore) {
      SD.MapStore.onchange = () => { rerender(); showBuilt(); };
      SD.MapStore.load();
    }
  }

  document.addEventListener("DOMContentLoaded", build);

})(typeof window !== "undefined" ? window : this);
