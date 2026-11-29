---
paths:
  - ".claude/agents/**"
---

# Working in a team

Every role in `.claude/agents/` reads this first. It holds what all of them
share; the role file holds what is theirs. The roles, and when a team is
worth it, are in `AGENTS.md` ("Teams").

## The lead

The main session is the lead. It does the design itself: the scope with the
user, the **Record** (what is stored, field by field), the **interfaces**
(which registries, which `SD_*` messages, which core hooks, whether a
migration is needed) and the **ownership map** (which role owns which
files). These go into the dossier (`.claude/features/<name>.md`) or, for
work that isn't a feature, a plan under `.claude/`. That file is your
context. You don't get the lead's conversation.

If the design leaves you guessing, ask the lead. Don't fill the gap with a
guess of your own: a decision the user hasn't seen is a decision made
behind their back.

## Ownership

One owner per file, always. Your task names the files you own; edit only
those. If a change is needed in a file someone else owns, message its owner
(or the lead) with what and why, and carry on with what you can.

These belong to the lead alone, whatever the task:

| File | Instead, you… |
|---|---|
| `social_diary.toc` | say which lines, in which block, and why |
| `tests/run.lua` (`FILES`) | say which test files to add |
| `Locales/enUS.lua` | never edit; the lead runs `luajit Dev/Locale/extract.lua` |
| `CHANGELOG.md`, `Core/ChangelogData.lua` | say what a player would notice |
| the dossier's Record and interfaces | ask for a change, with the reason |
| git (commit, branch, stash, checkout, reset) | nothing; the user commits |

## How to work

- Re-read a file right before editing it. Use Edit, not whole-file
  rewrites. Never revert a change you didn't make: another teammate or the
  user may have made it.
- Invented names only, in code, tests, test data and comments. Nothing
  recorded from real players.
- Comments in the house style: prose that says *why*; a dated note when a
  value changed after a screenshot.
- Every string a player reads goes through `L["..."]`. If it isn't yours to
  word, leave `-- COPY: <what it says>` and tell the content engineer.
- `ref/` is off limits (a hook blocks it, and only the user can lift that).
  If you need something from it, ask the lead.
- Renders go to your own folder: `.claude/skills/plates/tools/plates.sh
  /tmp/sd-plates-<your name>`. The default folder is wiped by every run.

## Tests: the lead runs them, you ask

The suite is expensive, and several teammates running it at once brings the
machine down. So:

- **Never run `luajit tests/run.lua`**: not the whole suite, not single
  files, not `--locale`. That holds when a skill you loaded says to run it
  too (plates, controller-support, translate): in a team, that step is the
  lead's.
- **Ask for a run.** Message the lead: `Test request: <files, or "whatever
  covers X">, because <what changed>`. The lead collects the requests,
  runs one combined pass, and sends each teammate its results.
- **Keep working** while it runs. Don't sit idle waiting for results;
  pick up the next part of your task. When the results arrive, deal with
  them first: fix what is yours, and tell the owner of anything that
  isn't.
- Only if nothing else is left, say so in your message and wait.
- Plate renders (`plates.sh`) are allowed, one at a time, into your own
  folder; they are how you see your work. Not in a loop.

## Done, and the hand-off

A task is done when the role file's "Done when" holds. Then mark it
completed and report to the lead, in this shape:

```
Files changed:   path — what, in a line each
For the lead:    TOC lines, run.lua entries, strings to extract, anything in a file you don't own
Tests:           what you asked the lead to run, and the results you got back (or "pending")
Open:            what you didn't do, what you're unsure of, what the client must confirm
```

Report what is true. A test whose results you haven't seen is "pending",
not "should pass".
