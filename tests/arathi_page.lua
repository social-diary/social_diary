-- An Arathi Basin told by place on Your Diary's right page
-- (.claude/ui-proposal/arathi-page.md and its mockup; Core/ArathiPage.lua's
-- plan, UI/Map/ArathiArt.lua's art, UI/Journey/Arathi.lua's drawing):
-- /sd testdata's told Arathi (Dev/TestArathi.lua) opens on its map. The
-- art's data and primitives (in the map's window, gradients carried); the
-- plan's marks round each base and its strips clear of everything and of
-- each other, on the page, with leaders to their pins; the page's parts
-- and words; the stub opening the board view and its way back; a diary
-- person's strip and marks; "Flat paper only"; how many textures the page
-- is; then the pad: everything reached, A on the map taking the pad in at
-- the Blacksmith, B back one level, a diary person's strip and cross
-- opening their page, the mouse taking over, the Gamepad UI off. Invented
-- names only.

local T = ...
local mock = T.mock
local Section, Check, Eq = T.Section, T.Check, T.Eq
local ns = T.Boot()

local AP = ns.ArathiPage
local Art = ns.UI.ArathiArt
local Matches, Story = ns.Matches, ns.ArathiStory
local W, H = AP.PAGE.w, AP.PAGE.h
local Meet = AP.Meet

local function OnPage(corners, what)
    for _, c in ipairs(corners) do
        Check(c[1] >= 0 and c[1] <= W and c[2] >= 0 and c[2] <= H,
            ("%s off the page at %.1f, %.1f"):format(what, c[1], c[2]))
    end
end

SlashCmdList.SOCIALDIARY("testdata")
local m
for _, x in ipairs(Matches.All(ns.ownGUID)) do
    if x.map == Matches.ARATHI and x.state == "complete" then m = x end
end
Check(m and Story.Has(m), "setup: the told Arathi")
local own = ns.JoinName(ns.Characters.Name(ns.ownGUID))
local story = Story.Build(m, { own = own })

--------------------------------------------------------------------------
Section("the art: its data, its primitives in the map's window")

