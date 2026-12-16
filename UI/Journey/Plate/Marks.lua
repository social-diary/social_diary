-- What is drawn on a plate's map: the core marks' shapes, how marks keep
-- apart, the trail, the flights, the pins, every moment's mark
-- (DrawMoments), the passes after them, and the accounts the marks'
-- tooltips are told from. One of the plate's four files: the spec is the
-- header of Plate.lua in this folder, whose New asks Parts.Marks here to
-- build this part of each plate.

local addonName, ns = ...

local Style = ns.Style
local Trail = ns.UI.InkTrail
local Plate = ns.UI.JourneyPlate
local Parts = Plate.Parts
local Clamp, Tip = Parts.Clamp, Parts.Tip
local Clip, Pieces = Plate.Clip, Plate.Pieces
-- The registries (Plate.RegisterMark, Plate.RegisterPass in Plate.lua).
local MARKS, MARK_ALL, PASS_ORDER = Plate.MARKS, Parts.MARK_ALL, Plate.PASS_ORDER

-- No kind's glyph beside a pool on a plate: at close-up scale the small
-- strokes read as letters (9 Oct, in the client). The ink's tint and the
-- pool's tooltip say what was done there.
-- A death's cross on its dot of paper: `gap` px out from the footprint's
-- edge toward the upper left, so the dot (`dot` across) just touches it.
local DEATH = { gap = 5, dot = 10 }
-- A level pin moved off a pool: `gap` past its edge, its leader `leader`
-- wide in the pin's colour at `leaderAlpha`. The pin where the level began
-- is paper inside a ring of ink `ring` px wide, its number in ink.
local PIN = { gap = 5, leader = 1.2, leaderAlpha = 0.8, ring = 1.5 }
-- A flight: dashes `dash` long, `gap` apart, `width` wide.
-- Its ends are rings `ring` px across, one a flight master: ends on one
-- map within `node` yards are one node. The take-off is the last spot seen
-- before the taxi (a capture tick is 5 s, so up to a mount's run short of
-- the master), the landing the first after, a little way off the master's
-- feet; two masters in one zone stand hundreds of yards apart.
local FLIGHT = { dash = 5, gap = 4, width = 1.5, alpha = 0.9, ring = 8, node = 50 }
-- The marks: their sizes in pixels on the screen, the paper halo round
-- them, the square that takes the mouse. `first` is the hollow lozenge
-- (wide, tall), its ink `line` px; a note a slip with a corner folded
-- (`fold` px); a door an arch. A level's pin is as wide as its number and
-- `pinPad` more.
-- Marks never touch (9 Oct, in the client: two marks side by side read as
-- letters, "O8", "ΠE"): each keeps `clear` px round itself; one landing on
-- another moves out to the first free place on rings `step` px apart
-- (`tries` rings of eight headings), with a graphite hairline back to
-- where it belongs (`tether`: width, alpha) once it moved past its size.
-- People met on one spot share one mark (`merge` px), the likeliest to
-- matter on top (`first` of PRIORITY), its tooltip telling the rest.
local MARK = { hover = 16, halo = 0.75, together = 11, hole = 5, fight = 10, note = { 8, 10 }, noteTurn = 0.14,
    fold = 3.5, door = 10, pin = 13, pinPad = 5, first = { 8.4, 10.4 }, line = 1.2, clear = 3, step = 7, tries = 4,
    merge = 8, tether = { 0.8, 0.5 } }
-- Two marks only a person's own page puts on its plate (UI/Journal/
-- PersonPlate.lua; the person-page proposal: "trades and /say as a dot",
-- "last seen as a rubric X"): `dot`, a trade or a word said there, an ink
-- dot `dot` px across; `seen`, where they were last seen, a cross of two
-- rubric strokes `seen` px long and `seenWidth` wide. No moment of Your
-- Diary's has either kind, so its plates never draw them.
MARK.dot, MARK.seen, MARK.seenWidth = 6, 9, 2
-- A moment of a kind it does not know (a feature's, joined to a person's
-- marks: a registered mark's `join`) is the least likely to matter.
local PRIORITY = { fight = 1, session = 2, note = 3, first = 4, seen = 5, dot = 6 }
-- A doorway's arch, as shares of its size (MARK.door on a plate; the
-- ledger's margin draws the same, LEDGER.door in UI/Journey/Look.lua):
-- a square `body` `w` wide, `h` tall, its middle `y` below the mark's
-- middle (y down), and a round `head` `size` across, its middle `y` off
-- it. The head's lower half lies in the body, so the two are one arch.
local DOOR = { body = { y = 0.18, w = 0.8, h = 0.62 }, head = { y = -0.1, size = 0.8 } }
-- What a plate marks at most; past it, the rest is left off. The trail's
-- own caps are InkTrail's; a registered mark's (Plate.RegisterMark) is
-- its `cap`, filled in here under its `count` as it registers.
local CAP = { meetings = 150, flights = 40, dashes = 600, dungeons = 30, pins = 80, firsts = 60 }
-- A piece of ink may reach `SPILL` px past the art's edge (onto the neat
-- line), and is left off past that: the window cuts a pool its edge
-- crosses, as the art is cut.
local SPILL = 2

-- No label on a plate: a dungeon's name is in its door's tooltip, as a
-- pool's place is in the pool's (9 Oct, in the client: a name beside its
-- door ran into the marks).

-- Whether a segment, a mark or a moment falls in the open entry's time:
-- drawn, or else left off.
local function During(from, to, entry)
    if not entry then return true end
    if to and to > from then return from < entry.to and to > entry.from end
    return from >= entry.from and from < entry.to
end

