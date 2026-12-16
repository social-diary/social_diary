-- The purse's quiet prose line (Features/Wealth/Text.lua): a level whose
-- window holds the first time the gold series passed a round figure gets a
-- line naming the largest figure passed; a window with none gets nothing.

local T = ...
local Section, Check, Eq = T.Section, T.Check, T.Eq
local ns = T.Boot()

-- A road whose purse climbs from 5 gold to 150 gold at a known time (copper:
-- 100 copper a silver, 100 silver a gold).
local function Gold(g) return g * 10000 end
local j = {}
j.gold = ns.Series.Append(nil, 1000, Gold(5), { force = true })
j.gold = ns.Series.Append(j.gold, 6000, Gold(150), { force = true })

--------------------------------------------------------------------------
Section("the largest figure passed within the level's window")

local line = ns.Wealth.Lines({ from = 0, to = 10000, journey = j })
Check(line, "no line where a figure was passed")
Check(line:find("100", 1, true), "the largest round figure passed is not named: " .. tostring(line))
Check(not line:find("150", 1, true), "the balance was named instead of the round figure")
Check(not line:find("10,000", 1, true), "a figure never reached was named")

--------------------------------------------------------------------------
Section("nothing before any figure is passed, or after they all are")

Eq(ns.Wealth.Lines({ from = 0, to = 500, journey = j }), nil, "a line before the first point")
Eq(ns.Wealth.Lines({ from = 7000, to = 9000, journey = j }), nil, "a line after the crossing's level")

--------------------------------------------------------------------------
Section("no series, no line")

Eq(ns.Wealth.Lines({ from = 0, to = 10000, journey = {} }), nil, "a line with no purse kept")
Eq(ns.Wealth.Lines({ from = 0, to = 10000, journey = nil }), nil, "a line with no road")

--------------------------------------------------------------------------
Section("thousands are grouped")

local rich = {}
rich.gold = ns.Series.Append(nil, 2000, Gold(12000), { force = true })
local big = ns.Wealth.Lines({ from = 0, to = 10000, journey = rich })
Check(big and big:find("10,000", 1, true), "the figure is not grouped with a comma: " .. tostring(big))
