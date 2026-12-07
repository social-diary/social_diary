-- How full the save file is: one ledger strip on Settings > Memory, under
-- "Your data" (.claude/features/save-room-bar.md, variant A, signed 7 Dec
-- 2026). SettingsUI.Room(parent, width) makes it; Sections/Memory.lua
-- places it, and the page's refresh (UI/Settings/Page.lua) calls :Refresh().
--
-- The strip is the save file's room, the budget (ns.CONSTANT_BUDGET) wide:
-- to the player its end is the file's limit, and nothing here speaks of a
-- margin under the client's own (the user, 7 Dec 2026). It is filled, left
-- to right, by what each part of the diary adds to the file
-- (ns.SaveParts.Count, Core/SaveParts.lua): the parts in the walk's order,
-- strangers last, so their pencil sits next to the paper left free. That is
-- what forgetting strangers would give back, and strangers are all the
-- budget ever forgets. A pencil tick says where "Keep at most N strangers"
-- would land (everything else and two for each stranger); past the end, it
-- stands beyond the frame with a note. A diary over the room mid-session
-- is hatched in rubric past the frame's edge.
--
-- Counted when the Memory pane is shown and the diary changed since the
-- last count (ns.SaveParts.Dirty), spread over frames; never on every
-- refresh. The tick follows the setting on every refresh from the count
-- kept, so stepping the number moves it at once.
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
--   room:SetLimit(n)   move the tick to the stranger limit n
--   room:Counting()    the frame empty, "counting..."
--   room:Refresh()     the page's call: the limit from the setting, and a
--                      count started where one is due (`.pending` while it
--                      runs; the count's callback draws it)
--   room.segments[part] the parts' frames (`.value`, `.x`, `.w`), room.over
--                      the overflow hatch, room.tick, room.tickLabel,
--                      room.arrow, room.legend[part]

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
    top = 14,          -- room above the strip for the tick's word
    height = 10,       -- the strip
    gap = 1,           -- paper between two parts (on parts wider than 3 px)
    frame = 0.65,      -- the strip's ink frame, as the heat sheet's FRAME
    overMax = 24,      -- the overflow hatch past the edge, at most (the margin is 26)
    tickReach = 8,     -- the tick past the strip, above and below
    tickWidth = 1.5,
    tickBeyond = 6,    -- a tick past the end stands this far outside
    captionGap = 6,    -- strip to caption
    captionLines = 2,  -- reserved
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

-- A number written with the locale's thousands, as the game writes gold.
local function Big(n)
    n = math.floor(n + 0.5)
    return BreakUpLargeNumbers and BreakUpLargeNumbers(n) or tostring(n)
end

-- How many more strangers fit: two for each. Rounded down to a hundred
-- where it is large, so it reads as the estimate it is.
local function MoreStrangers(free)
    local n = math.max(0, math.floor(free / 2))
    if n >= 1000 then n = math.floor(n / 100) * 100 end
    return n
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
            lines[#lines + 1] = Fmt(L["Over by %1$s##share"], Share(total - Budget()))
        else
            lines[#lines + 1] = Fmt(L["Room left: %1$s##share"], Share(Budget() - total))
        end
        -- (the foot: why the bar ends where it does. "This" is the bar's
        -- end, the file's one limit as the player sees it)
        lines[#lines + 1] = L["The game won't load a save file bigger than this. To stay inside it, the diary forgets the strangers seen longest ago at logout. People in your diary are kept for good."]
    end
    return Style.TipList(L["How full your save file is"], lines)
end

--------------------------------------------------------------------------
-- Building
--------------------------------------------------------------------------

local function Arrow(parent)
    -- A small pencil arrow pointing right, at the tick past the end.
    local arrow = CreateFrame("Frame", nil, parent)
    arrow:SetSize(12, 7)
    local G = Style.GRAPHITE
    Style.Stroke(arrow, "ARTWORK", 0, 3.5, 11, 3.5, G, 0.9, 1)
    Style.Stroke(arrow, "ARTWORK", 7.5, 0.5, 11, 3.5, G, 0.9, 1)
    Style.Stroke(arrow, "ARTWORK", 7.5, 6.5, 11, 3.5, G, 0.9, 1)
    return arrow
end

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

    -- The limit's pencil tick, its word, and the arrow for past the end.
    local G = Style.GRAPHITE
    room.tick = room:CreateTexture(nil, "OVERLAY")
    room.tick:SetColorTexture(G[1], G[2], G[3], 0.95)
    room.tick:SetSize(SAVE_ROOM.tickWidth, H + 2 * SAVE_ROOM.tickReach)
    room.tickLabel = Style.Text(room, FONT.pencilHandSmall)
    -- (beside the pencil tick: where "Keep at most this many strangers"
    -- would land; one or two words)
    room.tickLabel:SetText(L["at most##stranger tick"])
    room.arrow = Arrow(room)
    room.tick:Hide()
    room.tickLabel:Hide()
    room.arrow:Hide()

    -- The caption under the free room, right-aligned, and the note.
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
    -- Room kept for the most it can take (two caption lines, every part in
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
            -- (over the room mid-session; %1$s how many strangers over)
            local over = math.ceil((total - Budget()) / 2)
            text = ns.Plural(over, L["Over by about %1$s stranger, so the one seen longest ago goes at logout|Over by about %1$s strangers, so those seen longest ago go at logout##plural"],
                Big(over))
            text = "|cff" .. Style.HEX.accent .. text .. "|r"
        else
            -- (the room left; %1$s how many more strangers fit, rounded)
            local more = MoreStrangers(Budget() - total)
            text = ns.Plural(more, L["Room for about %1$s more stranger|Room for about %1$s more strangers##plural"], Big(more))
            if room.beyond then
                -- (a second line when the setting lies past the bar's end;
                -- %1$s the "Keep at most" number: the file fills first)
                text = text .. "\n" .. ns.Plural(room.limit, L["Full before %1$s stranger, so those seen longest ago go first|Full before %1$s strangers, so those seen longest ago go first##plural"],
                    Big(room.limit))
            end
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

    -- The tick at everything but strangers and two for each of `n`.
    function room:SetLimit(n)
        self.limit = n
        local result = self.result
        if not (result and n) then
            self.tick:Hide()
            self.tickLabel:Hide()
            self.arrow:Hide()
            self.beyond = nil
            return
        end
        local others = Total(result) - (result.parts.strangers or 0)
        local at = (others + 2 * n) / Budget() * width
        self.beyond = at > width
        self.tick:ClearAllPoints()
        self.tickLabel:ClearAllPoints()
        if self.beyond then
            -- (past the hatch where the diary is over too, but never off the
            -- paper: the page's margin is 26 px, so at most SAVE_ROOM.overMax
            -- past the edge, the hatch's own end)
            local past = width + SAVE_ROOM.tickBeyond
            if self.over:IsShown() then past = width + self.over:GetWidth() + 4 end
            past = math.min(past, width + SAVE_ROOM.overMax)
            self.tick:SetPoint("TOP", strip, "TOPLEFT", past, SAVE_ROOM.tickReach)
            self.arrow:ClearAllPoints()
            self.arrow:SetPoint("RIGHT", strip, "TOPLEFT", past - 3, 5)
            self.arrow:Show()
            self.tickLabel:SetPoint("BOTTOMRIGHT", self.arrow, "BOTTOMLEFT", -3, -1)
        else
            self.arrow:Hide()
            self.tick:SetPoint("TOP", strip, "TOPLEFT", math.max(1, at), SAVE_ROOM.tickReach)
            -- (its word on the side with the room for it)
            if at > width - 70 then
                self.tickLabel:SetPoint("BOTTOMRIGHT", strip, "TOPLEFT", at - 4, 1)
            else
                self.tickLabel:SetPoint("BOTTOMLEFT", strip, "TOPLEFT", at + 4, 1)
            end
        end
        self.tick:Show()
        self.tickLabel:Show()
        Caption()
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
        self:SetLimit(self.limit)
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
        self.tick:Hide()
        self.tickLabel:Hide()
        self.arrow:Hide()
        self.strip:SetAlpha(0.45)
        self.label:SetText(L["Counting…"])
    end

    -- The page's refresh: the tick from the setting, and a count where one
    -- is due: the pane shown, and no count yet or the diary changed since.
    -- A count running is joined, never started twice (ns.SaveParts.Count).
    function room:Refresh()
        local parts = ns.SaveParts
        if not (parts and parts.Count) then
            self:Hide()
            return
        end
        self.limit = ns.PositiveSetting and ns.PositiveSetting("strangerLimit") or self.limit
        local pane = self:GetParent()
        if not (pane and pane:IsShown()) then return end
        local last = parts.Last and parts.Last()
        local dirty = parts.Dirty and parts.Dirty()
        if last and not dirty then
            if last ~= self.result then self:SetCount(last) else self:SetLimit(self.limit) end
            return
        end
        if self.pending then return end
        -- (the last count stays drawn while a new one runs; none yet: counting)
        if last then
            if last ~= self.result then self:SetCount(last) else self:SetLimit(self.limit) end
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
