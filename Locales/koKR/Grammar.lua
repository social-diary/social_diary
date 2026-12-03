-- Korean: the grammar the templates cannot carry.
local addonName, ns = ...
-- Offered on every client, by its own name (Settings, Language).
ns.Locale.Offer("koKR", "한국어")
if not ns.Locale.Is("koKR") then return end

local G = ns.Locale.grammar

-- Korean has one plural form (CLDR "other"): every form shows the count.
G.PluralForm = function(n) return 1 end
G.PLURAL_FORMS = 1

-- Upper and Capital stay the English ones: Hangul has no case, and they
-- touch ASCII letters only, so a Latin name in a Korean line keeps its own.

--------------------------------------------------------------------------
-- Particles. A Korean particle takes its form from the sound the word
-- before it ends in: "브람을" but "토라를", "브람과" but "토라와". A name,
-- a zone, a creature or a count arrives as a value, so the words write
-- both forms in a mark and the last pass (Agree) picks one:
--
--   ["Met %s"] = "%s<와/과> 처음 만났다"
--
-- A mark is a known pair (PAIRS, either order) straight after the word it
-- follows; colour codes, a link's end and closing quotes between them are
-- looked through. Where the sound is not known (a Latin name, a symbol)
-- both forms are written the way Korean text does: "을(를)", "(으)로".
-- "으로/로" takes "로" after ㄹ too ("서울로").

-- The form after a final consonant, and the one after a vowel.
local PAIRS = {
    ["은"] = "는", ["이"] = "가", ["을"] = "를", ["과"] = "와", ["으로"] = "로",
    ["이나"] = "나", ["이랑"] = "랑", ["아"] = "야", ["이야"] = "야", ["이여"] = "여",
    ["이에요"] = "예요", ["이다"] = "다", ["이었다"] = "였다", ["이라"] = "라",
    ["이라고"] = "라고", ["이라는"] = "라는", ["이며"] = "며", ["이고"] = "고",
    ["이든"] = "든", ["이면"] = "면", ["이지만"] = "지만", ["이었고"] = "였고",
    ["이던"] = "던", ["이었던"] = "였던",
}

-- What a digit is read ending in: 일 이 삼 사 오 육 칠 팔 구, 영.
local DIGIT = { ["0"] = "c", ["1"] = "l", ["2"] = "v", ["3"] = "c", ["4"] = "v", ["5"] = "v",
    ["6"] = "c", ["7"] = "l", ["8"] = "l", ["9"] = "v" }

-- Closing marks a particle is written after, though it follows the word
-- inside them.
local CLOSERS = { ")", "]", "'", "\"", "\226\128\157", "\226\128\153", "\227\128\141", "\227\128\143",
    "\227\128\139", "\227\128\137" } -- ” ’ 」 』 》 〉

