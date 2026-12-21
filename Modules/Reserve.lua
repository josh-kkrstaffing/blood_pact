-- Blind Tiger: the Reserve loot system (soft reserves).
-- The House picks DKP or Reserve for the guild in Settings. Under Reserve:
--   * anyone signs up; a Team Captain or above selects who goes (Raids tab);
--   * each selected raider reserves two items off the raid's loot list, or
--     the same item twice for two rolls. Everyone in the guild sees the picks;
--   * a raid leader may hold items out (hard reserve). Nobody has to;
--   * before the raid goes in, the raid leader locks the list. The lock
--     carries the whole list, so every raider holds the same copy inside the
--     raid, where addons can't talk to each other;
--   * a raider without the full kit at the ready check loses their second pick
--     (or pays with a +1 reserve if they hold one);
--   * rolls are called by the raid leader, out loud. Blind Tiger doesn't read
--     rolls or hand out loot: the raid leader does, then records who got what.
-- The loot list is facts from a public guide (Modules/RaidLoot.lua).
local _, ns = ...
local V = {}
ns.Reserve = V

local Log, Red, RBAC, U = ns.Log, ns.Reducer, ns.RBAC, ns.U
local Data = ns.RaidLoot
local date = date or os.date   -- WoW global; os.date in tests

-- The raid the Reserves tab is showing.
local selected

V.HOW = { res = "Reserve", hard = "Hard reserve", need = "Need", greed = "Greed", bank = "Guild bank" }

---------------------------------------------------------------------------
-- Pure logic
---------------------------------------------------------------------------
function V.Mode(st) return st and st.lootMode or "dkp" end
function V.On() return V.Mode(Red.State()) == "reserve" end

-- The guild switched to Reserve, but this player's copy of that record came
-- second-hand and isn't confirmed yet, so their Blind Tiger still runs as
-- DKP. They get the Reserves tab anyway, with a note on what to do, so
-- nobody is left without it. -> true while waiting
local pendingKnown, pending = false, false
ns.Listen("LOG_CHANGED", function() pendingKnown = false end)
function V.WaitingForSwitch()
    if V.On() then return false end
    if not pendingKnown then
        pendingKnown, pending = true, false
        local g, last = ns.G(), nil
        for _, e in pairs(g and g.log or {}) do
            if e.k == "LOOT_MODE" and not e.bad and (not last or e.L > last.L or (e.L == last.L and e.id > last.id)) then last = e end
        end
        pending = last ~= nil and not last.ok and type(last.d) == "table" and last.d.mode == "reserve"
    end
    return pending
end

function V.Item(id) return id and Data.items[id] or nil end
function V.ItemName(id)
    local it = V.Item(id)
    return it and it.n or nil
end

