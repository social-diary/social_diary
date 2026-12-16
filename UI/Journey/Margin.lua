-- A plate's margin in Your Diary (JRN-22): a person's strip (NewNote), the
-- registry every other kind of note joins (ns.UI.JourneyMargin.Register,
-- its spec below, and the core's people), the pools made for them
-- (EnsurePools), the margin's items in their order (MarginOrder), and how
-- they are laid: written (MarginNote), shared out along a row (Columns,
-- Rows, ROW), laid down the boxes with their leaders (LayNotes), rolled
-- back (Mark, Undo), and quoted notes kept shorter before anything is left
-- off (WriteMargin, QUOTES), and what was left off kept (LeftOff).
-- `quoteMost` is this file's alone.
--
-- The module and its siblings: UI/Journey/Look.lua.

local addonName, ns = ...

local L = ns.L

local Text = ns.UI.JourneyText
local Plate = ns.UI.JourneyPlate
local YourDiary = ns.UI.YourDiary

local CAPTION, STRIPS = YourDiary.CAPTION, YourDiary.STRIPS
local ToPerson = YourDiary.ToPerson
local Handout, LeaderMark, Leader = YourDiary.Handout, YourDiary.LeaderMark, YourDiary.Leader
local NoteGuid, Named, Rival, Tier = YourDiary.NoteGuid, YourDiary.Named, YourDiary.Rival, YourDiary.Tier

-- Blood on a fight's strip (20 Nov 2026, the user: "blood splats on that
-- card, like the witness card"): the witness card's dried blood (UI/Ink/
-- Blood.lua, one look), on every strip that tells a fight, a stranger's or
-- a diary person's, as the mark it leads to is the fight's (Plate.PRIORITY).
-- How much, by how it ended, as BLOOD.amount names it: a fight lost the
-- witness's "watched" (a thumb's print, a run, a drip: your blood), a fight
-- won its "saw" (a small stain and a few drops: theirs, and you walked on).
-- Seeded by the strip's own seed, so it lies the same at every drawing; at
-- whichever right corner (the tape is at the left) lies further from where
-- its leader leaves the strip, so the pencil never runs through it.
local FIGHT_BLOOD = { lost = "watched", won = "saw" }

