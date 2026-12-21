-- Blind Tiger: Builds. A leveling talent order for every class and spec, one
-- point a level from 10 to 60, with what you have taken so far marked off.
-- It only shows the order: the player spends every point in the game's own
-- talent window. The orders come from classicwowforever.com (CC BY 4.0) and
-- are built into Modules/BuildData.lua by tools/builds/build.py.
local _, ns = ...
local B = {}
ns.Builds = B

local W, U = ns.W, ns.U
local D = ns.BuildData

function B.Classes() return D.order end
function B.Class(token) return D.classes[token] end

-- The build of a class by key; the first one when the key is unknown.
function B.Build(token, key)
    local c = D.classes[token]
    if not c then return nil end
    for i, b in ipairs(c.builds) do
        if b.key == key then return b, i end
    end
    return c.builds[1], 1
end

-- One entry for each of the 51 points, in the order they are taken.
function B.Points(build)
    local out = {}
    for _, s in ipairs(build.steps) do
        local n = s[2] - s[1] + 1
        for i = 1, n do
            out[#out + 1] = { level = s[1] + i - 1, talent = s[3], rank = s[4] - n + i }
        end
    end
    return out
end

-- The player's own talents as the game reports them: name -> { rank, max, tab },
-- and the points spent. nil when this client has no talent list for addons.
function B.Known()
    if type(GetNumTalentTabs) ~= "function" or type(GetNumTalents) ~= "function" or type(GetTalentInfo) ~= "function" then return nil end
    local okT, tabs = pcall(GetNumTalentTabs)
    local known, spent, any = {}, 0, false
    for tab = 1, (okT and tonumber(tabs) or 0) do
        local okN, n = pcall(GetNumTalents, tab)
        for i = 1, (okN and tonumber(n) or 0) do
            local ok, name, _, _, _, rank, maxRank = pcall(GetTalentInfo, tab, i)
            if ok and type(name) == "string" and name ~= "" then
                local r = tonumber(rank) or 0
                known[name] = { rank = r, max = tonumber(maxRank), tab = tab }
                spent = spent + r
                any = true
            end
        end
    end
    if not any then return nil end
    return known, spent
end

-- Talent points waiting to be spent, when the game says. nil when it doesn't.
function B.Unspent()
    if type(UnitCharacterPoints) ~= "function" then return nil end
    local ok, n = pcall(UnitCharacterPoints, "player")
    n = ok and tonumber(n) or nil
    if n and n >= 0 then return n end
    return nil
end

-- "Spirit Tap x5, Shadow Reach x2" for a run of points.
local function runText(points, first, count)
    local parts, last = {}, nil
    for i = first, math.min(#points, first + count - 1) do
        local p = points[i]
        if last and last.talent == p.talent then
            last.n = last.n + 1
        else
            last = { talent = p.talent, n = 1 }
            parts[#parts + 1] = last
        end
    end
    for i, part in ipairs(parts) do
        parts[i] = part.n > 1 and (part.talent .. " x" .. part.n) or part.talent
    end
    return table.concat(parts, ", ")
end
B.RunText = runText

-- Where a player stands on a build.
--   known  : B.Known() for a character of this class, or nil
--   level  : the character's level, or nil
-- Returns the rows to show and a summary:
--   rows[i]  = { a, z, talent, rank, max, tree, state = "done"|"part"|"next"|"", have }
--   sum.done = points of the order already taken (with known)
--   sum.next = the next point to take: { level, talent, rank, index }
--   sum.other = points spent on something the order never takes
--   sum.missing = talents of the order the game's own list does not have
function B.Progress(cls, build, known, level)
    local points, rows, sum = B.Points(build), {}, { done = 0, total = 0, other = 0, missing = {} }
    sum.total = #points
    local final = {}
    for _, s in ipairs(build.steps) do final[s[3]] = s[4] end

    if known then
        local matched, spent = 0, 0
        for _, t in pairs(known) do spent = spent + t.rank end
        for talent, top in pairs(final) do
            local k = known[talent]
            if k then matched = matched + math.min(k.rank, top) else sum.missing[#sum.missing + 1] = talent end
        end
        table.sort(sum.missing)
        sum.other = spent - matched
        for i, p in ipairs(points) do
            local k = known[p.talent]
            if k and k.rank >= p.rank then
                sum.done = sum.done + 1
            elseif not sum.next then
                sum.next = { level = p.level, talent = p.talent, rank = p.rank, index = i }
            end
        end
    elseif level then
        -- No talent list from the game: go by level alone, one point a level from 10.
        for i, p in ipairs(points) do
            if p.level > level and not sum.next then sum.next = { level = p.level, talent = p.talent, rank = p.rank, index = i } end
        end
    end

    for _, s in ipairs(build.steps) do
        local info = cls.talents[s[3]]
        local row = { a = s[1], z = s[2], talent = s[3], rank = s[4], max = info and info[2] or s[4],
            tree = info and cls.trees[info[1]] or "", state = "" }
        if known then
            local have = known[s[3]] and known[s[3]].rank or 0
            local n = s[2] - s[1] + 1
            row.have = have
            if have >= s[4] then row.state = "done"
            elseif have > s[4] - n then row.state = "part" end
        end
        rows[#rows + 1] = row
    end
    if sum.next then
        -- Mark the step that holds the next point.
        local seen = 0
        for _, row in ipairs(rows) do
            seen = seen + (row.z - row.a + 1)
            if seen >= sum.next.index then
                if row.state == "" then row.state = "next" end
                row.isNext = true
                break
            end
        end
    end
    return rows, sum
end

---------------------------------------------------------------------------
-- What the tab is showing
---------------------------------------------------------------------------
local shownClass   -- nil = the class being played

local function myClass()
    local _, token = UnitClass("player")
    return D.classes[token] and token or nil
end

local function picks()
    if not ns.db then return {} end
    ns.db.builds = ns.db.builds or {}
    return ns.db.builds
end

function B.ShownClass()
    return shownClass or myClass() or D.order[1]
end

-- Show one class; nil goes back to the class being played.
function B.ShowClass(token) shownClass = D.classes[token] and token or nil end

function B.NextClass()
    local now = B.ShownClass()
    for i, token in ipairs(D.order) do
        if token == now then shownClass = D.order[i % #D.order + 1]; return shownClass end
    end
    shownClass = D.order[1]
    return shownClass
end

function B.ShownBuild()
    local token = B.ShownClass()
    return B.Build(token, picks()[token])
end

function B.NextBuild()
    local token = B.ShownClass()
    local c = D.classes[token]
    local _, i = B.Build(token, picks()[token])
    picks()[token] = c.builds[i % #c.builds + 1].key
end

-- The lines above the list for the build on show.
function B.Summary(token, build, sum, known, mine, level)
    local c = D.classes[token]
    local head = ("%s %s  %d/%d/%d  (%s / %s / %s)"):format(build.name, c.name, build.split[1], build.split[2], build.split[3],
        c.trees[1], c.trees[2], c.trees[3])
    if not mine then
        return head, "Showing another class. The marks only work for the class you are playing.", ""
    end
    local line
    local note = ""
    if known then
        local unspent = B.Unspent()
        if not sum.next then
            line = "You have every point of this order."
        elseif unspent and unspent > 0 then
            line = ("You have %d %s to spend. Next: %s."):format(unspent, unspent == 1 and "point" or "points",
                runText(B.Points(build), sum.next.index, unspent))
        else
            line = ("%d of %d taken. Next: %s (rank %d)."):format(sum.done, sum.total, sum.next.talent, sum.next.rank)
        end
        if #sum.missing > 0 then
            note = ("Not in your game's talent list: %s. The game may have changed since this order was checked."):format(
                table.concat(sum.missing, ", ", 1, math.min(3, #sum.missing)) .. (#sum.missing > 3 and (" and %d more"):format(#sum.missing - 3) or ""))
        elseif sum.other > 0 then
            note = ("%d of your points are on talents this order doesn't take, so you may not be able to follow it without a talent reset."):format(sum.other)
        end
    else
        if not level or level < 10 then
            line = "Talent points start at level 10."
        elseif sum.next then
            line = ("At level %d this order has reached %s (rank %d) next, at level %d."):format(level, sum.next.talent, sum.next.rank, sum.next.level)
        else
            line = "At level 60 this order is complete."
        end
        note = "This game client doesn't tell addons which talents you have, so nothing is marked off."
    end
    return head, line, note
end

function B.Credit(build)
    return ("Talent order from %s (%s). Checked against game build %s on %s. Blind Tiger only shows the order: you spend the points in the talent window."):format(
        D.source, D.license, build.client, build.checked)
end

---------------------------------------------------------------------------
-- The tab
---------------------------------------------------------------------------
ns.UI.AddTab("builds", "Builds", "view", function(p)
    p.class = W.Button(p, "", 130, 22, function()
        B.NextClass()
        ns.UI.Refresh()
    end)
    p.class:SetPoint("TOPLEFT", 8, -8)
    p.spec = W.Button(p, "", 150, 22, function()
        B.NextBuild()
        ns.UI.Refresh()
    end)
    p.spec:SetPoint("TOPLEFT", 144, -8)
    p.head = W.Text(p, "", "GameFontHighlightSmall")
    p.head:SetPoint("TOPLEFT", 304, -13)
    p.head:SetPoint("RIGHT", -8, 0)
    p.line = W.Text(p, "", "GameFontNormalSmall")
    p.line:SetPoint("TOPLEFT", 8, -38)
    p.line:SetPoint("RIGHT", -8, 0)
    p.note = W.Text(p, "", "GameFontDisableSmall")
    p.note:SetPoint("TOPLEFT", 8, -54)
    p.note:SetPoint("RIGHT", -8, 0)

    local heads = { { "Levels", 16, 60 }, { "Talent", 84, 240 }, { "Rank", 332, 50 }, { "Tree", 394, 150 }, { "You", 552, 110 } }
    for _, h in ipairs(heads) do
        local fs = W.Text(p, h[1], "GameFontNormalSmall")
        fs:SetPoint("TOPLEFT", h[2], -76)
        fs:SetWidth(h[3])
    end
    p.rows = W.List(p, 700, 240, 18, function(row, r)
        local muted = W.C.muted
        local lv = p.rows.Col(row, 1, 8, 60)
        lv:SetText(r.a == r.z and tostring(r.a) or (r.a .. "-" .. r.z))
        lv:SetTextColor(muted[1], muted[2], muted[3])
        local name = p.rows.Col(row, 2, 76, 240)
        name:SetText(U.Safe(r.talent, 48))
        if r.state == "done" then name:SetTextColor(muted[1], muted[2], muted[3])
        else name:SetTextColor(W.C.text[1], W.C.text[2], W.C.text[3]) end
        p.rows.Col(row, 3, 324, 50):SetText(r.rank .. "/" .. r.max)
        local tree = p.rows.Col(row, 4, 386, 150)
        tree:SetText(r.tree)
        tree:SetTextColor(muted[1], muted[2], muted[3])
        local you = p.rows.Col(row, 5, 544, 110)
        if r.state == "done" then you:SetText("|cff40ff40taken|r")
        elseif r.state == "part" then you:SetText(("|cffffd060%d of %d|r"):format(r.have, r.rank))
        elseif r.state == "next" then you:SetText("|cffffd060next|r")
        else you:SetText("") end
    end)
    p.rows:Stretch(8, -94, 8, 34)
    p.credit = W.Text(p, "", "GameFontDisableSmall")
    p.credit:SetPoint("BOTTOMLEFT", 8, 4)
    p.credit:SetPoint("RIGHT", -8, 0)
    p.credit:SetWordWrap(true)
end, function(p)
    local token = B.ShownClass()
    local cls = D.classes[token]
    local build = B.ShownBuild()
    local mine = token == myClass()
    local level = type(UnitLevel) == "function" and tonumber(UnitLevel("player")) or nil
    local known = mine and B.Known() or nil
    local rows, sum = B.Progress(cls, build, known, mine and level or nil)
    p.class:SetText("Class: " .. cls.name)
    p.spec:SetText("Spec: " .. build.name)
    local head, line, note = B.Summary(token, build, sum, known, mine, level)
    p.head:SetText(head)
    p.line:SetText(line)
    p.note:SetText(note)
    p.rows:SetItems(rows)
    p.credit:SetText(B.Credit(build))
end)
