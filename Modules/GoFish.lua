-- Blind Tiger: Go Fish. The rules of the card game, you against the Dealer.
-- No game calls in here, so the tests and the edge measurement
-- (tools/gofish_sim.lua) run the same code the Casino does.
--
-- Seven cards each, the rest face down in the pond. On your turn you ask the
-- other seat for a rank you hold. If it has any, it hands over all of them and
-- you ask again. If not, "go fish": you draw the top card of the pond, and if
-- it is the rank you asked for you show it and ask again; otherwise the turn
-- passes. Four of a rank is a book and leaves the hand. A seat with no cards
-- draws one from the pond. When all thirteen books are made, the seat with
-- more books wins the stake. Thirteen books can't be split evenly, so there
-- is always a winner.
--
-- A card is { r = 2..14, s = 1..4 } as everywhere in the Casino (14 is the ace).
local _, ns = ...
local F = {}
ns.GoFish = F

F.SEATS = 2               -- you are seat 1; the Dealer is seat 2
F.NAMES = { "You", "The Dealer" }
F.HAND = 7                -- cards dealt to each seat
F.BOOKS = 13
-- The house keeps this share of what you win. It is set from measured play: the
-- numbers, and how they were found, are at the end of this file.
F.CUT_PCT = 10

local PLURAL = { [11] = "Jacks", [12] = "Queens", [13] = "Kings", [14] = "Aces" }
local SINGLE = { [11] = "Jack", [12] = "Queen", [13] = "King", [14] = "Ace" }
function F.Plural(r) return PLURAL[r] or (r .. "s") end
function F.Single(r) return SINGLE[r] or tostring(r) end

local function other(seat) return 3 - seat end

function F.Count(hand, r)
    local n = 0
    for _, c in ipairs(hand) do if c.r == r then n = n + 1 end end
    return n
end

local function before(a, b)
    if a.r ~= b.r then return a.r < b.r end
    return a.s < b.s
end
function F.Sort(hand) table.sort(hand, before) end

