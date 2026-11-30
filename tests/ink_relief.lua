-- The lie of the land, its arithmetic alone (UI/Ink/Relief.lua): a land
-- edge sketched along its line in broken pieces, never far off it, broken
-- where it would cross water; hachures on the side asked, about as far
-- apart and as long as asked, heavy at the slope's top (the far end from a
-- foot, the near end from a crest), none where they would cross a road.
-- The lines are invented.

local T = ...
local Section, Check, Eq = T.Section, T.Check, T.Eq
local ns = T.Boot()
local Relief = ns.UI.InkRelief
local RELIEF = Relief.RELIEF

local function Corners(p) return { { p.x1, p.y1 }, { p.x2, p.y2 }, { p.x3, p.y3 }, { p.x4, p.y4 } } end
local function Mid(p) return (p.x1 + p.x2 + p.x3 + p.x4) / 4, (p.y1 + p.y2 + p.y3 + p.y4) / 4 end
local function Area2(p)
    local c = Corners(p)
    local s = 0
    for k = 1, 4 do
        local a, b = c[k], c[k % 4 + 1]
        s = s + a[1] * b[2] - b[1] * a[2]
    end
    return s
end

-- A line from 0, 0 east to 300, 0.
local line = { 0, 0, 100, 0, 200, 0, 300, 0 }

--------------------------------------------------------------------------
Section("a land edge: broken pieces along the line, never far off it")

local E = RELIEF.edge
local out = {}
local made = Relief.Edge(out, line, { seed = 3 })
Eq(made, #out, "the edge's count is not what it made")
Check(made > 20, "the edge made almost nothing")
local reach = E.restart + E.wobble[1] + E.width * E.nib.thick + 0.05
local covered = {}
for _, p in ipairs(out) do
    Check(Area2(p) > 0, "a piece of the edge is not in the screen's turn")
    for _, c in ipairs(Corners(p)) do
        Check(math.abs(c[2]) <= reach, ("the edge strays %.2f px off its line"):format(c[2]))
    end
    local x0 = math.min(p.x1, p.x2, p.x3, p.x4)
    local x1 = math.max(p.x1, p.x2, p.x3, p.x4)
    for x = math.ceil(x0), math.floor(x1) do covered[x] = true end
end
local on = 0
for x = 0, 300 do if covered[x] then on = on + 1 end end
Check(on > 260, ("the edge covers only %d of 301 px of its line"):format(on))
Check(on < 301, "the edge is one ruled line, never lifted")

Section("an edge breaks where it would cross water")

local river = { 150, -40, 150, 40, r = 4 }
local broken = {}
Relief.Edge(broken, line, { seed = 3, avoid = { river } })
for _, p in ipairs(broken) do
    local x = Mid(p)
    Check(math.abs(x - 150) > 4 + E.clear - E.step, ("the edge runs over the water at %.1f"):format(x))
end

Section("hachures on the side asked, as far apart and as long as asked")

local H = RELIEF.hachure
local up = {}
local n = Relief.Hachures(up, line, { side = 1, from = "foot", seed = 5 })
Eq(n, #up, "the hachures' count is not what they made")
-- About one every mean spacing.
local mean = (H.spacing[1] + H.spacing[2]) / 2
Check(n > 300 / mean * 0.8 and n < 300 / mean * 1.25, ("%d hachures along 300 px"):format(n))
for _, p in ipairs(up) do
    Check(Area2(p) > 0, "a hachure is not in the screen's turn")
    -- Heading east, the left (side 1) is up the screen: y below 0.
    for _, c in ipairs(Corners(p)) do Check(c[2] < 0.6, "a hachure on the wrong side of its line") end
    local far = math.min(p.y1, p.y2, p.y3, p.y4)
    Check(-far <= H.gap + H.length[2] + 0.6, ("a hachure %.1f px long"):format(-far))
end

Section("heavy at the slope's top")

-- The width across a hachure at its near end (the corners nearest the
-- line) and at its far end.
local function Ends(p)
    local c = Corners(p)
    table.sort(c, function(a, b) return math.abs(a[2]) < math.abs(b[2]) end)
    local near = math.sqrt((c[1][1] - c[2][1]) ^ 2 + (c[1][2] - c[2][2]) ^ 2)
    local far = math.sqrt((c[3][1] - c[4][1]) ^ 2 + (c[3][2] - c[4][2]) ^ 2)
    return near, far
end
for _, p in ipairs(up) do
    local near, far = Ends(p)
    Check(far > near, "a hachure from a foot is not heavy at its far end (the slope's top)")
end
local down = {}
Relief.Hachures(down, line, { side = -1, from = "crest", seed = 5 })
for _, p in ipairs(down) do
    for _, c in ipairs(Corners(p)) do Check(c[2] > -0.6, "a hachure on the wrong side of its line") end
    local near, far = Ends(p)
    Check(near > far, "a hachure from a crest is not heavy at its near end (the slope's top)")
end

Section("none across a road")

local road = { 100, -30, 100, 30 }
local kept = {}
Relief.Hachures(kept, line, { side = 1, seed = 5, avoid = { road } })
Check(#kept < #up, "no hachure was left out for the road")
for _, p in ipairs(kept) do
    for _, c in ipairs(Corners(p)) do
        Check(math.abs(c[1] - 100) > H.clear - 1.5, ("a hachure crosses the road at %.1f"):format(c[1]))
    end
end
Check(Relief.Near({ { 0, 0, 10, 0, r = 3 } }, 5, 4, 1.5), "a line's own width does not count")
Check(not Relief.Near({ { 0, 0, 10, 0 } }, 5, 4, 1.5), "a point 4 px off a line is near it at 1.5")

Section("the same every time")

local again = {}
Relief.Hachures(again, line, { side = 1, from = "foot", seed = 5 })
Eq(#again, #up, "the same hachures came out a different number")
Check(again[1].x1 == up[1].x1 and again[#again].y3 == up[#up].y3, "the same hachures came out differently")