-- The accounts the marks' tooltips are told from (UI/Journey/Text/Tips.lua):
-- what is drawn as one mark, gathered here into one plain table, so the
-- words need not know how the marks were merged (as Ink.Account does a
-- pool's; 9 Nov 2026). Each widens `a`'s from, to, levelFrom and levelTo.
local function Widen(a, from, to, lo, hi)
    if from and (not a.from or from < a.from) then a.from = from end
    to = to or from
    if to and (not a.to or to > a.to) then a.to = to end
    lo, hi = lo or hi, hi or lo
    if lo and (not a.levelFrom or lo < a.levelFrom) then a.levelFrom = lo end
    if hi and (not a.levelTo or hi > a.levelTo) then a.levelTo = hi end
end

-- A flight ring's flights (Text.Flights): which way each went from this
-- map, and when they took off.
local function FlightAccount(segs, mapID)
    local a = { flights = {} }
    for _, seg in ipairs(segs) do
        local f = { other = seg.mapID1 == mapID and seg.mapID2 or seg.mapID1 }
        if seg.mapID1 ~= seg.mapID2 then f.out = seg.mapID1 == mapID end
        a.flights[#a.flights + 1] = f
        Widen(a, seg.from, seg.from, seg.levelFrom, seg.levelFrom)
    end
    return a
end

-- A door's visits (Text.Dungeon): its name, how many, the time inside.
local function DoorAccount(segs)
    local a = { name = segs[1].name, visits = #segs, seconds = 0 }
    for _, seg in ipairs(segs) do
        local seconds = seg.seconds or ((seg.to or seg.from) - seg.from)
        a.seconds = a.seconds + seconds
        Widen(a, seg.from, seg.to or (seg.from + seconds), seg.levelFrom, seg.levelTo)
    end
    return a
end

-- A people's spot (Text.Company): its sessions (each once, with the
-- longest share of anyone's time in it this entry, Recap's `seconds`),
-- fights, notes and first sightings; the entry's level, or a sighting's.
local function CompanyAccount(list, entry, fights)
    local a = { sessions = {}, fights = {}, notes = {}, firsts = {}, index = fights }
    local level = entry and entry.level
    -- Each thing once: a session is a moment of each of its people, a note
    -- of each it is about.
    local held, seen = {}, {}
    for _, m in ipairs(list) do
        local key = m.mark or m.note or m.first
        if m.kind == "session" and m.session then
            local s = m.session
            local seconds = m.seconds or ns.Sessions.Duration(s)
            local h = held[s]
            if not h then
                -- From when it began (in this entry), not where its mark
                -- was settled.
                local from = s.startedAt or m.t
                if entry and entry.from and from < entry.from then from = entry.from end
                h = { session = s, seconds = seconds, from = from }
                held[s] = h
                a.sessions[#a.sessions + 1] = h
            elseif seconds > h.seconds then
                h.seconds = seconds
            end
            Widen(a, h.from, h.from + h.seconds, level, level)
        elseif key and not seen[key] then
            seen[key] = true
            if m.kind == "fight" then
                a.fights[#a.fights + 1] = m.mark
                Widen(a, m.t, m.t, level, level)
            elseif m.kind == "note" then
                a.notes[#a.notes + 1] = m.note
                Widen(a, m.t, m.t, level, level)
            elseif m.kind == "first" then
                a.firsts[#a.firsts + 1] = m.first
                local t = m.first.t or m.t
                Widen(a, t, t, level or m.first.level, level or m.first.level)
            end
        end
    end
    table.sort(a.notes, function(x, y) return (x.time or 0) < (y.time or 0) end)
    return a
end

--------------------------------------------------------------------------
-- A plate's marks
--------------------------------------------------------------------------

-- `shared` is New's (Plate.lua): the plate, its pools and primitives,
-- under the names they have there. Gives back DrawTrail, DrawFlights,
-- DrawMoments and Passes on it; plate.spots and plate.crosses are made
-- here.
function Parts.Marks(shared)
    -- The words, from UI/Journey/Text/, which loads after this file.
    local Text = ns.UI.JourneyText
    local P, INK, INK_STRONG = Style.PAPER, Style.INK, Style.INK_STRONG
    local plate, K = shared.plate, shared.K
    local Place, PlaceText, Width, Quad, Light = K.Place, K.PlaceText, K.Width, K.Quad, K.Light
    local trailQuads, trailDiscs, dashPool, washPool = shared.trailQuads, shared.trailDiscs, shared.dashPool,
        shared.washPool
    local pinPool, leaderPool, numberPool, hoverPool = shared.pinPool, shared.leaderPool, shared.numberPool,
        shared.hoverPool
    local markHaloPool, markPool, markInnerPool = shared.markHaloPool, shared.markPool, shared.markInnerPool
    local Fill, Dot, Box, Stroke = shared.Fill, shared.Dot, shared.Box, shared.Stroke
    local DrawPrim, OnPage = shared.DrawPrim, shared.OnPage

    -- The core marks, each drawn round x, y with the pools given (ink, and
    -- its paper inside). A registered kind's shape is its spec's `draw`,
    -- registered through Plate.RegisterMark (Plate.lua).
    local SHAPES = {}

    -- A death: a small cross on a dot of paper.
    function SHAPES.death(ink, _, x, y, halo)
        if halo then Dot(halo, x, y, DEATH.dot, P, 0.85) end
        Box(ink, x, y + 0.5, 1.8, 8, INK_STRONG, 1)
        Box(ink, x, y - 1.5, 5.5, 1.8, INK_STRONG, 1)
    end
    -- A dungeon: the dark arch of its doorway, a round head on a square
    -- foot (never the posts and lintel, which read as a letter), as DOOR.
    function SHAPES.dungeon(ink, _, x, y)
        local d, B, D = MARK.door, DOOR.body, DOOR.head
        Box(ink, x, y + d * B.y, d * B.w, d * B.h, INK_STRONG, 1)
        Dot(ink, x, y + d * D.y, d * D.size, INK_STRONG, 1)
    end
    function SHAPES.pin(ink, _, x, y, size)
        Dot(ink, x, y, size or MARK.pin, Style.RUBRIC, 0.92)
    end
    function SHAPES.session(ink, inner, x, y)
        Dot(ink, x, y, MARK.together, INK_STRONG, 0.95)
        Dot(inner, x, y, MARK.hole, P, 1)
    end
    function SHAPES.fight(ink, _, x, y)
        local f = MARK.fight
        Stroke(ink, x - f / 2, y - f / 2, x + f / 2, y + f / 2, 2, Style.ACCENT, 1)
        Stroke(ink, x - f / 2, y + f / 2, x + f / 2, y - f / 2, 2, Style.ACCENT, 1)
    end
    -- A note: a slip, a little turned, its upper right corner folded down
    -- in paper where corners can move (no lines on it: they read as "8").
    function SHAPES.note(ink, inner, x, y)
        local w, h, f, t = MARK.note[1], MARK.note[2], MARK.fold, MARK.noteTurn
        Box(ink, x, y, w, h, INK, 0.95, t)
        -- The slip's own turn on the card, y down (Place turns it the
        -- other way on the screen, where y runs up).
        local c, s = math.cos(t), math.sin(t)
        local function At(u, v) return x + u * c + v * s, y - u * s + v * c end
        local x1, y1 = At(w / 2 - f, -h / 2)
        local xc, yc = At(w / 2, -h / 2)
        local x2, y2 = At(w / 2, -h / 2 + f)
        local fold = inner:Next()
        Fill(fold, P[1], P[2], P[3], 0.95)
        if not Quad(fold, x1, y1, xc, yc, x2, y2, x2, y2) then fold:Hide() end
    end
    -- A first sighting (JRN-23): a hollow lozenge, ink round paper. Its
    -- corners on the card where they can move; else a square turned on its
    -- point, a little smaller.
    local function Lozenge(pool, x, y, hw, hh, colour, alpha)
        local texture = pool:Next()
        Fill(texture, colour[1], colour[2], colour[3], alpha)
        if not Quad(texture, x, y - hh, x + hw, y, x, y + hh, x - hw, y) then
            local side = (hw + hh) / math.sqrt(2)
            Place(texture, x - side / 2, y - side / 2, side, side, math.pi / 4)
        end
    end
    function SHAPES.first(ink, inner, x, y)
        local hw, hh, t = MARK.first[1] / 2, MARK.first[2] / 2, MARK.line
        Lozenge(ink, x, y, hw + t, hh + t * hh / hw, INK_STRONG, 1)
        Lozenge(inner, x, y, hw, hh, P, 0.95)
    end
    -- A person's page's own (MARK.dot, MARK.seen): a dot of ink, and the
    -- rubric cross of where they were last seen.
    function SHAPES.dot(ink, _, x, y)
        Dot(ink, x, y, MARK.dot, INK_STRONG, 0.95)
    end
    function SHAPES.seen(ink, _, x, y)
        local h = MARK.seen / 2
        Stroke(ink, x - h, y - h, x + h, y + h, MARK.seenWidth, Style.RUBRIC, 1)
        Stroke(ink, x - h, y + h, x + h, y - h, MARK.seenWidth, Style.RUBRIC, 1)
    end
    -- The paper round a mark, so it reads over the art.
    local function Halo(x, y, size, round)
        if round then
            Dot(markHaloPool, x, y, size, P, MARK.halo)
        else
            Box(markHaloPool, x, y, size, size, P, MARK.halo * 0.8)
        end
    end

    -- What a registered mark draws with (Plate.RegisterMark's kit): the
    -- marks' pools and the card's own strokes, so it turns and is lit with
    -- the card.
    local kit = { ink = markPool, inner = markInnerPool, halo = markHaloPool, Dot = Dot, Box = Box, Stroke = Stroke,
        Quad = Quad, Place = Place, Fill = Fill, Light = Light, Clamp = Clamp, P = P,
        INK_STRONG = INK_STRONG }

    ----------------------------------------------------------------------
    -- The road

    -- Marks never touch (MARK): each claims a disc, its radius `r` and
    -- MARK.clear round it. One landing on another steps out: along `ax`,
    -- `ay` (a unit vector) when given, so a mark beside a pool only ever
    -- moves further out from it; else to the first free place on rings
    -- round where it belongs, up and to the right first. Moved past its
    -- size, it is tethered back by a graphite hairline.
    local spots = {}
    local function Clear(x, y, r)
        for _, s in ipairs(spots) do
            local dx, dy = s[1] - x, s[2] - y
            local d = r + s[3] + MARK.clear
            if dx * dx + dy * dy < d * d then return false end
        end
        return true
    end

    local function Tether(x0, y0, x, y, r)
        local dx, dy = x - x0, y - y0
        local d = math.sqrt(dx * dx + dy * dy)
        if d <= r + 1 then return end
        local G = Style.GRAPHITE
        Stroke(leaderPool, x0, y0, x - dx / d * r, y - dy / d * r, MARK.tether[1], G, MARK.tether[2])
    end

    local function Apart(x, y, r, ax, ay)
        r = r or MARK.together / 2
        local x0, y0 = x, y
        if not Clear(x, y, r) then
            local found
            for ring = 1, MARK.tries do
                if ax then
                    local tx, ty = x0 + ax * MARK.step * ring, y0 + ay * MARK.step * ring
                    if Clear(tx, ty, r) then found = { tx, ty } end
                else
                    for k = 0, 7 do
                        local a = -math.pi / 4 + k * math.pi / 4
                        local tx, ty = x0 + math.cos(a) * MARK.step * ring, y0 + math.sin(a) * MARK.step * ring
                        if Clear(tx, ty, r) then
                            found = { tx, ty }
                            break
                        end
                    end
                end
                if found then break end
            end
            if found then
                x, y = found[1], found[2]
                Tether(x0, y0, x, y, r)
            end
        end
        spots[#spots + 1] = { x, y, r }
        return x, y
    end
    -- For the tests: where the marks went, and how much room each took.
    plate.spots = spots
    -- The death crosses drawn: { x, y (on the card), segs (the stops or
    -- the road it marks), count }, read by the passes after the marks
    -- (Plate.RegisterPass), which may put the deaths kept with their
    -- killers on each (cross.deaths).
    local crosses = {}
    plate.crosses = crosses

    -- A stop's kind, for the trail.
    local function KindOf(seg)
        return Text.StopKind(seg) or "stayed"
    end

    -- The open entry's trail (UI/Ink/Trail.lua) from the stops in the window
    -- and the pieces of its roads, each primitive from its layer's pool;
    -- then a death's cross beside a pool, at its upper left, outside its
    -- footprint. Returns the pools, longest first.
    local function DrawTrail(sheet, entry, At, fullW, fullH, pxPerYard, opts)
        local window = plate.window
        local stops, roads = {}, {}
        for _, seg in ipairs(sheet.stops) do
            if During(seg.from, seg.to, entry) and At(seg.x, seg.y) then stops[#stops + 1] = seg end
        end
        for _, road in ipairs(sheet.roads) do
            if During(road.from, road.to, entry) then Pieces(road, window, roads) end
        end

        local box = { at = function(x, y) return At(x, y) end, fullW = fullW, fullH = fullH, pxPerYard = pxPerYard }
        local prims, built, pools = Trail.Build({ stops = stops, roads = roads }, box,
            { points = ns.Journey.Points, kind = KindOf, cap = opts.cap })
        -- Ink the window's edge would cut is left off (SPILL).
        local b = plate.box
        local function Inside(prim)
            local x0, y0, x1, y1
            if prim.k == "q" then
                x0, x1 = math.min(prim.x1, prim.x2, prim.x3, prim.x4), math.max(prim.x1, prim.x2, prim.x3, prim.x4)
                y0, y1 = math.min(prim.y1, prim.y2, prim.y3, prim.y4), math.max(prim.y1, prim.y2, prim.y3, prim.y4)
            else
                local r = math.max(prim.rx, prim.ry)
                x0, y0, x1, y1 = prim.x - r, prim.y - r, prim.x + r, prim.y + r
            end
            return x0 >= b[1] - SPILL and y0 >= b[2] - SPILL and x1 <= b[3] + SPILL and y1 <= b[4] + SPILL
        end
        local fallback, cut = 0, 0
        for _, prim in ipairs(prims) do
            if Inside(prim) then
                local pool = (prim.k == "q" and trailQuads or trailDiscs)[prim.layer]
                if not DrawPrim(prim, pool:Next()) then fallback = fallback + 1 end
            else
                cut = cut + 1
            end
        end

        local D = 0.7071
        for _, pool in ipairs(pools) do
            local e = pool.e
            -- (less the deaths the player left off the page, Core/Chosen.lua:
            -- their cross goes with them)
            local count = ns.Chosen.DeathsShown(ns.Journey.For(ns.UI.YourDiary.ViewingGUID()), pool.segs or { pool.seg }, pool.deaths)
            if pool.drawn and count > 0 then
                local d = Trail.Extent(e, -D, -D) + DEATH.gap
                pool.cx, pool.cy = Apart(e.x - d * D, e.y - d * D, DEATH.dot / 2, -D, -D)
                SHAPES.death(markInnerPool, nil, pool.cx, pool.cy, markHaloPool)
                crosses[#crosses + 1] = { x = pool.cx, y = pool.cy, segs = pool.segs or { pool.seg },
                    count = count }
            end
        end

        local counts = plate.counts
        for _, key in ipairs({ "quads", "dots", "dabs", "pools", "droplets", "stops", "roads", "step" }) do
            counts[key] = built[key]
        end
        counts.areas, counts.fallback, counts.cut = #pools, fallback, cut
        -- For the tests: the pools and the primitives drawn.
        plate.pools, plate.areas, plate.prims = pools, pools, prims
        return pools
    end

    -- The flights: one small red-brown ring for each flight master in the
    -- window (a node: the ends on this map within FLIGHT.node yards of
    -- each other), placed through Apart once, its tooltip telling every
    -- flight that left or landed there; each flight's dashes from its
    -- ring toward its other end (a node's ring too when that end is on
    -- this map, else where the client can say: ns.ProjectMapPos), cut at
    -- the window's edge, in red-brown: the open entry's only. One route
    -- flown more than once is dashed once.
    -- (16 Oct, in the client: three flights out of one flight master drew
    -- three rings side by side, each pushed off the last by Apart, and
    -- three lines from where the rings should have been.)
    local function DrawFlights(flights, mapID, At, entry, now, fullW, fullH)
        local shown, dashes = 0, 0
        local step = FLIGHT.dash + FLIGHT.gap
        local w = plate.window
        -- Yards across and down the map, to measure a node in: the client's,
        -- else the trail's guess across and the art's shape down.
        local across, down = ns.Journey.MapYards(mapID)
        if type(across) ~= "number" or across <= 0 then across = Trail.FOOT.yards end
        if type(down) ~= "number" or down <= 0 then down = across * fullH / fullW end
        local near = FLIGHT.node * FLIGHT.node

        -- The node an end at x, y (this map's units) belongs to: the first
        -- whose first end lies within FLIGHT.node yards, else a new one.
        local nodes = {}
        local function Node(seg, x, y)
            local into
            for _, node in ipairs(nodes) do
                local dx, dy = (x - node.x0) * across, (y - node.y0) * down
                if dx * dx + dy * dy <= near then
                    into = node
                    break
                end
            end
            if not into then
                into = { x0 = x, y0 = y, sx = 0, sy = 0, n = 0, flights = {} }
                nodes[#nodes + 1] = into
            end
            into.sx, into.sy, into.n = into.sx + x, into.sy + y, into.n + 1
            if into.flights[#into.flights] ~= seg then into.flights[#into.flights + 1] = seg end
            return into
        end

        -- Each flight of the open entry with an end on this map: `a` the
        -- node of that end (the take-off's when both are here), `b` the
        -- other end's node when it is here too, else `other`, `ox`, `oy`.
        -- The sheet holds every flight ever on this map, oldest first, so
        -- only the entry's own count against the cap: taken before the
        -- check, a zone flown through forty times had none on its newer
        -- plates.
        local list, inEntry = {}, 0
        for _, seg in ipairs(flights) do
            if inEntry >= CAP.flights then break end
            if During(seg.from, seg.to, entry) then
                inEntry = inEntry + 1
                local here1 = seg.mapID1 == mapID and seg.x1 and seg.y1
                local here2 = seg.mapID2 == mapID and seg.x2 and seg.y2
                local f = { seg = seg }
                if here1 then
                    f.a = Node(seg, seg.x1, seg.y1)
                    if here2 then
                        f.b = Node(seg, seg.x2, seg.y2)
                    else
                        f.other, f.ox, f.oy = seg.mapID2, seg.x2, seg.y2
                    end
                elseif here2 then
                    f.a = Node(seg, seg.x2, seg.y2)
                    f.other, f.ox, f.oy = seg.mapID1, seg.x1, seg.y1
                end
                if f.a then list[#list + 1] = f end
            end
        end

        -- A ring per node in the window, at the middle of its ends, stepped
        -- aside once; one hover, telling each flight in time order.
        local rings = 0
        for _, node in ipairs(nodes) do
            node.mx, node.my = node.sx / node.n, node.sy / node.n
            local x, y = At(node.mx, node.my)
            if x then
                x, y = Apart(x, y, FLIGHT.ring / 2 + 1)
                node.x, node.y = x, y
                rings = rings + 1
                Halo(x, y, FLIGHT.ring + 4, true)
                Dot(markPool, x, y, FLIGHT.ring, Style.ACCENT, 0.95)
                Dot(markInnerPool, x, y, FLIGHT.ring - 4, P, 1)
                local segs = node.flights
                hoverPool:Next(x, y, function() return Tip(Text.Flights(FlightAccount(segs, mapID), now)) end,
                    nil, "flight")
            end
        end

        -- The dashes: from the ring (the node's middle where it is out of
        -- the window) toward the other end, cut at the window's edge, and
        -- into the other ring where that end is a node here. A route
        -- already dashed (the same two nodes, or the same node toward the
        -- same far spot) is not dashed again.
        local lines, routes = {}, {}
        local function Dashed(f, tx, ty)
            for _, r in ipairs(routes) do
                if f.b then
                    if (r.a == f.a and r.b == f.b) or (r.a == f.b and r.b == f.a) then return true end
                elseif r.a == f.a and not r.b then
                    local dx, dy = (tx - r.tx) * across, (ty - r.ty) * down
                    if dx * dx + dy * dy <= near then return true end
                end
            end
            routes[#routes + 1] = { a = f.a, b = f.b, tx = tx, ty = ty }
            return false
        end
        for _, f in ipairs(list) do
            local a, b = f.a, f.b
            if a.x or (b and b.x) then shown = shown + 1 end
            local tx, ty
            if b then
                tx, ty = b.mx, b.my
            elseif f.ox and f.oy and f.other then
                tx, ty = ns.ProjectMapPos(f.other, mapID, f.ox, f.oy)
            end
            if tx and b ~= a then
                local cx1, cy1, cx2, cy2, t0, t1 = Clip(a.mx, a.my, tx, ty, w[1], w[2], w[3], w[4])
                if cx1 then
                    local ax, ay = At(cx1, cy1, true)
                    if t0 == 0 and a.x then ax, ay = a.x, a.y end
                    local bx, by = At(cx2, cy2, true)
                    if t1 == 1 and b and b.x then bx, by = b.x, b.y end
                    local line = { seg = f.seg, node = a, x1 = ax, y1 = ay, x2 = bx, y2 = by, dashes = 0 }
                    lines[#lines + 1] = line
                    if not Dashed(f, tx, ty) then
                        local dx, dy = bx - ax, by - ay
                        local length = math.sqrt(dx * dx + dy * dy)
                        local d = 0
                        while d < length and dashes < CAP.dashes do
                            local s1, s2 = d / length, math.min(d + FLIGHT.dash, length) / length
                            Stroke(dashPool, ax + dx * s1, ay + dy * s1, ax + dx * s2, ay + dy * s2,
                                FLIGHT.width, Style.ACCENT, FLIGHT.alpha)
                            dashes = dashes + 1
                            line.dashes = line.dashes + 1
                            d = d + step
                        end
                    end
                end
            end
        end
        -- For the tests: the nodes ({ x, y on the card (nil out of the
        -- window), mx, my in map units, flights }) and each flight's line ({ seg, node,
        -- x1, y1 (where its dashes start), x2, y2, dashes }).
        plate.flightNodes, plate.flightLines = nodes, lines
        -- `flights`: the flights with a ring on this plate; `flightNodes`:
        -- the rings.
        plate.counts.flights, plate.counts.flightNodes, plate.counts.dashes = shown, rings, dashes
    end

    ----------------------------------------------------------------------
    -- Drawing

    -- How much room a mark of `kind` claims (Apart's radius): a registered
    -- mark's own `radius`, else the core marks' by their look.
    local function Radius(kind)
        local mark = MARKS[kind]
        if mark and mark.radius then return mark.radius end
        if kind == "fight" then return MARK.fight / 2 + 1 end
        if kind == "note" then return MARK.note[2] / 2 + 1 end
        if kind == "first" then return MARK.first[2] / 2 + 1 end
        if kind == "dungeon" then return MARK.door / 2 + 1 end
        if kind == "dot" then return MARK.dot / 2 + 1 end
        if kind == "seen" then return MARK.seen / 2 + 1 end
        return MARK.together / 2 + 1
    end

    -- A level's pin at x, y: a disc as wide as its number, the number on
    -- it, stepped clear of the marks already down, on a wash of paper. The
    -- level reached in rubric, its number light; where the level began
    -- (`start`) ink round paper, its number in ink. Returns where it went.
    local function Pin(pin, x, y, now, start)
        local number = numberPool:Next()
        number:SetText(tostring(pin.level))
        local size = math.max(MARK.pin, Width(number) + MARK.pinPad)
        x, y = Apart(x, y, size / 2)
        Dot(washPool, x, y, size + 4, P, MARK.halo)
        local text = Style.TAG_TEXT
        if start then
            Dot(pinPool, x, y, size, INK_STRONG, 0.92)
            Dot(markHaloPool, x, y, size - 2 * PIN.ring, P, 1)
            text = INK_STRONG
        else
            SHAPES.pin(pinPool, nil, x, y, size)
        end
        number:SetTextColor(text[1], text[2], text[3])
        PlaceText(number, x, y, "CENTER")
        hoverPool:Next(x, y, function() return Tip(Text.Pin(pin, now)) end, nil, "pin")
        return x, y
    end

    -- A meeting's or a first sighting's tooltip: a title and its lines; a
    -- moment that brings its own words (`tip(m, now)`: a person's page's,
    -- UI/Journal/PersonPlate.lua) says them instead.
    local function MomentTip(m, entry, now, fights)
        if m.tip then return m.tip(m, now) end
        if m.kind == "first" then return Text.FirstSeen(m.first or m, now) end
        return Text.Meeting({ kind = m.kind, t = m.t, session = m.session, mark = m.mark, note = m.note,
            level = entry and entry.level }, now, fights)
    end

    -- The marks of what happened in the open entry (Recap.Moments), in
    -- ink: dungeons, the levels reached, then the people's marks. People
    -- met on one spot share one mark (MARK.merge), the likeliest to matter
    -- on top (PRIORITY) and its tooltip telling the rest. Each person's
    -- moment's mark is kept on the page (plate.where) for the margin
    -- notes' leaders.
    local PEOPLE = { session = true, fight = true, note = true, first = true, dot = true, seen = true }

    -- One card a page (3 Dec 2026, the user: "keep the mark, but limit to
    -- one card"; in the client, two plates of Alterac Mountains whose windows
    -- overlapped each wrote the killer's card for the one death). `elsewhere`
    -- (plate:Draw's opts.elsewhere, the page's: UI/Journey/Caption.lua's
    -- DrawPlates) is the moments, by their key (Recap.Key: Recap.Moments
    -- makes new tables each time it is asked, so a table is no name), whose
    -- margin note another plate of the page writes. Such a moment keeps its
    -- mark here, its place among the marks and its words under the mouse, as
    -- it is on this plate's map too; it is only left out of what the margin
    -- is chosen from: plate.people, a registered kind's kept marks
    -- (RegisterMark's `keep`) and so its `choose`, and a death cross of
    -- nothing but such deaths says so (cross.elsewhere, RegisterPass).
    -- `plate.marked` is then every moment marked here, by its key, for the
    -- page to give a moment no plate holds to the first plate showing it.
    -- Nil (a page of one plate, the full zone page, a person's plate):
    -- nothing is left out and nothing is keyed.
    local function DrawMoments(sheet, moments, mapID, At, pools, entry, now, fights, elsewhere)
        local counts = plate.counts
        local where, people = {}, {}
        plate.where, plate.people = where, people
        local marked = elsewhere and {} or nil
        plate.marked = marked
        local keys = {}
        local function Key(m)
            local key = keys[m]
            if not key then
                key = ns.JourneyRecap.Key(m)
                keys[m] = key
            end
            return key
        end
        -- Whether `m`'s note is another plate's; and `m` marked here.
        local function Elsewhere(m)
            if not elsewhere then return false end
            marked[Key(m)] = true
            return elsewhere[Key(m)] == true
        end
        -- `list` less the moments whose note is another plate's: the list
        -- itself where it loses none.
        local function Own(list)
            if not elsewhere then return list end
            local own, all = {}, true
            for _, m in ipairs(list) do
                if Elsewhere(m) then all = false else own[#own + 1] = m end
            end
            return all and list or own
        end
        local here = {}
        for _, m in ipairs(moments or {}) do
            if m.mapID == mapID and During(m.t, m.t, entry) then
                local x, y = At(m.x, m.y)
                if x then here[#here + 1] = { m = m, x = x, y = y } end
            end
        end

        -- The core's marks, first of all (the registry's "core" entry,
        -- Plate.RegisterMark): what they count, and the deaths on the road
        -- they find, are kept for the counts and RoadDeaths below.
        local doors, pins, moved, meetings, firsts, marks
        local deaths = {}
        local function CoreMarks()
            -- Dungeons: the arch of their door; their name is in its tooltip.
            -- The visits of one instance through one door (within
            -- MARK.merge) are one door, its tooltip telling them all (9 Nov
            -- 2026: two arches stepped apart for a run and its retry).
            doors = 0
            local doorsAt = {}
            for _, h in ipairs(here) do
                if h.m.kind == "dungeon" then
                    local seg, into = h.m.seg, nil
                    for _, d in ipairs(doorsAt) do
                        if d.name == seg.name and math.abs(d.x - h.x) <= MARK.merge
                            and math.abs(d.y - h.y) <= MARK.merge then
                            into = d
                            break
                        end
                    end
                    if not into and #doorsAt < CAP.dungeons then
                        into = { x = h.x, y = h.y, name = seg.name, segs = {}, moments = {} }
                        doorsAt[#doorsAt + 1] = into
                    end
                    if into then
                        into.segs[#into.segs + 1] = seg
                        into.moments[#into.moments + 1] = h.m
                    end
                end
            end
            for _, d in ipairs(doorsAt) do
                doors = doors + 1
                local segs = d.segs
                local x, y = Apart(d.x, d.y, Radius("dungeon"))
                Halo(x, y, MARK.door + 5, true)
                SHAPES.dungeon(markPool, markInnerPool, x, y)
                hoverPool:Next(x, y, function() return Tip(Text.Dungeon(DoorAccount(segs), now)) end, nil, "door")
                    .moments = d.moments
                Own(d.moments)
                local px, py = OnPage(x, y)
                for _, m in ipairs(d.moments) do
                    where[m] = { px, py, x = x, y = y }
                end
            end

            -- The levels reached in its time (the entry's own, and in a week
            -- past the cap any other), and the next level reached, where a
            -- level's entry ends: the level's road from pin to pin. A level's
            -- own pin is where it began; the rubric marks a level reached.
            -- A pin on a pool moves out past its
            -- footprint (away from its middle, up and right from a pin right
            -- on it), with a short leader back, so it never hides the pool.
            pins, moved = 0, 0
            plate.pinMarks = {}
            for i = 1, #sheet.pins do
                local pin = sheet.pins[i]
                local x, y = At(pin.x, pin.y)
                local inside = During(pin.at, pin.at, entry)
                local out = entry and entry.out and entry.out.level == pin.level
                local start = inside and entry and entry.kind == "level"
                if x and (inside or out) and pins < CAP.pins then
                    pins = pins + 1
                    local host
                    for _, pool in ipairs(pools) do
                        local e = pool.e
                        local dx, dy = x - e.x, y - e.y
                        local d = math.sqrt(dx * dx + dy * dy)
                        local edge = d < 0.5 and e.a1 or Trail.Extent(e, dx / d, dy / d)
                        if pool.drawn and d < edge + MARK.pin / 2 + 2
                            and (not host or e.a1 * e.a2 > host.e.a1 * host.e.a2) then
                            host = pool
                        end
                    end
                    if host then
                        local e = host.e
                        local dx, dy = x - e.x, y - e.y
                        local d = math.sqrt(dx * dx + dy * dy)
                        if d < 1 then dx, dy, d = 1, -1, math.sqrt(2) end
                        dx, dy = dx / d, dy / d
                        local edge = Trail.Extent(e, dx, dy)
                        local reach = edge + PIN.gap + MARK.pin / 2
                        x, y = e.x + dx * reach, e.y + dy * reach
                        Stroke(leaderPool, e.x + dx * edge, e.y + dy * edge, x - dx * MARK.pin / 2,
                            y - dy * MARK.pin / 2, PIN.leader, start and INK_STRONG or Style.RUBRIC, PIN.leaderAlpha)
                        moved = moved + 1
                    end
                    x, y = Pin(pin, x, y, now, start)
                    plate.pinMarks[#plate.pinMarks + 1] = { pin = pin, x = x, y = y, host = host, start = start }
                end
            end

            -- The people's spots: moments within MARK.merge of each other are
            -- one spot.
            local spotsOf = {}
            for _, h in ipairs(here) do
                local m = h.m
                if PEOPLE[m.kind] then
                    local into
                    for _, c in ipairs(spotsOf) do
                        if math.abs(c.x - h.x) <= MARK.merge and math.abs(c.y - h.y) <= MARK.merge then
                            into = c
                            break
                        end
                    end
                    if not into and #spotsOf < CAP.meetings then
                        into = { x = h.x, y = h.y, list = {} }
                        spotsOf[#spotsOf + 1] = into
                    end
                    if into then into.list[#into.list + 1] = m end
                elseif m.kind == "death" and m.seg and m.seg.kind ~= "stop" then
                    deaths[#deaths + 1] = h
                end
            end

            meetings, firsts, marks = 0, 0, 0
            for _, c in ipairs(spotsOf) do
                -- What is on it, each once (a session's people share it), the
                -- likeliest to matter first.
                local seen, what = {}, {}
                for _, m in ipairs(c.list) do
                    local key = m.session or m.mark or m.note or m.first or m
                    if not seen[key] then
                        seen[key] = true
                        what[#what + 1] = m
                        if m.kind == "first" then firsts = firsts + 1 else meetings = meetings + 1 end
                    end
                end
                table.sort(what, function(a, b)
                    local pa, pb = PRIORITY[a.kind] or 9, PRIORITY[b.kind] or 9
                    if pa ~= pb then return pa < pb end
                    return a.t < b.t
                end)
                local top = what[1]
                local x, y = Apart(c.x, c.y, Radius(top.kind))
                marks = marks + 1
                if top.kind == "first" then
                    Halo(x, y, MARK.first[2] + 5, true)
                else
                    local size = top.kind == "note" and 14 or top.kind == "dot" and MARK.dot + 1
                        or top.kind == "seen" and MARK.seen or MARK.together
                    Halo(x, y, size + 4, true)
                end
                SHAPES[top.kind](markPool, markInnerPool, x, y)
                -- One account of all on it (Text.Company, 9 Nov 2026: the
                -- spot stacked each moment's tooltip, its title and time
                -- over again); a person's page's moments, which bring their
                -- own words (`tip`), each in turn.
                local own = top.tip ~= nil
                local list = c.list
                hoverPool:Next(x, y, function()
                    if not own then return Tip(Text.Company(CompanyAccount(list, entry, fights), now)) end
                    local tip = Tip(MomentTip(top, entry, now, fights)) or {}
                    for k = 2, #what do
                        local title, lines = MomentTip(what[k], entry, now, fights)
                        if title and title ~= "" then tip[#tip + 1] = { title } end
                        for _, line in ipairs(lines or {}) do tip[#tip + 1] = { line, 1, 1, 1, true } end
                    end
                    return #tip > 0 and tip or nil
                end, nil, "person").moments = list
                -- (one whose note is another plate's keeps its mark here
                -- and gets no note: `elsewhere`, above)
                local px, py = OnPage(x, y)
                for _, m in ipairs(c.list) do
                    where[m] = { px, py, x = x, y = y }
                    if not Elsewhere(m) then people[#people + 1] = m end
                end
            end
        end

        -- The registered marks (Plate.RegisterMark), whatever a feature
        -- adds: a mark where each was, those on one spot (MARK.merge) one mark,
        -- its tooltip telling each.
        local function Spots(kind, cap)
            local list = {}
            for _, h in ipairs(here) do
                if h.m.kind == kind then
                    local into
                    for _, c in ipairs(list) do
                        if math.abs(c.x - h.x) <= MARK.merge and math.abs(c.y - h.y) <= MARK.merge then
                            into = c
                            break
                        end
                    end
                    if not into and #list < cap then
                        into = { x = h.x, y = h.y, list = {} }
                        list[#list + 1] = into
                    end
                    if into then into.list[#into.list + 1] = h.m end
                end
            end
            return list
        end
        local function Tell(list, words)
            return function()
                local tip = {}
                for _, m in ipairs(list) do
                    local title, lines = words(m, now)
                    tip[#tip + 1] = { title }
                    for _, line in ipairs(lines or {}) do tip[#tip + 1] = { line, 1, 1, 1, true } end
                end
                return tip
            end
        end
        -- One kind's marks, all of them, then its count, its kept marks
        -- and its card: in that order, so a kind's card is chosen before
        -- the next kind is drawn, as it always was.
        -- Every mark is drawn and counted; kept for the margin (`keep`,
        -- `choose`, `join`) only with the moments whose note is this
        -- plate's (`elsewhere`, above), and not at all with none.
        local function DrawKind(spec)
            local marks, hover, drawn = {}, spec.hover or MARK.hover, 0
            if spec.keep then plate[spec.keep] = marks end
            for _, c in ipairs(Spots(spec.kind, spec.count and CAP[spec.count] or spec.cap or math.huge)) do
                local x, y = Apart(c.x, c.y, Radius(spec.kind))
                if spec.halo then Halo(x, y, spec.halo, true) end
                local arg = spec.arg and spec.arg(c.list) or nil
                local moment, first = ns.JourneyRecap.MOMENTS[spec.kind], c.list[1]
                local rec = moment and first and (moment.field and first[moment.field] or first.rec) or nil
                spec.draw(kit, x, y, arg, rec)
                local words = spec.tips and function() return Tip(spec.tips(c.list, now)) end
                    or spec.tip and Tell(c.list, spec.tip) or nil
                local button = hoverPool:Next(x, y, words, hover, spec.kind)
                button.spot, button.moments = { kind = spec.kind, list = c.list }, c.list
                local px, py = OnPage(x, y)
                drawn = drawn + 1
                local own = Own(c.list)
                if own[1] then
                    -- (its `arg` from its own moments, where some are left out)
                    if own ~= c.list and spec.arg then arg = spec.arg(own) end
                    marks[#marks + 1] = { x = x, y = y, list = own, at = { px, py }, arg = arg }
                end
                if spec.join then
                    for _, m in ipairs(own) do
                        if spec.join(m) then
                            where[m] = { px, py, x = x, y = y }
                            people[#people + 1] = m
                        end
                    end
                end
            end
            if spec.count then counts[spec.count] = drawn end
            if spec.chosen and spec.choose then plate[spec.chosen] = spec.choose(marks, plate) end
        end
        -- A death on the road has no pool to sit beside: its cross, in its
        -- fixed place among the registered marks (ROAD_DEATHS), after the
        -- features' own below 60 and before the filler.
        local function RoadDeaths()
            for _, h in ipairs(deaths) do
                local x, y = Apart(h.x, h.y, DEATH.dot / 2)
                SHAPES.death(markInnerPool, nil, x, y, markHaloPool)
                local seg = h.m.seg
                crosses[#crosses + 1] = { x = x, y = y, segs = { seg }, count = seg.act and seg.act.deaths or 1 }
            end
        end
        -- Every kind in its order, the core's two turns among them.
        local core = { core = CoreMarks, roadDeaths = RoadDeaths }
        for _, spec in ipairs(MARK_ALL) do
            local own = core[spec.kind]
            if own then own() else DrawKind(spec) end
        end
        counts.dungeons, counts.pins, counts.pinsMoved = doors, pins, moved
        counts.meetings, counts.firsts, counts.marks = meetings, firsts, marks
        -- The death crosses (`elsewhere`, above): one marking nothing but
        -- deaths whose note is another plate's says so, for the passes not
        -- to choose a card from it (RegisterPass's `crosses`). A death's
        -- moment is its segment's (Recap.Moments), so a cross's are those of
        -- the stops or the road it marks; a cross with none of them known
        -- stays this plate's, as ever.
        if elsewhere then
            for _, cross in ipairs(crosses) do
                local own, other = 0, 0
                for _, m in ipairs(moments or {}) do
                    local seg = m.kind == "death" and m.seg
                    local on = false
                    for _, s in ipairs(seg and cross.segs or {}) do
                        on = on or s == seg or (s.kind == seg.kind and s.from == seg.from and s.mapID == seg.mapID)
                    end
                    if on then
                        if Elsewhere(m) then other = other + 1 else own = own + 1 end
                    end
                end
                cross.elsewhere = (own == 0 and other > 0) or nil
            end
        end
    end

    -- The passes after the marks (Plate.RegisterPass), in their order:
    -- what features learn from the death crosses and the plate's cards
    -- they choose from that, and what they lay over the picture.
    local function Passes(mapID, At, entry, now, opts)
        local c = { crosses = crosses, mapID = mapID, entry = entry, now = now, opts = opts, At = At,
            OnPage = OnPage, Tip = Tip,
            HoverCross = function(cross, fn) hoverPool:Next(cross.x, cross.y, fn, DEATH.dot + 4, "cross") end }
        for _, spec in ipairs(PASS_ORDER) do spec.draw(plate, c) end
    end

    shared.DrawTrail, shared.DrawFlights, shared.DrawMoments, shared.Passes = DrawTrail, DrawFlights, DrawMoments,
        Passes
end

-- Two of the core's own marks, for a feature's custom card that has no moment of
-- the core's behind it (Core/Custom.lua) and must look the same: drawn by a mark's
-- `draw` through its kit. SHAPES.death and SHAPES.session above, in the kit's
-- pools. Plate.SHAPE.death(kit, x, y).
Plate.SHAPE = {
    death = function(kit, x, y)
        kit.Dot(kit.halo, x, y, DEATH.dot, kit.P, 0.85)
        kit.Box(kit.inner, x, y + 0.5, 1.8, 8, kit.INK_STRONG, 1)
        kit.Box(kit.inner, x, y - 1.5, 5.5, 1.8, kit.INK_STRONG, 1)
    end,
    session = function(kit, x, y)
        kit.Dot(kit.ink, x, y, MARK.together, kit.INK_STRONG, 0.95)
        kit.Dot(kit.inner, x, y, MARK.hole, kit.P, 1)
    end,
}

Plate.MARK, Plate.PRIORITY, Plate.DOOR, Plate.FLIGHT = MARK, PRIORITY, DOOR, FLIGHT
Plate.CAP = CAP
