local T = ...
local mock, Section, Eq = T.mock, T.Section, T.Eq

local asciiUpper = string.upper
local function Latin1Upper(s)
    return (asciiUpper(s):gsub("[\224-\246\248-\254]", function(c) return string.char(c:byte() - 32) end))
end

Section("capitals on a Chinese client")

local clientLocale = _G.GetLocale
_G.GetLocale = function() return "zhCN" end
string.upper = Latin1Upper
local ns = T.Boot()

local day = os.date("*t", mock.now)
local t = os.time({ year = day.year, month = day.month, day = day.day, hour = 14, min = 19 })
Eq(ns.UI.JourneyText.When(t, nil, t + 60), "今天14:19", "today")
Eq(ns.UI.JourneyText.When(t - T.DAY, nil, t + 60), "昨天14:19", "yesterday")

mock.missingFiles["Interface\\LFGFrame\\LFGIcon-"] = true
local medallion = ns.Style.Medallion(UIParent, 36)
medallion:SetVisit({ instanceID = 99999, name = "怒焰裂谷" })
Eq(medallion.initial:GetText(), "怒", "the drop cap")

string.upper = asciiUpper
_G.GetLocale = clientLocale

-- The client's string.upper (and %l) take a lead byte of a Chinese,
-- Japanese, Korean or Thai letter for a Latin-1 one, so a capital made from
-- a text's first byte breaks that letter into boxes. Capitals go through
-- the locale's grammar (Text.Capital, ns.Locale.grammar.Capital or Upper,
-- ns.Locale.Initial); these are the ways one was made byte by byte before
-- (#71, #79), and none may come back.
Section("no capital made from a first byte")

local BYTEWISE = {
    { "sub%(1, ?1%):upper%(", "s:sub(1, 1):upper()" },
    { "%^%%l", "gsub(\"^%l\", string.upper)" },
}
local total, found = 0, {}
local sources = assert(io.popen("find Core Capture UI Features Locales -name '*.lua' 2>/dev/null | sort"))
for file in sources:lines() do
    total = total + 1
    local n = 0
    for line in io.lines(file) do
        n = n + 1
        local code = line:gsub("%-%-.*$", "")
        for _, way in ipairs(BYTEWISE) do
            if code:find(way[1]) then found[#found + 1] = file .. ":" .. n .. " (" .. way[2] .. ")" end
        end
    end
end
sources:close()
T.Check(total >= 50, "the sources not found from " .. (os.getenv("PWD") or "?"))
Eq(table.concat(found, ", "), "", "a capital made from a first byte: use Text.Capital or ns.Locale.grammar")
