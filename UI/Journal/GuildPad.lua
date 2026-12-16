-- The Guild Diary with the pad (controller-support): the guild picker and the
-- list of guild-mates. Up and down walk the mates (the list is virtual, each
-- row found and scrolled into view as the pad lands on it); A on a mate in the
-- diary opens their page, the book turned to People. The picker above them: A
-- opens its menu, the pad's own (Pad.Menu), from the same generator as the
-- mouse's Blizzard menu. B: a mate -> the picker; the picker -> the book. Just
-- after a ribbon turn the page's title holds the box until the first D-pad
-- press (the journal scope's `held`, as Recently nearby).

local addonName, ns = ...

local L = ns.L
local Pad = ns.UI.Pad
local J = ns.UI.Journal

local function Journal() return Pad.Scope("journal") end
local function Page() return ns.UI.GuildPage end

local PROMPT = {
    title = { { "PADDUP", "PADDDOWN" }, L["Go to the guild-mates"], main = true },
    choose = { "PAD1", L["Choose"], main = true },
    open = { "PAD1", L["Open their page"], main = true },
    back = { "PAD2", L["Back to the guild-mates"] },
}

local scope = {
    layer = 20,
    parent = "journal",
    host = function() return J.journal end,
    active = function() return ns.UI.JournalShowing("guild") and Page() ~= nil end,
}

-- The pad lands on a mate: their row in view, their name the boxed words.
local function FindRow(item)
    local list = Page().list
    list:Reveal(item.index)
    local row = list:RowOf(item.index)
    item.frame = row
    item.words = row and row.label or nil
end

function scope.build(f)
    f:Group("pick", { mode = "list", down = "list" })
    f:Group("list", { mode = "list", up = "pick", reveal = FindRow })
    f:Group("title", { mode = "list" })
    local page = Page()
    if not page then return end

    local journal = Journal()
    if journal and journal.held and journal.held() then
        local spec = J.Page("guild")
        local title = spec and spec.title and spec.title()
        if title then
            f:Within("title")
            f:Add("title", { key = "title", words = title, prompt = PROMPT.title,
                enter = function() end, leave = function() end })
            return
        end
    end

    f:Add("pick", {
        key = "pick", kind = "pick", frame = page.pick, words = page.pick.label,
        enter = function() end, leave = function() end,
        press = function()
            local gen = J.Guild and J.Guild.Menu
            if gen then Pad.Menu.Open(page.pick, gen) end
        end,
    })

    local data = page.list.data or {}
    for index, row in ipairs(data) do
        local guid = row.guid
        f:Add("list", {
            key = "row:" .. tostring(guid), kind = "row", guid = guid, index = index,
            press = function() scope.Open(guid) end,
        })
    end

    if #data == 0 and f.group == "list" then f:Within("pick") end
end

-- A on a mate in the diary: their page, the book turned to People, the pad
-- following to their name. A mate not in the diary has no page, so A does
-- nothing (the legend offers none).
function scope.Open(guid)
    if not (guid and ns.Diary.IsDiary(guid)) then return end
    J.TurnTo("people")
    ns.UI.SelectPerson(guid)
    local people = Pad.Scope("people")
    local pf = people and people.focus
    if pf and Pad.Top() == people and J.selected == guid then
        pf:Remember("left", "person:" .. tostring(guid))
    end
end

function scope.back()
    local f = scope.focus
    if not f then return false end
    local at = f:Current()
    if at and at.group == "list" then
        f:EnterGroup("pick")
        return true
    end
    return false
end

-- The first D-pad press after a ribbon turn is the journal's: it lets the
-- title go. Any other time, this page's own focus.
local function Direction(key)
    return function()
        local journal = Journal()
        local fn = journal and journal.keys and journal.keys[key]
        if journal and journal.held and journal.held() and fn then
            fn(journal)
            return true
        end
        return false
    end
end

scope.keys = {
    PADDUP = Direction("PADDUP"), PADDDOWN = Direction("PADDDOWN"),
    PADDLEFT = Direction("PADDLEFT"), PADDRIGHT = Direction("PADDRIGHT"),
}

function scope.legend()
    local at = scope.focus and scope.focus:Current()
    if not at then return {} end
    if at.prompt then return { at.prompt } end
    local out = {}
    if at.kind == "pick" then
        out[1] = PROMPT.choose
    elseif at.kind == "row" and ns.Diary.IsDiary(at.guid) then
        out[1] = PROMPT.open
    end
    out[#out + 1] = PROMPT.back
    return out
end

Pad.RegisterScope("guild", scope)
