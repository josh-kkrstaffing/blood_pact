-- Blind Tiger: the games floor. Guildmates play their chips against the house,
-- and the house is the guild. Every game is tilted a little toward the house,
-- by rules written down here and checked by the tests, never by a rigged deal.
--
-- Chips are play chips (see Chips.lua): they come from donations to the guild
-- bank and never turn back into gold. A game's result is worked out on the
-- player's own computer, the same trust the addon gives to readiness scores.
-- Plays are added up and written to the guild's log a session at a time, not
-- one entry per spin, so the log stays small.
local _, ns = ...
local G = {}
ns.Casino = G

local U, Red, Chips, K, V, F = ns.U, ns.Reducer, ns.Chips, ns.Cards, ns.Sevens, ns.GoFish

G.MAX_MULT = 100          -- the most any game returns on one stake (the slots jackpot)
G.COMMIT_EVERY = 25       -- plays before a session is written to the log
G.BIG_WIN = 10            -- a win of this many times the stake is called out on the floor
G.rng = math.random       -- the tests swap this for a scripted one

---------------------------------------------------------------------------
-- Stakes
---------------------------------------------------------------------------
-- "1g 50s", "20s", "75c" -> copper. A unit is required, so 5 can't be read wrong.
function G.Stake(text)
    text = tostring(text or ""):lower():gsub("%s", "")
    if text == "" then return nil, "Type a stake, like 5s or 1g." end
    local total, rest = 0, text
    for n, unit in text:gmatch("(%d+)([gsc])") do
        total = total + tonumber(n) * (unit == "g" and 10000 or unit == "s" and 100 or 1)
        rest = rest:gsub("^" .. n .. unit, "", 1)
    end
    if rest ~= "" or total < 1 then return nil, "Type a stake with a unit, like 5s or 1g." end
    if total > 1e9 then return nil, "That stake is too big." end
    return total
end

