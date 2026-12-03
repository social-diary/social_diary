-- One card a page (the user's rule, 3 Dec 2026: "Keep the mark, but limit
-- to one card"). A moment shown on more than one plate of a page keeps its
-- mark on every plate whose window shows it, and its margin note is written
-- once: by the plate that holds the moment.
--
-- The bug as seen in the client: a level's page had two plates of one zone.
-- The player had kept a stop in the ticklist (j.chosen["stay:<t>:"] =
-- "keep", Core/Chosen.lua), too far from the level's death to join its
-- plate, so the stop opened a plate of its own; the two windows overlapped,
-- the death's cross was on both, and both wrote the killer's card.
--
-- The page here, the same for every kind (Route): three stops in one zone
-- and a visit to another between them.
--
--   THERE  where it happened (the death, the close call, the hunt)
--   KEPT   the stop the player kept, 0.206 of the map west of THERE
--   NEAR   where the level ended, a stop and the next level's pin, 0.19
--          east of KEPT and a little south
--
-- The mock's maps are 1002 by 668 px and a plate shows one px a px. Grouped
-- for one plate (art 424 px wide, a moment fits within 0.8 of it: 0.338),
-- the zone is one plate beside the other zone's print, and the page for the
-- two (FL, its full art 244 px: 0.195) does not hold its 0.206, so the
-- places are grouped again for two plates (0.195): THERE no longer fits
-- KEPT's plate and opens its own; NEAR, placed later, fits KEPT's (0.19)
-- and moves its middle east. On the page that gives (FLF: THERE's plate,
-- the other zone's print, KEPT's plate, 244 px each) KEPT's window runs
-- from 0.273 to 0.517 and THERE, at 0.506, is some 11 px inside it. None of
-- this is checked by its numbers: each section checks what it needs (two
-- plates of the zone, one holding the moment, its mark on both) and says
-- what the page was where it is not so.
--
-- Every section runs whatever the one before it did, so a run before the
-- rule holds shows each of them failing; the file fails with the first.

local T = ...
local mock, F = T.mock, T.F
local Section, Check, Eq = T.Section, T.Check, T.Eq
local DAY = T.DAY
local ns = T.Boot()
local SELF = F.SELF

mock.now = 1791000000
local now = mock.now
SELF.level = 11
mock.SetUnit("player", SELF)

local ZONE, OTHER = 1412, 1413
local THERE = { x = 0.506, y = 0.50 }
local KEPT = { x = 0.30, y = 0.50 }
local NEAR = { x = 0.49, y = 0.58 }
local t0 = now - 2 * DAY

ns.UI.ShowJournal()
local page = ns.UI.JourneyPage()
local j

--------------------------------------------------------------------------
-- The page
--------------------------------------------------------------------------

local function Stop(from, seconds, mapID, at, extra)
    local seg = { kind = "stop", from = from, to = from + seconds, mapID = mapID, x = at.x, y = at.y, r = 20,
        seconds = seconds, levelFrom = 10, levelTo = 10 }
    for key, value in pairs(extra or {}) do seg[key] = value end
    j.segments[#j.segments + 1] = seg
    return seg
end

-- The route anew, level 10 from t0 until level 11 is reached, and the book
-- turned to it again.
local function Begin()
    ns.db.journey[SELF.guid] = nil
    j = ns.Journey.Begin(SELF.guid, t0, 10, ZONE)
end
local function Written()
    ns.Journey.Touch()
    ns.UI.SetJournalView("people")
    ns.UI.SetJournalView("journey")
    page = ns.UI.JourneyPage()
end

-- The reported page. `deaths`: how many the first stop counted. The stop
-- THERE is the shortest, so the level's three longest stops (the ones that
-- are stays, Recap's STOPS.max) are the other zone's, KEPT and NEAR.
-- Returns KEPT's stop.
local function Route(deaths)
    Begin()
    Stop(t0, 600, ZONE, THERE, { act = { combat = 300, deaths = deaths }, subZone = "Red Rocks" })
    Stop(t0 + 1000, 1200, OTHER, { x = 0.50, y = 0.50 }, { act = { resting = 900 } })
    local kept = Stop(t0 + 3000, 1800, ZONE, KEPT, { act = { resting = 1500 }, subZone = "Winterhoof Water Well" })
    Stop(t0 + 5000, 1500, ZONE, NEAR, { levelTo = 11, subZone = "Bloodhoof Village" })
    j.levels[11] = { at = t0 + 6400, mapID = ZONE, x = NEAR.x, y = NEAR.y }
    return kept
end

-- The player's tick on a stop in "Choose what's on this page".
local function Keep(seg)
    j.chosen = j.chosen or {}
    j.chosen[("stay:%d:"):format(seg.from)] = "keep"
end

-- Level 10's page of plates opened; its entry.
local function OpenLevel(level)
    local found, n = nil, 0
    for _, at in ipairs(T.DiaryPages(page)) do
        if at.e.level == level then
            found, n = found or at, n + 1
        end
    end
    Eq(n, 1, "setup: level " .. level .. " is not one page of plates")
    T.OpenDiaryPage(page, found.i, found.k)
    return found.e
end

--------------------------------------------------------------------------
-- What the page shows
--------------------------------------------------------------------------

-- The plates drawn, in page order.
local function Plates()
    local list = {}
    for i = 1, page.layout or 0 do
        local frame = page.plates[i]
        if frame and frame:IsShown() and frame.plan then list[#list + 1] = frame end
    end
    return list
end

local function Holds(frame, kind)
    for _, m in ipairs(frame.plan.moments or {}) do
        if m.kind == kind then return true end
    end
    return false
end

-- A plate's item of `kind` among those its margin shows, or those it left
-- off for want of room.
local function Item(list, kind)
    for _, it in ipairs(list or {}) do
        if it.kind == kind then return it end
    end
end

-- The words written beside a plate: its caption's, found by its heading
-- (the two are handed out together, a pair a plate).
local function Words(frame)
    for k = 1, page.headingPool.used do
        if page.headingPool[k] == frame.heading then
            local words = page.captionPool[k]
            return words and words:GetText() or ""
        end
    end
    return ""
end

local function Shown(pool)
    local list = {}
    for i = 1, pool.used do
        if pool[i]:IsShown() then list[#list + 1] = pool[i] end
    end
    return list
end

-- The page in a line a plate, for a check that fails.
local function Kinds(list, key)
    local kinds = {}
    for _, it in ipairs(list or {}) do kinds[#kinds + 1] = tostring(it[key]) end
    return table.concat(kinds, " ")
end
local function Describe()
    local parts = { ("the page: %s plates, %s"):format(tostring(page.layout), tostring(page.pattern)) }
    for i, frame in ipairs(Plates()) do
        local w = frame.window or {}
        parts[#parts + 1] = ("plate %d: map %s, x %.3f to %.3f, y %.3f to %.3f, holds [%s], %d crosses, "
            .. "%s close calls, %s tallies, margin [%s], left off [%s], words \"%s\"")
            :format(i, tostring(frame.plan.mapID), w[1] or 0, w[3] or 0, w[2] or 0, w[4] or 0,
                Kinds(frame.plan.moments, "kind"), #(frame.crosses or {}), tostring(frame.counts.closeCalls or 0),
                tostring(frame.counts.hunts or 0), Kinds(frame.margin, "kind"), Kinds(frame.leftOff, "kind"),
                Words(frame))
    end
    return table.concat(parts, "; ")
end

-- The zone's two plates: the one that holds the moment of `kind`, and the
-- other, which only shows it.
local function Pair(kind)
    local holder, other, n = nil, nil, 0
    for _, frame in ipairs(Plates()) do
        if frame.plan.mapID == ZONE then
            n = n + 1
            if Holds(frame, kind) then
                Check(holder == nil, "setup: two plates hold the " .. kind .. ". " .. Describe())
                holder = frame
            else
                other = frame
            end
        end
    end
    Eq(n, 2, "two plates of the zone on the page. " .. Describe())
    Check(holder ~= nil, "setup: no plate of the zone holds the " .. kind .. ". " .. Describe())
    Check(other ~= nil and Holds(other, "stay"), "setup: the other plate is not the kept stop's. " .. Describe())
    return holder, other
end

-- The rule, for one kind: `count` the page's count of its notes, `pool` its
-- cards', `margin` its kind in the margin, `marks(frame)` how many of its
-- marks a plate drew, `never` what the other plate's words must not say.
local function OneNote(kind, spec)
    local holder, other = Pair(kind)
    -- The mark stays on both.
    Eq(spec.marks(holder), 1, "the mark on the plate that holds the " .. kind .. ". " .. Describe())
    Eq(spec.marks(other), 1, "the mark on the other plate, whose window shows it too. " .. Describe())
    -- One note on the page, the holder's.
    Eq(page[spec.count], 1, "the page's " .. spec.count .. ". " .. Describe())
    Eq(#Shown(page[spec.pool]), 1, "the cards shown from " .. spec.pool .. ". " .. Describe())
    Check(Item(holder.margin, spec.margin) ~= nil,
        "the plate that holds the " .. kind .. " does not write its note. " .. Describe())
    Check(Item(other.margin, spec.margin) == nil,
        "the plate that only shows the " .. kind .. " writes its note too. " .. Describe())
    -- Nor is it the other plate's to leave off for want of room, or to
    -- tell in its words instead.
    Check(Item(other.leftOff, spec.margin) == nil,
        "the plate that only shows the " .. kind .. " lists its note as left off. " .. Describe())
    local words = Words(other)
    for _, pattern in ipairs(spec.never) do
        Check(not words:lower():find(pattern), "the other plate's words speak of the " .. kind .. ": " .. words)
    end
    return holder, other
end

-- Each section on its own, so one run shows every one that fails.
local failed = {}
local function Try(name, body)
    Section(name)
    local ok, err = pcall(body)
    if not ok then failed[#failed + 1] = tostring(err) end
end

--------------------------------------------------------------------------
-- 1. The reported page: a death, and a kept stop whose plate shows it too
--------------------------------------------------------------------------

Try("a death on two plates: its cross on both, its killer's card once", function()
    local kept = Route(1)
    j.deaths = { { t = t0 + 300, mapID = ZONE, x = THERE.x, y = THERE.y, npcID = 3255, name = "Sunscale Lashtail",
        spell = "Bite" } }

    -- Before the tick: the stop is no plate's, and the zone has one plate.
    Written()
    OpenLevel(10)
    local zone = 0
    for _, frame in ipairs(Plates()) do
        if frame.plan.mapID == ZONE then zone = zone + 1 end
    end
    Eq(zone, 1, "setup: before the stop is kept the zone is not one plate. " .. Describe())
    Eq(page.killersWritten, 1, "setup: before the stop is kept, the killer's card. " .. Describe())

    -- Kept: it opens a plate of its own, and that plate's window shows
    -- where the death was.
    Keep(kept)
    Written()
    OpenLevel(10)
    local holder, other = OneNote("death", {
        count = "killersWritten", pool = "killerPool", margin = "killer",
        marks = function(frame) return #frame.crosses end,
        never = { "death", "died", "lashtail" },
    })
    Check(not Holds(other, "death"), "setup: the kept stop's plate holds the death")

    -- The card is the killer's, and its leader ends at the cross on the
    -- plate that wrote it.
    local card = Shown(page.killerPool)[1]
    Eq(card.name:GetText(), "Sunscale Lashtail", "the card is not the killer's")
    local it = Item(holder.margin, "killer")
    local link
    for _, l in ipairs(page.links) do
        if l.strip == card then link = l end
    end
    Check(link ~= nil and link.mark == it.killer.mark, "the card's leader does not end at its own plate's cross")
    local w = holder.window
    Check(THERE.x >= w[1] and THERE.x <= w[3] and THERE.y >= w[2] and THERE.y <= w[4],
        "setup: the plate that holds the death does not show it. " .. Describe())

    -- Drawn again, nothing counts on.
    ns.UI.RedrawJourneyPage()
    Eq(page.killersWritten, 1, "drawn again, the page's killersWritten. " .. Describe())
    Eq(#Shown(page.killerPool), 1, "drawn again, the killer's cards. " .. Describe())
end)

--------------------------------------------------------------------------
-- 2. The same page with a close call where the death was
--------------------------------------------------------------------------

Try("a close call on two plates: its mark on both, its creature's card once", function()
    local kept = Route(nil)
    j.closeCalls = { { t = t0 + 300, mapID = ZONE, x = THERE.x, y = THERE.y, level = 10, pct = 6, seconds = 42,
        npcID = 2955, foeLevel = 7, name = "Plainstrider" } }
    Keep(kept)
    Written()
    local e = OpenLevel(10)
    Eq(#e.closeCalls, 1, "setup: the level's close call")
    OneNote("close", {
        count = "foesWritten", pool = "killerPool", margin = "foe",
        marks = function(frame) return frame.counts.closeCalls or 0 end,
        never = { "close call", "got away", "plainstrider" },
    })
    local card = Shown(page.killerPool)[1]
    Check(card.foe ~= nil, "the one card is not the close call's")
    Eq(card.name:GetText(), "Plainstrider", "the card is not the creature's")
    Eq(page.killersWritten, 0, "a killer's card with no death")
end)

--------------------------------------------------------------------------
-- 3. And with bad luck on a quest's drops: the rule is every kind's
--------------------------------------------------------------------------

Try("a hunt on two plates: its tally on both, its card once", function()
    local kept = Route(nil)
    j.hunts = { { t = t0 + 300, mapID = ZONE, x = THERE.x, y = THERE.y, level = 10, questID = 1,
        title = "Break Sharptusk!", item = "Plainstrider Meat", need = 7, kills = 31, npcID = 2955,
        name = "Plainstrider" } }
    Keep(kept)
    Written()
    local e = OpenLevel(10)
    Eq(#e.hunts, 1, "setup: the level's hunt is not bad luck")
    OneNote("luck", {
        count = "huntsWritten", pool = "huntPool", margin = "hunt",
        marks = function(frame) return frame.counts.hunts or 0 end,
        never = { "plainstrider" },
    })
end)

--------------------------------------------------------------------------
-- 4. Plates that share nothing write what they always wrote
--------------------------------------------------------------------------

Try("two plates that share no moment: each its own killer's card", function()
    -- Two deaths half the map apart, each plate's window clear of the
    -- other's cross: nothing is shown twice, so nothing is left to one
    -- plate. (A rule that kept one killer's card a page would fail here.)
    Begin()
    local west, east = { x = 0.25, y = 0.50 }, { x = 0.75, y = 0.50 }
    Stop(t0, 1800, ZONE, west, { act = { combat = 900, deaths = 1 }, subZone = "Red Rocks" })
    Stop(t0 + 2400, 1800, ZONE, east, { act = { combat = 600, deaths = 1 }, levelTo = 11,
        subZone = "Bloodhoof Village" })
    j.levels[11] = { at = t0 + 4000, mapID = ZONE, x = east.x, y = east.y }
    j.deaths = {
        { t = t0 + 600, mapID = ZONE, x = west.x, y = west.y, npcID = 3255, name = "Sunscale Lashtail", spell = "Bite" },
        { t = t0 + 3000, mapID = ZONE, x = east.x, y = east.y, npcID = 3098, name = "Mottled Boar" },
    }
    Written()
    OpenLevel(10)
    local plates = Plates()
    Eq(#plates, 2, "setup: the two deaths are not a plate each. " .. Describe())
    for i, frame in ipairs(plates) do
        Check(Holds(frame, "death"), "setup: plate " .. i .. " holds no death. " .. Describe())
        Eq(#frame.crosses, 1, "plate " .. i .. " shows the other's cross, or none. " .. Describe())
    end
    Eq(page.killersWritten, 2, "the page's killersWritten. " .. Describe())
    Eq(#Shown(page.killerPool), 2, "the killers' cards shown. " .. Describe())
    local first, second = Item(plates[1].margin, "killer"), Item(plates[2].margin, "killer")
    Check(first ~= nil and second ~= nil, "a plate does not write its own killer's card. " .. Describe())
    Eq(first.killer.name, "Sunscale Lashtail", "the first plate's card is not its own death's")
    Eq(second.killer.name, "Mottled Boar", "the second plate's card is not its own death's")
end)

--------------------------------------------------------------------------

-- The first failure as it was raised; the others said first, in English
-- only (under another locale the checks are soft and a failure here is the
-- English expectations').
if failed[1] then
    if #failed > 1 and GetLocale() == "enUS" then
        print(("        one_card: %d sections failed; after the first:"):format(#failed))
        for i = 2, #failed do print("          " .. failed[i]) end
    end
    error(failed[1], 0)
end
