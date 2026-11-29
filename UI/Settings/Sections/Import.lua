-- Settings: Import, a subpage of Memory (.claude/features/rt60-import.md,
-- "The flow"): filling the diary from Road to Sixty's save, and taking an
-- import out again. Its own page, not a block on Memory's: Memory's pane
-- is full to its foot (29 Nov 2026).
--
-- What it shows, top down:
--   ROAD TO SIXTY, and what an import brings, in small print.
--   While Road to Sixty is loaded (ns.RT60.Available()): which of its
--   characters fills this one (the kit's Choice, its menu the mouse's and
--   the pad's), "All characters" among them only while the diary is
--   shared; then Import... (Import again... where the one chosen came in
--   already), asked first (UI/Kit/Confirm.lua). While it runs, Stop in its
--   place, an ink line drawn across as it goes and what it is doing under
--   it; then what came in, from the counts. Otherwise one quiet line: Road
--   to Sixty has to be enabled for a login to import.
--   IMPORTED: each run in this diary (ns.Import.Runs("rt60"), newest
--   first), its date and what it brought, and Remove... beside it, asked
--   first. Shown whether Road to Sixty is loaded or not: taking an import
--   out never needs it.
-- Nothing can be started or removed in a fight or while an import runs.
--
-- With the pad nothing here is listed by hand: the choice and the links are
-- the kit's and Style's, found on the pane by UI/Settings/Pad.lua, and the
-- faded ones (`.unavailable`) and hidden ones are passed over. Everything
-- is made once, at the build, in the order it is laid out, so the pad's
-- keys (the section's key and a control's place) stay put; a state change
-- calls Pad.Refresh, so the pad steps off what went (the Import link, as
-- it runs, to Stop).
--
-- ns.RT60 and ns.Import are Core's (Core/Bridges/RoadToSixty/,
-- Core/Import/Store.lua), looked up when called: either may be missing (a
-- test, or a build without the bridge), which reads as "not loaded" and
-- "nothing imported".

local addonName, ns = ...

local L, Fmt = ns.L, ns.Fmt

local Style = ns.Style
local FONT = Style.FONT
local INK, ACCENT = Style.INK, Style.ACCENT
local BOOK = ns.UI.Journal.BOOK
local SettingsUI = ns.UI.Settings

local SOURCE = "rt60"
local ALL = "all"

-- The page's measures: the gap between the choice and the line under it,
-- the ink line a run draws (its track and the ink that crosses it), the
-- room kept for what the run says (two lines of small print, so nothing
-- below moves as it changes), and a run row's room. RUN_ROWS rows are made;
-- as many as the page has room for are shown (a roster of more characters
-- than that, imported "all", is rare enough; .claude/features/rt60-import.md).
local LAYOUT = {
    width = BOOK.RIGHT_W,
    choiceGap = 12,
    lineGap = 6,
    track = { height = 1, alpha = 0.18 },
    ink = { height = 2, alpha = 0.70 },
    said = 28,
    runsGap = 14,
    runGap = 8,
    removeGap = 12,
}
local RUN_ROWS = 8

local function RT60() return ns.RT60 end
local function Import() return ns.Import end

local function Available()
    local R = RT60()
    return R ~= nil and R.Available() and true or false
end

local function Running()
    local R = RT60()
    return R ~= nil and R.Running() and true or false
end

local function InFight()
    return InCombatLockdown and InCombatLockdown() and true or false
end

local function Characters()
    local R = RT60()
    return R and Available() and R.Characters() or {}
end

local function Runs()
    local I = Import()
    return I and I.Runs(SOURCE) or {}
end

local function Now() return GetServerTime() end

--------------------------------------------------------------------------
-- Words
--------------------------------------------------------------------------

local function ClassName(token)
    return token and ns.UI.Format.ClassName({ class = token }) or nil
end

-- "Testa Brightwell, level 12 Mage (1204 lines)", a character on the
-- menu and as chosen. Road to Sixty's events are its journal's lines: the
-- count tells a full copy from a thin one, without the internal word.
local function CharacterLabel(c)
    -- How much Road to Sixty wrote for a character.
    local events = ns.Plural(c.events or 0, L["%d line|%d lines##rt60 events##plural"])
    local class = ClassName(c.class)
    if class and c.level then
        -- A character on the menu: name, class, level, then the lines.
        return Fmt(L["%1$s, level %3$d %2$s (%4$s)##rt60 character"], c.name or "?", class, c.level, events)
    end
    -- The same, for an old copy without class or level.
    return Fmt(L["%1$s (%2$s)##rt60 character"], c.name or "?", events)