---------------------------------------------------------------------------
-- Roulette: the American wheel, 38 pockets with 0 and 00. Standard payouts.
-- Every bet below gives the house 2 pockets in 38: a 5.26% edge.
---------------------------------------------------------------------------
G.RED = {}
for _, n in ipairs({ 1, 3, 5, 7, 9, 12, 14, 16, 18, 19, 21, 23, 25, 27, 30, 32, 34, 36 }) do G.RED[n] = true end
G.POCKETS = { "0", "00" }
for n = 1, 36 do G.POCKETS[#G.POCKETS + 1] = tostring(n) end

-- kind -> { label(pick), pays (winnings per 1 staked), wins(number, pick) }; number is nil for 0 and 00.
G.BETS = {
    num = { pays = 35 },
    red = { pays = 1, label = "Red", wins = function(n) return G.RED[n] == true end },
    black = { pays = 1, label = "Black", wins = function(n) return not G.RED[n] end },
    odd = { pays = 1, label = "Odd", wins = function(n) return n % 2 == 1 end },
    even = { pays = 1, label = "Even", wins = function(n) return n % 2 == 0 end },
    low = { pays = 1, label = "1-18", wins = function(n) return n <= 18 end },
    high = { pays = 1, label = "19-36", wins = function(n) return n >= 19 end },
    dozen = { pays = 2, wins = function(n, pick) return math.ceil(n / 12) == pick end },
    column = { pays = 2, wins = function(n, pick) return (n - 1) % 3 + 1 == pick end },
}

function G.BetLabel(bet)
    if bet.kind == "num" then return "Number " .. bet.pick end
    if bet.kind == "dozen" then return ({ "1st 12", "2nd 12", "3rd 12" })[bet.pick] end
    if bet.kind == "column" then return "Column " .. bet.pick end
    return G.BETS[bet.kind].label
end

-- A number bet's pick, checked: "0", "00", "1".."36".
function G.Pocket(text)
    text = tostring(text or ""):gsub("%s", "")
    for _, p in ipairs(G.POCKETS) do if p == text then return p end end
    return nil
end

function G.BetWins(bet, pocket)
    if bet.kind == "num" then return bet.pick == pocket end
    local n = pocket ~= "0" and pocket ~= "00" and tonumber(pocket) or nil
    if not n then return false end                 -- 0 and 00 beat every outside bet
    return G.BETS[bet.kind].wins(n, bet.pick)
end

-- -> chips staked, chips returned (stakes of winning bets plus their winnings)
function G.RouletteResult(bets, pocket)
    local staked, back = 0, 0
    for _, b in ipairs(bets) do
        staked = staked + b.stake
        if G.BetWins(b, pocket) then back = back + b.stake * (G.BETS[b.kind].pays + 1) end
    end
    return staked, back
end

function G.PocketColor(pocket)
    if pocket == "0" or pocket == "00" then return "green" end
    return G.RED[tonumber(pocket)] and "red" or "black"
end

---------------------------------------------------------------------------
-- Slots: three reels, each stopping on one of 20 places. Returns are in
-- stakes: 9 means a 1s stake comes back as 9s. The table below returns
-- 7413/8000 of what goes in, a 7.34% edge for the house.
---------------------------------------------------------------------------
G.REEL = { { "Tiger", 1 }, { "Seven", 2 }, { "Bar", 3 }, { "Bell", 4 }, { "Cherry", 4 }, { "Lemon", 6 } }
G.SLOT_PAYS = { Tiger = 100, Seven = 36, Bar = 27, Bell = 16, Cherry = 16, Lemon = 9 }
G.TWO_CHERRIES = 3
G.REEL_SIZE = 0
for _, s in ipairs(G.REEL) do G.REEL_SIZE = G.REEL_SIZE + s[2] end

-- Where a reel stops: n = 1..20 -> the symbol there.
function G.ReelStop(n)
    for _, s in ipairs(G.REEL) do
        if n <= s[2] then return s[1] end
        n = n - s[2]
    end
    return G.REEL[#G.REEL][1]
end

function G.SlotPay(a, b, c)
    if a == b and b == c then return G.SLOT_PAYS[a] end
    local cherries = (a == "Cherry" and 1 or 0) + (b == "Cherry" and 1 or 0) + (c == "Cherry" and 1 or 0)
    return cherries == 2 and G.TWO_CHERRIES or 0
end

-- What the machine gives back per chip, worked out over every stop: -> returned, out of
function G.SlotReturn()
    local back = 0
    for a = 1, G.REEL_SIZE do
        for b = 1, G.REEL_SIZE do
            for c = 1, G.REEL_SIZE do back = back + G.SlotPay(G.ReelStop(a), G.ReelStop(b), G.ReelStop(c)) end
        end
    end
    return back, G.REEL_SIZE ^ 3
end

---------------------------------------------------------------------------
-- The ledger
---------------------------------------------------------------------------
-- Net from game sessions written to the log. -> [guid] = net, and the house's take.
function G.Nets(st)
    local out, house = {}, 0
    for guid, n in pairs(st and st.chipNets or {}) do
        out[guid] = n
        house = house - n
    end
    return out, house
end

local function tally() local c = ns.Char(); c.casino = c.casino or {}; return c.casino end

-- Plays since the last write to the log: -> net, staked, plays
function G.Unwritten()
    local net, bet, n = 0, 0, 0
    for _, s in pairs(tally()) do net, bet, n = net + s.net, bet + s.bet, n + s.n end
    return net, bet, n
end

-- Chips I can stake right now: confirmed chips, plus or minus what I've played,
-- less what is sitting on a table in a hand that isn't over.
local inPlay, heldAtSevens, heldAtFish = 0, 0, 0
function G.Available()
    local mine = Chips.Balances(Red.State())[ns.MyGUID()]
    return math.max(0, (mine and mine.ok or 0) + (G.Unwritten()) - inPlay - heldAtSevens - heldAtFish)
end

-- Write my finished plays to the guild's log, one entry per game.
function G.Commit()
    local t = tally()
    for game, s in pairs(t) do
        if s.n > 0 then
            local e = ns.Log.New("CHIP_SESSION", { game = game, n = s.n, bet = s.bet, net = s.net })
            if e then t[game] = nil end
        else
            t[game] = nil
        end
    end
end

local feed = {}           -- recent big wins on the floor, newest first
function G.Feed() return feed end
local function addFeed(line)
    table.insert(feed, 1, line)
    while #feed > 6 do feed[#feed] = nil end
end

-- One play is over: staked chips went in, back came out.
local function settle(game, staked, back)
    local t = tally()
    local s = t[game] or { n = 0, bet = 0, net = 0 }
    t[game] = s
    s.n, s.bet, s.net = s.n + 1, s.bet + staked, s.net + back - staked
    if back >= staked * G.BIG_WIN then
        addFeed(("You won %s on %s."):format(Chips.Text(back - staked), game))
        if not ns.mock then ns.Sync.SendLive({ t = "CW", g = game, w = back - staked }) end
    end
    local _, _, n = G.Unwritten()
    if n >= G.COMMIT_EVERY then G.Commit() end
end

local function canStake(amount)
    if amount < 1 then return nil, "Place a bet first." end
    local have = G.Available()
    if have < 1 then return nil, "You have no chips. Donate at the guild bank to get some." end
    if amount > have then return nil, "You only have " .. Chips.Text(have) .. " in chips." end
    return true
end

-- Spin the wheel on a set of bets. -> { pocket, staked, back }, or nil and why.
function G.Spin(bets)
    local staked = 0
    for _, b in ipairs(bets or {}) do staked = staked + b.stake end
    local ok, why = canStake(staked)
    if not ok then return nil, why end
    local pocket = G.POCKETS[G.rng(#G.POCKETS)]
    local _, back = G.RouletteResult(bets, pocket)
    settle("Roulette", staked, back)
    return { pocket = pocket, staked = staked, back = back }
end

-- Pull the slot machine. -> { reels = { a, b, c }, staked, back }, or nil and why.
function G.Pull(stake)
    local ok, why = canStake(stake or 0)
    if not ok then return nil, why end
    local a, b, c = G.ReelStop(G.rng(G.REEL_SIZE)), G.ReelStop(G.rng(G.REEL_SIZE)), G.ReelStop(G.rng(G.REEL_SIZE))
    local back = stake * G.SlotPay(a, b, c)
    settle("Slots", stake, back)
    return { reels = { a, b, c }, staked = stake, back = back }
end

---------------------------------------------------------------------------
-- Blackjack against the house
---------------------------------------------------------------------------
local function draw() return { r = G.rng(13) + 1, s = G.rng(4) } end      -- each card dealt fresh
local bj                  -- the hand in progress, or the last one finished
local tableMineDone, tableSettled, tableShow          -- set by the shared table, further down

function G.Blackjack() return bj end

local function bjFinish()
    if bj.table and not bj.revealed then
        bj.phase = "wait"             -- at a shared table the dealer's cards come from the host
        tableMineDone()
        return
    end
    while not bj.table and K.DealerHits(bj.dealer) and bj.live do bj.dealer[#bj.dealer + 1] = draw() end
    local staked, back = 0, 0
    for _, h in ipairs(bj.hands) do
        staked = staked + h.bet
        h.back = K.BJBack(h, bj.dealer)
        back = back + h.back
    end
    bj.phase, bj.staked, bj.back = "done", staked, back
    inPlay = 0
    settle("Blackjack", staked, back)
    if bj.table then tableSettled(back - staked) end
end

-- Move to the next hand that still needs playing, or finish.
local function bjNext()
    while bj.at <= #bj.hands and bj.hands[bj.at].done do bj.at = bj.at + 1 end
    if bj.at > #bj.hands then
        -- The dealer only draws if some hand is still standing.
        bj.live = false
        for _, h in ipairs(bj.hands) do if (K.Total(h.cards)) <= 21 then bj.live = true end end
        bjFinish()
    end
end

function G.BJDeal(stake)
    if bj and (bj.phase == "play" or bj.phase == "wait") then return nil, "Finish this hand first." end
    local ok, why = canStake(stake or 0)
    if not ok then return nil, why end
    bj = { stake = stake, at = 1, phase = "play", hands = { { cards = { draw() }, bet = stake } }, dealer = { draw() } }
    bj.hands[1].cards[2] = draw()
    bj.dealer[2] = draw()
    inPlay = stake
    -- A blackjack on either side ends the hand at once.
    if K.IsNatural(bj.dealer) or K.IsNatural(bj.hands[1].cards) then
        bj.hands[1].done, bj.live = true, false
        bjFinish()
    end
    return bj
end

local function bjHand()
    if not (bj and bj.phase == "play") then return nil, "Deal a hand first." end
    return bj.hands[bj.at]
end

function G.BJHit()
    local h, why = bjHand()
    if not h then return nil, why end
    h.cards[#h.cards + 1] = draw()
    if (K.Total(h.cards)) >= 21 then h.done = true; bjNext() end
    if bj.table and bj.phase == "play" then tableShow() end       -- the table sees every card as it lands
    return bj
end

function G.BJStand()
    local h, why = bjHand()
    if not h then return nil, why end
    h.done = true
    bjNext()
    return bj
end

function G.BJCanDouble()
    local h = bjHand()
    return h ~= nil and #h.cards == 2 and not h.aces and G.Available() >= h.bet
end

function G.BJDouble()
    local h, why = bjHand()
    if not h then return nil, why end
    if #h.cards ~= 2 or h.aces then return nil, "You can only double on your first two cards." end
    if G.Available() < h.bet then return nil, "You don't have the chips to double." end
    inPlay = inPlay + h.bet
    h.bet, h.doubled = h.bet * 2, true
    h.cards[#h.cards + 1] = draw()
    h.done = true
    bjNext()
    return bj
end

function G.BJCanSplit()
    local h = bjHand()
    return h ~= nil and #bj.hands == 1 and K.CanSplit(h.cards) and G.Available() >= h.bet
end

function G.BJSplit()
    local h, why = bjHand()
    if not h then return nil, why end
    if #bj.hands ~= 1 or not K.CanSplit(h.cards) then return nil, "You can split a pair once." end
    if G.Available() < h.bet then return nil, "You don't have the chips to split." end
    inPlay = inPlay + h.bet
    local aces = h.cards[1].r == 14
    local second = { cards = { h.cards[2], draw() }, bet = h.bet, split = true, aces = aces, done = aces }
    h.cards[2] = draw()
    h.split, h.aces, h.done = true, aces, aces         -- split aces get one card each
    bj.hands[2] = second
    for _, x in ipairs(bj.hands) do if (K.Total(x.cards)) == 21 then x.done = true end end
    bjNext()
    if bj.table and bj.phase == "play" then tableShow() end
    return bj
end

---------------------------------------------------------------------------
-- Baccarat: bet on the Player hand, the Banker hand or a tie, and the cards
-- are dealt out by the game's fixed rules. The rules and the odds are in Cards.lua.
---------------------------------------------------------------------------
local bac
function G.Baccarat() return bac end

function G.BacDeal(bet, stake)
    if bet ~= "Player" and bet ~= "Banker" and bet ~= "Tie" then return nil, "Bet on Player, Banker or Tie." end
    local ok, why = canStake(stake or 0)
    if not ok then return nil, why end
    local p, b = K.BacDeal(draw)
    local winner = K.BacWinner(p, b)
    bac = { bet = bet, stake = stake, player = p, banker = b, winner = winner, staked = stake, back = K.BacBack(bet, stake, winner) }
    settle("Baccarat", stake, bac.back)
    return bac
end

---------------------------------------------------------------------------
-- Shared tables. One guildmate hosts; up to five sit at it. The host's addon
-- deals for the round and everybody plays their own cards against the same
-- dealer, each on their own addon with their own stake, as at a real table.
-- The dealer's hidden cards are sent only once every seat has finished.
-- Everything travels on the guild's addon channel, which is why a table can't
-- run inside an instance.
-- Messages are { t = "TB" (blackjack) or "TH" (Hold'em), k = kind, h = host's id, ... }:
--   o  the host's seat list, sent on every change and every few seconds
--   x  the host closed the table        j / l  a guildmate asks to sit / leaves
--   d  a round is dealt (n = round, and that game's cards)
--   c  the cards a seat was dealt       f  a seat has finished (s = a few words, c = its cards)
--   w  what a seat won or lost (v)      r  the dealer's hidden cards
---------------------------------------------------------------------------
G.TABLE_SEATS, G.TABLE_WAIT, G.TABLE_VOID, G.TABLE_BEACON, G.TABLE_STALE = 5, 60, 150, 15, 45
local seat                -- the table I sit at: { game, host, mine, round, phase, players = { [guid] = { text, done, cards } }, order = { guid... } }
local openTables = {}     -- tables I have heard of: [host guid] = { seen, n, game }
local askedToJoin
local TABLE_TYPE = { Blackjack = "TB", ["Hold'em"] = "TH" }
local TABLE_GAME = { TB = "Blackjack", TH = "Hold'em" }
local tables = {}         -- what differs by game: [game] = { deal(), reveal(), onDeal(msg), onReveal(msg), void(round) }

function G.Table() return seat end

local function code(cards)
    local out = {}
    for i, c in ipairs(cards) do out[i] = tostring(c.r * 10 + c.s) end
    return table.concat(out, ".")
end
local function decode(text)
    local out = {}
    for part in tostring(text or ""):gmatch("[^.]+") do
        local n = tonumber(part)
        local r, s = n and math.floor(n / 10), n and n % 10
        if not (r and r >= 2 and r <= 14 and s >= 1 and s <= 4) or #out >= 22 then return nil end
        out[#out + 1] = { r = r, s = s }
    end
    return out
end

-- Did a dealer hand follow the house's rule: it drew while it had to, and stopped when it had to.
function G.DealerHandOK(cards)
    if type(cards) ~= "table" or #cards < 2 then return false end
    local part = { cards[1] }
    for i = 2, #cards do
        part[i] = cards[i]
        local more = K.DealerHits(part)
        if (i < #cards) ~= more then return false end
    end
    return true
end

-- Are these cards all different, as cards from one deck have to be.
function G.OneDeck(...)
    local seen = {}
    for _, list in ipairs({ ... }) do
        for _, c in ipairs(list) do
            local key = c.r * 10 + c.s
            if seen[key] then return false end
            seen[key] = true
        end
    end
    return true
end

local function say(msg, game)
    msg.t = TABLE_TYPE[game or seat.game]
    return ns.mock or ns.Sync.SendLive(msg)
end
local function me() return ns.MyGUID() end
local function nameOf(guid) return U.Safe(U.ShortName(ns.NameForGUID(guid) or "?"), 20) end
local function setSeats(list)
    local old = seat.players
    seat.players, seat.order = {}, {}
    for _, guid in ipairs(list) do
        seat.order[#seat.order + 1] = guid
        seat.players[guid] = old[guid] or { text = "sitting" }
    end
end
local function sendSeats() say({ k = "o", h = seat.host, p = table.concat(seat.order, ",") }) end
local function refresh() if G.Refresh then G.Refresh() end end
local function withResult(text, net)
    return ((text or ""):gsub(": .*$", "")) .. (net > 0 and (": won " .. Chips.Text(net)) or net == 0 and ": push" or (": lost " .. Chips.Text(-net)))
end

-- The open tables of a game I could join, newest first. -> { { host = guid, name, n } }
function G.TablesOpen(game)
    local out, now = {}, ns.Now()
    for host, t in pairs(openTables) do
        if now - t.seen <= G.TABLE_STALE and (not game or t.game == game) then
            out[#out + 1] = { host = host, name = nameOf(host), n = t.n, seen = t.seen, game = t.game }
        end
    end
    table.sort(out, function(a, b) if a.seen ~= b.seen then return a.seen > b.seen end return a.host < b.host end)
    return out
end

local NO_CHANNEL = "A table needs the guild's addon channel, which isn't reachable from here."

function G.TableOpen(game)
    game = game or "Blackjack"
    if seat then return nil, "You are already at a table." end
    if inPlay > 0 then return nil, "Finish this hand first." end
    seat = { game = game, host = me(), mine = true, round = 0, phase = "idle", players = {}, order = {} }
    setSeats({ me() })
    if not say({ k = "o", h = seat.host, p = seat.host }) then
        seat = nil
        return nil, NO_CHANNEL
    end
    local mine = seat
    local function beacon()                   -- keep telling the guild the table is open, so latecomers can join
        if seat ~= mine then return end
        sendSeats()
        C_Timer.After(G.TABLE_BEACON, beacon)
    end
    C_Timer.After(G.TABLE_BEACON, beacon)
    return seat
end

function G.TableJoin(host)
    if seat then return nil, "You are already at a table." end
    if inPlay > 0 then return nil, "Finish this hand first." end
    local open = openTables[host]
    if not open then return nil, "That table has closed." end
    askedToJoin = host
    if not say({ k = "j", h = host }, open.game) then return nil, NO_CHANNEL end
    return true
end

-- Leave the table, or close it if it is mine. Only between rounds.
function G.TableLeave()
    if not seat then return nil, "You aren't at a table." end
    if seat.phase ~= "idle" then return nil, "Wait for this round to finish." end
    say({ k = seat.mine and "x" or "l", h = seat.host })
    seat = nil
    return true
end

local function allDone()
    for _, guid in ipairs(seat.order) do
        local p = seat.players[guid]
        if p.inRound and not p.done then return false end
    end
    return true
end
local function hostReveal()
    if not (seat and seat.mine and seat.phase == "play") then return end
    tables[seat.game].reveal()
    refresh()
end

-- A round begins at my table.
local function roundStarts(round)
    seat.round, seat.phase, seat.dealer = round, "play", nil
    for _, guid in ipairs(seat.order) do
        local p = seat.players[guid]
        p.inRound, p.done, p.text, p.cards = true, false, "playing", nil
    end
    if seat.mine then
        C_Timer.After(G.TABLE_WAIT, function()        -- nobody holds the table up for long
            if seat and seat.mine and seat.round == round then hostReveal() end
        end)
    else
        local at = seat
        C_Timer.After(G.TABLE_VOID, function()        -- the host went quiet: nobody loses a stake to that
            if seat == at and seat.round == round and seat.phase == "play" then
                tables[seat.game].void(round)
                seat = nil
                refresh()
            end
        end)
    end
end

-- The cards I was dealt, for the rest of the table to see.
local function showMine(cards)
    seat.players[me()].cards = cards
    say({ k = "c", h = seat.host, n = seat.round, c = code(cards) })
end

-- My own hand at the table is played out: tell the table, and wait for the dealer.
local function mineDone(text, cards)
    if not seat then return end
    local p = seat.players[me()]
    p.done, p.text, p.cards = true, text, cards or p.cards
    say({ k = "f", h = seat.host, n = seat.round, s = text, c = cards and code(cards) or nil })
    if seat.mine and seat.phase == "play" and allDone() then hostReveal() end
end

-- My hand is settled: tell the table what it won or lost.
local function mineSettled(net, text, cards)
    if not seat then return end
    local p = seat.players[me()]
    p.done, p.cards = true, cards or p.cards
    p.text = withResult(text or p.text, net)
    say({ k = "w", h = seat.host, n = seat.round, v = net, s = text, c = cards and code(cards) or nil })
    if seat.mine and seat.phase == "play" and allDone() then hostReveal() end
end

-- The stake I would play this round, if the Casino is open and I have the chips (times is 3 at Hold'em: ante and call).
local function tableStake(times)
    local f = G.frame
    local stake = f and f:IsShown() and G.Stake(f.stake:GetText())
    if not stake then return nil, "sits out" end
    if inPlay > 0 then return nil, "sits out: busy at another game" end
    if not canStake(stake * times) then return nil, "sits out: not enough chips" end
    return stake
end

-- The host deals a round to the whole table.
function G.TableDeal()
    if not (seat and seat.mine) then return nil, "Only the table's host deals." end
    if seat.phase ~= "idle" then return nil, "This round isn't finished." end
    tables[seat.game].deal()
    return seat
end

local function tableMessage(msg, _, sguid)
    local k, host, game = msg.k, msg.h, TABLE_GAME[msg.t]
    if sguid == me() or type(host) ~= "string" then return end
    if k == "o" and sguid == host then
        local list, listed = {}, false
        for guid in tostring(msg.p or ""):gmatch("[^,]+") do
            if #list < G.TABLE_SEATS then list[#list + 1] = guid end
            listed = listed or guid == me()
        end
        openTables[host] = { seen = ns.Now(), n = #list, game = game }
        if seat and seat.host == host then
            if listed then setSeats(list) elseif seat.phase == "idle" then seat = nil end
        elseif not seat and askedToJoin == host and listed then
            askedToJoin = nil
            seat = { game = game, host = host, mine = false, round = 0, phase = "idle", players = {}, order = {} }
            setSeats(list)
        end
    elseif k == "x" and sguid == host then
        openTables[host] = nil
        if seat and seat.host == host and seat.phase == "idle" then seat = nil end
    elseif not (seat and seat.host == host and seat.game == game) then
        return
    elseif k == "j" and seat.mine then
        if not seat.players[sguid] and #seat.order < G.TABLE_SEATS then
            seat.order[#seat.order + 1] = sguid
            seat.players[sguid] = { text = "sitting" }
        end
        sendSeats()
    elseif k == "l" and seat.mine and seat.players[sguid] then
        local list = {}
        for _, guid in ipairs(seat.order) do if guid ~= sguid then list[#list + 1] = guid end end
        setSeats(list)
        sendSeats()
        if seat.phase == "play" and allDone() then hostReveal() end
    elseif k == "d" and sguid == host and not seat.mine and type(msg.n) == "number" and msg.n > seat.round and seat.phase == "idle" then
        tables[game].onDeal(msg)
    elseif k == "r" and sguid == host and not seat.mine and msg.n == seat.round and seat.phase == "play" then
        tables[game].onReveal(msg)
    elseif (k == "c" or k == "f" or k == "w") and msg.n == seat.round and seat.players[sguid] then
        local p = seat.players[sguid]
        local cards = msg.c and decode(msg.c)
        if cards and game == "Blackjack" then p.cards = cards end       -- Hold'em hands came with the deal
        if k == "f" and tostring(msg.s or ""):sub(1, 8) == "sits out" then p.cards = nil end
        if k ~= "c" then
            p.done = true
            if msg.s then p.text = U.Safe(tostring(msg.s), 30) end
            if k == "w" and type(msg.v) == "number" then p.text = withResult(p.text, math.floor(msg.v)) end
            if seat.mine and seat.phase == "play" and allDone() then hostReveal() end
        end
    end
    refresh()
end
ns.Sync.Handle("TB", tableMessage)
ns.Sync.Handle("TH", tableMessage)

---------------------------------------------------------------------------
-- Blackjack at a shared table: the host deals one dealer hand for everyone.
--   d carries u = the dealer's first card (f = the whole hand, only when the
--   dealer has blackjack and the round ends at once); r carries c = the hand.
---------------------------------------------------------------------------
local function bjCards()
    local all = {}
    for _, h in ipairs(bj.hands) do for _, c in ipairs(h.cards) do all[#all + 1] = c end end
    return all
end
local function bjSummary()
    local parts = {}
    for i, h in ipairs(bj.hands) do
        local total = (K.Total(h.cards))
        parts[i] = total > 21 and "bust" or (K.IsNatural(h.cards) and not h.split) and "blackjack" or tostring(total)
    end
    return table.concat(parts, " and ")
end
tableMineDone = function() mineDone(bjSummary(), bjCards()) end
tableSettled = function(net) mineSettled(net, bjSummary(), bjCards()) end
tableShow = function() if seat then showMine(bjCards()) end end

-- The dealer's whole hand is on the table: every seat settles against it.
local function bjReveal(cards)
    seat.phase, seat.dealer = "idle", cards
    if bj and bj.table and bj.round == seat.round and bj.phase ~= "done" then
        for _, h in ipairs(bj.hands) do h.done = true end       -- a seat still deciding stands where it is
        bj.at, bj.dealer, bj.revealed = #bj.hands + 1, cards, true
        bjFinish()
    end
end

-- A round begins: deal my own two cards against the dealer's first card.
local function bjDealt(round, up, full)
    roundStarts(round)
    if full then seat.phase, seat.dealer = "idle", full end
    local stake, why = tableStake(1)
    if not stake then return mineDone(why) end
    bj = { stake = stake, at = 1, phase = "play", table = true, round = round, revealed = full ~= nil,
        hands = { { cards = { draw(), draw() }, bet = stake } }, dealer = full or { up } }
    inPlay = stake
    if full or K.IsNatural(bj.hands[1].cards) then
        bj.hands[1].done, bj.live, bj.at = true, false, 2
        bjFinish()
    else
        showMine(bjCards())
    end
end

tables.Blackjack = {
    deal = function()
        local dealer = { draw(), draw() }
        while K.DealerHits(dealer) do dealer[#dealer + 1] = draw() end
        local round, natural = seat.round + 1, K.IsNatural(dealer)
        seat.full = dealer
        say({ k = "d", h = seat.host, n = round, u = code({ dealer[1] }), f = natural and code(dealer) or nil })
        bjDealt(round, dealer[1], natural and dealer or nil)
        if seat.phase == "play" and allDone() then hostReveal() end
    end,
    reveal = function()
        say({ k = "r", h = seat.host, n = seat.round, c = code(seat.full) })
        bjReveal(seat.full)
    end,
    onDeal = function(msg)
        local up, full = decode(msg.u), msg.f and decode(msg.f)
        if up and #up == 1 and (not msg.f or (full and K.IsNatural(full) and #full == 2)) then bjDealt(msg.n, up[1], full) end
    end,
    onReveal = function(msg)
        local cards = decode(msg.c)
        if cards and G.DealerHandOK(cards) then bjReveal(cards) end
    end,
    void = function(round)
        if bj and bj.table and bj.round == round and bj.phase ~= "done" then
            local staked = 0
            for _, h in ipairs(bj.hands) do staked = staked + h.bet end
            bj.phase, bj.staked, bj.back, bj.void = "done", staked, staked, true
            inPlay = 0
        end
    end,
}

---------------------------------------------------------------------------
-- Hold'em against the house
---------------------------------------------------------------------------
local he
local heTable = {}        -- how a hand at a shared table reports to it: set further down

function G.Holdem() return he end

local function shuffled()
    local deck = {}
    for s = 1, 4 do for r = 2, 14 do deck[#deck + 1] = { r = r, s = s } end end
    for i = #deck, 2, -1 do
        local j = G.rng(i)
        deck[i], deck[j] = deck[j], deck[i]
    end
    return deck
end

-- Ante up: two cards each and the flop. You need the chips to call as well.
function G.HEDeal(ante)
    if he and (he.phase == "flop" or he.phase == "wait") then return nil, "Call or fold this hand first." end
    local ok, why = canStake((ante or 0) * 3)
    if not ok then return nil, (ante or 0) >= 1 and "You need three times the ante: the ante, and twice that to call." or why end
    local d = shuffled()
    he = { ante = ante, phase = "flop", player = { d[1], d[2] }, dealer = { d[3], d[4] }, board = { d[5], d[6], d[7] }, rest = { d[8], d[9] } }
    inPlay = ante
    return he
end

function G.HEFold()
    if not (he and he.phase == "flop") then return nil, "Deal a hand first." end
    he.phase, he.how, he.staked, he.back = "done", "fold", he.ante, 0
    inPlay = 0
    settle("Hold'em", he.ante, 0)
    if he.table then heTable.settled(-he.ante, "folded") end
    return he
end

-- The hand goes to the showdown: the whole board is out and the dealer's cards are known.
local function heShowdown()
    local back, how, pc, ph, dc, dh = K.HoldemBack(he.player, he.dealer, he.board, he.ante)
    he.phase, he.how, he.staked, he.back = "done", how, he.ante * 3, back
    he.mine, he.theirs = K.HandName(pc, ph), K.HandName(dc, dh)
    inPlay = 0
    settle("Hold'em", he.staked, back)
    if he.table then heTable.settled(back - he.staked, he.mine) end
    return he
end

function G.HECall()
    if not (he and he.phase == "flop") then return nil, "Deal a hand first." end
    if he.table then                  -- at a shared table the last two cards and the dealer's hand come from the host
        he.phase, he.called = "wait", true
        inPlay = he.ante * 3
        heTable.done("called")
        return he
    end
    he.board[4], he.board[5] = he.rest[1], he.rest[2]
    return heShowdown()
end

---------------------------------------------------------------------------
-- Hold'em at a shared table: the host shuffles one deck for everyone.
--   d carries b = the flop and p = two cards for each seat, in seat order;
--   r carries c = the dealer's two cards, then the turn and the river.
-- Every seat's two cards are shown to the rest of the table from the deal.
---------------------------------------------------------------------------
local function heReveal(cards)
    seat.phase, seat.dealer = "idle", cards
    for guid, hole in pairs(seat.holes or {}) do
        if seat.players[guid] then seat.players[guid].cards = hole end
    end
    if not (he and he.table and he.round == seat.round) then return end
    he.dealer = { cards[1], cards[2] }
    he.board[4], he.board[5] = cards[3], cards[4]
    if he.called and he.phase == "wait" then
        heShowdown()
    elseif he.phase == "flop" then    -- a seat still deciding folds
        he.slow = true
        G.HEFold()
    end
end

local function heDealt(round, flop, holes)
    roundStarts(round)
    seat.flop, seat.holes = flop, {}
    for i, guid in ipairs(seat.order) do
        seat.holes[guid] = { holes[2 * i - 1], holes[2 * i] }
        seat.players[guid].cards = seat.holes[guid]          -- every seat's two cards are face up for the table
    end
    local stake, why = tableStake(3)
    if not stake then return mineDone(why) end
    he = { ante = stake, phase = "flop", table = true, round = round, player = seat.holes[me()],
        board = { flop[1], flop[2], flop[3] } }
    inPlay = stake
end

heTable.done = mineDone
heTable.settled = mineSettled
tables["Hold'em"] = {
    deal = function()
        local d = shuffled()
        local round, holes = seat.round + 1, {}
        for i = 1, #seat.order do holes[2 * i - 1], holes[2 * i] = d[6 + 2 * i], d[7 + 2 * i] end
        seat.full = { d[1], d[2], d[6], d[7] }
        local flop = { d[3], d[4], d[5] }
        sendSeats()                   -- so every seat counts its cards against the same list
        say({ k = "d", h = seat.host, n = round, b = code(flop), p = code(holes) })
        heDealt(round, flop, holes)
        if seat.phase == "play" and allDone() then hostReveal() end
    end,
    reveal = function()
        say({ k = "r", h = seat.host, n = seat.round, c = code(seat.full) })
        heReveal(seat.full)
    end,
    onDeal = function(msg)
        local flop, holes = decode(msg.b), decode(msg.p)
        if flop and holes and #flop == 3 and #holes == 2 * #seat.order and G.OneDeck(flop, holes) then heDealt(msg.n, flop, holes) end
    end,
    onReveal = function(msg)
        local cards = decode(msg.c)
        local dealt = {}
        for _, hole in pairs(seat.holes or {}) do dealt[#dealt + 1] = hole[1]; dealt[#dealt + 1] = hole[2] end
        if cards and #cards == 4 and G.OneDeck(cards, seat.flop or {}, dealt) then heReveal(cards) end
    end,
    void = function(round)
        if he and he.table and he.round == round and he.phase ~= "done" then
            local staked = he.called and he.ante * 3 or he.ante
            he.phase, he.staked, he.back, he.void, he.how = "done", staked, staked, true, "void"
            inPlay = 0
        end
    end,
}

---------------------------------------------------------------------------
-- Seven of Clubs against the house: a match of 1, 3 or 5 rounds at one stake.
-- The rules, the money and the house's way of playing are in Sevens.lua.
---------------------------------------------------------------------------
local SEVENS = "Seven of Clubs"
local s7                  -- the match in progress, or the last one finished

function G.SevensMatch() return s7 end

local function think(n) return math.random(n) end       -- the house's thinking never draws on the deal

local function sevensDeal()
    s7.n = s7.n + 1
    s7.round, s7.pts, s7.phase = V.Deal(shuffled(), G.rng(V.SEATS)), nil, "play"
end

-- A round just ended: add up the points, and settle the match after the last one.
local function sevensScore()
    s7.pts = V.Score(s7.round)
    for i = 1, V.SEATS do s7.totals[i] = s7.totals[i] + s7.pts[i] end
    if s7.round.box == 1 then s7.stuck = s7.stuck + 1 end
    if s7.n < s7.rounds then
        s7.phase = "between"
        return
    end
    s7.phase, s7.staked, s7.back = "done", s7.stake, V.Back(s7.totals, s7.stake)
    s7.standing = V.Standing(s7.totals, 1)
    heldAtSevens = 0
    ns.Char().sevens = nil
    settle(SEVENS, s7.stake, s7.back)
    -- The Box makes the floor's feed after a longer match: a clean win, or stuck every round.
    local clean, every = s7.stuck == 0 and s7.standing > 0, s7.stuck == s7.rounds
    if s7.rounds >= 3 and (clean or every) then
        addFeed(clean and "You won at Seven of Clubs without being stuck with the Box."
            or ("You were stuck with the Box in all %d rounds of Seven of Clubs."):format(s7.rounds))
        if not ns.mock then ns.Sync.SendLive({ t = "CB", r = s7.rounds, c = clean and 1 or 0 }) end
    end
end

-- Start a match. -> the match, or nil and why.
function G.SevensStart(stake, rounds)
    if s7 and s7.phase ~= "done" then return nil, "Finish this match first, or give it up." end
    local offered = false
    for _, r in ipairs(V.ROUNDS) do offered = offered or r == rounds end
    if not offered then return nil, "Pick 1, 3 or 5 rounds." end
    local ok, why = canStake(stake or 0)
    if not ok then return nil, why end
    s7 = { stake = stake, rounds = rounds, n = 0, totals = { 0, 0, 0 }, stuck = 0 }
    heldAtSevens = stake
    ns.Char().sevens = { stake = stake }          -- so a match that is walked away from still costs its stake
    sevensDeal()
    return s7
end

local function sevensTurn()
    if not (s7 and s7.phase == "play") then return nil, "Deal a match first." end
    if s7.round.turn ~= 1 then return nil, "Wait for the house to play." end
    return s7.round
end

function G.SevensLay(card)
    local round, why = sevensTurn()
    if not round then return nil, why end
    local ok, err = V.Lay(round, 1, card)
    if not ok then return nil, err end
    if round.over then sevensScore() end
    return s7
end

function G.SevensBox()
    local round, why = sevensTurn()
    if not round then return nil, why end
    local ok, err = V.TakeBox(round, 1)
    if not ok then return nil, err end
    return s7
end

function G.SevensEndTurn()
    local round, why = sevensTurn()
    if not round then return nil, why end
    local ok, err = V.EndBonus(round, 1)
    if not ok then return nil, err end
    return s7
end

-- The house's moves. Its thinking comes in pieces (Sevens.lua) so the window
-- can spread it over a few frames and the game never stutters.
local function houseToMove() return s7 ~= nil and s7.phase == "play" and not s7.round.over and s7.round.turn ~= 1 end

local function housePlan()
    local round = s7.round
    if #V.Plays(round, round.turn) == 0 then return { box = true } end
    return { st = V.ThinkStart(round, round.turn, s7.totals, s7.n == s7.rounds) }
end

local function houseAct(plan)
    local round = s7.round
    local seat = round.turn
    if plan.box then
        V.TakeBox(round, seat)
    else
        local c = V.ThinkBest(plan.st)
        if c then V.Lay(round, seat, c) else V.EndBonus(round, seat) end
    end
    if round.over then sevensScore() end
end

-- One whole move by the house, if it is the house's turn. -> did it move
function G.SevensStep()
    if not houseToMove() then return false end
    local plan = housePlan()
    if plan.st then V.ThinkMore(plan.st, V.THINK, think) end
    houseAct(plan)
    return true
end

function G.SevensNext()
    if not (s7 and s7.phase == "between") then return nil, "There is no round to deal." end
    sevensDeal()
    return s7
end

-- Walk away from a match: the stake is lost.
function G.SevensGiveUp()
    if not (s7 and s7.phase ~= "done") then return nil, "There is no match to give up." end
    s7.phase, s7.staked, s7.back, s7.gaveUp = "done", s7.stake, 0, true
    heldAtSevens = 0
    ns.Char().sevens = nil
    settle(SEVENS, s7.stake, 0)
    return s7
end

-- A match left unfinished by logging out or reloading is lost the same way.
function G.SevensLeftBehind()
    local c = ns.db and ns.Char()
    if not c then return end
    local left = c.sevens
    c.sevens, s7, heldAtSevens = nil, nil, 0
    if type(left) == "table" and type(left.stake) == "number" and left.stake >= 1 and left.stake <= 1e9 then
        local t = tally()
        local s = t[SEVENS] or { n = 0, bet = 0, net = 0 }
        t[SEVENS] = s
        s.n, s.bet, s.net = s.n + 1, s.bet + left.stake, s.net - left.stake
        G.sevensLeft = left.stake
    end
end
ns.On("PLAYER_LOGIN", G.SevensLeftBehind)

-- A guildmate and the Box, for the floor's feed.
ns.Sync.Handle("CB", function(msg, _, sguid)
    if sguid == ns.MyGUID() or (msg.r ~= 3 and msg.r ~= 5) then return end
    local who = U.Safe(ns.NameForGUID(sguid) or "A guildmate", 30)
    addFeed(msg.c == 1 and (who .. " won at Seven of Clubs without being stuck with the Box.")
        or ("%s was stuck with the Box in all %d rounds of Seven of Clubs."):format(who, msg.r))
    if G.Refresh then G.Refresh() end
end)

-- A guildmate's big win, for the floor's feed.
ns.Sync.Handle("CW", function(msg, _, sguid)
    if sguid == ns.MyGUID() or type(msg.g) ~= "string" or type(msg.w) ~= "number" then return end
    addFeed(("%s won %s on %s."):format(U.Safe(ns.NameForGUID(sguid) or "A guildmate", 30), Chips.Text(msg.w), U.Safe(msg.g, 20)))
    if G.Refresh then G.Refresh() end
end)
ns.On("PLAYER_LOGOUT", function()
    if inPlay > 0 then                -- a hand walked away from, by logging out or reloading, is lost
        local hand = G.Blackjack()
        local atBlackjack = hand ~= nil and hand.phase ~= "done"
        settle(atBlackjack and "Blackjack" or "Hold'em", inPlay, 0)
        if atBlackjack then
            hand.phase, hand.staked, hand.back = "done", inPlay, 0
        elseif he and he.phase ~= "done" then
            he.phase, he.how, he.staked, he.back = "done", "fold", inPlay, 0
        end
        inPlay = 0
    end
    G.Commit()
end)

---------------------------------------------------------------------------
-- How to play: a page of plain steps for each game, behind the How to play button.
---------------------------------------------------------------------------
---------------------------------------------------------------------------
-- Go Fish against the Dealer: one game at one stake, most books wins.
-- The rules, the money and the Dealer's way of playing are in GoFish.lua.
---------------------------------------------------------------------------
local GOFISH = "Go Fish"
local gf                  -- the game in progress, or the last one finished

function G.FishMatch() return gf end

local function fishDone()
    gf.phase, gf.staked, gf.back = "done", gf.stake, F.Back(gf.game, gf.stake)
    heldAtFish = 0
    ns.Char().gofish = nil
    settle(GOFISH, gf.stake, gf.back)
end

-- Deal a game. Who asks first is drawn. -> the match, or nil and why.
function G.FishStart(stake)
    if gf and gf.phase ~= "done" then return nil, "Finish this game first, or give it up." end
    local ok, why = canStake(stake or 0)
    if not ok then return nil, why end
    gf = { stake = stake, phase = "play", game = F.Deal(shuffled(), G.rng(F.SEATS)) }
    heldAtFish = stake
    ns.Char().gofish = { stake = stake }          -- so a game that is walked away from still costs its stake
    if gf.game.over then fishDone() end
    return gf
end

-- Ask the Dealer for a rank you hold.
function G.FishAsk(rank)
    if not (gf and gf.phase == "play") then return nil, "Deal a game first." end
    if gf.game.turn ~= 1 then return nil, "Wait for the Dealer to play." end
    local ev, why = F.Ask(gf.game, 1, rank)
    if not ev then return nil, why end
    if gf.game.over then fishDone() end
    return gf
end

local function fishHouseToMove() return gf ~= nil and gf.phase == "play" and not gf.game.over and gf.game.turn == 2 end

-- One ask by the Dealer, if it is the Dealer's turn. -> did it move
function G.FishStep()
    if not fishHouseToMove() then return false end
    F.Ask(gf.game, 2, F.Pick(gf.game, 2, think))
    if gf.game.over then fishDone() end
    return true
end

-- Walk away from a game: the stake is lost.
function G.FishGiveUp()
    if not (gf and gf.phase ~= "done") then return nil, "There is no game to give up." end
    gf.phase, gf.staked, gf.back, gf.gaveUp = "done", gf.stake, 0, true
    heldAtFish = 0
    ns.Char().gofish = nil
    settle(GOFISH, gf.stake, 0)
    return gf
end

-- A game left unfinished by logging out or reloading is lost the same way.
function G.FishLeftBehind()
    local c = ns.db and ns.Char()
    if not c then return end
    local left = c.gofish
    c.gofish, gf, heldAtFish = nil, nil, 0
    if type(left) == "table" and type(left.stake) == "number" and left.stake >= 1 and left.stake <= 1e9 then
        local t = tally()
        local s = t[GOFISH] or { n = 0, bet = 0, net = 0 }
        t[GOFISH] = s
        s.n, s.bet, s.net = s.n + 1, s.bet + left.stake, s.net - left.stake
        G.fishLeft = left.stake
    end
end
ns.On("PLAYER_LOGIN", G.FishLeftBehind)

G.HOWTO = {}
G.HOWTO["Roulette"] = {
    "|cffffd100How to play Roulette|r",
    "1. Type a stake, like 5s or 1g.",
    "2. Click what to bet on. Each click puts one stake there, and you can bet on several things for the same spin. For one number, type it in the box and click Bet the number.",
    "3. Click Spin. The ball lands in one of 38 pockets: 1 to 36, 0 and 00.",
    "|cffffd100What pays|r",
    "Red, Black, Odd, Even, 1-18 and 19-36 pay 1 to 1: a 1s bet wins 1s.",
    "A dozen (1st 12, 2nd 12, 3rd 12) or a column pays 2 to 1.",
    "A single number pays 35 to 1.",
    "0 and 00 are green. When the ball lands on one, every bet loses except a bet on that number. That is where the house's edge of 5.26% comes from.",
}
G.HOWTO["Slots"] = {
    "|cffffd100How to play Slots|r",
    "1. Type a stake, like 5s or 1g.",
    "2. Click Pull. Three reels roll and stop one at a time.",
    "3. Three of the same symbol wins. Nothing else to decide.",
    "|cffffd100What pays|r",
    ("Three Tigers return %d times your stake. Three Sevens %d, three Bars %d, three Bells %d, three Cherries %d, three Lemons %d.")
        :format(G.SLOT_PAYS.Tiger, G.SLOT_PAYS.Seven, G.SLOT_PAYS.Bar, G.SLOT_PAYS.Bell, G.SLOT_PAYS.Cherry, G.SLOT_PAYS.Lemon),
    ("Two Cherries on the first two reels return %d times your stake."):format(G.TWO_CHERRIES),
    "Anything else loses the stake. Over time the machine keeps 7.34% of what is played.",
}
G.HOWTO["Blackjack"] = {
    "|cffffd100How to play Blackjack|r",
    "Get closer to 21 than the dealer without going over. Cards 2 to 10 count their number, a jack, queen or king counts 10, and an ace counts 11 or 1, whichever suits your hand.",
    "1. Type a stake and click Deal. You get two cards and see one of the dealer's.",
    "2. Hit takes another card. Stand keeps what you have. Going over 21 loses at once, and reaching 21 ends your turn at once.",
    "3. Double doubles your stake for exactly one more card. Split turns two cards of the same rank into two hands, each with its own stake, once a deal.",
    "4. Then the dealer draws to 17 or more, and draws again on a 17 that counts an ace as 11.",
    "|cffffd100What pays|r",
    "Beating the dealer pays 1 to 1. An ace with a ten-card on the deal is blackjack and pays 6 to 5. The same total is a push: your stake comes back. If the dealer goes over 21, every hand still in wins.",
    "The house's edge is 2.14% against perfect play, and more against guesswork.",
    "|cffffd100Playing as a table|r",
    "Open a table and up to five guildmates can sit at it. The host clicks Deal, and everyone plays their own cards and their own stake against the same dealer hand, which is shown once every seat has finished. Everyone's cards are face up under the buttons. A seat that takes more than a minute stands where it is. A table can't run inside an instance.",
}
G.HOWTO["Baccarat"] = {
    "|cffffd100How to play Baccarat|r",
    "Two hands are dealt, called Player and Banker. You don't play either one: you bet on which will finish closer to 9, or on a tie. After the bet there is nothing more to decide.",
    "An ace counts 1, cards 2 to 9 count their number, and a ten, jack, queen or king counts 0. Only the last digit of a hand's total matters, so 7 and 8 make 5.",
    "1. Type a stake and click Bet Player, Bet Banker or Bet Tie.",
    "2. Each hand gets two cards. If either has 8 or 9, both stand. Otherwise the Player hand takes a third card on 0 to 5, and the Banker hand draws by a fixed rule that depends on the Player's third card.",
    "|cffffd100What pays|r",
    "A winning Player bet pays 1 to 1, less the house's 5% cut of the win. A winning Banker bet pays 1 to 1, less a 10% cut. A Tie bet pays 8 to 1. If the hands tie, Player and Banker bets come back.",
    "The house's edge is 3.46% on Player, 3.36% on Banker and 14.12% on Tie.",
}
G.HOWTO["Hold'em"] = {
    "|cffffd100How to play Hold'em|r",
    "One poker hand, you against the dealer.",
    "1. Type your ante as the stake and click Deal. You get two cards, and three shared cards (the flop) are dealt face up.",
    "2. Call or Fold. Call costs twice your ante and plays the hand out. Fold gives up the ante. You play against the house, not each other, so there is one bet and it is always that size: nothing to raise.",
    "3. Two more shared cards are dealt. Each side makes its best five-card poker hand from its own two cards and the five shared ones.",
    "|cffffd100\"The dealer doesn't qualify\"|r",
    "The dealer needs a pair of fours or better to play. With less, the dealer's hand doesn't count: your ante is paid and your call simply comes back, whatever you hold.",
    "|cffffd100What pays when the dealer qualifies|r",
    "Better hand than the dealer: the ante pays by the table and the call pays 1 to 1. A tie returns everything. A worse hand loses both.",
    "Ante table: royal flush 100, straight flush 20, four of a kind 10, full house 3, flush 2, anything else 1.",
    "Hands, best first: royal flush, straight flush, four of a kind, full house, flush, straight, three of a kind, two pair, a pair, high card. House edge 2.16%.",
    "|cffffd100Playing as a table|r",
    "Open a table and up to five guildmates can sit at it. The host clicks Deal: everyone gets their own two cards from one deck and shares the same flop and the same dealer. Each seat calls or folds on its own ante, and everyone's two cards are face up under the buttons. Then the last two cards and the dealer's hand are turned over. A seat that takes more than a minute is folded. A table can't run inside an instance.",
}
G.HOWTO["Seven of Clubs"] = {
    "|cffffd100How to play Seven of Clubs|r",
    "1. Type a stake, pick 1, 3 or 5 rounds and click Deal. The whole deck is dealt to you, the Dealer and the Pit Boss.",
    "2. The table has a row for each suit. A suit starts with its 7, then its 6, then its 8, and then grows a card at a time down to the ace and up to the king. Whoever holds the 7 of clubs starts.",
    "3. On your turn, the cards you may lay stand up with a gold edge. Click one. If you can lay a card, you must.",
    "4. No card to lay? Click Take the Box. You are stuck with it until someone else can't play.",
    "5. An ace or a king earns one more card: lay it, or click End turn.",
    "6. A round ends when a hand is empty. Each card left in a hand is 1 point and the Box is 15.",
    ("7. After the last round the most points pays its stake to the fewest, and the middle seat keeps its own. The house keeps %d%% of a win."):format(V.CUT_PCT),
    "Holding back a card the others need can leave one of them with the Box. The house counts cards and plays to win, but it never looks at your hand.",
}

G.HOWTO["Go Fish"] = {
    "|cffffd100How to play Go Fish|r",
    ("1. Type a stake and click Deal. You and the Dealer get %d cards each. The rest go face down in the pond. Who asks first is drawn."):format(F.HAND),
    "2. On your turn, click a card in your hand to ask the Dealer for that rank. You can only ask for a rank you hold.",
    "3. If the Dealer has any, you get all of them and ask again.",
    "4. If not, you go fish: you draw the top card of the pond. If it is the rank you asked for, you show it and ask again. Otherwise it is the Dealer's turn.",
    "5. Four of a rank is a book. It leaves your hand and is laid on the table.",
    "6. Out of cards? You draw one from the pond. The game ends when all 13 books are made.",
    ("7. The most books wins. Thirteen books can't be split evenly, so there is always a winner. A win pays your stake again, less the house's %d%%."):format(F.CUT_PCT),
    "Watch what the Dealer asks for: it holds that rank, so ask for it back when you draw one. The Dealer remembers what you ask for the same way, but it never looks at your hand or the pond.",
}

---------------------------------------------------------------------------
-- The art. Every picture is the addon's own, drawn by tools/art.py: a sheet
-- of cards, the wheel and its ball, the reel symbols, the felt and a chip.
---------------------------------------------------------------------------
G.ART = "Interface\\AddOns\\BlindTiger\\Media\\"
G.ANIMATE = true          -- the tests turn this off to read results at once

-- The card sheet is 1024 x 512: one row per suit, deuce to ace, 72 x 102 each.
-- The card back sits after the ace of spades. -> left, right, top, bottom
function G.CardCoords(card)
    local col, row = 13, 0
    if card then col, row = card.r - 2, card.s - 1 end
    return col * 72 / 1024, (col + 1) * 72 / 1024, row * 102 / 512, (row + 1) * 102 / 512
end

-- The reel sheet is 512 x 256: the symbols in G.REEL order, four to a row, 128 square.
function G.SymbolCoords(name)
    for i, s in ipairs(G.REEL) do
        if s[1] == name then
            local col, row = (i - 1) % 4, math.floor((i - 1) / 4)
            return col / 4, (col + 1) / 4, row / 2, (row + 1) / 2
        end
    end
end

-- The American wheel, clockwise from the single zero, as the picture is drawn.
G.WHEEL = { "0", "28", "9", "26", "30", "11", "7", "20", "32", "17", "5", "22", "34", "15", "3", "24", "36", "13", "1",
    "00", "27", "10", "25", "29", "12", "8", "19", "31", "18", "6", "21", "33", "16", "4", "23", "35", "14", "2" }

-- Where a pocket sits on the wheel: radians clockwise from the top.
function G.WheelAngle(pocket)
    for i, name in ipairs(G.WHEEL) do
        if name == pocket then return (i - 1) * 2 * math.pi / #G.WHEEL end
    end
end

-- Chips with a chip picture for each kind: gold, silver, copper.
local CHIP_TINT = { "255:209:0", "200:200:210", "205:127:60" }
function G.ChipIcons(copper)
    local parts = {}
    local units = { math.floor(copper / 10000), math.floor(copper % 10000 / 100), copper % 100 }
    for i, n in ipairs(units) do
        if n > 0 or (i == 3 and #parts == 0) then
            parts[#parts + 1] = ("%d|T%schip:13:13:0:0:64:64:0:64:0:64:%s|t"):format(n, G.ART, CHIP_TINT[i])
        end
    end
    return table.concat(parts, " ")
end

---------------------------------------------------------------------------
-- The window
---------------------------------------------------------------------------
local W = ns.W
local game = "Roulette"
-- Two rooms and the cashier. The Floor's games are settled in one go; the Card
-- Room's are played out a hand at a time.
local ROOMS = {
    { name = "The Floor", pages = { "Roulette", "Slots" } },
    { name = "The Card Room", pages = { "Blackjack", "Baccarat", "Hold'em", SEVENS, GOFISH } },
    { name = "Chips", pages = { "Chips" } },
}
local lastIn = {}         -- the page last open in each room
local function roomOf(page)
    for _, room in ipairs(ROOMS) do
        for _, p in ipairs(room.pages) do if p == page then return room end end
    end
end
local sevensRounds = 3
local helping = false     -- is the How to play page showing
local GIVE_UP = "Giving up loses your stake. Click Give up again to do it."
local HOUSE_PACE = 0.7    -- seconds between the house's moves at Seven of Clubs
local FISH_PACE = 1.5     -- seconds between the Dealer's asks at Go Fish, slow enough to read each one
local HOUSE_CHUNK = 4     -- deals the house thinks through per frame while it waits
local RANK_WORDS = { [11] = "jack", [12] = "queen", [13] = "king", [14] = "ace" }
local SUIT_WORDS = { "spades", "hearts", "diamonds", "clubs" }
local function cardWords(card) return (RANK_WORDS[card.r] or tostring(card.r)) .. " of " .. SUIT_WORDS[card.s] end

-- One line for something that happened at Go Fish. Your own fished card is named; the Dealer's is not.
function G.FishWords(ev)
    local you = ev.seat == 1
    local who = you and "You" or "The Dealer"
    if ev.refill then return who .. (you and " were" or " was") .. " out of cards and drew one from the pond." end
    local line = ("%s asked for %s"):format(who, F.Plural(ev.rank))
    if ev.got > 0 then
        line = ("%s and got %d."):format(line, ev.got)
    elseif not ev.drew then
        line = line .. ". Go fish, but the pond is empty."
    elseif ev.lucky then
        line = ("%s. Go fish: %s drew the %s and %s again."):format(line, you and "you" or "it", cardWords(ev.drew), you and "ask" or "asks")
    elseif you then
        line = ("%s. Go fish: you drew the %s."):format(line, cardWords(ev.drew))
    else
        line = line .. ". Go fish: it drew a card."
    end
    for _, r in ipairs(ev.booked or {}) do
        line = ("%s %s a book of %s."):format(line, you and "You made" or "The Dealer made", F.Plural(r))
    end
    return line
end
local bets, lastSpin, lastPull, note = {}, nil, nil, nil
local COLOR = { red = "|cffff4040", black = "|cffd0d0d0", green = "|cff40d060" }

local CARD_W, CARD_H, SPOT_W = 44, 62, 250
local WHEEL_SIZE, WHEEL_TIME, WHEEL_TURNS, BALL_TURNS = 212, 3.2, 3, 5
local REEL_STOP = { 0.7, 1.1, 1.5 }       -- seconds until each reel stops
local FADE = 0.18                         -- seconds for a dealt card to appear

-- What is moving right now. The result is already settled when this starts:
-- the pictures only show it. { kind = "wheel", pocket } or { kind = "reels", reels }
local anim
local fading = {}

local function felt(panel, height)
    local t = panel:CreateTexture(nil, "BACKGROUND")
    t:SetTexture(G.ART .. "felt")
    t:SetPoint("TOPLEFT", 0, 0)
    t:SetSize(536, height)
    return t
end

local function fadeIn(c, wait)
    c.a, c.wait = 0, wait
    c:SetAlpha(0)
    if not c.inFade then
        c.inFade = true
        fading[#fading + 1] = c
    end
end

-- A place on the table for a row of cards under a label.
local function spot(t, x, y, w, cw, ch)
    local sp = { cards = {}, x = x, y = y, w = w or SPOT_W, cw = cw or CARD_W }
    sp.label = W.Text(t, "", "GameFontHighlightSmall")
    sp.label:SetPoint("TOPLEFT", x, y)
    sp.label:SetWidth(sp.w)
    sp.label:SetJustifyH("LEFT")
    sp.label:SetWordWrap(false)
    for i = 1, 11 do
        local c = t:CreateTexture(nil, "ARTWORK", nil, i - 5)
        c:SetTexture(G.ART .. "cards")
        c:SetSize(sp.cw, ch or CARD_H)
        c:Hide()
        sp.cards[i] = c
    end
    return sp
end

-- Lay cards on a spot. An entry of "back" is a card face down. Long hands overlap to fit.
-- A new hand clears the spot first, so every card of it is dealt in.
local function lay(sp, list, hand)
    if sp.hand ~= hand then
        sp.hand = hand
        for _, c in ipairs(sp.cards) do c.key = nil end
    end
    local n = #list
    local gap = n > 1 and math.min(sp.cw + 4, (sp.w - sp.cw) / (n - 1)) or 0
    local fresh = 0
    for i, c in ipairs(sp.cards) do
        local card = list[i]
        if card then
            local down = card == "back"
            local key = down and "back" or K.Name(card)
            c:SetTexCoord(G.CardCoords((not down) and card or nil))
            c:ClearAllPoints()
            c:SetPoint("TOPLEFT", sp.x + (i - 1) * gap, sp.y - 14)
            if c.key ~= key then
                if G.ANIMATE and c.key == nil then
                    fadeIn(c, fresh * 0.12)
                    fresh = fresh + 1
                else
                    c.a = 1
                    c:SetAlpha(1)
                end
                c.key = key
            end
            c:Show()
        else
            c.key = nil
            c:Hide()
        end
    end
end

local function setSymbol(tex, name)
    if name then
        tex:SetTexCoord(G.SymbolCoords(name))
        tex:Show()
    else
        tex:Hide()
    end
    tex.sym = name
end

-- Put the wheel and ball where they are p of the way (0..1) through a spin
-- that ends on this pocket. The wheel always comes to rest the way it is drawn,
-- so the ball's last place is the pocket's own place on the picture.
local function placeWheel(r, pocket, p)
    local left = (1 - p) ^ 3
    r.wheel:SetRotation(left * WHEEL_TURNS * 2 * math.pi)
    local angle = G.WheelAngle(pocket) - left * BALL_TURNS * 2 * math.pi
    local drop = math.max(0, math.min(1, (p - 0.5) / 0.5))
    drop = drop * drop * (3 - 2 * drop)
    local radius = (0.88 - 0.34 * drop) * WHEEL_SIZE / 2
    r.ball:ClearAllPoints()
    r.ball:SetPoint("CENTER", r.wheel, "CENTER", radius * math.sin(angle), radius * math.cos(angle))
    r.ball:Show()
end

local function stopMoving()
    if not anim then return end
    if anim.kind == "house" then anim = nil return end      -- the house picks up where it was when you come back
    local f = G.frame
    if anim.kind == "wheel" then
        placeWheel(f.roulette, anim.pocket, 1)
    else
        for i = 1, 3 do setSymbol(f.slots.reels[i], anim.reels[i]) end
    end
    anim = nil
end

function G.Moving() return anim ~= nil end

-- Move the pictures on by dt seconds. The window calls this every frame.
function G.Tick(dt)
    local f = G.frame
    if not f then return end
    for i = #fading, 1, -1 do
        local c = fading[i]
        c.wait = c.wait - dt
        if c.wait <= 0 then
            c.a = math.min(1, c.a + dt / FADE)
            c:SetAlpha(c.a)
            if c.a >= 1 then
                c.inFade = nil
                table.remove(fading, i)
            end
        end
    end
    if not anim then return end
    anim.t = anim.t + dt
    if anim.kind == "house" then
        if not houseToMove() then
            anim = nil
            G.Refresh()
            return
        end
        anim.plan = anim.plan or housePlan()
        local st = anim.plan.st
        if st and st.pick == nil and st.done < V.THINK then
            V.ThinkMore(st, math.min(HOUSE_CHUNK, V.THINK - st.done), think)      -- a little thinking each frame
        elseif anim.t >= HOUSE_PACE then
            houseAct(anim.plan)
            anim.t, anim.plan = 0, nil
            if not houseToMove() then anim = nil end
            G.Refresh()
        end
    elseif anim.kind == "fish" then
        if not fishHouseToMove() then
            anim = nil
            G.Refresh()
        elseif anim.t >= FISH_PACE then
            G.FishStep()
            anim.t = 0
            if not fishHouseToMove() then anim = nil end
            G.Refresh()
        end
    elseif anim.kind == "wheel" then
        if anim.t >= WHEEL_TIME then
            stopMoving()
            G.Refresh()
        else
            placeWheel(f.roulette, anim.pocket, anim.t / WHEEL_TIME)
        end
    else
        anim.flick = anim.flick + dt
        local roll = anim.flick >= 0.06
        if roll then anim.flick = 0 end
        for i = 1, 3 do
            if anim.t >= REEL_STOP[i] then
                setSymbol(f.slots.reels[i], anim.reels[i])
            elseif roll then
                setSymbol(f.slots.reels[i], G.REEL[math.random(#G.REEL)][1])      -- only the blur; the result is set
            end
        end
        if anim.t >= REEL_STOP[3] then
            stopMoving()
            G.Refresh()
        end
    end
end

-- How big the Casino window is drawn: 1 is the normal size. Saved for the account.
G.SCALE_MIN, G.SCALE_MAX, G.SCALE_STEP = 0.8, 2, 0.1
function G.Scale() return ns.db and tonumber(ns.db.casinoScale) or 1 end
-- The size actually used: the chosen one, but never so big that the window runs off the bottom of the screen.
function G.FitScale(want, height, screen)
    local fits = (screen and height and height > 0) and (screen - 60) / height or want
    return math.max(G.SCALE_MIN, math.min(want, G.SCALE_MAX, math.max(fits, G.SCALE_MIN)))
end
local function applyScale()
    local f = G.frame
    if not (f and f.SetScale) then return end
    local screen = UIParent and UIParent.GetHeight and UIParent:GetHeight()
    f:SetScale(G.FitScale(G.Scale(), f:GetHeight(), tonumber(screen)))
end
function G.Resize(by)
    if not ns.db then return end
    local to = math.floor((G.Scale() + by) * 10 + 0.5) / 10
    ns.db.casinoScale = math.max(G.SCALE_MIN, math.min(G.SCALE_MAX, to))
    applyScale()
    return ns.db.casinoScale
end

local function build()
    local f = CreateFrame("Frame", "BlindTigerFloor", UIParent)
    f:SetSize(560, 484)
    f:SetFrameStrata("DIALOG")
    f:SetToplevel(true)
    f:SetMovable(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    f:SetClampedToScreen(true)
    f:SetPoint("TOP", UIParent, "TOP", 0, -40)      -- hung from the top: the Seven of Clubs page is taller and grows down
    f:EnableMouse(true)
    W.Glass(f, true)
    W.Title(f, "The Blind Tiger Casino")
    W.Button(f, "X", 22, 20, function() f:Hide() end):SetPoint("TOPRIGHT", -6, -6)
    -- Make the whole window bigger or smaller.
    f.bigger = W.Button(f, "+", 20, 20, function() G.Resize(G.SCALE_STEP); G.Refresh() end)
    f.bigger:SetPoint("TOPRIGHT", -32, -6)
    f.smaller = W.Button(f, "-", 20, 20, function() G.Resize(-G.SCALE_STEP); G.Refresh() end)
    f.smaller:SetPoint("TOPRIGHT", -54, -6)
    for b, tipText in pairs({ [f.bigger] = "Make the Casino bigger", [f.smaller] = "Make the Casino smaller" }) do
        b:HookScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_BOTTOMRIGHT")
            GameTooltip:AddLine(tipText)
            GameTooltip:AddLine(("Now at %d%%. It stops growing when it would run off the screen."):format(math.floor(G.Scale() * 100 + 0.5)), 1, 1, 1, true)
            GameTooltip:Show()
        end)
        b:HookScript("OnLeave", GameTooltip_Hide)
    end
    f.chips = W.Text(f, "", "GameFontHighlightSmall")
    f.chips:SetPoint("TOPRIGHT", -80, -11)
    f.chips:SetWidth(300)
    f.chips:SetJustifyH("RIGHT")
    f.chips:SetWordWrap(false)
    W.Line(f, -32)

    f.rooms, f.tabs = {}, {}
    local function open(page)
        stopMoving()
        game, note, helping = page, nil, false
        lastIn[roomOf(page).name] = page
        if page == "Chips" then Chips.Opened() end
        G.Refresh()
    end
    for i, room in ipairs(ROOMS) do
        local b = W.Button(f, room.name, 150, 22, function() open(lastIn[room.name] or room.pages[1]) end)
        b:SetPoint("TOPLEFT", 12 + (i - 1) * 156, -40)
        f.rooms[room.name] = b
        if #room.pages > 1 then
            local tw = math.min(120, math.floor((536 - (#room.pages - 1) * 6) / #room.pages))      -- five games still fit the row
            for k, page in ipairs(room.pages) do
                local t = W.Button(f, page, tw, 22, function() open(page) end)
                t:SetPoint("TOPLEFT", 12 + (k - 1) * (tw + 6), -68)
                f.tabs[page] = t
            end
        end
    end
    f.stakeLabel = W.Text(f, "Stake", "GameFontHighlightSmall")
    f.stakeLabel:SetPoint("TOPLEFT", 12, -100)
    f.stake = W.Edit(f, 80, 12)
    f.stake:SetPoint("TOPLEFT", 52, -96)
    f.stake:SetText("1s")
    f.stakeHint = W.Text(f, "like 5s, 1g or 1g 50s", "GameFontDisableSmall")
    f.stakeHint:SetPoint("TOPLEFT", 140, -100)
    f.how = W.Button(f, "How to play", 120, 22, function()
        helping = not helping
        G.Refresh()
    end)
    f.how:SetPoint("TOPRIGHT", -12, -96)
    f.help = W.Text(f, "", "GameFontHighlight")
    f.help:SetPoint("TOPLEFT", 12, -128)
    f.help:SetWidth(536)
    f.help:SetJustifyH("LEFT")
    f.help:SetJustifyV("TOP")
    f.help:SetWordWrap(true)

    local function stake()
        local s, why = G.Stake(f.stake:GetText())
        if not s then note = why end
        return s
    end

    -- Roulette: the bets on the left, the wheel on the right.
    local r = CreateFrame("Frame", nil, f)
    r:SetPoint("TOPLEFT", 12, -124)
    r:SetSize(536, 290)
    f.roulette = r
    felt(r, 220)
    r.wheel = r:CreateTexture(nil, "ARTWORK")
    r.wheel:SetTexture(G.ART .. "wheel")
    r.wheel:SetSize(WHEEL_SIZE, WHEEL_SIZE)
    r.wheel:SetPoint("TOPLEFT", 320, -4)
    r.ball = r:CreateTexture(nil, "OVERLAY")
    r.ball:SetTexture(G.ART .. "ball")
    r.ball:SetSize(13, 13)
    r.ball:Hide()
    r.result = W.Text(r, "", "GameFontNormalLarge")
    r.result:SetPoint("TOPLEFT", 8, -8)
    r.result:SetWidth(308)
    r.result:SetJustifyH("LEFT")
    r.result:SetWordWrap(false)
    local function add(kind, pick)
        local s = stake()
        if s then
            bets[#bets + 1] = { kind = kind, pick = pick, stake = s }
            note = nil
        end
        G.Refresh()
    end
    local outside = { { "red" }, { "black" }, { "odd" }, { "even" }, { "low" }, { "high" },
        { "dozen", 1 }, { "dozen", 2 }, { "dozen", 3 }, { "column", 1 }, { "column", 2 }, { "column", 3 } }
    r.betButtons = {}
    for i, o in ipairs(outside) do
        local b = W.Button(r, G.BetLabel({ kind = o[1], pick = o[2] }), 74, 22, function() add(o[1], o[2]) end)
        b:SetPoint("TOPLEFT", 8 + ((i - 1) % 4) * 78, -34 - math.floor((i - 1) / 4) * 26)
        r.betButtons[#r.betButtons + 1] = b
    end
    W.Text(r, "Number (0, 00, 1-36)", "GameFontHighlightSmall"):SetPoint("TOPLEFT", 8, -120)
    r.num = W.Edit(r, 36, 2)
    r.num:SetPoint("TOPLEFT", 134, -116)
    r.betButtons[#r.betButtons + 1] = W.Button(r, "Bet the number", 110, 22, function()
        local p = G.Pocket(r.num:GetText())
        if p then add("num", p) else note = "Type 0, 00 or a number from 1 to 36."; G.Refresh() end
    end)
    r.betButtons[#r.betButtons]:SetPoint("TOPLEFT", 180, -116)
    r.bets = W.Text(r, "", "GameFontHighlightSmall")
    r.bets:SetPoint("TOPLEFT", 8, -146)
    r.bets:SetWidth(306)
    r.bets:SetHeight(36)
    r.bets:SetJustifyH("LEFT")
    r.bets:SetJustifyV("TOP")
    r.bets:SetWordWrap(true)
    r.spin = W.Button(r, "Spin", 120, 26, function()
        local res, why = G.Spin(bets)
        if res then
            lastSpin, note = res, nil
            if G.ANIMATE then anim = { kind = "wheel", t = 0, pocket = res.pocket } end
        else
            note = why
        end
        G.Refresh()
    end, "accent")
    r.spin:SetPoint("TOPLEFT", 8, -188)
    r.clear = W.Button(r, "Clear bets", 100, 26, function() bets, note = {}, nil; G.Refresh() end)
    r.clear:SetPoint("TOPLEFT", 136, -188)
    r.rules = W.Text(r, "American wheel: 0 and 00. A number pays 35 to 1, a dozen or column 2 to 1, the rest even money. House edge 5.26%.", "GameFontDisableSmall")
    r.rules:SetPoint("TOPLEFT", 0, -228)
    r.rules:SetWidth(536)
    r.rules:SetJustifyH("LEFT")

    -- Slots: three reels on the felt, the pay table in pictures below.
    local s = CreateFrame("Frame", nil, f)
    s:SetPoint("TOPLEFT", 12, -124)
    s:SetSize(536, 290)
    f.slots = s
    felt(s, 152)
    s.reels = {}
    for i = 1, 3 do
        local box = CreateFrame("Frame", nil, s)
        box:SetSize(104, 104)
        box:SetPoint("TOPLEFT", 92 + (i - 1) * 124, -10)
        W.Glass(box, true)
        local tex = box:CreateTexture(nil, "ARTWORK")
        tex:SetTexture(G.ART .. "reels")
        tex:SetSize(88, 88)
        tex:SetPoint("CENTER", 0, 0)
        tex:Hide()
        s.reels[i] = tex
    end
    s.result = W.Text(s, "", "GameFontNormalLarge")
    s.result:SetPoint("TOPLEFT", 8, -124)
    s.result:SetWidth(520)
    s.result:SetJustifyH("CENTER")
    s.result:SetWordWrap(false)
    s.pull = W.Button(s, "Pull", 120, 26, function()
        local st = stake()
        if st then
            local res, why = G.Pull(st)
            if res then
                lastPull, note = res, nil
                if G.ANIMATE then anim = { kind = "reels", t = 0, flick = 1, reels = res.reels } end
            else
                note = why
            end
        end
        G.Refresh()
    end, "accent")
    s.pull:SetPoint("TOPLEFT", 208, -160)
    for i, sym in ipairs(G.REEL) do
        local icon = s:CreateTexture(nil, "ARTWORK")
        icon:SetTexture(G.ART .. "reels")
        icon:SetTexCoord(G.SymbolCoords(sym[1]))
        icon:SetSize(24, 24)
        icon:SetPoint("TOPLEFT", 4 + (i - 1) * 89, -198)
        W.Text(s, "x3 = " .. G.SLOT_PAYS[sym[1]], "GameFontHighlightSmall"):SetPoint("TOPLEFT", 32 + (i - 1) * 89, -204)
    end
    s.table = W.Text(s, ("Three of a kind pays what is shown, in stakes: 9 means a 1s stake comes back as 9s. Two Cherries pay %d. House edge 7.34%%."):format(G.TWO_CHERRIES), "GameFontDisableSmall")
    s.table:SetPoint("TOPLEFT", 0, -232)
    s.table:SetWidth(536)
    s.table:SetJustifyH("LEFT")
    s.table:SetWordWrap(true)

    -- Blackjack and Hold'em share one table: three spots for cards on the felt,
    -- a result line, the buttons, the rules.
    local function table_(rules, places)
        local t = CreateFrame("Frame", nil, f)
        t:SetPoint("TOPLEFT", 12, -124)
        t:SetSize(536, 290)
        felt(t, 166)
        t.spots = {}
        for i, at in ipairs(places) do t.spots[i] = spot(t, at[1], at[2]) end
        t.result = W.Text(t, "", "GameFontNormalLarge")
        t.result:SetPoint("TOPLEFT", 0, -172)
        t.result:SetWidth(536)
        t.result:SetJustifyH("LEFT")
        t.result:SetWordWrap(false)
        t.rules = W.Text(t, rules, "GameFontDisableSmall")
        t.rules:SetPoint("TOPLEFT", 0, -232)
        t.rules:SetWidth(536)
        t.rules:SetJustifyH("LEFT")
        t.rules:SetWordWrap(true)
        t.buttons = {}
        return t
    end
    local function action(t, i, label, fn, style)
        local b = W.Button(t, label, 96, 26, function()
            local ok, why = fn()
            note = (not ok) and why or nil
            G.Refresh()
        end, style)
        b:SetPoint("TOPLEFT", (i - 1) * 102, -198)
        t.buttons[label] = b
        return b
    end
    -- A shared table on a card game's page: the button to open, close or leave one, the button to
    -- join one, and a row under the buttons showing the other seats with their cards.
    local OTHERS_Y = -258
    local function tableControls(t, gameName, at, joinText)
        t.tableBtn = W.Button(t, "Open a table", at.w, at.h, function()
            local ok, why
            if seat then ok, why = G.TableLeave() else ok, why = G.TableOpen(gameName) end
            note = (not ok) and why or nil
            G.Refresh()
        end)
        t.tableBtn:SetPoint("TOPLEFT", at.x, at.y)
        t.joinBtn = W.Button(t, "Join", at.join, at.h, function()
            local open = G.TablesOpen(gameName)[1]
            local ok, why = false, "That table has closed."
            if open then ok, why = G.TableJoin(open.host) end
            note = (not ok) and why or "Asked for a seat..."
            G.Refresh()
        end)
        t.joinBtn:SetPoint("TOPLEFT", at.x + at.w + 6, at.y)
        t.joinText = joinText
        t.tableHint = W.Text(t, "", "GameFontDisableSmall")
        t.tableHint:SetPoint("TOPLEFT", at.hintX, at.hintY)
        t.tableHint:SetWidth(536 - at.hintX)
        t.tableHint:SetJustifyH("LEFT")
        t.tableHint:SetWordWrap(false)
        t.others = {}
        for i = 1, G.TABLE_SEATS - 1 do
            local sp = spot(t, (i - 1) * 135, OTHERS_Y, 128, 30, 42)
            sp.status = W.Text(t, "", "GameFontDisableSmall")
            sp.status:SetPoint("TOPLEFT", sp.x, OTHERS_Y - 60)
            sp.status:SetWidth(128)
            sp.status:SetJustifyH("LEFT")
            sp.status:SetWordWrap(false)
            t.others[i] = sp
        end
    end
    local TOP, LOW = -6, -86
    -- Blackjack: the dealer on top, your hand below, a split hand beside it.
    local b = table_("Blackjack pays 6 to 5. The dealer hits a soft 17. Double on any two cards, and after a split. Split a pair once; split aces get one card each. House edge 2.14% against perfect play.",
        { { 12, TOP }, { 12, LOW }, { 276, LOW } })
    f.blackjack = b
    -- Baccarat: the Player hand on the left, the Banker hand on the right. One click bets and deals.
    local bc = table_("An ace counts 1, tens and pictures count 0, and only the last digit of a total matters. Closest to 9 wins. Player pays 1 to 1 less a 5% cut, Banker pays 1 to 1 less a 10% cut, Tie pays 8 to 1. A tie returns Player and Banker bets. House edge: Player 3.46%, Banker 3.36%, Tie 14.12%.",
        { { 12, -40 }, { 276, -40 } })
    f.baccarat = bc
    for i, bet in ipairs({ "Player", "Banker", "Tie" }) do
        action(bc, i, "Bet " .. bet, function()
            local st = stake()
            if not st then return nil, note end
            return G.BacDeal(bet, st)
        end, i == 1 and "accent" or nil)
    end
    action(b, 1, "Deal", function()
        if seat and seat.game == "Blackjack" then return G.TableDeal() end      -- at a shared table the host deals for everyone
        local st = stake()
        if not st then return nil, note end
        return G.BJDeal(st)
    end, "accent")
    b.rules:ClearAllPoints()
    b.rules:SetPoint("TOPLEFT", 0, -258)
    tableControls(b, "Blackjack", { x = 0, y = -230, w = 120, h = 22, join = 190, hintX = 126, hintY = -235 }, "Join %s's table (%d)")
    action(b, 2, "Hit", G.BJHit)
    action(b, 3, "Stand", G.BJStand)
    action(b, 4, "Double", G.BJDouble)
    action(b, 5, "Split", G.BJSplit)
    -- Hold'em: the dealer and the board on top, your cards below.
    local h = table_("Your stake is the ante. See your cards and the flop, then call for twice the ante to play on, or fold. The dealer needs a pair of fours to qualify; if it doesn't, your ante is paid and your call comes back. Ante pays: royal flush 100, straight flush 20, four of a kind 10, full house 3, flush 2, anything else 1. The call pays even money. House edge 2.16%.",
        { { 12, TOP }, { 276, TOP }, { 12, LOW } })
    f.holdem = h
    action(h, 1, "Deal", function()
        if seat and seat.game == "Hold'em" then return G.TableDeal() end
        local st = stake()
        if not st then return nil, note end
        return G.HEDeal(st)
    end, "accent")
    tableControls(h, "Hold'em", { x = 312, y = -198, w = 110, h = 26, join = 108, hintX = 0, hintY = -238 }, "Join %s (%d)")
    action(h, 2, "Call", G.HECall)
    action(h, 3, "Fold", G.HEFold)

    -- Seven of Clubs: the four suits on the felt, the house's seats above, your hand below.
    local v = CreateFrame("Frame", nil, f)
    v:SetPoint("TOPLEFT", 12, -124)
    v:SetSize(536, 500)
    f.sevens = v
    W.Text(v, "Rounds", "GameFontHighlightSmall"):SetPoint("TOPLEFT", 0, -5)
    v.roundButtons = {}
    for i, n in ipairs(V.ROUNDS) do
        local b = W.Button(v, tostring(n), 34, 22, function() sevensRounds = n; G.Refresh() end)
        b:SetPoint("TOPLEFT", 52 + (i - 1) * 38, 0)
        v.roundButtons[n] = b
    end
    v.terms = W.Text(v, "", "GameFontHighlightSmall")
    v.terms:SetPoint("TOPLEFT", 172, -5)
    v.terms:SetWidth(364)
    v.terms:SetJustifyH("LEFT")
    v.terms:SetWordWrap(false)
    -- Each seat: the Box (shown when it holds it), then its cards and points. Your own line sits over your hand.
    v.seats, v.boxes = {}, {}
    for i, at in ipairs({ { 0, -292 }, { 0, -26 }, { 270, -26 } }) do
        local box = v:CreateTexture(nil, "ARTWORK")
        box:SetTexture(G.ART .. "box")
        box:SetSize(20, 20)
        box:SetPoint("TOPLEFT", at[1], at[2] + 4)
        box:Hide()
        local t = W.Text(v, "", "GameFontHighlight")
        t:SetPoint("TOPLEFT", at[1] + 24, at[2])
        t:SetWidth(242)
        t:SetJustifyH("LEFT")
        t:SetWordWrap(false)
        v.seats[i], v.boxes[i] = t, box
    end
    local cloth = v:CreateTexture(nil, "BACKGROUND")
    cloth:SetTexture(G.ART .. "felt")
    cloth:SetPoint("TOPLEFT", 0, -46)
    cloth:SetSize(536, 236)
    -- The table: a row a suit (clubs on top), ace to king, the seven in the middle.
    -- Every place shows its card faintly until the card is laid there.
    v.cells = {}
    for s = 1, 4 do
        v.cells[s] = {}
        for p = 1, 13 do
            local c = v:CreateTexture(nil, "ARTWORK")
            c:SetTexture(G.ART .. "cards")
            c:SetTexCoord(G.CardCoords({ r = p == 1 and 14 or p, s = s }))
            c:SetSize(38, 54)
            c:SetPoint("TOPLEFT", 8 + (p - 1) * 40, -52 - (4 - s) * 56)
            v.cells[s][p] = c
        end
    end
    v.lastMark = v:CreateTexture(nil, "BORDER")         -- a gold edge round the card laid last
    v.lastMark:SetColorTexture(1, 0.82, 0.2, 0.95)
    v.lastMark:SetSize(42, 58)
    v.lastMark:Hide()
    v.hand = {}
    for i = 1, 18 do
        local b = CreateFrame("Button", nil, v)
        b:SetSize(38, 54)
        b:SetFrameLevel(v:GetFrameLevel() + i)          -- later cards overlap earlier ones
        b.glow = b:CreateTexture(nil, "BACKGROUND")
        b.glow:SetColorTexture(1, 0.82, 0.2, 1)
        b.glow:SetPoint("TOPLEFT", -2, 2)
        b.glow:SetPoint("BOTTOMRIGHT", 2, -2)
        b.art = b:CreateTexture(nil, "ARTWORK")
        b.art:SetTexture(G.ART .. "cards")
        b.art:SetAllPoints()
        b:SetScript("OnClick", function()
            local ok, why = G.SevensLay(b.card)
            note = (not ok) and why or nil
            G.Refresh()
        end)
        b:Hide()
        v.hand[i] = b
    end
    v.msg = W.Text(v, "", "GameFontNormalLarge")
    v.msg:SetPoint("TOPLEFT", 0, -382)
    v.msg:SetWidth(536)
    v.msg:SetJustifyH("LEFT")
    v.msg:SetWordWrap(false)
    v.deal = W.Button(v, "Deal", 120, 26, function()
        local ok, why
        if s7 and s7.phase == "between" then
            ok, why = G.SevensNext()
        else
            local st = stake()
            if st then ok, why = G.SevensStart(st, sevensRounds) else why = note end
        end
        note = (not ok) and why or nil
        G.Refresh()
    end, "accent")
    v.deal:SetPoint("TOPLEFT", 0, -408)
    v.box = W.Button(v, "Take the Box", 120, 26, function()
        local ok, why
        if s7 and s7.phase == "play" and s7.round.bonus then ok, why = G.SevensEndTurn() else ok, why = G.SevensBox() end
        note = (not ok) and why or nil
        G.Refresh()
    end)
    v.box:SetPoint("TOPLEFT", 126, -408)
    v.giveUp = W.Button(v, "Give up", 90, 26, function()
        if not v.sure then
            v.sure, note = true, GIVE_UP
        else
            local ok, why = G.SevensGiveUp()
            v.sure, note = nil, (not ok) and why or nil
        end
        G.Refresh()
    end)
    v.giveUp:SetPoint("TOPLEFT", 252, -408)
    v.rules = W.Text(v, ("Finnish rules. A suit opens with its 7, then the 6, then the 8, then runs out to the ace and the king. An ace or a king earns one more card. "
        .. "No card to lay? Take the Box, and keep it until someone else can't play. When a hand empties, each card left is a point and the Box is %d. "
        .. "After the last round the most points pays a stake to the fewest and the middle seat is safe; the house keeps %d%% of a win. "
        .. "The house counts cards and plays to win. It never looks at your hand, and its two seats don't help each other."):format(V.BOX_POINTS, V.CUT_PCT), "GameFontDisableSmall")
    v.rules:SetPoint("TOPLEFT", 0, -442)
    v.rules:SetWidth(536)
    v.rules:SetJustifyH("LEFT")
    v.rules:SetWordWrap(true)

    -- Go Fish: the Dealer's cards face down on top, both seats' books on the felt, your hand below.
    local gv = CreateFrame("Frame", nil, f)
    gv:SetPoint("TOPLEFT", 12, -124)
    gv:SetSize(536, 500)
    f.gofish = gv
    gv.terms = W.Text(gv, "", "GameFontHighlightSmall")
    gv.terms:SetPoint("TOPLEFT", 0, -5)
    gv.terms:SetWidth(536)
    gv.terms:SetJustifyH("LEFT")
    gv.terms:SetWordWrap(false)
    gv.seats = {}
    for i, y in ipairs({ -258, -26 }) do
        local t = W.Text(gv, "", "GameFontHighlight")
        t:SetPoint("TOPLEFT", 0, y)
        t:SetWidth(536)
        t:SetJustifyH("LEFT")
        t:SetWordWrap(false)
        gv.seats[i] = t
    end
    gv.backs = {}
    for i = 1, 30 do
        -- Later backs overlap earlier ones. A sublevel must stay between -8 and 7, or the game stops building the window.
        local c = gv:CreateTexture(nil, "ARTWORK", nil, math.max(-8, math.min(7, i - 9)))
        c:SetTexture(G.ART .. "cards")
        c:SetTexCoord(G.CardCoords(nil))
        c:SetSize(28, 40)
        c:Hide()
        gv.backs[i] = c
    end
    local pondCloth = gv:CreateTexture(nil, "BACKGROUND")
    pondCloth:SetTexture(G.ART .. "felt")
    pondCloth:SetPoint("TOPLEFT", 0, -92)
    pondCloth:SetSize(536, 158)
    -- A book shows as one card of its rank: the Dealer's row on top, yours underneath.
    gv.books = {}
    for seat, y in ipairs({ -190, -98 }) do
        gv.books[seat] = {}
        for i = 1, F.BOOKS do
            local c = gv:CreateTexture(nil, "ARTWORK")
            c:SetTexture(G.ART .. "cards")
            c:SetSize(38, 54)
            c:SetPoint("TOPLEFT", 8 + (i - 1) * 40, y)
            c:Hide()
            gv.books[seat][i] = c
        end
    end
    gv.pond = W.Text(gv, "", "GameFontHighlightSmall")
    gv.pond:SetPoint("TOPLEFT", 8, -164)
    gv.pond:SetWidth(520)
    gv.pond:SetJustifyH("CENTER")
    gv.hand = {}
    for i = 1, 40 do
        local b = CreateFrame("Button", nil, gv)
        b:SetSize(38, 54)
        b:SetFrameLevel(gv:GetFrameLevel() + i)         -- later cards overlap earlier ones
        b.art = b:CreateTexture(nil, "ARTWORK")
        b.art:SetTexture(G.ART .. "cards")
        b.art:SetAllPoints()
        b:SetScript("OnClick", function()
            local ok, why = G.FishAsk(b.card and b.card.r)
            note = (not ok) and why or nil
            G.Refresh()
        end)
        b:Hide()
        gv.hand[i] = b
    end
    gv.log = W.Text(gv, "", "GameFontHighlightSmall")
    gv.log:SetPoint("TOPLEFT", 0, -340)
    gv.log:SetWidth(536)
    gv.log:SetJustifyH("LEFT")
    gv.log:SetJustifyV("TOP")
    gv.log:SetHeight(40)
    gv.msg = W.Text(gv, "", "GameFontNormalLarge")
    gv.msg:SetPoint("TOPLEFT", 0, -384)
    gv.msg:SetWidth(536)
    gv.msg:SetJustifyH("LEFT")
    gv.msg:SetWordWrap(false)
    gv.deal = W.Button(gv, "Deal", 120, 26, function()
        local st = stake()
        local ok, why
        if st then ok, why = G.FishStart(st) else why = note end
        note = (not ok) and why or nil
        G.Refresh()
    end, "accent")
    gv.deal:SetPoint("TOPLEFT", 0, -410)
    gv.giveUp = W.Button(gv, "Give up", 90, 26, function()
        if not gv.sure then
            gv.sure, note = true, GIVE_UP
        else
            local ok, why = G.FishGiveUp()
            gv.sure, note = nil, (not ok) and why or nil
        end
        G.Refresh()
    end)
    gv.giveUp:SetPoint("TOPLEFT", 126, -410)
    gv.rules = W.Text(gv, ("Click a card to ask the Dealer for that rank. If it has any you get them all and ask again; if not you go fish, and ask again only if you fish the rank you asked for. "
        .. "Four of a rank is a book. When all %d books are made the most books wins: a win pays your stake again, less the house's %d%%. "
        .. "The Dealer remembers what you have asked for and plays to win. It never looks at your hand or the pond."):format(F.BOOKS, F.CUT_PCT), "GameFontDisableSmall")
    gv.rules:SetPoint("TOPLEFT", 0, -444)
    gv.rules:SetWidth(536)
    gv.rules:SetJustifyH("LEFT")
    gv.rules:SetWordWrap(true)

    -- Chips: your count, donating at the guild bank, and the leaderboard.
    f.chipsPage = Chips.BuildPanel(f)
    f.chipsPage:SetPoint("TOPLEFT", 12, -68)

    f.status = W.Text(f, "", "GameFontHighlightSmall")
    f.status:SetPoint("BOTTOMLEFT", 12, 46)
    f.status:SetWidth(536)
    f.status:SetJustifyH("LEFT")
    f.status:SetWordWrap(false)
    f.feed = W.Text(f, "", "GameFontDisableSmall")
    f.feed:SetPoint("BOTTOMLEFT", 12, 8)
    f.feed:SetWidth(536)
    f.feed:SetHeight(30)
    f.feed:SetJustifyH("LEFT")
    f.feed:SetJustifyV("TOP")
    f.feed:SetWordWrap(true)
    f:SetScript("OnUpdate", function(_, dt) G.Tick(dt) end)
    f:SetScript("OnHide", function() stopMoving(); G.Commit() end)
    f:Hide()
    G.frame = f
    return f
end

-- The shared-table part of a card game's page: its buttons, and the other seats with their cards.
local function showTable(t, gameName, busy, pitch)
    local here = seat ~= nil and seat.game == gameName
    local open = (not seat) and G.TablesOpen(gameName)[1] or nil
    t.tableBtn:SetText(here and (seat.mine and "Close the table" or "Leave the table") or "Open a table")
    t.tableBtn:SetStyle(here and "gold" or nil)
    t.tableBtn:SetEnabled((here and seat.phase == "idle") or (not seat and not busy))
    t.joinBtn:SetShown(open ~= nil)
    if open then t.joinBtn:SetText(t.joinText:format(open.name, open.n)) end
    t.joinBtn:SetEnabled(not busy)
    local hint = here and (seat.mine and "You host: Deal starts a round for everyone at the table." or ("At " .. nameOf(seat.host) .. "'s table: set your stake, and wait for the deal."))
        or seat and ("You are at a " .. seat.game .. " table.") or pitch
    t.tableHint:SetShown((open == nil or here) and (here or pitch ~= ""))
    t.tableHint:SetText(hint)
    t.rules:SetShown(not here)
    local n = 0
    for _, guid in ipairs(here and seat.order or {}) do
        if guid ~= ns.MyGUID() and t.others[n + 1] then
            n = n + 1
            local sp, p = t.others[n], seat.players[guid]
            sp.label:SetText(nameOf(guid) .. (guid == seat.host and " (host)" or ""))
            sp.status:SetText(p.text or "")
            lay(sp, p.cards or {}, p.cards)
        end
    end
    for i = n + 1, #t.others do
        local sp = t.others[i]
        sp.label:SetText(i == 1 and here and "Nobody else has sat down yet." or "")
        sp.status:SetText("")
        lay(sp, {})
    end
end

function G.Refresh()
    local f = G.frame
    if not (f and f:IsShown()) then return end
    ns.W.KeepFonts()
    local atTable = seat ~= nil and seat.game == game
    f:SetHeight(helping and 580 or ((game == SEVENS or game == GOFISH) and 708 or (atTable and 534 or 484)))
    applyScale()
    f.bigger:SetEnabled(G.Scale() < G.SCALE_MAX)
    f.smaller:SetEnabled(G.Scale() > G.SCALE_MIN)
    -- While the wheel or the reels are moving, nothing on screen gives the result away.
    if not anim or anim.kind == "house" or anim.kind == "fish" then
        local _, house = G.Nets(Red.State())
        f.chips:SetText(("Your chips: |cffffd100%s|r    The house is %s %s"):format(G.ChipIcons(G.Available()),
            house >= 0 and "up" or "down", Chips.Text(math.abs(house))))
        local lines = G.Feed()
        f.feed:SetText(#lines > 0 and ("On the floor: " .. table.concat(lines, "  ")) or "Big wins by guildmates show here.")
    end
    local here = roomOf(game)
    for name, b in pairs(f.rooms) do b:SetEnabled(name ~= here.name) end
    for name, b in pairs(f.tabs) do
        local inRoom = false
        for _, p in ipairs(here.pages) do inRoom = inRoom or p == name end
        b:SetShown(inRoom)
        b:SetEnabled(name ~= game)
    end
    f.sevens:SetShown(game == SEVENS)
    f.gofish:SetShown(game == GOFISH)
    f.how:SetShown(game ~= "Chips")
    f.how:SetText(helping and "Back to the game" or "How to play")
    f.help:SetShown(helping)
    if helping then
        -- The instructions take the game's place until Back to the game is clicked.
        f.roulette:Hide(); f.slots:Hide(); f.blackjack:Hide(); f.baccarat:Hide(); f.holdem:Hide(); f.sevens:Hide(); f.gofish:Hide(); f.chipsPage:Hide()
        f.help:SetText(table.concat(G.HOWTO[game] or {}, "\n\n"))
        f.status:Hide()
        return
    end
    local tip             -- a line of explanation for the status bar, when a result needs one
    f.roulette:SetShown(game == "Roulette")
    f.slots:SetShown(game == "Slots")
    f.blackjack:SetShown(game == "Blackjack")
    f.baccarat:SetShown(game == "Baccarat")
    f.holdem:SetShown(game == "Hold'em")
    local chipsTab = game == "Chips"
    f.chipsPage:SetShown(chipsTab)
    f.stakeLabel:SetShown(not chipsTab)
    f.stake:SetShown(not chipsTab)
    f.stakeHint:SetShown(not chipsTab)
    f.status:SetShown(not chipsTab)
    if chipsTab then
        Chips.Refresh()
        return
    end
    local function outcome(staked, back)
        local won = back - staked
        return won > 0 and ("|cff40ff40You won " .. Chips.Text(won) .. "|r") or won == 0 and "A push: your chips come back"
            or ("|cffff6040The house takes " .. Chips.Text(-won) .. "|r")
    end
    if game == "Baccarat" then
        local t, hand = f.baccarat, G.Baccarat()
        local player, banker = t.spots[1], t.spots[2]
        if hand then
            player.label:SetText("Player  (" .. K.BacTotal(hand.player) .. ")")
            banker.label:SetText("Banker  (" .. K.BacTotal(hand.banker) .. ")")
            lay(player, hand.player, hand)
            lay(banker, hand.banker, hand)
            t.result:SetText((hand.winner == "Tie" and "A tie" or (hand.winner .. " wins")) .. ". You bet " .. hand.bet .. ": " .. outcome(hand.staked, hand.back))
        else
            player.label:SetText("Player")
            banker.label:SetText("Banker")
            lay(player, {})
            lay(banker, {})
            t.result:SetText("Set a stake, then bet on Player, Banker or Tie")
        end
    elseif game == "Blackjack" then
        local t, hand = f.blackjack, G.Blackjack()
        local playing = hand ~= nil and hand.phase == "play"
        local waiting = hand ~= nil and hand.phase == "wait"
        local hidden = playing or waiting
        local dealer, first, second = t.spots[1], t.spots[2], t.spots[3]
        showTable(t, "Blackjack", hidden, "Open a table and guildmates can play their hands against the same dealer.")
        if hand then
            dealer.label:SetText(hidden and "Dealer" or ("Dealer  (" .. (K.Total(hand.dealer)) .. ")"))
            lay(dealer, hidden and { hand.dealer[1], "back" } or hand.dealer, hand)
            for i, sp in ipairs({ first, second }) do
                local x = hand.hands[i]
                sp.label:SetText(x and ((playing and hand.at == i and "|cffffd100>|r " or "") .. (#hand.hands > 1 and ("Hand " .. i) or "You")
                    .. "  (" .. (K.Total(x.cards)) .. ")   " .. Chips.Text(x.bet)) or "")
                lay(sp, x and x.cards or {}, hand)
            end
            t.result:SetText(playing and "Your move" or waiting and "Waiting for the rest of the table..."
                or hand.void and "The table's host went quiet. Your stake came back." or outcome(hand.staked, hand.back))
        else
            dealer.label:SetText("Dealer")
            first.label:SetText("You")
            second.label:SetText("")
            for _, sp in ipairs(t.spots) do lay(sp, {}) end
            t.result:SetText("Set a stake and deal.")
        end
        t.buttons.Deal:SetEnabled(not hidden and (not atTable or (seat.mine and seat.phase == "idle")))
        t.buttons.Hit:SetEnabled(playing)
        t.buttons.Stand:SetEnabled(playing)
        t.buttons.Double:SetEnabled(playing and G.BJCanDouble())
        t.buttons.Split:SetEnabled(playing and G.BJCanSplit())
    elseif game == "Hold'em" then
        local t, hand = f.holdem, G.Holdem()
        local playing = hand ~= nil and hand.phase == "flop"
        local waiting = hand ~= nil and hand.phase == "wait"
        local dealer, board, you = t.spots[1], t.spots[2], t.spots[3]
        showTable(t, "Hold'em", playing or waiting, "")
        if hand then
            dealer.label:SetText("Dealer" .. (hand.theirs and (": " .. hand.theirs) or ""))
            lay(dealer, (playing or waiting or not hand.dealer) and { "back", "back" } or hand.dealer, hand)
            board.label:SetText("Board")
            lay(board, hand.board, hand)
            you.label:SetText("You" .. (hand.mine and (": " .. hand.mine) or "") .. "   ante " .. Chips.Text(hand.ante))
            lay(you, hand.player, hand)
            if hand.how == "nofit" then
                tip = "Doesn't qualify: the dealer needs a pair of fours or better to play. With less, your ante is paid and your call comes back."
            end
            t.result:SetText(playing and ("Call " .. Chips.Text(hand.ante * 2) .. " to play your hand, or fold and lose the ante")
                or waiting and "You called. Waiting for the rest of the table..."
                or hand.void and "The table's host went quiet. Your stake came back."
                or hand.slow and ("|cffff6040Too slow: your hand was folded. The house takes " .. Chips.Text(hand.ante) .. "|r")
                or hand.how == "fold" and ("|cffff6040You folded. The house takes " .. Chips.Text(hand.ante) .. "|r")
                or ((hand.how == "nofit" and "The dealer doesn't qualify. " or "") .. outcome(hand.staked, hand.back)))
        else
            dealer.label:SetText("Dealer")
            board.label:SetText("Board")
            you.label:SetText("You")
            for _, sp in ipairs(t.spots) do lay(sp, {}) end
            t.result:SetText("Set your ante as the stake and deal.")
        end
        t.buttons.Deal:SetEnabled(not playing and not waiting and (not atTable or (seat.mine and seat.phase == "idle")))
        t.buttons.Call:SetEnabled(playing)
        t.buttons.Fold:SetEnabled(playing)
    elseif game == SEVENS then
        local v = f.sevens
        if not G.ANIMATE then while G.SevensStep() do end end      -- without the moving pictures the house plays at once
        local m = s7
        local round = m and m.round
        local playing = m ~= nil and m.phase == "play"
        local live = m ~= nil and m.phase ~= "done"
        local mine = playing and round.turn == 1
        if playing and not mine and G.ANIMATE and not anim then anim = { kind = "house", t = 0 } end
        if note ~= GIVE_UP then v.sure = nil end
        for n, b in pairs(v.roundButtons) do b:SetEnabled(not live and n ~= sevensRounds) end
        v.terms:SetText(live and ("Round %d of %d at %s. The most points pays the fewest."):format(m.n, m.rounds, Chips.Text(m.stake))
            or ("A match of %d round%s. The most points pays a stake to the fewest."):format(sevensRounds, sevensRounds == 1 and "" or "s"))
        for i = 1, V.SEATS do
            local name = i == 1 and "Your hand" or V.NAMES[i]
            if round then
                local n, pts = #round.hands[i], m.totals[i]
                name = ("%s   %d card%s   %d point%s"):format(name, n, n == 1 and "" or "s", pts, pts == 1 and "" or "s")
            end
            v.seats[i]:SetText(name)
            v.boxes[i]:SetShown(round ~= nil and round.box == i)
        end
        for s = 1, 4 do
            local lo, hi = round and round.lo[s], round and round.hi[s]
            for p = 1, 13 do
                v.cells[s][p]:SetAlpha((lo and p >= lo and p <= hi) and 1 or (p == 7 and 0.34 or 0.14))
            end
        end
        local last = round and round.last and round.last.card
        if last then
            v.lastMark:ClearAllPoints()
            v.lastMark:SetPoint("CENTER", v.cells[last.s][V.Pos(last)], "CENTER", 0, 0)
        end
        v.lastMark:SetShown(last ~= nil)
        local hand = round and round.hands[1] or {}
        local gap = #hand > 1 and math.min(40, (536 - 38) / (#hand - 1)) or 0
        local can = 0
        for i, b in ipairs(v.hand) do
            local card = hand[i]
            if card then
                local ok = mine and V.CanLay(round, card)
                if ok then can = can + 1 end
                b.card = card
                b.art:SetTexCoord(G.CardCoords(card))
                b.glow:SetShown(ok)
                b:ClearAllPoints()
                b:SetPoint("TOPLEFT", (i - 1) * gap, ok and -310 or -320)       -- cards you can lay stand up from the rest
                b:SetEnabled(ok)
                b:Show()
            else
                b.card = nil
                b:Hide()
            end
        end
        local msg
        if not m then
            msg = G.sevensLeft and ("You left a match unfinished, so its stake of " .. Chips.Text(G.sevensLeft) .. " was lost.")
                or "Set a stake, pick the rounds and deal."
            G.sevensLeft = nil
        elseif m.phase == "done" then
            local won = m.back - m.staked
            msg = m.gaveUp and ("|cffff6040You gave up. The house takes " .. Chips.Text(m.staked) .. "|r")
                or won > 0 and ("|cff40ff40Fewest points. You won " .. Chips.Text(won) .. "|r")
                or won == 0 and "Neither the most points nor the fewest: your stake comes back"
                or ("|cffff6040Most points. The house takes " .. Chips.Text(-won) .. "|r")
        elseif m.phase == "between" then
            msg = ("Round %d: %s went out. %s"):format(m.n, round.out == 1 and "you" or V.NAMES[round.out],
                round.box and ((round.box == 1 and "You were" or V.NAMES[round.box] .. " was") .. " stuck with the Box.") or "Nobody held the Box.")
        elseif mine then
            msg = round.bonus and "An ace or a king earns one more card. Lay one, or end your turn."
                or can > 0 and "Your turn. Lay one of the raised cards."
                or "You have no card to lay. Take the Box."
        else
            local was = round.last
            msg = (was and (V.NAMES[was.seat] .. (was.box and " took the Box. " or (" laid the " .. cardWords(was.card) .. ". "))) or "")
                .. V.NAMES[round.turn] .. " is thinking..."
        end
        v.msg:SetText(msg)
        v.deal:SetText(m and m.phase == "between" and "Next round" or "Deal")
        v.deal:SetEnabled(not playing)
        local extra = mine and round.bonus
        v.box:SetText(extra and "End turn" or "Take the Box")
        v.box:SetEnabled(mine and (extra or can == 0))
        v.giveUp:SetEnabled(live)
    elseif game == GOFISH then
        local v = f.gofish
        if not G.ANIMATE then while G.FishStep() do end end        -- without the moving pictures the Dealer plays at once
        local m = gf
        local g = m and m.game
        local playing = m ~= nil and m.phase == "play"
        local mine = playing and g.turn == 1
        if playing and not mine and G.ANIMATE and not anim then anim = { kind = "fish", t = 0 } end
        if note ~= GIVE_UP then v.sure = nil end
        v.terms:SetText(playing and ("Go Fish at %s. The most books wins."):format(Chips.Text(m.stake))
            or "You against the Dealer. The most books of four wins the stake.")
        for i = 1, F.SEATS do
            local name = i == 1 and "Your hand" or F.NAMES[i]
            if g then
                local n, b = #g.hands[i], #g.books[i]
                name = ("%s   %d card%s   %d book%s"):format(name, n, n == 1 and "" or "s", b, b == 1 and "" or "s")
            end
            v.seats[i]:SetText(name)
        end
        local theirs = g and #g.hands[2] or 0
        local shownBacks = math.min(theirs, #v.backs)
        local backGap = shownBacks > 1 and math.min(30, (536 - 28) / (shownBacks - 1)) or 0
        for i, c in ipairs(v.backs) do
            c:ClearAllPoints()
            c:SetPoint("TOPLEFT", (i - 1) * backGap, -46)
            c:SetShown(i <= shownBacks)
        end
        for seat = 1, F.SEATS do
            for i, c in ipairs(v.books[seat]) do
                local r = g and g.books[seat][i]
                if r then c:SetTexCoord(G.CardCoords({ r = r, s = 1 })) end
                c:SetShown(r ~= nil)
            end
        end
        v.pond:SetText(g and ("The pond: %d card%s"):format(#g.pond, #g.pond == 1 and "" or "s") or "")
        local hand = g and g.hands[1] or {}
        local gap = #hand > 1 and math.min(40, (536 - 38) / (#hand - 1)) or 0
        for i, b in ipairs(v.hand) do
            local card = hand[i]
            if card then
                b.card = card
                b.art:SetTexCoord(G.CardCoords(card))
                b:ClearAllPoints()
                b:SetPoint("TOPLEFT", (i - 1) * gap, mine and -278 or -284)     -- your cards stand up when it is your turn
                b:SetEnabled(mine)
                b:Show()
            else
                b.card = nil
                b:Hide()
            end
        end
        local lines = {}
        if g then
            for i = math.max(1, #g.log - 2), #g.log do lines[#lines + 1] = G.FishWords(g.log[i]) end
        end
        v.log:SetText(table.concat(lines, "\n"))
        local msg
        if not m then
            msg = G.fishLeft and ("You left a game unfinished, so its stake of " .. Chips.Text(G.fishLeft) .. " was lost.")
                or "Set a stake and deal."
            G.fishLeft = nil
        elseif m.phase == "done" then
            local won = m.back - m.staked
            msg = m.gaveUp and ("|cffff6040You gave up. The house takes " .. Chips.Text(m.staked) .. "|r")
                or won > 0 and ("|cff40ff40%d books to %d. You won %s|r"):format(#g.books[1], #g.books[2], Chips.Text(won))
                or ("|cffff6040%d books to %d. The house takes %s|r"):format(#g.books[1], #g.books[2], Chips.Text(-won))
        elseif mine then
            msg = "Your turn. Click a card to ask the Dealer for that rank."
        else
            msg = "The Dealer is thinking..."
        end
        v.msg:SetText(msg)
        v.deal:SetEnabled(not playing)
        v.giveUp:SetEnabled(playing)
    elseif game == "Roulette" then
        local r = f.roulette
        local spinning = anim ~= nil
        if spinning then
            r.result:SetText("No more bets...")
        elseif lastSpin then
            local won = lastSpin.back - lastSpin.staked
            r.result:SetText(("%s%s|r   %s"):format(COLOR[G.PocketColor(lastSpin.pocket)], lastSpin.pocket,
                won > 0 and ("|cff40ff40You won " .. Chips.Text(won) .. "|r") or won == 0 and "You broke even"
                or ("|cffff6040The house takes " .. Chips.Text(-won) .. "|r")))
            placeWheel(r, lastSpin.pocket, 1)
        else
            r.result:SetText("Place your bets")
        end
        local parts, total = {}, 0
        for _, b in ipairs(bets) do
            parts[#parts + 1] = G.BetLabel(b) .. " " .. Chips.Text(b.stake)
            total = total + b.stake
        end
        r.bets:SetText(#parts > 0 and ("On the table (" .. Chips.Text(total) .. "): " .. table.concat(parts, ", "))
            or "Nothing on the table. Set a stake, then click what to bet on. Click again to add more.")
        r.spin:SetEnabled(#bets > 0 and not spinning)
        r.clear:SetEnabled(not spinning)
        for _, b in ipairs(r.betButtons) do b:SetEnabled(not spinning) end
    else
        local s = f.slots
        local rolling = anim ~= nil
        if rolling then
            s.result:SetText("Rolling...")
        else
            for i = 1, 3 do setSymbol(s.reels[i], lastPull and lastPull.reels[i]) end
            if lastPull then
                local won = lastPull.back - lastPull.staked
                s.result:SetText(won > 0 and ("|cff40ff40You won " .. Chips.Text(won) .. "|r") or ("|cffff6040The house takes " .. Chips.Text(-won) .. "|r"))
            else
                s.result:SetText("Set a stake and pull.")
            end
        end
        s.pull:SetEnabled(not rolling)
    end
    f.status:SetText(note and ("|cffffd100" .. note .. "|r") or tip or "Chips are play chips: they never turn back into gold. The house is the guild.")
end

-- Open or close the Casino. With a page name ("Chips", "Slots"...) it opens on that page.
function G.Toggle(page)
    local f = G.frame or build()
    if f:IsShown() and (page == nil or page == game) then f:Hide() return end
    if page and roomOf(page) then
        game = page
        lastIn[roomOf(page).name] = page
    end
    note = nil
    f:Show()
    Chips.Opened()        -- at the guild bank, opening the Casino reads the money log
    G.Refresh()
end

ns.Listen("LOG_CHANGED", function() G.Refresh() end)
