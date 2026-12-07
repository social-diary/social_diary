-- The save room bar (.claude/features/save-room-bar.md, variant A, as
-- signed 7 Dec 2026, and "Back on the page, counted as saved"): Memory >
-- Your data shows how full the save file is, one strip the budget wide,
-- six parts in walk order (strangers last and hatched), the free room
-- bare, a how-full caption, a rubric hatch past the edge when over. The
-- "Keep at most" tick is gone (200,000 strangers are ~0.1% of the strip).
--
-- Written from the design. The frame's fields, as the UI engineer named
-- them (UI/Settings/Room.lua): room.strip, room.label (the caption),
-- room.segments[part] (.x, .w, shown or not), room.legend[part] (a part's
-- name in one row under the strip: .name, .x, .width, .full, .foot where
-- its leader meets the strip, .leader { strokes, drawn }), room.namesTop,
-- room.over (the overflow hatch), room.counting, room.pending,
-- room.result, room.group; SettingsUI.SAVE_ROOM (overMax); page.room.
-- Captions are checked through their L[] keys and the share's number, not
-- the English, which the copywriter owns.
--
-- The component is handed made-up results; on the Memory page the count
-- is stubbed, then real for the regression at the end (tests/
-- save_parts.lua checks the count itself).
--
-- Every name here is invented.

local T = ...
local mock = T.mock
local Section, Check, Eq = T.Section, T.Check, T.Eq
local ns = T.Boot()
for _ = 1, 50 do
    if #mock.timers == 0 then break end
    mock.RunTimers()
end

local SettingsUI = ns.UI.Settings
local BOOK = ns.UI.Journal.BOOK
local W = BOOK.RIGHT_W
local BUDGET = ns.CONSTANT_BUDGET
local ORDER = { "people", "road", "instances", "sessions", "imports", "strangers" }

--------------------------------------------------------------------------
-- Helpers
--------------------------------------------------------------------------

local function Result(parts)
    local total = 0
    for _, g in ipairs(ORDER) do
        parts[g] = parts[g] or 0
        total = total + parts[g]
    end
    return { total = total, budget = BUDGET, parts = parts }
end

