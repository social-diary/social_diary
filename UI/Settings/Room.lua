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
--                      the overflow hatch, room.legend[part]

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
-- colour has its name in the legend, and strangers their texture.
local SAVE_ROOM = {
    top = 2,           -- above the strip (the pen's box needs a little)
    height = 10,       -- the strip
    gap = 1,           -- paper between two parts (on parts wider than 3 px)
    frame = 0.65,      -- the strip's ink frame, as the heat sheet's FRAME
    overMax = 24,      -- the overflow hatch past the edge, at most (the margin is 26)
    captionGap = 6,    -- strip to caption
    captionLines = 1,  -- reserved
    captionLine = 15,
    legendGap = 4,     -- caption to legend
    legendRow = 14,
    swatch = 7,        -- a legend's lozenge
    swatchGap = 5,     -- lozenge to its name
    entryGap = 14,     -- between two legend entries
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

-- The parts' names, as the legend and tooltip write them. Short: six of
-- them share one or two rows of the legend. "Imported" is what other
-- addons' saves brought in (the Import section's heading).
local NAMES = {
    people = L["People"],
    road = L["Your road"],
    instances = L["Dungeons and battlegrounds"],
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

-- A legend entry: the part's lozenge and its name.
local function LegendEntry(parent, spec)
    local entry = CreateFrame("Frame", nil, parent)
    local c = spec.colour
    entry.swatch = Style.Lozenge(entry, "ARTWORK", SAVE_ROOM.swatch, c)
    entry.swatch:SetPoint("LEFT", entry, "LEFT", 1, 0)
    entry.name = Style.Text(entry, FONT.small)
    entry.name:SetText(NAMES[spec.key])
    entry.name:SetPoint("LEFT", entry, "LEFT", SAVE_ROOM.swatch + SAVE_ROOM.swatchGap, 0)
    entry.width = SAVE_ROOM.swatch + SAVE_ROOM.swatchGap + math.ceil(entry.name:GetStringWidth())
    entry:SetSize(entry.width, SAVE_ROOM.legendRow)
    return entry
end

-- Lays the entries for `keys` out in rows across `width`, from y down.
-- Returns how many rows it took.
local function FlowLegend(room, keys, y)
    local x, rows = 0, (#keys > 0) and 1 or 0
    for _, entry in pairs(room.legend) do entry:Hide() end
    for _, key in ipairs(keys) do
        local entry = room.legend[key]
        if x > 0 and x + entry.width > room.width then
            x, rows = 0, rows + 1
        end
        entry:ClearAllPoints()
        entry:SetPoint("TOPLEFT", room, "TOPLEFT", x, -(y + (rows - 1) * SAVE_ROOM.legendRow))
        entry:Show()
        x = x + entry.width + SAVE_ROOM.entryGap
    end
    return rows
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

    -- The caption under the free room, right-aligned.
    room.label = Style.Text(room, FONT.pencilHandSmall)
    room.label:SetWidth(width)
    room.label:SetJustifyH("RIGHT")
    room.label:SetPoint("TOPLEFT", room, "TOPLEFT", 0, -(top + H + SAVE_ROOM.captionGap))

    -- The legend, made for every part; shown for those the diary has.
    local all = {}
    for _, spec in ipairs(SAVE_ROOM.parts) do
        room.legend[spec.key] = LegendEntry(room, spec)
        all[#all + 1] = spec.key
    end
    -- Room kept for the most it can take (a caption line, every part in
    -- the legend), so nothing below moves as the count comes in.
    local legendTop = top + H + SAVE_ROOM.captionGap + SAVE_ROOM.captionLines * SAVE_ROOM.captionLine
        + SAVE_ROOM.legendGap
    local rows = FlowLegend(room, all, legendTop)
    for _, entry in pairs(room.legend) do entry:Hide() end
    room.height = legendTop + rows * SAVE_ROOM.legendRow
    room:SetSize(width, room.height)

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
        -- (the legend under the caption as it came out)
        local keys = {}
        for _, spec in ipairs(SAVE_ROOM.parts) do
            if (result.parts[spec.key] or 0) > 0 then keys[#keys + 1] = spec.key end
        end
        FlowLegend(room, keys, top + H + SAVE_ROOM.captionGap + math.ceil(room.label:GetStringHeight())
            + SAVE_ROOM.legendGap)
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
        for _, entry in pairs(self.legend) do entry:Hide() end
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
