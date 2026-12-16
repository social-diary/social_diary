-- A first craft's words (the progression plan): a sentence in the level's
-- prose (Text.RegisterLines, UI/Journey/Text/Prose.lua), the plate's caption
-- (Text.RegisterCaption) and the gem's tooltip (Mark.lua). The colour words
-- (green, blue, purple) are the player's, as the firsts use them
-- (Features/Firsts). DRAFT copy (14 Dec 2026): every player-read word here is
-- to go through the copywriter skill before it is kept.

local addonName, ns = ...

local CraftMilestones = ns.CraftMilestones
local Text = ns.UI.JourneyText
local Capital, NUMBER = Text.Capital, Text.NUMBER
local L, Fmt = ns.L, ns.Fmt

-- The colour a quality is called on the page: a green, a blue, a purple.
local COLOUR = { [2] = L["green##quality"], [3] = L["blue##quality"],
    [4] = L["purple##quality"], [5] = L["orange##quality"] }

local function Quality(rec)
    return ns.Timeline.Quality(rec.link) or 0
end

local function ItemName(link)
    return type(link) == "string" and link:match("%[(.-)%]") or nil
end

-- A craft in a few words: "your first blue, Smith's Hammer"; the colour
-- alone where the item is unknown; "your first craft" where neither is.
function CraftMilestones.Words(rec)
    local colour = COLOUR[Quality(rec)]
    local name = ItemName(rec.link)
    if colour and name then return Fmt(L["your first %1$s, %2$s##craft"], colour, name) end
    if colour then return Fmt(L["your first %s##craftcolour"], colour) end
    return name and Fmt(L["your first craft, %s"], name) or L["your first craft"]
end

-- A short row for "Choose what's on this page" (UI/Journey/Choose.lua): the
-- colour alone, well under the row's 25 characters, never the item or a time.
function CraftMilestones.Row(rec)
    local colour = rec and COLOUR[Quality(rec)]
    return colour and Capital(Fmt(L["first %s##craftrow"], colour)) or L["A first craft"]
end

-- A craft in a sentence: "You made your first blue, Smith's Hammer."
function CraftMilestones.Sentence(rec)
    return Capital(Fmt(L["You made %s."], CraftMilestones.Words(rec)))
end

-- The level's crafts in its prose, one sentence each (oldest first, as the
-- moment gathered them).
function CraftMilestones.Lines(e)
    local parts = {}
    for _, rec in ipairs(e.crafts or {}) do parts[#parts + 1] = CraftMilestones.Sentence(rec) end
    if #parts == 0 then return nil end
    return table.concat(parts, " ")
end

-- The best of several crafts first (by quality, then the oldest).
local function Sort(list)
    local out = { unpack(list) }
    table.sort(out, function(a, b)
        local qa, qb = Quality(a), Quality(b)
        if qa ~= qb then return qa > qb end
        return (a.t or 0) < (b.t or 0)
    end)
    return out
end

local function Span(list, now)
    local a = {}
    for _, rec in ipairs(list) do
        if rec.t then a.from, a.to = math.min(a.from or rec.t, rec.t), math.max(a.to or rec.t, rec.t) end
        if rec.level then
            a.levelFrom = math.min(a.levelFrom or rec.level, rec.level)
            a.levelTo = math.max(a.levelTo or rec.level, rec.level)
        end
    end
    return Text.Foot(a, now)
end

-- The gem's tooltip: the craft, then when and at what level.
function CraftMilestones.Tip(rec, now)
    return Capital(CraftMilestones.Words(rec)), { Span({ rec }, now) }
end

-- Every craft under one gem told once together (Mark.lua's `tips`): one, as
-- the tooltip; several, each on a line of its own (never run on with a
-- middle dot, the copywriter skill), then from when to when.
function CraftMilestones.Tips(list, now)
    local sorted = Sort(list)
    local foot = Span(sorted, now)
    if #sorted == 1 then return Capital(CraftMilestones.Words(sorted[1])), { foot } end
    local body = {}
    for _, rec in ipairs(sorted) do body[#body + 1] = Capital(CraftMilestones.Words(rec)) end
    body[#body + 1] = foot
    return Capital(Fmt(L["%s first crafts##n"], NUMBER[#sorted] or tostring(#sorted))), body
end

-- The caption's words: one craft, as it is said; several, "two first
-- crafts".
local function Caption(list)
    if #list == 1 then return CraftMilestones.Words(list[1]) end
    return Fmt(L["%s first crafts##n"], NUMBER[#list] or tostring(#list))
end

-- Its paragraph in the level's prose: after the profession caps (60),
-- before the close calls and luck (70).
Text.RegisterLines("craft", { at = 65, lines = function(e) return CraftMilestones.Lines(e) end })

-- The caption's words: its lead (`at` 42) comes after a chain's end (30)
-- and a cap (40), before a fight with strangers (45); its tail (`at` 32)
-- after a cap (30), before the deaths (40).
Text.RegisterCaption("craft", {
    moment = "craft",
    take = function(m) return m.craft end,
    lead = { at = 42, say = function(list) return Capital(Caption(list)) end },
    tail = { at = 32, say = Caption },
})
