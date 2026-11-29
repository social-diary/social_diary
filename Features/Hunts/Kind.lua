-- Hunts (JRN-26 bad luck, EXT-3 good luck): how many kills a quest's
-- drops took, and whether that was bad luck or good. A feature in a folder
-- of its own (.claude/skills/new-feature/folder.md):
--
--   Kind.lua       what a hunt is to the route: the hunts under way and
--                  finished, the drop rates' reckoning, bad and good luck,
--                  and the two recap moments one list makes (`luck`,
--                  `fortune`)
--   Text.lua       its words: a hunt in a few words, its tooltips, the
--                  cards' words, the level's prose and the plates' caption
--   Mark.lua       its marks on the plates: the tally (bad luck) and the
--                  lucky star (good luck)
--   HuntCard.lua   bad luck's card in the plate's margin, and its note
--   LuckyCard.lua  good luck's card in the margin, its note, and S, good
--                  luck told on a light plate's print (the plate's pass
--                  that draws it over the picture)
--   Capture.lua    the quest log, the kills, the loot window and the
--                  party's loot read while a quest's drops are counted
--   Dev.lua        its part of /sd testdata: the made-up route's hunts
--                  (never packaged)
--
-- Everything is registered into the core's and the UI's registries, so
-- no file outside this folder names a hunt's list, words, marks or cards.
-- Its own names are on ns.Hunts, made here, the first of its files the
-- TOC loads.
--
-- What stays core, because it is the diary's substrate and not this
-- feature's detection:
--   - the creature names read off units for a while (Core/
--     CreatureNames.lua: Note, Of, j.names): a kill names its creature
--     there too, and this list is registered `readNames` (its own reading:
--     the finished hunts oldest first, then the ones under way), so
--     CreatureNames.Of takes a creature's name from it where none was read
--     lately;
--   - QuestieDB (Core/Bridges/Questie.lua, ns.QuestieBridge): a creature's
--     name for every kind, and for the hunts the item a quest wants, who
--     drops it and at what rate, asked at call time;
--   - the shared words (Text.Count, Plural, ItemWord, Items, NUMBER,
--     WORDS, When) and a creature's display looked up as a killer's is
--     (ns.Deaths.LookUp, the deaths' own, asked guarded);
--   - the route's gate (Journey.Kept) and its login pruning
--     (Journey.Prune, which asks this list's `prune`).
--
-- Besides its list (j.hunts), the route keeps the hunts under way
-- (j.hunting, below): written and read by this feature alone, saved so a
-- hunt carries over a logout.
--
-- This file: the hunts, their writers and readers, the luck read off them,
-- and the moments that put them on the plates.

local addonName, ns = ...

local Hunts = {}
ns.Hunts = Hunts

local Journey = ns.Journey
local L, Fmt = ns.L, ns.Fmt

-- D14: the numbers, to tune with real hunts. Seconds.
local T = {
    huntAge = 30 * 86400,   -- a count still open this long is given up
    luckExtra = 8,      -- bad luck: at least this many kills more than items...
    luckRatio = 3,      -- ...and this many kills an item, or more...
    luckUsual = 2,      -- ...and this many times the character's usual, once
    luckKnown = 5,      -- this many drops have been counted
    -- With the drop rate known (EXT-2, EXT-3), luck is how seldom a hunt
    -- goes this way at that rate, the same at every size (28 Nov: "half
    -- the kills expected" gave four single drops in ten a star, and a hunt
    -- of 25 none it could earn; "8 more and a quarter more" no small hunt
    -- the stamp, however slow).
    fortune = 0.10,     -- good luck: the user's items this fast at most this often
    misfortune = 0.10,  -- bad luck: the items this slow at most this often
    rateDoubt = 1e-4,   -- a drop rate under which a hunt this slow, or this fast, had
                        -- less than this chance is taken for wrong, and the next source tried
}
Hunts.T = T

--------------------------------------------------------------------------
-- Hunts: how many kills a quest's drops took
--------------------------------------------------------------------------
--
-- A quest that wants items off creatures ("Plainstrider Meat: 3/7") is a
-- hunt from the moment it is seen with none of them, to the moment it has
-- them all. On the way, every creature the user or their group kills is
-- counted by kind, and the loot window says which kinds the items came off
-- (GetLootSourceInfo, probe 11 Oct: the corpse's plain GUID). The count is
-- the kills of those kinds: "it took 31 Plainstriders for 7 meat". Where
-- the user runs QuestieDB (EXT-2), it says every kind that drops the item
-- from the start, so a kind counts that never dropped it into the user's
-- own loot window (a group member looted it, or it simply never dropped);
-- and Questie's drop rates say how many kills it should have taken.
--
-- A group member on the same quest loots the same drops: an item they
-- take off a corpse is not there for the user (12 Oct, the user: "if they
-- loot it, I can't"). The party's loot messages say what they took, and
-- those count with the user's own, so the kills are set against every
-- item the group's kills gave: `shared`, the group's copies.
--
-- Not so what a corpse gives everyone on the quest, a copy each (22 Nov,
-- in the client: Baron Vardus's head, the user's and the group member's
-- off the one kill, kept as 1 kill for 2 where 2 were expected: good
-- luck). QuestieDB says which items are (Hunts.EachOwn): a group member's
-- copy of one takes none from the user and is not counted. A hunt kept
-- with such copies counted keeps them, marked `each`, which leaves them
-- out of every reckoning (Hunts.Items); the mark is made when the hunt is
-- next read with QuestieDB here (Hunts.Rated). So is a hunt whose kills
-- no drop rate believes gave the group's copies too (Reckon, 28 Nov).
--
-- Only the items the user looted count as the kills' (20 Nov, in the
-- client: 2 Turtle Meat looted off 2 Snapjaws, 8 bought at the auction
-- house and mailed over, kept as 2 kills for 10, good luck). The user's
-- own loot lines say what was looted (`looted`); mail, a trade, the bank
-- or a vendor give none. A hunt whose want was met with fewer looted than
-- it wanted is no hunt and keeps nothing (Hunts.Short).
--
-- j.hunting[key] is a hunt under way, key "questID:objective": { questID,
-- index, title, item, itemID, need, since, kills = { [npcID] = n }, from =
-- { [npcID] = true }, names = { [npcID] = name }, shared, looted }.
-- `looted` is nil on a hunt begun before it was counted (20 Nov), which
-- is judged as before. Kills are counted for
-- every kind, because the first drop is what says which kind counted.
-- Saved, so a hunt carries over a logout; given up after T.huntAge (the
-- list's `prune`, at login), or when the quest leaves the log.
--
-- j.hunts holds each one finished, oldest first: { t, mapID, x, y, level,
-- questID, title, item, itemID, need, shared, each, kills, npcID, name,
-- byKind, expected, display }. `itemID` from QuestieDB, else from the loot link
-- (for the item's icon; older records have none). The creature is the kind that dropped it most often killed;
-- `byKind` each kind's own kills, { [npcID] = { n, name } }, where there
-- were more kinds than one; `expected` the kills the drop rates said it
-- would take, to a tenth, where some kind killed has a rate. A hunt whose
-- items never came off a creature (a plant, a chest) or were never seen
-- looted keeps nothing. Whether one was bad luck or good is decided when
-- it is read (BadLuck, GoodLuck). The newest 400 are kept a character.
--
-- Its creatures' names are as read off their units, so the list is
-- registered `readNames`; with a reading of its own, which the name
-- cache asked before the list was registered (Core/Journey.lua kept it then): the
-- finished hunts oldest first (the default reads a list newest first),
-- then the hunts under way, which are not on the list. Kept as it was, so
-- no creature's name changes where two hunts kept one kind under two
-- names.

local LIST = "hunts"

Journey.RegisterList(LIST, { cap = 400,
    readNames = function(j, npcID)
        for _, hunt in ipairs(j.hunts or {}) do
            if hunt.npcID == npcID and hunt.name then return hunt.name end
        end
        for _, hunt in pairs(j.hunting or {}) do
            if hunt.names and hunt.names[npcID] then return hunt.names[npcID] end
        end
        return nil
    end,
    -- A hunt open too long is given up.
    prune = function(j, now)
        for key, hunt in pairs(j.hunting or {}) do
            if now - hunt.since > T.huntAge then j.hunting[key] = nil end
        end
    end })

function Hunts.Key(questID, index)
    return questID .. ":" .. index
end

-- Whether objective `index` of `questID` is being counted.
function Hunts.Hunting(j, questID, index)
    return j and j.hunting and j.hunting[Hunts.Key(questID, index)] or nil
end

-- A hunt begins: `info` is { questID, index, title, item, need, t, and
-- where QuestieDB says, itemID and droppers, the kinds that drop it }.
function Hunts.Begin(j, info)
    if not j or type(info.questID) ~= "number" or type(info.need) ~= "number" or info.need < 1 then return nil end
    if type(info.item) ~= "string" or info.item == "" then return nil end
    local key = Hunts.Key(info.questID, info.index)
    j.hunting = j.hunting or {}
    if j.hunting[key] then return j.hunting[key] end
    local hunt = { questID = info.questID, index = info.index, title = info.title, item = info.item,
        itemID = info.itemID, need = info.need, since = info.t or ns.Now(), kills = {}, from = {}, names = {},
        looted = 0 }
    for _, npcID in ipairs(info.droppers or {}) do hunt.from[npcID] = true end
    j.hunting[key] = hunt
    return hunt
end

-- A creature of kind `npcID` killed by the user or their group, counted
-- in every hunt under way. `name` when it could be read.
function Hunts.Kill(j, npcID, name)
    if not (j and j.hunting and npcID) then return end
    for _, hunt in pairs(j.hunting) do
        hunt.kills[npcID] = (hunt.kills[npcID] or 0) + 1
        if name and not hunt.names[npcID] then hunt.names[npcID] = name end
    end
    ns.CreatureNames.Note(npcID, name)
end

-- Whether a looted item (`item` its name, `itemID` where the link says)
-- is the one `hunt` counts. By id where both are known (the hunt's from
-- QuestieDB); else by name: the same, or the objective's plural of it
-- ("Cured Light Hides: 0/2" wants Cured Light Hide), and no looser. A
-- name the objective's merely contains is another item (6 Nov, in the
-- client: the Light Hides looted off Greater Plainstriders and Zhevra
-- Runners made them the sources of a quest's Cured Light Hides, which
-- were crafted, and its card counted 43 kills for 2).
local function Same(hunt, item, itemID)
    if hunt.itemID and itemID then return hunt.itemID == itemID end
    if hunt.item == item then return true end
    local rest = hunt.item:sub(1, #item) == item and hunt.item:sub(#item + 1) or nil
    return rest == "s" or rest == "es"
end
Hunts.Same = Same

-- Item `item` (its name, `itemID` where the link says) seen in the loot
-- of a creature of kind `npcID`: that kind drops it, for every hunt after
-- it. Whether any was.
function Hunts.Drop(j, item, npcID, name, itemID)
    if not (j and j.hunting and npcID and item) then return false end
    local any = false
    for _, hunt in pairs(j.hunting) do
        if Same(hunt, item, itemID) then
            hunt.from[npcID] = true
            if name and not hunt.names[npcID] then hunt.names[npcID] = name end
            if not hunt.itemID and hunt.item == item then hunt.itemID = itemID end
            any = true
        end
    end
    return any
end

-- Whether item `itemID` is one a corpse gives everyone on its quest, so
-- that a group member's copy takes none from the user: where QuestieDB
-- says (EXT-2). Without it no item is known to be.
function Hunts.EachOwn(itemID)
    local Q = ns.QuestieBridge
    return itemID ~= nil and Q ~= nil and Q.PartyLoot(itemID) == true
end

-- Item `item` (its name, `itemID` where the link says), `n` of them,
-- looted by a group member: gone from the user's hunts for it, unless
-- everyone loots their own (Hunts.EachOwn). Whether any was.
function Hunts.Shared(j, item, itemID, n)
    if not (j and j.hunting and item) then return false end
    local any = false
    for _, hunt in pairs(j.hunting) do
        if ((itemID and hunt.itemID == itemID) or hunt.item == item) and not Hunts.EachOwn(hunt.itemID or itemID) then
            hunt.shared = (hunt.shared or 0) + (n or 1)
            any = true
        end
    end
    if any then Journey.Touch() end
    return any
end

-- Item `item` (its name, `itemID` where the link says), `n` of them,
-- looted by the user: counted in every hunt for it. Whether any was.
function Hunts.Looted(j, item, itemID, n)
    if not (j and j.hunting and item) then return false end
    local any = false
    for _, hunt in pairs(j.hunting) do
        if hunt.looted and Same(hunt, item, itemID) then
            hunt.looted = hunt.looted + (n or 1)
            any = true
        end
    end
    if any then Journey.Touch() end
    return any
end

-- Whether `hunt` under way has looted fewer than it wants: the rest came
-- some other way (mail, a trade, the bank, a vendor).
function Hunts.Short(hunt)
    return hunt ~= nil and hunt.looted ~= nil and hunt.looted < hunt.need
end

-- How many items a finished hunt's kills gave: the user's, and the
-- group's copies (`shared`), unless those were each their own (`each`).
function Hunts.Items(hunt)
    return (hunt.need or 0) + (hunt.each and 0 or hunt.shared or 0)
end

-- The group's copies of a finished hunt, counted before it was known that
-- everyone loots their own of the item (Hunts.EachOwn): marked `each`,
-- which leaves them out, and the expectation reckoned with them dropped,
-- for the caller to read again. Only ever the mark: what was caught of
-- the group stays in the record.
local function Each(hunt)
    if hunt.shared and not hunt.each and Hunts.EachOwn(hunt.itemID) then
        hunt.each, hunt.expected = true, nil
    end
end

-- How likely a hunt is at least this slow: `kills` for `items` where
-- each kill drops one at `p`, the chance the first kills - 1 gave fewer
-- than `items` (a binomial tail, summed in logs).
local function Slow(kills, items, p)
    if items < 1 or kills <= items then return 1 end
    p = math.min(math.max(p, 1e-6), 1 - 1e-9)
    local n, sum = kills - 1, 0
    local lp, lq = math.log(p), math.log(1 - p)
    local lc = 0 -- log C(n, i)
    for i = 0, items - 1 do
        if i > 0 then lc = lc + math.log(n - i + 1) - math.log(i) end
        sum = sum + math.exp(lc + i * lp + (n - i) * lq)
    end
    return sum
end
Hunts.Slow = Slow

-- How likely a hunt is at least this fast: `kills` giving `items` or
-- more where each kill drops one at `p` (the other tail). None when there
-- were more items than kills, which one a corpse cannot give.
local function Fast(kills, items, p)
    if items < 1 then return 1 end
    if items > kills then return 0 end
    p = math.min(math.max(p, 1e-6), 1 - 1e-9)
    local lp, lq = math.log(p), math.log(1 - p)
    local lc, sum = 0, 0 -- log C(kills, i)
    for i = 1, kills do
        lc = lc + math.log(kills - i + 1) - math.log(i)
        if i >= items then sum = sum + math.exp(lc + i * lp + (kills - i) * lq) end
    end
    return sum
end
Hunts.Fast = Fast

-- Whether `expected` kills for `items` can be believed of a hunt that
-- took `kills`: a rate under which it had less than T.rateDoubt chance is
-- wrong, whichever way (12 Oct, in the client: 37 kills for 6 Red Linen
-- Bandanas at the 66% QuestieDB's server data gives every Defias that
-- drops one, where Wowhead has 37%; 28 Nov, from the saved hunts: 20
-- Theramore Medals off 21 kills at Wowhead's 43%, a chance in two million,
-- where for those on the quest nearly every Marine drops one).
function Hunts.Believable(kills, items, expected)
    if not (expected and expected > 0 and items > 0) then return false end
    local p = items / expected
    return Slow(kills, items, p) >= T.rateDoubt and Fast(kills, items, p) >= T.rateDoubt
end

-- The kills `need` items should have taken, at each kind's own rate
-- (percent, `Rate(npcID)`), weighted by the kills of each: nil unless
-- some kind killed has one. A kind without one drops none of it, as far
-- as the source knows: its kills count, at nothing (28 Nov: the 9
-- Sunscale Lashtails among /sd testdata's 26 kills for Intact Raptor
-- Horns, which no table has dropping them, left the hunt without a rate).
-- To a tenth.
local function Expected(byKind, kills, need, Rate)
    if not Rate then return nil end
    local items = 0
    for npcID, k in pairs(byKind) do
        local rate = Rate(npcID)
        if type(rate) == "number" and rate > 0 then items = items + k.n * rate / 100 end
    end
    if items <= 0 then return nil end
    return math.floor(need * kills / items * 10 + 0.5) / 10
end
Hunts.Expected = Expected

-- The first of `rates` (Rate functions, the best source first) whose
-- expectation can be believed (Hunts.Believable): nil without one.
local function Rated(byKind, kills, items, rates)
    for _, Rate in ipairs(rates or {}) do
        local expected = Expected(byKind, kills, items, Rate)
        if expected and Hunts.Believable(kills, items, expected) then return expected end
    end
    return nil
end

-- What `hunt` should have taken, the group's copies counted: or, where no
-- source can believe its kills gave them all, without them, the hunt then
-- marked `each` as where everyone loots their own (28 Nov, from the saved
-- hunts: 25 Bloody Bone Necklaces of the user's and 25 of a group member's
-- off 125 kills, 40% at the 17% both sources agree on; the kills counted
-- are the ones heard, and a group member's out of earshot are not, while
-- their loot is). nil without a rate to believe either way.
local function Reckon(hunt, byKind, rates)
    local expected = Rated(byKind, hunt.kills, Hunts.Items(hunt), rates)
    if expected or Hunts.Items(hunt) == (hunt.need or 0) then return expected end
    expected = Rated(byKind, hunt.kills, hunt.need or 0, rates)
    if expected then hunt.each = true end
    return expected
end

-- The hunt for objective `index` of `questID` done, here and now unless
-- `where` says otherwise. `rec` is { t, level, Rates }: Rate(itemID,
-- npcID) functions, the drop rate in percent where it is known (EXT-2),
-- the best source first, the next where the first cannot be believed. Returns the record
-- kept, or nil when there was nothing to count or the user looted fewer
-- than it wanted (Hunts.Short).
function Hunts.Done(j, questID, index, rec, where)
    local key = Hunts.Key(questID, index)
    local hunt = j and j.hunting and j.hunting[key]
    if not hunt then return nil end
    j.hunting[key] = nil
    if Hunts.Short(hunt) then return nil end
    local kills, npcID, most, byKind, kinds = 0, nil, -1, {}, 0
    for id in pairs(hunt.from) do
        local n = hunt.kills[id] or 0
        if n > 0 then
            kills, kinds = kills + n, kinds + 1
            byKind[id] = { n = n, name = hunt.names[id] or ns.CreatureNames.Of(j, id) }
            if n > most or (n == most and id < npcID) then npcID, most = id, n end
        end
    end
    if kills == 0 then return nil end
    local rates = {}
    for _, Rate in ipairs(hunt.itemID and rec and rec.Rates or {}) do
        rates[#rates + 1] = function(id) return Rate(hunt.itemID, id) end
    end
    local spot = Journey.Spot(where)
    local shared = hunt.shared and hunt.shared > 0 and hunt.shared or nil
    local done = { t = rec and rec.t or ns.Now(), mapID = spot.mapID, x = spot.x, y = spot.y,
        level = rec and rec.level, questID = questID, title = hunt.title, item = hunt.item, itemID = hunt.itemID, need = hunt.need,
        shared = shared, kills = kills, npcID = npcID, name = byKind[npcID].name, byKind = kinds > 1 and byKind or nil }
    -- Copies counted while QuestieDB was away, and known now for each
    -- their own, are left out of what was expected from the start.
    Each(done)
    done.expected = Reckon(done, byKind, rates)
    -- On the list as Journey.Append keeps one (the newest T.hunts), with
    -- the record's fields in their own order. As there, the oldest goes past
    -- any the player has changed, which do not count against the cap either:
    -- nothing removes their writing on its own (Core/Custom.lua).
    j.hunts = j.hunts or {}
    j.hunts[#j.hunts + 1] = done
    local plain = 0
    for _, kept in ipairs(j.hunts) do
        if not kept.custom then plain = plain + 1 end
    end
    local i = 1
    while plain > Journey.T[LIST] do
        if j.hunts[i].custom then
            i = i + 1
        else
            table.remove(j.hunts, i)
            plain = plain - 1
        end
    end
    Journey.Touch()
    return done
end

-- The quest `questID` has left the log: what was being counted for it is
-- given up.
function Hunts.Gone(j, questID)
    if not (j and j.hunting) then return end
    for key, hunt in pairs(j.hunting) do
        if hunt.questID == questID then j.hunting[key] = nil end
    end
end

-- A character's finished hunts, oldest first.
function Hunts.List(j)
    return Journey.List(j, LIST)
end

-- The character's usual kills an item: the median over its hunts, once
-- T.luckKnown have been counted.
function Hunts.UsualLuck(j)
    local ratios = {}
    for _, hunt in ipairs(Hunts.List(j)) do ratios[#ratios + 1] = hunt.kills / Hunts.Items(hunt) end
    if #ratios < T.luckKnown then return nil end
    table.sort(ratios)
    local mid = (#ratios + 1) / 2
    return (ratios[math.floor(mid)] + ratios[math.ceil(mid)]) / 2
end

-- The chance a kill gave the item at, where `hunt` has a rate to believe
-- (Hunts.Believable): one kept that cannot be, and no QuestieDB here to
-- read it again (Hunts.Rated), is no rate (28 Nov).
local function PerKill(hunt)
    local items = Hunts.Items(hunt)
    if not (hunt.expected and Hunts.Believable(hunt.kills or 0, items, hunt.expected)) then return nil end
    return items / hunt.expected
end

-- Whether `hunt` was bad luck. With the drop rates known (EXT-2): its
-- items, the user's and the group's (Hunts.Items), this slow at most
-- T.misfortune of the time (Slow). Without: T.luckExtra kills more than
-- the items, T.luckRatio kills an item or more, and, once the
-- character's usual is known, T.luckUsual times it. `usual` saves working
-- it out again (false: too few hunts to know).
function Hunts.BadLuck(j, hunt, usual)
    if not hunt then return false end
    local items = Hunts.Items(hunt)
    local p = PerKill(hunt)
    if p then return Slow(hunt.kills, items, p) <= T.misfortune end
    if hunt.kills - items < T.luckExtra then return false end
    local ratio = hunt.kills / items
    if ratio < T.luckRatio then return false end
    if usual == nil then usual = Hunts.UsualLuck(j) end
    return not usual or ratio >= usual * T.luckUsual
end

-- The records read again this session (Hunts.Rated), by the record.
local reread = setmetatable({}, { __mode = "k" })

-- A hunt's rate as QuestieDB has it now, read once a session where it is
-- here: one kept before the drop rates were read (EXT-2), or while
-- QuestieDB was away, given them (12 Oct, in the client: 37 Defias Rogue
-- Wizards for 6 Red Linen Bandanas, from before, had no rate, and its card
-- none to show); one kept is read again, as QuestieDB's tables change
-- under it (28 Nov: /sd testdata's Hezrul's Head, at 10 kills expected, where its
-- correction says 100% now), and kept where no source has one now and it
-- can still be believed (Hunts.Believable). Its item by the quest, the kinds
-- the ones it kept, one or its `byKind`, the group's copies as capture
-- reckons them (Reckon), and those of an item everyone loots their own of
-- left out (Each, above; 22 Nov). Whether it has a rate.
--
-- Only ever a detected record's own values: a copy the player's words are on
-- (Hunts.Read, an inserted card's too) says what they said. Its typed item
-- is no quest's, and its expected is theirs, or theirs to have left empty, so
-- no rate is looked up for it, and nothing is written over what it shows.
function Hunts.Rated(hunt)
    if not hunt then return false end
    if hunt.customOf then return hunt.expected ~= nil end
    Each(hunt)
    local Q = ns.QuestieBridge
    if reread[hunt] or not (Q and Q.On() and hunt.questID and hunt.need and hunt.kills and hunt.kills > 0) then
        return hunt.expected ~= nil
    end
    local itemID = hunt.itemID or Q.ItemFor(hunt.questID, hunt.item)
    local byKind = hunt.byKind or (hunt.npcID and { [hunt.npcID] = { n = hunt.kills } })
    if not (itemID and byKind) then return hunt.expected ~= nil end
    reread[hunt] = true
    hunt.itemID = itemID
    -- Again, for a hunt whose item is only now known.
    Each(hunt)
    local expected = Reckon(hunt, byKind, {
        function(id) return Q.DropRate(itemID, id) end,
        function(id) return Q.WowheadRate(itemID, id) end,
    })
    if expected or not PerKill(hunt) then hunt.expected = expected end
    return hunt.expected ~= nil
end

-- Whether `hunt` was good luck (EXT-3): with the drop rates known, the
-- user's own items this fast at most T.fortune of the time (Fast). The
-- group's copies are left out: the kills heard are not always all theirs
-- (Reckon), and what they leave out makes a hunt look quicker (28 Nov,
-- from the saved hunts: three that were luck only with them). Never
-- without a rate.
function Hunts.GoodLuck(hunt)
    local p = hunt and PerKill(hunt)
    return p ~= nil and Fast(hunt.kills, hunt.need or 0, p) <= T.fortune
end

--------------------------------------------------------------------------
-- The recap's moments: one list, two kinds
--------------------------------------------------------------------------

-- JRN-26: a quest's drops that took bad luck, where the last came; EXT-3:
-- and good luck. One list, the hunts, makes both: `luck` gathers them
-- (its `gather` reads the list once, the character's usual worked out
-- once, and puts each hunt in the level's e.hunts or e.fortunes, or
-- neither), and `fortune` gathers nothing of its own (its entry,
-- e.fortunes, is filled by luck's, which comes first: order 30 < 40).
-- Both rank 3, with a death and a close call (Decision 10's list: deaths,
-- close calls, then bad or good luck with a quest's drops). Bad luck is
-- full (its card goes in the margin); good luck light
-- (the user's choice, 13 Oct: words only, or S on a light plate's print,
-- LuckyCard.lua).
--
-- The player may change or insert one of either (Core/Custom.lua). Luck is
-- worked out when read, so a card whose kills were typed could turn from bad
-- luck to good, or to neither, and be gone from the page under the player's
-- hand: the kind is judged on the record's detected values, always, and the
-- changes are laid on afterwards, so an edited card stays in the list it was
-- in, whatever they typed. (What the judgement itself leans on can still move
-- a record, as it always could: a rate read later, or the character's usual
-- as hunts are added. The edit is what never does.) An inserted card says its
-- kind by being of it, and Gather puts it straight into that kind's entry.

-- A card as the page reads it, with the numbers its words and cards count on:
-- these fields can be left empty on the form, and "0 drops" is no one's hunt.
-- A kill is the fewest that could have given what the player says it gave.
local function Whole(hunt)
    hunt.need = hunt.need or 1
    hunt.kills = hunt.kills or hunt.need
    return hunt
end

-- A detected record as the player left it: Custom.Read, nil when hidden, and
-- then what the detected record says about something they have since retyped
-- taken off the copy, or it would speak over them. A typed item is not the
-- quest's: its itemID and questID would give it the old item's icon (without
-- them the card looks the name up in the client's cache, and falls back on
-- its sack, HuntCard.Icon). Typed kills or a typed creature: `byKind` would
-- list the detected kinds on the card, in place of what they typed; and the
-- creature's npcID is not this name's. A typed number of items: the group's
-- copies (`shared`) are not the player's to know about, and would change the
-- kills an item from the one they can read off the card.
function Hunts.Read(hunt)
    local read = ns.Custom.Read(hunt)
    if not read or read == hunt then return read end
    local changes = hunt.custom
    if changes.item ~= nil then read.itemID, read.questID = nil, nil end
    if changes.name ~= nil then read.npcID = nil end
    if changes.name ~= nil or changes.kills ~= nil then read.byKind = nil end
    if changes.need ~= nil then read.shared = nil end
    return Whole(read)
end

-- What the two kinds let the player say, all that their cards show, and the
-- same for both: one form for one record, told apart by its kind's heading
-- and what it starts with. No `creature`: these cards draw no creature, so a
-- typed name has no picture to bring. `describe` tells apart two hunts for one
-- item at a spot by their kills, as the close call's does by its health.
-- `defaults`: a hunt that reads as its kind, so a card with only its item
-- typed is still bad luck or good; kept short of anything anyone would take
-- for an entry, being only numbers. Good luck's `expected` is what its card
-- strikes through; emptied, the card strikes "expected more" (ExpectedLabel).
local function CustomSpec(label, heading, at, defaults)
    return {
        label = label, heading = heading, group = "lore", at = at, defaults = defaults,
        wrap = Whole,
        describe = function(hunt)
            return Fmt(L["%1$s, %2$d killed"], hunt.item or heading, hunt.kills or 0)
        end,
        fields = {
            { key = "item", type = "text", label = L["Item"] },
            { key = "need", type = "number", min = 1, max = 99, label = L["How many"] },
            { key = "name", type = "text", label = L["Creature"] },
            { key = "kills", type = "number", min = 1, max = 999, label = L["Kills"] },
            { key = "expected", type = "number", min = 1, max = 999, label = L["Expected"], hint = L["kills"] },
        },
    }
end

ns.JourneyRecap.RegisterMoment("luck", { order = 30, entry = "hunts", field = "hunt", rank = 3,
    custom = CustomSpec(L["Bad Luck"], L["Unlucky Quest Drops"], 1, { need = 5, kills = 30 }),
    gather = function(j, a, b, e)
        local usual = Hunts.UsualLuck(j) or false
        for _, hunt in ipairs(Hunts.List(j)) do
            if hunt.t >= a and hunt.t < b then
                Hunts.Rated(hunt)
                local kind, into
                if Hunts.BadLuck(j, hunt, usual) then
                    kind, into = "luck", e.hunts
                elseif Hunts.GoodLuck(hunt) then
                    kind, into = "fortune", e.fortunes
                end
                if kind then
                    local read = Hunts.Read(hunt)
                    if read then
                        into[#into + 1] = read
                    else
                        e.hidden[#e.hidden + 1] = { kind = kind, rec = hunt }
                    end
                end
            end
        end
    end })
-- (keyed as luck, Recap.Key's `keyKind`: one hunt may read as either as the
-- character's usual moves, and a choice on it holds)
ns.JourneyRecap.RegisterMoment("fortune", { order = 40, entry = "fortunes", field = "hunt", rank = 3, light = true,
    keyKind = "luck",
    custom = CustomSpec(L["Good Luck"], L["Lucky Quest Drops"], 2, { need = 1, kills = 2, expected = 20 }),
    gather = function() end })
