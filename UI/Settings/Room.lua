-- How full the save file is: one ledger strip on Settings > Memory, under
-- "Your data" (.claude/features/save-room-bar.md, variant A, signed 7 Dec
-- 2026). SettingsUI.Room(parent, width) makes it; Sections/Memory.lua
-- places it, and the page's refresh (UI/Settings/Page.lua) calls :Refresh().
--
-- The strip is the save file's room, the budget (ns.CONSTANT_BUDGET) wide:
-- full is the size the diary keeps the file under, for a file small and
-- quick to load (the user, 7 Dec 2026), and nothing here speaks of the
-- client's own limit or a margin under it. It is filled, left to right, by
-- what each part of the diary adds to the file
-- (ns.SaveParts.Count, Core/SaveParts.lua), counted as the file will be
-- saved: the parts in the walk's order, strangers last, next to the paper
-- left free. Strangers are saved in pages (Core/Strangers.lua), so theirs is
-- mostly a sliver now. A diary over the room mid-session is hatched in
-- rubric past the frame's edge. The caption says how full it is, plainly.
--
-- Back on the page 7 Dec 2026 after being held back the same day: the
-- "Keep at most" tick and its notes went with the two-constants-a-stranger
-- sum they stood on (the dossier's last section).
--
-- Counted when the Memory pane is shown and the diary changed since the
-- last count (ns.SaveParts.Dirty), spread over frames; never on every
-- refresh.
--
-- Read-only: no click. The pad finds it as one stop (`.meter`,
-- UI/Settings/Pad.lua): the pen boxes its caption and strip, and landing
-- shows the tooltip the mouse gets over the free room, every part's share.
--
-- API (the tests use it): SettingsUI.Room(parent, width) -> room, with
--   room.height        what it takes on the page, at most (reserved)
--   room.meter         true (the pad's kind)
--   room.strip         the framed strip; room.label the caption under it
--   room:SetCount(result)  draw a count (nil: put away)
--   room:Counting()    the frame empty, "counting..."
--   room:Refresh()     the page's call: a count started where one is due (`.pending` while it
--                      runs; the count's callback draws it)
--   room.segments[part] the parts' frames (`.value`, `.x`, `.w`), room.over
--                      the overflow hatch, room.legend[part] a part's name
--                      under the strip: `.name` (FontString), `.full` (its
--                      whole width), `.width` and `.x` (as laid, from the
--                      room's left), `.foot` (where its leader meets the
--                      strip), `.leader` { strokes, drawn, from = {x, y},
--                      to = {x, y} } (y down from the room's top);
--                      room.namesTop the names' row;
--                      room.captionInRow whether the caption ends the
--                      names' row (else it is a row under them)

local addonName, ns = ...

local L, Fmt = ns.L, ns.Fmt

local Style = ns.Style
local FONT = Style.FONT
local SettingsUI = ns.UI.Settings

-- Everything this strip looks like, to tune here. Colours are washes of
-- ink on the paper: the diary's own ink for its people, an earth green for
-- the road (lighter than the rubric beside it, so the two part without
-- hue), rubric for dungeons as a manuscript rubricates a run, faded ink
-- for sessions, ochre for imports, and graphite hatched for strangers, who
-- are pencilled in. Never lapis: blue on the page reads Alliance. Every
-- part has its name under the strip, a pencil leader from the name up to
-- its own segment (the user, 7 Dec 2026: no swatches), so the colour is
-- never the only signal; strangers have their texture too.
local SAVE_ROOM = {
    top = 2,           -- above the strip (the pen's box needs a little)
    height = 10,       -- the strip
    gap = 1,           -- paper between two parts (on parts wider than 3 px)
    frame = 0.65,      -- the strip's ink frame, as the heat sheet's FRAME
    overMax = 24,      -- the overflow hatch past the edge, at most (the margin is 26)
    -- The names in one row under the strip, each led to its segment, and
    -- the caption at the row's end (its own row under it only where the
    -- names and the widest caption cannot share one, decided at build).
    --   drop      strip's foot to the names' top: the leaders' room
    --   row       the names' row
    --   gap       between two names, at most (spread as their segments are)
    --   least     between two names, at least, where the row is crowded
    --   inset     a leader's foot kept this far inside its segment's ends
    --   lift      a leader stops this short of its name, and starts this
    --             far under the strip's frame
    --   captionGap  names to the caption on their row, at least; `dip` the
    --             caption's foot under the names' top by the row, so the
    --             larger hand sits on the names' line
    --   pen       the plates' pencil leaders' pen (UI/Journey/Look.lua's
    --             LEADER), finer for the short run here; `strokes` pieces
    --             at most per leader
    names = { drop = 20, row = 14, gap = 14, least = 8, inset = 1, lift = 1.5,
        captionGap = 16, dip = 1,
        colour = { 0.27, 0.26, 0.24 }, alpha = 0.85,
        pen = { width = 1.2, nib = { angle = 40, thin = 0.85, thick = 1.1 }, taper = { from = 0.6, over = 6 },
            step = 3, curve = 16, strokes = 14 } },
    captionGap = 4,    -- names to caption
    captionLine = 15,  -- the caption: one line, kept
    hatch = { spacing = 3, alpha = 0.85, thickness = 1.2 },
    parts = {
        { key = "people",    colour = Style.INK,             alpha = 0.80 },
        { key = "road",      colour = { 0.27, 0.42, 0.30 },  alpha = 0.85 },
        { key = "instances", colour = Style.RUBRIC,          alpha = 0.75 },
        { key = "sessions",  colour = Style.INK_FADED,       alpha = 0.70 },
        { key = "imports",   colour = { 0.62, 0.45, 0.15 },  alpha = 0.85 },
        { key = "strangers", colour = Style.GRAPHITE,        alpha = 0.28, hatched = true },
    },
}

-- The parts' names, under the strip and in the tooltip. Short: all six
-- share one row of 466 px. "Imported" is what other
-- addons' saves brought in (the Import section's heading).
local NAMES = {
    people = L["People"],
    road = L["Your road"],
    -- (dungeon runs, raids and battleground matches, in one short word)
    instances = L["Dungeons##save room"],
    sessions = L["Sessions"],
    imports = L["Imported"],
    strangers = L["Strangers"],
}

local function Budget()
    return ns.CONSTANT_BUDGET or 200000
end

-- A part's share of the room, as the tooltip says it.
local function Share(value)
    local pct = value / Budget() * 100
    -- (a part's share under 1%, in the tooltip: "Imported: a sliver")
    if pct > 0 and pct < 1 then return L["a sliver##share"] end
    return Fmt(L["%1$d%%##share"], math.floor(pct + 0.5))
end

local function Total(result)
    local total = 0
    for _, spec in ipairs(SAVE_ROOM.parts) do total = total + (result.parts[spec.key] or 0) end
    return total
end

--------------------------------------------------------------------------
-- The tooltip
--------------------------------------------------------------------------

-- `only`: one part's line (the mouse over its segment); else every part
-- the diary has, and the room left or how far over.
local function Tip(room, only)
    local result = room.result
    if not result then return nil end
    local lines = {}
    for _, spec in ipairs(SAVE_ROOM.parts) do
        local v = result.parts[spec.key] or 0
        if v > 0 and (not only or only == spec.key) then
            -- (a part's line in the tooltip: "People: 2%")
            lines[#lines + 1] = Fmt(L["%1$s: %2$s##part and share"], NAMES[spec.key], Share(v))
        end
    end
    if not only then
        local total = Total(result)
        if total > Budget() then
            lines[#lines + 1] = Fmt(L["%1$s past full##share"], Share(total - Budget()))
        else
            lines[#lines + 1] = Fmt(L["Room left: %1$s##share"], Share(Budget() - total))
        end
        -- (the foot: what "full" in the caption is. A size the diary aims
        -- for, not a wall; it promises nothing about what is forgotten)
        lines[#lines + 1] = L["Full is the size the diary tries to keep your save file under, so it stays small and quick to load."]
    end
    return Style.TipList(L["How full your save file is"], lines)
end

--------------------------------------------------------------------------
-- Building
--------------------------------------------------------------------------

-- A part's name under the strip: its words, a frame for its tooltip,
-- and its leader's pieces (textures on the room, drawn by Lead).
local function NameEntry(room, spec)
    local entry = CreateFrame("Frame", nil, room)
    entry.key = spec.key
    entry.name = Style.Text(entry, FONT.small)
    entry.name:SetText(NAMES[spec.key])
    entry.name:SetPoint("TOPLEFT")
    entry.name:SetWordWrap(false)
    entry.full = math.ceil(entry.name:GetStringWidth())
    entry.width = entry.full
    entry:SetSize(entry.width, SAVE_ROOM.names.row)
    entry:EnableMouse(true)
    Style.Tooltip(entry, function() return Tip(room, spec.key) end)
    entry.leader = { strokes = {}, drawn = 0 }
    for i = 1, SAVE_ROOM.names.pen.strokes do
        entry.leader.strokes[i] = room:CreateTexture(nil, "ARTWORK")
        entry.leader.strokes[i]:Hide()
    end
    entry:Hide()
    return entry
end

-- One straight piece from x1, y1 to x2, y2 on `parent` (y down), turned:
-- a leader's piece where a texture's corners cannot move (Leaders.lua's).
local function Turned(stroke, parent, x1, y1, x2, y2, w)
    if not stroke.SetRotation then
        stroke:Hide()
        return
    end
    local dx, dy = x2 - x1, y2 - y1
    stroke:ClearAllPoints()
    stroke:SetSize(math.sqrt(dx * dx + dy * dy) + 0.5, w)
    stroke:SetPoint("CENTER", parent, "TOPLEFT", (x1 + x2) / 2, -(y1 + y2) / 2)
    stroke:SetRotation(math.atan2(-dy, dx))
    stroke:Show()
end

-- A pencil leader from (sx, sy) at the strip's foot down to (nx, ny) over
-- its name, with the house pen as the plates' leaders are
-- (UI/Journey/Leaders.lua's Pencil): resampled, mitred, the nib's share of
-- the width, tapered off the strip, stroked into quads. Its curve leaves
-- the strip straight down and comes to the name straight down, an S
-- between: two leaders whose feet and names are in the same order never
-- cross, at any height (both run the same t at the same y).
local function Lead(room, leader, sx, sy, nx, ny)
    local Pen, look = ns.UI.Pen, SAVE_ROOM.names.pen
    local N = SAVE_ROOM.names
    leader.from, leader.to = { sx, sy }, { nx, ny }
    local points, steps = {}, look.curve
    local my = (sy + ny) / 2
    for i = 0, steps do
        local t = i / steps
        local u = 1 - t
        -- (a cubic from the foot, through (sx, my) and (nx, my), to the name)
        local x = u * u * u * sx + 3 * u * u * t * sx + 3 * u * t * t * nx + t * t * t * nx
        local y = u * u * u * sy + 3 * u * u * t * my + 3 * u * t * t * my + t * t * t * ny
        points[#points + 1], points[#points + 2] = x, y
    end
    local prims = {}
    if Pen then
        local length = 0
        for k = 1, #points - 3, 2 do
            length = length + math.sqrt((points[k + 2] - points[k]) ^ 2 + (points[k + 3] - points[k + 1]) ^ 2)
        end
        local P = Pen.Resample(points, math.max(look.step, length / (#leader.strokes - 1)))
        if #P >= 2 then
            local M = Pen.Mitres(P)
            local n, T = #P, look.taper
            local function Half(i)
                local a, b = P[math.max(i - 1, 1)], P[math.min(i + 1, n)]
                local taper = T.from + (1 - T.from) * math.min(1, P[i].s / T.over)
                return look.width / 2 * Pen.Nib(b.x - a.x, b.y - a.y, look.nib) * taper
            end
            Pen.Stroke(prims, 0, P, M, Half, function() return 0 end, function() return N.alpha end,
                N.colour, nil, #leader.strokes)
        end
    end
    for k, stroke in ipairs(leader.strokes) do
        local q = prims[k]
        if q then
            stroke:SetColorTexture(q.r, q.g, q.b, q.a)
            if Style.Quad(stroke, room, q.x1, q.y1, q.x2, q.y2, q.x3, q.y3, q.x4, q.y4) then
                stroke:Show()
            else
                local w = (math.sqrt((q.x1 - q.x4) ^ 2 + (q.y1 - q.y4) ^ 2)
                    + math.sqrt((q.x2 - q.x3) ^ 2 + (q.y2 - q.y3) ^ 2)) / 2
                Turned(stroke, room, (q.x1 + q.x4) / 2, (q.y1 + q.y4) / 2, (q.x2 + q.x3) / 2, (q.y2 + q.y3) / 2, w)
            end
        else
            stroke:Hide()
        end
    end
    leader.drawn = math.min(#prims, #leader.strokes)
end

local function HideEntry(entry)
    entry:Hide()
    for _, stroke in ipairs(entry.leader.strokes) do stroke:Hide() end
    entry.leader.drawn, entry.x, entry.foot = 0, nil, nil
end

-- Where the names stand in their row of `width`: each as near under its
-- segment's middle as it can be, in the segments' order, at least `least`
-- apart and inside the row; spread no wider than `gap` where there is the
-- room. A pass right pushes each past the one before; a pass left pulls
-- them back inside the row's end; a last pass right keeps the first
-- inside its start. Where even `least` apart they are wider than the row,
-- each gets its share and is cut short (the tooltip has the whole name).
-- `entries` in order, each with `.full` and `.want` (the middle wanted);
-- sets `.x` and `.width`.
local function Spread(entries, width)
    local N = SAVE_ROOM.names
    local n = #entries
    if n == 0 then return end
    local sum = 0
    for _, e in ipairs(entries) do sum = sum + e.full end
    local gap = N.gap
    if sum + gap * (n - 1) > width then
        gap = math.max(N.least, (width - sum) / math.max(1, n - 1))
    end
    if sum + gap * (n - 1) > width then
        local share = (width - gap * (n - 1)) / n
        local x = 0
        for _, e in ipairs(entries) do
            e.width = math.floor(math.min(e.full, share))
            e.x = x
            x = x + e.width + gap
        end
        return
    end
    for _, e in ipairs(entries) do e.width = e.full end
    local prev
    for _, e in ipairs(entries) do
        e.x = math.max(0, e.want - e.width / 2)
        if prev then e.x = math.max(e.x, prev.x + prev.width + gap) end
        prev = e
    end
    local limit = width
    for i = n, 1, -1 do
        local e = entries[i]
        e.x = math.min(e.x, limit - e.width)
        limit = e.x - gap
    end
    prev = nil
    for _, e in ipairs(entries) do
        e.x = math.max(e.x, 0)
        if prev then e.x = math.max(e.x, prev.x + prev.width + gap) end
        prev = e
    end
end

function SettingsUI.Room(parent, width)
    local room = CreateFrame("Frame", nil, parent)
    room.width = width
    room.meter = true
    room.segments, room.legend = {}, {}

    local top, H = SAVE_ROOM.top, SAVE_ROOM.height

    local strip = CreateFrame("Frame", nil, room)
    strip:SetPoint("TOPLEFT", room, "TOPLEFT", 0, -top)
    strip:SetSize(width, H)
    Style.Hairline(strip, "OVERLAY", nil, SAVE_ROOM.frame)
    room.strip = strip

    -- The parts, each a frame of its own for its tooltip.
    for _, spec in ipairs(SAVE_ROOM.parts) do
        local seg = CreateFrame("Frame", nil, strip)
        seg.key = spec.key
        seg.fill = seg:CreateTexture(nil, "BACKGROUND")
        seg.fill:SetAllPoints()
        seg.fill:SetColorTexture(spec.colour[1], spec.colour[2], spec.colour[3], spec.alpha)
        if spec.hatched then
            local h = SAVE_ROOM.hatch
            seg.hatch = Style.Hatch(seg, width, H, spec.colour, h.alpha, h.spacing, 1, h.thickness)
            seg.hatch:SetPoint("TOPLEFT")
        end
        seg:EnableMouse(true)
        Style.Tooltip(seg, function() return Tip(room, spec.key) end)
        seg:Hide()
        room.segments[spec.key] = seg
    end

    -- The paper left free: the whole tooltip, as the pad's.
    room.free = CreateFrame("Frame", nil, strip)
    room.free:EnableMouse(true)
    Style.Tooltip(room.free, function() return Tip(room) end)

    -- Over the room: rubric hatching past the edge, and a stroke where it ends.
    local R = Style.RUBRIC
    room.over = Style.Hatch(room, SAVE_ROOM.overMax, H, R, 0.9, SAVE_ROOM.hatch.spacing, -1, 1.3)
    room.over:SetPoint("TOPLEFT", strip, "TOPRIGHT", 0, 0)
    room.overEnd = room:CreateTexture(nil, "ARTWORK")
    room.overEnd:SetColorTexture(R[1], R[2], R[3], 1)
    room.overEnd:SetSize(1.5, H + 4)
    room.over:Hide()
    room.overEnd:Hide()

    -- The names, made for every part; shown for those the diary has.
    local N = SAVE_ROOM.names
    local namesTop = top + H + N.drop
    room.namesTop = namesTop
    local least = 0
    for i, spec in ipairs(SAVE_ROOM.parts) do
        room.legend[spec.key] = NameEntry(room, spec)
        least = least + room.legend[spec.key].full + (i > 1 and N.least or 0)
    end

    -- The caption, right-aligned: at the names' row's end where all six
    -- names, packed, and the widest caption it can say fit there together;
    -- else on a row of its own under them (a long locale). Decided here,
    -- once, from measured widths, so the room's height never changes as
    -- the count comes in and nothing below moves.
    room.label = Style.Text(room, FONT.pencilHandSmall)
    room.label:SetJustifyH("RIGHT")
    local widest = 0
    for _, text in ipairs({ Fmt(L["%1$s full##save room"], Share(Budget())), L["Hardly begun##save room"],
        Fmt(L["%1$s past full##save room"], Share(Budget())) }) do
        room.label:SetText(text)
        widest = math.max(widest, math.ceil(room.label:GetStringWidth()))
    end
    room.label:SetText("")
    room.captionInRow = least + N.captionGap + widest <= width
    if room.captionInRow then
        -- (its foot on the names' line: the larger hand sits where they do)
        room.label:SetPoint("BOTTOMRIGHT", room, "TOPLEFT", width, -(namesTop + N.row - N.dip))
        room.height = namesTop + N.row
    else
        room.label:SetWidth(width)
        room.label:SetPoint("TOPLEFT", room, "TOPLEFT", 0, -(namesTop + N.row + SAVE_ROOM.captionGap))
        room.height = namesTop + N.row + SAVE_ROOM.captionGap + SAVE_ROOM.captionLine
    end
    room:SetSize(width, room.height)

    -- The names under their segments, and their leaders: the parts the
    -- count has, in its order.
    local function Names()
        local shown = {}
        for _, spec in ipairs(SAVE_ROOM.parts) do
            local entry, seg = room.legend[spec.key], room.segments[spec.key]
            if room.result and seg:IsShown() and (seg.value or 0) > 0 then
                -- (its foot: the segment's middle, kept inside its ends)
                local lo, hi = seg.x + N.inset, seg.x + math.max(seg.w - SAVE_ROOM.gap, 1) - N.inset
                entry.foot = hi > lo and (lo + hi) / 2 or seg.x + seg.w / 2
                entry.want = entry.foot
                shown[#shown + 1] = entry
            else
                HideEntry(entry)
            end
        end
        -- (on the caption's row, the names keep clear of it)
        local row = width
        if room.captionInRow then
            row = width - math.ceil(room.label:GetStringWidth()) - N.captionGap
        end
        Spread(shown, row)

        for _, entry in ipairs(shown) do
            entry:ClearAllPoints()
            entry:SetPoint("TOPLEFT", room, "TOPLEFT", entry.x, -namesTop)
            entry:SetSize(entry.width, N.row)
            entry.name:SetWidth(entry.width)
            entry:Show()
            Lead(room, entry.leader, entry.foot, top + H + N.lift, entry.x + entry.width / 2, namesTop - N.lift)
        end
    end

    -- The pad's landing shows the free room's tooltip: every share.
    Style.Tooltip(room, function() return Tip(room) end)

    --------------------------------------------------------------------
    -- Drawing
    --------------------------------------------------------------------

    local function Caption()
        local result = room.result
        if not result then return end
        local total = Total(result)
        local text
        -- (the caption's own colour is its font's graphite, never set here:
        -- the pad's pen saves and gives back the words' colour while it
        -- boxes the meter (UI/Pad/Look.lua), and a SetTextColor under it
        -- would be lost or given back wrong. The over line carries its
        -- accent inline instead, and keeps it under the pen, as an escape-
        -- coded name does.)
        if total > Budget() then
            -- (over full mid-session; %1$s how far, as a share: "3% past
            -- full", or "a sliver past full". It promises nothing about what goes)
            text = Fmt(L["%1$s past full##save room"], Share(total - Budget()))
            text = "|cff" .. Style.HEX.accent .. text .. "|r"
        elseif total / Budget() < 0.01 then
            -- (under 1% full: a fresh or small diary; the caption under the strip)
            text = L["Hardly begun##save room"]
        else
            -- (how full, as a share of the room: "13% full"; %1$s the share)
            text = Fmt(L["%1$s full##save room"], Share(total))
        end
        room.label:SetText(text)
        Names()
    end

    function room:SetCount(result)
        self.result = result
        self.counting = nil
        if not (result and type(result.parts) == "table") then
            self.result = nil
            self:Hide()
            return
        end
        self:Show()
        self.strip:SetAlpha(1)
        local total = Total(result)
        local scale = width / Budget()
        local x = 0
        for _, spec in ipairs(SAVE_ROOM.parts) do
            local seg = self.segments[spec.key]
            local v = result.parts[spec.key] or 0
            seg.value = v
            if v > 0 and x < width then
                -- (a part there at all is a pixel at least, taken from the free room)
                local w = math.min(math.max(1, v * scale), width - x)
                seg.x, seg.w = x, w
                local gap = w > 3 and SAVE_ROOM.gap or 0
                seg:ClearAllPoints()
                seg:SetPoint("TOPLEFT", strip, "TOPLEFT", x, 0)
                seg:SetSize(math.max(1, w - gap), H)
                if seg.hatch then seg.hatch:SetSize(math.max(1, w - gap), H) end
                seg:Show()
                x = x + w
            else
                seg.x, seg.w = nil, 0
                seg:Hide()
            end
        end
        self.free:ClearAllPoints()
        self.free:SetPoint("TOPLEFT", strip, "TOPLEFT", x, 0)
        self.free:SetSize(math.max(1, width - x), H)
        self.free:SetShown(x < width)

        if total > Budget() then
            local ow = math.max(1, math.min(SAVE_ROOM.overMax, (total - Budget()) * scale))
            self.over:SetWidth(ow)
            self.overEnd:ClearAllPoints()
            self.overEnd:SetPoint("CENTER", strip, "RIGHT", ow, 0)
            self.over:Show()
            self.overEnd:Show()
        else
            self.over:Hide()
            self.overEnd:Hide()
        end
        Caption()
    end

    function room:Counting()
        self.counting = true
        self.result = nil
        self:Show()
        for _, seg in pairs(self.segments) do seg:Hide() end
        for _, entry in pairs(self.legend) do HideEntry(entry) end
        self.free:Hide()
        self.over:Hide()
        self.overEnd:Hide()
        self.strip:SetAlpha(0.45)
        self.label:SetText(L["Counting…"])
    end

    -- The page's refresh: a count where one is due: the pane shown, and no count yet or the diary changed since.
    -- A count running is joined, never started twice (ns.SaveParts.Count).
    function room:Refresh()
        local parts = ns.SaveParts
        if not (parts and parts.Count) then
            self:Hide()
            return
        end
        local pane = self:GetParent()
        if not (pane and pane:IsShown()) then return end
        local last = parts.Last and parts.Last()
        local dirty = parts.Dirty and parts.Dirty()
        if last and not dirty then
            if last ~= self.result then self:SetCount(last) end
            return
        end
        if self.pending then return end
        -- (the last count stays drawn while a new one runs; none yet: counting)
        if last then
            if last ~= self.result then self:SetCount(last) end
        else
            self:Counting()
        end
        self.pending = true
        parts.Count(function(result)
            room.pending = nil
            room:SetCount(result)
        end)
    end

    room:Hide()
    return room
end

SettingsUI.SAVE_ROOM = SAVE_ROOM