do
    local D = ns.UI.ArathiMapData
    Check(D and #D.valley > 100 and #D.water == 4 and #D.roads > 10, "the map's data not loaded")
    -- The plan's rings are the data's.
    local keys = { "stables", "blacksmith", "lumber_mill", "gold_mine", "farm" }
    for b, key in ipairs(keys) do
        Eq(AP.POIS[b][1] .. "," .. AP.POIS[b][2], D.pois[key][1] .. "," .. D.pois[key][2], "a base's ring not the data's: " .. key)
    end
    for b, base in ipairs(Matches.BASES) do
        local x, y = Art.Place(AP.MAP, base.key)
        local px, py = AP.At(AP.POIS[b][1], AP.POIS[b][2])
        Check(x and math.abs(x - px) < 0.01 and math.abs(y - py) < 0.01, "the art's ring and the plan's apart: " .. base.key)
    end
    local prims, counts = Art.Prims(AP.MAP)
    local M = AP.MAP
    local out, gradients = 0, 0
    for _, p in ipairs(prims) do
        Check(p.draw and p.draw[1] and p.draw[2] >= 0 and p.draw[2] <= 7, "a primitive with no draw layer")
        if p.k == "q" then
            for i = 1, 4 do
                local x, y = p["x" .. i], p["y" .. i]
                if x < M.x - 0.01 or x > M.x + M.size + 0.01 or y < M.y - 0.01 or y > M.y + M.size + 0.01 then out = out + 1 end
            end
            if p.to then gradients = gradients + 1 end
        elseif p.x < M.x or p.x > M.x + M.size or p.y < M.y or p.y > M.y + M.size then
            out = out + 1
        end
    end
    Eq(out, 0, "the art past its window")
    Check(gradients > 1000, "the washes' gradients not carried")
    for _, part in ipairs({ "greens", "glazes", "water", "rim", "roads", "rings" }) do
        Check((counts[part] or 0) > 0, "nothing in the art's " .. part)
    end
    Check(#prims < 5000, ("the art's primitives: %d"):format(#prims))
    print(("        "  .. "the art: %d primitives (greens %d, glazes %d, water %d, rim %d, roads %d, rings %d)"):format(#prims,
        counts.greens, counts.glazes, counts.water, counts.rim, counts.roads, counts.rings))
    Check(select(1, Art.Prims(AP.MAP)) == prims, "the art built again")
end

--------------------------------------------------------------------------
Section("the plan: each base's marks")

local bases = AP.Bases(story, function() return 60 end)
do
    -- The five bases, then the halls (story.bases 6 and 7, Matches.HALLS:
    -- you rez there, Jan 30 Nov 2026), laid as a base is.
    Eq(#bases, 7, "five bases and two halls")
    Check(bases[6].hall and bases[6].key == "trollbane", "Trollbane Hall not the sixth place")
    Check(bases[7].hall and bases[7].key == "den", "the Defiler's Den not the seventh")
    Check(bases[6].label.x > bases[6].x, "Trollbane Hall's name not to its ring's right")
    Check(bases[7].label.x < bases[7].x, "the Den's name not to its ring's left")
    Eq(#bases[6].pennants + #bases[7].pennants, 0, "a pennant at a hall")
    local B = {}
    for b, base in ipairs(Matches.BASES) do B[base.key] = bases[b] end
    Eq(#B.lumbermill.crosses, 7, "the Lumber Mill's crosses")
    Eq(#B.blacksmith.crosses, 6, "the Blacksmith's crosses")
    Eq(#B.blacksmith.skulls, 2, "the Blacksmith's skulls")
    Eq(B.blacksmith.tally and B.blacksmith.tally.n, 19, "the Blacksmith's tally")
    Eq(B.farm.tally and B.farm.tally.n, 8, "the Farm's tally")
    Check(B.blacksmith.stain and #B.blacksmith.stain.blots == 9, "the Blacksmith's stain not a blot a fight")
    Check(B.blacksmith.stain.F > B.farm.stain.F, "the Blacksmith not the darkest stain")
    Check(#B.blacksmith.pennants >= 1, "nothing seen at the Blacksmith")
    Eq(B.farm.did, nil, "you did nothing at the Farm")
    for _, base in ipairs(bases) do
        -- The crosses under the ring, the kills under the crosses.
        for _, c in ipairs(base.crosses) do Check(c.y > base.y + 10, "a cross not under its ring") end
        for _, k in ipairs(base.skulls) do
            for _, c in ipairs(base.crosses) do Check(k.y > c.y + 4, "a skull not under the crosses") end
        end
        if base.tally then
            for _, k in ipairs(base.skulls) do Check(base.tally.x >= k.x + 3, "the tally not after the skulls") end
        end
        for _, p in ipairs(base.pennants) do Check(p.x < base.x and p.yb < base.y + 1, "a pennant not at the upper left") end
        -- All of it in the base's box, on the map.
        local bx = base.box
        local function In(x, y) return x >= bx.x and x <= bx.x + bx.w and y >= bx.y and y <= bx.y + bx.h end
        for _, c in ipairs(base.crosses) do Check(In(c.x, c.y), "a cross outside its base's box") end
        for _, k in ipairs(base.skulls) do Check(In(k.x, k.y), "a skull outside its base's box") end
        Check(bx.x >= AP.MAP.x - 20 and bx.x + bx.w <= W and bx.y + bx.h <= H, "a base's marks off the page")
    end
    -- No two bases' marks meet.
    for i = 1, #bases do
        for j = i + 1, #bases do
            Check(not Meet(bases[i].box, bases[j].box), ("two bases' marks meet: %d, %d"):format(i, j))
        end
    end
    -- A claim and the take that followed, one pennant.
    local merged = AP.Pennants({ { t = 10, kind = "claim", side = 0 }, { t = 70, kind = "taken", side = 0 },
        { t = 300, kind = "assault", side = 1 }, { t = 500, kind = "taken", side = 1 } })
    Eq(#merged, 3, "a claim and its take not one pennant")
    Eq(#merged[1].lines, 2, "the merged pennant's moments")
end

--------------------------------------------------------------------------
Section("the plan: the strips, clear of everything, near their pins")

-- Every strip on the page, clear of the head, every place's marks, the
-- halls, the road stretches' marks and each other; a pinned one with its
-- leader ending just short of its pin; a free one (no pin: a blow at no
-- base, Jan 30 Nov 2026) with neither leader nor pin.
local function Placed(list, halls, stretches, on)
    on = on or bases
    for k, q in ipairs(list) do
        local b = q.box
        Check(b.x >= 0 and b.x + b.w <= W and b.y >= AP.HEAD.top and b.y + b.h <= H, "a strip off the page or over the head")
        for _, base in pairs(on) do Check(not Meet(b, base.box), "a strip over a place's marks") end
        for _, h in ipairs(halls) do Check(not Meet(b, h), "a strip over a hall") end
        for _, st in ipairs(stretches or {}) do Check(not Meet(b, st.box), "a strip over a road's marks") end
        for j = 1, k - 1 do Check(not Meet(b, list[j].box), "two strips meet") end
        if q.free then
            Check(q.to == nil and q.leader == nil, "a free strip with a pin or a leader")
        else
            Check(q.leader and #q.leader >= 4, "a strip with no leader")
            local d = math.sqrt((q.ex - q.to.x) ^ 2 + (q.ey - q.to.y) ^ 2)
            Check(math.abs(d - q.to.stop) < 0.5, "a leader not ending just short of its pin")
        end
    end
end

do
    local halls = AP.Halls()
    local stretches = AP.Stretches(story, bases, ns.UI.ArathiMapData.roads, halls)
    local list = {}
    for _, s in ipairs(story.strips) do list[#list + 1] = { s = s, w = AP.STRIP.w[s.kind], h = 70 } end
    local placed = AP.Strips(list, bases, halls, stretches)
    Eq(#placed, 4, "the four strips not all placed")
    Placed(placed, halls, stretches)
    -- Each pinned to its own: the friend's crosses, the revenge's skull,
    -- where you fell its crosses.
    for _, q in ipairs(placed) do
        local base = bases[q.s.b]
        Check(not q.free, "a strip of the test data's left with no pin")
        if q.s.kind == "revenge" then
            local hit
            for _, k in ipairs(base.skulls) do if k.x == q.to.x and k.y == q.to.y then hit = k end end
            Check(hit and hit.blow.who == "Nils Broadleaf", "the revenge not pinned to Nils's skull")
        elseif q.s.kind == "friend" or q.s.kind == "fell" then
            Check(q.to.y > base.y + 10, "the " .. q.s.kind .. " strip not pinned to its crosses")
        else
            Eq(q.to.x .. "," .. q.to.y, base.x .. "," .. base.y, "a strip not pinned to its ring")
        end
    end
    -- Tall strips, many of them: still nothing meets.
    for seed = 1, 12 do
        local many = {}
        for i = 1, 4 do
            local s = story.strips[(seed + i) % #story.strips + 1]
            many[i] = { s = s, w = AP.STRIP.w[s.kind], h = 40 + (seed * 13 + i * 17) % 70 }
        end
        Placed(AP.Strips(many, bases, halls, stretches), halls, stretches)
    end
end

--------------------------------------------------------------------------
Section("the words: the strips as the copy has them")

do
    local Text = ns.UI.JourneyText
    local by = {}
    for _, s in ipairs(story.strips) do by[s.kind] = Text.ArathiStrip(s, story) end
    -- (where you fell is a candidate the four leave out, under the
    -- hardest place: its words from the candidates)
    local hardest = story.strips[4]
    Eq(hardest.kind, "hardest", "setup: the hardest place the fourth strip")
    local fell
    for _, s in ipairs(story.candidates) do if s.kind == "fell" then fell = s end end
    Check(fell, "setup: where you fell a candidate")
    by.fell = Text.ArathiStrip(fell, story)
    Eq(by.friend.head, "Tester killed you twice", "the friend's head")
    Eq(by.nemesis.head, "Pell killed you four times", "the nemesis's head")
    Eq(by.nemesis.print, "10:21 to 17:44", "the nemesis's clocks")
    Eq(by.nemesis.graphite, "there for nine of your deaths", "the nemesis's graphite")
    Eq(by.revenge.head, "You killed Nils", "the revenge's head")
    Eq(by.revenge.print, "8:45", "the revenge's clock")
    Eq(by.revenge.graphite, "26\194\160s after they killed you", "the revenge's graphite")
    Eq(by.hardest.head, "You fought hardest at the Blacksmith", "the hardest place's head")
    Eq(by.hardest.print, "19 Alliance dead", "the hardest place's print")
    Eq(by.hardest.graphite, "and you were there when we won", "the hardest place's graphite")
    Eq(by.fell.head, "You died seven times at the Lumber Mill", "where you fell, its head")
    Eq(by.fell.print, "5:57 to 15:42", "where you fell, its clocks")
    Eq(by.fell.graphite, "out of nineteen in all", "where you fell, of all your deaths")
    local title, lines = Text.ArathiRingTip(story, 2, hardest)
    Eq(title, "Blacksmith", "the ring's title")
    Eq(lines[1], "19 Alliance dead here, 2 by your blow", "the ring's dead")
    Eq(lines[2], "Died here 6 times", "the ring's deaths")
    Eq(Text.ArathiTallyTip(story, 8), "8 Alliance dead here", "the tally's title")
    -- An Alliance player's page says the Horde's dead.
    Eq(Text.ArathiTallyTip({ faction = 1 }, 3), "3 Horde dead here", "the Horde's dead")
    Eq(Text.ArathiAt(0), "on the road", "a road's place")
end

--------------------------------------------------------------------------
Section("the page: a told Arathi opens on its map")

ns.UI.ShowJournal()
ns.UI.SetJournalView("people")
ns.UI.SetJournalView("journey")
local page = ns.UI.JourneyPage()
local YD = ns.UI.YourDiary
local Text = ns.UI.JourneyText

local function Parts(kind)
    local out = {}
    for _, part in ipairs(YD.MatchParts()) do
        if not kind or part.pad.kind == kind then out[#out + 1] = part end
    end
    return out
end
local function Used(kind)
    local list = page.bg.used[kind]
    return list and list.n or 0
end

-- Every texture and font string the board holds now, shown: the frames
-- made from here on keep their regions (the mock keeps only frames).
local made = {}
do
    local Create = _G.CreateFrame
    _G.CreateFrame = function(...)
        local f = Create(...)
        for _, how in ipairs({ "CreateTexture", "CreateFontString" }) do
            local make = f[how]
            f[how] = function(self, ...)
                local r = make(self, ...)
                made[#made + 1] = r
                return r
            end
        end
        return f
    end
end
local function Shown()
    local n, words = 0, 0
    local board = page.bg.board
    for _, r in ipairs(made) do
        local up, on = r, true
        while up and up ~= board do
            if not up:IsShown() then on = false end
            up = up.parent
        end
        if on and up == board then
            if r.frameType == "Texture" then n = n + 1 else words = words + 1 end
        end
    end
    return n, words
end

YD.storyTrace = true
YD.OpenMatch(m.id)
local bg = page.bg
Eq(page.mode .. ":" .. tostring(page.matchId), "match:" .. m.id, "setup: the match open")
Check(bg.story ~= nil and bg.story.bases ~= nil, "a told Arathi not on its map")
Eq(Used("strip:clip"), 0, "the board clipped in on the map")
-- The head is one small line (Jan, 16 Nov); the big title, seal and
-- subtitle are put away.
Eq(Parts("title")[1].pad.words:GetText(), "Arathi Basin, won in 27 minutes", "the head's line")
Check(not bg.title[1]:IsShown() and not bg.title[2]:IsShown(), "the big title on the map's page")
Check(not bg.seal:IsShown(), "the seal on the map's page")
Eq(bg.sub:GetText(), "", "the subtitle on the map's page")
Check(Parts("title")[1].box.y + Parts("title")[1].box.h <= AP.MAP.y, "the head's line over the map")
Eq(Text.ArathiHead({ T = 600, won = false }, "Arathi Basin"), "Arathi Basin, lost in 10 minutes", "a lost match's head")
Eq(Text.ArathiHead({ T = 40 }, "Arathi Basin"), "Arathi Basin, over in a minute", "no winner read")
Eq(YD.MatchParts()[1].pad.kind, "title", "the title not first (the pad lands on it)")
Eq(#Parts("stub"), 1, "no corner stub")
Eq(#Parts("note"), 0, "the foot is gone (Jan): no foot line")
Check(bg.artTextures > 4000, "the art not laid")
-- A wash's quad laid as a gradient (its `to` along the lower edge).
do
    local prims = Art.Prims(AP.MAP)
    local graded, flat = 0, 0
    for i, p in ipairs(prims) do
        local calls = bg.kept.arathi[i].recorded.calls
        if p.k == "q" and p.to then
            if calls.SetGradient then graded = graded + 1 end
        elseif p.k == "q" and calls.SetGradient then
            flat = flat + 1
        end
    end
    Check(graded > 1000, "the washes' quads not laid as gradients")
    Eq(flat, 0, "a pen quad laid as a gradient")
end
local stub = bg.used["strip:stub"][1]
local said = {}
for _, fs in ipairs(stub.bg.texts) do if fs:IsShown() then said[#said + 1] = fs:GetText() end end
Eq(said[1], "VICTORY", "the stub's word")
Eq(said[#said], Text.StorySeeBoard(), "the stub's link")
OnPage(stub:Focus().corners, "the stub")
-- The places' names.
local names = {}
for i = 1, Used("arathiLabel") do names[bg.used.arathiLabel[i]:GetText()] = true end
for _, n in ipairs({ "Stables", "Blacksmith", "Lumber Mill", "Gold Mine", "Farm", "Trollbane Hall", "Defiler’s Den" }) do
    Check(names[n], "the map does not name " .. n)
end
-- The map: one stop, its marks.
local lines = YD.StoryLines()
Eq(#lines, 1, "the map not one stop")
local map = lines[1]
Eq(map.kind, "map", "the stop not the map")
Eq(map.first, "mark:ring:2", "A does not land on the Blacksmith")
local kinds = {}
for _, hit in ipairs(map.marks) do
    local k = hit.pad.key:match("^mark:(%a+)")
    kinds[k] = (kinds[k] or 0) + 1
end
-- (a hall's ring only where something of yours happened there: nothing in
-- the test data; the road stretches laid have their crosses, skulls and
-- tallies as marks too, and a stop of their own)
local laid = bg.arathiStretches or {}
local roadCrosses, roadSkulls, roadTallies = 0, 0, 0
for _, q in ipairs(laid) do
    roadCrosses, roadSkulls = roadCrosses + #q.crosses, roadSkulls + #q.skulls
    if q.tally then roadTallies = roadTallies + 1 end
end
Check(#laid >= 1, "no road stretch laid on the map")
Eq(kinds.ring, 5, "a ring a base")
Eq(kinds.death, 16 + roadCrosses, "a cross a death at a base or on a road")
Eq(kinds.blow, 3 + roadSkulls, "a skull a blow at a base or on a road")
Eq(kinds.tally, 3 + roadTallies, "a tally where the enemy died")
Eq(kinds.road or 0, #laid, "a stop a road stretch")
for k, q in ipairs(laid) do
    Check(q.a > 0 and q.b > 0, "a stretch with an unknown end laid")
    OnPage({ { q.box.x, q.box.y }, { q.box.x + q.box.w, q.box.y + q.box.h } }, "a road's marks")
    for _, base in pairs(bg.arathiBases) do Check(not Meet(q.box, base.box), "a road's marks over a place's") end
    for j = 1, k - 1 do Check(not Meet(q.box, laid[j].box), "two roads' marks meet") end
end
Check((kinds.stain or 0) >= 3 and (kinds.seen or 0) >= 1, "no stains or pennants")
Eq(kinds.did, nil, "a mark of what you never did")
Check(Used("storyStain") + Used("storyStainDisc") > 30, "the stains not drawn")
-- The strips: on the page, clear of each other and of the marks.
Eq(#map.strips, 4, "the four strips")
for k, st in ipairs(map.strips) do
    OnPage(st.strip:Focus().corners, "a strip")
    for j = 1, k - 1 do Check(not Meet(st.box, map.strips[j].box), "two strips meet") end
    for _, base in pairs(bg.arathiBases) do Check(not Meet(st.box, base.box), "a strip over a base's marks") end
    for _, q in ipairs(laid) do Check(not Meet(st.box, q.box), "a strip over a road's marks") end
end
local textures, words = Shown()
print(("        the page: %d textures shown (the art %d), %d font strings"):format(textures, bg.artTextures, words))
Check(textures < 6000, "the page's textures past 6000")
-- The page as drawn, for .claude/arathi-map/tools/page_render.py
-- (ARATHI_DUMP=/tmp/arathi.txt luajit tests/run.lua arathi_page).
if os.getenv("ARATHI_DUMP") then
    local f = assert(io.open(os.getenv("ARATHI_DUMP"), "w"))
    local function C(c, a) return ("%g %g %g %g"):format(c[1], c[2], c[3], a or 1) end
    for _, it in ipairs(bg.trace) do
        if it.k == "q" then
            local q = it.q
            local to = q.to and (" " .. C(q.to, q.to[4])) or ""
            f:write(("q %g %g %g %g %g %g %g %g %g %g %g %g%s\n"):format(q.x1, q.y1, q.x2, q.y2, q.x3, q.y3, q.x4, q.y4,
                q.r, q.g, q.b, q.a, to))
        elseif it.k == "d" then
            f:write(("e %g %g %g %g %s\n"):format(it.x, it.y, it.d / 2, it.d / 2, C(it.c, it.a)))
        elseif it.k == "e" then
            f:write(("e %g %g %g %g %s\n"):format(it.x, it.y, it.rx, it.ry, C(it.c, it.a)))
        elseif it.k == "b" then
            f:write(("b %g %g %g %g %s\n"):format(it.x, it.y, it.w, it.h, C(it.c, it.a)))
        elseif it.k == "l" then
            f:write(("l %g %g %g %g %g %s\n"):format(it.x1, it.y1, it.x2, it.y2, it.w, C(it.c, it.a)))
        elseif it.k == "strip" then
            local b = it.b
            f:write(("s %g %g %g %g %g %s\n"):format(b.x, b.y, b.w, b.h, b.turn or 0, C(it.paper, 1)))
        elseif it.k == "t" then
            f:write(("t %g %g %g %s %d %d %s\n"):format(it.x, it.y, it.size, C(it.c, 1), it.hand and 1 or 0,
                it.turn and 1 or 0, it.text))
        end
    end
    f:close()
end
if os.getenv("ARATHI_KINDS") then
    for kind, list in pairs(bg.used) do if list.n > 0 then print("          " .. kind, list.n) end end
end

-- Tooltips: the ring, a cross, a skull, the tally (the copy file's lines).
local function Tip(key)
    for _, hit in ipairs(map.marks) do
        if hit.pad.key == key then
            hit.scripts.OnEnter(hit)
            local lines = {}
            for _, l in ipairs(GameTooltip.lines or {}) do lines[#lines + 1] = l[1] end
            local title = GameTooltip.text
            hit.scripts.OnLeave(hit)
            return title, lines, hit
        end
    end
end
do
    local title, lines = Tip("mark:ring:2")
    Eq(title, "Blacksmith", "the ring's tooltip")
    Eq(lines[1], "19 Alliance dead here, 2 by your blow", "the ring's dead")
    Eq(lines[3], "There when we won", "the ring's end")
    title, lines = Tip("mark:blow:525")
    Eq(title, "Nils Broadleaf", "the skull's title")
    Eq(lines[1], "You killed them at 8:45 at the Blacksmith", "the skull's moment")
    Eq(lines[2], "They had killed you at 7:41 and 8:19", "the skull's who had killed you")
    title, lines = Tip("mark:death:621")
    Eq(title, "Pell Ravensey", "a cross's killer")
    Eq(lines[1], "10:21 at the Blacksmith", "a cross's moment")
    Eq(lines[2], "2 against you", "a cross's attackers")
    title, lines = Tip("mark:tally:5")
    Eq(title, "8 Alliance dead here", "the Farm's tally")
    Eq(lines[1], "the game names no one", "the tally's second line")
    -- A diary person's cross: their line and their page.
    local _, tester = nil, nil
    title, lines, tester = Tip("mark:death:707")
    Eq(title, "Tester Testerson", "setup: Tester's cross")
    Eq(lines[#lines - 1], Text.MATCH.fromDiary, "a diary person's cross without the diary's line")
    Eq(lines[#lines], Text.MATCH.open, "a diary person's cross without the click's hint")
    Check(tester.pad.kept, "a diary person's cross not theirs")
    local went
    local was = YD.ToPerson
    YD.ToPerson = function(guid) went = guid end
    tester:Click("LeftButton")
    YD.ToPerson = was
    Eq(went, ns.TestData.GUID, "a diary person's cross does not open their page")
    for _, hit in ipairs(map.marks) do
        if not hit.pad.kept then Check(hit.scripts.OnClick == nil, "a mark of no one in the diary opens something") end
    end
end

--------------------------------------------------------------------------
Section("a diary person's strip: underlined in rubric, their marks ringed, their page")

do
    local tester, stranger
    for _, part in ipairs(Parts("strip")) do
        if part.frame.guid == ns.TestData.GUID then tester = part else stranger = stranger or part end
    end
    Check(tester and tester.pad.kept, "Tester's strip not kept as theirs")
    local R = ns.Style.RUBRIC
    local red = 0
    for _, seg in ipairs(tester.pad.strip.bg.lines) do
        local c = seg.recorded.calls.SetColorTexture
        if seg:IsShown() and c and math.abs(c[1] - R[1]) < 0.01 and math.abs(c[2] - R[2]) < 0.01 then red = red + 1 end
    end
    Check(red > 0, "Tester's name not underlined in rubric")
    local rings = tester.frame.rings
    Check(#rings > 0, "Tester's marks have no rings")
    for _, t in ipairs(rings) do Check(not t:IsShown(), "a person's ring shown before their strip is looked at") end
    tester.frame.scripts.OnEnter(tester.frame)
    Check(GameTooltip.shown, "a strip's tooltip")
    Eq(GameTooltip.text, "Tester Testerson", "the strip's tooltip title")
    for _, t in ipairs(rings) do Check(t:IsShown(), "a person's ring not shown with their strip") end
    tester.frame.scripts.OnLeave(tester.frame)
    for _, t in ipairs(rings) do Check(not t:IsShown(), "a person's ring left shown") end
    local went
    local was = YD.ToPerson
    YD.ToPerson = function(guid) went = guid end
    tester.frame:Click("LeftButton")
    YD.ToPerson = was
    Eq(went, ns.TestData.GUID, "Tester's strip does not open their page")
    Check(stranger and stranger.frame.scripts.OnClick == nil, "a stranger's strip opens something")
end

--------------------------------------------------------------------------
Section("the stub opens the board view; its way back returns to the map")

do
    YD.storyTrace = nil
    Parts("stub")[1].frame:Click("LeftButton")
    Eq(page.matchBoard, m.id, "the stub does not open the board view")
    Check(page.bg.story == nil and Used("strip:clip") == 1, "the board view not the board clipped in")
    for _, t in ipairs(page.bg.kept.arathi) do
        if t:IsShown() then Check(false, "the map's art left on the board view") break end
    end
    Eq(#YD.StoryLines(), 0, "the map's stop on the board view")
    local back = Parts("story")[1]
    Check(back, "the board view has no way back to the map")
    back.frame:Click("LeftButton")
    Eq(page.matchBoard, nil, "the way back does not leave the board view")
    Check(page.bg.story ~= nil and page.bg.story.bases ~= nil, "the way back does not return to the map")
    local shown = 0
    for _, t in ipairs(page.bg.kept.arathi) do if t:IsShown() then shown = shown + 1 end end
    Eq(shown, #page.bg.kept.arathi, "the map's art not shown again")
    Eq(page.bg.artTextures, #page.bg.kept.arathi, "the art laid again")
end

--------------------------------------------------------------------------
Section("Flat paper only: the map's paper lies flat")

ns.db.settings.flatSheets = true
YD.OpenMatch(m.id)
Eq(page.bg.used["strip:stub"][1].turn or 0, 0, "the stub turned with Flat paper only")
for _, st in ipairs(YD.StoryLines()[1].strips) do Eq(st.strip.turn or 0, 0, "a strip turned with Flat paper only") end
ns.db.settings.flatSheets = nil

--------------------------------------------------------------------------
Section("with the pad: everything reached, A and B one level each")

local Pad = ns.UI.Pad
local Look = Pad.Look
local book = ns.UI.JournalFrame()
YD.OpenMatch(m.id)
mock.pad.ui, mock.pad.enabled, mock.pad.devices = true, true, { 1 }
mock.fire("GAME_PAD_ACTIVE_CHANGED", true)
local catcher = Pad.Catcher(book)
local function Press(key)
    local went = mock.PadPress(catcher, key, true)
    mock.PadPress(catcher, key, false)
    return went
end
local function Scope() return Pad.Top() end
local function At() return Scope().focus:Current() end
local function Items(group) return Scope().focus.groups[group].items end
local function Legend()
    local out = {}
    for _, e in ipairs(Scope().legend(Scope())) do out[type(e[1]) == "table" and e[1][1] or e[1]] = e[2] end
    return out
end
Pad.Refresh()
Eq(Scope().key, "yourdiary", "setup: the top scope")
Check(Scope().focus:EnterGroup("match"), "setup: onto the page")

-- Everything reached by the D-pad, each once; no mark in the page's walk.
local keys = {}
for _, item in ipairs(Items("match")) do
    Check(not keys[item.key], "a key twice: " .. item.key)
    Check(item.kind ~= "mark", "a mark walked with the page")
    keys[item.key] = true
end
local seen, queue = { title = true }, { "title" }
while #queue > 0 do
    local from = table.remove(queue, 1)
    for _, dir in ipairs({ "PADDUP", "PADDDOWN", "PADDLEFT", "PADDRIGHT" }) do
        Scope().focus:Focus(from, "match")
        Press(dir)
        Eq(At().group, "match", "the D-pad left the page from " .. from)
        if not seen[At().key] then
            seen[At().key] = true
            queue[#queue + 1] = At().key
        end
    end
end
for key in pairs(keys) do Check(seen[key], "the D-pad never reaches " .. key) end
Check(keys.stub and keys.map, "the page's parts not all there")
local strips = 0
for key in pairs(keys) do if key:find("^arathi:") then strips = strips + 1 end end
Eq(strips, 4, "the strips not all reached")

-- The stub: A opens the board view; B comes back onto it.
local parts = Look.parts[book]
Check(Scope().focus:Focus("stub", "match"), "setup: onto the stub")
Check(parts.outline and parts.outline.line:IsShown(), "the stub not outlined")
Eq(Legend().PAD1, Text.StorySeeBoard(), "A's prompt on the stub")
Press("PAD1")
Eq(page.matchBoard, m.id, "A on the stub did not open the board view")
Eq(Legend().PAD2, "Back to the match", "B's prompt on the board view")
Press("PAD2")
Eq(page.matchBoard, nil, "B on the board view did not go back to the map")
Eq(At().group .. ":" .. At().key, "match:stub", "B not back on the stub")

-- The map: outlined; A goes in at the Blacksmith; the D-pad walks every
-- mark; B goes back to the map.
Check(Scope().focus:Focus("map", "match"), "setup: onto the map")
Check(parts.outline.line:IsShown(), "the map not outlined")
Eq(Legend().PAD1, "Look at the marks", "A's prompt on the map")
Eq(Legend().PAD2, "Back to the contents", "B's prompt on the map")
Press("PAD1")
Eq(At().group .. ":" .. At().key, "storymarks:mark:ring:2", "A on the map not on the Blacksmith's ring")
Check(GameTooltip.shown and GameTooltip.text == "Blacksmith", "the ring's tooltip not shown")
Check(parts.pen and parts.pen:IsShown(), "the mark has no pen ring")
Eq(Legend().PAD2, "Back to the map", "B's prompt among the marks")
Eq(Legend().PAD1, nil, "A offered on a mark of no one in the diary")
local marks = {}
for _, item in ipairs(Items("storymarks")) do marks[item.key] = true end
Eq(#Items("storymarks"), #YD.StoryLines()[1].marks, "the map's marks not all walked")
local walked, queue2 = { [At().key] = true }, { At().key }
while #queue2 > 0 do
    local from = table.remove(queue2, 1)
    for _, dir in ipairs({ "PADDUP", "PADDDOWN", "PADDLEFT", "PADDRIGHT" }) do
        Scope().focus:Focus(from, "storymarks")
        Press(dir)
        Eq(At().group, "storymarks", "the D-pad left the marks from " .. from)
        if not walked[At().key] then
            walked[At().key] = true
            queue2[#queue2 + 1] = At().key
        end
    end
end
for key in pairs(marks) do Check(walked[key], "the D-pad never reaches the mark " .. key) end
-- A on a mark of no one in the diary does nothing; on Tester's cross, their page.
Scope().focus:Focus("mark:ring:2", "storymarks")
local mode, id = page.mode, page.matchId
Press("PAD1")
Eq(page.mode .. ":" .. tostring(page.matchId), mode .. ":" .. tostring(id), "A on a mark did something")
Check(Scope().focus:Focus("mark:death:707", "storymarks"), "setup: onto Tester's cross")
Eq(Legend().PAD1, "Go to their page", "A's prompt on a diary person's mark")
local went
local was = YD.ToPerson
YD.ToPerson = function(guid) went = guid end
Press("PAD1")
YD.ToPerson = was
Eq(went, ns.TestData.GUID, "A on Tester's cross did not open their page")
Press("PAD2")
Eq(At().group .. ":" .. At().key, "match:map", "B not back on the map")

-- A diary person's strip: their marks ringed while the pad is on it; A
-- opens their page; a stranger's: tooltip only.
local tester, stranger
for _, item in ipairs(Items("match")) do
    if item.kind == "strip" and item.kept then tester = item end
    if item.kind == "strip" and not item.kept then stranger = stranger or item end
end
Check(tester and stranger, "setup: Tester's strip and a stranger's")
Check(Scope().focus:Focus(tester.key, "match"), "setup: onto Tester's strip")
Check(parts.outline.line:IsShown(), "a strip not outlined")
for _, t in ipairs(tester.frame.rings) do Check(t:IsShown(), "Tester's marks not ringed with the pad on their strip") end
Eq(Legend().PAD1, "Go to their page", "A's prompt on a diary person's strip")
went = nil
YD.ToPerson = function(guid) went = guid end
Press("PAD1")
YD.ToPerson = was
Eq(went, ns.TestData.GUID, "A on Tester's strip did not open their page")
Check(Scope().focus:Focus(stranger.key, "match"), "setup: onto a stranger's strip")
for _, t in ipairs(tester.frame.rings) do Check(not t:IsShown(), "Tester's rings left with the pad gone") end
Eq(Legend().PAD1, nil, "A offered on a stranger's strip")
Press("PAD1")
Eq(page.mode .. ":" .. tostring(page.matchId), "match:" .. m.id, "A on a stranger's strip did something")

-- B on the page: back to the left page.
Press("PAD2")
Eq(At().group, "left", "B on the page did not go back to the left page")

--------------------------------------------------------------------------
Section("in combat the pad is the game's; the mouse takes over; the Gamepad UI off")

Pad.Refresh()
Check(Scope().focus:EnterGroup("match"), "setup: back on the page")
Check(Scope().focus:Focus("map", "match"), "setup: onto the map")
mock.inCombat = true
mock.fire("PLAYER_REGEN_DISABLED")
Check(not catcher:IsGamePadButtonEnabled(), "the book takes the pad in combat")
mock.inCombat = false
mock.fire("PLAYER_REGEN_ENABLED")
Check(Scope().focus:Focus("stub", "match"), "setup: onto the stub")
parts = Look.parts[book]
mock.fire("GLOBAL_MOUSE_DOWN", "LeftButton")
Check(not Pad.Input.Active(), "setup: the mouse took over")
Check(not parts.outline.line:IsShown() and not parts.outline.shadow:IsShown(), "the outline left with the mouse")
Check(not catcher:IsGamePadButtonEnabled(), "the book still takes the pad")
mock.pad.ui = false
mock.fire("GAME_PAD_ACTIVE_CHANGED", false)
Pad.Refresh()
Check(not catcher:IsGamePadButtonEnabled(), "the book takes the pad with the Gamepad UI off")

--------------------------------------------------------------------------
Section("the plan, made up: what you did, the halls, the roads, free strips")

do
    -- A story as ArathiStory builds one, by hand (the plan reads nothing
    -- else). No `stretches`: an older story, or none ridden.
    local function Place(o)
        o = o or {}
        return { fights = o.fights or {}, deaths = o.deaths or {}, blows = o.blows or {}, dead = o.dead or 0,
            seen = o.seen or {}, did = o.did or {} }
    end
    local made = { faction = 0, t0 = 0, T = 900, bases = {} }
    for b, base in ipairs(Matches.BASES) do made.bases[b] = Place() made.bases[b].key = base.key end
    for i, h in ipairs(Matches.HALLS) do
        local p = Place()
        p.key, p.hall = h.key, true
        made.bases[#Matches.BASES + i] = p
    end
    -- At the Stables four things you did: a claim that took, an assault
    -- they beat off, a defence, a claim still open at the end; at the
    -- Farm one claim still open.
    made.bases[1].did = { { t = 10, verb = "c", b = 1, outcome = "took", at = 70, held = 330 },
        { t = 420, verb = "a", b = 1, outcome = "lost", at = 460 }, { t = 600, verb = "d", b = 1 },
        { t = 700, verb = "c", b = 1 } }
    made.bases[5].did = { { t = 50, verb = "c", b = 5 } }
    -- Two deaths and a fight at the Den, one at Trollbane Hall.
    made.bases[7].deaths = { { t = 100, killer = "Odo Fenn", against = {}, n = 1, b = 7 },
        { t = 300, killer = "Bram Redfen", against = {}, n = 1, b = 7 } }
    made.bases[7].fights = { { t = 95, dur = 9 } }
    made.bases[6].deaths = { { t = 200, killer = "Corwen Hale", against = {}, n = 1, b = 6 } }

    local laidOut = AP.Bases(made)
    -- One pennant a thing you did, its outcome in it; three at most, the
    -- last holding the rest.
    local did = laidOut[1].did
    Eq(did and #did, 3, "the Stables' four things in three pennants")
    Eq(did[1].outcome, "took", "the first pennant: took")
    Eq(did[2].outcome, "lost", "the second: lost")
    Eq(did[3].verb, "d", "the third: the defence")
    Eq(#did[3].list, 2, "the last pennant holds the rest")
    Eq(#did[1].list + #did[2].list, 2, "one thing a pennant before the last")
    Check(did[2].x > did[1].x and did[3].x > did[2].x, "the pennants not planted left to right")
    Eq(laidOut[5].did and #laidOut[5].did, 1, "the Farm's one claim")
    Eq(laidOut[5].did[1].outcome, nil, "an open claim's pennant: no outcome")
    Eq(laidOut[2].did, nil, "a pennant where you did nothing")
    -- The halls: your deaths and fights laid as a base's.
    Eq(#laidOut[7].crosses, 2, "the Den's crosses")
    Check(laidOut[7].stain and #laidOut[7].stain.blots == 1, "the Den's fight")
    Eq(#laidOut[6].crosses, 1, "Trollbane Hall's cross")
    for _, c in ipairs(laidOut[7].crosses) do Check(c.y > laidOut[7].y + 10, "a cross not under the Den's ring") end

    -- No stretches: nothing laid, nothing pinned, nothing errors.
    local halls = AP.Halls()
    Eq(#AP.Stretches(made, laidOut, ns.UI.ArathiMapData.roads, halls), 0, "stretches laid from none")
    local roadStrip = { kind = "road", b = 0, road = "road:2:5", from = 5, to = 2, rides = 3, fights = 2, deaths = {},
        t = 500 }
    Eq(AP.Pin(roadStrip, laidOut, nil), nil, "a road strip pinned with no stretches")
    local free = AP.Strips({ { s = roadStrip, w = AP.STRIP.w.road, h = 60 } }, laidOut, halls, nil)
    Eq(#free, 1, "a strip of no stretch not placed")
    Check(free[1].free, "a strip of no stretch not free")
    Placed(free, halls, nil, laidOut)
    local Text = ns.UI.JourneyText
    Eq(Text.ArathiPlace(made, 0, "road:2:5", 30), "on the road", "a road with no stretches, in words")
    Check(Text.ArathiStrip(roadStrip, made).head, "the road strip's words with no stretches")

    -- The roads: a way along the drawn roads for every pair of places,
    -- from one's ring to the other's, the same way back.
    local roads = ns.UI.ArathiMapData.roads
    for a = 1, 7 do
        for b = a + 1, 7 do
            local path = AP.Road(roads, a, b)
            Check(path and #path >= 3, ("no road from %d to %d"):format(a, b))
            local _, _, ax, ay = AP.PlaceAt(a)
            local _, _, bx, by = AP.PlaceAt(b)
            Check(path[1][1] == ax and path[1][2] == ay, ("the road from %d not from its ring"):format(a))
            Check(path[#path][1] == bx and path[#path][2] == by, ("the road to %d not to its ring"):format(b))
            local back = AP.Road(roads, b, a)
            Check(back[1][1] == bx and back[#back][1] == ax, ("the road from %d to %d not the same way back"):format(b, a))
        end
    end
    Eq(AP.Road(roads, 2, 2), nil, "a road from a place to itself")

    -- Road stretches, laid: Farm to Blacksmith (a death, a blow, a fight),
    -- Den to Farm, round the Blacksmith; one with an unknown end and one
    -- with nothing on it are not laid.
    local function Stretch(key, a, b, o)
        local st = Place(o)
        st.key, st.a, st.b, st.from, st.to, st.road = key, a, b, b, a, true
        st.rides = { { t = 10, from = b, to = a } }
        return st
    end
    local death = { t = 12, killer = "Odo Fenn", against = {}, n = 1, b = 0, road = "road:2:5" }
    local blow = { t = 15, who = "Bram Redfen", b = 0, road = "road:2:5" }
    made.stretches = {
        Stretch("road:2:5", 2, 5, { fights = { { t = 10, dur = 8 } }, deaths = { death }, blows = { blow }, dead = 2 }),
        Stretch("road:5:7", 5, 7, { fights = { { t = 40, dur = 5 } }, dead = 1 }),
        Stretch("road:2:2", 2, 2, { fights = { { t = 60, dur = 6 } } }),
        Stretch("road:0:2", 0, 2, { fights = { { t = 80, dur = 6 } } }),
        Stretch("road:1:3", 1, 3),
    }
    local laid = AP.Stretches(made, laidOut, roads, halls)
    local by = {}
    for _, q in ipairs(laid) do by[q.key] = q end
    Check(by["road:2:5"] and by["road:5:7"], "a road between two places not laid")
    Check(by["road:2:2"] and by["road:2:2"].round, "round the Blacksmith not laid as round it")
    Check(not by["road:0:2"], "a road with an unknown end laid")
    Check(not by["road:1:3"], "a road with nothing on it laid")
    for k, q in ipairs(laid) do
        for _, base in pairs(laidOut) do Check(not Meet(q.box, base.box), "a road's marks over a place's: " .. q.key) end
        for _, h in ipairs(halls) do Check(not Meet(q.box, h), "a road's marks over a hall: " .. q.key) end
        for j = 1, k - 1 do Check(not Meet(q.box, laid[j].box), "two roads' marks meet") end
    end
    local q = by["road:2:5"]
    Eq(#q.crosses .. "/" .. #q.skulls, "1/1", "the road's cross and skull")
    Check(q.tally and q.tally.n == 2, "the road's tally")

    -- Strips pinned to their stretch: the road strip to its marks' middle,
    -- the revenge to its skull, a friend's to their cross there.
    local x, y = AP.Pin(roadStrip, laidOut, laid)
    Check(x == q.x and y == q.y, "the road strip not pinned to its stretch")
    local revenge = { kind = "revenge", b = 0, road = "road:2:5", t = 15, name = "Bram Redfen" }
    x, y = AP.Pin(revenge, laidOut, laid)
    Check(x == q.skulls[1].x and y == q.skulls[1].y, "the revenge not pinned to its skull on the road")
    local friend = { kind = "friend", b = 0, deaths = { death }, name = "Odo Fenn", count = 1, t = 12 }
    x, y = AP.Pin(friend, laidOut, laid)
    Check(x == q.crosses[1].x and y == q.crosses[1].y, "a friend's strip not pinned to their cross on the road")
    -- A blow at no base and on no stretch: free.
    local loose = { kind = "revenge", b = 0, t = 99, name = "Hesk Morrow" }
    Eq(AP.Pin(loose, laidOut, laid), nil, "a strip of no place pinned")
    local list = { { s = loose, w = AP.STRIP.w.revenge, h = 60 }, { s = roadStrip, w = AP.STRIP.w.road, h = 60 },
        { s = revenge, w = AP.STRIP.w.revenge, h = 60 } }
    local placed = AP.Strips(list, laidOut, halls, laid)
    Eq(#placed, 3, "the strips not all placed")
    Check(not placed[1].free and not placed[2].free and placed[3].free, "the pinned not placed before the free")
    Eq(placed[3].s, loose, "the free strip")
    Placed(placed, halls, laid, laidOut)
    for _, p in ipairs(placed) do
        if not p.free then Check(p.to.x == (p.s == roadStrip and q.x or q.skulls[1].x), "a strip not pinned to its road") end
    end
end
