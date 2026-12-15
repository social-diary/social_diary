"""A minimal, read-only CASC reader in pure Python -- enough to pull a file out
of a locally installed WoW client by its FileDataID, with no compiler and no
third-party dependencies. Written for the Forever client (build 1.60.1), tested
against a real install.

Pipeline (wowdev.wiki is the reference for every format):
    .build.info            -> the product's build-config key
    build config           -> root CKey, encoding CKey+EKey
    Data/data/*.idx        -> EKey(9) -> (archive, offset, size)
    data.NNN + BLTE        -> the file's bytes
    encoding file          -> CKey -> EKey
    root file (MFST)       -> FileDataID -> CKey

Only the read path is implemented; it never writes to the game files.
"""
import bisect
import os
import struct
import urllib.request
import zlib


def u32be(b, o=0):
    return struct.unpack_from(">I", b, o)[0]


def u32le(b, o=0):
    return struct.unpack_from("<I", b, o)[0]


# ---- BLTE -----------------------------------------------------------------
def blte_decode(data):
    if data[:4] != b"BLTE":
        raise ValueError("not BLTE")
    header_size = u32be(data, 4)
    chunks = []
    if header_size == 0:
        chunks = [(len(data) - 8, None)]
        dpos = 8
    else:
        flags = data[8]
        count = int.from_bytes(data[9:12], "big")
        pos = 12
        for _ in range(count):
            comp = u32be(data, pos)
            decomp = u32be(data, pos + 4)
            pos += 24  # 4 comp + 4 decomp + 16 checksum
            chunks.append((comp, decomp))
        dpos = header_size
    out = bytearray()
    for comp, _ in chunks:
        chunk = data[dpos:dpos + comp]
        dpos += comp
        out += _blte_chunk(chunk)
    return bytes(out)


def _blte_chunk(chunk):
    mode = chunk[0:1]
    body = chunk[1:]
    if mode == b"N":
        return body
    if mode == b"Z":
        return zlib.decompress(body)
    if mode == b"F":
        return blte_decode(body)
    if mode == b"E":
        raise ValueError("encrypted BLTE chunk (not supported)")
    raise ValueError("unknown BLTE mode %r" % mode)


