-- Group finder slips (issue #88; dossier: group-finder-slips, proposal:
-- group-finder-slips-ui, "Chosen").
--
-- When the game's group finder (the vanilla-style one, its Browse tab)
-- lists someone who is in the diary, a paper strip on that row says what
-- they are to you and which dungeons you ran together; the row's hover has
-- a leaf of paper under it with a line for everyone of the group the diary
-- knows.
--
-- The strip is the margin's own (ns.UI.PaperStrip, UI/Paper/Strip.lua), as
-- the user chose (8 Dec 2026: "Real margin strip. Tags need to be directly
-- visible, e.g. with a red border like our foe toast does it."): its
-- stock, its cut, its tape, its turn. In the hand a person's tags, under
-- them the runs (UI/Words/GroupFinder.lua); round someone tagged foe or
-- avoid, the reunion toast's red double rule.
--
-- The panel is Blizzard's, and stays so:
--   - Nothing is written on a Blizzard frame and no Blizzard function is
--     replaced. Two hooksecurefuncs: after LFGBrowseSearchEntry_Update(row)
--     (it fills a row each time it is shown, reused or its listing moves)
--     and after LFGBrowseSearchEntryTooltip_UpdateAndShow(tip, resultID).
--   - What we draw is our own frames: a holder per row, kept by row in a
--     weak table and parented to the row so it scrolls and is clipped with
--     it, and one leaf parented to Blizzard's hover frame so it comes and
--     goes with it. Of Blizzard's frames we only read: a row's size and
--     where its words end, the hover's edges.
--   - They take no mouse and hold no button anyone could land on: the
--     holder and the leaf are plain frames with the mouse off, and the
--     strip is laid `still` (its one button hidden). The row's clicks, its
--     hover and its selection are Blizzard's. So no pad scope either:
--     nothing here is reached (/controller-support, rule 4).
--   - Everything a hook runs is inside a pcall. An error of ours hides our
--     slip and is kept (GroupFinder.lastError); it never reaches the list.
--   - A listing gives names and nothing else, and in a chat lockdown they
--     are secret: a secret or unloaded name is never compared, says
--     nothing, and is asked again when the client updates the row.
--   - No strip on the player's own listing, none where nobody is known,
--     and with the setting off (`groupFinder`) not even the hooks are set.
--
-- Cost: a name is resolved once and kept (Names.Find, then People.Stats and
-- Instances.Shared for those it found) until the next search's results
-- come or the diary's data moves on; a row whose words and room are what
-- they were is not laid again.
--
--   GroupFinder.Refresh()        the setting changed: lay or put away
--   GroupFinder.Reset()          forget who was resolved
--   and for the tests: Hook, Row(row), Hover(tip, resultID), Settle(),
--   Strip(row), Holder(row), Leaf(), STRIP, WARN, LEAF, lastError

local addonName, ns = ...

local Style = ns.Style
local FONT = Style.FONT

local GroupFinder = {}
ns.UI.GroupFinder = GroupFinder

local BLIZZARD = "Blizzard_GroupFinder_VanillaStyle"

-- The strip on a row, in the row's own coordinates (x right, y down; a row
-- is 445 by 72 in the client, 52 where the list is not nested). Its right
-- end `right` px in from the row's right (x 264: 4 short of where five
-- role icons begin, and "Roles:" on a solo row), its foot `foot` px up
-- from the row's. It may be as wide as the gap after Blizzard's own words,
-- `clear` px after the longest of them, and at most `most`; a gap under
-- `least` is no gap, and then the shortest form of its words is laid over
-- the words' tails (never the role icons). Where Blizzard's words cannot be
-- read they are taken to end `words` px along. Rows under `tall` high are
-- the short row, with room for the line in the hand only. It turns at most
-- `turn` degrees (the margin's 1.4 would take a long slip's ends out of
-- the row); its tape `tapeAt` of the way along, over the gap and not over
-- the words. On a delisted listing it is at `delisted` alpha, as Blizzard
-- greys the row. Its holder lies `level` frame levels over the row.
local STRIP = { right = 181, foot = 4, clear = 6, least = 70, most = 200, tall = 60, turn = 0.8, tapeAt = 0.8,
    words = 150, delisted = 0.5, level = 3 }
