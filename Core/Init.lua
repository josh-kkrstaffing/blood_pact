-- Blind Tiger: addon bootstrap, event dispatch, saved data, guild roster cache.
local ADDON, ns = ...
ns.ADDON = ADDON
ns.VERSION = "2.18.0"

local handlers = {}
local frame = CreateFrame("Frame")
frame:SetScript("OnEvent", function(_, event, ...)
    local list = handlers[event]
    if not list then return end
    for i = 1, #list do
        local ok, err = pcall(list[i], ...)
        if not ok then geterrorhandler()(err) end
    end
end)

function ns.On(event, fn)
    if not handlers[event] then
        handlers[event] = {}
        -- A client that doesn't have this event just never fires it.
        pcall(frame.RegisterEvent, frame, event)
    end
    table.insert(handlers[event], fn)
end

-- Internal callbacks between modules ("LOG_CHANGED", "ROSTER_CHANGED", ...)
local internal = {}
function ns.Listen(name, fn)
    internal[name] = internal[name] or {}
    table.insert(internal[name], fn)
end
function ns.Fire(name, ...)
    local list = internal[name]
    if not list then return end
    for i = 1, #list do
        local ok, err = pcall(list[i], ...)
        if not ok then geterrorhandler()(err) end
    end
end

function ns.Print(msg)
    print("|cffb22222Blind Tiger:|r " .. msg)
end

function ns.Now() return GetServerTime() end
function ns.MyGUID() return UnitGUID("player") end

---------------------------------------------------------------------------
-- Saved data: one store per guild. Mock mode uses its own store that Sync
-- refuses to send, so test data can never reach a real guild.
---------------------------------------------------------------------------
ns.MOCK_KEY = "__MOCK__"

function ns.GuildKey()
    if ns.mock then return ns.MOCK_KEY end
    local guildName = GetGuildInfo("player")
    if not guildName then return nil end
    local realm = GetNormalizedRealmName and GetNormalizedRealmName() or ""
    return guildName .. "-" .. (realm or "")
end

function ns.G()
    if not ns.db then return nil end
    local key = ns.GuildKey()
    if not key then return nil end
    local g = ns.db.guilds[key]
    if not g then
        g = { log = {}, vv = {}, lamport = 0, mySeq = {}, conflicts = 0 }
        ns.db.guilds[key] = g
    end
    return g
end

ns.On("ADDON_LOADED", function(name)
    if name ~= ADDON then return end
    BlindTigerDB = BlindTigerDB or {}
    local db = BlindTigerDB
    db.schema = db.schema or 1
    db.guilds = db.guilds or {}
    db.ui = db.ui or { autoBossAward = true, progression = false }
    ns.db = db
    if ns.W and ns.W.SetGlass then ns.W.SetGlass(db.ui.glass or "frosted") end      -- how see-through the windows are
    ns.Fire("DB_READY")
end)

-- Settings kept for this character only (never synced).
function ns.Char()
    local guid = ns.MyGUID()
    if not guid or not ns.db then return {} end
    ns.db.chars = ns.db.chars or {}
    ns.db.chars[guid] = ns.db.chars[guid] or {}
    return ns.db.chars[guid]
end

---------------------------------------------------------------------------
-- Guild roster cache: name <-> GUID <-> rank index.
---------------------------------------------------------------------------
ns.roster = { byGUID = {}, byName = {}, loaded = false }

local function addAlias(byName, fullName, guid)
    byName[fullName] = guid
    local short = fullName:match("^[^-]+")
    if short and byName[short] == nil then byName[short] = guid end
end

function ns.RebuildRoster()
    if ns.mock then return end
    local byGUID, byName = {}, {}
    local n = GetNumGuildMembers() or 0
    local seen = 0
    for i = 1, n do
        local name, rankName, rankIndex, level, classLabel, zone, _, _, isOnline, _, class, _, _, _, _, _, guid = GetGuildRosterInfo(i)
        if name and guid then
            seen = seen + 1
            local days
            if not isOnline and GetGuildRosterLastOnline then
                local y, mo, d, h = GetGuildRosterLastOnline(i)
                if y then days = y * 365 + mo * 30 + d + ((h or 0) >= 12 and 1 or 0) end
            end
            -- name is what people see and type; full is the form the game sent.
            byGUID[guid] = { name = ns.U.ShortName(name), full = name, rank = rankName, rankIndex = rankIndex,
                level = level, class = class, classLabel = type(classLabel) == "string" and classLabel ~= "" and classLabel or nil,
                online = isOnline, offlineDays = days, zone = zone }
            addAlias(byName, name, guid)
        end
    end
    ns.roster.byGUID, ns.roster.byName = byGUID, byName
    ns.roster.loaded = n > 0
    -- The game sometimes hands over only part of the roster. Anything that
    -- reads "who left" must wait for a complete one.
    ns.roster.complete = n > 0 and seen == n
    ns.Fire("ROSTER_CHANGED")
end

-- Exact match first; then without the realm part; then ignoring capitals,
-- so "binky bee" typed by an officer finds "Binky Bee".
function ns.GUIDForName(name)
    if not name then return nil end
    local byName = ns.roster.byName
    local short = name:match("^[^-]+") or name
    local guid = byName[name] or byName[short]
    if guid then return guid end
    local want, wantShort = name:lower(), short:lower()
    for known, g in pairs(byName) do
        local lower = known:lower()
        if lower == want or lower == wantShort then return g end
    end
    return nil
end