-- The parts drawn, in order of where they start on the strip.
local function Drawn(room)
    local out = {}
    for _, g in ipairs(ORDER) do
        local seg = room.segments[g]
        if seg and seg:IsShown() then out[#out + 1] = { part = g, x = seg.x, w = seg.w } end
    end
    table.sort(out, function(a, b) return a.x < b.x end)
    return out
end

local function Legend(room)
    local out = {}
    for _, g in ipairs(ORDER) do
        local entry = room.legend[g]
        if entry and entry:IsShown() then out[#out + 1] = g end
    end
    return out
end

local function Names(list)
    local out = {}
    for i, e in ipairs(list) do out[i] = type(e) == "table" and e.part or e end
    return table.concat(out, ",")
end

-- The caption without its colour codes, and the whole number in it.
local function Plain(text)
    return ((text or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end
local function Share(room)
    return tonumber(Plain(room.label:GetText()):match("%d+"))
end

local function Near(a, b, slack, what)
    Check(type(a) == "number" and math.abs(a - b) <= slack,
        ("%s: %s, expected %.2f (within %s)"):format(what, tostring(a), b, tostring(slack)))
end

-- Every font string under `frame` (by parent), with its text.
local function Under(w, frame)
    local p = w.parent
    while p do
        if p == frame then return true end
        p = p.parent
    end
    return false
end
local function Strings(frame)
    local out = {}
    for _, w in ipairs(mock.frames) do
        if w.frameType == "FontString" and Under(w, frame) and (w.text or "") ~= "" then out[#out + 1] = w end
    end
    return out
end

-- The tooltip as last shown: title then lines.
local function Tip()
    local out = { GameTooltip.text }
    for _, line in ipairs(GameTooltip.lines or {}) do out[#out + 1] = line[1] end
    return out
end

-- Signed 6: to the player the bar's end is the file's limit; nothing says
-- 262,144, a margin, or "constants".
local function NoLimitTalk(texts, what)
    for _, text in ipairs(texts) do
        text = tostring(text or "")
        Check(not text:find("262", 1, true), what .. " mentions the client's limit: " .. text)
        Check(not text:lower():find("constant", 1, true), what .. " says \"constant\": " .. text)
    end
end

local function Hover(room)
    local fn = room:GetScript("OnEnter")
    Check(fn ~= nil, "the bar has no tooltip")
    if fn then fn(room) end
    return Tip()
end

--------------------------------------------------------------------------
-- The typical save: imports 0
--------------------------------------------------------------------------

local TYPICAL = Result({ people = 9000, road = 4000, instances = 2000, sessions = 1500, strangers = 20000 })

local SAVE_ROOM = SettingsUI.SAVE_ROOM
Check(type(SAVE_ROOM) == "table" and type(SAVE_ROOM.overMax) == "number", "SettingsUI.SAVE_ROOM.overMax is missing")
local OVERMAX = SAVE_ROOM and SAVE_ROOM.overMax or 24
Check(OVERMAX <= 26, "the overflow hatch may run past the page's 26 px margin")

--------------------------------------------------------------------------
Section("the parts fill the strip in walk order, strangers last; widths add up")

Check(type(SettingsUI.Room) == "function", "SettingsUI.Room is missing")
local room = SettingsUI.Room(UIParent, W)
Eq(room.meter, true, "the bar does not carry `meter` (the pad's kind)")
Check(room.strip ~= nil and room.label ~= nil, "the strip or its caption is missing")
room:SetCount(TYPICAL)
Check(room:IsShown(), "a result did not show the bar")
local drawn = Drawn(room)
Eq(Names(drawn), "people,road,instances,sessions,strangers", "the parts drawn, left to right")
Eq(drawn[#drawn].part, "strangers", "strangers is not the last part")
local sum, edge = 0, 0
for _, seg in ipairs(drawn) do
    Near(seg.x, edge, 0.001, "part " .. seg.part .. " does not start where the one before it ends")
    sum, edge = sum + seg.w, seg.x + seg.w
end
local filled = TYPICAL.total / BUDGET * W
Near(sum, filled, #drawn, "the parts' widths do not add up to the filled width")
for _, seg in ipairs(drawn) do
    Near(seg.w, TYPICAL.parts[seg.part] / BUDGET * W, 1, "part " .. seg.part .. "'s width")
end
Check(not room.over:IsShown(), "the overflow hatch shown under the budget")

--------------------------------------------------------------------------
Section("a part that adds nothing is not drawn, nor in the legend")

Check(room.segments.imports == nil or not room.segments.imports:IsShown(), "imports (0) drawn")
Eq(Names(Legend(room)), "people,road,instances,sessions,strangers", "the legend")

--------------------------------------------------------------------------
Section("a part under a pixel is drawn one pixel wide")

local TINY = Result({ people = 120, road = 30 })
room:SetCount(TINY)
drawn = Drawn(room)
Eq(Names(drawn), "people,road", "a fresh diary's parts")
for _, seg in ipairs(drawn) do Near(seg.w, 1, 0.001, "a sliver of " .. seg.part) end
Eq(Names(Legend(room)), "people,road", "a fresh diary's legend")
Check(room.label:GetText() ~= "", "a fresh diary has no caption")

--------------------------------------------------------------------------
Section("the names: one row under the strip, in the parts' order, apart, each led to its own part")

-- What a laid-out row of names must hold: the names of the parts drawn,
-- in their order, on one row at namesTop, inside the column, 8 px apart at
-- least; each leader from its foot, inside its own segment, at the strip's
-- foot, to its name's middle over the row; feet and name middles in the
-- same order, so no two leaders cross. The caption ends the row when it
-- fits (captionInRow), and then no name runs into it; else it has a row of
-- its own below.
local function Layout(what, bar)
    local room = bar or room
    local width = bar and bar.width or W
    local drawn = Drawn(room)
    Eq(Names(Legend(room)), Names(drawn), what .. ": the names shown are not the parts drawn")
    local top = room.namesTop
    Check(type(top) == "number", what .. ": no namesTop")
    local labelW = room.label:GetStringWidth()
    local prev
    for _, seg in ipairs(drawn) do
        local entry = room.legend[seg.part]
        local part = what .. ": " .. seg.part
        Check(type(entry.x) == "number" and type(entry.width) == "number", part .. " not laid out")
        if type(entry.x) == "number" then
            local middle = entry.x + entry.width / 2
            Check(entry.x >= 0 and entry.x + entry.width <= width + 0.001,
                ("%s's name outside the column (%.1f..%.1f)"):format(part, entry.x, entry.x + entry.width))
            Check(entry.width <= entry.full + 0.001, part .. "'s name laid out wider than it is")
            if room.captionInRow then
                Check(entry.x + entry.width <= width - labelW - 16 + 0.5,
                    ("%s's name runs into the caption (ends %.1f, caption from %.1f)")
                        :format(part, entry.x + entry.width, width - labelW))
            end
            local _, _, _, _, ny = entry:GetPoint(1)
            Eq(ny, -top, part .. "'s name not on the row at namesTop")
            Check(type(entry.foot) == "number" and entry.foot >= seg.x and entry.foot <= seg.x + seg.w,
                ("%s's leader meets the strip at %s, outside its part (%.1f..%.1f)")
                    :format(part, tostring(entry.foot), seg.x, seg.x + seg.w))
            local leader = entry.leader
            Check(leader and leader.drawn > 0, part .. " has no leader drawn")
            if leader and leader.from and leader.to then
                Near(leader.from[1], entry.foot, 0.001, part .. "'s leader's start")
                Near(leader.from[2], 13.5, 0.001, part .. "'s leader's start, down")
                Near(leader.to[1], middle, 0.001, part .. "'s leader's end")
                Near(leader.to[2], top - 1.5, 0.001, part .. "'s leader's end, down")
            else
                Check(false, part .. "'s leader has no from or to")
            end
            if prev then
                Check(entry.x >= prev.x + prev.width + 8, part .. "'s name runs into the one before it")
                Check(entry.foot > prev.foot, part .. "'s foot not after the one before it")
                Check(middle > prev.x + prev.width / 2, part .. "'s name not after the one before it (leaders cross)")
            end
            prev = entry
        end
    end
    -- The caption: at the row's right end, or a row of its own.
    local point, _, _, lx, ly = room.label:GetPoint(1)
    if room.captionInRow then
        Eq(point, "BOTTOMRIGHT", what .. ": the caption in the row not anchored by its bottom right")
        Near(lx, width, 0.001, what .. ": the caption in the row not at the right end")
        Near(ly, -(top + 13), 0.001, what .. ": the caption in the row not on the names' line")
        Eq(room.height, top + 14, what .. ": the bar's height with the caption in the row")
    else
        Eq(point, "TOPLEFT", what .. ": the caption's own row not anchored by its top left")
        Near(ly, -(top + 18), 0.001, what .. ": the caption's own row")
        Near(room.label:GetWidth(), width, 0.001, what .. ": the caption's own row not the column's width")
        Eq(room.height, top + 14 + 19, what .. ": the bar's height with the caption on its own row")
    end
    -- A part at nothing: no name, no leader.
    for _, g in ipairs(ORDER) do
        local seg = room.segments[g]
        if not (seg and seg:IsShown()) then
            local entry = room.legend[g]
            Check(not entry:IsShown(), what .. ": " .. g .. " (0) has a name")
            Check(entry.x == nil and entry.foot == nil, what .. ": " .. g .. " (0) still laid out")
            Eq(entry.leader.drawn, 0, what .. ": " .. g .. " (0) has a leader")
        end
    end
end

local height = room.height
Check(type(height) == "number" and height > 0, "the bar's height")
local CROWD = Result({ people = 300, road = 300, instances = 300, sessions = 300, imports = 300, strangers = 300 })
local OVERFULL = Result({ people = 150000, road = 20000, instances = 10000, sessions = 5000, imports = 3000,
    strangers = 52000 })
for _, case in ipairs({ { TYPICAL, "a typical save" }, { TINY, "a fresh diary" }, { CROWD, "six slivers" },
    { OVERFULL, "over budget" } }) do
    room:SetCount(case[1])
    Layout(case[2])
    Eq(room.height, height, case[2] .. ": the bar's height moved")
end
Check(room.captionInRow, "English, with the mock's widths: the caption not in the names' row")
Eq(room.namesTop, 32, "the names' row")
Eq(room.height, 46, "the bar's height with the caption in the row")

-- A caption too long for the row's end (a wordier translation): it gets a
-- row of its own, built so from the start.
do
    local L = ns.L
    local KEY = "%1$s full##save room"
    local was = L[KEY]
    rawset(L, KEY, "%1$s full, in words a translation might spend far more of than the row has room for")
    local long = SettingsUI.Room(UIParent, W)
    long:SetCount(TYPICAL)
    Check(long.captionInRow == false, "a long caption still in the names' row")
    Eq(long.height, 65, "the bar's height with the caption on its own row")
    Layout("a long caption", long)
    long:SetCount(TINY)
    Layout("a long caption, a fresh diary", long)
    rawset(L, KEY, was)
    long:Hide()
end

-- Two parts a pixel each, side by side: two feet, not one.
room:SetCount(TINY)
Check(room.legend.people.foot ~= room.legend.road.foot, "two 1 px parts share a foot")
room:Counting()
Eq(room.height, height, "counting: the bar's height moved")
for _, g in ipairs(ORDER) do
    local entry = room.legend[g]
    Check(not entry:IsShown(), "counting: " .. g .. "'s name shown")
    for _, stroke in ipairs(entry.leader.strokes or {}) do
        Check(not stroke:IsShown(), "counting: " .. g .. "'s leader shown")
    end
end

--------------------------------------------------------------------------
Section("the caption: how full, as a share; under 1%, hardly begun")

-- The caption's red is an inline colour code, the over line's alone (the
-- rest is in the font's own graphite).
local function Accented()
    local code = ("|cff" .. ns.Style.HEX.accent):lower()
    return (room.label:GetText() or ""):lower():find(code, 1, true) ~= nil
end
local L, Fmt = ns.L, ns.Fmt
-- Whether a caption is that key's words around its share, whether the
-- share is handed over as "18%" or as "18" (the % in the words).
local function FromKey(key, text)
    local plain = Plain(text)
    local n = plain:match("%d+")
    if not n then return false end
    for _, arg in ipairs({ n .. "%", n, n .. "%%" }) do
        if Plain(Fmt(L[key], arg)) == plain then return true end
    end
    return false
end
room:SetCount(TINY)
Eq(room.label:GetText(), L["Hardly begun##save room"], "under 1%: the caption")
room:SetCount(TYPICAL)
-- 36,500 of 200,000: 18%
Eq(Share(room), 18, "the share in the caption: " .. tostring(room.label:GetText()))
Check(FromKey("%1$s full##save room", room.label:GetText()), "the how-full caption is not its key's: "
    .. tostring(room.label:GetText()))
Check(not Accented(), "under the budget the caption is red")

--------------------------------------------------------------------------
Section("over budget: the parts fill the frame, the excess hatched past it, capped")

local OVER = Result({ people = 150000, road = 20000, instances = 10000, sessions = 5000, imports = 3000,
    strangers = 52000 })
room:SetCount(OVER)
drawn = Drawn(room)
sum = 0
for _, seg in ipairs(drawn) do sum = sum + seg.w end
Near(sum, W, 0.001, "over budget the parts do not fill the frame")
Eq(drawn[#drawn].part, "strangers", "over budget, strangers is not last")
Check(room.over:IsShown(), "no overflow hatch over budget")
Near(room.over:GetWidth(), OVERMAX, 0.001, "the hatch for 40,000 over is not capped at overMax")
Check(Accented(), "the over line is not in ACCENT")
-- 240,000 of 200,000: 20% past full
Eq(Share(room), 20, "the share past full in the caption: " .. tostring(room.label:GetText()))
Check(FromKey("%1$s past full##save room", room.label:GetText()), "the over caption is not its key's: "
    .. tostring(room.label:GetText()))

local LITTLE = Result({ people = 150000, road = 20000, instances = 10000, sessions = 5000, imports = 3000,
    strangers = 14000 })
room:SetCount(LITTLE)
Check(room.over:IsShown(), "no hatch 2,000 over")
Near(room.over:GetWidth(), 2000 / BUDGET * W, 1, "the hatch 2,000 over")
room:SetCount(TYPICAL)
Check(not room.over:IsShown(), "the hatch stayed once under the budget")
Check(not Accented(), "the caption stayed red once under the budget")

--------------------------------------------------------------------------
Section("counting: an empty frame and a caption")

room:Counting()
Check(room.counting, "not marked counting")
Eq(#Drawn(room), 0, "parts drawn while counting")
Eq(#Legend(room), 0, "a legend while counting")
Check(not room.over:IsShown(), "a hatch while counting")
Check((room.label:GetText() or "") ~= "", "no caption while counting")

--------------------------------------------------------------------------
Section("the tooltip: every part there, then the room; one segment, only it")

room:SetCount(TYPICAL)
local tip = Hover(room)
Check(GameTooltip.shown, "the bar's tooltip not shown")
Check((tip[1] or "") ~= "", "the tooltip has no title")
-- title, five parts, the room left, and the foot (one line, no numbers)
Eq(#tip, 1 + 5 + 2, "the tooltip's lines (title, five parts, the room, the foot)")
local foot = tostring(tip[#tip])
Check(not foot:find("%d"), "the tooltip's foot has a number: " .. foot)
Check(not foot:lower():find("forgot", 1, true), "the tooltip's foot promises strangers are forgotten: " .. foot)
local whole = #tip
local seg = room.segments.road
local enter = seg and seg:GetScript("OnEnter")
Check(enter ~= nil, "a segment has no tooltip of its own")
if enter then
    enter(seg)
    Check(GameTooltip.shown and #Tip() < whole, "one segment's tooltip is the whole breakdown")
end
-- Hovering a name: that part alone.
for _, g in ipairs({ "people", "road", "strangers" }) do
    local entry = room.legend[g]
    local fn = entry:GetScript("OnEnter")
    Check(fn ~= nil, g .. "'s name has no tooltip")
    if fn then
        GameTooltip.text, GameTooltip.lines = nil, nil
        fn(entry)
        local part = Tip()
        Check(GameTooltip.shown and #part < whole and #part <= 2, g .. "'s name shows more than its part: " .. #part)
        local named = false
        for _, line in ipairs(part) do
            named = named or tostring(line):find(entry.name:GetText(), 1, true) ~= nil
        end
        Check(named, g .. "'s name's tooltip is not about " .. g)
    end
end

--------------------------------------------------------------------------
Section("no string the player reads mentions the client's limit, a margin or constants")

for _, case in ipairs({ TYPICAL, OVER, TINY, LITTLE }) do
    room:SetCount(case)
    local texts = {}
    for _, fs in ipairs(Strings(room)) do texts[#texts + 1] = fs:GetText() end
    NoLimitTalk(texts, "the bar")
    NoLimitTalk(Hover(room), "the tooltip")
end
room:Counting()
local texts = {}
for _, fs in ipairs(Strings(room)) do texts[#texts + 1] = fs:GetText() end
NoLimitTalk(texts, "the bar while counting")

--------------------------------------------------------------------------
Section("nil or a result without parts hides the bar")

room:SetCount(nil)
Check(not room:IsShown(), "the bar shown with no result")
room:SetCount({ total = 5 })
Check(not room:IsShown(), "the bar shown with a result without parts")

--------------------------------------------------------------------------
-- On the Memory page, the count stubbed
--------------------------------------------------------------------------

local SP = ns.SaveParts
local counts, countNows, done = 0, 0, nil
local last, dirty = nil, true
SP.Count = function(fn) counts, done = counts + 1, fn end
SP.CountNow = function() countNows = countNows + 1; return last end
SP.Last = function() return last end
SP.Dirty = function() return dirty end

--------------------------------------------------------------------------
Section("opening Memory starts one count, and the bar counts until it is done")

ns.UI.ShowJournal()
ns.UI.SetJournalView("settings")
local page = ns.UI.SettingsPage()
page:ShowSection("memory")
local proom = page.room
Check(proom ~= nil, "page.room is missing")
Check(Under(proom, page.panes.memory), "the bar is not on the Memory pane")
Check(proom.group ~= nil and proom.group:GetText() == ns.Style.Upper(L["Your data"]), "the bar's subheading is not Your data")
Eq(counts, 1, "opening Memory with nothing counted: counts started")
Eq(countNows, 0, "the page counted at once (CountNow) instead of over frames")
Check(proom.counting, "the bar not counting while the count runs")
Eq(#Drawn(proom), 0, "parts drawn before the count was done")
page:Refresh()
page:Refresh()
Eq(counts, 1, "a refresh while the count runs started another")

last, dirty = TYPICAL, false
done(TYPICAL)
Check(not proom.counting, "still counting after done")
Eq(Names(Drawn(proom)), "people,road,instances,sessions,strangers", "the page's bar after the count")

--------------------------------------------------------------------------
Section("a refresh, or Keep at most forgetting nobody, does not recount a clean count")

page:Refresh()
SettingsUI.Refresh()
page.strangerLimit.box:Nudge(1)
Eq(counts, 1, "a refresh or a step of Keep at most recounted a clean count")
Eq(countNows, 0, "a refresh or a step counted at once")
Eq(Names(Drawn(proom)), "people,road,instances,sessions,strangers", "the kept count not drawn")

--------------------------------------------------------------------------
Section("reopening Memory: no recount while nothing changed")

page:ShowSection("recording")
page:ShowSection("memory")
Eq(counts, 1, "reopening with a clean count recounted")
Eq(Names(Drawn(proom)), "people,road,instances,sessions,strangers", "the kept count not drawn on reopening")

--------------------------------------------------------------------------
Section("a changed diary is counted again on the Memory pane, once")

-- (the lead, 7 Dec 2026: a change while Memory is shown, a delete on it,
-- counts again at the page's refresh; a refresh while that count runs
-- starts nothing)
dirty = true
page:Refresh()
Eq(counts, 2, "a refresh on the Memory pane did not recount a dirty count")
page:Refresh()
Eq(counts, 2, "a refresh while the count ran started another")
Eq(Names(Drawn(proom)), "people,road,instances,sessions,strangers", "the last count not kept on the bar while it recounts")
last, dirty = OVER, false
done(OVER)
Check(proom.over:IsShown(), "the new count not drawn")
dirty = true
page:ShowSection("recording")
Eq(counts, 2, "a refresh with Memory closed counted")
page:ShowSection("memory")
Eq(counts, 3, "reopening with a dirty count did not recount")
last, dirty = OVER, false
done(OVER)

--------------------------------------------------------------------------
Section("the Memory page says nothing of the limit or constants")

local all = {}
for _, fs in ipairs(Strings(page.panes.memory)) do all[#all + 1] = fs:GetText() end
NoLimitTalk(all, "the Memory page")
ns.UI.CloseJournal()

--------------------------------------------------------------------------
Section("regression: Keep at most forgetting strangers recounts the bar at once (the real count)")

-- (review, 7 Dec 2026: the prune forgot strangers without SD_DIARY_CHANGED,
-- the kept count stayed clean, and the bar showed the old strangers' part
-- until it went stale five minutes later. Counted as saved, 2,500
-- strangers are three pages, 1,000 one.)
mock.Reset()
ns = T.Boot()
for _ = 1, 50 do
    if #mock.timers == 0 then break end
    mock.RunTimers()
end
local function Stranger(i) return ("Player-4620-0F%06X"):format(i) end
ns.SetSetting("strangerLimit", 2500)
local ToLine = ns._test.StrangerToLine
local now = mock.now
for i = 1, 2500 do
    local guid, at = Stranger(i), now - (2501 - i) * 60
    local record = { guid = guid, firstSeen = at, lastSeen = at, faction = "Horde", level = 20, class = "MAGE",
        classID = 8, race = "Troll", raceID = 8, sex = 2,
        names = { { first = "Wrenna", surname = "Callow" .. i, firstSeen = at, lastSeen = at } } }
    local rows = { { time = at, me = ns.ownGUID, level = 20, mapID = 1412, x = 0.421, y = 0.616,
        subZone = "Bloodhoof Village", src = "plate" } }
    ns.db.strangers[guid] = ToLine(guid, record, rows, ns.db.strangerMe)
end
local function Lines()
    local n = 0
    for _ in next, ns.db.strangers do n = n + 1 end
    return n
end
Eq(Lines(), 2500, "setting up: 2,500 packed strangers")

ns.UI.ShowJournal()
ns.UI.SetJournalView("settings")
page = ns.UI.SettingsPage()
page:ShowSection("memory")
for _ = 1, 200 do
    if #mock.timers == 0 then break end
    mock.RunTimers()
end
local bar = page.room
Check(bar.result ~= nil, "setting up: the count not done on opening Memory")
local before = bar.result
local was = before and before.parts.strangers or 0
Check(was >= 3, "setting up: 2,500 strangers cost under three pages")

local clock = mock.now
page.strangerLimit.box:Nudge(-1500)
Eq(ns.Setting("strangerLimit"), 1000, "setting up: Keep at most not lowered")
Check(Lines() <= 1000, "setting up: lowering Keep at most forgot nobody (" .. Lines() .. " lines)")
for _ = 1, 200 do
    if #mock.timers == 0 then break end
    mock.RunTimers()
end
Eq(mock.now, clock, "setting up: time moved")
Check(bar.result ~= nil and bar.result ~= before, "the bar was not counted again after the prune")
Check(bar.result and bar.result.parts.strangers < was, "the strangers' part did not shrink after the prune")
local shown = bar.result
local fresh = ns.SaveParts.CountNow()
Eq(shown.parts.strangers, fresh.parts.strangers, "the bar's strangers' part is not a fresh count's")
Eq(shown.total, fresh.total, "the bar's total is not a fresh count's")
ns.UI.CloseJournal()
