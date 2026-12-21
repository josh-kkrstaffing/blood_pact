-- Blind Tiger: role-based access control.
-- ADMIN is the developer's permanent root role, pinned to character GUIDs in
-- this file. No in-game event can add, remove or restrict it; only a new
-- release can. Every other role comes from the guild rank index.
local _, ns = ...
local R = {}
ns.RBAC = R

-- Developer character GUIDs. Run /tiger whoami on each character and paste here.
R.ROOT_ADMINS = {
    "Player-6930-004DE880",   -- Binky Bee (developer)
}

R.LEVEL = { admin = 0, gm = 1, officer = 2, captain = 3, veteran = 4, member = 5, initiate = 6 }
R.LABEL = {
    admin = "ADMIN", gm = "Guild Master", officer = "Officer", captain = "Team Captain",
    veteran = "Veteran", member = "Member", initiate = "Initiate",
}

-- Default map from in-game rank index (0 = Guild Master) to role.
R.DEFAULT_RANKMAP = { [0] = "gm", [1] = "officer", [2] = "captain", [3] = "veteran", [4] = "member", [5] = "initiate" }

-- The guild's own names for its ranks. Roles follow rank position (0 = Guild
-- Master ... 5), so a guild that calls rank 1 "Pit Boss" sees "Pit Boss"
-- wherever Blind Tiger would say "Officer". Names come from the roster, or
-- from the game's rank list for a rank nobody holds yet.
local rankNames, rankNamesFor = nil, nil
local ROLE_AT = { "gm", "officer", "captain", "veteran", "member", "initiate" }

function R.RankNames()
    local roster = ns.roster
    if rankNames and rankNamesFor == roster then return rankNames end
    local names = {}
    for _, m in pairs(roster and roster.byGUID or {}) do
        local role = m.rankIndex and R.DEFAULT_RANKMAP[m.rankIndex]
        if role and type(m.rank) == "string" and m.rank ~= "" then names[role] = m.rank end
    end
    if GuildControlGetRankName then
        for i, role in ipairs(ROLE_AT) do
            if not names[role] then
                local ok, name = pcall(GuildControlGetRankName, i)
                if ok and type(name) == "string" and name ~= "" then names[role] = name end
            end
        end
    end
    rankNames, rankNamesFor = names, roster
    return names
end

-- What to call a role: the guild's rank name, else Blind Tiger's own word.
function R.Label(role)
    if not role then return nil end
    if role == "admin" then return R.LABEL.admin end
    return R.RankNames()[role] or R.LABEL[role]
end

local function plural(name)
    if name:find("[sxz]$") or name:find("[cs]h$") then return name .. "es" end
    return name .. "s"
end

-- Put the guild's rank names into a line of Blind Tiger's text.
local SWAPS = { { "gm", "Guild Master" }, { "officer", "Officer" }, { "captain", "Team Captain" }, { "veteran", "Veteran" } }
function R.Names(text)
    if type(text) ~= "string" or text == "" then return text end
    local names = R.RankNames()
    for _, swap in ipairs(SWAPS) do
        local name, word = names[swap[1]], swap[2]
        if name and name ~= word and text:find(word, 1, true) then
            local safe = name:gsub("%%", "%%%%")
            local many = plural(name):gsub("%%", "%%%%")
            if name:find("^The ") then
                -- "the Guild Master" -> "The House", not "the The House"
                text = text:gsub("[Tt]he " .. word .. "s", many):gsub("[Tt]he " .. word, safe):gsub("[Aa]n? " .. word, safe)
            end
            text = text:gsub(word .. "s", many):gsub(word, safe)
        end
    end
    return text
end

-- Lowest role allowed to perform each action.
R.ACTIONS = {
    devtools    = "admin",
    settings    = "gm",
    lootmode    = "gm",           -- DKP or Reserve for the whole guild: The House only
    decay       = "gm",
    reset       = "gm",           -- wipe DKP or crafting orders and start fresh
    award       = "officer",
    spend       = "officer",
    void        = "officer",
    altlink     = "officer",
    recruitEdit = "officer",
    tickets     = "captain",      -- read and work the guild's tickets
    recruit     = "veteran",      -- the Recruit tab: rank 4 and above
    schedule    = "captain",
    roster      = "captain",
    signup      = "initiate",
    view        = "initiate",
}

function R.IsRootAdmin(guid)
    for i = 1, #R.ROOT_ADMINS do
        if R.ROOT_ADMINS[i] == guid then return true end
    end
    return false
end

-- Returns the role for a character GUID, or nil if not in the guild roster.
function R.RoleOf(guid)
    if not guid then return nil end
    if R.IsRootAdmin(guid) then return "admin" end
    local entry = ns.roster.byGUID[guid]
    if not entry or entry.rankIndex == nil then return nil end
    return R.DEFAULT_RANKMAP[entry.rankIndex] or "initiate"
end

function R.Can(guid, action)
    local need = R.ACTIONS[action]
    if not need then return false end
    local role = R.RoleOf(guid)
    if not role then return false end
    return R.LEVEL[role] <= R.LEVEL[need]
end

function R.ICan(action)
    return R.Can(ns.MyGUID(), action)
end