-- Guild members whose name holds what was typed, marks and capitals ignored,
-- so "shadow" finds "Shadøw Pick". Best match first: the whole name, then
-- names that start with it, then the rest, each by name.
function ns.FindMembers(text)
    local want = ns.U.Fold(tostring(text or "")):gsub("^%s+", ""):gsub("%s+$", "")
    local out = {}
    if want == "" then return out end
    for guid, m in pairs(ns.roster.byGUID) do
        local name = m.name or ""
        local plain = ns.U.Fold(name)
        local at = plain:find(want, 1, true)
        if at then out[#out + 1] = { guid = guid, name = name, order = (plain == want and 0) or (at == 1 and 1) or 2 } end
    end
    table.sort(out, function(a, b)
        if a.order ~= b.order then return a.order < b.order end
        return a.name < b.name
    end)
    return out
end

-- The one member a typed name means, for a person filling in a box. The name
-- as spelled wins; then the only member it matches once marks are ignored.
-- With several matches it picks nobody and hands back the list.
function ns.GUIDForTyped(text)
    local guid = ns.GUIDForName(text)
    if guid and ns.roster.byGUID[guid] then return guid end
    local found = ns.FindMembers(text)
    if #found == 1 then return found[1].guid end
    if #found > 1 and found[1].order == 0 and found[2].order ~= 0 then return found[1].guid end
    return nil, found
end

function ns.NameForGUID(guid)
    local r = ns.roster.byGUID[guid]
    return r and r.name or nil
end

-- Who makes this addon, and where to find them. Shown in the About panel,
-- by /tiger about, and once in chat the first time the addon runs.
ns.ABOUT = {
    author = "Kitch",
    discord = "https://discord.gg/mh7M8EuCvy",
}
-- Blind Tiger is a guild's own tool. Said in the About panel, on CurseForge and in the readme.
ns.BRAND = "Blind Tiger"      -- an old word for a speakeasy
ns.GUILDS_ONLY = "For guilds only: Blind Tiger works inside one guild and shares only with its members. Its games use play chips among guildmates and are not for the public."
function ns.AboutLines()
    local a = ns.ABOUT
    return {
        "Blind Tiger v" .. ns.VERSION .. ", a free guild management addon for WoW Forever.",
        ("Made by %s."):format(a.author),
        ns.GUILDS_ONLY,
        "Join us on Discord: " .. a.discord,
    }
end

ns.On("PLAYER_LOGIN", function()
    ns.Print("v" .. ns.VERSION .. " loaded. Type /tiger or /blindtiger to open.")
    if ns.db and ns.db.ui and not ns.db.ui.aboutSeen then
        ns.db.ui.aboutSeen = true
        ns.Print(("Made by %s. Type /tiger about to find us."):format(ns.ABOUT.author))
    end
    if C_GuildInfo and C_GuildInfo.GuildRoster then C_GuildInfo.GuildRoster() end
end)
-- The game fires roster updates in bursts; rebuild once per burst.
local rebuildQueued = false
ns.On("GUILD_ROSTER_UPDATE", function()
    if rebuildQueued then return end
    rebuildQueued = true
    C_Timer.After(0.5, function()
        rebuildQueued = false
        ns.RebuildRoster()
    end)
end)

-- Chat sent for the player. Inside battlegrounds and instances WoW Forever
-- refuses chat from addons, and reports it as a blocked action without
-- raising an error, so a plain call looks as if it worked. This sends, sees
-- whether the game refused, and remembers the refusal until the player
-- changes zone so the red error isn't triggered again and again.
--   -> true, or false and "locked" (the game is refusing addon chat here),
--      "failed" or "missing"
ns.CHAT_LOCKED = "The game is blocking chat from addons here, as it does inside battlegrounds and instances."
local chatBlocks, chatQuiet, lockedAt = 0, false, nil
function ns.Chat(msg, kind, target)
    if lockedAt and GetTime() - lockedAt < 120 then return false, "locked" end
    lockedAt = nil
    local send = (C_ChatInfo and C_ChatInfo.SendChatMessage) or SendChatMessage
    if not send then return false, "missing" end
    local before = chatBlocks
    chatQuiet = true
    local ok = pcall(send, msg, kind, nil, target)
    chatQuiet = false
    if chatBlocks ~= before then
        lockedAt = GetTime()
        return false, "locked"
    end
    if not ok then return false, "failed" end
    return true
end
function ns.ChatLocked() return lockedAt ~= nil and GetTime() - lockedAt < 120 end
local function unlockChat() lockedAt = nil end
ns.On("PLAYER_ENTERING_WORLD", unlockChat)
ns.On("ZONE_CHANGED_NEW_AREA", unlockChat)

-- WoW Forever blocks some actions for addons. Say so instead of failing silently.
local function blocked(addon, func)
    if addon ~= ADDON then return end
    if chatQuiet then                    -- a chat line the game refused: ns.Chat's caller explains
        chatBlocks = chatBlocks + 1
        return
    end
    ns.lastBlocked = tostring(func)
    ns.Print("The game blocked an action for addons (" .. tostring(func) .. "). Do that step by hand.")
    ns.Fire("ACTION_BLOCKED", func)
end
ns.On("ADDON_ACTION_FORBIDDEN", blocked)
ns.On("ADDON_ACTION_BLOCKED", blocked)
ns.On("PLAYER_GUILD_UPDATE", function()
    if C_GuildInfo and C_GuildInfo.GuildRoster then C_GuildInfo.GuildRoster() end
end)