-- A margin note: a paper strip taped beside the plate, a name in the
-- diary's hand that opens their page and what happened under it.
local function NewNote()
    local page = YourDiary.page
    local hooks = {}
    local strip = ns.UI.PaperStrip(page.right, hooks)
    local stain = {}
    local function Make()
        local t = strip:CreateTexture(nil, "BORDER", nil, 1)
        if t.SetSnapToPixelGrid then
            t:SetSnapToPixelGrid(false)
            t:SetTexelSnappingBias(0)
        end
        return t
    end
    -- After the slip is laid (UI/Paper/Strip.lua's `draw`): its writing is
    -- strip.inkBoxes, as laid. strip.fightBlood says what was spilt (the
    -- tests), nil without a fight.
    function hooks.draw(self, _, w, h)
        local fight = self.note and self.note.fight
        local B = ns.UI.Blood
        local amount = fight and B.BLOOD.amount[FIGHT_BLOOD[fight.outcome] or ""]
        local corner
        if amount and fight.g and fight.plate then
            local at = LeaderMark(fight.g, self, fight.plate)
            if at then
                local sx, sy = self:Nearest(at[1], at[2])
                local c = self:Focus().corners
                local function D(p) return (p[1] - sx) ^ 2 + (p[2] - sy) ^ 2 end
                corner = D(c[3]) >= D(c[2]) and "br" or "tr"
            end
        end
        self.fightBlood = B.Draw(self, stain, Make, amount, w, h, self.inkBoxes or {}, (fight and fight.key) or "fight",
            corner)
    end
    -- Above the plates and the leaders: a strip lies on the page over the
    -- start of its leader, and takes the mouse before anything under it.
    strip:SetFrameLevel(page.right:GetFrameLevel() + STRIPS.level)
    return strip
end

--------------------------------------------------------------------------
-- The margin's kinds (JourneyMargin.Register)
--------------------------------------------------------------------------

-- What a plate's margin holds, in the order it is given room (MarginOrder):
-- the people who did something with you, then the features' cards by how
-- much they matter, then the people only seen, then filler (the order is
-- the user's, case by case). The people are the diary's own and placed
-- here; every other kind of note (a card, a slip) registers itself, so a
-- feature's file (Features/<Name>/, loaded after UI/) puts its note in
-- every plate's margin without this file knowing of it
-- (.claude/registry-refactor.md, phase 4). Each registration's comment
-- says why it stands where it does.
--
-- Each kind is laid as the people's strips are (LayNotes): from its own
-- pool, down the boxes, a leader from it to its mark, left off where it
-- has no room (and everything after it), then laid again by its marks'
-- heights; and the caption's words told what it showed, so whatever had
-- no room is said there instead (Text.PlateCaption's `said`).
--
-- `spec` (JourneyMargin.Register(kind, spec)), `kind` the name its items
-- carry (it.kind, plate.margin's; never "person"):
--   order    its place in the margin: lowest first, and first left off
--            last. The people who did something with you stand at
--            PEOPLE.close (10) and those only seen at PEOPLE.seen (80);
--            at equal numbers the people go first, then the kinds in the
--            order they registered. A kind registered from
--            Features/<Name>/ says its number there. Leave gaps.
--   item     function(plate) → one item or nil; or
--   items    function(plate) → a list of them (a card each item).
--            An item is { top, x, ... }: `top` its mark's height on the
--            page (the column is laid again in that order, so leaders do
--            not cross), `x` where across the page its leader likeliest
--            goes (for a row of notes under the plate), and its own fields
--            (it.killer, it.hunt, ...: the tests read them). `kind` and
--            `rank` (its place in the order) are set here.
--            One card a page (3 Dec 2026, the user: "keep the mark, but
--            limit to one card"): a moment two plates of a page both show
--            is marked on both and noted by one (UI/Journey/Caption.lua's
--            Noted). The plate keeps the other's out of what a note is
--            chosen from: plate.people (the people's strips), a mark's
--            kept list (Plate.RegisterMark's `keep`, and its `choose`),
--            and a death cross says `elsewhere` (Plate.RegisterPass). So
--            make the items from those and from nothing else the plate
--            drew, and `assume`, `say`, `counted` and `moments` from the
--            items or what they were chosen from: then a plate that only
--            shows a moment neither writes its note nor tells it in its
--            words, nor counts it as left off.
--   pool    the page's key for its pool of notes (page.killerPool, ...);
--            kinds may share one (a killer's and a close call's card are
--            one card, the killer card).
--   new      function(parent) → a new note for the pool, the first time it
--            is needed. It is laid over the plates (STRIPS). A note is what
--            the comment over ns.UI.PaperStrip in UI/Paper/Strip.lua says
--            ("The margin's note": :Layout(x, y, w, room) → w, h,
--            :Nearest(x, y), :Smaller(), `overfull`); a card is a strip
--            laid through its hooks (the same comment).
--   write    function(note, it, c): the note written for its item. `c`:
--            plate, e (the entry), level, named (who the people's notes
--            name), now, Seed(...) (its parts joined with the plate's map
--            and level: a note's seeded look, the same each time),
--            ToPerson(guid) (a name that opens their page).
--   mark     function(it, note) → { x, y } on the page: where its leader
--            goes.
--   personLike  true: a person's strip by another kind, which keeps a shared row's
--            width as theirs does
--   custom   optional function(it) → kind, record: the moment's kind and the
--            record this card shows, when the player may change it
--            (Core/Custom.lua): a right click on the card opens the editor.
--   moments  optional function(it, plan) → the moments of the plate's plan
--            (Recap.Plates') the item stands for, where neither its
--            `custom` record nor a record it carries is one of theirs (a
--            killer's card stands for the deaths at its cross). Only read
--            for an item left off (`plate.leftOff`, WriteMargin)
--   wants    optional function(it) → the width it would like in a row of
--            fewer notes than boxes (Rows, ROW): a hunt's card its wide
--            arrangement.
--   assume   optional function(said, plate, slot, plan): tells the words,
--            before the margin is laid, what it would show if all of it
--            had room (said[...], Text.PlateCaption's `said`).
--   say      optional function(said, shown, plate): tells the words what
--            it showed (`shown`, its items that had room, maybe none), so
--            what had none goes into them. Asked in `order`, so a kind may
--            leave a later one's word to it (a witness's creature, which a
--            killer's card left off overrules).
--   count    optional: the page's key counting its notes written
--            (page.killersWritten, ...: the tests'), set to 0 as the
--            plates are drawn; counted(shown, plate) → how many where it
--            is not just its shown items (good luck on a print counts).
--   filler   true: it is filler (the user, 14 Oct). Left off, its words go
--            in the caption (`say` is asked only then) but never cost the
--            caption its place over the plate nor run it past its foot;
--            `flag` names the plate field saying whether the words told
--            it.
--   fits     optional function(plan, slot) → false where what it puts on
--            a light plate's print will not go on the smaller print tucked
--            into F+L (`slot`): the page is FL then.
--   after    optional function(plate, c): once the margin is laid, for
--            what it draws besides its notes; c.Leader(from, mark) draws a
--            leader (good luck's print up to its star).
local NONE = {}
local PEOPLE = { close = 10, seen = 80 }
local EnsurePools
local marginKinds = ns.Registry.New({
    what = "JourneyMargin.Register(kind, { order, item | items, pool, new, write, mark, ... })",
    key = "kind", order = "order", default = 100,
    check = function(kind, spec)
        return kind ~= "person" and (spec.item or spec.items) and type(spec.pool) == "string"
            and spec.new and spec.write and spec.mark
    end,
    changed = function() EnsurePools() end,
})
local MARGIN, MARGIN_ORDER, MARGIN_ALL = marginKinds.specs, marginKinds.list, marginKinds:Ordered()
local Margin = { KINDS = MARGIN, ORDER = MARGIN_ORDER, PEOPLE = PEOPLE }
ns.UI.JourneyMargin = Margin

-- The right page's pools for every registered kind, made as they are first
-- needed, and the lists of them: the margin's (Mark, Undo) and the whole
-- right page's (DrawRight).
function EnsurePools()
    local page = YourDiary.page
    if not page then return end
    local margin, right = { "notePool" }, { page.leaderPool, page.dotPool, page.headingPool, page.captionPool,
        page.notePool }
    local seen = { notePool = true }
    for _, spec in ipairs(MARGIN_ORDER) do
        local key = spec.pool
        if not page[key] then
            local new = spec.new
            page[key] = Handout(function()
                local note = new(page.right)
                note:SetFrameLevel(page.right:GetFrameLevel() + STRIPS.level)
                return note
            end)
        end
        if not seen[key] then
            seen[key] = true
            margin[#margin + 1] = key
            right[#right + 1] = page[key]
        end
    end
    margin[#margin + 1], margin[#margin + 2] = "leaderPool", "dotPool"
    page.marginPools, page.rightPools = margin, right
end

-- The people are the core's: those who did something with you, then
-- those only seen, each first among the kinds at its number (MarginOrder;
-- after EnsurePools, which each change asks for).
marginKinds:Core("people.close", { order = PEOPLE.close, close = true }, -1)
marginKinds:Core("people.seen", { order = PEOPLE.seen, close = false }, -1)

function Margin.Register(kind, spec)
    return marginKinds:Add(kind, spec)
end

-- Takes a kind out of every margin again (a test's own kind). Its pool
-- stays, unused.
function Margin.Remove(kind)
    marginKinds:Remove(kind)
end

-- A kind's items on `plate`, a list.
local function ItemsOf(spec, plate)
    if spec.items then return spec.items(plate) or {} end
    local item = spec.item(plate)
    return item and { item } or {}
end

local Covered

-- When `it` became the player's, or nil where it is the diary's: a card
-- they wrote or changed (its `custom` record, Core/Custom.lua), or one
-- standing for a moment they kept on the page (Core/Chosen.lua's `keep`,
-- Recap.Moments' m.chosen), its newest such. `kept` says whether the plan
-- holds any kept moment at all, so a page with none asks no further.
local function MineAt(plate, it, kept)
    local spec = MARGIN[it.kind]
    if spec and spec.custom then
        local _, rec = spec.custom(it)
        if type(rec) == "table" and (rec.customOf or rec.inserted) then return rec.t or 0 end
    end
    if not kept then return nil end
    local at
    for _, m in ipairs(Covered(plate, it)) do
        if m.chosen == "keep" and (not at or (m.t or 0) > at) then at = m.t or 0 end
    end
    return at
end

-- The margin's items for `plate` in their order. Each { kind = "person"
-- or a registered kind's, top, x, rank, ... }; a person's { g, index }.
-- The player's go first, the newest first (custom-cards.md's "laid first,
-- the newest first", and a card kept on the ticklist,
-- .claude/features/choose-page.md): by kind alone a card kept that the
-- margin had no room for stayed off it, however often it was ticked. The
-- rest keep the kinds' order. With nothing of the player's on the plate the
-- order is the kinds' as before.
local function MarginOrder(plate, groups)
    local order = {}
    local function Add(item)
        item.rank = #order + 1
        order[#order + 1] = item
    end
    -- A person's: the mark LeaderMark would choose first, leftmost of
    -- equals (the strip it would be nearest is not laid yet).
    local function Across(g)
        local quoted = Text.MarginQuoted(g.moments)
        if quoted and plate.where[quoted] then return plate.where[quoted][1] end
        local x, rank
        for _, m in ipairs(g.moments) do
            local at = plate.where[m]
            local r = at and (Plate.PRIORITY[m.kind] or math.huge)
            if at and (not x or r < rank or (r == rank and at[1] < x)) then x, rank = at[1], r end
        end
        return x or 0
    end
    -- The people of tier 1 (close) or past it, in their marks' order.
    local function People(close)
        for i, g in ipairs(groups) do
            if (Tier(g) == 1) == close then Add({ kind = "person", g = g, index = i, top = g.top, x = Across(g) }) end
        end
    end
    for _, spec in ipairs(MARGIN_ALL) do
        if spec.close ~= nil then
            People(spec.close)
        else
            for _, item in ipairs(ItemsOf(spec, plate)) do
                item.kind = spec.kind
                Add(item)
            end
        end
    end
    local kept = false
    for _, m in ipairs(plate.plan and plate.plan.moments or NONE) do kept = kept or m.chosen == "keep" end
    local mine = {}
    for _, it in ipairs(order) do mine[it] = MineAt(plate, it, kept) end
    if next(mine) then
        table.sort(order, function(a, b)
            local ma, mb = mine[a], mine[b]
            if ma and mb and ma ~= mb then return ma > mb end
            if (ma ~= nil) ~= (mb ~= nil) then return ma ~= nil end
            return a.rank < b.rank
        end)
        for i, it in ipairs(order) do it.rank = i end
    end
    return order
end

-- How many lines a person's quoted note may take on their strip, tried
-- in turn while the margin will not hold all it has (WriteMargin): its
-- strip's most (UI/Paper/Strip.lua's STRIP.quote), then fewer. The one
-- being tried is `quoteMost`.
local QUOTES = { 3, 2, 1 }
local quoteMost

-- The note for one of MarginOrder's items, from its pool, written: a
-- person's strip here, any other kind's note by its own `write`
-- (JourneyMargin.Register). `named` is who the people's notes name
-- (Named), so a card does not say again what a person's note says.
local function MarginNote(plate, e, it, named)
    local page = YourDiary.page
    local level = e.level or e.week or 0
    if it.kind == "person" then
        local strip = page.notePool:Next()
        -- A card's right click stays on a strip of the pool it shares (Margin.Register's
        -- `custom`, told below): a person's has no editor.
        strip:SetRight(nil)
        local g, guid = it.g, NoteGuid(it.g)
        -- Their latest note quoted under the name; where it was cut, here
        -- or on the strip, the tooltip has the rest.
        local quote, cut, whole = Text.MarginQuote(g.moments)
        local function Tip()
            if not (cut or strip.quoteCut) then return nil end
            return { { L["Your note"] }, { whole, 1, 1, 1, true } }
        end
        -- A stranger's name (a first sighting in hindsight) is a link in
        -- the plainer ink, to their glimpse, and its tooltip says so: who,
        -- not in the diary yet, and where the click goes (the
        -- stranger-glimpse proposal, section 5, 5 Nov 2026). A quoted note
        -- cannot be on a stranger's strip, so the quote's tooltip stays
        -- the diary people's. Ink and tooltip only: the strip lays out as
        -- it did.
        -- A fight with someone the mark does not name (a stranger: the
        -- mark keeps no GUID of theirs, Core/Journey.lua's Journey.Fight)
        -- is headed by what they looked like, "a level 16 Dwarf Hunter",
        -- with shorter forms for a narrow strip (Text.FoeStrip; 20 Nov
        -- 2026, the user: "with someone / a fight, lost" read broken). The
        -- buffer may still have them (Journey.FightWho, by the fight's
        -- time): then the strip links to their glimpse as a first
        -- sighting's does, or, someone inked in since, is theirs by name.
        -- The grouping and the caption's count (People, Named) stay as
        -- they were: the note is still a stranger's, `someone`.
        local seedWho = guid or ("someone" .. it.index)
        local name, names
        if not g.guid then
            local fight
            for _, m in ipairs(g.moments) do
                if m.kind == "fight" then fight = m end
            end
            if fight then
                local who = fight.mark and ns.Journey.FightWho(fight.mark, page.fights)
                who = who and ns.db.characters[who] ~= nil and who or nil
                if who and ns.Diary.IsDiary(who) then
                    guid = who
                else
                    name, names = Text.FoeStrip(fight.mark, page.fights)
                    guid = who
                end
            end
        end
        local stranger = guid ~= nil and not ns.Diary.IsDiary(guid)
        local tip = quote and Tip or nil
        if stranger then
            tip = function()
                return ns.UI.PersonText.GlimpseTip(ns.Characters.FullName(guid) or ns.Characters.Name(guid))
            end
        end
        -- A fight on it bleeds (FIGHT_BLOOD): lost, if any was.
        local outcome
        for _, m in ipairs(g.moments) do
            if m.kind == "fight" and outcome ~= "lost" then outcome = m.outcome == "lost" and "lost" or "won" end
        end
        -- A foe's strip reads as a fight, not as company (20 Nov 2026, the
        -- user: "with Mika / killed you" read like a friend's): someone of
        -- the other faction, every moment of theirs here a fight, is headed
        -- by their name alone, the subject of what follows ("Mika / killed
        -- you again"); with time together or a note as well, still "with
        -- Mika" ("35 min together, then killed you"). Where their faction
        -- is not known, a rival (tagged foe) or only fights here will do.
        -- Company is time together, a note, or what they gave you (a
        -- feature's moment of tier 1, People.lua's TIER); a first sighting
        -- or a crossed path is not (20 Nov 2026, in the client: "with Mika
        -- / killed you and first seen, and you'd meet again").
        local fought = Text.HasFight(g.moments)
        local fightsOnly = fought and not Text.HasCompany(g.moments)
        if not name and guid and not stranger and fightsOnly then
            local record = ns.db.characters[guid]
            local theirs, mine = record and record.faction, UnitFactionGroup and UnitFactionGroup("player")
            local known = (theirs == "Horde" or theirs == "Alliance") and (mine == "Horde" or mine == "Alliance")
            if (known and theirs ~= mine) or not known then name = Text.Short(guid) end
        end
        -- The fights told with their count that evening (Text.FightWords):
        -- by whoever the buffer or the diary knows them as, plain without.
        local sex
        for _, m in ipairs(g.moments) do
            if m.kind == "fight" and m.mark and m.mark.foe and m.mark.foe.sex then sex = m.mark.foe.sex end
        end
        local record = guid and ns.db.characters[guid]
        sex = sex or (record and record.sex)
        local what, whats = Text.MarginWhat(g.moments, e.level,
            { who = guid, j = ns.Journey.For(ns.UI.YourDiary.ViewingGUID()), index = page.fights, sex = sex })
        local seed = table.concat({ seedWho, plate.mapID or 0, level }, ":")
        strip:SetNote({ name = name or Text.MarginWho(guid), names = names, whats = whats,
            what = what, quote = quote,
            quoteLines = quoteMost, guid = guid, plain = stranger, rival = Rival(guid), onClick = ToPerson, tip = tip,
            seed = seed, fight = outcome and { outcome = outcome, g = g, plate = plate, key = seed .. ":fight" } or nil })
        -- Their menu (CardSheet.Person: "Leave <name> off this page",
        -- .claude/features/choose-page.md); a close-up's only, a strip with a
        -- name to say (a stranger with none has no menu). A menu, not a form
        -- (SetRight's `menu`): the pad's Y calls it with `pad` true, and it
        -- opens on the pad's slip (Pad.Menu), never MenuUtil.
        if plate.plan and it.g.guid and Text.Short(it.g.guid) then
            strip:SetRight(function(pad) YourDiary.CardSheet.Person(strip, g, pad) end, true)
        end
        return strip
    end
    local spec = MARGIN[it.kind]
    local note = page[spec.pool]:Next()
    spec.write(note, it, { plate = plate, e = e, level = level, named = named, now = page.now, ToPerson = ToPerson,
        Seed = function(...)
            local parts, n = { ... }, select("#", ...)
            parts[n + 1], parts[n + 2] = plate.mapID or 0, level
            return table.concat(parts, ":")
        end })
    -- Told every time, cards of one pool being of several kinds (a killer's
    -- has no editor, a close call's on the same strip has).
    if rawget(note, "SetRight") then
        local kind, rec
        if spec.custom then kind, rec = spec.custom(it) end
        note:SetRight(kind and function() YourDiary.CardSheet.Edit(kind, rec) end or nil)
    end
    return note
end

-- Where a note's leader goes: a person's likeliest mark (LeaderMark), any
-- other kind's by its own `mark`.
local function MarginMark(plate, it, note)
    if it.kind == "person" then return LeaderMark(it.g, note, plate) end
    return MARGIN[it.kind].mark(it, note)
end

-- `items` laid in turn down the `boxes` ({ x, y, w, limit, align }), each
-- with its leader: down the first box as far as it goes, then on down the
-- next, never past the page's foot; a box set flush right lays each note
-- against its right side. Stops at the first that finds no room (it is
-- hidden). Returns how many were laid.
-- Boxes side by side (`boxes.row`, the one plate's row under it, TOP)
-- take a note each where they can: each the box nearest its mark across
-- the page, in turn left to right, a box kept for each note still to
-- come (Columns); more notes than boxes share them, the first boxes one
-- more. A note with no room in its box still goes on to the next.
local function Columns(items, boxes)
    local n, m, at = #items, #boxes, {}
    for i, it in ipairs(items) do
        if n > m then
            -- Shared: box k holds n / m notes, the first n % m one more.
            local k, before = 1, 0
            while before + math.floor(n / m) + (k <= n % m and 1 or 0) < i do
                before = before + math.floor(n / m) + (k <= n % m and 1 or 0)
                k = k + 1
            end
            at[i] = k
        else
            local near, gap = 1, math.huge
            for k, box in ipairs(boxes) do
                local d = math.abs((it.x or 0) - (box.x + box.w / 2))
                if d < gap then near, gap = k, d end
            end
            at[i] = math.min(math.max(near, (at[i - 1] or 0) + 1), m - (n - i))
        end
    end
    return at
end

-- `replay`: the notes laid again in another order (WriteMargin's by
-- height), each as small as it was in the order of importance
-- (it.smaller) and no smaller: a note of less importance laid first must
-- not make one of more give up its room (12 Oct: a hunt's card cost the
-- close call's its deed); where they then do not fit, the order of
-- importance stands.
-- A row of boxes side by side (a one plate's, LAYOUT[1][1].top.row; F+L's
-- tucked row) with fewer notes than boxes gives its width to the notes
-- there are (Rows): a box each, as wide as is of use, as much of the row
-- as there is (19 Nov, the user: "make space for as much margin content as
-- possible. It would be wasteful to display a single M card within a
-- single plate layout").
--   - A box each, all as wide, at most the row's share for each (217 px
--     for two of the one plate's row) and `most` px (a quote wider than
--     that runs out into a banner); never narrower than the row's own.
--   - The widths tried, widest first: the share, the plates' card bands
--     (`bands`: XL from 190 px, L from 150, the plates skill's), the
--     widest any note's kind asks for (`wants`), and the row's own width.
--     Each is laid whole (WriteMargin) and the one that shows the most
--     is kept (Shows, More): note by note in their order of importance,
--     whether it is shown, then the most of its words (the heading, the
--     quote and what happened, as written, so a quote wrapping to fewer
--     lines in a wider box loses nothing), then the most of its pieces (a
--     picture, a box under the name, a thing before it), then the least
--     given up for height; equal, the wider. So a card is as big as the
--     room lets it be, a wider band that would have to give up more for
--     the page's foot (CAPTION's limit, offLimit with "Keep my own route"
--     off) than a narrower one does not win, and a note of less importance
--     never wins its place by a more important one giving up anything.
--   - Kept, it is laid once more with each box as wide as its note turned
--     out (RowAt's span), so a card narrower than its box moves under its
--     mark.
--   - A kind that says how wide it would like to be (`wants`: a hunt
--     card's wide arrangement, Features/Hunts/HuntCard.lua's
--     card:Preferred, a lucky card's, a witness's) is laid no wider than
--     the widest such wish in the row (`wanted`), as before. A row of only
--     such notes and people's strips is tried at that width alone, as
--     before; a row of only people's strips, or of three notes or more, is
--     the row as it is.
--   - A person's strip keeps the row's own width (its quote would run out
--     into a banner).
-- Each box lies as near its note's mark as the row lets it, and any note
-- narrower than its box lies under its mark, so the leaders stay short;
-- the boxes stay inside the row's own ends, one after another.
-- (12 Oct, in the client: a hunt card wrapped its count into a 142 px box
-- with the row's left box empty beside it. 19 Nov: two free cards at M,
-- 142 px, under the right half of a one plate's row, the left box empty.)
local ROW = { most = 220, bands = { 190, 150 } }

local function PersonLike(it)
    local spec = MARGIN[it.kind]
    return it.kind == "person" or (spec and spec.personLike) == true
end

-- The row's boxes for `order`'s notes, a box each (`keyed`, by its note:
-- a note goes in its own box whatever the order it is laid in), in the
-- order of their marks across the page, as near their marks as the row
-- lets them, so the leaders stay short. Each is `w` px wide (what its note
-- is laid in, Layout's width) and takes `span` px of the row (`spans[it]`,
-- the note's width as laid at `w` once that is known, WriteMargin; else
-- all of `w`), so a note narrower than its box still lies under its mark.
-- Each starts with its middle on its mark; where two would meet, they are
-- laid together, `gap` apart, their run as near all its marks as can be
-- (the mean of where each would lie alone), and the run kept inside the
-- row's ends, until no two meet: never off the row, never over another.
local function RowAt(order, boxes, w, wanted, spans)
    local first, last = boxes[1], boxes[#boxes]
    local x0, x1 = first.x, last.x + last.w
    local gap = boxes[2].x - first.x - first.w
    local list = {}
    for i, it in ipairs(order) do list[i] = it end
    table.sort(list, function(a, b)
        if (a.x or 0) ~= (b.x or 0) then return (a.x or 0) < (b.x or 0) end
        return (a.rank or 0) < (b.rank or 0)
    end)
    local function Span(it) return math.min(w, spans and spans[it] or w) end
    -- Runs of boxes laid together: { from, to (in `list`), x, w, aim (the
    -- sum of where each would put the run's left), n }.
    local runs = {}
    local function Keep(run) run.x = math.max(x0, math.min(x1 - run.w, run.aim / run.n)) end
    for i, it in ipairs(list) do
        local span = Span(it)
        local run = { from = i, to = i, w = span, aim = (it.x or 0) - span / 2, n = 1 }
        Keep(run)
        while runs[1] do
            local before = runs[#runs]
            if before.x + before.w + gap <= run.x then break end
            -- (laid together: each of `run`'s would put the whole run's
            -- left its own offset further left)
            local offset = before.w + gap
            run = { from = before.from, to = run.to, w = offset + run.w, aim = before.aim + run.aim - run.n * offset,
                n = before.n + run.n }
            Keep(run)
            runs[#runs] = nil
        end
        runs[#runs + 1] = run
    end
    local shared = { row = true, shared = true, keyed = {}, base = first.w, wanted = wanted, w = w }
    for _, run in ipairs(runs) do
        local x = run.x
        for i = run.from, run.to do
            local it = list[i]
            local span = Span(it)
            shared[i] = { x = x, y = first.y, w = w, span = span, limit = first.limit }
            shared.keyed[it] = shared[i]
            x = x + span + gap
        end
    end
    return shared
end

-- The boxes `order` is tried in (ROW), widest first: `boxes` alone where
-- they are not a row with room to spare.
local function Rows(order, boxes)
    local n = #order
    if not boxes.row or n == 0 or n >= #boxes or not boxes[2] then return { boxes } end
    local first, last = boxes[1], boxes[#boxes]
    local gap = boxes[2].x - first.x - first.w
    local share = math.floor(math.min(ROW.most, (last.x + last.w - first.x - gap * (n - 1)) / n))
    local wanted, free = first.w, false
    for _, it in ipairs(order) do
        local spec = MARGIN[it.kind]
        if spec and spec.wants then
            wanted = math.max(wanted, spec.wants(it))
        elseif not PersonLike(it) then
            free = true
        end
    end
    local list, seen = {}, {}
    local function Try(w)
        w = math.floor(math.min(w, share))
        if w > first.w and not seen[w] then
            seen[w] = true
            list[#list + 1] = w
        end
    end
    if free then
        Try(share)
        for _, band in ipairs(ROW.bands) do Try(band) end
    end
    Try(wanted)
    table.sort(list, function(a, b) return a > b end)
    local tries = {}
    for i, w in ipairs(list) do tries[i] = RowAt(order, boxes, w, wanted) end
    -- The narrowest: the row's own width, shared out the same way where a
    -- card is free to take it; where nothing asks for more, the row as it
    -- is (a row of people's strips: as ever).
    if free then
        tries[#tries + 1] = RowAt(order, boxes, first.w, wanted)
    elseif not list[1] then
        tries[#tries + 1] = boxes
    end
    return tries
end

-- How much a laying shows (ROW): for each of `order`'s notes, in its
-- order of importance, { shown, words, pieces, kept }: whether it is shown;
-- how much of its words (the heading, the quote and what happened, as
-- written: the same words wrapped to fewer lines in a wider box count the
-- same); its pieces (a picture, a box under the name, which holds words of
-- its own, an item's name, so counts two, and a thing before the name: the
-- strip's picture, under and lead); and less what it gave up for height
-- (its `smaller` steps, LayNotes). Read through the strip's own
-- (UI/Paper/Strip.lua's contract: name, :What, :Quote, picture, under,
-- lead); a kind's note need not be a strip, and what it lacks counts
-- nothing (read with rawget, as the margin asks a note's Smaller).
local function Shows(order, shown)
    local on = {}
    for _, it in ipairs(shown) do on[it] = true end
    local out = {}
    for _, it in ipairs(order) do
        local note = on[it] and it.note
        if note then
            local name, What, Quote = rawget(note, "name"), rawget(note, "What"), rawget(note, "Quote")
            local words = #(type(name) == "table" and name:GetText() or "")
                + #(What and What(note) or "") + #(Quote and Quote(note) or "")
            local pieces = (rawget(note, "picture") and 1 or 0) + (rawget(note, "under") and 2 or 0)
                + (rawget(note, "lead") and 1 or 0)
            out[#out + 1] = { 1, words, pieces, -(it.smaller or 0) }
        else
            out[#out + 1] = { 0, 0, 0, 0 }
        end
    end
    return out
end

-- Whether laying `a` shows more than `b` (Shows): note by note in their
-- order of importance, the first that differs deciding, so a note of less
-- importance never wins its place by a more important one giving up any
-- of its own (12 Oct: the hunt card goes before the close call's card
-- sheds anything).
local function More(a, b)
    for i = 1, #a do
        for k = 1, #a[i] do
            if a[i][k] ~= b[i][k] then return a[i][k] > b[i][k] end
        end
    end
    return false
end

-- The widest boxes `order` is tried in (Rows' first): the row shared out,
-- or the boxes as they are.
local function Shared(order, boxes) return Rows(order, boxes)[1] end

local function LayNotes(plate, e, items, boxes, named, replay)
    local foot = ns.JourneyCapture.On() and CAPTION.limit or CAPTION.offLimit
    local k, box = 1, boxes[1]
    local y = box.y
    local keyed = boxes.keyed
    local columns = boxes.row and not keyed and Columns(items, boxes) or nil
    for i, it in ipairs(items) do
        if keyed then
            box = keyed[it]
            y = box.y
        elseif columns and columns[i] > k then
            k = columns[i]
            box = boxes[k]
            y = box.y
        end
        local note = MarginNote(plate, e, it, named)
        -- The height left in the box: a note that can fit itself to it (a
        -- close call's card draws its picture smaller) does so before it
        -- goes on to the next box, which in a row is another note's.
        local function Room() return math.min(box.limit or foot, foot) - y end
        local function Over(h) return note.overfull or h > Room() end
        local smaller = 0
        if replay then
            while smaller < (it.smaller or 0) and rawget(note, "Smaller") and note:Smaller() do
                smaller = smaller + 1
            end
        end
        -- In a shared row (ROW) a person's strip keeps the row's width, a
        -- kind that says its width the widest such wish.
        local function Wide()
            if not boxes.shared then return box.w end
            if PersonLike(it) then return math.min(box.w, boxes.base) end
            local spec = MARGIN[it.kind]
            if spec and spec.wants then return math.min(box.w, boxes.wanted or box.w) end
            return box.w
        end
        local w, h = note:Layout(box.x, y, Wide(), Room())
        while Over(h) and not keyed and boxes[k + 1] do
            k = k + 1
            box = boxes[k]
            y = box.y
            w, h = note:Layout(box.x, y, Wide(), Room())
        end
        -- A note that can do with less (a close call's card, the killer card's:
        -- its picture, then its deed; a hunt's, Features/Hunts/HuntCard.lua:
        -- its lines; a lucky card's, Features/Hunts/LuckyCard.lua: its
        -- creature's line, its icon)
        -- tries that before it is left off.
        while not replay and Over(h) and rawget(note, "Smaller") and note:Smaller() do
            smaller = smaller + 1
            w, h = note:Layout(box.x, y, Wide(), Room())
        end
        if not replay then it.smaller = smaller end
        if Over(h) then
            note:Hide()
            return i - 1
        end
        if box.align == "RIGHT" and type(w) == "number" and w < box.w then
            note:Layout(box.x + box.w - w, y, box.w, Room())
        elseif boxes.shared and type(w) == "number" and w < (box.span or box.w) then
            -- Under its mark, as near as the box lets it.
            local x = math.max(box.x, math.min(box.x + (box.span or box.w) - w, (it.x or 0) - w / 2))
            if x ~= box.x then note:Layout(x, y, Wide(), Room()) end
        end
        Leader(note, MarginMark(plate, it, note), plate)
        -- The note as laid, for the caption (Plated: whether a witness's
        -- card kept its foe's line).
        it.note = note
        y = y + h + CAPTION.gap
    end
    return #items
end

-- What the right page's pools and leaders hold now, and back to it: a
-- margin laid again from there. The pools are the people's strips', every
-- registered kind's (EnsurePools) and the leaders'.
local function Mark()
    local page = YourDiary.page
    local at = { links = #page.links }
    for _, key in ipairs(page.marginPools) do at[key] = page[key].used end
    return at
end

local function Undo(at)
    local page = YourDiary.page
    for _, key in ipairs(page.marginPools) do
        local pool = page[key]
        for i = at[key] + 1, pool.used do pool[i]:Hide() end
        pool.used = at[key]
    end
    for i = #page.links, at.links + 1, -1 do page.links[i] = nil end
end

-- The moments of the plate's plan an item of the margin stands for: a
-- person's, theirs on the plate; another kind's, as it says (`moments`),
-- else those whose record is the one its card shows (`custom`) or one the
-- item carries (it.call, it.hunt.rec, ...), an edited card's saved record
-- being the same one.
local function Same(a, b)
    return type(a) == "table" and type(b) == "table" and (a == b or (a.customOf or a) == (b.customOf or b))
end

function Covered(plate, it)
    if it.kind == "person" then return it.g and it.g.moments or {} end
    local plan, spec = plate.plan, MARGIN[it.kind]
    if not plan then return {} end
    if spec and spec.moments then return spec.moments(it, plan) or {} end
    local carried = {}
    if spec and spec.custom then
        local _, rec = spec.custom(it)
        if type(rec) == "table" then carried[#carried + 1] = rec end
    end
    for key, v in pairs(it) do
        if type(v) == "table" and key ~= "note" and key ~= "moments" then
            carried[#carried + 1] = v
            for _, w in pairs(v) do
                if type(w) == "table" then carried[#carried + 1] = w end
            end
        end
    end
    local list, MOMENT = {}, ns.JourneyRecap.MOMENTS
    for _, m in ipairs(plan.moments or {}) do
        local kind = MOMENT[m.kind]
        local rec = kind and kind.field and m[kind.field]
        if rec then
            for _, v in ipairs(carried) do
                if Same(v, rec) then
                    list[#list + 1] = m
                    break
                end
            end
        end
    end
    return list
end

-- What the margin had no room for, kept on the plate for the ticklist's "no
-- room in the margin" (.claude/features/choose-page.md, Recap.Choices): the
-- items of `order` past the first `n`, each with the moments it stands for
-- (it.moments, Covered), on the plate (`leftOff`) and on its plan, which
-- Recap.Choices reads. Laid again, the plate's last margin says.
local function LeftOff(plate, order, n)
    local off = {}
    for i = n + 1, #order do
        local it = order[i]
        it.moments = Covered(plate, it)
        off[#off + 1] = it
    end
    plate.leftOff = off
    if plate.plan then plate.plan.leftOff = off end
end

-- A plate's margin (MarginOrder) laid down `boxes`: as much of it as there
-- is room for, in its order of importance, the rest left off. What is
-- shown is then laid again in the order of its marks' heights (across the
-- page, for a row of boxes), so the leaders do not cross, where that
-- still fits; else in its order of importance. Returns the items shown,
-- and all there were to show (MarginOrder's).
-- `order` laid down `boxes` (WriteMargin's, for one set of boxes): the
-- items shown.
local function Fit(plate, e, order, boxes, named, at)
    -- Quoted notes are kept to fewer lines (QUOTES) rather than cost
    -- anything after them its place; where fewer lines make no more room,
    -- they keep the most that showed as much.
    local n, best, most
    for k = 1, #QUOTES do
        quoteMost = QUOTES[k]
        n = LayNotes(plate, e, order, boxes, named)
        if n == #order then break end
        if not best or n > best then best, most = n, QUOTES[k] end
        Undo(at)
        if k == #QUOTES then
            quoteMost = most
            n = LayNotes(plate, e, order, boxes, named)
        end
    end
    local shown = {}
    for i = 1, n do shown[i] = order[i] end
    LeftOff(plate, order, n)
    if n > 1 then
        local sorted = {}
        for i, it in ipairs(shown) do sorted[i] = it end
        local key = boxes.row and "x" or "top"
        table.sort(sorted, function(a, b)
            if a[key] ~= b[key] then return a[key] < b[key] end
            return a.rank < b.rank
        end)
        Undo(at)
        if LayNotes(plate, e, sorted, boxes, named, true) < n then
            Undo(at)
            LayNotes(plate, e, shown, boxes, named)
        end
    end
    return shown
end

-- A plate's margin (MarginOrder) laid down `boxes`: as much of it as there
-- is room for, in its order of importance, the rest left off. What is
-- shown is then laid again in the order of its marks' heights (across the
-- page, for a row of boxes), so the leaders do not cross, where that
-- still fits; else in its order of importance. A row with room to spare
-- is laid at each width it is tried at (Rows) and kept at the one that
-- shows the most (Shows). Returns the items shown, and all there were to
-- show (MarginOrder's).
local function WriteMargin(plate, e, groups, boxes)
    local order = MarginOrder(plate, groups)
    local close = {}
    for _, it in ipairs(order) do
        if it.kind == "person" and Tier(it.g) == 1 then close[#close + 1] = it.g end
    end
    local named = Named(close, #close)
    local at = Mark()
    local tries = Rows(order, boxes)
    local shown, best, bestAt
    for k, tried in ipairs(tries) do
        if k > 1 then Undo(at) end
        shown = Fit(plate, e, order, tried, named, at)
        local shows = Shows(order, shown)
        if not best or More(shows, best) then best, bestAt = shows, k end
    end
    -- (the one kept laid again, where a narrower one was laid after it)
    local kept = tries[bestAt]
    if bestAt ~= #tries then
        Undo(at)
        shown = Fit(plate, e, order, kept, named, at)
    end
    -- A row shared out: laid once more with each box as wide as its note
    -- turned out (its span), so a note narrower than its box can still lie
    -- under its mark; where that shows less, as it was.
    if kept.shared then
        local spans = {}
        for _, it in ipairs(shown) do
            if it.note and it.note.box then spans[it] = math.ceil(it.note.box[3]) end
        end
        local snug = RowAt(order, boxes, kept.w, kept.wanted, spans)
        Undo(at)
        local again = Fit(plate, e, order, snug, named, at)
        if More(best, Shows(order, again)) then
            Undo(at)
            shown = Fit(plate, e, order, kept, named, at)
        else
            shown, kept = again, snug
        end
    end
    plate.marginRow = kept.shared and kept.w or nil
    return shown, order
end

YourDiary.NewNote, YourDiary.EnsurePools, YourDiary.NONE = NewNote, EnsurePools, NONE
YourDiary.MARGIN, YourDiary.MARGIN_ORDER = MARGIN, MARGIN_ORDER
YourDiary.ROW, YourDiary.RowAt, YourDiary.Rows, YourDiary.Shared, YourDiary.Shows, YourDiary.Mark, YourDiary.Undo, YourDiary.WriteMargin = ROW, RowAt, Rows, Shared, Shows, Mark, Undo, WriteMargin
