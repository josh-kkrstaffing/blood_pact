-- Blind Tiger: the card rules for the games floor. No game state here, only
-- what the cards mean: blackjack totals and payouts, and poker hand ranks
-- for Hold'em against the house.
local _, ns = ...
local K = {}
ns.Cards = K

K.RANKS = { [11] = "J", [12] = "Q", [13] = "K", [14] = "A" }
K.SUITS = { "s", "h", "d", "c" }

-- A card is { r = 2..14 (14 = ace), s = 1..4 }.
function K.Name(card)
    return (K.RANKS[card.r] or tostring(card.r)) .. K.SUITS[card.s]
end

---------------------------------------------------------------------------
-- Blackjack. Blackjack pays 6 to 5, the dealer hits a soft 17, you can
-- double on any two cards and after a split, and split a pair once. Each
-- card is dealt fresh, so every rank is always equally likely. Played
-- perfectly this gives the house 2.14%.
---------------------------------------------------------------------------
K.BJ_PAYS = { 6, 5 }      -- blackjack pays 6 for every 5 staked

function K.Total(cards)
    local total, aces = 0, 0
    for _, c in ipairs(cards) do
        if c.r == 14 then total, aces = total + 11, aces + 1
        elseif c.r >= 10 then total = total + 10
        else total = total + c.r end
    end
    while total > 21 and aces > 0 do total, aces = total - 10, aces - 1 end
    return total, aces > 0          -- total, and whether an ace still counts as 11 (a "soft" hand)
end

function K.IsNatural(cards)
    return #cards == 2 and (K.Total(cards)) == 21
end

-- Does the dealer take another card? Stands on hard 17 and up, hits a soft 17.
function K.DealerHits(cards)
    local total, soft = K.Total(cards)
    return total < 17 or (total == 17 and soft)
end

function K.CanSplit(cards)
    if #cards ~= 2 then return false end
    local a, b = cards[1].r, cards[2].r
    return a == b or (a >= 10 and a <= 13 and b >= 10 and b <= 13)
end

-- What one finished hand gets back, in chips. hand = { cards, bet, split }.
-- A 21 made after a split is not a blackjack.
function K.BJBack(hand, dealer)
    local total = K.Total(hand.cards)
    local dTotal = K.Total(dealer)
    local natural = K.IsNatural(hand.cards) and not hand.split
    local dNatural = K.IsNatural(dealer)
    if total > 21 then return 0 end
    if natural then
        if dNatural then return hand.bet end
        return hand.bet + math.floor(hand.bet * K.BJ_PAYS[1] / K.BJ_PAYS[2])
    end
    if dNatural then return 0 end
    if dTotal > 21 or total > dTotal then return hand.bet * 2 end
    if total == dTotal then return hand.bet end
    return 0
end

---------------------------------------------------------------------------
-- Poker hands. Best five of up to seven cards -> a number; bigger wins.
---------------------------------------------------------------------------
K.HANDS = { [0] = "high card", "a pair", "two pair", "three of a kind", "a straight", "a flush", "a full house",
    "four of a kind", "a straight flush" }

local function straightHigh(has)       -- has[rank] = true; the top card of the best straight, or nil
    for high = 14, 5, -1 do
        local ok = true
        for r = high, high - 4, -1 do
            if not has[r == 1 and 14 or r] then ok = false; break end
        end
        if ok then return high end
    end
    return nil
end

local function score(cat, a, b, c, d, e)
    return ((((cat * 15 + (a or 0)) * 15 + (b or 0)) * 15 + (c or 0)) * 15 + (d or 0)) * 15 + (e or 0)
end

