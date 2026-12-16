-- Progress milestones registry (the progression plan): extra lines for the
-- Progress page's ledger (UI/Progress/Page.lua), so a feature can add its own
-- milestones without the page naming it. A provider is
--
--   function(journey) -> { { when = <epoch>, text = <string>, icon = <path?> }, ... }
--
-- The page gathers these in with the levels, gold and profession tiers it
-- keeps itself, and sorts the lot newest first. Core never names a feature:
-- the crafting milestones register themselves here (Features/CraftMilestones).

local addonName, ns = ...

local Milestones = {}
ns.Milestones = Milestones

local providers = {}

function Milestones.Register(fn)
    if type(fn) == "function" then providers[#providers + 1] = fn end
end

-- Every registered provider's lines for `journey`, in one list. A provider
-- that errs is passed over, never breaking the page.
function Milestones.Lines(journey)
    local out = {}
    if type(journey) ~= "table" then return out end
    for _, fn in ipairs(providers) do
        local ok, lines = pcall(fn, journey)
        if ok and type(lines) == "table" then
            for _, line in ipairs(lines) do out[#out + 1] = line end
        end
    end
    return out
end
