-- Gold over time (the progression plan): the character's purse sampled into
-- a packed series on their road, j.gold (Core/Series.lua), for the
-- progression timeline to draw. Memory-smart: PLAYER_MONEY fires on every
-- loot and vendor, so it is settled into one reading, and the series itself
-- adds a point only every few minutes or on a large swing, and thins old
-- points to one a day (Series.Append). A whole lifetime of gold is one save
-- constant.
--
-- Watching is the route's, as the profession caps' is (Features/ProfessionCaps/
-- Capture.lua): ns.Journey.Kept() hands back the logged-in character's own
-- road only while "Keep my own route" is on and test data is not standing in,
-- so nothing is written otherwise.

local addonName, ns = ...

local Series = ns.Series

local GOLD = {
    settle = 5,              -- seconds a burst of money changes is gathered into one
    minGap = 300,            -- at most one point every 5 minutes...
    minDelta = 500000,       -- ...unless the purse swung by 50g or more
    fullResDays = 30,
    maxPoints = 1500,
}

local pending = false

-- Records the purse now. `force` adds a point whatever (a login or logout
-- keyframe), so the curve is anchored at each session's ends.
local function Sample(force)
    local j = ns.Journey.Kept()
    if not j then return end
    local copper = GetMoney and GetMoney()
    if type(copper) ~= "number" then return end
    j.gold = Series.Append(j.gold, ns.Now(), copper,
        { minGap = GOLD.minGap, minDelta = GOLD.minDelta,
          fullResDays = GOLD.fullResDays, maxPoints = GOLD.maxPoints, force = force })
end
ns.GoldTrack = { Sample = Sample }

local function MoneyChanged()
    if pending then return end
    pending = true
    ns.After(GOLD.settle, function() pending = false; Sample(false) end)
end

ns.On("PLAYER_MONEY", MoneyChanged)
-- A plain sample on settling (not forced): the first ever anchors the curve;
-- later loading screens add nothing unless the purse actually moved.
ns.On("SD_WORLD_SETTLED", function() Sample(false) end)
-- A forced point at logout anchors the curve at the session's end.
ns.On("PLAYER_LOGOUT", function() Sample(true) end)
