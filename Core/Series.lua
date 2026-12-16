-- Packed time-series (the memory plan): a list of { t, v } samples kept as
-- ONE delta-encoded string, so a whole curve costs a single save constant
-- however many points it holds (Core/DB.lua's save budget), as the route's
-- segments and points are packed (Core/Journey.lua). The progression
-- trackers use it (Core/Progress/), and anything that records a value over
-- time can.
--
--   packed = ns.Series.Pack(list)              list = { {t=,v=}, ... } oldest first
--   list   = ns.Series.Unpack(packed)
--   packed = ns.Series.Append(packed, t, v, opts)
--
-- Append debounces and bounds: it adds a point only where enough time has
-- passed since the last (opts.minGap seconds) or the value jumped
-- (opts.minDelta), never out of order, and thins points older than
-- opts.fullResDays to one a day, then uniformly to opts.maxPoints, so a
-- character's lifetime stays a few hundred points. opts.force adds a point
-- whatever (a login or logout keyframe). Times are epoch seconds, values
-- whole numbers (copper, a skill rank); both are delta-encoded, so a steady
-- climb packs small.

local addonName, ns = ...

local Series = {}
ns.Series = Series

local floor, abs, concat = math.floor, math.abs, table.concat
local DAY = ns.DAY or 86400

local DEFAULTS = { minGap = 600, fullResDays = 30, maxPoints = 1500 }

function Series.Pack(list)
    if type(list) ~= "table" or #list == 0 then return "" end
    local parts, pt, pv = {}, 0, 0
    for i = 1, #list do
        local s = list[i]
        local t, v = floor(s.t or 0), floor(s.v or 0)
        if i == 1 then
            parts[i] = t .. "," .. v
        else
            parts[i] = (t - pt) .. "," .. (v - pv)
        end
        pt, pv = t, v
    end
    return concat(parts, ";")
end

function Series.Unpack(packed)
    local list = {}
    if type(packed) ~= "string" or packed == "" then return list end
    local t, v, first = 0, 0, true
    for chunk in packed:gmatch("[^;]+") do
        local a, b = chunk:match("^(-?%d+),(-?%d+)$")
        local dt, dv = tonumber(a), tonumber(b)
        if dt and dv then
            if first then t, v, first = dt, dv, false
            else t, v = t + dt, v + dv end
            list[#list + 1] = { t = t, v = v }
        end
    end
    return list
end

local function Day(t) return floor(t / DAY) end

-- Thins points older than fullResDays to one a day (the day's latest), then,
-- if still over maxPoints, drops every other old point until under it.
-- Recent points (within fullResDays) are always kept.
function Series.Compact(list, opts)
    opts = opts or DEFAULTS
    local cutoff = ns.Now() - (opts.fullResDays or DEFAULTS.fullResDays) * DAY
    local out, lastOldDay = {}, nil
    for i = 1, #list do
        local s = list[i]
        if s.t >= cutoff then
            out[#out + 1] = s
        else
            local d = Day(s.t)
            if d == lastOldDay then
                out[#out] = s
            else
                out[#out + 1] = s
                lastOldDay = d
            end
        end
    end
    local maxP = opts.maxPoints or DEFAULTS.maxPoints
    while #out > maxP do
        local thinned = {}
        for i = 1, #out do
            if out[i].t >= cutoff or i % 2 == 1 or i == #out then thinned[#thinned + 1] = out[i] end
        end
        if #thinned == #out then break end
        out = thinned
    end
    return out
end

function Series.Append(packed, t, v, opts)
    opts = opts or {}
    local minGap = opts.minGap or DEFAULTS.minGap
    local minDelta = opts.minDelta
    t, v = floor(tonumber(t) or 0), floor(tonumber(v) or 0)
    local list = Series.Unpack(packed)
    local last = list[#list]
    local add
    if not last then add = true
    elseif t <= last.t then add = false
    elseif opts.force then add = true
    elseif v == last.v then add = false
    elseif minDelta and abs(v - last.v) >= minDelta then add = true
    elseif minGap and (t - last.t) >= minGap then add = true
    else add = false end
    if add then
        list[#list + 1] = { t = t, v = v }
        list = Series.Compact(list, opts)
    end
    return Series.Pack(list), add
end

ns._test = ns._test or {}
ns._test.Series = Series
