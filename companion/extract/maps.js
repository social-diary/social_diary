// Build a real zone map on a canvas from the client's CASC storage -- the
// browser port of companion/tools/extract_maps.py's compositor. Given a map's
// metadata (the base art-layer tiles, and any exploration overlays) it reads
// each tile through the Casc reader (extract/casc.js), decodes it (extract/
// blp.js), draws it at its place, and crops to the map's true pixel size so the
// route's 0..1 coordinates line up. The result is a canvas the caller can turn
// into a blob and cache.

(function (global) {
  "use strict";
  const SD = global.SD || (global.SD = {});

  const TILE = 256;
  const PAPER = "rgb(219,196,148)";       // Style.PAPER: unexplored edges read as parchment
  const YARD_SCALE = 2;

  function scratchFor(rgba, w, h) {
    const cv = document.createElement("canvas");
    cv.width = w; cv.height = h;
    cv.getContext("2d").putImageData(new ImageData(rgba, w, h), 0, 0);
    return cv;
  }

  // Draw a decoded tile (BLP bytes) onto ctx at (dx,dy), scaled to (dw,dh) if
  // given. Returns true if it drew, false if the tile was missing/undecodable.
  async function drawTile(ctx, casc, tile, dx, dy, dw, dh, misses) {
    let data;
    try {
      data = (typeof tile === "number") ? await casc.readFDID(tile) : await casc.readBundled(tile);
    } catch (e) { data = null; }
    if (!data) { if (misses) misses.push(tile); return false; }
    let img;
    try { img = SD.BLP.decode(data); } catch (e) { if (misses) misses.push(tile); return false; }
    const scratch = scratchFor(img.rgba, img.width, img.height);
    if (dw && (dw !== img.width || dh !== img.height)) ctx.drawImage(scratch, dx, dy, dw, dh);
    else ctx.drawImage(scratch, dx, dy);
    return true;
  }

  async function buildOverlay(ctx, casc, w, h, fids, ox, oy, misses) {
    const cols = Math.max(1, Math.ceil(w / TILE));
    for (let i = 0; i < fids.length; i++) {
      await drawTile(ctx, casc, fids[i], ox + (i % cols) * TILE, oy + Math.floor(i / cols) * TILE, 0, 0, misses);
    }
  }

  // A full map: base art layer, then exploration overlays, cropped to (w,h).
  async function buildFull(casc, info, overlays, onTile) {
    const cols = info.cols, rows = info.rows;
    const canvas = document.createElement("canvas");
    canvas.width = cols * TILE; canvas.height = rows * TILE;
    const ctx = canvas.getContext("2d");
    ctx.fillStyle = PAPER; ctx.fillRect(0, 0, canvas.width, canvas.height);
    const misses = [];
    let done = 0;
    const total = info.tiles.length + (overlays || []).reduce((s, o) => s + o[4].length, 0);
    for (let i = 0; i < info.tiles.length; i++) {
      await drawTile(ctx, casc, info.tiles[i], (i % cols) * TILE, Math.floor(i / cols) * TILE, 0, 0, misses);
      if (onTile) onTile(++done, total);
    }
    for (const o of (overlays || [])) {
      await buildOverlay(ctx, casc, o[0], o[1], o[4], o[2], o[3], misses);
      if (onTile) onTile(done += o[4].length, total);
    }
    return cropped(canvas, info.w, info.h, misses, total);
  }

  // A yard-positioned floor (ArtForever): tiles placed and sized by yard.
  async function buildYards(casc, info, onTile) {
    const W = Math.max(1, Math.round(info.w * YARD_SCALE)), H = Math.max(1, Math.round(info.h * YARD_SCALE));
    const canvas = document.createElement("canvas");
    canvas.width = W; canvas.height = H;
    const ctx = canvas.getContext("2d");
    ctx.fillStyle = PAPER; ctx.fillRect(0, 0, W, H);
    const misses = [];
    let done = 0;
    for (const [fd, x, y, tw, th] of info.tiles) {
      await drawTile(ctx, casc, Number(fd), Math.round(x * YARD_SCALE), Math.round(y * YARD_SCALE),
        Math.max(1, Math.round(tw * YARD_SCALE)), Math.max(1, Math.round(th * YARD_SCALE)), misses);
      if (onTile) onTile(++done, info.tiles.length);
    }
    return { canvas, misses, total: info.tiles.length };
  }

  function cropped(canvas, w, h, misses, total) {
    if (w && h && (w !== canvas.width || h !== canvas.height)) {
      const out = document.createElement("canvas");
      out.width = w; out.height = h;
      out.getContext("2d").drawImage(canvas, 0, 0);
      return { canvas: out, misses, total };
    }
    return { canvas, misses, total };
  }

  async function build(casc, info, overlays, onTile) {
    if (info.yards) return buildYards(casc, info, onTile);
    return buildFull(casc, info, overlays, onTile);
  }

  SD.MapBuilder = { build, buildFull, buildYards, TILE };

})(typeof window !== "undefined" ? window : this);