-- The warning's double rule round a slip: the reunion toast's (WARN_RULE,
-- UI/Windows/Reunion/Toast.lua: 4 in, 2 wide, 2 apart, 1 wide, rubric at
-- .85) scaled to a slip, whose margins are 4 to 8 px. It ends 4.75 px in,
-- clear of the writing. A torn end has no straight edge to follow: there
-- the rule stands `torn` px further in.
local WARN = { inset = 1.5, outer = 1.5, gap = 1, inner = 0.75, alpha = 0.85, torn = 4 }
-- The leaf beside Blizzard's hover, in its own coordinates (x right, y
-- down): `w` wide and as tall as its lines, `margin` each side, turned
-- `turn` degrees (straight laid flat). The heading's middle `head` down
-- after a lozenge `lozenge` across; the first name's middle `first` down;
-- under a name its lines, the first `name` px on and one every `line`, at
-- most `lines`; `block` px from a person's last line to the next name;
-- `foot` px of paper under the last line. Their tags `tags` px after the
-- name. At most `most` people, then a line for the rest. Its stock is the
-- hint slip's: paper lying off the book. Under Blizzard's frame `dx` px in
-- and `gap` px away; `screen` px clear of the screen's edge. Its warning
-- rule is the toast's, at the toast's size.
local LEAF = { w = 214, margin = 14, turn = -1.2, head = 18, lozenge = 5, first = 41, name = 15, line = 13,
    lines = 2, block = 21, foot = 15, tags = 7, most = 5, paper = { 0.91, 0.84, 0.66 }, dx = 2, gap = 6,
    screen = 8, rule = { inset = 4, outer = 2, gap = 2, inner = 1, alpha = 0.85 } }
