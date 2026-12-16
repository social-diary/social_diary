-- Your Diary's character picker (Path A, DAT-1): the page can show any of
-- the user's characters' roads, not only the one logged in.
--
-- Everything the Your Diary page reads routes through YourDiary.ViewingGUID()
-- in place of ns.ownGUID (UI/Journey/Page.lua, Left.lua, Layouts.lua,
-- Caption.lua, Choose.lua, Plate/Marks.lua). Nothing is picked by default, so
-- ViewingGUID() reads as the logged-in character and the page is exactly as
-- it was until the player chooses another (SetViewing). A pick lasts while
-- the book stays open and is cleared when it opens again (ShowJournal).
--
-- Only characters with a road in the diary in use are offered: with a shared
-- diary that is every character who has written one; with a per-character
-- diary it is only this one, so the picker has nothing else to offer and the
-- page stays the logged-in character's, as before.
--
-- This file is the data side of the picker; the control that drives it is
-- the character's name on Your Diary's header (UI/Journey/Page.lua).

local addonName, ns = ...

local YourDiary = ns.UI.YourDiary

-- The character whose road the page shows, or nil for the one logged in.
YourDiary.viewing = nil

-- Whether `guid` is one of the user's own and has a road in the diary in use.
local function Viewable(guid)
    if type(guid) ~= "string" then return false end
    local own = ns.OwnCharacters()
    if not (own and own[guid]) then return false end
    local journey = ns.db and ns.db.journey
    return type(journey) == "table" and journey[guid] ~= nil
end
YourDiary.CanView = Viewable

-- The class token ("DRUID") of one of the user's characters: the live one
-- for whoever is logged in, then what login stored in account.own
-- (DB.lua's TouchOwnCharacter), then a record of them seen by another of the
-- user's characters. nil until one of those knows it.
local function ClassToken(guid)
    if guid == ns.ownGUID then
        local _, token = UnitClass("player")
        if token and token ~= "" then return token end
    end
    local own = ns.OwnCharacters()
    local rec = own and own[guid]
    if rec and rec.class then return rec.class end
    local ok, record = pcall(ns.Characters.Get, guid)
    if ok and type(record) == "table" and record.class then return record.class end
    return nil
end
YourDiary.ClassToken = ClassToken

-- "|cffRRGGBB" for a class token, or nil where it is unknown.
local function ClassColour(token)
    local c = token and RAID_CLASS_COLORS and RAID_CLASS_COLORS[token]
    if not c then return nil end
    if c.GenerateHexColor then return "|c" .. c:GenerateHexColor() end
    return ("|cff%02x%02x%02x"):format((c.r or 1) * 255, (c.g or 1) * 255, (c.b or 1) * 255)
end

-- Whose road the page shows: the pick if it still stands, else the logged-in
-- character. Every reader on Your Diary asks this in place of ns.ownGUID.
function YourDiary.ViewingGUID()
    local pick = YourDiary.viewing
    if pick and pick ~= ns.ownGUID and Viewable(pick) then return pick end
    return ns.ownGUID
end

-- Whether the page is showing a character other than the one logged in.
function YourDiary.ViewingAlt()
    local pick = YourDiary.viewing
    return pick ~= nil and pick ~= ns.ownGUID and Viewable(pick)
end

-- Clears the pick: the page shows the logged-in character again. Called as
-- the book opens, so each opening starts on the current character.
function YourDiary.ResetViewing()
    YourDiary.viewing = nil
end

-- Shows `guid`'s road (nil, or the logged-in GUID, for the current one); the
-- page is refreshed where it is open. Returns true if the pick took.
function YourDiary.SetViewing(guid)
    guid = ns.SafeGUID(guid)
    if guid == ns.ownGUID then guid = nil end
    if guid ~= nil and not Viewable(guid) then return false end
    YourDiary.viewing = guid
    if ns.UI.JournalShowing and ns.UI.JournalShowing("journey") then
        ns.UI.RefreshJourneyPage(true)
    end
    return true
end

-- The characters the picker offers: the logged-in one first, then the others
-- with a road in the diary, each { guid, name, class, level, current }.
function YourDiary.Characters()
    local own = ns.OwnCharacters() or {}
    local journey = (ns.db and ns.db.journey) or {}
    local list = {}
    for guid, rec in pairs(own) do
        if guid == ns.ownGUID or journey[guid] ~= nil then
            local name = ns.JoinName(rec.first, rec.surname)
            if name == nil or name == "" then name = rec.first or guid end
            list[#list + 1] = { guid = guid, name = name, class = ClassToken(guid),
                level = rec.level, current = guid == ns.ownGUID }
        end
    end
    table.sort(list, function(a, b)
        if a.current ~= b.current then return a.current end
        if (a.level or 0) ~= (b.level or 0) then return (a.level or 0) > (b.level or 0) end
        return a.name < b.name
    end)
    return list
end

-- Whether there is more than one character to choose between: the picker
-- only shows itself then (a single-character diary has nothing to pick).
function YourDiary.MultiChar()
    return #YourDiary.Characters() > 1
end

-- A context-menu generator (MenuUtil's, and the pad's own Pad.Menu, run the
-- same one): the characters to show, each class-coloured, the current pick
-- ticked. Picking one calls SetViewing.
function YourDiary.CharacterMenu(_, root)
    root:CreateTitle(ns.L["Whose diary to show"])
    for _, c in ipairs(YourDiary.Characters()) do
        local guid = c.guid
        local colour = ClassColour(ClassToken(guid))
        local label = colour and (colour .. c.name .. "|r") or c.name
        root:CreateRadio(label, function() return YourDiary.ViewingGUID() == guid end,
            function() YourDiary.SetViewing(guid) end)
    end
end

-- Opens the character menu on `owner` (the header's name button). The mouse's
-- menu; the pad reaches the picker its own way (a later slice).
function YourDiary.OpenCharacterMenu(owner)
    if MenuUtil and MenuUtil.CreateContextMenu then
        MenuUtil.CreateContextMenu(owner, YourDiary.CharacterMenu)
    end
end

