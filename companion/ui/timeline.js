// The companion's timeline renderer -- the mirror of UI/Journal/Timeline.lua,
// in the browser's terms. It turns Timeline.For(guid)'s items into page lines:
// a day's label on a strip, episodes with their details, dungeon runs on a
// taped card, your notes on handwritten slips, and the moments inside an
// episode hung off an ink bracket, drawn when open and dashed when folded.

(function (global) {
  "use strict";
  const SD = global.SD;
  const UI = SD.UI;
  const { Fmt, Format } = SD;

  // Episodes the reader has opened, by a stable key. Not saved, so every
  // load starts folded (TLN-7).
  const open = new Set();
  function keyOf(item) {
    // The session/visit/match object identity is lost across a re-read, so
    // key by kind + time, which is stable for one loaded file.
    return item.kind + ":" + item.time + ":" + (item.session && item.session.id || item.visit && item.visit.startedAt || item.match && item.match.startedAt || "");
  }

  const Openable = (item) =>
    SD.TimelineText.IsEpisode(item) && item.hidden > 0 && item.kind !== "visit" && item.kind !== "match";

  function el(tag, cls, html) {
    const e = document.createElement(tag);
    if (cls) e.className = cls;
    if (html != null) e.innerHTML = html;
    return e;
  }

  // ---- one line -----------------------------------------------------------
  function dayHeader(time, now) {
    const row = el("div", "tl-day");
    row.innerHTML = '<span class="tl-paraph"></span>' +
      '<span class="day-label display">' + SD.esc(Format.DayLabel(time, now)) + "</span>" +
      '<span class="tl-rule"></span>';
    return row;
  }

  // A dungeon/raid visit as a taped card (TLN-4).
  function visitCard(item, guid) {
    const d = SD.DescribeItem(item, guid);
    const visit = item.visit;
    const card = el("div", "visit-card");
    const bosses = SD.values(visit.bossesKilled);
    const losses = [];
    if ((visit.deaths || 0) > 0) losses.push(SD.Plural(visit.deaths, "%d death|%d deaths"));
    const wipes = SD.DungeonRun.Wipes(visit);
    if (wipes > 0) losses.push(SD.Plural(wipes, "%d wipe|%d wipes"));
    let aside = Format.Duration(item.seconds);
    if (visit.difficulty && visit.difficulty !== "Normal") aside = Fmt("%1$s, %2$s", aside, visit.difficulty);
    if (losses.length) aside = Fmt("%1$s, %2$s", aside, SD.TimelineText.Join(losses));

    const others = SD.TimelineText.OtherMembers(visit, guid);
    let party = "";
    others.slice(0, 4).forEach((m, i) => {
      const name = m.first || "someone";
      const label = (i === 3 && others.length > 4) ? Fmt("%1$s +%2$d", name, others.length - 4) : name;
      party += '<span class="party-member">' + UI.classDot(m.class) + SD.esc(label) + "</span>";
    });

    card.innerHTML =
      '<span class="card-tape"></span>' +
      UI.medallion(visit.name, 36) +
      '<div class="visit-body">' +
        '<div class="visit-title display">' + SD.esc(visit.name || "An instance") +
          UI.pips(bosses.length, visit.bossTotal) + "</div>" +
        '<div class="visit-aside">' + SD.esc(aside) + "</div>" +
        (party ? '<div class="visit-party">' + party + "</div>" : "") +
      "</div>";
    if (d.full) card.title = SD.plainLinks(d.full);
    return card;
  }

  // A note the user wrote, on a handwritten slip.
  function noteSlip(note, guid) {
    const [text, full] = SD.TimelineText.DescribeNote(note, guid);
    const slip = el("div", "note-slip");
    slip.innerHTML = '<span class="slip-tape"></span><span class="hand">' + SD.esc(text) + "</span>";
    slip.title = SD.plainLinks(full);
    return slip;
  }

  // A plain moment / top-level row line.
  function momentLine(item, guid, depth) {
    const d = SD.DescribeItem(item, guid);
    const row = el("div", "tl-line" + (depth ? " depth" : ""));
    const isEp = SD.TimelineText.IsEpisode(item);
    row.innerHTML =
      '<span class="tl-when">' + SD.esc(d.when || "") + "</span>" +
      '<span class="tl-icon">' + (d.icon ? UI.icon(d.icon, 15) : "") + "</span>" +
      '<span class="tl-text ' + (isEp ? "strong" : "") + '">' + SD.inkify(d.text || "") +
        (d.sub ? '<span class="tl-sub">' + SD.inkify(d.sub) + "</span>" : "") + "</span>";
    if (d.full) row.title = SD.plainLinks(d.full);
    return row;
  }

  // ---- an episode and everything under it --------------------------------
  function renderItem(container, item, guid, depth) {
    if (item.kind === "visit") {
      container.appendChild(visitCard(item, guid));
      renderChildren(container, item, item.lines || [], guid, depth + 1, false);
      renderNotes(container, item, guid, depth + 1);
      return;
    }
    if (item.kind === "note") { container.appendChild(noteSlip(item.note, guid)); return; }
    if (item.kind === "aside") { container.appendChild(momentLine(item, guid, depth)); return; }

    const openable = Openable(item);
    const head = momentLine(item, guid, depth);
    if (openable) {
      head.classList.add("foldable");
      const isOpen = open.has(keyOf(item));
      head.classList.toggle("open", isOpen);
      const hint = isOpen ? "Click to fold it up again." : Fmt("Click to show all %d.", item.all.length);
      head.title = (head.title ? head.title + "\n" : "") + hint;
      head.addEventListener("click", () => {
        const k = keyOf(item);
        if (open.has(k)) open.delete(k); else open.add(k);
        UI.refreshTimeline();
      });
    }
    container.appendChild(head);
    renderNotes(container, item, guid, depth + 1);

    if (SD.TimelineText.IsEpisode(item)) {
      const isOpen = open.has(keyOf(item));
      const children = openable ? (isOpen ? item.all : item.lines) : item.lines;
      renderChildren(container, item, children || [], guid, depth + 1, openable && !isOpen);
    }
  }

  function renderChildren(container, episode, children, guid, depth, dashed) {
    if (!children.length) return;
    const wrap = el("div", "tl-bracket" + (dashed ? " dashed" : ""));
    for (const child of children) renderItem(wrap, child, guid, depth);
    container.appendChild(wrap);
  }

  function renderNotes(container, episode, guid, depth) {
    for (const note of (episode.notes || [])) container.appendChild(noteSlip(note, guid));
    for (const aside of (episode.asides || [])) container.appendChild(momentLine(aside, guid, depth));
  }

  // ---- the whole timeline for one person ---------------------------------
  let currentGuid = null, currentHost = null;

  UI.renderTimeline = function (host, guid) {
    currentGuid = guid; currentHost = host;
    host.innerHTML = "";
    const items = SD.Timeline.For(guid);
    const now = SD.Now();
    if (!items.length) {
      host.appendChild(el("div", "empty", "Nothing kept with them yet."));
      return;
    }
    let lastDay = null;
    for (const item of items) {
      if (!item.depth) {
        const day = UI.dayKey(item.time);
        if (day !== lastDay) { host.appendChild(dayHeader(item.time, now)); lastDay = day; }
      }
      renderItem(host, item, guid, 0);
    }
  };

  UI.dayKey = (t) => { const d = new Date(Number(t) * 1000); return d.getFullYear() + "-" + d.getMonth() + "-" + d.getDate(); };

  UI.refreshTimeline = function () {
    if (currentHost && currentGuid) UI.renderTimeline(currentHost, currentGuid);
  };

})(typeof window !== "undefined" ? window : this);
