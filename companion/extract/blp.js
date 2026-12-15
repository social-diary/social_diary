// A BLP2 decoder in the browser: WoW's texture format -> RGBA pixels, so the
// companion can draw the real map tiles on a canvas. Pillow decoded these in
// the Python extractor; this is the same job in JS. Handles the three BLP2
// encodings used by map art: palettized (RAW1), DXT (BC1/2/3), and raw BGRA
// (RAW3). Reads only mip 0 (the full-resolution image).
//
// Reference: wowdev.wiki/BLP.

(function (global) {
  "use strict";
  const SD = global.SD || (global.SD = {});

  function u32le(b, o) { return (b[o] | (b[o + 1] << 8) | (b[o + 2] << 16) | (b[o + 3] << 24)) >>> 0; }

  // RGB565 -> [r,g,b] 8-bit
  function c565(c) {
    let r = (c >> 11) & 0x1F, g = (c >> 5) & 0x3F, b = c & 0x1F;
    return [(r << 3) | (r >> 2), (g << 2) | (g >> 4), (b << 3) | (b >> 2)];
  }

  // Decode one DXT colour block (8 bytes) into 16 RGB triples; alpha from the
  // 1-bit mode is applied only when dxt1 is true (else colours stay opaque).
  function colourBlock(b, o, dxt1, out) {
    const c0 = b[o] | (b[o + 1] << 8), c1 = b[o + 2] | (b[o + 3] << 8);
    const a = c565(c0), c = c565(c1);
    const pal = [a, c, [0, 0, 0], [0, 0, 0]];
    const punch = dxt1 && c0 <= c1;        // 3-colour + transparent mode
    if (!punch) {
      pal[2] = [(2 * a[0] + c[0]) / 3 | 0, (2 * a[1] + c[1]) / 3 | 0, (2 * a[2] + c[2]) / 3 | 0];
      pal[3] = [(a[0] + 2 * c[0]) / 3 | 0, (a[1] + 2 * c[1]) / 3 | 0, (a[2] + 2 * c[2]) / 3 | 0];
    } else {
      pal[2] = [(a[0] + c[0]) >> 1, (a[1] + c[1]) >> 1, (a[2] + c[2]) >> 1];
      pal[3] = [0, 0, 0];
    }
    for (let i = 0; i < 16; i++) {
      const idx = (b[o + 4 + (i >> 2)] >> ((i & 3) * 2)) & 3;
      const p = pal[idx];
      out[i * 4] = p[0]; out[i * 4 + 1] = p[1]; out[i * 4 + 2] = p[2];
      out[i * 4 + 3] = (punch && idx === 3) ? 0 : 255;
    }
  }

  function decode(data) {
    if (!(data[0] === 0x42 && data[1] === 0x4C && data[2] === 0x50 && data[3] === 0x32)) throw new Error("not BLP2");
    const compression = data[8], alphaDepth = data[9], alphaType = data[10];
    const width = u32le(data, 12), height = u32le(data, 16);
    const mipOffset = u32le(data, 20);     // mipOffsets[0]
    const rgba = new Uint8ClampedArray(width * height * 4);

    if (compression === 2) {               // DXTC
      const dxt1 = alphaType === 0, dxt3 = alphaType === 1, dxt5 = alphaType === 7;
      const blockBytes = dxt1 ? 8 : 16;
      const cols = Math.ceil(width / 4), rows = Math.ceil(height / 4);
      const tmp = new Uint8ClampedArray(64);
      let o = mipOffset;
      for (let by = 0; by < rows; by++) {
        for (let bx = 0; bx < cols; bx++) {
          let alpha = null, co = o;
          if (dxt3) { co = o + 8; }
          else if (dxt5) { co = o + 8; }
          colourBlock(data, co, dxt1, tmp);
          if (dxt3) {
            alpha = (i) => { const v = (data[o + (i >> 1)] >> ((i & 1) * 4)) & 0x0F; return (v << 4) | v; };
          } else if (dxt5) {
            const a0 = data[o], a1 = data[o + 1];
            const av = [a0, a1, 0, 0, 0, 0, 0, 0];
            if (a0 > a1) { for (let k = 1; k <= 6; k++) av[k + 1] = ((6 - k) * a0 + k * a1) / 7 | 0; }
            else { for (let k = 1; k <= 4; k++) av[k + 1] = ((4 - k) * a0 + k * a1) / 5 | 0; av[6] = 0; av[7] = 255; }
            const ab = o + 2;                 // 6 bytes = 48 bits = 16 * 3-bit indices, little-endian
            alpha = (i) => {
              const bit = i * 3, byte = bit >> 3, sh = bit & 7;
              const v = (data[ab + byte] | (data[ab + byte + 1] << 8)) >> sh;
              return av[v & 7];
            };
          }
          for (let py = 0; py < 4; py++) {
            const y = by * 4 + py; if (y >= height) break;
            for (let px = 0; px < 4; px++) {
              const x = bx * 4 + px; if (x >= width) break;
              const i = py * 4 + px, d = (y * width + x) * 4;
              rgba[d] = tmp[i * 4]; rgba[d + 1] = tmp[i * 4 + 1]; rgba[d + 2] = tmp[i * 4 + 2];
              rgba[d + 3] = alpha ? alpha(i) : tmp[i * 4 + 3];
            }
          }
          o += blockBytes;
        }
      }
    } else if (compression === 1) {        // RAW1: palette indices + alpha bitmap
      const pal = []; // BGRA entries at offset 148, 256 * 4
      for (let i = 0; i < 256; i++) { const p = 148 + i * 4; pal.push([data[p + 2], data[p + 1], data[p]]); }
      const n = width * height;
      let ao = mipOffset + n;              // alpha bitmap follows the index block
      for (let i = 0; i < n; i++) {
        const c = pal[data[mipOffset + i]] || [0, 0, 0];
        let al = 255;
        if (alphaDepth === 8) al = data[ao + i];
        else if (alphaDepth === 1) al = ((data[ao + (i >> 3)] >> (i & 7)) & 1) ? 255 : 0;
        else if (alphaDepth === 4) { const v = (data[ao + (i >> 1)] >> ((i & 1) * 4)) & 0x0F; al = (v << 4) | v; }
        rgba[i * 4] = c[0]; rgba[i * 4 + 1] = c[1]; rgba[i * 4 + 2] = c[2]; rgba[i * 4 + 3] = al;
      }
    } else if (compression === 3) {        // RAW3: BGRA straight
      const n = width * height;
      for (let i = 0; i < n; i++) {
        const p = mipOffset + i * 4;
        rgba[i * 4] = data[p + 2]; rgba[i * 4 + 1] = data[p + 1]; rgba[i * 4 + 2] = data[p]; rgba[i * 4 + 3] = data[p + 3];
      }
    } else {
      throw new Error("unsupported BLP2 compression " + compression);
    }
    return { width, height, rgba };
  }

  SD.BLP = { decode };

})(typeof window !== "undefined" ? window : this);
