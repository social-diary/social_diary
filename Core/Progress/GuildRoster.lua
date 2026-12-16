-- Guild roster snapshot (the guild-diary plan): the current guild's members
-- captured into db.guilds[guildName] (Core/GuildDiary.lua packs them), so the
-- Guild Diary lists every member, not only those the user has grouped with.
-- Memory-smart: the whole roster is one packed string (one save constant),
-- refreshed at most every few minutes.
--
-- Every guild API call is guarded: a client without one simply stores
-- nothing, and the Guild Diary still works from sessions alone.

local addonName, ns = ...

local THROTTLE = 300   -- seconds between snapshots
local SETTLE = 2       -- a burst of roster updates gathered into one read

local lastAt, pending = 0, false

-- Scans GetGuildRosterInfo's returns for a GUID, so the snapshot does not
-- depend on the field's position across client versions.
local function FindGUID(info)
    for i = 1, #info do
        local v = info[i]
        if type(v) == "string" and v:match("^Player%-%d+%-%x+$") then return v end
    end
end

local function Read()
    pending = false
    if IsInGuild and not IsInGuild() then return end
    if not GetGuildRosterInfo or not GetNumGuildMembers then return end
    local guildName = GetGuildInfo and ns.Plain((GetGuildInfo("player")))
    if not guildName then return end
    local total = GetNumGuildMembers()
    if type(total) ~= "number" or total <= 0 then return end

    local list = {}
    for i = 1, total do
        local info = { GetGuildRosterInfo(i) }
        local name = ns.Plain(info[1])
        if type(name) == "string" and name ~= "" then
            name = name:match("^([^-]+)") or name   -- drop any "-Realm"
            list[#list + 1] = {
                guid = FindGUID(info),
                name = name,
                class = type(info[11]) == "string" and info[11] or nil,  -- classFileName
                level = tonumber(info[4]),
            }
        end
    end
    if #list == 0 then return end

    local d = ns.db
    if not d then return end
    if type(d.guilds) ~= "table" then d.guilds = {} end
    d.guilds[guildName] = { at = ns.Now(), members = ns.GuildDiary.PackRoster(list) }
    lastAt = ns.Now()
end

local function Request()
    if C_GuildInfo and C_GuildInfo.GuildRoster then
        pcall(C_GuildInfo.GuildRoster)
    elseif GuildRoster then
        pcall(GuildRoster)
    end
end

local function Changed()
    if pending or (ns.Now() - lastAt) < THROTTLE then return end
    pending = true
    ns.After(SETTLE, Read)
end

ns.On("GUILD_ROSTER_UPDATE", Changed)
ns.On("SD_WORLD_SETTLED", Request)
ns.On("PLAYER_GUILD_UPDATE", function() lastAt = 0; Request() end)

ns.GuildRoster = { Read = Read, Request = Request }
