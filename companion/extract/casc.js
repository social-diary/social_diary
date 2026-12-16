// A minimal, read-only CASC reader in the browser -- enough to pull a file out
// of a locally installed WoW (Forever) client by its FileDataID, so the
// companion can build the real zone maps itself, with no Python and nothing
// uploaded. A faithful port of companion/tools/casc.py.
//
// Pipeline (wowdev.wiki is the reference for every format):
//     .build.info            -> the product's build-config key
//     build config           -> root CKey, encoding CKey+EKey
//     Data/data/*.idx        -> EKey(9) -> (archive, offset, size)
//     data.NNN + BLTE        -> the file's bytes
//     encoding file          -> CKey -> EKey
//     root file (TSFM)       -> FileDataID -> CKey
//
// It reads bytes through a "source" the caller supplies: the same code runs off
// the File System Access directory handle (production) and off a localhost
// server rooted at the game folder (the test harness). A source is:
//     read(path)              -> Promise<Uint8Array>            (whole file)
//     readRange(path,off,len) -> Promise<Uint8Array>           (a byte slice)
//     list(dirPath)           -> Promise<string[]>             (file names)

(function (global) {
  "use strict";
  const SD = global.SD || (global.SD = {});

  const dv = (b) => new DataView(b.buffer, b.byteOffset, b.byteLength);
  function u32be(b, o) { return dv(b).getUint32(o, false); }
  function u32le(b, o) { return dv(b).getUint32(o, true); }
  function u16be(b, o) { return dv(b).getUint16(o, false); }
  function hex(b, o, n) { let s = ""; for (let i = 0; i < n; i++) { const v = b[o + i]; s += (v < 16 ? "0" : "") + v.toString(16); } return s; }
  // lexicographic compare of two byte ranges (a[ao..ao+n] vs b[bo..bo+n])
  function cmp(a, ao, bb, bo, n) {
    for (let i = 0; i < n; i++) { const d = a[ao + i] - bb[bo + i]; if (d) return d; }
    return 0;
  }

  // ---- BLTE --------------------------------------------------------------
  async function inflate(bytes) {
    const ds = new DecompressionStream("deflate");         // zlib (RFC1950)
    const stream = new Blob([bytes]).stream().pipeThrough(ds);
    return new Uint8Array(await new Response(stream).arrayBuffer());
  }

  async function blteDecode(data) {
    if (!(data[0] === 0x42 && data[1] === 0x4C && data[2] === 0x54 && data[3] === 0x45)) throw new Error("not BLTE");
    const headerSize = u32be(data, 4);
    const chunks = [];
    let dpos;
    if (headerSize === 0) {
      chunks.push(data.length - 8);
      dpos = 8;
    } else {
      const count = (data[9] << 16) | (data[10] << 8) | data[11];
      let pos = 12;
      for (let i = 0; i < count; i++) { chunks.push(u32be(data, pos)); pos += 24; } // comp(4) decomp(4) md5(16)
      dpos = headerSize;
    }
    const parts = [];
    let total = 0;
    for (const comp of chunks) {
      const chunk = data.subarray(dpos, dpos + comp);
      dpos += comp;
      const out = await blteChunk(chunk);
      parts.push(out); total += out.length;
    }
    const all = new Uint8Array(total);
    let o = 0;
    for (const p of parts) { all.set(p, o); o += p.length; }
    return all;
  }

  async function blteChunk(chunk) {
    const mode = chunk[0], body = chunk.subarray(1);
    if (mode === 0x4E) return body;                 // 'N' raw
    if (mode === 0x5A) return inflate(body);        // 'Z' zlib
    if (mode === 0x46) return blteDecode(body);     // 'F' recursive frame
    if (mode === 0x45) throw new Error("encrypted BLTE chunk (not supported)");
    throw new Error("unknown BLTE mode " + mode);
  }

  // ---- the storage -------------------------------------------------------
  class Casc {
    constructor(source, opts) {
      this.source = source;
      this.product = (opts && opts.product) || "wowf";
      this.onlog = (opts && opts.onlog) || null;
      this.idx = new Map();        // ekey9 hex -> [archive, offset, size]
      this.encCache = new Map();   // ckey hex -> ekey (Uint8Array)
      this.enc = null;
      this.encIndex = null;
      this.root = null;            // Map fdid -> ckey (Uint8Array 16)
    }
    log() { if (this.onlog) this.onlog(Array.prototype.join.call(arguments, " ")); }

    async open() {
      this.bi = await this._buildInfo();
      this.cfg = await this._readConfig("Data/config/" + keyPath(this.bi["Build Key"]));
      await this._loadIndices();
      this.log("indices: " + this.idx.size + " entries");
    }

    async _text(path) { return new TextDecoder().decode(await this.source.read(path)); }

    async _buildInfo() {
      const lines = (await this._text(".build.info")).split(/\r?\n/).filter((l) => l.length);
      const hdr = lines[0].split("|").map((c) => c.split("!")[0]);
      const pi = hdr.indexOf("Product");
      for (let i = 1; i < lines.length; i++) {
        const c = lines[i].split("|");
        if (c.length > pi && c[pi] === this.product) {
          const row = {}; hdr.forEach((h, j) => { row[h] = c[j]; }); return row;
        }
      }
      throw new Error("product " + this.product + " not in .build.info");
    }

    async _readConfig(path) {
      const cfg = {};
      for (const raw of (await this._text(path)).split(/\r?\n/)) {
        const ln = raw.trim();
        if (!ln || ln[0] === "#" || ln.indexOf("=") < 0) continue;
        const i = ln.indexOf("=");
        cfg[ln.slice(0, i).trim()] = ln.slice(i + 1).trim().split(/\s+/);
      }
      return cfg;
    }

    // ---- indices ---------------------------------------------------------
    async _loadIndices() {
      const names = (await this.source.list("Data/data")).filter((f) => /\.idx$/i.test(f));
      const byBucket = new Map();
      for (const f of names.sort()) byBucket.set(f.slice(0, 2), f);  // sorted -> newest wins
      for (const f of byBucket.values()) await this._readIdx("Data/data/" + f);
    }

    async _readIdx(path) {
      const b = await this.source.read(path);
      const h1 = u32le(b, 0);
      let pos = 8 + h1;
      pos = (pos + 0x0F) & ~0x0F;
      const dlen = u32le(b, pos);
      pos += 8;
      const end = pos + dlen;
      while (pos + 18 <= end) {
        const ek = hex(b, pos, 9);
        const raw = (b[pos + 9] * 0x100000000) + (b[pos + 10] << 24 >>> 0) + (b[pos + 11] << 16) + (b[pos + 12] << 8) + b[pos + 13]; // 40-bit BE
        const size = u32le(b, pos + 14);
        pos += 18;
        if (ek === "000000000000000000") continue;
        const archive = Math.floor(raw / 0x40000000);     // raw >> 30
        const offset = raw % 0x40000000;                  // raw & 0x3FFFFFFF
        if (!this.idx.has(ek)) this.idx.set(ek, [archive, offset, size]);
      }
    }

    // ---- reading bytes by EKey ------------------------------------------
    async readEkey(ekey16) {
      const loc = this.idx.get(hex(ekey16, 0, 9));
      if (!loc) return null;
      const [archive, offset, size] = loc;
      const path = "Data/data/data." + String(archive).padStart(3, "0");
      const blob = await this.source.readRange(path, offset, size);
      return blteDecode(blob.subarray(30, size));         // 30-byte archive entry header, then BLTE
    }

    // ---- encoding: CKey -> EKey -----------------------------------------
    async _loadEncoding() {
      if (this.enc) return;
      const ekey = fromHex(this.cfg.encoding[1]);
      this.log("decoding encoding file ...");
      const b = this.enc = await this.readEkey(ekey);
      if (!(b[0] === 0x45 && b[1] === 0x4E)) throw new Error("bad encoding magic");
      const ckeySize = b[3], ekeySize = b[4];
      const cpageKB = u16be(b, 5);
      const cpageCount = u32be(b, 9);
      const especSize = u32be(b, 18);
      let pos = 22 + especSize;
      const pageDataStart = pos + cpageCount * (ckeySize + 16);
      this.encIndex = [];
      for (let i = 0; i < cpageCount; i++) {
        this.encIndex.push([pos, pageDataStart + i * cpageKB * 1024]);   // [firstKeyOffset, pageOffset]
        pos += ckeySize + 16;
      }
      this.encCkeySize = ckeySize; this.encEkeySize = ekeySize; this.encCpageKB = cpageKB;
      this.log("encoding: " + cpageCount + " CKey pages");
    }

    async ckeyToEkey(ckey16) {
      const key = hex(ckey16, 0, 16);
      const hit = this.encCache.get(key);
      if (hit) return hit;
      await this._loadEncoding();
      const b = this.enc, cs = this.encCkeySize, es = this.encEkeySize, idx = this.encIndex;
      let lo = 0, hi = idx.length - 1, page = 0;
      while (lo <= hi) {
        const mid = (lo + hi) >> 1;
        if (cmp(b, idx[mid][0], ckey16, 0, cs) <= 0) { page = mid; lo = mid + 1; } else hi = mid - 1;
      }
      let pos = idx[page][1];
      const pageEnd = pos + this.encCpageKB * 1024;
      while (pos + 6 + cs <= pageEnd) {
        const keyCount = b[pos];
        if (keyCount === 0) break;
        const cp = pos + 6;
        if (cmp(b, cp, ckey16, 0, cs) === 0) {
          const ekey = b.slice(cp + cs, cp + cs + es);
          this.encCache.set(key, ekey);
          return ekey;
        }
        pos = cp + cs + keyCount * es;
      }
      return null;
    }

    // ---- root: FileDataID -> CKey ---------------------------------------
    async _loadRoot() {
      if (this.root) return;
      const rootCkey = fromHex(this.cfg.root[0]);
      const rootEkey = await this.ckeyToEkey(rootCkey);
      this.log("decoding root file ...");
      const data = await this.readEkey(rootEkey);
      this._parseRoot(data);
      this.log("root: " + this.root.size + " files");
    }

    _parseRoot(b) {
      const NO_NAME_HASH = 0x10000000, ENUS = 0x2;
      const root = this.root = new Map();
      const enus = new Set();
      const n = b.length;
      let pos = 0, version = 0;
      if (u32le(b, 0) === 0x4D465354) {               // 'TSFM'
        const headerSize = u32le(b, 4);
        version = u32le(b, 8);
        pos = headerSize ? headerSize : 12;
      }
      const hdrLen = version >= 2 ? 17 : 12;
      while (pos + hdrLen <= n) {
        const num = u32le(b, pos);
        let contentFlags, locale;
        if (version >= 2) {
          locale = u32le(b, pos + 4);
          const unk1 = u32le(b, pos + 8), unk2 = u32le(b, pos + 12), unk3 = b[pos + 16];
          contentFlags = (unk1 | unk2 | (unk3 << 17)) >>> 0;
          pos += 17;
        } else {
          contentFlags = u32le(b, pos + 4);
          locale = u32le(b, pos + 8);
          pos += 12;
        }
        if (num === 0 || num > n) break;
        const fdids = new Array(num);
        let cur = -1;
        for (let i = 0; i < num; i++) { cur += u32le(b, pos) + 1; pos += 4; fdids[i] = cur; }
        const isEnus = (locale & ENUS) !== 0;
        for (let i = 0; i < num; i++) {
          const fd = fdids[i];
          if (!root.has(fd)) { root.set(fd, b.slice(pos, pos + 16)); if (isEnus) enus.add(fd); }
          else if (isEnus && !enus.has(fd)) { root.set(fd, b.slice(pos, pos + 16)); enus.add(fd); }
          pos += 16;
        }
        if (!(contentFlags & NO_NAME_HASH)) pos += num * 8;
      }
    }

    async readFDID(fdid) {
      await this._loadRoot();
      const ck = this.root.get(fdid);
      if (!ck) return null;
      const ek = await this.ckeyToEkey(ck);
      if (!ek) return null;
      return this.readEkey(ek);
    }
  }

  function fromHex(s) {
    const n = s.length / 2, b = new Uint8Array(n);
    for (let i = 0; i < n; i++) b[i] = parseInt(s.substr(i * 2, 2), 16);
    return b;
  }
  function keyPath(key) { return key.slice(0, 2) + "/" + key.slice(2, 4) + "/" + key; }

  SD.Casc = Casc;
  SD.casc = { blteDecode, inflate, fromHex };

})(typeof window !== "undefined" ? window : this);
