// The companion's book controller: the ribbons hanging from the foot of the
// book turn its pages, each page filling the left page (its navigation list)
// and the right page (its content). The mirror of UI/Journal/Book.lua's page
// registry and ribbon switching, pared to what the companion shows.

(function (global) {
  "use strict";
  const SD = global.SD;
  const UI = SD.UI;

  const Book = {};
  UI.Book = Book;

  const pages = [];
  Book.pages = pages;
  // Register a page: { key, colour, label, render(nav, main) }. `colour` is a
  // ribbon colour class (green/red/blue/amber/purple/gray).
  UI.registerPage = function (spec) { pages.push(spec); };
  function pageByKey(key) { return pages.find((p) => p.key === key); }

  Book.view = null;
  Book.sel = {};       // per-page selection (a guild name, a person's guid)

  function navEl() { return document.getElementById("nav"); }
  function mainEl() { return document.getElementById("main"); }

  // Turn to a page.
  Book.show = function (key) {
    const page = pageByKey(key) || pages[0];
    if (!page) return;
    Book.view = page.key;
    for (const r of document.querySelectorAll(".ribbon")) r.classList.toggle("on", r.dataset.key === page.key);
    Book.rerender();
    // Each page turn starts the right page at the top.
    const right = document.getElementById("page-right");
    if (right) right.scrollTop = 0;
  };

  // Re-draw the open page (after a selection within it changed).
  Book.rerender = function () {
    const page = pageByKey(Book.view);
    if (!page) return;
    const nav = navEl(), main = mainEl();
    nav.innerHTML = "";
    main.innerHTML = "";
    page.render(nav, main);
  };

  // Select something on the open page and redraw.
  Book.select = function (id) {
    Book.sel[Book.view] = id;
    Book.rerender();
  };

  // Ribbons left to right by each page's `order` (registration order ties).
  function ordered() { return pages.slice().sort((a, b) => (a.order || 99) - (b.order || 99)); }

  function buildRibbons() {
    const bar = document.getElementById("ribbons");
    bar.innerHTML = "";
    for (const page of ordered()) {
      const r = document.createElement("button");
      r.className = "ribbon " + page.colour;
      r.dataset.key = page.key;
      r.innerHTML = '<span class="ribbon-tip">' + SD.esc(page.label) + "</span>";
      r.setAttribute("aria-label", page.label);
      r.addEventListener("click", () => Book.show(page.key));
      bar.appendChild(r);
    }
  }

  // Shown once a file is loaded.
  Book.open = function (startKey) {
    const drop = document.getElementById("drop"), book = document.getElementById("book");
    if (!book || !document.getElementById("ribbons")) return;  // a bare harness has no book
    if (drop) drop.classList.add("hidden");
    book.classList.remove("hidden");
    buildRibbons();
    Book.sel = {};
    Book.show(startKey || (pages[0] && pages[0].key));
  };

  // ---- a shared page heading on the left page ---------------------------
  UI.pageHeading = function (nav, title, count) {
    const h = document.createElement("div");
    h.className = "page-title";
    h.textContent = title;
    nav.appendChild(h);
    if (count != null) {
      const c = document.createElement("div");
      c.className = "page-count";
      c.textContent = count;
      nav.appendChild(c);
    }
  };

  // A navigation row on the left page.
  UI.navRow = function (nav, opts, onClick) {
    const b = document.createElement("button");
    b.className = "nav-item" + (opts.on ? " on" : "") + (opts.special ? " nav-special" : "");
    let html = '<span class="nav-name"' + (opts.colour ? ' style="color:' + opts.colour + '"' : "") + ">" +
      SD.esc(opts.name) + "</span>";
    if (opts.meta) html += '<span class="nav-meta">' + SD.esc(opts.meta) + "</span>";
    b.innerHTML = html;
    if (onClick) b.addEventListener("click", onClick);
    nav.appendChild(b);
    return b;
  };

})(typeof window !== "undefined" ? window : this);