end

-- The menu's choices: every character, and "All characters" while shared.
local function Choices()
    local out = {}
    for _, c in ipairs(Characters()) do
        out[#out + 1] = { label = CharacterLabel(c), key = c.guid }
    end
    if ns.diaryShared and #out > 1 then
        -- The menu's choice that imports every character, each onto itself.
        out[#out + 1] = { label = L["All characters"], key = ALL }
    end
    return out
end

-- "244 people, 145 groups, 28 dungeons, 50 deaths and 38 levels."
local function CountsText(counts)
    counts = counts or {}
    local P = ns.Plural
    -- What an import brought, as a list: people, groups (Social Diary's
    -- sessions), dungeon and raid visits, deaths, levels reached.
    return Fmt(L["%1$s, %2$s, %3$s, %4$s and %5$s.##import counts"],
        P(counts.people or 0, L["%d person|%d people##plural"]),
        P(counts.sessions or 0, L["%d group|%d groups##plural"]),
        P(counts.visits or 0, L["%d dungeon|%d dungeons##plural"]),
        P(counts.deaths or 0, L["%d death|%d deaths##plural"]),
        P(counts.levels or 0, L["%d level|%d levels##plural"]))
end

-- A run's source, by name: the run's own, else Road to Sixty's, else a
-- plain word for it.
local function RunName(run)
    if run.fromName then return run.fromName end
    for _, c in ipairs(Characters()) do
        if c.guid == run.from then return c.name end
    end
    -- (a run whose character has no name kept)
    return L["Road to Sixty"]
end

-- One of the user's own characters, by GUID, for a run that filled
-- another character than this one.
local function OwnName(guid)
    local own = ns.OwnCharacters and ns.OwnCharacters()
    local o = own and own[guid]
    if o and o.first then return o.first end
    return ns.Characters.FullName(guid) or "?"
end

local function RunText(run)
    local day = ns.UI.Format.DayMonth(run.at or Now(), Now())
    if run.me and run.me ~= run.from and run.me ~= ns.ownGUID then
        -- A run that filled another of your characters (shared diary): from
        -- whom, into whom, on which day.
        return Fmt(L["Imported from %1$s into %2$s on %3$s"], RunName(run), OwnName(run.me), day)
    end
    return Fmt(L["Imported from %1$s on %2$s"], RunName(run), day)
end

-- What Road to Sixty's run says it is doing, by its stage; a stage it
-- names that is not here reads as the first.
local STAGES = {
    read = L["Reading Road to Sixty’s pages…"],
    -- (built off to the side: nothing is in the diary yet)
    convert = L["Turning them into the diary’s pages…"],
    -- (the one swap at the end)
    commit = L["Writing them in…"],
}

-- Why a run did not happen or stopped, by RT60.Start's reason: what
-- happened, then what to do where there is something.
local FAILED = {
    -- Refused at the start (a fight during the run only pauses it: see
    -- the progress line).
    combat = L["Not during a fight. Try again after it."],
    -- "All characters" asked without the shared diary.
    notShared = L["Every character at once needs the shared diary. Choose one character instead."],
    running = L["Another import is under way. Try again when it is done."],
    -- Stop.
    cancelled = L["Stopped. Nothing was imported."],
    -- Road to Sixty went missing between the choice and the run.
    unavailable = L["Road to Sixty is not loaded, so nothing was imported."],
    -- Road to Sixty's save is in a newer layout than the importer reads.
    newer = L["Road to Sixty’s pages are too new to read, so nothing was imported. Try updating Social Diary."],
}
local FAILED_OTHER = L["Something went wrong, and nothing was imported."]

--------------------------------------------------------------------------
-- The page
--------------------------------------------------------------------------

local ui = {}         -- the pane's parts, made once in Build
local chosen          -- the source chosen: a GUID, or ALL
local said            -- what the last run said: done or failed, until the next
local progress        -- { fraction, stage } while a run of ours goes

-- The source chosen, still among the choices: else this character, else
-- the first.
local function Chosen(choices)
    local first, current
    for _, choice in ipairs(choices) do
        if choice.key == chosen then return chosen end
        first = first or choice.key
    end
    for _, c in ipairs(Characters()) do
        if c.current then current = c.guid end
    end
    chosen = current or first
    return chosen
end

-- The run in this diary from the source chosen, if there is one ("all":
-- any run).
local function ChosenRun()
    for _, run in ipairs(Runs()) do
        if chosen == ALL or run.from == chosen then return run end
    end
end

local function SetLinkAvailable(link, available)
    link.unavailable = not available
    link:SetAlpha(available and 1 or 0.45)
end

local function PadRefresh()
    local Pad = ns.UI.Pad
    if Pad and Pad.Input and Pad.Input.Active() then Pad.Refresh() end
end

-- The page as it stands, again, then the pad.
local function Changed()
    SettingsUI.Refresh()
    PadRefresh()
end

-- The run's three ways out.
local Callbacks = {
    progress = function(fraction, stage)
        progress = { fraction = fraction or 0, stage = stage }
        if ui.Progress then ui.Progress() end
    end,
    done = function(counts)
        progress = nil
        -- "Imported 244 people, 145 groups, ... and 38 levels." (the
        -- counts end on their own full stop)
        said = Fmt(L["Imported %s##import done"], CountsText(counts))
        -- Records Store dropped to keep a list within its cap: a sentence
        -- after, so the second line of the room kept for what was said.
        local capped = counts and tonumber(counts.capped) or 0
        if capped > 0 then
            -- A sentence of its own after the done summary: route items
            -- (deaths, duels, levels...) Import.Commit left out to keep a
            -- list of Your Diary's within its cap.
            said = said .. " " .. ns.Plural(capped, L["%d moment of your road did not fit and was left out.|%d moments of your road did not fit and were left out.##import capped##plural"])
        end
        Style.PlaySound("pageTurn")
        Changed()
    end,
    failed = function(reason)
        progress = nil
        said = FAILED[reason] or FAILED_OTHER
        Changed()
    end,
}

local function Start()
    local R = RT60()
    if not R or Running() or InFight() or not chosen then return end
    said, progress = nil, { fraction = 0 }
    R.Start(chosen, Callbacks)
    Changed()
end

-- The question before an import: what comes in, and that it fills the
-- time before the diary began.
local function AskImport()
    if not chosen or Running() or InFight() then return end
    local name
    for _, c in ipairs(Characters()) do
        if c.guid == chosen then name = c.name end
    end
    local again = ChosenRun() ~= nil
    local text
    if chosen == ALL then
        -- "All characters": each fills itself. Only what Social Diary did
        -- not write itself comes in (before it began, or where a character
        -- chosen from another has nothing of its own); the people are
        -- kept, nobody is added.
        text = L["Import every character Road to Sixty kept?\n\nEach one gets its own pages back: the people you grouped with, your groups and dungeons, deaths, duels, levels and the road you took. Only what Social Diary did not write itself comes in. Nobody is added to your diary."]
    elseif again then
        -- Import again: taken out and rebuilt, never doubled.
        text = Fmt(L["Import %s again?\n\nWhat came in last time is taken out and read afresh from Road to Sixty, so nothing is counted twice."], name or "?")
    else
        -- One character, onto the one being played.
        text = Fmt(L["Import %s from Road to Sixty?\n\nThe people you grouped with, your groups and dungeons, deaths, duels, levels and the road you took come in. Only what Social Diary did not write itself is filled. Nobody is added to your diary."], name or "?")
    end
    ns.UI.Dialog.Confirm(text, Start, L["Import"])
end

local function AskRemove(run)
    if Running() or InFight() then return end
    local journeyId = run.journeyId
    -- What goes (Import.Remove takes the people's summaries and merged
    -- details back too, and the cards changed or written on imported
    -- items, as Memory's road delete says it), what stays.
    ns.UI.Dialog.Confirm(Fmt(L["Remove what was imported from %s?\n\nEverything it brought goes: the people it kept, the groups, dungeons, deaths, levels and road, with every card you changed or wrote on them. What Social Diary wrote itself stays, and so does your diary."],
        RunName(run)), function()
        local I = Import()
        if I then I.Remove(journeyId) end
        said = nil
        Changed()
    end, L["Remove"])   -- (the button repeats the link's verb)
end

local function Build(pane, c)
    local page = SettingsUI.page
    local W = LAYOUT.width

    -- The heading is the addon's name; under it, what an import brings.
    c:Heading(L["Road to Sixty"])
    c:Hint(L["If you played with Road to Sixty before Social Diary, its pages can fill in that time: the people you grouped with, your groups and dungeons, deaths, duels, levels and the road you took. Nobody is added to your diary."])

    -- Road to Sixty not loaded: one quiet line, where the choice would be.
    ui.quiet = Style.Text(pane, FONT.faded)
    ui.quiet:SetWidth(W)
    -- (an addon enabled in the AddOns list loads at the next reload)
    ui.quiet:SetText(L["Road to Sixty is not loaded. Enable it in the AddOns list and reload to import from it."])
    ui.quiet:SetPoint("TOPLEFT", pane, "TOPLEFT", c.x, c.y)
    local quietY = c.y

    -- The source: the kit's choice (its row is the pad's "choice").
    -- The sentence left of the character chosen; then the menu's title.
    ui.choice = c:Choice(L["Fill this character from"], Choices, function() return chosen end,
        function(key)
            chosen, said = key, nil
            Changed()
        end,
        L["Road to Sixty’s characters"])
    page.controls[#page.controls + 1] = ui.choice
    c.y = c.y - LAYOUT.choiceGap + 6

    local top = c.y
    ui.import = Style.Link(pane, FONT.body, function(self)
        if self.unavailable then return end
        AskImport()
    end)
    ui.import:SetPoint("TOPLEFT", pane, "TOPLEFT", c.x, top)
    ui.import.group = ui.choice.group

    -- While it runs, Stop where Import was (made after it: the pad steps
    -- from one to the other as they trade places).
    ui.stop = Style.Link(pane, FONT.body, function()
        local R = RT60()
        if R and Running() then R.Cancel() end
    end)
    ui.stop:SetText(L["Stop"])
    ui.stop:SetPoint("TOPLEFT", pane, "TOPLEFT", c.x, top)
    ui.stop.group = ui.choice.group

    -- The ink line a run draws across the column, under the link.
    local lineY = top - 18 - LAYOUT.lineGap
    ui.track = pane:CreateTexture(nil, "ARTWORK")
    ui.track:SetSize(W, LAYOUT.track.height)
    ui.track:SetPoint("TOPLEFT", pane, "TOPLEFT", c.x, lineY)
    ui.track:SetColorTexture(INK[1], INK[2], INK[3], LAYOUT.track.alpha)
    ui.ink = pane:CreateTexture(nil, "OVERLAY")
    ui.ink:SetHeight(LAYOUT.ink.height)
    ui.ink:SetPoint("LEFT", ui.track, "LEFT", 0, 0)
    ui.ink:SetColorTexture(INK[1], INK[2], INK[3], LAYOUT.ink.alpha)

    -- What the run is doing, or did.
    ui.said = Style.Text(pane, FONT.small)
    ui.said:SetWidth(W)
    ui.said:SetPoint("TOPLEFT", pane, "TOPLEFT", c.x, lineY - LAYOUT.lineGap)
    local afterSaid = lineY - LAYOUT.lineGap - LAYOUT.said

    -- The runs: a heading and a row each, placed in Refresh (they move up
    -- when the choice is not shown).
    ui.runsHeading = Style.Text(pane, FONT.heading)
    -- (written in sentence case, uppercased here, as the kit's headings)
    ui.runsHeading:SetText(Style.Upper(L["Imported"]))
    ui.runsRule = pane:CreateTexture(nil, "ARTWORK")
    ui.runsRule:SetHeight(1)
    ui.runsRule:SetPoint("LEFT", ui.runsHeading, "RIGHT", 8, 0)
    ui.runsRule:SetColorTexture(INK[1], INK[2], INK[3], 0.25)
    ui.runsHeading.rule = ui.runsRule

    ui.rows = {}
    for i = 1, RUN_ROWS do
        local row = CreateFrame("Frame", nil, pane)
        row:SetWidth(W)
        row.text = Style.Text(row, FONT.body)
        row.text:SetPoint("TOPLEFT")
        row.counts = Style.Text(row, FONT.small)
        row.counts:SetPoint("TOPLEFT", row.text, "BOTTOMLEFT", 0, -2)
        row.remove = Style.Link(row, FONT.body, function(self)
            if self.unavailable or not row.run then return end
            AskRemove(row.run)
        end)
        row.remove:SetText(L["Remove..."])
        row.remove:SetColor(ACCENT[1], ACCENT[2], ACCENT[3])
        row.remove:SetPoint("TOPRIGHT", row, "TOPRIGHT", 0, 1)
        row.remove.group = ui.runsHeading
        row:Hide()
        ui.rows[i] = row
    end

    -- The run's line and what it says, on their own (the run's progress
    -- comes many times a second while the page is open).
    function ui.Progress()
        local running = Running()
        ui.track:SetShown(running)
        ui.ink:SetShown(running and progress ~= nil)
        if running then
            local fraction = progress and math.max(0, math.min(1, progress.fraction or 0)) or 0
            ui.ink:SetWidth(math.max(1, W * fraction))
            local stage = progress and STAGES[progress.stage] or STAGES.read
            -- (a fight pauses the run, Core's Run.lua, and it carries on after)
            if InFight() then stage = L["Waiting for the fight to end…"] end
            -- "Reading Road to Sixty’s pages… 42%": what it is doing, how far.
            ui.said:SetText(progress and Fmt(L["%1$s %2$d%%##import progress"], stage, math.floor(fraction * 100 + 0.5))
                -- (an import started elsewhere: no progress to show)
                or L["An import is under way…"])
        else
            ui.said:SetText(said or "")
        end
    end

    -- Everything, as it stands: Road to Sixty loaded or not, a run going,
    -- a fight, the runs in this diary.
    function ui.Refresh()
        local available = Available()
        local running, fight = Running(), InFight()
        local choices = available and Choices() or {}
        local any = #choices > 0
        if any then Chosen(choices) else chosen = nil end

        ui.quiet:SetShown(not any)
        if not available then
            ui.quiet:SetText(L["Road to Sixty is not loaded. Enable it in the AddOns list and reload to import from it."])
        else
            ui.quiet:SetText(L["Road to Sixty has no characters to import yet."])
        end

        ui.choice:SetShown(any)
        ui.choice:SetAvailable(any and not running and not fight)
        ui.choice:Refresh()   -- (the page refreshed it before the one chosen was settled)
        -- The one chosen by name alone; the menu keeps the whole label
        -- (class, level, lines). Whole, an 18-letter name came to some 55
        -- letters and squeezed the sentence on its left to a wrap past its
        -- row (the kit's Choice gives the sentence what is left).
        if any and chosen ~= ALL then
            for _, ch in ipairs(Characters()) do
                if ch.guid == chosen and ch.name then
                    ui.choice.choice:SetText(ch.name)
                    ui.choice.label:SetWidth(math.max(40, W - ui.choice.choice:GetWidth() - 12))
                end
            end
        end

        -- (Import again... where the one chosen came in already)
        ui.import:SetText(ChosenRun() and L["Import again..."] or L["Import..."])
        ui.import:SetShown(any and not running)
        SetLinkAvailable(ui.import, any and not running and not fight)
        ui.stop:SetShown(running)
        ui.said:SetShown(any or running)
        ui.Progress()

        -- The runs, under what is shown above them.
        local y = (any or running) and afterSaid or (quietY - ui.quiet:GetStringHeight() - 8)
        local runs = Runs()
        ui.runsHeading:SetShown(#runs > 0)
        ui.runsRule:SetShown(#runs > 0)
        if #runs > 0 then
            y = y - LAYOUT.runsGap
            ui.runsHeading:ClearAllPoints()
            ui.runsHeading:SetPoint("TOPLEFT", pane, "TOPLEFT", c.x, y)
            ui.runsRule:SetWidth(math.max(0, W - ui.runsHeading:GetStringWidth() - 8))
            y = y - 14 - 8
        end
        local floor = -BOOK.RIGHT_H
        for i, row in ipairs(ui.rows) do
            local run = runs[i]
            row.run = run
            if run then
                row.text:SetWidth(W - row.remove:GetWidth() - LAYOUT.removeGap)
                row.text:SetText(RunText(run))
                row.counts:SetWidth(W - row.remove:GetWidth() - LAYOUT.removeGap)
                row.counts:SetText(CountsText(run.counts))
                local height = row.text:GetStringHeight() + 2 + row.counts:GetStringHeight()
                row:SetHeight(height)
                -- (as many as the page has room for)
                if y - height < floor then run = nil end
                if run then
                    row:ClearAllPoints()
                    row:SetPoint("TOPLEFT", pane, "TOPLEFT", c.x, y)
                    y = y - height - LAYOUT.runGap
                end
            end
            row:SetShown(run ~= nil)
            SetLinkAvailable(row.remove, run ~= nil and not running and not fight)
        end
    end

    page.controls[#page.controls + 1] = ui
    ui.Refresh()
end

-- An import made or taken out (Core/Import/Store.lua), a fight begun or
-- over: the page, if it is open.
local function Again()
    if ns.UI.JournalShowing("settings") then Changed() end
end
ns.On("SD_IMPORT_CHANGED", Again)
ns.On("PLAYER_REGEN_DISABLED", Again)
ns.On("PLAYER_REGEN_ENABLED", Again)

-- The subpage, under Memory.
SettingsUI.RegisterSection("import", { order = 52, label = L["Import"], parent = "memory",
    build = Build })
