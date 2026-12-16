-- Guild Diary (the guild-diary plan): time spent with guild-mates, account-
-- wide. Two sources, joined:
--
--   * every together-session (Core/Sessions.lua) records how long each person
--     was with one of the user's characters (participants[guid].seconds), and
--   * the guild roster is snapshotted (Core/Progress/GuildRoster.lua) into
--     db.guilds[guildName], so every current member is listed even if the
--     user has never grouped with them.
--
-- A member observed in a session but not in the snapshot (an old member, or a
-- client that gave no roster) is still caught by the guild each person was
-- seen in (Core/Characters.lua's `guild`). The ledger is all of them: each
-- member, class-coloured, with the time spent together across every one of
-- the user's characters, longest first. Read-only, computed on demand.

local addonName, ns = ...

local GuildDiary = {}
ns.GuildDiary = GuildDiary

-- The logged-in character's guild: live where the client has it, else what
-- login stored (account.own, DB.lua's TouchOwnCharacter).
function GuildDiary.MyGuild()
    local live = GetGuildInfo and ns.Plain((GetGuildInfo("player")))
    if live then return live end
    local own = ns.OwnCharacters()
    local rec = ns.ownGUID and own and own[ns.ownGUID]
    return rec and rec.guild or nil
end

--------------------------------------------------------------------------
-- The roster snapshot, packed (one save constant a guild)
--------------------------------------------------------------------------
--
-- A guild's members as one string, records "guid|name|class|level" joined by
-- ";". A player name holds neither | nor ; (letters only), so the split is
-- safe; a missing field is empty.

function GuildDiary.PackRoster(members)
    local parts = {}
    for i = 1, #members do
        local m = members[i]
        parts[i] = table.concat({ m.guid or "", m.name or "", m.class or "", m.level or "" }, "|")
    end
    return table.concat(parts, ";")
end

function GuildDiary.UnpackRoster(packed)
    local out = {}
    if type(packed) ~= "string" or packed == "" then return out end
    for rec in packed:gmatch("[^;]+") do
        local guid, name, class, level = rec:match("^([^|]*)|([^|]*)|([^|]*)|([^|]*)$")
        if name and name ~= "" then
            out[#out + 1] = { guid = guid ~= "" and guid or nil, name = name,
                class = class ~= "" and class or nil, level = tonumber(level) }
        end
    end
    return out
end

-- The stored snapshot for a guild, as a list of { guid, name, class, level }.
function GuildDiary.RosterMembers(guildName)
    local d = ns.db
    local g = d and type(d.guilds) == "table" and d.guilds[guildName]
    if type(g) ~= "table" then return {} end
    return GuildDiary.UnpackRoster(g.members)
end

--------------------------------------------------------------------------
-- The ledger
--------------------------------------------------------------------------

-- A person's guild as last observed, or nil. A direct index, so a packed
-- stranger is unpacked to answer (Core/Strangers.lua).
local function GuildOf(guid)
    local rec = ns.db and ns.db.characters[guid]
    return type(rec) == "table" and rec.guild or nil
end

local function NameOf(guid)
    if ns.Characters.FullName then
        local name = ns.Characters.FullName(guid)
        if name and name ~= "" then return name end
    end
    if ns.Characters.Name and ns.JoinName then
        local name = ns.JoinName(ns.Characters.Name(guid))
        if name and name ~= "" then return name end
    end
    return guid
end

-- Time, meetings and last-met per participant GUID across every session, the
-- user's own characters left out.
local function SessionTotals()
    local time = {}
    local d = ns.db
    if not (d and type(d.sessions) == "table") then return time end
    local own = ns.OwnCharacters() or {}
    for _, s in pairs(d.sessions) do
        if type(s) == "table" and type(s.participants) == "table" then
            for guid, p in pairs(s.participants) do
                if not own[guid] and type(p) == "table" then
                    local row = time[guid]
                    if not row then row = { seconds = 0, meetings = 0, lastMet = 0 }; time[guid] = row end
                    row.seconds = row.seconds + (tonumber(p.seconds) or 0)
                    row.meetings = row.meetings + 1
                    local last = tonumber(p.last) or 0
                    if last > row.lastMet then row.lastMet = last end
                end
            end
        end
    end
    return time
end

-- The ledger for `guildName` (default: the current guild): a list, longest
-- time first, of { guid, name, class, seconds, meetings, lastMet }. The
-- user's own characters are left out.
function GuildDiary.Ledger(guildName)
    guildName = guildName or GuildDiary.MyGuild()
    local out = {}
    if not guildName then return out, guildName end
    local own = ns.OwnCharacters() or {}
    local time = SessionTotals()
    local mates = {}   -- guid -> { name, class }

    for _, m in ipairs(GuildDiary.RosterMembers(guildName)) do
        if m.guid and not own[m.guid] then mates[m.guid] = { name = m.name, class = m.class } end
    end
    for guid in pairs(time) do
        if not mates[guid] and GuildOf(guid) == guildName then mates[guid] = {} end
    end

    for guid, m in pairs(mates) do
        local t = time[guid]
        out[#out + 1] = {
            guid = guid,
            name = (m.name and m.name ~= "" and m.name) or NameOf(guid),
            class = m.class,
            seconds = t and t.seconds or 0,
            meetings = t and t.meetings or 0,
            lastMet = t and t.lastMet or 0,
        }
    end
    table.sort(out, function(a, b)
        if a.seconds ~= b.seconds then return a.seconds > b.seconds end
        return (a.name or "") < (b.name or "")
    end)
    return out, guildName
end

-- The guild names known: the current one, any with a roster snapshot, and
-- the guilds of the people in the diary. It does not walk db.characters (that
-- would miss the packed strangers, and the rule against such walks,
-- Core/Strangers.lua): a passer-by's guild is not one the picker needs, and
-- diary entries are never packed, so GuildOf reads each by GUID.
function GuildDiary.Guilds()
    local seen, list = {}, {}
    local function add(g) if g and g ~= "" and not seen[g] then seen[g] = true; list[#list + 1] = g end end
    add(GuildDiary.MyGuild())
    if ns.db and type(ns.db.guilds) == "table" then
        for name in pairs(ns.db.guilds) do add(name) end
    end
    if ns.Diary and ns.Diary.Each then
        for guid in ns.Diary.Each() do add(GuildOf(guid)) end
    end
    return list
end

-- The roster's save footprint shows under "people" on the Memory bar.
if ns.SaveParts then ns.SaveParts.Register("guilds", "people") end

