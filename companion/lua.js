// A small parser for WoW SavedVariables files: pure Lua data, no code. It
// reads the top-level `Name = { ... }` assignments social_diary.lua holds and
// returns them as a plain object. Keys may be ["strings"], [numbers] or bare
// identifiers; values are tables, strings, numbers, booleans or nil. This is
// a data reader, not a Lua interpreter: there are no functions or expressions
// in a SavedVariables file to run.
//
// A table with only 1..n integer keys comes back as an Array; otherwise as an
// object (its numeric keys turned to strings, as JavaScript objects do).

(function (global) {
  "use strict";

  function Scanner(text) {
    this.s = text;
    this.i = 0;
    this.n = text.length;
  }

  Scanner.prototype.skip = function () {
    const s = this.s;
    while (this.i < this.n) {
      const c = s.charCodeAt(this.i);
      // space, tab, CR, LF
      if (c === 32 || c === 9 || c === 13 || c === 10) { this.i++; continue; }
      // Lua line comment: -- ... to end of line
      if (c === 45 && s.charCodeAt(this.i + 1) === 45) {
        this.i += 2;
        while (this.i < this.n && s.charCodeAt(this.i) !== 10) this.i++;
        continue;
      }
      break;
    }
  };

  Scanner.prototype.peek = function () { return this.s[this.i]; };

  Scanner.prototype.error = function (msg) {
    const around = this.s.slice(Math.max(0, this.i - 30), this.i + 30);
    throw new Error("SavedVariables parse error at " + this.i + ": " + msg + " near …" + around + "…");
  };

  // A double-quoted Lua string with the usual escapes.
  Scanner.prototype.readString = function () {
    const s = this.s;
    if (s[this.i] !== '"') this.error('expected a string');
    this.i++;
    let out = "";
    while (this.i < this.n) {
      const ch = s[this.i++];
      if (ch === '"') return out;
      if (ch === "\\") {
        const e = s[this.i++];
        if (e === "n") out += "\n";
        else if (e === "t") out += "\t";
        else if (e === "r") out += "\r";
        else if (e === "a" || e === "b" || e === "f" || e === "v") out += "";
        else if (e >= "0" && e <= "9") {
          // \ddd — up to three decimal digits
          let num = e;
          for (let k = 0; k < 2 && s[this.i] >= "0" && s[this.i] <= "9"; k++) num += s[this.i++];
          out += String.fromCharCode(parseInt(num, 10));
        } else {
          out += e; // \" \\ and anything else: the character itself
        }
      } else {
        out += ch;
      }
    }
    this.error("unterminated string");
  };

  Scanner.prototype.readNumber = function () {
    const s = this.s;
    const start = this.i;
    if (s[this.i] === "-") this.i++;
    while (this.i < this.n) {
      const c = s[this.i];
      if ((c >= "0" && c <= "9") || c === "." || c === "e" || c === "E" || c === "+" || c === "-" || c === "x" ||
          (c >= "a" && c <= "f") || (c >= "A" && c <= "F")) this.i++;
      else break;
    }
    const raw = s.slice(start, this.i);
    const v = raw.indexOf("x") >= 0 ? parseInt(raw, 16) : Number(raw);
    if (Number.isNaN(v)) this.error("bad number '" + raw + "'");
    return v;
  };

  // A table key in brackets: ["str"] or [number].
  Scanner.prototype.readBracketKey = function () {
    this.i++; // [
    this.skip();
    let key;
    if (this.peek() === '"') key = this.readString();
    else key = this.readNumber();
    this.skip();
    if (this.peek() !== "]") this.error("expected ]");
    this.i++;
    return key;
  };

  // A bare identifier (a table key without brackets, or a top-level name).
  Scanner.prototype.readIdent = function () {
    const s = this.s;
    const start = this.i;
    while (this.i < this.n) {
      const c = s[this.i];
      if ((c >= "a" && c <= "z") || (c >= "A" && c <= "Z") || (c >= "0" && c <= "9") || c === "_") this.i++;
      else break;
    }
    return s.slice(start, this.i);
  };

  Scanner.prototype.readValue = function () {
    this.skip();
    const c = this.peek();
    if (c === "{") return this.readTable();
    if (c === '"') return this.readString();
    if (c === "-" || (c >= "0" && c <= "9")) return this.readNumber();
    if (c === "t") { this.i += 4; return true; }   // true
    if (c === "f") { this.i += 5; return false; }  // false
    if (c === "n") { this.i += 3; return null; }   // nil
    this.error("unexpected value");
  };

  Scanner.prototype.readTable = function () {
    this.i++; // {
    const map = {};       // keyed entries
    const arr = [];       // positional entries (1-based in Lua)
    let keyed = false;
    for (;;) {
      this.skip();
      const c = this.peek();
      if (c === "}") { this.i++; break; }
      if (c === undefined) this.error("unterminated table");

      if (c === "[") {
        const key = this.readBracketKey();
        this.skip();
        if (this.peek() !== "=") this.error("expected = after key");
        this.i++;
        map[key] = this.readValue();
        keyed = true;
      } else if ((c >= "a" && c <= "z") || (c >= "A" && c <= "Z") || c === "_") {
        // bare identifier key (e.g. a top-level write echoed inside), or the
        // literals true/false/nil as a positional value.
        const save = this.i;
        const ident = this.readIdent();
        this.skip();
        if (this.peek() === "=") {
          this.i++;
          map[ident] = this.readValue();
          keyed = true;
        } else {
          this.i = save;
          arr.push(this.readValue());
        }
      } else {
        arr.push(this.readValue());
      }

      this.skip();
      const sep = this.peek();
      if (sep === "," || sep === ";") this.i++;
    }

    // A pure array (only positional entries) comes back as an Array.
    if (!keyed) return arr;
    // Otherwise fold positional entries in under their 1-based index.
    for (let k = 0; k < arr.length; k++) map[k + 1] = arr[k];
    return map;
  };

  // Parse a whole SavedVariables file: a run of `Name = value` statements.
  function parse(text) {
    const sc = new Scanner(text);
    const out = {};
    for (;;) {
      sc.skip();
      if (sc.i >= sc.n) break;
      const name = sc.readIdent();
      if (!name) break;
      sc.skip();
      if (sc.peek() !== "=") sc.error("expected = after top-level name '" + name + "'");
      sc.i++;
      out[name] = sc.readValue();
      sc.skip();
      if (sc.peek() === ";") sc.i++;
    }
    return out;
  }

  global.LuaSV = { parse: parse };
})(typeof window !== "undefined" ? window : this);
