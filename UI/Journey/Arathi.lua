-- An Arathi Basin told by place: the match's page in Your Diary
-- (.claude/ui-proposal/arathi-page.md and its mockup arathi-page-mockup.html,
-- round 6 after Jan's pruning; the decisions in .claude/features/
-- battlegrounds.md, "Arathi Basin view"). It takes the board's place as the
-- match's page wherever Core/ArathiStory.lua tells a story (Story.Has: an
-- Arathi with where you stood or the bases' changes); the board (v1's page
-- C, UI/Journey/Match.lua) becomes the board view, opened from the corner
-- stub and closed by its "Back to the match" (or B, onto the stub), as
-- Warsong's story page has it (UI/Journey/MatchStory.lua).
--
--   head    one small line in the hand, "Arathi Basin, won in 27 minutes"
--           (Text.ArathiHead; Jan in the client, 16 Nov: the heading was
--           too big for what it says), the way back under it; in the
--           corner the stub of the board's clipping: VICTORY or DEFEAT,
--           "See the board"
--   map     the art in the diary's own hand (UI/Map/ArathiArt.lua: the
--           greens, glazes, water, rim, roads, rings), laid once and kept;
--           the places' names in the hand
--   marks   each base's, as Core/ArathiPage.lua lays them: the rust of your
--           fights, the pennants of what you saw turn, the crosses of your
--           deaths, the pen-drawn skulls of your blows, the tally of the
--           enemy's dead, the pennant of what you did. Each is a hit
--           (`kind = "mark"`) with its tooltip (Text.Arathi*Tip); a diary
--           person's opens their page
--   strips  ArathiStory's, pasted where the map has nothing of yours, each
--           with a pencil leader to its pin (Text.ArathiStrip; one of no
--           base, a blow on a road, pasted clear of the marks with no
--           leader: Jan, 30 Nov 2026); a diary
--           person's name underlined in rubric, their strip opening their
--           page; under the mouse or the pad a person's strip rings their
--           marks on the map with the pen
--
-- The removed layers stay removed (Jan, 16 Nov): no footprint wash, no
-- reminder pips, no fact strip, no stop numbers, no rise marks, no foot.
--
-- Everything is drawn on the board v1 draws on, from its kit
-- (YourDiary.MatchKit) and the story page's (YourDiary.StoryKit): the same
-- pools and hits, so the pad finds the page the one way (UI/Journey/Pad.lua's
-- BuildMatch); the map is one stop of it (YourDiary.StoryLines, `kind =
-- "map"`), its marks walked once A has taken the pad in. Drawn once as the
-- page opens, never per frame; the art's ~4,600 textures are laid the first
-- time and only shown again after (bg.kept, hidden by the kit's Begin).

local addonName, ns = ...

local Style = ns.Style
local YourDiary = ns.UI.YourDiary
local Text = ns.UI.JourneyText
local Surface = ns.UI.Surface
local AP = ns.ArathiPage
local K = YourDiary.MatchKit
local SK = YourDiary.StoryKit

local floor, min, max, cos, sin, pi = math.floor, math.min, math.max, math.cos, math.sin, math.pi

local INK, STRONG, FADED, GRAPHITE, RUBRIC, PAPER = Style.INK, Style.INK_STRONG, Style.INK_FADED, Style.GRAPHITE,
    Style.RUBRIC, Style.PAPER

-- The look, beside the plan's places (Core/ArathiPage.lua):
--   label    the places' names: the hand, strong ink at `alpha`
--   halo     the paper dot under a cross, a skull or a pennant: `d` px at
--            `alpha` (the mockup's)
--   cross    a death's cross at scale `k` (the story page's cross)
--   skull    a blow: the cranium a disc `head` px across `up` px over the
--            middle, the jaw `jaw` w by h `down` px under it; the eyes
--            paper dots `eye` px, `eyeX` apart from the middle and `eyeY`
--            up; the nose `nose` px `noseY` down; two teeth gaps `tooth` w by
--            h, `toothX` either side, `toothY` down (Jan: eyes a quarter
--            smaller than the first draft's)
--   pennant  ours filled in strong ink, theirs hollow in graphite, the pole
--            `pole` px; the paper behind it `halo` px
--   tally    the enemy's dead in pencil: strokes `h` px at `width`, on a
--            paper band at `paper`
--   did      the planted pennants: their scale; a defence's foot-stroke
--            `foot` px. How a claim or assault ended is drawn in its flag
--            (Jan, 30 Nov 2026), in the pen alone so it never reads as a
--            side (the seen pennants' ink and graphite are the sides):
--            "took" the flag inked whole; nil (still contested at the end)
--            only its upper half inked, the lower drawn round; "lost" drawn
--            round, not inked, and struck through once (`strike` px past
--            the flag, `width`)
--   stain    the trail's rust; at most `base` pieces of blot at a base,
--            shared among its fights
--   strip    the strip's writing (the story page's sizes, STORY_LOOK.strip)
--   leader   the story page's (graphite, inked under the mouse or the pad)
--   ring     the pen ring round a person's marks while their strip is
--            looked at: `r` px out, `width`, a piece every `step` px
--   level    the stub and strips over the board; the marks' hits over the
--            strips' (`marks`)
local LOOK = {
    label = { alpha = 0.9 },
    halo = { d = 9.6, alpha = 0.8, skull = 10.4, pennant = 13, pennantAlpha = 0.55 },
    cross = { k = 0.9 },
    skull = { head = 7.8, up = 0.9, jaw = { 5.2, 2.8 }, down = 2.5, eye = 1.8, eyeX = 1.55, eyeY = 0.55, nose = 1.05,
        noseY = 1.4, tooth = { 0.55, 1.2 }, toothX = 0.85, toothY = 3.3 },
    pennant = { pole = 1.1, hollow = 0.9 },
    tally = { h = 10, width = 1.3, lean = 0.5, rise = 7.2, paper = 0.55 },
    did = { scale = 1, foot = 6, strike = 2.5, width = 1.3 },
    stain = { base = 150 },
    ring = { r = 6, width = 1.3, step = 3 },
    level = { stub = 3, strip = 3, marks = 21 },
}
YourDiary.ARATHI_LOOK = LOOK

--------------------------------------------------------------------------
-- Small pieces on the board, each at its own sublevel of OVERLAY: the
-- paper under a mark (0), its ink (2), the paper cut back into it (4), the
-- pen ring the pad and a strip lay round it (6).
--------------------------------------------------------------------------

local function Tex(bg, kind, sub)
    local t = SK.Texture(bg, kind, "OVERLAY", sub)
    if t.SetDrawLayer then t:SetDrawLayer("OVERLAY", sub) end
    t:SetVertexColor(1, 1, 1, 1)
    if t.SetRotation then t:SetRotation(0) end
    return t
end

local function Disc(bg, x, y, d, colour, alpha, sub, dh)
    local t = Tex(bg, "arathiDisc" .. sub, sub)
    Style.Disc(t, colour[1], colour[2], colour[3], alpha or 1)
    t:ClearAllPoints()
    t:SetSize(d, dh or d)
    t:SetPoint("CENTER", bg.board, "TOPLEFT", x, -y)
    SK.Trace(bg, { k = "d", x = x, y = y, d = d, c = colour, a = alpha or 1 })
    return t
end

local function Rect(bg, x, y, w, h, colour, alpha, sub)
    local t = Tex(bg, "arathiRect" .. sub, sub)
    t:SetColorTexture(colour[1], colour[2], colour[3], alpha or 1)
    t:ClearAllPoints()
    t:SetSize(w, h)
    t:SetPoint("CENTER", bg.board, "TOPLEFT", x, -y)
    SK.Trace(bg, { k = "b", x = x, y = y, w = w, h = h, c = colour, a = alpha or 1 })
    return t
end

local function Line(bg, x1, y1, x2, y2, width, colour, alpha, sub)
    local t = Tex(bg, "arathiLine" .. sub, sub)
    local dx, dy = x2 - x1, y2 - y1
    t:SetColorTexture(colour[1], colour[2], colour[3], alpha or 1)
    t:ClearAllPoints()
    t:SetSize(math.sqrt(dx * dx + dy * dy) + 0.4, width)
    t:SetPoint("CENTER", bg.board, "TOPLEFT", (x1 + x2) / 2, -(y1 + y2) / 2)
    if t.SetRotation then t:SetRotation(math.atan2(-dy, dx)) end
    SK.Trace(bg, { k = "l", x1 = x1, y1 = y1, x2 = x2, y2 = y2, w = width, c = colour, a = alpha or 1 })
    return t
end

-- A blow's skull at x, y (`s` its scale), on its paper.
local function Skull(bg, x, y, s)
    local S, H = LOOK.skull, LOOK.halo
    s = s or 1
    Disc(bg, x, y, H.skull * s, PAPER, H.alpha, 0)
    Disc(bg, x, y - S.up * s, S.head * s, STRONG, 1, 2)
    Rect(bg, x, y + S.down * s, S.jaw[1] * s, S.jaw[2] * s, STRONG, 1, 2)
    Disc(bg, x - S.eyeX * s, y - S.eyeY * s, S.eye * s, PAPER, 1, 4)
    Disc(bg, x + S.eyeX * s, y - S.eyeY * s, S.eye * s, PAPER, 1, 4)
    Disc(bg, x, y + S.noseY * s, S.nose * s, PAPER, 1, 4)
    Rect(bg, x - S.toothX * s, y + S.toothY * s, S.tooth[1] * s, S.tooth[2] * s, PAPER, 1, 4)
    Rect(bg, x + S.toothX * s, y + S.toothY * s, S.tooth[1] * s, S.tooth[2] * s, PAPER, 1, 4)
end

-- A pennant on its pole, its foot at x, yb, `s` its scale: ours filled in
-- strong ink (a swallow-tail, two quads), theirs hollow in graphite. What
-- you did (`ended`: LOOK.did): "took" or a defence filled; "open" (still
-- contested) its upper quad filled, the rest drawn round in ink; "lost"
-- drawn round in ink and struck through.
local function Pennant(bg, x, yb, ours, s, ended)
    local P = LOOK.pennant
    local y0 = yb - 14 * s
    local col = ours and STRONG or GRAPHITE
    Line(bg, x, yb, x, y0, P.pole * max(0.8, s), col, 1, 2)
    local pts = { { 0, 0 }, { 10, 3 }, { 5.6, 4.6 }, { 10, 7 }, { 0, 8.6 } }
    local function At(i) return x + pts[i][1] * s, y0 + pts[i][2] * s end
    local x1, y1 = At(1)
    local x2, y2 = At(2)
    local x3, y3 = At(3)
    local x4, y4 = At(4)
    local x5, y5 = At(5)
    local mx, my = x, y0 + 4.3 * s
    local function Fill(q)
        local t = Tex(bg, "arathiFlag", 2)
        SK.Quad(bg, { x1 = q[1], y1 = q[2], x2 = q[3], y2 = q[4], x3 = q[5], y3 = q[6], x4 = q[7], y4 = q[8],
            r = col[1], g = col[2], b = col[3], a = 1 }, nil, "OVERLAY", 2, t)
    end
    -- (the edges from point i to i + 1, the pole's side left to the pole)
    local function Round(from)
        for i = from, 4 do
            local ax, ay = At(i)
            local bx, by = At(i + 1)
            Line(bg, ax, ay, bx, by, P.hollow * (ours and 1.2 or 1), col, 0.95, 2)
        end
    end
    if ours and ended ~= "open" and ended ~= "lost" then
        Fill({ x1, y1, x2, y2, x3, y3, mx, my })
        Fill({ mx, my, x3, y3, x4, y4, x5, y5 })
    elseif ended == "open" then
        Fill({ x1, y1, x2, y2, x3, y3, mx, my })
        Round(3)
    else
        Round(1)
    end
    if ended == "lost" then
        local D = LOOK.did
        Line(bg, x - D.strike * s, y5 + D.strike * s, x2 + D.strike * s, y1 - D.strike * s, D.width * s, STRONG, 1, 2)
    end
end

-- How a thing you did ended, as Pennant draws it: "took", "lost", "open"
-- (a claim or assault still contested at the end); nil for a defence.
local function Ended(d)
    if d.verb == "d" then return nil end
    return d.outcome or "open"
end

-- The tally of `n` at x (its left), y (its middle), scale `s`, in `colour`.
-- `Stroke(x1, y1, x2, y2, width)` lays a stroke (the board's or a strip's).
local function TallyStrokes(Stroke, n, x, y, s)
    local T, LT = AP.TALLY, LOOK.tally
    local jit = { 0, 0.6, -0.4, 0.3 }
    while n > 0 do
        local k = min(5, n)
        for j = 1, min(k, 4) do
            local u = x + (T.over + (j - 1) * T.gap) * s
            local hh = (LT.h + jit[j]) * s
            Stroke(u - LT.lean / 2, y + hh / 2, u + LT.lean / 2, y - hh / 2, LT.width * s)
        end
        if k >= 5 then Stroke(x, y + LT.rise / 2 * s, x + (2 * T.over + 3 * T.gap) * s, y - LT.rise / 2 * s, LT.width * s) end
        local w = k >= 5 and (2 * T.over + 3 * T.gap) or (T.over + (k - 1) * T.gap + T.width)
        x = x + (w + T.apart) * s
        n = n - k
    end
end

-- A hit over a mark of the map: the mouse's tooltip, the pad's stop once A
-- has taken it in; a diary person's opens their page.
local function Mark(bg, map, key, b, tip, guid)
    local hit = K.Hit(bg, b, function(self)
        local title, lines = tip()
        if guid then lines[#lines + 1] = Text.MATCH.fromDiary end
        K.Tip(self, title, lines, guid and Text.MATCH.open or nil)
    end, guid and function()
        Style.PlaySound("pageTurn")
        YourDiary.ToPerson(guid)
    end or nil)
    hit:SetFrameLevel(bg.board:GetFrameLevel() + LOOK.level.marks)
    hit.guid = guid
    hit.pad = { kind = "mark", key = "mark:" .. key, kept = guid ~= nil }
    map.marks[#map.marks + 1] = hit
    return hit
end

local function Box(x, y, w, h) return { x = x - w / 2, y = y - h / 2, w = w, h = h } end

--------------------------------------------------------------------------
-- The map's art
--------------------------------------------------------------------------

-- The art, laid the first time and kept (bg.kept.arathi): shown again on
-- every later drawing. Returns how many textures it is.
local function Art(bg)
    bg.kept = bg.kept or {}
    local layer = bg.kept.arathi
    if not layer then
        layer = {}
        local prims = ns.UI.ArathiArt.Prims(AP.MAP)
        for i, p in ipairs(prims) do
            local t = bg.board:CreateTexture(nil, p.draw[1], nil, p.draw[2])
            layer[i] = t
            if p.k == "q" then
                SK.Quad(bg, p, nil, p.draw[1], p.draw[2], t)
            else
                Style.Disc(t, p.r, p.g, p.b, p.a)
                t:SetSize(2 * p.rx, 2 * p.ry)
                t:SetPoint("CENTER", bg.board, "TOPLEFT", p.x, -p.y)
                if t.SetRotation then t:SetRotation(-p.th) end
            end
        end
        bg.kept.arathi = layer
    end
    if not layer.shown then
        for _, t in ipairs(layer) do t:Show() end
        layer.shown = true
    end
    return #layer
end

--------------------------------------------------------------------------
-- The corner stub
--------------------------------------------------------------------------

local function Stub(bg, story, match)
    local S = AP.HEAD.stub
    local s = K.Strip(bg, "stub", LOOK.level.stub)
    local b = { x = S.x, y = S.y, w = S.w, h = S.h, turn = S.turn }
    K.LayStrip(s, b, "match:" .. match.id .. ":stub", K.LOOK.paper.clip,
        { tapeAt = { x = S.w - 30, y = 3, slant = 24, w = 24, h = 10 } })
    local left, top = -S.w / 2, -S.h / 2
    local word = Text.StoryResult(story)
    if word then SK.Write(bg, s, Style.FRIZ, S.word, STRONG, word, left + S.pad, top + S.wordY) end
    local see = Text.StorySeeBoard()
    local link, lw = SK.Write(bg, s, Style.FRIZ, S.link, INK, see, left + S.pad, top + S.linkY)
    local line = K.StripLine(s, left + S.pad, top + S.linkY + S.link / 2 + 1, left + S.pad + lw - 2,
        top + S.linkY + S.link / 2 + 1, 1, GRAPHITE, Style.HAIRLINE)
    K.StripDone(s)
    SK.Trace(bg, { k = "strip", s = s, b = b, paper = K.LOOK.paper.clip })
    local hit = K.Hit(bg, b, function(self)
        link:SetTextColor(STRONG[1], STRONG[2], STRONG[3], 1)
        line:SetColorTexture(STRONG[1], STRONG[2], STRONG[3], Style.HAIRLINE_HOT)
        K.Tip(self, see, { Text.MatchSubtitle(match) })
    end, function()
        Style.PlaySound("pageTurn")
        YourDiary.OpenMatchBoard(true)
    end)
    hit:SetScript("OnLeave", function()
        GameTooltip:Hide()
        link:SetTextColor(INK[1], INK[2], INK[3], 1)
        line:SetColorTexture(GRAPHITE[1], GRAPHITE[2], GRAPHITE[3], Style.HAIRLINE)
    end)
    hit.pad = { kind = "stub", key = "stub", strip = s, heading = link }
end

--------------------------------------------------------------------------
-- A base's marks
--------------------------------------------------------------------------

local function DiaryGuid(name)
    if not name then return nil end
    return ns.Matches.Who({ name = name }, ns.Matches.DiaryNames())
end

-- A place's rust, crosses, skulls and tally (laid by AP.Bases or
-- AP.Stretches into `o`), each a stop with its tooltip: at base or hall
-- `b`, or on road stretch `st` (b 0).
local function DrawMarks(bg, story, map, o, b, st, seed)
    local id = st and st.key or b
    if o.stain then
        local n = #o.stain.blots
        for i, blot in ipairs(o.stain.blots) do
            -- (a place's rust shares `base` pieces of blot among its fights)
            bg.stainRoom = math.ceil(LOOK.stain.base / n)
            SK.Stain(bg, { x = blot.x, y = blot.y, a1 = blot.r, a2 = blot.r * 0.85, F = o.stain.F, deaths = {} },
                seed + i * 7)
        end
        -- (a stretch's rust is told by its own stop, DrawStretch)
        if not st then
            Mark(bg, map, "stain:" .. id, Box(o.stain.x, o.stain.y, 18, 16),
                function() return Text.ArathiStainTip(story, b) end)
        end
    end
    for _, c in ipairs(o.crosses) do
        SK.Cross(bg, c.x, c.y, LOOK.cross.k, STRONG, true)
        c.hit = Mark(bg, map, "death:" .. floor(c.d.t), Box(c.x, c.y, 9, 12),
            function() return Text.ArathiCrossTip(c.d, b, story) end, DiaryGuid(c.d.killer))
    end
    for _, k in ipairs(o.skulls) do
        Skull(bg, k.x, k.y, 1)
        k.hit = Mark(bg, map, "blow:" .. floor(k.blow.t), Box(k.x, k.y, 11, 11),
            function() return Text.ArathiSkullTip(story, k.blow, b) end, DiaryGuid(k.blow.who))
    end
    if o.tally then
        local T = o.tally
        local s = AP.MARKS.kills.tally
        Rect(bg, T.x + T.w / 2, T.y, T.w + 4, 11, PAPER, LOOK.tally.paper, 0)
        TallyStrokes(function(x1, y1, x2, y2, w) Line(bg, x1, y1, x2, y2, w, GRAPHITE, 1, 2) end, T.n, T.x, T.y, s)
        Mark(bg, map, "tally:" .. id, Box(T.x + T.w / 2, T.y, max(12, T.w + 6), 12),
            function() return Text.ArathiTallyTip(story, T.n) end)
    end
end

local function DrawBase(bg, story, map, base, hardest, seed)
    local b = base.b
    local here = story.bases[b]

    -- Your fights, deaths and kills there.
    DrawMarks(bg, story, map, base, b, nil, seed + b * 31)

    -- What you saw turn.
    local P = AP.MARKS.pennant
    for i, p in ipairs(base.pennants) do
        Disc(bg, p.x + 3, p.yb - 7, LOOK.halo.pennant, PAPER, LOOK.halo.pennantAlpha, 0)
        Pennant(bg, p.x, p.yb, p.ours, P.scale)
        local guid
        for _, l in ipairs(p.lines) do guid = guid or DiaryGuid(type(l.who) == "string" and l.who or nil) end
        Mark(bg, map, "seen:" .. b .. ":" .. i, Box(p.x + 3, p.yb - 6, 14, 15),
            function() return Text.ArathiSeenTip(story, b, p.lines) end, guid)
    end

    -- What you did: the ring inked over, a pennant planted for each thing,
    -- how it ended in its flag.
    if base.did then
        local pts, n = {}, 26
        for i = 0, n do
            local a = 3.7 + i / (n - 2) * 2 * pi
            pts[#pts + 1] = base.x + cos(a) * AP.MARKS.ring.r
            pts[#pts + 1] = base.y + sin(a) * AP.MARKS.ring.r
        end
        SK.PenLine(bg, pts, 1.6, STRONG, 0.95, 2, "arathiDidRing")
        for _, D in ipairs(base.did) do
            local first = D.list[1]
            Pennant(bg, D.x, D.yb, true, LOOK.did.scale, Ended(first))
            if first.verb == "d" then
                Line(bg, D.x - LOOK.did.foot / 2, D.yb, D.x + LOOK.did.foot / 2, D.yb, 1.4, STRONG, 1, 2)
            end
            Mark(bg, map, "did:" .. b .. ":" .. floor(first.t), Box(D.x + 4, D.yb - 8, 14, 18),
                function() return Text.ArathiDidTip(story, b, D.list) end)
        end
    end

    -- The ring itself: the base, the dead and your deaths there. A hall's
    -- only where something of yours happened there (no stop of nothing).
    local R = AP.MARKS.ring
    if not base.hall or #here.fights + #here.deaths + #here.blows + here.dead > 0 then
        map.rings[b] = Mark(bg, map, "ring:" .. b, Box(base.x, base.y, 2 * R.hit, 2 * R.hit),
            function() return Text.ArathiRingTip(story, b, hardest) end)
    end
    return here
end

-- A road stretch's marks (AP.Stretches'): the same rust, crosses and
-- kills, no ring; one stop at its middle for the stretch itself, its
-- tooltip the road and your rides on it (Jan, 30 Nov 2026).
local function DrawStretch(bg, story, map, q, seed)
    DrawMarks(bg, story, map, q, 0, q.st, seed)
    local H = AP.ROADM.hit
    q.hit = Mark(bg, map, "road:" .. q.key, Box(q.x, q.y, H.w, H.h),
        function() return Text.ArathiRoadTip(story, q.st) end)
end

--------------------------------------------------------------------------
-- A strip
--------------------------------------------------------------------------

-- A strip's small drawing beside its print: { kind, n, w }. The hardest
-- place's has none: its tally is on the map under the base, and on the
-- strip it pushed "28 Alliance dead" off the edge (Jan's screenshot, 30
-- Nov 2026).
local function Glyph(s, story)
    local k = s.kind
    if k == "friend" or k == "nemesis" then
        local n = min(s.count or 0, 6)
        return n > 0 and { kind = "crosses", n = n, w = n * 8 + 2 } or nil
    elseif k == "revenge" then
        return { kind = "revenge", w = 22 }
    elseif k == "road" then
        local n = min(s.deaths and #s.deaths or 0, 6)
        return n > 0 and { kind = "crosses", n = n, w = n * 8 + 2 } or nil
    elseif k == "fell" then
        local n = min(s.count or 0, 6)
        return n > 0 and { kind = "crosses", n = n, w = n * 8 + 2 } or nil
    elseif k == "person" then
        return { kind = "pennant", w = 12, ours = false }
    elseif k == "did" then
        return { kind = "pennant", w = 12, ours = true, ended = Ended(s) }
    end
end

-- Where everything on a strip `w` px wide goes: { h, head = { lines, size,
-- lh }, sub, print, graphite, glyph }; past `most` px it gives up its
-- graphite, then the diary's memory.
local function StripPlan(bg, s, story, w)
    local S = YourDiary.STORY_LOOK.strip
    local words = Text.ArathiStrip(s, story)
    local W = w - 2 * S.pad - 1
    local function Lines(t, path, size, most)
        if not t or t == "" then return {} end
        return K.Wrap(bg, t, path, size, W, most)
    end
    local plan = { words = words }
    local size, lh = S.head, S.lh
    local head = Lines(words.head, Style.NEUTON_ITALIC, size, 3)
    if #head > 2 then
        size, lh = S.small, S.smallLh
        head = Lines(words.head, Style.NEUTON_ITALIC, size, 3)
    end
    plan.head = { lines = head, size = size, lh = lh }
    plan.sub = Lines(words.sub, Style.NEUTON_ITALIC, S.sub, 1)
    plan.glyph = Glyph(s, story)
    local gw = plan.glyph and plan.glyph.w or 0
    plan.print = words.print and K.Wrap(bg, words.print, Style.FRIZ, S.print, W - gw - (gw > 0 and 4 or 0), 1) or {}
    plan.graphite = Lines(words.graphite, Style.NEUTON_ITALIC, S.graphite, 2)
    local function Height()
        local h = S.top + #plan.head.lines * plan.head.lh + #plan.sub * S.subLh
        if plan.glyph or #plan.print > 0 then h = h + 15 end
        return h + #plan.graphite * S.gLh + S.foot
    end
    if Height() > 110 then plan.graphite = {} end
    if Height() > 110 then plan.sub = {} end
    plan.h = Height()
    return plan
end

local function DrawGlyph(strip, g, lx, ly)
    local function L(x1, y1, x2, y2, w, c) K.StripLine(strip, x1, y1, x2, y2, w, c or STRONG, 1) end
    local function CrossAt(x)
        L(x + 4, ly - 4, x + 4, ly + 4, 1.6)
        L(x + 1.4, ly - 1.6, x + 6.6, ly - 1.6, 1.6)
    end
    if g.kind == "crosses" then
        for i = 1, g.n do CrossAt(lx + (i - 1) * 8) end
    elseif g.kind == "revenge" then
        CrossAt(lx)
        -- (the skull, small: a disc and a jaw in ink, eyes cut back)
        local x, y, s = lx + 15, ly, 0.8
        local S = LOOK.skull
        local paper = strip.Paper and strip:Paper() or PAPER
        SK.StripDisc(strip, x, y - S.up * s, S.head * s, STRONG, 1)
        L(x - S.jaw[1] * s / 2, y + S.down * s, x + S.jaw[1] * s / 2, y + S.down * s, S.jaw[2] * s)
        SK.StripDisc(strip, x - S.eyeX * s, y - S.eyeY * s, S.eye * s, paper, 1)
        SK.StripDisc(strip, x + S.eyeX * s, y - S.eyeY * s, S.eye * s, paper, 1)
        SK.StripDisc(strip, x, y + S.noseY * s, S.nose * s, paper, 1)
    elseif g.kind == "tally" then
        TallyStrokes(function(x1, y1, x2, y2, w) L(x1, y1, x2, y2, w) end, g.n, lx, ly, AP.MARKS.kills.tally)
    elseif g.kind == "pennant" and g.ours and (g.ended == "open" or g.ended == "lost") then
        -- (how your claim or assault ended, as the map's flag draws it:
        -- drawn round in ink, its upper half inked or the flag struck)
        local x, y, k = lx + 2, ly - 7, 0.8
        L(x, y, x, y + 13 * k, 1.1 * k)
        local top, mid, foot = y + 0.5 * k, y + 4 * k, y + 8 * k
        L(x, top, x + 10 * k, mid, 0.9)
        L(x + 10 * k, mid, x, foot, 0.9)
        if g.ended == "open" then
            for j = 0, 1 do
                local yy = y + (1 + j * 1.6) * k
                L(x, yy, x + (10 - j * 2) * k, yy, 1.8 * k)
            end
        else
            L(x - 2 * k, foot + 2 * k, x + 12 * k, top - 2 * k, 1.1)
        end
    elseif g.kind == "pennant" then
        K.Pennant(strip, lx + 2, ly - 7, g.ours, 0.8)
    end
end

-- The pen rings round a person's marks, laid now and hidden: shown while
-- their strip is under the mouse or the pad.
local function PersonRings(bg, marks)
    local made = {}
    local R = LOOK.ring
    for i, m in ipairs(marks) do
        local rand = ns.UI.Pen.Random(floor(m.x * 13 + m.y * 7 + i))
        local pts, n = {}, 22
        local a0 = 3.6 + rand() * 0.4
        for j = 0, n do
            local a = a0 + j / (n - 2) * 2 * pi
            local k = 1 + (j / n) * 0.07
            pts[#pts + 1] = m.x + cos(a) * R.r * k
            pts[#pts + 1] = m.y + sin(a) * R.r * k * 0.92
        end
        local trace = bg.trace
        bg.trace = nil
        local ring = SK.PenLine(bg, pts, R.width, STRONG, 0.95, R.step, "arathiPersonRing")
        bg.trace = trace
        for _, t in ipairs(ring) do
            if t.SetDrawLayer then t:SetDrawLayer("OVERLAY", 6) end
            t:Hide()
            made[#made + 1] = t
        end
    end
    return made
end

-- The marks a person strip rings: the crosses of the deaths they dealt, a
-- revenge's skull too; where you fell, the crosses of those deaths.
local function PersonMarks(s, bases, stretches)
    local out = {}
    if s.kind == "fell" then
        local base = bases[s.b]
        for _, c in ipairs(base and base.crosses or {}) do out[#out + 1] = c end
        return out
    end
    if not (s.kind == "friend" or s.kind == "nemesis" or s.kind == "revenge") then return out end
    local places = {}
    for _, base in pairs(bases) do places[#places + 1] = base end
    for _, q in ipairs(stretches or {}) do places[#places + 1] = q end
    for _, base in ipairs(places) do
        for _, c in ipairs(base.crosses) do
            if c.d.killer == s.name then out[#out + 1] = c end
        end
        if s.kind == "revenge" then
            for _, k in ipairs(base.skulls) do
                if k.blow.t == s.t then out[#out + 1] = k end
            end
        end
    end
    return out
end

local function DrawStrip(bg, k, q, plan, story, match, bases, stretches)
    local S, LD = YourDiary.STORY_LOOK.strip, YourDiary.STORY_LOOK.leader
    local s, b = q.s, q.box
    local strip = K.Strip(bg, "arathi" .. k, LOOK.level.strip)
    local tag = s.kind == "friend" or s.kind == "nemesis"
    local paper = tag and K.LOOK.paper.tag or K.LOOK.paper.slip
    K.LayStrip(strip, b, "match:" .. match.id .. ":arathi:" .. s.kind .. ":" .. floor(s.t or 0), paper,
        { tapeAt = { x = b.w * (k % 2 == 0 and 0.75 or 0.2), y = 3, slant = k % 2 == 0 and 28 or -28, w = 22, h = 10 } })
    local left, top = -b.w / 2, -b.h / 2
    local y = top + S.top
    local lx = left + S.pad
    local heading
    local name = s.guid and SK.First(s.name)
    for _, l in ipairs(plan.head.lines) do
        local ly = y + plan.head.lh / 2
        local fs = SK.Write(bg, strip, Style.NEUTON_ITALIC, plan.head.size, STRONG, l, lx, ly)
        heading = heading or fs
        -- (a diary person's name underlined in rubric, as on Warsong's)
        local at = name and l:find(name, 1, true)
        if at then
            local a = K.Measure(bg, l:sub(1, at - 1), Style.NEUTON_ITALIC, plan.head.size)
            local w = K.Measure(bg, name, Style.NEUTON_ITALIC, plan.head.size)
            K.StripUnder(strip, lx + a - 1, lx + a + w - 2, ly + plan.head.size * 0.42, 0.8, 1.3, RUBRIC, 6)
        end
        y = y + plan.head.lh
    end
    for _, l in ipairs(plan.sub) do
        SK.Write(bg, strip, Style.NEUTON_ITALIC, S.sub, INK, l, lx, y + S.subLh / 2)
        y = y + S.subLh
    end
    if plan.glyph or #plan.print > 0 then
        local gw = plan.glyph and plan.glyph.w or 0
        if plan.glyph then DrawGlyph(strip, plan.glyph, lx, y + 8) end
        for _, l in ipairs(plan.print) do
            SK.Write(bg, strip, Style.FRIZ, S.print, INK, l, lx + gw + (gw > 0 and 4 or 0), y + 8)
        end
        y = y + 15
    end
    for _, l in ipairs(plan.graphite) do
        SK.Write(bg, strip, Style.NEUTON_ITALIC, S.graphite, GRAPHITE, l, lx, y + S.gLh / 2)
        y = y + S.gLh
    end
    K.StripDone(strip)
    SK.StripDiscsDone(strip)
    SK.Trace(bg, { k = "strip", s = strip, b = b, paper = paper })

    -- The leader, in pencil; inked, and the person's marks ringed, while
    -- the strip is looked at. A strip of no base has no leader (Jan, 30
    -- Nov 2026: the map must not invent a place for it).
    local strokes = q.leader and SK.PenLine(bg, q.leader, LD.width, GRAPHITE, LD.alpha, 3, "storyLeader") or {}
    local dot = q.leader and SK.Dot(bg, q.ex, q.ey, LD.dot, GRAPHITE, 0.9, "storyLeaderDot")
    local rings = PersonRings(bg, PersonMarks(s, bases, stretches))
    local function Ink(hot)
        local c, a = hot and STRONG or GRAPHITE, hot and LD.hot or LD.alpha
        for _, t in ipairs(strokes) do t:SetColorTexture(c[1], c[2], c[3], a) end
        if dot then dot:SetVertexColor(c[1], c[2], c[3], hot and 1 or 0.9) end
        for _, t in ipairs(rings) do t:SetShown(hot) end
    end

    local guid = s.guid
    local hit = K.Hit(bg, b, function(self)
        Ink(true)
        local title, lines = Text.ArathiStripTip(s, story)
        if guid then lines[#lines + 1] = Text.MATCH.fromDiary end
        K.Tip(self, title, lines, guid and Text.MATCH.open or nil)
    end, guid and function()
        Style.PlaySound("pageTurn")
        YourDiary.ToPerson(guid)
    end or nil)
    hit:SetScript("OnLeave", function()
        GameTooltip:Hide()
        Ink(false)
    end)
    hit.guid = guid
    hit.rings = rings
    hit.pad = { kind = "strip", key = "arathi:" .. s.kind .. ":" .. floor(s.t or 0), strip = strip, heading = heading,
        kept = guid ~= nil }
    return hit, strip
end

--------------------------------------------------------------------------
-- The page
--------------------------------------------------------------------------

-- Where the pad lands as A takes it onto the map: the hardest place's
-- ring, else the base with most of yours, else the first.
local function FirstBase(story, hardest)
    if hardest then return hardest.b end
    local best, most = 1, -1
    for b, base in ipairs(story.bases) do
        local n = #base.fights + #base.deaths + #base.blows + base.dead + #base.seen + #base.did
        if n > most then best, most = b, n end
    end
    return best
end

-- Draws Arathi `match` of piece `e` across the right page. `back`: the
-- session's key where it has an overview (its way back). Returns how many
-- plates it shows (none), or nil where the match tells no story (the
-- board is drawn then).
function YourDiary.DrawArathi(e, match, back)
    local own = ns.JoinName(ns.Characters.Name(match.me or ns.ownGUID))
    local story = ns.ArathiStory.Build(match, { own = own })
    if not story then return nil end
    local bg = K.Board()
    bg.board:Show()
    K.Begin(bg)
    bg.match, bg.session, bg.story = match, nil, story
    bg.storyLines = {}
    bg.trace = YourDiary.storyTrace and {} or nil

    -- The head, one small line in the hand (Jan, 16 Nov: the heading is
    -- not important): the title's big lettering, seal and rule are put
    -- away. First, so the pad lands on it as the page opens.
    for _, fs in ipairs(bg.title) do fs:Hide() end
    bg.seal:Hide()
    bg.sub:SetText("")
    local HT = AP.HEAD.title
    local head = Text.ArathiHead(story, Text.MatchMap(match))
    local headFs, hw = K.Words(bg, "arathiHead", Style.NEUTON_ITALIC, HT.size, STRONG, head, HT.x, HT.y)
    SK.Trace(bg, { k = "t", x = HT.x, y = HT.y, w = hw, size = HT.size, text = head, c = STRONG, hand = true })
    K.Hit(bg, { x = HT.x - 2, y = HT.y - HT.size / 2 - 2, w = hw + 4, h = HT.size + 4 }, function(self)
        K.Tip(self, Text.MatchMap(match), { Text.MatchSubtitle(match) })
    end).pad = { kind = "title", key = "title", words = headFs }

    -- The way back to the evening, under it, only where the session has one.
    if back then
        local B = AP.HEAD.back
        local link = K.LinkWord(bg, Text.MATCH.back, B.x, B.y, false, nil, function()
            Style.PlaySound("pageTurn")
            YourDiary.OpenMatches(back)
        end)
        link.pad.kind, link.pad.key = "back", "back"
        SK.Trace(bg, { k = "t", x = B.x, y = B.y, w = 0, size = 11, text = Text.MATCH.back, c = GRAPHITE })
    end

    -- The corner stub: the board's clipping, its way in.
    Stub(bg, story, match)

    -- The map: its art, its places' names.
    bg.artTextures = Art(bg)
    local labelSize = ns.UI.ArathiArt.LOOK.label.size * AP.MAP.size / ns.UI.ArathiArt.VIEW.w
    local baseWidth, hallWidth = {}, {}
    for _, l in ipairs(ns.UI.ArathiArt.Labels(AP.MAP)) do
        local words
        if l.hall then
            words = Text.ArathiHall(l.key == "trollbane" and 1 or 2)
        else
            for b, base in ipairs(ns.Matches.BASES) do if base.key == l.key then words = Text.ArathiBase(b) end end
        end
        if words then
            local _, w = K.Words(bg, "arathiLabel", Style.NEUTON_ITALIC, labelSize, STRONG, words, l.x, l.y,
                l.right and "RIGHT" or "LEFT", LOOK.label.alpha)
            SK.Trace(bg, { k = "t", x = l.right and l.x - w or l.x, y = l.y, w = w, size = labelSize, text = words,
                c = STRONG, hand = true })
            if l.hall then hallWidth[l.key == "trollbane" and 1 or 2] = w else
                for b, base in ipairs(ns.Matches.BASES) do if base.key == l.key then baseWidth[b] = w end end
            end
        end
    end

    -- The marks, base by base.
    local M = AP.MAP
    local map = { i = 1, key = "map", kind = "map", marks = {}, rings = {},
        box = { x = M.x + 4, y = M.y + 4, w = M.size - 8, h = M.size - 8 } }
    bg.storyLines[1] = map
    local hardest
    for _, s in ipairs(story.strips or {}) do if s.kind == "hardest" then hardest = s end end
    -- (the halls after the bases, story.bases 6 and 7: their names are the
    -- art's labels, hallWidth)
    local nb = #ns.Matches.BASES
    local bases = AP.Bases(story, function(b) return baseWidth[b] or hallWidth[b - nb] or 60 end)
    local seed = Surface.Seed("arathi:" .. tostring(match.id))
    for _, base in pairs(bases) do DrawBase(bg, story, map, base, hardest, seed) end
    map.first = "mark:ring:" .. FirstBase(story, hardest)
    bg.arathiBases = bases

    -- The roads you kept riding, their marks between their places.
    local halls = AP.Halls(function(i) return hallWidth[i] end)
    local roads = ns.UI.ArathiMapData and ns.UI.ArathiMapData.roads
    local stretches = AP.Stretches(story, bases, roads, halls)
    for i, q in ipairs(stretches) do DrawStretch(bg, story, map, q, seed + 7919 * i) end
    bg.arathiStretches = stretches

    -- The strips, pasted where the map has nothing of yours.
    local list = {}
    for _, s in ipairs(story.strips or {}) do
        local w = AP.STRIP.w[s.kind] or 134
        local plan = StripPlan(bg, s, story, w)
        list[#list + 1] = { s = s, w = w, h = plan.h, plan = plan }
    end
    local placed = AP.Strips(list, bases, halls, stretches)
    map.strips = {}
    for k, q in ipairs(placed) do
        local plan
        for _, it in ipairs(list) do if it.s == q.s then plan = it.plan end end
        local hit, strip = DrawStrip(bg, k, q, plan, story, match, bases, stretches)
        map.strips[#map.strips + 1] = { box = q.box, hit = hit, strip = strip, s = q.s,
            to = q.to and { q.to.x, q.to.y } or nil, free = q.free }
    end

    K.Finish(bg)
    return 0
end