local function note(game, ev)
    local log = game.log
    log[#log + 1] = ev
    if #log > 40 then table.remove(log, 1) end
    game.last = ev
    return ev
end

-- Take every four of a kind out of a seat's hand. -> the ranks booked
local function book(game, seat)
    local hand, made = game.hands[seat], {}
    local count = {}
    for _, c in ipairs(hand) do count[c.r] = (count[c.r] or 0) + 1 end
    for r = 2, 14 do
        if count[r] == 4 then
            for i = #hand, 1, -1 do if hand[i].r == r then table.remove(hand, i) end end
            local books = game.books[seat]
            books[#books + 1] = r
            made[#made + 1] = r
            -- Everyone at the table sees a book laid down.
            game.seen[1][r], game.seen[2][r] = nil, nil
            game.none[1][r], game.none[2][r] = true, true
        end
    end
    return made
end

-- A card off the top of the pond into a seat's hand. shown: the table sees which card it is.
local function draw(game, seat, shown)
    local c = table.remove(game.pond)
    if not c then return nil end
    local hand = game.hands[seat]
    hand[#hand + 1] = c
    F.Sort(hand)
    if shown then
        game.seen[seat][c.r] = (game.seen[seat][c.r] or 0) + 1
        game.none[seat][c.r] = nil
    else
        game.none[seat] = {}          -- it could be any rank, so "has none of those" no longer holds
    end
    return c
end

-- After anything happens: end the game when the books are all made, give a card
-- to a seat that has none, and pass the turn by a seat that can't get one.
local function tidy(game)
    for _ = 1, 4 do
        if #game.books[1] + #game.books[2] >= F.BOOKS then
            game.over = true
            game.winner = #game.books[1] > #game.books[2] and 1 or 2
            return
        end
        local seat = game.turn
        if #game.hands[seat] > 0 then return end
        if #game.pond > 0 then
            draw(game, seat, false)
            note(game, { seat = seat, refill = true })
            return
        end
        if #game.hands[other(seat)] == 0 then       -- no cards anywhere: can't happen short of 13 books
            game.over = true
            game.winner = #game.books[1] > #game.books[2] and 1 or 2
            return
        end
        game.turn = other(seat)
    end
end

-- Deal seven cards each, one at a time starting with the seat named; the rest
-- is the pond. That seat asks first. -> a game
function F.Deal(deck, first)
    local game = { hands = { {}, {} }, pond = {}, books = { {}, {} }, turn = first, log = {},
        seen = { {}, {} },        -- seen[seat][rank]: cards of that rank the table knows the seat holds, at least
        none = { {}, {} } }       -- none[seat][rank]: the table knows the seat has none of that rank
    local seat = first
    for i, c in ipairs(deck) do
        if i <= F.HAND * 2 then
            local hand = game.hands[seat]
            hand[#hand + 1] = c
            seat = other(seat)
        else
            game.pond[#game.pond + 1] = c
        end
    end
    F.Sort(game.hands[1]); F.Sort(game.hands[2])
    book(game, 1); book(game, 2)
    tidy(game)
    return game
end

-- The ranks a seat may ask for: the ones it holds. -> list, low to high
function F.Asks(game, seat)
    local out, has = {}, {}
    for _, c in ipairs(game.hands[seat]) do
        if not has[c.r] then has[c.r] = true; out[#out + 1] = c.r end
    end
    return out
end

-- Ask the other seat for a rank. -> what happened, or nil and why.
--   { seat, rank, got = n }                       the other seat handed over n cards; ask again
--   { seat, rank, got = 0, drew = card, lucky }   go fish; lucky = drew the rank asked for, ask again
--   booked = { ranks }                            books this made
function F.Ask(game, seat, rank)
    if game.over then return nil, "The game is over." end
    if game.turn ~= seat then return nil, "It isn't that seat's turn." end
    local mine, theirs = game.hands[seat], game.hands[other(seat)]
    if F.Count(mine, rank) == 0 then return nil, "You can only ask for a rank you hold." end
    local ev = { seat = seat, rank = rank, got = 0 }
    game.seen[seat][rank] = math.max(game.seen[seat][rank] or 0, 1)       -- asking shows you hold one
    for i = #theirs, 1, -1 do
        if theirs[i].r == rank then
            mine[#mine + 1] = table.remove(theirs, i)
            ev.got = ev.got + 1
        end
    end
    game.seen[other(seat)][rank] = nil
    game.none[other(seat)][rank] = true
    if ev.got > 0 then
        F.Sort(mine)
        game.seen[seat][rank] = game.seen[seat][rank] + ev.got
        game.none[seat][rank] = nil
    else
        local c = table.remove(game.pond)
        if c then
            game.pond[#game.pond + 1] = c
            ev.lucky = c.r == rank
            ev.drew = draw(game, seat, ev.lucky)
        end
        if not ev.lucky then game.turn = other(seat) end
    end
    ev.booked = book(game, seat)
    note(game, ev)
    tidy(game)
    return ev
end

-- Chips back to you for a stake. Rounded down, in the house's favour.
function F.Back(game, stake)
    if game.over and game.winner == 1 then return stake + math.floor(stake * (100 - F.CUT_PCT) / 100) end
    return 0
end

---------------------------------------------------------------------------
-- How the house plays. It plays to win, the way a player with a good memory
-- does, and it works only from what any player at the table can see: its own
-- hand, what each seat has asked for, the cards handed over, and a card shown
-- when it was fished. It never looks at your hand or at the pond.
--   1. If it knows you hold a rank it also holds, it asks for that rank
--      (the one that finishes a book first, then the one it holds most of).
--   2. Otherwise it asks for the rank it holds most of, leaving out ranks it
--      knows you don't have, unless that is all it has.
-- Ties are settled by rng(n) -> 1..n.
---------------------------------------------------------------------------
function F.Pick(game, seat, rng)
    local mine, them = game.hands[seat], other(seat)
    local best, bv, ties = nil, -1, 0
    for _, r in ipairs(F.Asks(game, seat)) do
        local have, known = F.Count(mine, r), game.seen[them][r] or 0
        local v
        if known > 0 then
            v = 100 + (have + known >= 4 and 50 or 0) + have + known
        elseif game.none[them][r] then
            v = have * 0.01
        else
            v = 10 + have
        end
        if v > bv then
            best, bv, ties = r, v, 1
        elseif v == bv then
            ties = ties + 1
            if rng(ties) == 1 then best = r end
        end
    end
    return best
end

---------------------------------------------------------------------------
-- The numbers. Like Seven of Clubs, this game's edge can't be worked out from
-- the rules: it depends on how well the player plays. So it was measured, by
-- playing games with tools/gofish_sim.lua, which runs this file. One player of
-- a given kind sat in seat 1 against the house as it is above; who asks first
-- was drawn at random, as in the Casino. "won" is the share of games the player
-- won. The house's edge with the cut is  1 - won * (2 - F.CUT_PCT / 100).
--
--   player                                   games     won    house edge
--   plays as the house does (good memory)   200000   50.0%      5.0%
--   asks for the rank it holds most of      200000   39.9%     24.3%
--   asks for any rank it holds              200000   38.0%     27.8%
--
-- A player exactly as good as the house wins half the games, because the two
-- seats are then alike; its edge is the cut on what it wins. With 200,000
-- games each, "won" is good to about a quarter of a point in a hundred.
-- Change F.Pick, F.CUT_PCT or the rules and this table must be measured again.
---------------------------------------------------------------------------
