-- The purse's milestones (the progression plan): a quiet line in a level's
-- prose where the character's gold first passed a round figure -- "Your purse
-- passed 100 gold." No mark on the map and no card in the margin (the user,
-- 14 Dec 2026: gold is a quiet line, not a pin), so it is no recap moment;
-- it reads the gold series on the road (Core/Progress/GoldTrack.lua's j.gold,
-- a packed Series) through the entry's `journey`, set by Recap.Gather.
--
-- DRAFT copy: the line here goes through the copywriter skill before it is
-- kept, as every player-read word does.

local addonName, ns = ...

local Text = ns.UI.JourneyText
local L, Fmt = ns.L, ns.Fmt

-- The figures worth a line, in gold. The purse is kept in copper (100 copper
-- a silver, 100 silver a gold), so a figure is `g` * 10000 copper.
local THRESHOLDS = { 10, 50, 100, 500, 1000, 5000, 10000 }

-- A round number with thousands grouped: "10,000".
local function Grouped(n)
    local s = tostring(n)
    local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
    return (out:gsub("^,", ""))
end

-- When each figure was first passed on road `j`: a list { t, gold }, oldest
-- first. Cached by the packed series, since every level's prose asks it as a
-- page is drawn and the series does not change meanwhile.
local lastPacked, lastList
local function Crossings(j)
    local packed = j and j.gold
    if type(packed) ~= "string" or packed == "" then return {} end
    if packed == lastPacked then return lastList end
    local list, hit = {}, {}
    for _, p in ipairs(ns.Series.Unpack(packed)) do
        for _, g in ipairs(THRESHOLDS) do
            if not hit[g] and p.v >= g * 10000 then
                hit[g] = true
                list[#list + 1] = { t = p.t, gold = g }
            end
        end
    end
    table.sort(list, function(a, b) return a.t < b.t end)
    lastPacked, lastList = packed, list
    return list
end
ns.Wealth = { Crossings = Crossings }

-- The level's line: the largest figure first passed within its time, where
-- one was. The largest alone, so a level that climbs through several figures
-- reads as one quiet line, not a tally.
function ns.Wealth.Lines(e)
    local j = e and e.journey
    if type(j) ~= "table" then return nil end
    local best
    for _, c in ipairs(Crossings(j)) do
        if c.t >= e.from and c.t < e.to and (not best or c.gold > best) then best = c.gold end
    end
    if not best then return nil end
    return Fmt(L["Your purse passed %s gold."], Grouped(best))
end

-- Its paragraph, last of all: after the close calls and luck (70, 75), a
-- quiet aside under the rest.
Text.RegisterLines("wealth", { at = 80, lines = function(e) return ns.Wealth.Lines(e) end })
