// Unpacks the addon's delta-encoded time series (the mirror of Core/Series.lua
// in the addon): a string of "dt,dv" pairs joined by ";", the first pair
// absolute and each after it a delta from the one before. Gold is kept this
// way (copper), and each profession's skill. Returns [{ t, v }], oldest first.

(function (global) {
  "use strict";

  function unpack(packed) {
    const list = [];
    if (typeof packed !== "string" || packed === "") return list;
    let t = 0, v = 0, first = true;
    for (const chunk of packed.split(";")) {
      const m = chunk.match(/^(-?\d+),(-?\d+)$/);
      if (!m) continue;
      const dt = parseInt(m[1], 10), dv = parseInt(m[2], 10);
      if (first) { t = dt; v = dv; first = false; }
      else { t += dt; v += dv; }
      list.push({ t: t, v: v });
    }
    return list;
  }

  global.Series = { unpack: unpack };
})(typeof window !== "undefined" ? window : this);