function K.Rank(cards)
    local count, bySuit, has = {}, { {}, {}, {}, {} }, {}
    for _, c in ipairs(cards) do
        count[c.r] = (count[c.r] or 0) + 1
        has[c.r] = true
        bySuit[c.s][c.r] = true
    end
    -- Straight flush and flush
    local flush
    for s = 1, 4 do
        local n = 0
        for _ in pairs(bySuit[s]) do n = n + 1 end
        if n >= 5 then flush = bySuit[s] end
    end
    if flush then
        local high = straightHigh(flush)
        if high then return score(8, high), 8, high end
    end
    local quads, trips, pairsOf, singles = {}, {}, {}, {}
    for r = 14, 2, -1 do
        local n = count[r]
        if n == 4 then quads[#quads + 1] = r
        elseif n == 3 then trips[#trips + 1] = r
        elseif n == 2 then pairsOf[#pairsOf + 1] = r
        elseif n == 1 then singles[#singles + 1] = r end
    end
    local function kickers(skip, n)
        local out = {}
        for r = 14, 2, -1 do
            if count[r] and not skip[r] then
                out[#out + 1] = r
                if #out == n then break end
            end
        end
        return out
    end
    if quads[1] then
        local k = kickers({ [quads[1]] = true }, 1)
        return score(7, quads[1], k[1]), 7, quads[1]
    end
    if trips[1] and (trips[2] or pairsOf[1]) then
        local second = math.max(trips[2] or 0, pairsOf[1] or 0)
        return score(6, trips[1], second), 6, trips[1]
    end
    if flush then
        local top = {}
        for r = 14, 2, -1 do
            if flush[r] then top[#top + 1] = r end
            if #top == 5 then break end
        end
        return score(5, top[1], top[2], top[3], top[4], top[5]), 5, top[1]
    end
    local sHigh = straightHigh(has)
    if sHigh then return score(4, sHigh), 4, sHigh end
    if trips[1] then
        local k = kickers({ [trips[1]] = true }, 2)
        return score(3, trips[1], k[1], k[2]), 3, trips[1]
    end
    if pairsOf[2] then
        local k = kickers({ [pairsOf[1]] = true, [pairsOf[2]] = true }, 1)
        return score(2, pairsOf[1], pairsOf[2], k[1]), 2, pairsOf[1]
    end
    if pairsOf[1] then
        local k = kickers({ [pairsOf[1]] = true }, 3)
        return score(1, pairsOf[1], k[1], k[2], k[3]), 1, pairsOf[1]
    end
    return score(0, singles[1], singles[2], singles[3], singles[4], singles[5]), 0, singles[1]
end

local PLURAL = { [2] = "twos", [3] = "threes", [4] = "fours", [5] = "fives", [6] = "sixes", [7] = "sevens", [8] = "eights",
    [9] = "nines", [10] = "tens", [11] = "jacks", [12] = "queens", [13] = "kings", [14] = "aces" }

function K.HandName(cat, high)
    if cat == 8 and high == 14 then return "a royal flush" end
    if cat == 1 and PLURAL[high] then return "a pair of " .. PLURAL[high] end     -- the pair's rank decides whether the dealer qualifies
    return K.HANDS[cat]
end

---------------------------------------------------------------------------
-- Hold'em against the house (the casino game). You ante, see your two cards
-- and the flop, then fold or call for twice the ante. The dealer needs a
-- pair of fours or better to qualify. The ante pays by the table below; the
-- call pays even money. Published house edge for these rules: 2.16%.
---------------------------------------------------------------------------
K.ANTE_PAYS = { [8] = 20, [7] = 10, [6] = 3, [5] = 2 }      -- everything else pays 1 to 1
K.ROYAL_PAYS = 100

function K.AntePays(cat, high)
    if cat == 8 and high == 14 then return K.ROYAL_PAYS end
    return K.ANTE_PAYS[cat] or 1
end

function K.DealerQualifies(cat, high)
    return cat >= 2 or (cat == 1 and high >= 4)
end

-- A called hand at showdown: -> chips back (of ante + 2 x ante staked), and what happened.
function K.HoldemBack(player, dealer, board, ante)
    local p, d = {}, {}
    for _, c in ipairs(player) do p[#p + 1] = c end
    for _, c in ipairs(dealer) do d[#d + 1] = c end
    for _, c in ipairs(board) do p[#p + 1] = c; d[#d + 1] = c end
    local ps, pc, ph = K.Rank(p)
    local ds, dc, dh = K.Rank(d)
    local call = ante * 2
    if not K.DealerQualifies(dc, dh) then
        return ante + ante * K.AntePays(pc, ph) + call, "nofit", pc, ph, dc, dh
    end
    if ps > ds then return ante + ante * K.AntePays(pc, ph) + call * 2, "win", pc, ph, dc, dh end
    if ps == ds then return ante + call, "tie", pc, ph, dc, dh end
    return 0, "lose", pc, ph, dc, dh
end

---------------------------------------------------------------------------
-- Baccarat (punto banco). Two hands are dealt, Player and Banker, by fixed
-- rules: nobody makes a choice after the bet. An ace counts 1, a ten or a
-- picture card counts 0, and only the last digit of a hand's total matters.
-- The casino's usual game takes 5% of a Banker win and nothing from a Player
-- win. This house takes more: 5% of a Player win and 10% of a Banker win.
-- Measured exactly by K.BacOdds (every hand, each card dealt fresh):
--   Player wins 44.6147%, Banker wins 45.8428%, tie 9.5426%
--   house edge: Player bet 3.459%, Banker bet 3.356%, Tie bet (8 to 1) 14.117%
--   (the casino's usual cuts would give 1.228% and 1.064%)
-- Run tools/baccarat_odds.lua to print these again.
---------------------------------------------------------------------------
K.BAC_CUT = { Player = 5, Banker = 10 }      -- the house's cut of a win, in percent
K.BAC_TIE_PAYS = 8                           -- a Tie bet pays 8 to 1

function K.BacValue(card)
    if card.r == 14 then return 1 end
    return card.r >= 10 and 0 or card.r
end
function K.BacTotal(cards)
    local t = 0
    for _, c in ipairs(cards) do t = t + K.BacValue(c) end
    return t % 10
end
-- The Player hand takes a third card on 0 to 5.
function K.BacPlayerDraws(total) return total <= 5 end
-- The Banker hand: third = the value of the Player's third card, or nil if the Player stood.
function K.BacBankerDraws(total, third)
    if third == nil then return total <= 5 end
    if total <= 2 then return true end
    if total == 3 then return third ~= 8 end
    if total == 4 then return third >= 2 and third <= 7 end
    if total == 5 then return third >= 4 and third <= 7 end
    if total == 6 then return third == 6 or third == 7 end
    return false
end
-- Deal a whole hand. draw() gives a card. -> player's cards, banker's cards
function K.BacDeal(draw)
    local p, b = { draw() }, { draw() }
    p[2], b[2] = draw(), draw()
    local pt, bt = K.BacTotal(p), K.BacTotal(b)
    if pt >= 8 or bt >= 8 then return p, b end          -- a natural 8 or 9: both hands stand
    local third
    if K.BacPlayerDraws(pt) then
        p[3] = draw()
        third = K.BacValue(p[3])
    end
    if K.BacBankerDraws(bt, third) then b[#b + 1] = draw() end
    return p, b
end
function K.BacWinner(p, b)
    local pt, bt = K.BacTotal(p), K.BacTotal(b)
    return pt > bt and "Player" or bt > pt and "Banker" or "Tie"
end
-- What comes back on a stake. bet = "Player", "Banker" or "Tie".
function K.BacBack(bet, stake, winner)
    if bet == "Tie" then return winner == "Tie" and stake * (K.BAC_TIE_PAYS + 1) or 0 end
    if winner == "Tie" then return stake end            -- a tie returns Player and Banker bets
    if winner ~= bet then return 0 end
    return stake + math.floor(stake * (100 - K.BAC_CUT[bet]) / 100)
end
-- The exact chances, by going through every hand. -> { Player, Banker, Tie } and the house edge on each bet.
function K.BacOdds()
    local chance = { [0] = 4 / 13 }
    for v = 1, 9 do chance[v] = 1 / 13 end
    local won = { Player = 0, Banker = 0, Tie = 0 }
    local function done(pt, bt, p)
        local k = pt > bt and "Player" or bt > pt and "Banker" or "Tie"
        won[k] = won[k] + p
    end
    for a = 0, 9 do for b = 0, 9 do for c = 0, 9 do for d = 0, 9 do
        local p = chance[a] * chance[b] * chance[c] * chance[d]
        local pt, bt = (a + b) % 10, (c + d) % 10
        if pt >= 8 or bt >= 8 then
            done(pt, bt, p)
        elseif K.BacPlayerDraws(pt) then
            for e = 0, 9 do
                local pe, pt2 = p * chance[e], (pt + e) % 10
                if K.BacBankerDraws(bt, e) then
                    for f = 0, 9 do done(pt2, (bt + f) % 10, pe * chance[f]) end
                else
                    done(pt2, bt, pe)
                end
            end
        elseif K.BacBankerDraws(bt, nil) then
            for f = 0, 9 do done(pt, (bt + f) % 10, p * chance[f]) end
        else
            done(pt, bt, p)
        end
    end end end end
    local edge = {
        Player = won.Banker - won.Player * (100 - K.BAC_CUT.Player) / 100,
        Banker = won.Player - won.Banker * (100 - K.BAC_CUT.Banker) / 100,
        Tie = (1 - won.Tie) - won.Tie * K.BAC_TIE_PAYS,
    }
    return won, edge
end
