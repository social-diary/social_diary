-- The Professions page with the pad (controller-support): the character picker
-- and the ledger of trade milestones. Up and down walk the lines (the list is
-- virtual, each found and scrolled into view as the pad lands on it); A on a
-- line opens the plate it sits on (Your Diary at that level, as the mouse
-- does, Page.lua's Open). The picker above: A opens its menu, the pad's own
-- (Pad.Menu), from the same generator as the mouse's. B: a line -> the picker;
-- the picker -> the book. Just after a ribbon turn the page's title holds the
-- box until the first D-pad press (the journal scope's `held`, as Recently
-- nearby). The scope's key stays "progress", as the ribbon's does.

local addonName, ns = ...

local L = ns.L
local Pad = ns.UI.Pad
local J = ns.UI.Journal

local function Journal() return Pad.Scope("journal") end
local function Page() return ns.UI.ProgressPage end

local PROMPT = {
    title = { { "PADDUP", "PADDDOWN" }, L["Go to the milestones"], main = true },
    choose = { "PAD1", L["Choose"], main = true },
    open = { "PAD1", L["Open the plate"], main = true },
    back = { "PAD2", L["Back to the milestones"] },
}

local scope = {
    layer = 20,
    parent = "journal",
    host = function() return J.journal end,
    active = function() return ns.UI.JournalShowing("progress") and Page() ~= nil end,
}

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
        local spec = J.Page("progress")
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
            local gen = J.Progress and J.Progress.Menu
            if gen then Pad.Menu.Open(page.pick, gen) end
        end,
    })

    local data = page.list.data or {}
    for index in ipairs(data) do
        -- A on a line opens the plate it sits on, as the mouse's click does.
        f:Add("list", { key = "line:" .. index, kind = "line", index = index,
            press = function() if J.Progress and J.Progress.Open then J.Progress.Open(data[index]) end end })
    end

    if #data == 0 and f.group == "list" then f:Within("pick") end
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
    if at.kind == "pick" then out[1] = PROMPT.choose
    elseif at.kind == "line" then out[1] = PROMPT.open end
    out[#out + 1] = PROMPT.back
    return out
end

Pad.RegisterScope("progress", scope)