-- A slip off a pad: no folds, hardly crumpled, its corners curling a
-- little (the hint slip's, UI/Paper/HintSlip.lua).
local CREASE = {
    columns = { 0, 0.1, 0.9, 1 },
    rows = { 0, 0.16, 0.84, 1 },
    folds = { columns = {}, rows = {} },
    crumple = 0.35, drift = 0.3, edge = 0.5, nick = 0, wander = 0, shift = 0, lean = 0,
    curl = { lift = 3, pull = 2 },
}
-- A listing of more people than this names none of them (Blizzard's own
-- hover stops there too).
local MEMBERS = 10

GroupFinder.STRIP, GroupFinder.WARN, GroupFinder.LEAF = STRIP, WARN, LEAF

-- On unless switched off. Before the saved data is there, off.
local function On()
    return ns.db ~= nil and ns.Setting("groupFinder") ~= false
end

--------------------------------------------------------------------------
-- Who is listed
--------------------------------------------------------------------------

-- Everyone resolved since the last search's results: [name] = a person, or
-- false for a name the diary does not have. Kept only as long as the data
-- it was read from (ns.dataVersion): someone added to the diary while the
-- list is open gets their strip at the row's next update.
-- A stranger who whispers or trades while the list is open gets none until
-- the next search or the next move of ns.dataVersion: the `false` kept for
-- their name stands till then. Accepted, and on purpose the memory is not
-- dropped on ns.seenVersion as well: that moves with every sighting, and
-- each drop would have the wide name index (Core/Names.lua) built again.
local people, version = {}, nil
-- Every listing judged since then, by its result's id: the listing, or
-- false for one of strangers. Kept only where every name of it read plain
-- (one not loaded yet is asked again with the row's next update), dropped
-- with the people, and for one result when the client says it changed
-- (LFG_LIST_SEARCH_RESULT_UPDATED). So a row filled again for the same
-- result costs one read of its info and no more.
local listings = {}

function GroupFinder.Reset()
    people, listings, version = {}, {}, nil
end

-- Both only as long as the data they were read from.
local function Current()
    if version ~= ns.dataVersion then
        people, listings, version = {}, {}, ns.dataVersion
    end
end

-- A listed name as someone in the diary, or nil. A secret name, or one the
-- client has not loaded, is nobody for now and is not remembered: it is
-- asked again with the row's next update.
local function Person(name)
    if ns.IsSecret(name) or type(name) ~= "string" then return nil end
    Current()
    local known = people[name]
    if known ~= nil then return known or nil end

    -- Stage 2 (`groupFinderStrangers`, on unless switched off): the name
    -- is asked wide, which also finds run mates and people dealt with
    -- lately. Off, it is asked as stage 1 asked it.
    local wide = ns.Setting("groupFinderStrangers") ~= false
    local guid
    if wide then guid = ns.Names.Find(name, true) else guid = ns.Names.Find(name) end
    if not guid then
        people[name] = false
        return nil
    end
    if not ns.Diary.IsDiary(guid) then
        -- Someone the diary knows without holding them. All that is asked
        -- about them is their runs and their dealings: never People.Stats
        -- or their character record, which for someone known only from a
        -- run could unpack a packed stranger. With neither a run nor a
        -- dealing (it should not happen) they are nobody.
        local shared = ns.Instances.Shared(guid)
        local Dealings = ns.Interactions.Dealings
        local dealings = Dealings and Dealings(guid) or nil
        if type(dealings) ~= "table" or type(dealings.kinds) ~= "table" then dealings = { total = 0, kinds = {} } end
        if not wide or ((shared.total or 0) <= 0 and (dealings.total or 0) <= 0) then
            people[name] = false
            return nil
        end
        local stranger = { guid = guid, name = name, stranger = true, tags = {}, shared = shared,
            dealings = dealings }
        people[name] = stranger
        return stranger
    end
    local stats = ns.People.Stats(guid)
    local entry = stats and stats.entry or ns.Diary.Get(guid) or {}
    local person = {
        guid = guid,
        name = name,
        tags = entry.tags or {},
        relationship = entry.relationship,
        shared = ns.Instances.Shared(guid),
        timesMet = stats and stats.timesMet or 0,
        lastMet = stats and stats.lastMet or nil,
    }
    person.warning = ns.UI.GroupFinderText.Warning(person.tags)
    people[name] = person
    return person
end

-- A listing as the words take it: its leader where the diary has them, the
-- other members it has, and the dungeons it is for (by map: a dungeon's
-- wings share one, and are counted as the dungeon). nil where it has
-- nobody of the diary's. And whether all of it read: every name a plain
-- string, every member there. Only then may the answer be kept.
local function Plainly(name)
    return not ns.IsSecret(name) and type(name) == "string"
end

local function Listing(id, info)
    local read = Plainly(info.leaderName)
    local leader = Person(info.leaderName)
    local members, seen = {}, {}
    if leader then seen[leader.guid] = true end

    local n = info.numMembers
    if ns.IsSecret(n) or type(n) ~= "number" then
        read = false
    elseif n > 1 and n <= MEMBERS then
        for i = 1, n do
            local member = C_LFGList.GetSearchResultPlayerInfo(id, i)
            if ns.IsSecret(member) or type(member) ~= "table" or ns.IsSecret(member.isLeader) then
                read = false
            elseif member.isLeader ~= true then
                read = read and Plainly(member.name)
                local person = Person(member.name)
                if person and not seen[person.guid] then
                    seen[person.guid] = true
                    members[#members + 1] = person
                end
            end
        end
    end
    if not leader and #members == 0 then return nil, read end

    -- The diary's own before the strangers, among the members and on the
    -- leaf (`people`: everyone known, the leader first of their kind).
    local own, others, people = {}, {}, {}
    for _, person in ipairs(members) do
        local list = person.stranger and others or own
        list[#list + 1] = person
    end
    members = {}
    if leader and not leader.stranger then people[1] = leader end
    for _, person in ipairs(own) do
        members[#members + 1] = person
        people[#people + 1] = person
    end
    if leader and leader.stranger then people[#people + 1] = leader end
    for _, person in ipairs(others) do
        members[#members + 1] = person
        people[#people + 1] = person
    end

    local maps = {}
    local activities = info.activityIDs
    if not ns.IsSecret(activities) and type(activities) == "table" then
        for _, activity in ipairs(activities) do
            -- A secret id is not asked about: the call would throw.
            activity = ns.Plain(activity)
            local about = activity ~= nil and C_LFGList.GetActivityInfoTable(activity) or nil
            local map = (not ns.IsSecret(about) and type(about) == "table") and ns.Plain(about.mapID) or nil
            if map ~= nil then maps[map] = true end
        end
    else
        read = false
    end
    -- `rows`: its slip's words by row height, said once (Lay).
    return { leader = leader, members = members, people = people, maps = maps, rows = {} }, read
end

-- A row's or a hover's listing: nil for the setting off, no result, the
-- player's own listing (or one that will not say whose it is) and a
-- listing of strangers. Its info with it.
local function Read(id)
    if not On() then return nil end
    id = ns.Plain(id)
    if id == nil then return nil end
    local info = C_LFGList.GetSearchResultInfo(id)
    if ns.IsSecret(info) or type(info) ~= "table" then return nil end
    if ns.Plain(info.hasSelf, true) == true then return nil end
    Current()
    local kept = listings[id]
    if kept ~= nil then return kept or nil, info end
    local listing, read = Listing(id, info)
    if read then listings[id] = listing or false end
    return listing, info
end

--------------------------------------------------------------------------
-- The strip on a row
--------------------------------------------------------------------------

-- Our frame per row. Weak, so a row the client drops takes it along;
-- nothing is kept on the row itself.
local holders = setmetatable({}, { __mode = "k" })

-- A holder the size of its row, and the strip on it. The strip's hooks
-- draw the warning's rule: `plan` hands the note's warning on, `draw` inks
-- two boxes round the slip as laid, turned with it.
local function Holder(row)
    local holder = holders[row]
    if holder then return holder end

    holder = CreateFrame("Frame", nil, row)
    holder:SetAllPoints(row)
    holder:SetFrameLevel(row:GetFrameLevel() + STRIP.level)
    -- The row's clicks, its hover and its selection stay the row's.
    holder:EnableMouse(false)

    local rules = {}
    local hooks = {}
    function hooks.plan(_, note) return note.warning end
    function hooks.draw(strip, warning, w, h)
        local used = 0
        local function Rule(lx, ly, rw, rh)
            used = used + 1
            local rule = rules[used]
            if not rule then
                rule = strip:CreateTexture(nil, "ARTWORK", nil, 0)
                if rule.SetSnapToPixelGrid then
                    rule:SetSnapToPixelGrid(false)
                    rule:SetTexelSnappingBias(0)
                end
                rules[used] = rule
            end
            local R = Style.RUBRIC
            rule:SetColorTexture(R[1], R[2], R[3], WARN.alpha)
            strip:Lay(rule, lx, ly, rw, rh)
            rule:Show()
        end
        -- A box `inset` px in, its line `width` px, from the slip's middle
        -- (y down); its right side further in where that end was torn off.
        local function Box(inset, width)
            local x0, x1 = -w / 2 + inset, w / 2 - inset - (strip.torn and WARN.torn or 0)
            local y0, y1 = -h / 2 + inset, h / 2 - inset
            Rule((x0 + x1) / 2, y0 + width / 2, x1 - x0, width)
            Rule((x0 + x1) / 2, y1 - width / 2, x1 - x0, width)
            Rule(x0 + width / 2, 0, width, y1 - y0 - 2 * width)
            Rule(x1 - width / 2, 0, width, y1 - y0 - 2 * width)
        end
        if warning then
            Box(WARN.inset, WARN.outer)
            Box(WARN.inset + WARN.outer + WARN.gap, WARN.inner)
        end
        for i = used + 1, #rules do rules[i]:Hide() end
        -- For the tests: whether it is ruled as laid.
        strip.warned = warning ~= nil
    end

    holder.strip = ns.UI.PaperStrip(holder, hooks)
    holders[row] = holder
    return holder
end

local function PutAway(row)
    local holder = holders[row]
    if holder then
        holder.key, holder.same = nil, nil
        holder:Hide()
    end
end

-- Whose right ends bound the strip's room: on the tall row what lies
-- beside it (the activity and the playstyle; the name's line is over it),
-- on the short row every word.
local BESIDE = {
    [true] = { "ActivityName", "PlaystyleLabel" },
    [false] = { "Name", "Level", "ClassIcon", "DiscordIcon", "NewPlayerFriendlyIcon", "ActivityName" },
}

-- How far along the row Blizzard's words reach (px from its left), read
-- off its own regions; STRIP.words where they will not say.
local function Ends(row, tall)
    local left = ns.Plain(row:GetLeft())
    if type(left) ~= "number" then return nil end
    local far
    for _, key in ipairs(BESIDE[tall]) do
        local region = row[key]
        if type(region) == "table" and region:IsShown() then
            local right = ns.Plain(region:GetRight())
            if type(right) == "number" then far = math.max(far or 0, right - left) end
        end
    end
    return far
end

-- That, and whether it was read (and not taken as STRIP.words).
local function Reach(row, tall)
    local ok, reach = pcall(Ends, row, tall)
    if ok and type(reach) == "number" then return reach, true end
    return STRIP.words, false
end

-- The strip laid on `row` for `listing`.
local function Lay(row, listing, delisted)
    local holder = Holder(row)
    local strip = holder.strip
    local rowW, rowH = row:GetWidth(), row:GetHeight()
    local tall = rowH >= STRIP.tall
    local flat = ns.Setting("flatSheets") == true

    holder:SetAlpha(delisted and STRIP.delisted or 1)
    -- The row filled again with what it had (the usual case): the same
    -- listing on a row the same size, its room read last time. Nothing is
    -- measured or said again.
    local same = holder.same
    if holder.key and holder:IsShown() and same and same.listing == listing and same.read
        and same.w == rowW and same.h == rowH and same.flat == flat then
        return holder
    end

    local text = listing.rows[tall]
    if not text then
        text = ns.UI.GroupFinderText.Row(listing, tall)
        listing.rows[tall] = text
    end
    local names, whats = text.names, text.whats

    local right = rowW - STRIP.right
    local reach, read = Reach(row, tall)
    local gap = math.min(STRIP.most, math.floor(right - reach - STRIP.clear))
    holder.same = { listing = listing, read = read, w = rowW, h = rowH, flat = flat }

    -- As it was (the same person, words and room, judged anew): not laid
    -- again. The person is in it: a row handed to another leader with the
    -- same words gets that one's slip, its own turn and cut.
    local who = (listing.leader or listing.members[1]).guid
    local key = table.concat({ who, names[1], whats[1] or "", tostring(text.warning), gap, rowW, rowH,
        tostring(flat) }, "\1")
    if holder.key == key and holder:IsShown() then return holder end

    -- The same slip for the same person each time: its turn, its cut.
    local seed = "groupfinder:" .. who
    local function Try(hand, under, x, y, width)
        -- A stranger's hand in the plainer ink (the strip's own for one).
        strip:SetNote({ name = hand[1], names = hand, what = under[1], whats = under, lines = 1,
            strong = not text.plain,
            seed = seed, turn = STRIP.turn, tapeAt = STRIP.tapeAt, still = true, warning = text.warning })
        local w, h = strip:Layout(x, y, width)
        -- Whether its words are whole: the hand's line inside its margins,
        -- and the line under it one of its forms, not one cut at the edge.
        local l, _, r = strip:Pad()
        local box = strip.inkBoxes.name
        local whole = (box[3] - box[1]) <= w - l - r + 1
        if whole and #under > 0 then
            local said = strip:What()
            whole = false
            for _, form in ipairs(under) do
                if said == form then
                    whole = true
                    break
                end
            end
        end
        return whole, w, h
    end

    -- The widest words the gap holds; where it holds none, the shortest,
    -- laid over the tails of Blizzard's.
    local width, hand, under = gap, names, whats
    local whole, w, h = false, 0, 0
    if gap >= STRIP.least then whole, w, h = Try(hand, under, 0, 0, width) end
    if not whole then
        width, hand, under = STRIP.most, { names[#names] }, { whats[#whats] }
        whole, w, h = Try(hand, under, 0, 0, width)
        holder.covers = true
    else
        holder.covers = false
    end
    -- Its right end and its foot where STRIP says.
    Try(hand, under, right - w, rowH - STRIP.foot - h, width)

    holder.key = key
    holder:Show()
    return holder
end

-- After Blizzard has filled `row`.
local function Row(row)
    local listing, info = Read(row.resultID)
    if not listing then return PutAway(row) end
    return Lay(row, listing, ns.Plain(info.isDelisted, false) == true)
end

--------------------------------------------------------------------------
-- The leaf beside the hover
--------------------------------------------------------------------------

local leaf

local function Build(tip)
    local host = CreateFrame("Frame", nil, tip)
    host:EnableMouse(false)
    host:Hide()

    local Lamp = ns.UI.Light
    local view, K = ns.UI.LooseSheet(host, LEAF.w, 100, { crease = CREASE, quiet = true, paper = LEAF.paper,
        ground = Lamp and Lamp.GROUND.world })
    local S = view.sheet
    -- It lies over the game beside a list: neither it nor the room round
    -- it takes the mouse.
    view:EnableMouse(false)
    S:EnableMouse(false)
    host.view, host.K, host.tip = view, K, tip

    host.lozenge = Style.Lozenge(S, "ARTWORK", LEAF.lozenge, Style.RUBRIC)
    host.heading = Style.Text(S, FONT.headingRubric)
    host.more = Style.Text(S, FONT.small)
    host.names, host.tags, host.lines = {}, {}, {}

    -- The warning's double rule, cut along the paper's mesh and lit with
    -- it, as the toast's.
    local rules = K.Pool("ARTWORK", 0)
    local function Rule(x0, y0, x1, y1)
        local R = Style.RUBRIC
        K.Split(x0, y0, x1, y1, function(a, b, c, d, light)
            local texture = rules:Next()
            texture:SetColorTexture(R[1] * light, R[2] * light, R[3] * light, LEAF.rule.alpha)
            K.Bend(texture, a, b, c, d)
        end)
    end
    local function Box(inset, width, H)
        local x0, y0, x1, y1 = inset, inset, LEAF.w - inset, H - inset
        Rule(x0, y0, x1, y0 + width)
        Rule(x0, y1 - width, x1, y1)
        Rule(x0, y0 + width, x0 + width, y1 - width)
        Rule(x1 - width, y0 + width, x1, y1 - width)
    end

    local function Text(pool, i, font)
        local text = pool[i]
        if not text then
            text = Style.Text(S, font)
            pool[i] = text
        end
        text:Show()
        return text
    end

    -- Everyone of `listing` the diary knows, the leader first.
    function host:Write(listing)
        local Words = ns.UI.GroupFinderText
        local M, width = LEAF.margin, LEAF.w - 2 * LEAF.margin
        local list = listing.people
        local shown = math.min(#list, LEAF.most)

        -- What each says, wrapped, and how tall that makes the leaf.
        local now = ns.Now()
        local blocks, warned = {}, false
        local y, last = LEAF.first, LEAF.first
        for i = 1, shown do
            local words = Words.Person(list[i], listing.maps, now)
            local lines = K.Wrap(words.what or "", width, FONT.small)
            for k = LEAF.lines + 1, #lines do lines[k] = nil end
            blocks[i] = { words = words, lines = lines, y = y }
            warned = warned or list[i].warning ~= nil
            last = y + (#lines > 0 and (LEAF.name + (#lines - 1) * LEAF.line) or 0)
            y = last + LEAF.block
        end
        local rest = #list - shown
        if rest > 0 then last = y end
        local H = last + LEAF.foot

        self.h, self.shown, self.rest, self.warned = H, shown, rest, warned
        self:SetSize(LEAF.w, H)
        K.Reshape(LEAF.w, H)
        K.Fall("groupfinder", (ns.Setting("flatSheets") == true) and 0 or math.rad(LEAF.turn))
        K.Lay()

        rules:Begin()
        if warned then
            local R = LEAF.rule
            Box(R.inset, R.outer, H)
            Box(R.inset + R.outer + R.gap, R.inner, H)
        end
        rules:Finish()

        K.Place(self.lozenge, M, LEAF.head - LEAF.lozenge / 2, LEAF.lozenge, LEAF.lozenge, math.pi / 4)
        self.heading:SetText(Style.Upper(Words.Heading()))
        K.PlaceText(self.heading, M + LEAF.lozenge + 6, LEAF.head)

        local INK = Style.INK
        local line = 0
        for i, block in ipairs(blocks) do
            -- A stranger's name in the plainer ink; a diary entry's strong
            -- again where the line was a stranger's last time.
            local name = Text(self.names, i, FONT.strong)
            local N = block.words.plain and Style.INK or Style.INK_STRONG
            name:SetTextColor(N[1], N[2], N[3])
            name:SetText(block.words.name)
            local left, w = K.PlaceText(name, M, block.y)
            -- Their tags after the name, in capitals in their inks: all of
            -- them, or the first where all will not fit, or none.
            local tags = Text(self.tags, i, FONT.heading)
            local room = LEAF.w - M - (left + w + LEAF.tags)
            tags:SetText(block.words.tags or "")
            if block.words.tags and K.Width(tags) > room then tags:SetText(block.words.first) end
            if block.words.tags and K.Width(tags) <= room then
                K.PlaceText(tags, left + w + LEAF.tags, block.y + 1)
            else
                tags:Hide()
            end
            for k, words in ipairs(block.lines) do
                line = line + 1
                local text = Text(self.lines, line, FONT.small)
                text:SetTextColor(INK[1], INK[2], INK[3])
                text:SetText(words)
                K.PlaceText(text, M, block.y + LEAF.name + (k - 1) * LEAF.line)
            end
        end
        for i = #blocks + 1, #self.names do self.names[i]:Hide() end
        for i = #blocks + 1, #self.tags do self.tags[i]:Hide() end
        for i = line + 1, #self.lines do self.lines[i]:Hide() end

        if rest > 0 then
            self.more:SetText(Words.More(rest))
            K.PlaceText(self.more, M, last)
            self.more:Show()
        else
            self.more:Hide()
        end
    end

    return host
end

-- Where the leaf lies by Blizzard's frame: under it, above it where the
-- screen's foot is too near, beside it where its head is too; nowhere
-- where none has room (the row's strip has said the main thing). The
-- screen in the hover's own units. Where the frame will not say where it
-- is, under.
local function Place(host)
    local tip = host.tip
    local W, H, L = LEAF.w, host.h or 0, LEAF
    local spot = "under"
    pcall(function()
        local scale = (UIParent:GetEffectiveScale() or 1) / (tip:GetEffectiveScale() or 1)
        local top, bottom, right = ns.Plain(tip:GetTop()), ns.Plain(tip:GetBottom()), ns.Plain(tip:GetRight())
        local screenTop, screenRight = UIParent:GetTop(), UIParent:GetRight()
        if type(top) ~= "number" or type(bottom) ~= "number" or type(right) ~= "number"
            or type(screenTop) ~= "number" or type(screenRight) ~= "number" then return end
        if bottom - L.gap - H >= L.screen then
            spot = "under"
        elseif top + L.gap + H <= screenTop * scale - L.screen then
            spot = "above"
        elseif right + L.gap + W <= screenRight * scale - L.screen then
            spot = "beside"
        else
            spot = nil
        end
    end)

    host.spot = spot
    host:ClearAllPoints()
    if spot == "above" then
        host:SetPoint("BOTTOMLEFT", tip, "TOPLEFT", L.dx, L.gap)
    elseif spot == "beside" then
        host:SetPoint("TOPLEFT", tip, "TOPRIGHT", L.gap, 0)
    else
        host:SetPoint("TOPLEFT", tip, "BOTTOMLEFT", L.dx, -L.gap)
    end
    host:SetAlpha(1)
    host:SetShown(spot ~= nil)
end

-- Blizzard shows its hover and only then moves it to the row
-- (LFGBrowseSearchEntry_OnEnter), so at the hook its place is the last
-- row's. The leaf is anchored to it, unseen, and placed on the next frame.
local function Placing(self)
    self:SetScript("OnUpdate", nil)
    Place(self)
end

-- For the tests, which have no next frame: placed now.
function GroupFinder.Settle()
    if leaf and leaf.pending then
        leaf.pending = nil
        Placing(leaf)
    end
end

local function PutLeafAway()
    if leaf then
        leaf.pending, leaf.id = nil, nil
        leaf:SetScript("OnUpdate", nil)
        leaf:Hide()
    end
end

-- After Blizzard has filled and shown its hover `tip` for a result.
local function Hover(tip, id)
    local listing = Read(id)
    if not listing or type(tip) ~= "table" then return PutLeafAway() end

    leaf = leaf or Build(tip)
    if leaf.tip ~= tip then
        leaf:SetParent(tip)
        leaf.tip = tip
    end
    leaf:Write(listing)
    -- Unseen until placed, where it is another listing's than it showed.
    local plain = ns.Plain(id)
    if leaf.id ~= plain or not leaf:IsShown() then
        leaf:ClearAllPoints()
        leaf:SetPoint("TOPLEFT", tip, "BOTTOMLEFT", LEAF.dx, -LEAF.gap)
        leaf:SetAlpha(0)
    end
    leaf.id = plain
    leaf.pending = true
    leaf:Show()
    leaf:SetScript("OnUpdate", Placing)
end

--------------------------------------------------------------------------
-- The hooks
--------------------------------------------------------------------------

-- An error of ours, kept; never raised into Blizzard's list.
-- Said once each to someone debugging (ns.Debug), not once a row.
local said = {}
local function Failed(err)
    local text = ns.IsSecret(err) and "<secret>" or tostring(err)
    GroupFinder.lastError = text
    if not said[text] then
        said[text] = true
        ns.Debug("group finder: %s", text)
    end
end

local function OnRow(row)
    local ok, err = pcall(Row, row)
    if not ok then
        Failed(err)
        pcall(PutAway, row)
    end
end

local function OnHover(tip, id)
    local ok, err = pcall(Hover, tip, id)
    if not ok then
        Failed(err)
        pcall(PutLeafAway)
    end
end

local hooked = false

-- Set once the panel is loaded (it loads on demand) and the setting is on.
-- A hook cannot be taken back: switched off later, it returns at once.
function GroupFinder.Hook()
    if hooked then return true end
    if not On() or type(_G.LFGBrowseSearchEntry_Update) ~= "function" then return false end
    hooksecurefunc("LFGBrowseSearchEntry_Update", OnRow)
    if type(_G.LFGBrowseSearchEntryTooltip_UpdateAndShow) == "function" then
        hooksecurefunc("LFGBrowseSearchEntryTooltip_UpdateAndShow", OnHover)
    end
    hooked = true
    return true
end

-- Every listing's row there is: the open list's frames (asked of
-- Blizzard's list, read only; its headings have no result and are passed
-- over) and any row we hold a strip for.
local function Rows(fn)
    local seen = {}
    pcall(function()
        local browse = _G.LFGBrowseFrame
        local box = type(browse) == "table" and browse.ScrollBox or nil
        if type(box) ~= "table" then return end
        box:ForEachFrame(function(row)
            if type(row) ~= "table" or seen[row] then return end
            local id = row.resultID
            if ns.IsSecret(id) or id == nil then return end
            seen[row] = true
            fn(row)
        end)
    end)
    for row in pairs(holders) do
        if not seen[row] then fn(row) end
    end
end

-- The setting changed: every row judged again (off: put away). Switched
-- on with the list open, its rows get their strips at once, not at the
-- next scroll.
function GroupFinder.Refresh()
    GroupFinder.Reset()
    GroupFinder.Hook()
    Rows(OnRow)
    if not On() then PutLeafAway() end
end

-- What the hooks run, guarded as they are, and what they made: for the
-- tests.
GroupFinder.Row, GroupFinder.Hover = OnRow, OnHover
function GroupFinder.Holder(row) return holders[row] end
function GroupFinder.Strip(row)
    local holder = holders[row]
    return holder and holder:IsShown() and holder.strip or nil
end
function GroupFinder.Leaf() return leaf end

ns.On("ADDON_LOADED", function(_, name)
    if name == BLIZZARD then GroupFinder.Hook() end
end)
ns.On("PLAYER_LOGIN", function() GroupFinder.Hook() end)
-- A search's results: the people anew.
ns.On("LFG_LIST_SEARCH_RESULTS_RECEIVED", function() GroupFinder.Reset() end)
-- One result changed (someone joined or left, it was delisted): judged
-- anew. Blizzard's row hears the same event and fills itself again, before
-- or after this: so its row is judged here once more, with the listing
-- forgotten, whichever came first. Where this runs first, the room was
-- measured against the words Blizzard had on the row before (a name line
-- still empty, say), so what the holder remembers of that is cleared: the
-- hook's own pass, after the row is filled, measures once more (and lays
-- again only if the room or the words moved).
ns.On("LFG_LIST_SEARCH_RESULT_UPDATED", function(_, id)
    id = ns.Plain(id)
    if id == nil then return end
    listings[id] = nil
    if not hooked then return end
    Rows(function(row)
        if ns.Plain(row.resultID) == id then
            OnRow(row)
            local holder = holders[row]
            if holder then holder.same = nil end
        end
    end)
end)
ns.On("SD_SETTING_CHANGED", function(_, key)
    if key == "groupFinder" or key == "groupFinderStrangers" then GroupFinder.Refresh() end
end)