# ---- the storage ----------------------------------------------------------
class Casc:
    def __init__(self, wow_path, product="wowf", verbose=False, cdn=False):
        self.data = os.path.join(wow_path, "Data")
        self.verbose = verbose
        self._archives = {}
        self.idx = {}            # ekey9(bytes) -> (archive, offset, size)
        self._enc_cache = {}     # ckey16 -> ekey16
        self._enc = None         # decoded encoding file (lazy)
        self._enc_index = None   # [(firstCKey, pageOffset)] for lazy pages
        self.root = {}           # fdid -> ckey16
        self._load_indices()
        self._bi = self._build_info(wow_path, product)
        self._bkey = self._bi["Build Key"]
        self._cfg = self._build_config(self._bkey)
        # CDN fallback for files the streamed client has not downloaded: pull
        # them loose from Blizzard's CDN (the same source the game uses),
        # caching each so re-runs do not re-fetch.
        self.cdn_hits = 0
        self._group = None
        if cdn:
            self._cdn_hosts = self._bi.get("CDN Hosts", "").split()
            self._cdn_path = self._bi.get("CDN Path", "tpr/wow")
            self._cache_dir = os.path.join(os.path.dirname(os.path.abspath(__file__)), ".cdncache")
            self._load_cdn()
        else:
            self._cdn_hosts = []
            self._cache_dir = None

    def log(self, *a):
        if self.verbose:
            print(*a)

    # .build.info -> the product's row as { column: value }
    def _build_info(self, wow_path, product):
        with open(os.path.join(wow_path, ".build.info"), encoding="utf-8") as f:
            lines = f.read().splitlines()
        hdr = [c.split("!")[0] for c in lines[0].split("|")]
        pi = hdr.index("Product")
        for ln in lines[1:]:
            c = ln.split("|")
            if len(c) > pi and c[pi] == product:
                return dict(zip(hdr, c))
        raise ValueError("product %r not in .build.info" % product)

    def _cfg_file(self, key):
        return os.path.join(self.data, "config", key[0:2], key[2:4], key)

    def _read_config(self, path):
        cfg = {}
        with open(path, encoding="utf-8") as f:
            for ln in f:
                ln = ln.strip()
                if not ln or ln.startswith("#") or "=" not in ln:
                    continue
                k, v = ln.split("=", 1)
                cfg[k.strip()] = v.strip().split()
        return cfg

    def _build_config(self, key):
        return self._read_config(self._cfg_file(key))

    # ---- CDN archive index (for files the client has not downloaded) -----
    #
    # The archive-group index (cached in Data/indices/) maps a full EKey to a
    # CDN archive and a byte range within it. The indices are already on disk;
    # only the file's own bytes are fetched, with an HTTP Range request.
    def _load_cdn(self):
        cdnkey = self._bi.get("CDN Key")
        if not cdnkey:
            return
        try:
            cfg = self._read_config(self._cfg_file(cdnkey))
            self._archives = cfg["archives"]
            grp = cfg["archive-group"][0]
            path = os.path.join(self.data, "indices", grp + ".index")
            b = self._group = open(path, "rb").read()
        except Exception:
            self._group = None
            return
        foot = b[-28:]
        self._g_blockKB, self._g_offB, self._g_sizeB, self._g_keyB = foot[11], foot[12], foot[13], foot[14]
        num = u32le(foot, 16)
        self._g_es = self._g_keyB + self._g_sizeB + self._g_offB
        self._g_bs = self._g_blockKB * 1024
        self._g_epb = self._g_bs // self._g_es
        self._g_blocks = -(-num // self._g_epb)
        toc = self._g_blocks * self._g_bs
        kb = self._g_keyB
        self._g_lastkeys = [b[toc + i * kb: toc + i * kb + kb] for i in range(self._g_blocks)]
        self.log("CDN archive index: %d entries, %d archives" % (num, len(self._archives)))

    def _group_lookup(self, ekey16):
        if not self._group:
            return None
        ek = bytes(ekey16[:self._g_keyB])
        blk = bisect.bisect_left(self._g_lastkeys, ek)
        if blk >= self._g_blocks:
            return None
        base, kb, sb, ob = blk * self._g_bs, self._g_keyB, self._g_sizeB, self._g_offB
        for i in range(self._g_epb):
            p = base + i * self._g_es
            if self._group[p:p + kb] == ek:
                size = int.from_bytes(self._group[p + kb:p + kb + sb], "big")
                off = int.from_bytes(self._group[p + kb + sb:p + kb + sb + ob], "big")
                return (off >> 32, off & 0xFFFFFFFF, size)   # archiveIndex, offset, size
        return None

    # ---- indices ----------------------------------------------------------
    def _load_indices(self):
        d = os.path.join(self.data, "data")
        idxs = sorted(f for f in os.listdir(d) if f.endswith(".idx"))
        # keep only the newest .idx per bucket (first two hex digits)
        by_bucket = {}
        for f in idxs:
            by_bucket[f[:2]] = f  # sorted -> last wins = highest version
        for f in by_bucket.values():
            self._read_idx(os.path.join(d, f))
        self.log("indices: %d entries" % len(self.idx))

    def _read_idx(self, path):
        with open(path, "rb") as fh:
            b = fh.read()
        h1 = u32le(b, 0)                 # header hash size (16)
        pos = 8 + h1
        pos = (pos + 0x0F) & ~0x0F       # align to 16
        dlen = u32le(b, pos)
        pos += 8                         # skip dlen + dhash
        end = pos + dlen
        while pos + 18 <= end:
            ekey9 = b[pos:pos + 9]
            raw = int.from_bytes(b[pos + 9:pos + 14], "big")  # 40-bit offset
            size = u32le(b, pos + 14)
            pos += 18
            if ekey9 == b"\x00" * 9:
                continue
            archive = raw >> 30
            offset = raw & 0x3FFFFFFF
            self.idx.setdefault(ekey9, (archive, offset, size))

    # ---- reading bytes by EKey -------------------------------------------
    def read_ekey(self, ekey16):
        loc = self.idx.get(bytes(ekey16[:9]))
        if loc:
            archive, offset, size = loc
            p = os.path.join(self.data, "data", "data.%03d" % archive)
            with open(p, "rb") as f:
                f.seek(offset)
                blob = f.read(size)
            # 30-byte archive entry header, then BLTE
            return blte_decode(blob[30:size])
        if self._cdn_hosts:
            return self._cdn_fetch(ekey16)
        return None

    # Fetch one file from the CDN: find its archive and byte range in the
    # local archive-group index, Range-request that slice, BLTE-decode it.
    # The fetched BLTE is cached on disk so re-runs do not re-download.
    def _cdn_fetch(self, ekey16):
        h = ekey16.hex()
        cache = os.path.join(self._cache_dir, h) if self._cache_dir else None
        raw = None
        if cache and os.path.exists(cache):
            with open(cache, "rb") as f:
                raw = f.read()
        else:
            loc = self._group_lookup(ekey16)
            if not loc:
                return None
            arc_idx, off, size = loc
            if arc_idx >= len(self._archives):
                return None
            arc = self._archives[arc_idx]
            for host in self._cdn_hosts:
                url = "http://%s/%s/data/%s/%s/%s" % (host, self._cdn_path, arc[0:2], arc[2:4], arc)
                try:
                    req = urllib.request.Request(url, headers={"Range": "bytes=%d-%d" % (off, off + size - 1)})
                    with urllib.request.urlopen(req, timeout=30) as r:
                        raw = r.read()
                    break
                except Exception:
                    continue
            if raw is None:
                return None
            self.cdn_hits += 1
            if cache:
                os.makedirs(self._cache_dir, exist_ok=True)
                with open(cache, "wb") as f:
                    f.write(raw)
        try:
            return blte_decode(raw)
        except Exception:
            return None

    # ---- encoding: CKey -> EKey ------------------------------------------
    def _load_encoding(self):
        if self._enc is not None:
            return
        ekey = bytes.fromhex(self._cfg["encoding"][1])
        self.log("decoding encoding file ...")
        self._enc = self.read_ekey(ekey)
        b = self._enc
        assert b[:2] == b"EN", "bad encoding magic"
        # 'EN' header (22 bytes): magic(2) version(1) cKeyHashSize(1)
        # eKeyHashSize(1) cKeyPageSizeKB(u16be) eKeyPageSizeKB(u16be)
        # cKeyPageCount(u32be) eKeyPageCount(u32be) unk(1) eSpecBlockSize(u32be),
        # then the ESpec string block, then the CKey page index.
        ckey_size = b[3]
        ekey_size = b[4]
        cpage_kb = u16be(b, 5)
        cpage_count = u32be(b, 9)
        espec_size = u32be(b, 18)
        pos = 22 + espec_size
        # CKey page index: cpage_count * (firstKey(ckey_size) + pageHash(16))
        self._enc_index = []
        page_data_start = pos + cpage_count * (ckey_size + 16)
        for i in range(cpage_count):
            first = b[pos:pos + ckey_size]
            pos += ckey_size + 16
            self._enc_index.append((first, page_data_start + i * cpage_kb * 1024))
        self._enc_ckey_size = ckey_size
        self._enc_ekey_size = ekey_size
        self._enc_cpage_kb = cpage_kb
        self.log("encoding: %d CKey pages" % cpage_count)

    def ckey_to_ekey(self, ckey16):
        if ckey16 in self._enc_cache:
            return self._enc_cache[ckey16]
        self._load_encoding()
        b = self._enc
        cs = self._enc_ckey_size
        # find the last page whose firstKey <= ckey
        idx = self._enc_index
        lo, hi = 0, len(idx) - 1
        page = 0
        while lo <= hi:
            mid = (lo + hi) // 2
            if idx[mid][0] <= ckey16[:cs]:
                page = mid
                lo = mid + 1
            else:
                hi = mid - 1
        start = idx[page][1]
        end = start + self._enc_cpage_kb * 1024
        pos = start
        es = self._enc_ekey_size
        while pos + 6 + cs <= end:
            key_count = b[pos]
            if key_count == 0:
                break
            ckey = b[pos + 6:pos + 6 + cs]
            ep = pos + 6 + cs
            if ckey == ckey16[:cs]:
                ekey = b[ep:ep + es]
                self._enc_cache[ckey16] = ekey
                return ekey
            pos = ep + key_count * es
        return None

    # ---- root: FileDataID -> CKey ----------------------------------------
    def _load_root(self):
        if self.root:
            return
        root_ckey = bytes.fromhex(self._cfg["root"][0])
        root_ekey = self.ckey_to_ekey(root_ckey)
        self.log("decoding root file ...")
        data = self.read_ekey(root_ekey)
        self._parse_root(data)
        self.log("root: %d files" % len(self.root))

    NO_NAME_HASH = 0x10000000
    ENUS = 0x2   # the enUS locale bit, so localized tiles resolve in English

    def _parse_root(self, b):
        self._enus = set()
        n = len(b)
        pos = 0
        version = 0
        # Post-8.2 root has a magic header 'TSFM' (0x4D465354). Version 2
        # (11.1+) splits the content flags into three fields and moves locale
        # ahead of them, giving a 17-byte block header; version 1 keeps the
        # 12-byte [num, contentFlags, localeFlags]. Older roots are headerless.
        if u32le(b, 0) == 0x4D465354:
            header_size = u32le(b, 4)
            version = u32le(b, 8)
            pos = header_size if header_size else 12
        while pos + (17 if version >= 2 else 12) <= n:
            num = u32le(b, pos)
            if version >= 2:
                locale = u32le(b, pos + 4)
                unk1, unk2, unk3 = u32le(b, pos + 8), u32le(b, pos + 12), b[pos + 16]
                content_flags = unk1 | unk2 | (unk3 << 17)
                pos += 17
            else:
                content_flags = u32le(b, pos + 4)
                locale = u32le(b, pos + 8)
                pos += 12
            if num == 0 or num > n:
                break
            # FileDataID deltas -> absolute ids
            fdids = []
            cur = -1
            for i in range(num):
                cur += u32le(b, pos) + 1
                pos += 4
                fdids.append(cur)
            # content keys (16 bytes each). A localized file appears in several
            # locale blocks with different keys; prefer the enUS one so maps
            # read in English (and match the client's downloaded tiles).
            is_enus = bool(locale & self.ENUS)
            for i in range(num):
                fd = fdids[i]
                if fd not in self.root:
                    self.root[fd] = b[pos:pos + 16]
                    if is_enus:
                        self._enus.add(fd)
                elif is_enus and fd not in self._enus:
                    self.root[fd] = b[pos:pos + 16]
                    self._enus.add(fd)
                pos += 16
            # name hashes (8 bytes each) unless the block is name-hash-free
            if not (content_flags & self.NO_NAME_HASH):
                pos += num * 8

    def read_fdid(self, fdid):
        self._load_root()
        ck = self.root.get(fdid)
        if not ck:
            return None
        ek = self.ckey_to_ekey(ck)
        if not ek:
            return None
        return self.read_ekey(ek)

    def close(self):
        self._enc = None
        self.idx = {}


def u16be(b, o=0):
    return struct.unpack_from(">H", b, o)[0]


# ---- self-test ------------------------------------------------------------
# Usage: python casc.py "<wow install root>" [fileDataID ...]
if __name__ == "__main__":
    import sys
    args = [a for a in sys.argv[1:] if not a.isdigit()]
    fdids = [int(a) for a in sys.argv[1:] if a.isdigit()] or [8073169]
    wow = args[0] if args else r"G:\World of Warcraft"
    c = Casc(wow, verbose=True)
    print("build:", (c._cfg.get("build-name") or [""])[0])
    c._load_root()
    print("root: %d files" % len(c.root))
    for fdid in fdids:
        data = c.read_fdid(fdid)
        if data:
            print("FileDataID %d -> %d bytes, magic %r %s"
                  % (fdid, len(data), data[:4], "(a BLP image)" if data[:4] == b"BLP2" else ""))
        else:
            ck = c.root.get(fdid)
            print("FileDataID %d -> %s" % (fdid, "not in local storage (streamed; not downloaded)"
                                           if ck else "not in this build's root"))