-- The loot list for a raid, optionally one boss and a search. -> items
function V.Items(raid, boss, filter)
    local r = Data.raids[raid]
    local out = {}
    if not r then return out end
    filter = filter and filter ~= "" and filter:lower() or nil
    for _, it in ipairs(r.items) do
        local keep = true
        if boss then
            keep = false
            for _, b in ipairs(it.b) do if b == boss then keep = true end end
        end
        if keep and filter then
            keep = it.n:lower():find(filter, 1, true) ~= nil or it.t:lower():find(filter, 1, true) ~= nil
        end
        if keep then out[#out + 1] = it end
    end
    return out
end

-- Role filter. Every item on the loot lists carries role tags, worked out
-- ahead of time from its published main stats (tools/loot/tag.py and
-- tags.tsv). An item with no tags (tier tokens, quest items, recipes, and
-- the few pieces with no published stats) shows under every role.
V.ROLES = { "tank", "mdps", "rdps", "caster", "healer" }
V.ROLE_LABEL = { tank = "Tank", mdps = "Melee DPS", rdps = "Ranged DPS", caster = "Caster", healer = "Healer" }
V.ROLE_TAG = { tank = "t", mdps = "m", rdps = "r", caster = "c", healer = "h" }

-- Does this item show under this role? Pure.
function V.FitsRole(it, role)
    if not role or not it.roles or it.roles == "" then return true end
    return it.roles:find(V.ROLE_TAG[role], 1, true) ~= nil
end

-- "Tank, Melee DPS" for an item's tags; nil when it is for everyone.
function V.RoleText(it)
    if not it.roles or it.roles == "" then return nil end
    local out = {}
    for _, role in ipairs(V.ROLES) do
        if it.roles:find(V.ROLE_TAG[role], 1, true) then out[#out + 1] = V.ROLE_LABEL[role] end
    end
    return table.concat(out, ", ")
end

function V.Bosses(raid)
    local r = Data.raids[raid]
    return r and r.bosses or {}
end

function V.BossText(it)
    local names = Data.raids[it.raid].bosses
    if #it.b > 3 then return "Many bosses" end
    local out = {}
    for _, b in ipairs(it.b) do out[#out + 1] = names[b] end
    return table.concat(out, ", ")
end

-- May this item be reserved for this raid? Pure.
function V.ItemOK(st, r, item)
    local it = V.Item(item)
    if not it or not r or it.raid ~= r.raid then return false end
    return not (st.hard[r.id] and st.hard[r.id][item])
end

-- Two picks, first slot filled first. An item that can't be reserved is dropped.
local function tidy(st, r, a, b)
    if a ~= 0 and not V.ItemOK(st, r, a) then a = 0 end
    if b ~= 0 and not V.ItemOK(st, r, b) then b = 0 end
    if a == 0 then a, b = b, 0 end
    return a, b
end

-- A raider's picks: from the locked list once there is one. -> a, b, kit penalty, locked
function V.Picks(st, r, guid)
    local lock = st.locks[r.id]
    if lock then
        local row = lock.p[guid]
        if not row then return 0, 0, false, true end
        return row.a, row.b, row.x, true
    end
    local mine = st.reserves[r.id] and st.reserves[r.id][guid]
    if not mine or not ns.Raids.IsPicked(r, guid) then return 0, 0, false, false end
    local a, b = tidy(st, r, mine.a, mine.b)
    return a, b, false, false
end

-- +1 reserves: one earned for each progression night attended, used as an
-- extra pick on a later raid. -> earned, used, held, free
--   used = +1 picks on locked lists; held = +1 picks on lists still open;
--   free = what is left to place.
function V.Bonus(st, guid, now)
    local b = st.bonus[guid]
    local earned, used, held = b and b.earned or 0, b and b.used or 0, 0
    for ev, t in pairs(st.reserves) do
        local r, mine = st.raids[ev], t[guid]
        if r and mine and (mine.c or 0) ~= 0 and not r.cancelled and not st.locks[ev]
            and r.at >= now - 6 * 3600 and V.ItemOK(st, r, mine.c) and ns.Raids.IsPicked(r, guid) then
            held = held + 1
        end
    end
    return earned, used, held, math.max(0, earned - used - held)
end

-- A raider's +1 pick on a raid: the locked one, or the open one while they
-- still hold an unused +1 to pay for it. 0 = none.
function V.BonusPick(st, r, guid)
    local lock = st.locks[r.id]
    if lock then return lock.p[guid] and lock.p[guid].c or 0 end
    local mine = st.reserves[r.id] and st.reserves[r.id][guid]
    local c = mine and mine.c or 0
    if c == 0 or not V.ItemOK(st, r, c) or not ns.Raids.IsPicked(r, guid) then return 0 end
    local b = st.bonus[guid]
    if not b or b.earned - b.used < 1 then return 0 end
    return c
end

-- Did this raider pay a kit penalty on this raid's locked list with a +1?
function V.Paid(st, r, guid)
    local lock = st.locks[r.id]
    return (lock and lock.p[guid] and lock.p[guid].paid) or false
end

-- Every raider with a +1 earned, for the guild to see. -> { guid, earned, used, held, free }
function V.Balances(st, now)
    local out = {}
    for guid in pairs(st.bonus) do
        local earned, used, held, free = V.Bonus(st, guid, now)
        if earned > 0 or used > 0 then out[#out + 1] = { guid = guid, earned = earned, used = used, held = held, free = free } end
    end
    table.sort(out, function(x, y)
        if x.free ~= y.free then return x.free > y.free end
        return x.guid < y.guid
    end)
    return out
end

-- May this player change their picks? Pure. -> true, or nil and why
function V.CanReserve(st, r, guid, now)
    if V.Mode(st) ~= "reserve" then return nil, "The guild's loot system is DKP, not Reserve." end
    if not r or r.cancelled then return nil, "That raid is gone." end
    if r.at < now - 6 * 3600 then return nil, "That raid is over." end
    if not Data.raids[r.raid] then return nil, "There is no loot list for that raid." end
    if st.locks[r.id] then return nil, "The reserves are locked." end
    if not ns.Raids.IsPicked(r, guid) then return nil, "Sign up on the Raids tab. Once a Team Captain or above selects you, you can reserve." end
    return true
end

-- The list the raid leader locks: every selected raider, their picks, and
-- the kit penalty for anyone whose ready check that day showed no flask or
-- no food. kitMissing(guid) -> true when their report shows something missing.
function V.Snapshot(st, r, kitMissing)
    local guids = {}
    for guid in pairs(r.picked or {}) do
        if ns.Raids.IsPicked(r, guid) then guids[#guids + 1] = guid end
    end
    table.sort(guids)
    local rows = {}
    for _, guid in ipairs(guids) do
        local mine = st.reserves[r.id] and st.reserves[r.id][guid]
        local a, b = tidy(st, r, mine and mine.a or 0, mine and mine.b or 0)
        local c, x, paid = V.BonusPick(st, r, guid), 0, 0
        if kitMissing and kitMissing(guid) then
            -- No full kit. A raider with a +1 pays with that and keeps both
            -- picks: the +1 pick on this raid first, else one from their
            -- balance. With no +1 to give, the second pick goes.
            local bal = st.bonus[guid]
            if c ~= 0 then
                c, paid = 0, 1
            elseif bal and bal.earned - bal.used >= 1 then
                paid = 1
            else
                x, b = 1, 0
            end
        end
        rows[#rows + 1] = { guid, a, b, x, c, paid }
    end
    return rows
end

-- Who has already been given each item in this raid. -> [item][guid] = true
function V.Won(st, ev)
    local won = {}
    for _, e in ipairs(st.loot) do
        local d = e.d
        if d.ev == ev and d.li and d.to then
            won[d.li] = won[d.li] or {}
            won[d.li][d.to] = true
        end
    end
    return won
end

-- The reserve list, in loot-list order. One row per item and raider:
--   { id, item, guid, rolls, won, first, left }   first = the item's first row
--   left = raiders still in line for that item (a winner is out for a second copy)
-- Hard-reserved items come as one row with hard = true.
function V.Board(st, r)
    local by, order = {}, {}
    local function add(item, guid)
        local t = by[item]
        if not t then
            t = {}
            by[item] = t
        end
        t[guid] = (t[guid] or 0) + 1
    end
    local lock = st.locks[r.id]
    if lock then
        for guid, row in pairs(lock.p) do
            if row.a ~= 0 then add(row.a, guid) end
            if row.b ~= 0 then add(row.b, guid) end
            if (row.c or 0) ~= 0 then add(row.c, guid) end
        end
    else
        for guid in pairs(st.reserves[r.id] or {}) do
            local a, b = V.Picks(st, r, guid)
            local c = V.BonusPick(st, r, guid)
            if a ~= 0 then add(a, guid) end
            if b ~= 0 then add(b, guid) end
            if c ~= 0 then add(c, guid) end
        end
    end
    for item in pairs(st.hard[r.id] or {}) do
        if V.Item(item) then by[item] = by[item] or {} end
    end
    for item in pairs(by) do order[#order + 1] = item end
    table.sort(order, function(x, y)
        local ix, iy = V.Item(x), V.Item(y)
        if ix and iy and ix.raid == iy.raid then return ix.i < iy.i end
        return x < y
    end)
    local won, rows = V.Won(st, r.id), {}
    for _, item in ipairs(order) do
        local hard = (st.hard[r.id] and st.hard[r.id][item]) or false
        local guids = {}
        for guid in pairs(by[item]) do guids[#guids + 1] = guid end
        table.sort(guids)
        local left = 0
        for _, guid in ipairs(guids) do
            if not (won[item] and won[item][guid]) then left = left + 1 end
        end
        if hard or #guids == 0 then
            rows[#rows + 1] = { id = item .. ":", item = item, hard = true, first = true, left = 0 }
        else
            for i, guid in ipairs(guids) do
                rows[#rows + 1] = { id = item .. ":" .. guid, item = item, guid = guid, rolls = by[item][guid],
                    won = (won[item] and won[item][guid]) or false, first = i == 1, left = left }
            end
        end
    end
    return rows
end

-- How many raiders reserved each item. -> [item] = count
function V.Counts(st, r)
    local n = {}
    for _, row in ipairs(V.Board(st, r)) do
        if row.guid then n[row.item] = (n[row.item] or 0) + 1 end
    end
    return n
end

-- Raids that can take reserves now: not cancelled, not over, with a loot list. Soonest first.
function V.Raids(st, now)
    local out = {}
    for _, r in pairs(st and st.raids or {}) do
        if not r.cancelled and r.at >= now - 6 * 3600 and Data.raids[r.raid] then out[#out + 1] = r end
    end
    table.sort(out, function(x, y)
        if x.at ~= y.at then return x.at < y.at end
        return x.id < y.id
    end)
    return out
end

---------------------------------------------------------------------------
-- Actions
---------------------------------------------------------------------------
function V.SetMode(mode)
    if not RBAC.ICan("lootmode") then return nil, "Only the Guild Master can change the loot system." end
    if not Log.LOOT_MODES[mode] then return nil, "Pick DKP or Reserve." end
    if V.Mode(Red.State()) == mode then return nil, "That's already the guild's loot system." end
    return Log.New("LOOT_MODE", { mode = mode })
end

local function raidOf(ev)
    local st = Red.State()
    return st, st and st.raids[ev]
end

-- Put an item in my first free pick. The same item twice is two rolls.
function V.Pick(ev, item)
    local st, r = raidOf(ev)
    if not st then return nil, "No guild data yet." end
    local ok, why = V.CanReserve(st, r, ns.MyGUID(), ns.Now())
    if not ok then return nil, why end
    if st.hard[ev] and st.hard[ev][item] then return nil, "The raid leaders hold that item out (hard reserve)." end
    if not V.ItemOK(st, r, item) then return nil, "That item isn't on this raid's loot list." end
    local a, b = V.Picks(st, r, ns.MyGUID())
    if a == 0 then a = item elseif b == 0 then b = item else return nil, "You have both picks. Clear one first." end
    return Log.New("RESERVE", { ev = ev, a = a, b = b, c = V.BonusPick(st, r, ns.MyGUID()) })
end

function V.Clear(ev, slot)
    local st, r = raidOf(ev)
    if not st then return nil, "No guild data yet." end
    local ok, why = V.CanReserve(st, r, ns.MyGUID(), ns.Now())
    if not ok then return nil, why end
    local a, b = V.Picks(st, r, ns.MyGUID())
    if slot == 1 then a, b = b, 0 else b = 0 end
    local mine = st.reserves[ev] and st.reserves[ev][ns.MyGUID()]
    if mine and mine.a == a and mine.b == b then return nil, "That pick is already empty." end
    if not mine and a == 0 then return nil, "That pick is already empty." end
    return Log.New("RESERVE", { ev = ev, a = a, b = b, c = V.BonusPick(st, r, ns.MyGUID()) })
end

-- A double reserve: both picks on one item, for two rolls on it. It uses
-- both of the raider's two reserves, so a pick on another item has to go first.
function V.PickDouble(ev, item)
    local st, r = raidOf(ev)
    if not st then return nil, "No guild data yet." end
    local ok, why = V.CanReserve(st, r, ns.MyGUID(), ns.Now())
    if not ok then return nil, why end
    if st.hard[ev] and st.hard[ev][item] then return nil, "The raid leaders hold that item out (hard reserve)." end
    if not V.ItemOK(st, r, item) then return nil, "That item isn't on this raid's loot list." end
    local a, b = V.Picks(st, r, ns.MyGUID())
    if a == item and b == item then return nil, "You already have both picks on it." end
    if (a ~= 0 and a ~= item) or (b ~= 0 and b ~= item) then
        return nil, "A double reserve uses both of your picks. Unreserve your other pick first."
    end
    return Log.New("RESERVE", { ev = ev, a = item, b = item, c = V.BonusPick(st, r, ns.MyGUID()) })
end

-- The +1 pick: an extra reserve on this raid, paid for with a +1 earned on a
-- progression night. One per raid. It is used up when the list is locked.
function V.PickBonus(ev, item)
    local st, r = raidOf(ev)
    if not st then return nil, "No guild data yet." end
    local me = ns.MyGUID()
    local ok, why = V.CanReserve(st, r, me, ns.Now())
    if not ok then return nil, why end
    if st.hard[ev] and st.hard[ev][item] then return nil, "The raid leaders hold that item out (hard reserve)." end
    if not V.ItemOK(st, r, item) then return nil, "That item isn't on this raid's loot list." end
    if V.BonusPick(st, r, me) ~= 0 then return nil, "You already have a +1 pick on this raid. Unreserve it first." end
    local _, _, _, free = V.Bonus(st, me, ns.Now())
    if free < 1 then return nil, "You have no +1 reserve to use. You earn one for each progression night you attend." end
    local a, b = V.Picks(st, r, me)
    return Log.New("RESERVE", { ev = ev, a = a, b = b, c = item })
end

-- Take one pick off an item. With both picks on it, one roll stays.
function V.Unpick(ev, item)
    local st, r = raidOf(ev)
    if not st then return nil, "No guild data yet." end
    local ok, why = V.CanReserve(st, r, ns.MyGUID(), ns.Now())
    if not ok then return nil, why end
    local a, b = V.Picks(st, r, ns.MyGUID())
    local c = V.BonusPick(st, r, ns.MyGUID())
    -- The +1 pick comes off first, so the +1 goes back to be used another night.
    if c == item then c = 0 elseif b == item then b = 0 elseif a == item then a, b = b, 0
    else return nil, "You haven't reserved that item." end
    return Log.New("RESERVE", { ev = ev, a = a, b = b, c = c })
end

local function leader(st, r)
    if not RBAC.ICan("schedule") then return nil, "Only Team Captains and above run the reserves." end
    if not st then return nil, "No guild data yet." end
    if V.Mode(st) ~= "reserve" then return nil, "The guild's loot system is DKP, not Reserve." end
    if not r or r.cancelled then return nil, "Pick a raid first." end
    return true
end

function V.Hard(ev, item, on)
    local st, r = raidOf(ev)
    local ok, why = leader(st, r)
    if not ok then return nil, why end
    local it = V.Item(item)
    if not it or it.raid ~= r.raid then return nil, "Pick an item on this raid's loot list first." end
    if st.locks[ev] then return nil, "The reserves are locked. Unlock them to change hard reserves." end
    local now = (st.hard[ev] and st.hard[ev][item]) or false
    if now == (on and true or false) then return nil, "Nothing changed." end
    return Log.New("RESERVE_HARD", { ev = ev, item = item, on = on and true or false })
end

function V.Lock(ev)
    local st, r = raidOf(ev)
    local ok, why = leader(st, r)
    if not ok then return nil, why end
    if st.locks[ev] then return nil, "The reserves are already locked." end
    local checks = st.kitChecks[ns.Time.RaidDay(ns.Now())] or {}
    local rows = V.Snapshot(st, r, function(guid)
        -- The full kit: flask, food, an elixir, and a weapon buff where their role's list has one.
        return checks[guid] ~= nil and ns.Kit ~= nil and ns.Kit.MissingFor(st, guid, checks[guid], r.raid) ~= nil
    end)
    if #rows == 0 then return nil, "Nobody is selected for this raid yet (Raids tab)." end
    return Log.New("RESERVE_LOCK", { ev = ev, on = true, p = rows })
end

function V.Unlock(ev)
    local st, r = raidOf(ev)
    local ok, why = leader(st, r)
    if not ok then return nil, why end
    if not st.locks[ev] then return nil, "The reserves aren't locked." end
    return Log.New("RESERVE_LOCK", { ev = ev, on = false })
end

-- After the lock: this raider has no full kit, so their second pick goes.
function V.Drop(ev, guid)
    local st, r = raidOf(ev)
    local ok, why = leader(st, r)
    if not ok then return nil, why end
    local lock = st.locks[ev]
    if not lock then return nil, "Lock the reserves first. Before the lock, a missing kit at the ready check counts on its own." end
    local row = lock.p[guid]
    if not row then return nil, "They aren't on the locked list." end
    if row.x then return nil, "Their second pick is already gone." end
    if row.paid then return nil, "They already paid the kit penalty with a +1." end
    return Log.New("RESERVE_DROP", { ev = ev, who = guid })
end

-- Write down who got an item. item = a loot-list number, or a typed name.
-- guid = nil sends it to the guild bank.
function V.Assign(ev, item, guid, how)
    local st, r = raidOf(ev)
    local ok, why = leader(st, r)
    if not ok then return nil, why end
    if not Log.LOOT_HOW[how] then return nil, "Pick how it was won." end
    if not guid and how ~= "bank" then return nil, "Pick who got it." end
    local d = { ev = ev, to = guid, how = how }
    if type(item) == "number" then
        if not V.Item(item) then return nil, "Pick an item first." end
        d.li = item
    else
        item = tostring(item or ""):match("^%s*(.-)%s*$")
        if item == "" then return nil, "Pick an item on the list, or type its name." end
        d.n = item:sub(1, 60)
    end
    return Log.New("LOOT", d)
end

-- Take back the last loot record I wrote.
function V.UndoMine()
    if not RBAC.ICan("schedule") then return nil, "Only Team Captains and above record loot." end
    local st = Red.State()
    local me, best = ns.MyGUID(), nil
    for _, e in ipairs(st and st.loot or {}) do
        if e.a == me then best = e end
    end
    if not best then return nil, "Nothing of yours to undo." end
    return Log.New("LOOT_UNDO", { target = best.id })
end

---------------------------------------------------------------------------
-- Loot from the game's own chat line. When someone in the raid is given an
-- item, the game prints "<name> receives loot: [item]." The raid leader's
-- Blind Tiger reads that line and offers the item to record, so nobody has
-- to look it up and type the winner. It only reads the line: it doesn't
-- roll, pick a winner or hand anything out.
---------------------------------------------------------------------------
local function toPattern(fmt)
    return "^" .. fmt:gsub("[%(%)%.%+%-%*%?%[%]%^%$]", "%%%0"):gsub("%%%d?%$?s", "(.+)"):gsub("%%%d?%$?d", "(%%d+)") .. "$"
end

-- -> who (nil = me), item name; or nothing when the line isn't a loot line. Pure.
-- other, self = the game's own wording for the two lines.
function V.ParseLoot(msg, other, self)
    if type(msg) ~= "string" then return nil end
    local who, link = msg:match(toPattern(other or "%s receives loot: %s."))
    if not who then
        link = msg:match(toPattern(self or "You receive loot: %s."))
        if not link then return nil end
    end
    local name = link:match("|h%[(.-)%]|h") or link:match("%[(.-)%]")
    if not name or name == "" then return nil end
    return who, name
end

-- The raid a looted item belongs to: a raid with a locked list, on now (in
-- the twelve hours after the lock, or from two hours before the raid's start
-- to eight after), whose loot list has the item.
-- Tokens of no fixed slot that every boss drops are left out. Pure.
local SKIP_KIND = { [""] = true, Miscellaneous = true, ["Quest Item"] = true }
function V.LootTarget(st, itemName, now, prefer)
    local best, bestItem
    for ev, lock in pairs(st.locks) do
        local r = st.raids[ev]
        local on = lock and r and not r.cancelled and ((now >= lock.t and now <= lock.t + 12 * 3600)
            or (now >= r.at - 2 * 3600 and now <= r.at + 8 * 3600))
        if on then
            for _, it in ipairs(V.Items(r.raid)) do
                if it.n == itemName and not SKIP_KIND[it.t] and (not best or ev == prefer) then best, bestItem = r, it end
            end
        end
    end
    return best, bestItem
end

local seenLoot = {}        -- waiting to be recorded, oldest first: { ev, item, who (guid), name, t }
function V.SeenLoot() return seenLoot end

function V.OnLootChat(msg)
    local st = Red.State()
    if not st or V.Mode(st) ~= "reserve" or not RBAC.ICan("schedule") then return end
    local who, itemName = V.ParseLoot(msg, LOOT_ITEM, LOOT_ITEM_SELF)
    if not itemName then return end
    local now = ns.Now()
    local r, it = V.LootTarget(st, itemName, now, selected)
    if not r then return end
    local guid = who and ns.GUIDForName(who) or (not who and ns.MyGUID()) or nil
    local name = who and U.ShortName(who) or (ns.NameForGUID(ns.MyGUID()) or "You")
    for _, seen in ipairs(seenLoot) do
        if seen.item == it.id and seen.name == name and now - seen.t < 3 then return end   -- the same line twice
    end
    seenLoot[#seenLoot + 1] = { ev = r.id, item = it.id, who = guid, name = name, t = now }
    while #seenLoot > 40 do table.remove(seenLoot, 1) end
    ns.UI.Refresh()
end
ns.On("CHAT_MSG_LOOT", function(msg) V.OnLootChat(msg) end)

-- Record the oldest waiting item as won this way, or drop it ("skip").
function V.RecordSeen(how)
    local seen = seenLoot[1]
    if not seen then return nil, "Nothing is waiting to be recorded." end
    if how == "skip" then
        table.remove(seenLoot, 1)
        return true
    end
    if how ~= "bank" and not seen.who then return nil, U.Safe(seen.name, 40) .. " isn't on the guild roster. Record it by hand below, or skip it." end
    local ok, why = V.Assign(seen.ev, seen.item, how ~= "bank" and seen.who or nil, how)
    if not ok then return nil, why end
    table.remove(seenLoot, 1)
    return ok
end

---------------------------------------------------------------------------
-- Reserves tab (shown while the guild's loot system is Reserve)
---------------------------------------------------------------------------
local W = ns.W
local boss, filter, role, roleChosen = nil, "", nil, false
-- What the right-hand side shows: the reserve list, the loot history, or the +1 balances.
local VIEWS = { "list", "loot", "bonus" }
local VIEW_LABEL = { list = "Reserve list  >", loot = "Loot history  >", bonus = "+1 balances  >" }
local view = "list"

local function nameOf(guid)
    local st = Red.State()
    return ns.NameForGUID(guid) or (st and st.members[guid] and st.members[guid].name) or "?"
end

local function pickText(st, r, guid)
    local a, b, x = V.Picks(st, r, guid)
    local function one(id) return id ~= 0 and U.Safe(V.ItemName(id) or "?", 60) or "|cff808080empty|r" end
    if a ~= 0 and a == b then return one(a) .. " |cffffd100(two rolls)|r", a, b, x end
    return "1. " .. one(a) .. "    2. " .. (x and "|cffff6040lost: no full kit|r" or one(b)), a, b, x
end

-- What the item in a gear slot is compared with: the slots it can go in.
local SLOTS = {
    INVTYPE_HEAD = { 1 }, INVTYPE_NECK = { 2 }, INVTYPE_SHOULDER = { 3 }, INVTYPE_BODY = { 4 },
    INVTYPE_CHEST = { 5 }, INVTYPE_ROBE = { 5 }, INVTYPE_WAIST = { 6 }, INVTYPE_LEGS = { 7 },
    INVTYPE_FEET = { 8 }, INVTYPE_WRIST = { 9 }, INVTYPE_HAND = { 10 }, INVTYPE_FINGER = { 11, 12 },
    INVTYPE_TRINKET = { 13, 14 }, INVTYPE_CLOAK = { 15 }, INVTYPE_WEAPON = { 16, 17 },
    INVTYPE_2HWEAPON = { 16 }, INVTYPE_WEAPONMAINHAND = { 16 }, INVTYPE_WEAPONOFFHAND = { 17 },
    INVTYPE_HOLDABLE = { 17 }, INVTYPE_SHIELD = { 17 }, INVTYPE_RANGED = { 18 },
    INVTYPE_RANGEDRIGHT = { 18 }, INVTYPE_THROWN = { 18 }, INVTYPE_RELIC = { 18 },
}

-- The gear slots a loot-list item goes in, from the game. -> { slot, ... } or nil
function V.SlotsFor(it)
    if not GetItemInfoInstant then return nil end
    local ok, _, _, _, loc = pcall(GetItemInfoInstant, it.g)
    return ok and loc and SLOTS[loc] or nil
end

---------------------------------------------------------------------------
-- The item card: a pop-out beside the window with the item's icon, the
-- game's own tooltip (every stat), your character wearing it, and the
-- Reserve and Unreserve buttons. Icon, stats and preview are asked from the
-- game by item number; nothing is bundled.
---------------------------------------------------------------------------
local card, cardItem, cardTried

local function myCount(a, b, item) return (a == item and 1 or 0) + (b == item and 1 or 0) end

function V.CardRefresh()
    if not (card and card:IsShown() and cardItem) then return end
    local it = V.Item(cardItem)
    local st = Red.State()
    local r = st and selected and st.raids[selected]
    if not (it and r) then card:Hide() return end
    local info = ns.Loot.Item(it.g)
    card.icon:SetShown(info ~= nil and info.icon ~= nil)
    if info and info.icon then card.icon:SetTexture(info.icon) end
    card.name:SetText(U.Safe(it.n, 60))
    local q = info and info.quality and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[info.quality]
    if q then card.name:SetTextColor(q.r, q.g, q.b) else card.name:SetTextColor(W.C.text[1], W.C.text[2], W.C.text[3]) end
    card.sub:SetText(U.Safe((it.t ~= "" and (it.t .. "  -  ") or "") .. V.BossText(it), 120))
    -- The game's tooltip, held open inside the card.
    if card.tip then
        card.tip:SetOwner(card, "ANCHOR_NONE")
        card.tip:ClearAllPoints()
        card.tip:SetPoint("TOPLEFT", card, "TOPLEFT", 10, -62)
        local ok = pcall(card.tip.SetHyperlink, card.tip, "item:" .. it.g)
        if not ok then card.tip:AddLine("The game has no details for this item yet.") end
        card.tip:Show()
    end
    -- Your character with it on. Tried once per item, and again when the
    -- game has finished loading the item, so turning the model isn't undone.
    local loaded = info ~= nil and info.name ~= nil
    local key = cardItem .. (loaded and ":loaded" or "")
    if card.model and cardTried ~= key then
        cardTried = key
        pcall(card.model.SetUnit, card.model, "player")
        pcall(card.model.TryOn, card.model, "item:" .. it.g)
    end
    local me = ns.MyGUID()
    local a, b = V.Picks(st, r, me)
    local c = V.BonusPick(st, r, me)
    local mine = myCount(a, b, it.id) + (c == it.id and 1 or 0)
    local _, _, _, free = V.Bonus(st, me, ns.Now())
    local can, why = V.CanReserve(st, r, me, ns.Now())
    local hard = (st.hard[r.id] and st.hard[r.id][it.id]) or false
    local used = (a ~= 0 and 1 or 0) + (b ~= 0 and 1 or 0)
    -- Reserve is always there. The others show only when they can be used,
    -- so the card has one or two buttons most of the time, laid out left to right.
    card.reserve:SetEnabled((can and not hard and used < 2) or false)
    -- The double needs both picks: free, or the one already on this item.
    card.double:SetEnabled((can and not hard and mine < 2 and used == mine) or false)
    card.unreserve:SetEnabled((can and mine > 0) or false)
    card.bonus:SetEnabled((can and not hard and c == 0 and free > 0) or false)
    card.double:SetShown((can and not hard and mine < 2 and used == mine) or false)
    card.bonus:SetShown((can and not hard and c == 0 and free > 0) or false)
    card.unreserve:SetShown(mine > 0)
    local x = 12
    for _, b in ipairs({ card.reserve, card.double, card.bonus, card.unreserve }) do
        if b == card.reserve or b:IsShown() then
            b:ClearAllPoints()
            b:SetPoint("BOTTOMLEFT", x, 10)
            x = x + (b:GetWidth() or 100) + 4
        end
    end
    -- Compare: what you are wearing in that slot, in the game's own tooltips.
    local showCompare = ns.db.reserveCompare ~= false
    card.compare:SetText(showCompare and "Hide what I'm wearing" or "Compare with mine")
    local slots = showCompare and V.SlotsFor(it) or nil
    local worn = 0
    for i, tip in ipairs(card.worn) do
        local slot = slots and slots[i]
        local link = slot and GetInventoryItemLink and GetInventoryItemLink("player", slot)
        if link and tip.SetInventoryItem then
            worn = worn + 1
            tip:SetOwner(card, "ANCHOR_NONE")
            tip:ClearAllPoints()
            tip:SetPoint("TOPLEFT", card, "BOTTOMLEFT", 10 + (worn - 1) * 280, -22)
            pcall(tip.SetInventoryItem, tip, "player", slot)
            tip:Show()
        else
            tip:Hide()
        end
    end
    card.wornHead:SetShown(showCompare)
    card.wornHead:SetText(worn > 0 and "What you are wearing in that slot:"
        or (slots and "You have nothing in that slot." or "Nothing to compare: this isn't something you wear."))
    local who = {}
    for _, row in ipairs(V.Board(st, r)) do
        if row.item == it.id and row.guid then
            who[#who + 1] = U.Safe(nameOf(row.guid), 30) .. (row.rolls > 1 and (" x" .. row.rolls) or "") .. (row.won and " (got it)" or "")
        end
    end
    local line
    if hard then
        line = "|cffff6040Held out by the raid leaders (hard reserve).|r"
    elseif #who > 0 then
        line = "Reserved by: " .. table.concat(who, ", ")
    else
        line = "Nobody has reserved it yet."
    end
    if mine > 0 then line = "|cff40ff40You reserved this" .. (mine > 1 and " twice (two rolls)" or "") .. ".|r  " .. line end
    if can then
        line = line .. ("\nYou have used %d of your 2 reserves. A double reserve counts as both."):format(used)
        local earned, spent, held = V.Bonus(st, me, ns.Now())
        if earned > 0 or c ~= 0 then
            line = line .. ("  +1 reserves: %d to use (%d earned on progression nights, %d used, %d placed)."):format(free, earned, spent, held)
        end
    end
    if not can and why then line = line .. "\n|cffffd100" .. why .. "|r" end
    card.status:SetText(line)
end

function V.ShowCard(item)
    local main = ns.UI.Frame and ns.UI.Frame()
    if not (main and V.Item(item)) then return end
    if V.HideHelp then V.HideHelp() end
    if not card then
        card = CreateFrame("Frame", nil, main)
        card:SetSize(560, 430)
        card:SetPoint("TOPLEFT", main, "TOPRIGHT", 6, 0)
        card:SetFrameStrata("DIALOG")
        card:SetClampedToScreen(true)
        card:EnableMouse(true)
        W.Glass(card, true)
        W.Button(card, "X", 22, 20, function() card:Hide() end):SetPoint("TOPRIGHT", -6, -6)
        card.icon = card:CreateTexture(nil, "ARTWORK")
        card.icon:SetSize(40, 40)
        card.icon:SetPoint("TOPLEFT", 12, -12)
        card.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        card.name = W.Text(card, "", "GameFontNormalLarge")
        card.name:SetPoint("TOPLEFT", 62, -12)
        card.name:SetWidth(450)
        card.name:SetWordWrap(false)
        card.sub = W.Text(card, "", "GameFontHighlightSmall")
        card.sub:SetPoint("TOPLEFT", 62, -34)
        card.sub:SetWidth(450)
        card.sub:SetWordWrap(false)
        local okTip, tip = pcall(CreateFrame, "GameTooltip", "BlindTigerItemCardTip", card, "GameTooltipTemplate")
        card.tip = okTip and tip or nil
        local okModel, model = pcall(CreateFrame, "DressUpModel", nil, card)
        if okModel and model and model.SetUnit and model.TryOn then
            model:SetSize(210, 280)
            model:SetPoint("TOPRIGHT", -12, -62)
            card.model = model
            card.modelNote = W.Text(card, "Your character with it on. Rings, necks, trinkets and tokens don't show.", "GameFontDisableSmall")
            card.modelNote:SetPoint("TOPRIGHT", -12, -346)
            card.modelNote:SetWidth(210)
        end
        card.status = W.Text(card, "", "GameFontHighlightSmall")
        card.status:SetPoint("BOTTOMLEFT", 12, 42)
        card.status:SetWidth(536)
        card.bonus = W.Button(card, "Reserve +1", 100, 24, function()
            local it = V.Item(cardItem)
            if it and selected then
                ns.UI.Try("+1 pick placed on " .. U.Safe(it.n, 60) .. ". It is used up when the list is locked.", V.PickBonus, selected, it.id)
                ns.UI.Refresh()
            end
        end)
        card.bonus:SetPoint("BOTTOMLEFT", 220, 10)
        card.bonus:HookScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:AddLine("+1 reserve")
            GameTooltip:AddLine("An extra pick on this raid, on top of your two. You earn one +1 for each progression night you attend, and it is used up when the raid leader locks the list. One per raid.", 0.8, 0.8, 0.8, true)
            GameTooltip:Show()
        end)
        card.bonus:HookScript("OnLeave", GameTooltip_Hide)
        card.compare = W.Button(card, "Compare with mine", 136, 24, function()
            ns.db.reserveCompare = ns.db.reserveCompare == false
            V.CardRefresh()
        end)
        card.compare:SetPoint("BOTTOMLEFT", 412, 10)
        card.wornHead = W.Text(card, "", "GameFontNormalSmall")
        card.wornHead:SetPoint("TOPLEFT", card, "BOTTOMLEFT", 12, -4)
        card.worn = {}
        for i = 1, 2 do
            local okWorn, tip = pcall(CreateFrame, "GameTooltip", "BlindTigerItemCardWorn" .. i, card, "GameTooltipTemplate")
            if okWorn and tip then card.worn[i] = tip end
        end
        card.double = W.Button(card, "Reserve x2", 100, 24, function()
            local it = V.Item(cardItem)
            if it and selected then
                ns.UI.Try("Both picks are on " .. U.Safe(it.n, 60) .. ": two rolls.", V.PickDouble, selected, it.id)
                ns.UI.Refresh()
            end
        end)
        card.double:SetPoint("BOTTOMLEFT", 116, 10)
        card.double:HookScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:AddLine("Double reserve")
            GameTooltip:AddLine("Puts both of your picks on this item, for two rolls on it. It uses both of your 2 reserves.", 0.8, 0.8, 0.8, true)
            GameTooltip:Show()
        end)
        card.double:HookScript("OnLeave", GameTooltip_Hide)
        card.reserve = W.Button(card, "Reserve", 100, 24, function()
            local it = V.Item(cardItem)
            if it and selected then ns.UI.Try("Reserved " .. U.Safe(it.n, 60) .. ".", V.Pick, selected, it.id); ns.UI.Refresh() end
        end, "accent")
        card.reserve:SetPoint("BOTTOMLEFT", 12, 10)
        card.unreserve = W.Button(card, "Unreserve", 84, 24, function()
            local it = V.Item(cardItem)
            if it and selected then ns.UI.Try("Unreserved " .. U.Safe(it.n, 60) .. ".", V.Unpick, selected, it.id); ns.UI.Refresh() end
        end)
        card.unreserve:SetPoint("BOTTOMLEFT", 324, 10)
    end
    cardItem = item
    card:Show()
    V.CardRefresh()
end

-- Which raid the Reserves tab shows.
function V.Select(ev) selected = ev end

function V.HideCard()
    if card then card:Hide() end
end

---------------------------------------------------------------------------
-- Help: how Reserve works, inside the game. A pop-out beside the window,
-- opened from the Help button on the Reserves tab. The kit lines are built
-- from the guild's own Raid Kit lists, so they follow any change made there.
---------------------------------------------------------------------------
V.HELP = {
    { "For raiders", {
        "1. Set your role once: the Role button on the Raids tab, from the roles your class can play. Your sign-up, kit list, kit check and loot filter follow it.",
        "2. Sign up on the Raids tab. Anyone can. A Team Captain or above selects who goes, and only selected raiders can reserve.",
        "3. Press Reserves for this raid. Click an item for its card (stats, a try-on preview, what you wear now), then Reserve.",
        "4. Bring your full kit to the ready check.",
        "5. Before you zone in, check this tab says LOCKED. That is the list the raid leader rolls from.",
    } },
    { "The rules", {
        "Two reserves per raid: two different items, or both on one item for two rolls (Reserve x2). Everyone in the guild can see them. Change them freely until the list is locked.",
        "Reserved by one raider: it is theirs. Reserved by several: they roll, and ties roll again. Reserved by nobody: Need for main spec, then Greed, then the guild bank.",
        "If an item drops twice, the raiders still in line roll for it and the first winner is out. Winning one reserve doesn't cost you the other.",
        "The raid leader calls the rolls and hands out the loot. Blind Tiger doesn't roll or hand out anything.",
    } },
    { "The +1 reserve", {
        "You earn one +1 for each progression night you attend. It is an extra pick on a later raid, on top of your two: Reserve +1 on the item card, one per raid. It is used up when that list is locked.",
    } },
    { "The kit rule", {
        "At the ready check you need everything on your role's list: flask, food, every elixir, and a weapon buff where the list has one.",
        "Missing anything costs a +1 if you hold one, and you keep both picks. With no +1, you lose your second pick.",
    } },
}
V.HELP_LEADER = { "For raid leaders", {
    "Schedule the raid and tick Progression night if it is one. Select raiders in the roster. Run a ready check outside the raid, then press Lock reserves and do the pull timer.",
    "Call the rolls from the locked list. When you hand out an item it shows at the bottom of the leader tools: click Reserve, Need, Greed or Bank. Boss kills take attendance, which is what pays the +1 on a progression night.",
} }

-- The help text as lines, for this player. Pure but for the kit lists it is given.
function V.HelpText(leader, kitLines)
    local out = {}
    local function section(s)
        out[#out + 1] = "|cffffd100" .. s[1] .. "|r"
        for _, line in ipairs(s[2]) do out[#out + 1] = line end
        if s[1] == "The kit rule" then
            for _, line in ipairs(kitLines or {}) do out[#out + 1] = line end
        end
        out[#out + 1] = " "
    end
    for _, s in ipairs(V.HELP) do section(s) end
    if leader then section(V.HELP_LEADER) end
    out[#out] = nil
    return out
end

-- "Tank: elixir, elixir, elixir" for each role, from the guild's kit lists.
function V.KitLines(st)
    local K, out = ns.Kit, {}
    if not (K and st) then return out end
    for _, role in ipairs(K.ROLES) do
        local elixirs = K.Elixirs(K.List(st, role))
        if #elixirs > 0 then out[#out + 1] = "  " .. K.ROLE_LABEL[role] .. ": " .. U.Safe(table.concat(elixirs, ", "), 160) end
    end
    return out
end

local help
function V.ToggleHelp()
    local main = ns.UI.Frame and ns.UI.Frame()
    if not main then return end
    if help and help:IsShown() then help:Hide() return end
    if not help then
        help = CreateFrame("Frame", nil, main)
        help:SetSize(560, 600)
        help:SetPoint("TOPLEFT", main, "TOPRIGHT", 6, 0)
        help:SetFrameStrata("DIALOG")
        help:SetClampedToScreen(true)
        help:EnableMouse(true)
        W.Glass(help, true)
        W.Button(help, "X", 22, 20, function() help:Hide() end):SetPoint("TOPRIGHT", -6, -6)
        local title = W.Text(help, "How Reserve works", "GameFontNormalLarge")
        title:SetPoint("TOPLEFT", 14, -12)
        help.text = W.Text(help, "", "GameFontHighlightSmall")
        help.text:SetPoint("TOPLEFT", 14, -40)
        help.text:SetWidth(530)
        if help.text.SetSpacing then help.text:SetSpacing(2) end
    end
    V.HideCard()
    help.text:SetText(table.concat(V.HelpText(RBAC.ICan("schedule"), V.KitLines(Red.State())), "\n"))
    -- As tall as the text needs.
    local h = help.text.GetStringHeight and help.text:GetStringHeight()
    if type(h) == "number" and h > 0 then help:SetHeight(h + 56) end
    help:Show()
end

function V.HideHelp()
    if help then help:Hide() end
end

ns.UI.AddTab("reserve", "Reserves", "view", function(p)
    p:SetScript("OnHide", function() V.HideCard(); V.HideHelp() end)
    p.helpBtn = W.Button(p, "Help", 60, 22, V.ToggleHelp)
    p.helpBtn:SetPoint("TOPRIGHT", -4, 0)
    p.helpBtn:HookScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine("How Reserve works")
        GameTooltip:AddLine("The rules for raiders, the +1 reserve, the kit rule, and what raid leaders do.", 0.8, 0.8, 0.8, true)
        GameTooltip:Show()
    end)
    p.helpBtn:HookScript("OnLeave", GameTooltip_Hide)
    p.raidBtn = W.Button(p, "", 250, 22, function()
        local st = Red.State()
        local list = V.Raids(st, ns.Now())
        local at = 0
        for i, r in ipairs(list) do if r.id == selected then at = i end end
        local nxt = list[at % math.max(#list, 1) + 1]
        selected, boss = nxt and nxt.id or nil, nil
        ns.UI.Refresh()
    end)
    p.raidBtn:SetPoint("TOPLEFT", 0, 0)
    p.status = W.Text(p, "", "GameFontHighlightSmall")
    p.status:SetPoint("TOPLEFT", 260, -5)
    p.status:SetPoint("RIGHT", -70, 0)
    p.status:SetWordWrap(false)
    p.mine = W.Text(p, "", "GameFontHighlightSmall")
    p.mine:SetPoint("TOPLEFT", 0, -32)
    p.mine:SetWidth(540)
    p.mine:SetWordWrap(false)
    p.clear = {}
    for slot = 1, 2 do
        local b = W.Button(p, "Clear " .. slot, 64, 20, function()
            if selected then ns.UI.Try("Pick " .. slot .. " cleared.", V.Clear, selected, slot) end
        end)
        b:SetPoint("TOPRIGHT", -4 - (2 - slot) * 68, -28)
        p.clear[slot] = b
    end

    -- Left: the raid's loot list. A click reserves the item.
    p.roleBtn = W.Button(p, "All roles  >", 100, 20, function()
        local at = 0
        for i, r in ipairs(V.ROLES) do if r == role then at = i end end
        role = V.ROLES[at + 1]
        roleChosen = true
        ns.UI.Refresh()
    end)
    p.roleBtn:SetPoint("TOPLEFT", 134, -58)
    p.roleBtn:HookScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine("Show items for one role")
        GameTooltip:AddLine("Tank, Melee DPS, Ranged DPS, Caster or Healer. Caster is Balance Druids, Mages, Warlocks, Shadow Priests and Elemental Shamans.", 0.8, 0.8, 0.8, true)
        GameTooltip:AddLine("Each item is tagged from its main stats. Tier tokens, quest items, recipes and a few pieces with no published stats show under every role.", 0.8, 0.8, 0.8, true)
        GameTooltip:Show()
    end)
    p.roleBtn:HookScript("OnLeave", GameTooltip_Hide)
    p.bossBtn = W.Button(p, "All bosses", 130, 20, function()
        local st = Red.State()
        local r = st and selected and st.raids[selected]
        local n = r and #V.Bosses(r.raid) or 0
        boss = (boss or 0) + 1
        if boss > n then boss = nil end
        ns.UI.Refresh()
    end)
    p.bossBtn:SetPoint("TOPLEFT", 0, -58)
    p.search = W.Edit(p, 90, 30)
    p.search:SetPoint("TOPLEFT", 238, -58)
    p.search:SetScript("OnTextChanged", function(self)
        filter = (self:GetText() or ""):lower()
        ns.UI.Refresh()
    end)
    p.items = W.List(p, 330, 200, 18, function(row, it)
        if not row.icon then
            row.icon = row:CreateTexture(nil, "ARTWORK")
            row.icon:SetSize(14, 14)
            row.icon:SetPoint("LEFT", 4, 0)
            row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        end
        local info = ns.Loot.Item(it.g)
        row.icon:SetShown(info ~= nil and info.icon ~= nil)
        if info and info.icon then row.icon:SetTexture(info.icon) end
        local name = p.items.Col(row, 1, 22, 164)
        name:SetText(U.Safe(it.n, 60))
        local q = info and info.quality and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[info.quality]
        if q then name:SetTextColor(q.r, q.g, q.b) else name:SetTextColor(W.C.text[1], W.C.text[2], W.C.text[3]) end
        p.items.Col(row, 2, 188, 106):SetText("|cff909090" .. U.Safe(it.t, 30) .. "|r")
        p.items.Col(row, 3, 296, 30, "RIGHT"):SetText(it.hard and "|cffff6040HR|r" or (it.count and it.count > 0 and it.count or ""))
        row:SetScript("OnEnter", function(self)
            -- A short note only. The full game tooltip (and the compare
            -- tooltips it brings) covered both lists; the stats are on the card.
            GameTooltip:SetOwner(self, "ANCHOR_BOTTOMLEFT")
            GameTooltip:AddLine(U.Safe(it.n, 60))
            if it.t ~= "" then GameTooltip:AddLine(U.Safe(it.t, 40), 0.8, 0.8, 0.8) end
            GameTooltip:AddLine("For: " .. (V.RoleText(it) or "every role"), 0.8, 0.8, 0.8)
            GameTooltip:AddLine("Drops from: " .. U.Safe(V.BossText(it), 120), 0.8, 0.8, 0.8, true)
            if it.hard then GameTooltip:AddLine("Held out by the raid leaders (hard reserve).", 1, 0.4, 0.25) end
            GameTooltip:AddLine("Click for the item card: stats, a try-on preview, and Reserve.", 1, 0.82, 0)
            GameTooltip:Show()
        end)
        row:SetScript("OnLeave", GameTooltip_Hide)
    end, function(it)
        if not (it and selected) then return end
        V.ShowCard(it.id)
        ns.UI.Refresh()
    end)
    p.items.key = "id"

    p.roleNote = W.Text(p, "", "GameFontDisableSmall")
    p.roleNote:SetPoint("TOPLEFT", 0, -44)
    p.roleNote:SetWidth(330)
    p.roleNote:SetWordWrap(false)

    -- Right: the reserve list everyone sees.
    p.viewBtn = W.Button(p, VIEW_LABEL.list, 130, 20, function()
        local at = 1
        for i, v in ipairs(VIEWS) do if v == view then at = i end end
        view = VIEWS[at % #VIEWS + 1]
        ns.UI.Refresh()
    end)
    p.viewBtn:SetPoint("TOPLEFT", 350, -58)
    p.viewBtn:HookScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine("Reserve list, loot history, +1 balances")
        GameTooltip:AddLine("Click to step through them: who reserved what, who was given what, and who holds a +1 reserve from progression nights.", 0.8, 0.8, 0.8, true)
        GameTooltip:Show()
    end)
    p.viewBtn:HookScript("OnLeave", GameTooltip_Hide)
    -- Loot history: every loot record, newest first.
    p.loot = W.List(p, 340, 200, 18, function(row, e)
        local info = e.item and ns.Loot.Item(e.item)
        p.loot.Col(row, 1, 4, 138):SetText(U.Safe(e.name or (info and info.name) or (e.item and ("Item " .. e.item)) or "?", 60))
        p.loot.Col(row, 2, 146, 88):SetText(e.to and U.Safe(nameOf(e.to), 40) or "Guild bank")
        p.loot.Col(row, 3, 238, 58):SetText("|cff909090" .. (ns.Loot.HOW[e.how] or (e.amt and (e.amt .. " DKP")) or "") .. "|r")
        p.loot.Col(row, 4, 298, 40, "RIGHT"):SetText("|cff909090" .. date("%m/%d", e.t) .. "|r")
    end)
    p.loot.key = "id"
    -- +1 balances: one line per raider who has earned one.
    p.bonus = W.List(p, 340, 200, 18, function(row, e)
        local head = e.header
        p.bonus.Col(row, 1, 4, 120):SetText(head and "|cffffd100Raider|r" or U.Safe(nameOf(e.guid), 40))
        p.bonus.Col(row, 2, 128, 50, "RIGHT"):SetText(head and "|cffffd100Earned|r" or e.earned)
        p.bonus.Col(row, 3, 182, 44, "RIGHT"):SetText(head and "|cffffd100Used|r" or e.used)
        p.bonus.Col(row, 4, 230, 50, "RIGHT"):SetText(head and "|cffffd100Placed|r" or e.held)
        p.bonus.Col(row, 5, 284, 50, "RIGHT"):SetText(head and "|cffffd100To use|r" or e.free)
    end)
    p.bonus.key = "guid"
    p.boardHead = W.Text(p, "", "GameFontNormalSmall")
    p.boardHead:SetPoint("TOPLEFT", 488, -62)
    p.boardHead:SetPoint("RIGHT", -4, 0)
    p.boardHead:SetWordWrap(false)
    p.board = W.List(p, 340, 200, 18, function(row, e)
        local it = V.Item(e.item)
        p.board.Col(row, 1, 4, 170):SetText(e.first and U.Safe(it and it.n or "?", 60) or "")
        if e.hard then
            p.board.Col(row, 2, 178, 110):SetText("|cffff6040Hard reserve|r")
            p.board.Col(row, 3, 290, 50):SetText("")
            return
        end
        p.board.Col(row, 2, 178, 110):SetText(U.Safe(nameOf(e.guid), 40) .. (e.rolls > 1 and (" |cffffd100x" .. e.rolls .. "|r") or ""))
        p.board.Col(row, 3, 290, 50):SetText(e.won and "|cff40ff40got it|r" or "")
    end, function(e)
        if e and e.item then V.ShowCard(e.item) end
        ns.UI.Refresh()
    end)
    p.board.key = "id"
    p.empty = W.Text(p, "", "GameFontHighlightSmall")
    p.empty:SetPoint("TOPLEFT", 354, -88)
    p.empty:SetWidth(330)

    -- Raid leader tools (Team Captain and above) fold away at the bottom.
    function p.place()
        local can = RBAC.ICan("schedule")
        p.fold:SetShown(can)
        p.fold:ClearAllPoints()
        p.fold:SetPoint("BOTTOMLEFT", 0, can and (p.fold:Height() - 22) or 0)
        local below = can and (p.fold:Height() + 8) or 0
        p.items:Stretch(0, -84, nil, below)
        p.board:Stretch(350, -84, nil, below)
        p.loot:Stretch(350, -84, nil, below)
        p.bonus:Stretch(350, -84, nil, below)
    end
    p.fold = W.Accordion(p, "Raid leader: lock the list and record loot", 700, 140, "reserveLeader", function() p.place(); ns.UI.Refresh() end)
    local s = CreateFrame("Frame", nil, p.fold.body)
    s:SetPoint("TOPLEFT", 0, 0)
    s:SetSize(700, 140)
    p.tools = s
    s.lock = W.Button(s, "Lock reserves", 130, 22)
    s.lock:SetPoint("TOPLEFT", 0, -2)
    s.lock:SetScript("OnClick", ns.UI.Confirm(s.lock, function()
        if not selected then return end
        local st = Red.State()
        if st and st.locks[selected] then
            ns.UI.Try("Reserves unlocked. Raiders can change their picks again.", V.Unlock, selected)
        elseif ns.UI.Try("Reserves locked. Have every raider open Reserves and see LOCKED before going in.", V.Lock, selected) then
            local r = Red.State().raids[selected]
            if not ns.mock and IsInGroup and IsInGroup() and SendChatMessage then
                SendChatMessage(("Blind Tiger: reserves for %s are LOCKED. Open the Reserves tab and check you see LOCKED before you zone in."):format(r.title),
                    IsInRaid() and "RAID" or "PARTY")
            end
        end
    end))
    s.hard = W.Button(s, "Hard reserve item", 150, 22, function()
        local it = p.items.selected
        if not (selected and it) then ns.UI.Say("Click an item in the loot list first.") return end
        local st = Red.State()
        local on = not (st.hard[selected] and st.hard[selected][it.id])
        ns.UI.Try(on and (U.Safe(it.n, 60) .. " is held out of the reserves.") or (U.Safe(it.n, 60) .. " can be reserved again."),
            V.Hard, selected, it.id, on)
    end)
    s.hard:SetPoint("TOPLEFT", 136, -2)
    s.drop = W.Button(s, "No full kit: penalty", 190, 22, function()
        local e = p.board.selected
        if not (selected and e and e.guid) then ns.UI.Say("Click the raider in the reserve list first.") return end
        if ns.UI.Try("Kit penalty recorded.", V.Drop, selected, e.guid) then
            local now = Red.State()
            local paid = now.raids[selected] and V.Paid(now, now.raids[selected], e.guid)
            ns.UI.Say(U.Safe(nameOf(e.guid), 40) .. (paid and " paid the kit penalty with a +1 and keeps both picks." or " lost their second pick."))
        end
    end)
    s.drop:SetPoint("TOPLEFT", 292, -2)
    s.undo = W.Button(s, "Undo my last loot record", 180, 22, function()
        ns.UI.Try("Your last loot record was taken back.", V.UndoMine)
    end)
    s.undo:SetPoint("TOPLEFT", 488, -2)

    s.what = W.Text(s, "", "GameFontHighlightSmall")
    s.what:SetPoint("TOPLEFT", 0, -34)
    s.what:SetWidth(690)
    s.what:SetWordWrap(false)
    s.res = W.Button(s, "Assigned: reserve winner", 190, 22, function()
        local e = p.board.selected
        if not (selected and e and e.guid) then ns.UI.Say("Click the winner's row in the reserve list first.") return end
        ns.UI.Try(("%s recorded for %s."):format(U.Safe(V.ItemName(e.item) or "?", 60), U.Safe(nameOf(e.guid), 40)),
            V.Assign, selected, e.item, e.guid, "res")
    end, "accent")
    s.res:SetPoint("TOPLEFT", 0, -56)
    W.Text(s, "Not reserved: item", "GameFontHighlightSmall"):SetPoint("TOPLEFT", 0, -90)
    s.item = W.Edit(s, 170, 60)
    s.item:SetPoint("TOPLEFT", 104, -86)
    W.Text(s, "to", "GameFontHighlightSmall"):SetPoint("TOPLEFT", 282, -90)
    s.who = W.Edit(s, 110, 40)
    s.who:SetPoint("TOPLEFT", 298, -86)
    local function other(how)
        return function()
            if not selected then return end
            local typed = (s.item:GetText() or ""):match("^%s*(.-)%s*$")
            local it = p.items.selected
            local item = typed ~= "" and typed or (it and it.id)
            if typed ~= "" then
                -- A typed name that is on the list is recorded as the list's item.
                local st = Red.State()
                for _, row in ipairs(V.Items(st.raids[selected] and st.raids[selected].raid or "")) do
                    if row.n:lower() == typed:lower() then item = row.id end
                end
            end
            local guid
            if how ~= "bank" then
                local name = (s.who:GetText() or ""):match("^%s*(.-)%s*$")
                guid = name ~= "" and ns.GUIDForName(name) or nil
                if not guid then ns.UI.Say(name == "" and "Type who got it." or ("Not in the guild roster: " .. U.Safe(name, 40))) return end
            end
            if ns.UI.Try("Loot recorded: " .. V.HOW[how] .. ".", V.Assign, selected, item, guid, how) then
                s.item:SetText("")
                s.who:SetText("")
            end
        end
    end
    s.need = W.Button(s, "Need", 70, 22, other("need"))
    s.need:SetPoint("TOPLEFT", 418, -86)
    s.greed = W.Button(s, "Greed", 70, 22, other("greed"))
    s.greed:SetPoint("TOPLEFT", 492, -86)
    s.bank = W.Button(s, "Guild bank", 90, 22, other("bank"))
    s.bank:SetPoint("TOPLEFT", 566, -86)
    -- Items the game's loot line showed being given out, one at a time.
    s.seen = W.Text(s, "", "GameFontHighlightSmall")
    s.seen:SetPoint("TOPLEFT", 0, -120)
    s.seen:SetWidth(330)
    s.seen:SetWordWrap(false)
    s.seenBtns = {}
    local SEEN = { { "res", "Reserve", 70 }, { "need", "Need", 56 }, { "greed", "Greed", 56 }, { "bank", "Bank", 56 }, { "skip", "Skip", 50 } }
    local x = 336
    for _, b in ipairs(SEEN) do
        local btn = W.Button(s, b[2], b[3], 22, function()
            local seen = seenLoot[1]
            if not seen then return end
            local label = U.Safe(V.ItemName(seen.item) or "?", 60)
            ns.UI.Try(b[1] == "skip" and ("Skipped " .. label .. ".") or (label .. " recorded: " .. V.HOW[b[1]] .. "."), V.RecordSeen, b[1])
            ns.UI.Refresh()
        end, b[1] == "res" and "accent" or nil)
        btn:SetPoint("TOPLEFT", x, -116)
        x = x + b[3] + 4
        s.seenBtns[b[1]] = btn
    end
    p.place()
end, function(p)
    local st = Red.State()
    if not st then return end
    local list = V.Raids(st, ns.Now())
    local r
    for _, x in ipairs(list) do if x.id == selected then r = x end end
    r = r or list[1]
    selected = r and r.id or nil
    p.place()
    local can = RBAC.ICan("schedule")
    for _, b in ipairs(p.clear) do b:SetShown(false) end
    if not r then
        p.raidBtn:SetText("No raid scheduled")
        p.status:SetText(V.WaitingForSwitch()
            and "|cffffd100Waiting to confirm the guild's switch to Reserve.|r It confirms when an Officer or the Guild Master is online. Type /tiger sync to ask now."
            or "A Team Captain or above schedules raids on the Raids tab.")
        p.mine:SetText("")
        p.bossBtn:SetText("All bosses")
        p.boardHead:SetText("")
        p.loot:SetItems({})
        p.bonus:SetItems({})
        p.empty:SetText("")
        p.items:SetItems({})
        p.board:SetItems({})
        return
    end
    local me = ns.MyGUID()
    local lock = st.locks[r.id]
    p.raidBtn:SetText(U.Safe(r.title, 24) .. ", " .. date("%b %d", r.at) .. (#list > 1 and "  >" or ""))
    p.status:SetText(lock and ("|cffff6040LOCKED|r by %s, %s. This is the list the raid leader rolls from."):format(
            U.Safe(nameOf(lock.by), 30), date("%b %d %I:%M %p", lock.t))
        or "|cff40ff40Open|r. Click an item for its card, then Reserve. Two picks each, until the raid leader locks the list.")
    if V.WaitingForSwitch() then
        p.status:SetText("|cffffd100Waiting to confirm the guild's switch to Reserve.|r It confirms when an Officer or the Guild Master is online. Type /tiger sync to ask now.")
    end
    local okToPick, why = V.CanReserve(st, r, me, ns.Now())
    local text, a, b = pickText(st, r, me)
    if ns.Raids.IsPicked(r, me) or (lock and lock.p[me]) then
        local bonusPick = V.BonusPick(st, r, me)
        local _, _, _, free = V.Bonus(st, me, ns.Now())
        local extra = ""
        if bonusPick ~= 0 then
            extra = "    +1. " .. U.Safe(V.ItemName(bonusPick) or "?", 60)
        elseif free > 0 then
            extra = ("    |cffffd100+1 reserves to use: %d|r"):format(free)
        end
        if V.Paid(st, r, me) then extra = extra .. "    |cffff6040No full kit: paid with a +1|r" end
        p.mine:SetText("Your picks:  " .. text .. extra)
    else
        p.mine:SetText(why or "")
    end
    p.clear[1]:SetShown(okToPick and a ~= 0 or false)
    p.clear[2]:SetShown(okToPick and b ~= 0 or false)

    local names = V.Bosses(r.raid)
    if boss and boss > #names then boss = nil end
    p.bossBtn:SetText(boss and U.Safe(names[boss], 18) or "All bosses  >")
    -- The list opens on your own role; the button still steps through the rest.
    if not roleChosen and ns.Kit then role = ns.Kit.LOOT_ROLE[ns.Kit.MyRole()] end
    p.roleBtn:SetText(role and V.ROLE_LABEL[role] or "All roles  >")
    local counts, hard, rows = V.Counts(st, r), st.hard[r.id] or {}, {}
    for _, it in ipairs(V.Items(r.raid, boss, filter)) do
        if V.FitsRole(it, role) then rows[#rows + 1] = { id = it.id, n = it.n, t = it.t, b = it.b, g = it.g, roles = it.roles, raid = it.raid, count = counts[it.id], hard = hard[it.id] or false } end
    end
    p.items:SetItems(rows)
    p.roleNote:SetShown(role ~= nil)
    p.roleNote:SetText(("%d items for %s, with the ones every role can use."):format(#rows, V.ROLE_LABEL[role] or ""))

    local board = V.Board(st, r)
    local people = {}
    for _, e in ipairs(board) do if e.guid then people[e.guid] = true end end
    local n = 0
    for _ in pairs(people) do n = n + 1 end
    p.viewBtn:SetText(VIEW_LABEL[view])
    p.board.scroll:SetShown(view == "list")
    p.loot.scroll:SetShown(view == "loot")
    p.bonus.scroll:SetShown(view == "bonus")
    p.board:SetItems(board)
    if view == "loot" then
        local entries = ns.Loot.Entries(st)
        table.sort(entries, function(x, y)
            if x.t ~= y.t then return x.t > y.t end
            return x.id > y.id
        end)
        p.loot:SetItems(entries)
        p.boardHead:SetText(("%d items given out"):format(#entries))
        p.empty:SetShown(#entries == 0)
        p.empty:SetText("No loot recorded yet. It shows here when the raid leader records who got an item.")
    elseif view == "bonus" then
        local rows = V.Balances(st, ns.Now())
        p.boardHead:SetText("One +1 per progression night attended")
        p.empty:SetShown(#rows == 0)
        p.empty:SetText("Nobody has earned a +1 reserve yet. The raid has to be scheduled as a progression night, with attendance taken that night.")
        if #rows > 0 then table.insert(rows, 1, { guid = "header", header = true }) end
        p.bonus:SetItems(rows)
    else
        p.boardHead:SetText(("%s%d raiders with picks"):format(lock and "Locked. " or "", n))
        p.empty:SetShown(#board == 0)
        p.empty:SetText("No reserves yet. Selected raiders click an item on the left, then Reserve.")
    end
    V.CardRefresh()

    if can then
        local s = p.tools
        s.lock:SetText(lock and "Unlock reserves" or "Lock reserves")
        local it, e = p.items.selected, p.board.selected
        s.hard:SetText(it and hard[it.id] and "Lift hard reserve" or "Hard reserve item")
        s.hard:SetEnabled(not lock)
        s.drop:SetEnabled(lock ~= nil)
        local line
        if e and e.guid then
            line = ("Selected: %s for %s. %d still in line for it."):format(U.Safe(V.ItemName(e.item) or "?", 60), U.Safe(nameOf(e.guid), 40), e.left)
        elseif it then
            line = "Selected item: " .. U.Safe(it.n, 60) .. ". Type who got it below, or leave the name empty for the guild bank."
        else
            line = "Click a winner in the reserve list, or an item in the loot list, then record it."
        end
        s.what:SetText(line)
        local seen = seenLoot[1]
        for _, btn in pairs(s.seenBtns) do btn:SetShown(seen ~= nil) end
        if seen then
            local reserved = false
            for _, row in ipairs(V.Board(st, st.raids[seen.ev] or r)) do
                if row.item == seen.item and row.guid == seen.who and not row.won then reserved = true end
            end
            s.seenBtns.res:SetEnabled(reserved)
            s.seen:SetText(("Looted: |cffffd100%s|r got %s%s. How?"):format(U.Safe(seen.name, 30), U.Safe(V.ItemName(seen.item) or "?", 40),
                #seenLoot > 1 and (" (+" .. (#seenLoot - 1) .. " more)") or ""))
        else
            s.seen:SetText("|cff808080Loot handed out in the raid shows here to record with one click.|r")
        end
    end
end)

-- Room for the two lists, plus the leader tools when they are open.
ns.UI.Need("reserve", function(p)
    return 84 + 150 + (RBAC.ICan("schedule") and (p.fold:Height() + 8) or 0)
end)
if ns.UI.When then
    ns.UI.When("reserve", function() return V.On() or V.WaitingForSwitch() end)
    ns.UI.When("standings", function() return not V.On() end)
    -- Under Reserve, loot history and +1 balances live on the Reserves tab.
    ns.UI.When("raid", function() return not V.On() end)
end
