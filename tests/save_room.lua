-- The save room bar (.claude/features/save-room-bar.md, variant A, as
-- signed 7 Dec 2026): Memory > Your data shows how full the save file is,
-- one strip the budget wide, six parts in walk order (strangers last and
-- hatched), the free room bare, a pencil tick where "Keep at most" would
-- bring it, a note past the end, a rubric hatch past the edge when over.
--
-- Held back from the Memory page (the user, 7 Dec 2026): these check the
-- component on a frame of its own, and that the page shows none.
--
-- Written from the design. The frame's fields, as the UI engineer named
-- them (UI/Settings/Room.lua): room.strip, room.label (the caption),
-- room.segments[part] (.x, .w, shown or not), room.legend[part],
-- room.over (the overflow hatch), room.tick (anchored TOP to the strip's
-- TOPLEFT at x), room.arrow, room.beyond, room.counting, room.result,
-- room.limit; SettingsUI.SAVE_ROOM (overMax).
--
-- The count is not used here (tests/save_parts.lua checks it): the bar is
-- handed made-up results, so what these checks see is only what it does
-- with one.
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

local function TickX(room)
    local _, _, _, x = room.tick:GetPoint(1)
    return x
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
room:SetLimit(5000)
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
Section("the tick: (total - strangers + 2 x limit) / budget")

room:SetCount(TYPICAL)
room:SetLimit(50000)
Check(room.tick:IsShown(), "no tick")
Near(TickX(room), (TYPICAL.total - 20000 + 2 * 50000) / BUDGET * W, 1, "the tick at 50,000")
Check(not room.beyond and not room.arrow:IsShown(), "the tick at 50,000 counted as past the end")
room:SetLimit(90000)
Near(TickX(room), (TYPICAL.total - 20000 + 2 * 90000) / BUDGET * W, 1, "the tick at 90,000")
-- Strangers 0: the tick still stands at everything plus two a stranger.
room:SetCount(TINY)
room:SetLimit(1000)
Near(TickX(room), (TINY.total + 2000) / BUDGET * W, 1, "the tick on a diary with no strangers")

--------------------------------------------------------------------------
Section("past the end: the tick outside the frame, the arrow, and the note")

room:SetCount(TYPICAL)
room:SetLimit(50000)
local plain = room.label:GetText()
room:SetLimit(100000)
Check(room.beyond, "a limit past the end not marked beyond")
Check(room.arrow:IsShown(), "no arrow past the end")
Check(TickX(room) > W, "the tick past the end is inside the frame")
Check(#(room.label:GetText() or "") > #(plain or ""), "no note under the bar past the end")
-- The caption's red is an inline colour code, the over line's alone (the
-- rest is in the font's own graphite).
local function Accented()
    local code = ("|cff" .. ns.Style.HEX.accent):lower()
    return (room.label:GetText() or ""):lower():find(code, 1, true) ~= nil
end
Check(not Accented(), "past the end is in red: nothing is wrong yet (pencil)")
Check(not room.over:IsShown(), "past the end is not over budget")
room:SetLimit(50000)
Check(not room.beyond and not room.arrow:IsShown(), "back inside: the arrow stayed")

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
room:SetLimit(100000)
Check(room.beyond and TickX(room) > W, "over budget, a limit past the end: the tick not outside the frame")
Check(TickX(room) <= W + OVERMAX, "over budget, the tick past the end beyond width + overMax")
room:SetLimit(5000)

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
room:SetLimit(5000)
Eq(#Drawn(room), 0, "SetLimit drew parts while counting")

--------------------------------------------------------------------------
Section("the tooltip: every part there, then the room; one segment, only it")

room:SetCount(TYPICAL)
room:SetLimit(5000)
local tip = Hover(room)
Check(GameTooltip.shown, "the bar's tooltip not shown")
Check((tip[1] or "") ~= "", "the tooltip has no title")
-- title, five parts, the room left, and the foot (one line, no numbers)
Check(#tip >= 1 + 5 + 1 and #tip <= 1 + 5 + 2, "the tooltip's lines: " .. #tip)
local foot = tip[#tip]
Check(not tostring(foot):find("%d"), "the tooltip's foot has a number: " .. tostring(foot))
local whole = #tip
local seg = room.segments.road
local enter = seg and seg:GetScript("OnEnter")
Check(enter ~= nil, "a segment has no tooltip of its own")
if enter then
    enter(seg)
    Check(GameTooltip.shown and #Tip() < whole, "one segment's tooltip is the whole breakdown")
end

--------------------------------------------------------------------------
Section("no string the player reads mentions the client's limit, a margin or constants")

for _, case in ipairs({ { TYPICAL, 5000 }, { TYPICAL, 100000 }, { OVER, 5000 }, { TINY, 100 } }) do
    room:SetCount(case[1])
    room:SetLimit(case[2])
    local texts = {}
    for _, fs in ipairs(Strings(room)) do texts[#texts + 1] = fs:GetText() end
    NoLimitTalk(texts, "the bar")
    NoLimitTalk(Hover(room), "the tooltip")
    -- Signed 2: shares only in the tooltip, never on the page.
    for _, text in ipairs(texts) do
        Check(not text:find("%", 1, true), "a share on the page: " .. text)
    end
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
Section("held back: the Memory page has no save room bar")

-- (the user, 7 Dec 2026: strangers are saved in pages, so the bar's sums
-- are wrong; it comes back later measured in MB. The component above
-- stays in the code; the page does not show it.)
ns.UI.ShowJournal()
ns.UI.SetJournalView("settings")
local page = ns.UI.SettingsPage()
page:ShowSection("memory")
Eq(page.room, nil, "the Memory page still has page.room")
for _, w in ipairs(mock.frames) do
    Check(not (w.meter and Under(w, page.panes.memory)), "a save room bar on the Memory pane")
end
page:Refresh()
ns.UI.CloseJournal()
