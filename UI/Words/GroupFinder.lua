-- The words on the group finder's slips (UI/Blizzard/GroupFinder.lua;
-- dossier: group-finder-slips, proposal: group-finder-slips-ui, "Chosen").
--
-- A listing names its people, so the slip does not: it says what they are
-- to you. In the hand, a person's tags, each in its own ink, someone to
-- avoid and a foe first (the toast's order for a group); under them, what
-- you ran together, the dungeon the listing is for before any other, or
-- without a shared run how often you met. Where the diary knows only
-- members of the group, how many.
--
-- A row has little room, so everything comes in forms, longest first, and
-- the slip lays the widest that fit (the strip's `names` and `whats`).
--
-- What it is given (UI/Blizzard/GroupFinder.lua makes them):
--   person   { guid, name (as listed), tags, relationship, shared
--            (Instances.Shared), timesMet, lastMet, warning ("avoid",
--            "foe" or nil) }
--   listing  { leader (a person or nil), members (the known ones who are
--            not the leader), maps ({ [mapID] = true }: what it is for) }
--
-- Stage 2: someone the diary knows without holding them (a run mate, or
-- someone dealt with lately) is a person with `stranger` true, no tags,
-- and `dealings` (Interactions.Dealings) beside `shared`. Their slip says
-- what they are to you in a word or two and, without a shared run, the
-- dealing spelled out: each row kind's own words (its `reason`, else its
-- `dealt` mark, Core/Rows.lua), so no feature is named here; where a kind
-- has none, or there are more kinds than fit, the count.
--
-- The words are the ledger's (/copywriter): figures, "twice", no full
-- stop. "Met N times" is the unit tooltip's and "someone to avoid", "a
-- foe" the reunion toast's.

local addonName, ns = ...

local L, Fmt = ns.L, ns.Fmt

local Style = ns.Style
local Format = ns.UI.Format

local Text = {}
ns.UI.GroupFinderText = Text

-- The tags that warn, in the order they matter in a group (as the reunion
-- toast's, UI/Windows/Reunion/Words.lua).
local WARNINGS = { "avoid", "foe" }
Text.WARNINGS = WARNINGS

-- The first of the warning tags someone has, or nil.
function Text.Warning(tags)
    for _, warning in ipairs(WARNINGS) do
        for _, tag in ipairs(tags or {}) do
            if tag == warning then return warning end
        end
    end
    return nil
end

-- Tags in the order the slip writes them: the warnings first, then as the
-- player gave them.
local function Ordered(tags)
    local out, seen = {}, {}
    for _, warning in ipairs(WARNINGS) do
        for _, tag in ipairs(tags or {}) do
            if tag == warning and not seen[tag] then
                out[#out + 1] = tag
                seen[tag] = true
            end
        end
    end
    for _, tag in ipairs(tags or {}) do
        if not seen[tag] then
            out[#out + 1] = tag
            seen[tag] = true
        end
    end
    return out
end

-- A tag as the player reads it, in its own ink (in capitals on the leaf,
-- as the toast writes them).
local function Inked(tag, capitals)
    local colour = Style.TAG_COLORS[tag] or Style.TAG_DEFAULT
    local label = ns.Diary.TagLabel(tag)
    if capitals then label = Style.Upper(label) end
    return "|cff" .. Style.HexOf(colour) .. label .. "|r"
end

-- The line in the hand for someone the diary knows, longest first: all
-- their tags; then fewer and a count of the rest, down to the first alone;
-- without tags, what they are to you; without that, that they are in it.
local function Hands(person)
    if person.stranger then
        -- What a stranger is to you, in the hand: someone you ran a dungeon
        -- with (Recently nearby's "Grouped with you", for a run), or someone
        -- you only dealt with (the house's word for a meeting: the toast's
        -- "You've crossed paths").
        if person.shared and person.shared.total > 0 then return { L["Ran with you"] } end
        return { L["Crossed paths"] }
    end
    local tags = Ordered(person.tags)
    if #tags == 0 then
        if type(person.relationship) == "string" and person.relationship ~= "" then
            return { person.relationship }
        end
        -- The hand's line for a diary entry with no tag and no relationship.
        return { L["In your diary"] }
    end
    local inked = {}
    for i, tag in ipairs(tags) do inked[i] = Inked(tag) end
    local forms = { table.concat(inked, ", ") }
    for keep = #tags - 1, 1, -1 do
        local rest = #tags - keep
        -- Some tags written out, the rest counted ("avoid, friend and 3 more"):
        -- Format.MORE's words.
        forms[#forms + 1] = ns.Plural(rest, L["%1$s and %2$d more|%1$s and %2$d more##plural"],
            table.concat(inked, ", ", 1, keep), rest)
    end
    return forms
end

-- The run the slip names first: one the listing is for (the most run of
-- them, as `runs` is sorted), else the most run of all.
local function First(shared, maps)
    for _, run in ipairs(shared.runs) do
        if run.instanceID ~= nil and maps and maps[run.instanceID] then return run end
    end
    return shared.runs[1]
end

-- "Razorfen Downs twice".
local function Run(run)
    return Fmt(L["%1$s %2$s##a dungeon, how often"], run.name or L["A dungeon"], Format.Times(run.count))
end

-- A `dealt` mark in words, as a clause that can follow another (a kind's
-- `reason` is one: "they killed you"). Recently nearby's words for the
-- marks, with the subject the reasons carry: a second clause without one
-- would take the first's ("You killed them 3 days ago, talked with you").
local DEALT = { together = L["they grouped with you"], trade = L["they traded with you"],
    talk = L["they talked with you"] }

-- What a row kind was, in its own words, or nil where it has none.
local function Kind(kind)
    local spec = ns.Rows.Get(kind)
    return spec.reason or (spec.dealt and DEALT[spec.dealt]) or nil
end

-- Every kind of a stranger's dealings in words, or nil where one has none.
local function Kinds(dealings)
    local words = {}
    for i, kind in ipairs(dealings.kinds) do
        words[i] = Kind(kind.type)
        if not words[i] then return nil end
    end
    return words
end

-- `text`, then when: "... 3 days ago", or past two months "... on 6 Oct 2026".
local function When(text, time, now)
    local when, dated = Format.Ago(time, now)
    -- A dealing and when it was ("They traded with you 3 days ago" / "... on 6 Oct 2026").
    return Fmt(dated and L["%1$s on %2$s##a dealing, when"] or L["%1$s %2$s##a dealing, when"], text, when)
end

-- `text`, then when the last was: "..., last yesterday" (the runs' words,
-- under their own context: "last" may agree with another noun elsewhere).
local function Last(text, time, now)
    if not time or time <= 0 then return text end
    local when, dated = Format.Ago(time, now)
    return Fmt(dated and L["%1$s, last on %2$s##dealings, when"] or L["%1$s, last %2$s##dealings, when"], text, when)
end

-- Every dealing with a stranger, counted ("7 interactions", the Memory
-- page's words): the short form, and the only one where the kinds cannot
-- be spelled out.
local function Counted(dealings)
    return ns.Plural(dealings.total, L["%d interaction|%d interactions##plural"])
end

-- One kind of dealing said whole: once, with when; several times, how
-- often and when the last was. And the same without when.
local function Dealing(kind, words, now)
    local Capital = ns.Locale.grammar.Capital
    local said = Capital(words)
    if (kind.count or 1) > 1 then
        -- A dealing and how often ("They talked with you 4 times").
        local often = Fmt(L["%1$s %2$s##a dealing, how often"], said, Format.Times(kind.count))
        return Last(often, kind.last, now), often
    end
    if kind.last and kind.last > 0 then return When(said, kind.last, now), said end
    return said, said
end

-- A stranger's dealings on the slip, longest first: one kind spelled out
-- with when, then without, then the count; two kinds both spelled out,
-- then the count with when, then the count; more kinds, or one without
-- words, the count with when and the count.
local function Dealt(person, now)
    local dealings = person.dealings
    if not dealings or (dealings.total or 0) <= 0 then return {} end
    local count = Counted(dealings)
    local counted = Last(count, dealings.last, now)
    local kinds, words = dealings.kinds, Kinds(dealings)
    if words and #kinds == 1 then
        local whole, bare = Dealing(kinds[1], words[1], now)
        return whole ~= bare and { whole, bare, count } or { whole, count }
    end
    if words and #kinds == 2 then
        local whole = Dealing(kinds[1], words[1], now)
        return { Fmt(L["%1$s, %2$s##slip facts"], whole, words[2]), counted, count }
    end
    return counted ~= count and { counted, count } or { count }
end

-- A stranger's dealings on the leaf, which has two lines: one or two
-- kinds spelled out; more, the newest with the total; a kind without
-- words, the count with when.
local function DealtLong(person, now)
    local dealings = person.dealings
    if not dealings or (dealings.total or 0) <= 0 then return nil end
    local kinds, words = dealings.kinds, Kinds(dealings)
    local newest = kinds[1] and Kind(kinds[1].type)
    if words and #kinds <= 2 then
        local whole = Dealing(kinds[1], words[1], now)
        if words[2] then return Fmt(L["%1$s, %2$s##slip facts"], whole, words[2]) end
        return whole
    end
    if newest then
        local whole = Dealing(kinds[1], newest, now)
        -- After the newest dealing, all of them counted ("..., 7 interactions in all").
        return Fmt(L["%1$s, %2$s##slip facts"], whole,
            ns.Plural(dealings.total, L["%d interaction in all|%d interactions in all##plural"]))
    end
    return Last(Counted(dealings), dealings.last, now)
end

-- What you did together, longest first: the run with the total, the run,
-- the total; without a run, how often you met (a stranger: the dealings);
-- else nothing.
local function Runs(person, maps)
    local shared = person.shared
    local run = shared and First(shared, maps)
    if run then
        -- Every run with them, counted ("5 runs together"): the shortest form.
        local short = ns.Plural(shared.total, L["%d run together|%d runs together##plural"])
        local here = Run(run)
        if shared.total > run.count then
            -- The total after the dungeon ("Razorfen Downs twice, 5 runs in all").
            local all = ns.Plural(shared.total, L["%d run in all|%d runs in all##plural"])
            return { Fmt(L["%1$s, %2$s##slip facts"], here, all), here, short }
        end
        return { here, short }
    end
    if person.stranger then return Dealt(person) end
    if (person.timesMet or 0) > 0 then
        -- Someone in the diary you never ran a dungeon with ("Met 6 times").
        return { ns.Plural(person.timesMet, L["Met %d time|Met %d times##plural"]) }
    end
    return {}
end

-- A warning among the group's members, where the leader carries none.
local function Among(members)
    for _, warning in ipairs(WARNINGS) do
        for _, person in ipairs(members) do
            if person.warning == warning then return warning end
        end
    end
    return nil
end

-- The small line where a member of the group is tagged avoid or foe. It
-- follows a fact about the leader ("5 runs together, a foe in the group")
-- or stands alone under "You know 2 here", so it names the group: "among
-- them" after a count of runs would read as one of the runs.
local AMONG = { avoid = L["someone to avoid in the group"], foe = L["a foe in the group"] }
-- The same in the hand, on a row with room for one line only.
local AMONG_SHORT = { avoid = L["Someone to avoid here"], foe = L["A foe here"] }

-- A listing's slip: { names, whats, warning }. `names` is the line in the
-- hand and `whats` the line under it, each longest first (`whats` may be
-- empty); `warning` is "avoid" or "foe" where the slip gets the red rule.
-- `tall` is false on the short row, which has room for the hand alone.
-- `plain` is true where the hand is a stranger's (the plainer ink).
--
-- The diary's own come first: where the leader is a stranger and someone
-- of the diary is among the members, the slip does not speak for the
-- stranger (it cannot name a member) but counts, the leader with them.
function Text.Row(listing, tall)
    local leader, members = listing.leader, listing.members or {}
    local n = #members
    if leader and leader.stranger then
        for _, person in ipairs(members) do
            if not person.stranger then
                leader, n = nil, n + 1
                break
            end
        end
    end
    local among = Among(members)
    local warning = leader and leader.warning or among
    local names, whats

    if leader then
        names = Hands(leader)
        whats = Runs(leader, listing.maps)
        if n > 0 then
            if whats[1] then
                -- After the leader's line, the members you know too
                -- ("Gnomeregan 3 times, and 2 more you know"): one sentence,
                -- so a translation can order it.
                table.insert(whats, 1, ns.Plural(n,
                    L["%1$s, and %2$d more you know|%1$s, and %2$d more you know##plural"], whats[1], n))
            else
                -- The members you know, where the leader's line has nothing else.
                whats = { ns.Plural(n, L["You know %d more here|You know %d more here##plural"]) }
            end
        end
        -- A member to beware of, where the leader is none: said in words,
        -- since the rule's red is never the only sign.
        if among and not leader.warning then
            local short = whats[#whats]
            whats = short and { Fmt(L["%1$s, %2$s##slip facts"], short, AMONG[among]), AMONG[among] } or { AMONG[among] }
        end
    else
        -- The leader is not in the diary, some of the group are ("You know 2 here").
        names = { ns.Plural(n, L["You know %d here|You know %d here##plural"]) }
        whats = among and { AMONG[among] } or {}
    end

    if not tall then
        -- One line: the tags where they have any, else the shortest fact;
        -- a warning among the members before either.
        if among and not (leader and leader.warning) then
            names = { AMONG_SHORT[among] }
        elseif leader and #Ordered(leader.tags) == 0 and whats[1] then
            names = { whats[#whats] }
        end
        whats = {}
    end
    return { names = names, whats = whats, warning = warning, plain = leader ~= nil and leader.stranger == true }
end

-- One person on the hover's leaf: { name, tags (in capitals, each in its
-- ink, or nil), what }. `what` names up to two dungeons and when the last
-- run was; without a run, the unit tooltip's own line.
-- A stranger: no tags, `plain` true, and without a run their dealings.
function Text.Person(person, maps, now)
    local tags = Ordered(person.tags)
    local inked = {}
    for i, tag in ipairs(tags) do inked[i] = Inked(tag, true) end

    local what
    local shared = person.shared
    local first = shared and First(shared, maps)
    if first then
        what = Run(first)
        for _, run in ipairs(shared.runs) do
            if run ~= first then
                what = Fmt(L["%1$s, %2$s##slip facts"], what, Run(run))
                break
            end
        end
        if shared.last and shared.last > 0 then
            -- The runs, then when the last one was
            -- ("Gnomeregan 3 times, Razorfen Kraul once, last 4 days ago").
            -- Past two months Format.Ago gives a date, which takes "on".
            local when, dated = Format.Ago(shared.last, now)
            what = Fmt(dated and L["%1$s, last on %2$s##runs, when"] or L["%1$s, last %2$s##runs, when"], what, when)
        end
    elseif person.stranger then
        what = DealtLong(person, now) or ""
    elseif (person.timesMet or 0) > 0 and person.lastMet then
        what = ns.Plural(person.timesMet, L["Met %1$d time, last %2$s|Met %1$d times, last %2$s##plural"],
            person.timesMet, Format.At(person.lastMet, now))
    else
        what = L["In your diary"]
    end

    return { name = person.name, tags = inked[1] and table.concat(inked, ", ") or nil,
        first = inked[1], what = what, plain = person.stranger == true }
end

-- The leaf's heading, set in capitals. It stands over strangers too, so
-- it does not say "from your diary" (that is the inked-in); it is the
-- strip's own "You know 2 here".
function Text.Heading() return L["People you know"] end

-- The people past the leaf's room.
function Text.More(n) return ns.Plural(n, L["and %d more|and %d more##plural"]) end