-- How `text` ends: "c" a consonant, "l" the consonant ㄹ, "v" a vowel, nil
-- not known.
local function Ending(text)
    local again = true
    while again do
        again = false
        local cut = text:gsub("|[rh]$", "")
        if cut ~= text then text, again = cut, true end
        for _, closer in ipairs(CLOSERS) do
            if text:sub(-#closer) == closer then text, again = text:sub(1, -#closer - 1), true end
        end
    end
    -- A number: by its last digit, or by the round word its zeros make
    -- (십, 백, 천, 만).
    local digits = text:match("(%d+)$")
    if digits then
        local zeros = #(digits:match("(0*)$"))
        if zeros == 0 or zeros == #digits then return DIGIT[digits:sub(-1)] end
        return "c"
    end
    -- A Hangul syllable, U+AC00 to U+D7A3: three bytes.
    local a, b, c = text:byte(-3, -1)
    if a and a >= 0xEA and a <= 0xED and b and b >= 0x80 and c and c >= 0x80 then
        local code = (a - 0xE0) * 4096 + (b - 0x80) * 64 + (c - 0x80)
        if code >= 0xAC00 and code <= 0xD7A3 then
            local final = (code - 0xAC00) % 28
            if final == 0 then return "v" end
            if final == 8 then return "l" end
            return "c"
        end
    end
    return nil
end

-- The particle (`after` a consonant, `vowel` after a vowel) for `text`.
local function Particle(text, after, vowel)
    local ending = Ending(text or "")
    if ending == "v" then return vowel end
    if ending == "l" and after == "으로" then return vowel end
    if ending then return after end
    -- Not known: both, as Korean text writes it.
    if after:sub(-#vowel) == vowel then return "(" .. after:sub(1, #after - #vowel) .. ")" .. vowel end
    return after .. "(" .. vowel .. ")"
end
G.Particle = Particle

G.Agree = function(text)
    if not text:find("<", 1, true) then return text end
    local out, from = {}, 1
    while true do
        local s, e, a, b = text:find("<([^<>/:|]+)/([^<>/:|]+)>", from)
        if not s then break end
        out[#out + 1] = text:sub(from, s - 1)
        local after, vowel
        if PAIRS[a] == b then after, vowel = a, b elseif PAIRS[b] == a then after, vowel = b, a end
        local head = table.concat(out)
        -- 너 and 나 take 가 as 네가, 내가, never "너가".
        local short = after == "이" and (head:match("^너$") or head:match("[^\128-\255]너$")) and "너"
            or after == "이" and (head:match("^나$") or head:match("[^\128-\255]나$")) and "나"
        if short then
            out = { head:sub(1, #head - 3) .. (short == "너" and "네" or "내") .. "가" }
        elseif after then
            out[#out + 1] = Particle(head, after, vowel)
        else
            out[#out + 1] = text:sub(s, e)   -- not a particle: as it stands
        end
        from = e + 1
    end
    out[#out + 1] = text:sub(from)
    return table.concat(out)
end

--------------------------------------------------------------------------
-- Numbers and dates.

-- "25번째": every ordinal is the figure and 번째, whatever it counts.
G.Ordinal = function(n, context) return n .. "번째" end

-- A date's day is the figure (the date's words carry 일: "11월 14일").
G.Day = function(n) return tostring(n) end

-- "3.2"
G.DECIMAL = "."

--------------------------------------------------------------------------
-- Names.

-- No articles; a creature goes by its bare name, and the Witnesses
-- "Article" choice is hidden.
G.NO_ARTICLE = true
G.KillerName = function(k) return k.name end

-- Every name takes its own particle: "멀고어에서와 듀로타에서". One phrase
-- round the list would read better ("멀고어와 듀로타에서"), but the
-- timeline's two-place headline (UI/Words/Timeline.lua, Places) puts the
-- first name through ZoneIn and leaves the second bare, which only an
-- English word order survives ("멀고어에서와 듀로타").
G.EACH_PLACE = true

-- "브람의": the keepsake's owner and "%s's story" (whose words are then
-- "%s 이야기", the 의 already here).
G.Genitive = function(name) return name .. "의" end

-- More than one of a name, an item after a count: unchanged.
G.Plural = function(name) return name end
G.ItemWord = function(n, item) return item end

-- A sort label: no case to change.
G.PeopleSortLabel = function(label) return label end

-- The reader's braced words, for another character's name in a shared
-- diary (voices/koKR.md): 너 with its particle, which then turns on the
-- name ("{네가} 죽었다" -> "브람이 죽었다"). Format.You fills them before
-- the template is filled, and sometimes with no filling after, so each
-- picks its particle here rather than leaving a mark for Agree.
local function With(after, vowel)
    return function(name) return name .. Particle(name, after, vowel) end
end
local function Plus(tail)
    return function(name) return name .. tail end
end
G.YOU_FOR = {
    ["너"] = "%s", ["너는"] = With("은", "는"), ["네가"] = With("이", "가"), ["너를"] = With("을", "를"),
    ["너와"] = With("과", "와"), ["너랑"] = With("이랑", "랑"), ["너의"] = Plus("의"), ["네"] = Plus("의"),
    ["너에게"] = Plus("에게"), ["너한테"] = Plus("한테"), ["너도"] = Plus("도"), ["너만"] = Plus("만"),
    ["너희"] = function(name) return name .. Particle(name, "과", "와") .. " 상대" end,
    ["너희는"] = function(name) return name .. Particle(name, "과", "와") .. " 상대는" end,
    ["너희가"] = function(name) return name .. Particle(name, "과", "와") .. " 상대가" end,
}

--------------------------------------------------------------------------
-- Places. The client's name, then its particle: the phrase stands where
-- the English puts "in The Barrens". "Through" is "경유", not "…을 지나":
-- two of them stand in one headline, joined by 와/과.
G.PLACE = {
    ["in"] = "%s에서", to = "%s<으로/로>", from = "%s에서", into = "%s 안으로",
    through = "%s 경유", near = "%s 근처에서", at = "%s에서", around = "%s 주변에서",
    round = "%s 일대에서",
}

--------------------------------------------------------------------------
-- A first found card's heading (Features/Firsts/Text.lua): "첫 가방!",
-- "첫 가방과 녹색 아이템!". 아이템 once, at the end, as the English says
-- "item"; `short` leaves it out for a narrow margin.
local FIRSTS = { bag = "가방", shoulder = "어깨 방어구", uncommon = "녹색", rare = "파란색", epic = "보라색" }
local QUALITY = { uncommon = true, rare = true, epic = true }
G.FirstsHeading = function(list, short)
    local words = {}
    for i, kind in ipairs(list) do
        local word = FIRSTS[kind] or "발견"
        if QUALITY[kind] and not short and i == #list then word = word .. " 아이템" end
        words[#words + 1] = word
    end
    local text = words[1]
    if #words > 1 then
        local head = table.concat(words, ", ", 1, #words - 1)
        text = head .. Particle(head, "과", "와") .. " " .. words[#words]
    end
    return "첫 " .. text .. "!"
end
