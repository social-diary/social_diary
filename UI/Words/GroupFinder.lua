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

-- What you did together, longest first: the run with the total, the run,
-- the total; without a run, how often you met; else nothing.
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
function Text.Row(listing, tall)
    local leader, members = listing.leader, listing.members or {}
    local n = #members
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
    return { names = names, whats = whats, warning = warning }
end

-- One person on the hover's leaf: { name, tags (in capitals, each in its
-- ink, or nil), what }. `what` names up to two dungeons and when the last
-- run was; without a run, the unit tooltip's own line.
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
    elseif (person.timesMet or 0) > 0 and person.lastMet then
        what = ns.Plural(person.timesMet, L["Met %1$d time, last %2$s|Met %1$d times, last %2$s##plural"],
            person.timesMet, Format.At(person.lastMet, now))
    else
        what = L["In your diary"]
    end

    return { name = person.name, tags = inked[1] and table.concat(inked, ", ") or nil,
        first = inked[1], what = what }
end

-- The leaf's heading, set in capitals: the toast's "from your diary".
function Text.Heading() return L["From your diary"] end

-- The people past the leaf's room.
function Text.More(n) return ns.Plural(n, L["and %d more|and %d more##plural"]) end
