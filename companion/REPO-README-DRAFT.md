<!-- DRAFT: the README for the companion if it becomes its own repository.
     Rename to README.md in that repo. The in-addon-repo README.md stays as-is
     for now. -->

# Social Diary — Companion

A browser companion to the **[Social Diary](https://www.curseforge.com/wow/addons/social-diary)**
World of Warcraft addon: it opens your diary **outside the game** — the leather
book, its two parchment pages and its hanging ribbons — so you can read your
road, the people you've met and your dungeon runs in any browser.

> **It is not an addon.** It does not go in your `AddOns` folder and WoW never
> loads it. It is a single web page that reads the file the addon already
> writes. Think of it as a viewer for your diary, hosted on the web (or opened
> straight from disk), not something you install into the game.

Everything happens in your browser — **nothing you open is uploaded, sent or
stored anywhere**. You can use it fully offline.

## Use it

**Just read the diary.** Open the hosted page (or double-click `index.html` from
a download). Drag your `social_diary.lua` onto it, or use **Open a file…**. The
file lives at:

```
World of Warcraft\<flavour>\WTF\Account\<ACCOUNT>\SavedVariables\social_diary.lua
```

`<flavour>` is your client folder (`_classic_`, `_forever_`, …). It is written
when you log out or `/reload`, so re-open it after that to see new play.

**For the real maps under the route**, run it from a local address (the map
builder needs the folder picker, which browsers block on a bare `file://` page).
On Windows, double-click **`launch.cmd`**; on Mac/Linux, run
`python3 -m http.server 8000` in this folder and open <http://localhost:8000/>.
Then **⚙ Maps and links → From my game folder → Choose WoW folder and build
maps** reads your installed client and draws the real ground under the route —
no Python package, no network, nothing uploaded.

## What it shows

The same pages the in-game book has: **Your Diary** (level by level, in the
diary's voice, with the route on plates and dungeon runs showing the floor map,
the way through and the bosses), **People**, **Recently nearby**, **Guild
Diary** and **Progress**. See the in-app ⚙ panel and the sections below for the
map options.

## Relationship to the addon, and keeping it in sync

The companion is a faithful port of the addon's read-side logic — the same
recap, the same wording, the same page shapes — written in plain JavaScript. It
**mirrors** the addon's saved format and **bundles its own copy** of what it
needs to stand alone:

- the diary logic, ported module by module (each file names the addon file it
  mirrors, e.g. `core/recap.js` ↔ `Core/JourneyRecap.lua`);
- the map metadata and the custom-dungeon art (`extract/data/`, `extract/art/`),
  generated from the addon's own data by the scripts in `tools/`.

When the addon changes its saved format, or adds a dungeon, this repo
regenerates its bundled data from the addon's source (see `tools/` and
`extract/README.md`) and re-ports the affected logic. There is no live link
between the two at runtime — the companion only reads the one `social_diary.lua`
file you give it.

## How it works

No frameworks, no build step, no dependencies — plain `<script>`s. `lua.js`
parses the saved file, `core/` is the diary's logic, `ui/` is the book, and
`extract/` builds the real maps from your client in the browser (a from-scratch
CASC reader and BLP/DXT decoder). `tools/` holds the Python that regenerates the
bundled metadata and art. See `extract/README.md` for the map pipeline.

## Licence

GPL-3.0-or-later, the same as the Social Diary addon. The bundled dungeon floor
art under `extract/art/` is derived from
[Dungeon Crawler Forever](https://github.com/perweum/dungeon-crawler-forever)
(GPL-3.0-or-later); the fonts carry their own licences (`fonts/`). Blizzard's
book and body typefaces are not redistributed; a serif stack stands in.

## Status

A standalone companion, offered alongside the addon rather than part of its
CurseForge release (a web page is not an addon, so it cannot ship through the
addon packager). Issues and pull requests welcome here; the addon itself lives
in its own repository.
