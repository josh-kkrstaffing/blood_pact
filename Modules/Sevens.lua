-- Blind Tiger: Seven of Clubs. The rules of the Finnish card game Ristiseiska,
-- with the penalty Box as a Finnish table plays it. No game calls in here, so
-- the tests and the edge measurement (tools/sevens_sim.lua) run the same code
-- the Casino does.
--
-- Three seats share the whole deck. Each suit grows outward from its seven:
-- the seven first, then the six, then the eight, then down to the ace and up
-- to the king. You must lay a card if you can. If you can't, you take the Box
-- and keep it until someone else can't play. Laying an ace or a king lets you
-- lay one more card. The round ends when a seat lays its last card: each seat
-- scores a point a card left in hand, and whoever holds the Box scores 15 more.
-- A match is 1, 3 or 5 rounds. The seat with the most points loses its stake
-- to the seat with the fewest; the seat in the middle is safe.
--
-- A card is { r = 2..14, s = 1..4 } as everywhere in the Casino (14 is the ace,
-- suit 4 is clubs). Here the ace is low: V.Pos gives its place, 1 to 13.
local _, ns = ...
local V = {}
ns.Sevens = V

V.SEATS = 3               -- you are seat 1; the house holds seats 2 and 3
V.NAMES = { "You", "The Dealer", "The Pit Boss" }
V.BOX_POINTS = 15
V.CLUBS = 4
V.ROUNDS = { 1, 3, 5 }    -- the match lengths on offer

V.THINK = 48              -- how many times the house deals out the cards it can't see (0: rule of thumb only)
-- The house keeps this share of what you win. It is set from measured play: the
-- numbers, and how they were found, are at the end of this file.
V.CUT_PCT = 20

function V.Pos(card) return card.r == 14 and 1 or card.r end

-- Hands are kept in table order: clubs, diamonds, hearts, spades, ace to king.
local function before(a, b)
    if a.s ~= b.s then return a.s > b.s end
    return V.Pos(a) < V.Pos(b)
end
function V.Sort(hand) table.sort(hand, before) end

-- Deal the whole deck round the table, starting with the seat named. With three
-- seats that seat gets 18 cards and the others 17. -> a round
function V.Deal(deck, first)
    local round = { hands = {}, lo = {}, hi = {}, laid = 0 }
    for i = 1, V.SEATS do round.hands[i] = {} end
    local seat = first
    for _, c in ipairs(deck) do
        local hand = round.hands[seat]
        hand[#hand + 1] = c
        if c.r == 7 and c.s == V.CLUBS then round.turn = seat end      -- the seven of clubs leads
        seat = seat % V.SEATS + 1
    end
    for _, hand in ipairs(round.hands) do V.Sort(hand) end
    return round
end

-- May this card be laid on the table as it stands?
function V.CanLay(round, card)
    local s, p = card.s, V.Pos(card)
    if round.laid == 0 then return p == 7 and s == V.CLUBS end
    local lo, hi = round.lo[s], round.hi[s]
    if not lo then return p == 7 end              -- a suit starts with its seven
    if lo == 7 then return p == 6 end             -- then the six
    if hi == 7 then return p == 8 end             -- then the eight
    return p == lo - 1 or p == hi + 1             -- then outward, both ways
end

-- The cards a seat could lay right now. -> list (empty when it can't play)
function V.Plays(round, seat)
    local out = {}
    for _, c in ipairs(round.hands[seat]) do
        if V.CanLay(round, c) then out[#out + 1] = c end
    end
    return out
end

local function nextSeat(seat) return seat % V.SEATS + 1 end

-- Lay a card. An ace or king keeps the turn if the seat has another card to lay.
function V.Lay(round, seat, card)
    if round.over then return nil, "The round is over." end
    if round.turn ~= seat then return nil, "It isn't that seat's turn." end
    local hand, at = round.hands[seat], nil
    for i, c in ipairs(hand) do if c == card then at = i end end
    if not at then return nil, "That card isn't in the hand." end
    if not V.CanLay(round, card) then return nil, "That card can't be laid yet." end
    table.remove(hand, at)
    local s, p = card.s, V.Pos(card)
    if not round.lo[s] then
        round.lo[s], round.hi[s] = 7, 7
    elseif p < round.lo[s] then
        round.lo[s] = p
    else
        round.hi[s] = p
    end
    round.laid = round.laid + 1
    round.last = { seat = seat, card = card }
    round.bonus = false
    if #hand == 0 then
        round.over, round.out = true, seat
    elseif (p == 1 or p == 13) and #V.Plays(round, seat) > 0 then
        round.bonus = true                        -- an ace or a king: one more card, if you like
    else
        round.turn = nextSeat(seat)
    end
    return true
end

-- Nothing to lay: take the Box, from the table or from whoever is holding it.
function V.TakeBox(round, seat)
    if round.over then return nil, "The round is over." end
    if round.turn ~= seat then return nil, "It isn't that seat's turn." end
    if round.bonus then return nil, "You have laid a card this turn." end
    if #V.Plays(round, seat) > 0 then return nil, "You have a card you can lay, so you must lay one." end
    round.box = seat
    round.last = { seat = seat, box = true }
    round.turn = nextSeat(seat)
    return true
end

-- After an ace or a king, choose not to lay the extra card.
function V.EndBonus(round, seat)
    if round.over or round.turn ~= seat or not round.bonus then return nil, "There is no extra card to pass up." end
    round.bonus = false
    round.turn = nextSeat(seat)
    return true
end

-- Penalty points for a finished round. -> { seat 1, seat 2, seat 3 }
function V.Score(round)
    local out = {}
    for seat = 1, V.SEATS do
        out[seat] = #round.hands[seat] + (round.box == seat and V.BOX_POINTS or 0)
    end
    return out
end

---------------------------------------------------------------------------
-- The rule of thumb. A sound way to play a hand looking at nothing but the
-- hand itself:
--   lay the card with the most of your own cards waiting behind it;
--   on a tie, the card nearest an ace or a king;
--   after an ace or a king, always lay the extra card.
-- The house uses it to play deals out in its head (below), and on its own it
-- is how a careful player who doesn't count cards would play.
---------------------------------------------------------------------------
-- How many of the hand's other cards can only come out after this one.
function V.Waiting(hand, card)
    local s, p, n = card.s, V.Pos(card), 0
    for _, c in ipairs(hand) do
        if c ~= card and c.s == s then
            local q = V.Pos(c)
            if (p >= 6 and p <= 8) or (p < 6 and q < p) or (p > 8 and q > p) then n = n + 1 end
        end
    end
    return n
end

function V.EndDistance(card)
    local p = V.Pos(card)
    return math.min(p - 1, 13 - p)
end

function V.SimplePick(round, seat)
    local hand, best, bw, bd = round.hands[seat], nil, -1, 99
    for _, c in ipairs(hand) do                   -- hands are sorted, so ties fall to table order
        if V.CanLay(round, c) then
            local w, d = V.Waiting(hand, c), V.EndDistance(c)
            if w > bw or (w == bw and d < bd) then best, bw, bd = c, w, d end
        end
    end
    return best
end

-- One step for a seat on the rule of thumb: lay, take the Box, or end the turn.
function V.SimpleStep(round, seat)
    local c = V.SimplePick(round, seat)
    if c then return V.Lay(round, seat, c) end
    if round.bonus then return V.EndBonus(round, seat) end
    return V.TakeBox(round, seat)
end

---------------------------------------------------------------------------
-- The match and the money. Three seats put up one stake each. At the end the
-- seat with the most points pays its stake to the seat with the fewest, and
-- the seat in the middle keeps its own. Seats level at the top share the loss,
-- seats level at the bottom share the win, and if all three are level nobody
-- pays. The house keeps V.CUT_PCT of whatever you win.
---------------------------------------------------------------------------
-- What a seat wins or loses, in stakes: 1, 1/2, 0, -1/2 or -1.
function V.Standing(totals, seat)
    local low = math.min(totals[1], totals[2], totals[3])
    local high = math.max(totals[1], totals[2], totals[3])
    if low == high then return 0 end
    local nLow, nHigh = 0, 0
    for i = 1, V.SEATS do
        if totals[i] == low then nLow = nLow + 1 end
        if totals[i] == high then nHigh = nHigh + 1 end
    end
    if totals[seat] == low then return 1 / nLow end
    if totals[seat] == high then return -1 / nHigh end
    return 0
end

-- Chips back to you for a stake. Rounded down, in the house's favour.
function V.Back(totals, stake)
    local s = V.Standing(totals, 1)
    if s > 0 then return stake + math.floor(stake * s * (100 - V.CUT_PCT) / 100) end
    return math.floor(stake * (1 + s))
end

---------------------------------------------------------------------------
-- How the house plays. It plays to win, the way a strong player who counts
-- cards does, and it works only from what any player at the table can see:
-- its own hand, the cards laid, and how many cards each seat holds.
--   For each card it could lay, it deals the cards it can't see at random
--   between the other two seats 48 times, plays every deal out on the rule
--   of thumb, and lays the card that did best on average.
-- It never looks at your hand, and the two house seats do not help each
-- other: each one is trying to beat both of the others.
---------------------------------------------------------------------------
function V.Copy(round)
    local c = { hands = {}, lo = {}, hi = {}, laid = round.laid, turn = round.turn, box = round.box,
        bonus = round.bonus, over = round.over, out = round.out }
    for i = 1, V.SEATS do
        local h = {}
        for k, x in ipairs(round.hands[i]) do h[k] = x end
        c.hands[i] = h
    end
    for s = 1, 4 do c.lo[s], c.hi[s] = round.lo[s], round.hi[s] end
    return c
end

-- Play a round out with every seat on the rule of thumb, a step at a time. -> points
function V.PlayOutBySteps(round)
    while not round.over do V.SimpleStep(round, round.turn) end
    return V.Score(round)
end

-- The same thing, written tight because the house runs it hundreds of times a
-- turn. The tests hold it to PlayOutBySteps card for card. -> points
function V.PlayOut(round)
    local hands, lo, hi = round.hands, round.lo, round.hi
    local turn, box, laid, bonus = round.turn, round.box, round.laid, round.bonus
    while true do
        local hand = hands[turn]
        local n = #hand
        local bi, bs, bp, bw, bd = 0, 0, 0, -1, 99
        for i = 1, n do
            local c = hand[i]
            local s, p = c.s, c.r
            if p == 14 then p = 1 end
            local l = lo[s]
            local ok
            if laid == 0 then ok = p == 7 and s == 4
            elseif not l then ok = p == 7
            elseif l == 7 then ok = p == 6
            elseif hi[s] == 7 then ok = p == 8
            else ok = p == l - 1 or p == hi[s] + 1 end
            if ok then
                local w = 0
                for k = 1, n do
                    local x = hand[k]
                    if k ~= i and x.s == s then
                        local q = x.r
                        if q == 14 then q = 1 end
                        if (p >= 6 and p <= 8) or (p < 6 and q < p) or (p > 8 and q > p) then w = w + 1 end
                    end
                end
                local d = p - 1
                if 13 - p < d then d = 13 - p end
                if w > bw or (w == bw and d < bd) then bi, bs, bp, bw, bd = i, s, p, w, d end
            end
        end
        if bi > 0 then
            table.remove(hand, bi)
            if not lo[bs] then lo[bs], hi[bs] = 7, 7 elseif bp < lo[bs] then lo[bs] = bp else hi[bs] = bp end
            laid = laid + 1
            if n == 1 then break end
            if bp == 1 or bp == 13 then
                bonus = true                      -- stay on this seat: it lays again if it can
            else
                bonus = false
                turn = turn % 3 + 1
            end
        else
            if bonus then bonus = false else box = turn end
            turn = turn % 3 + 1
        end
    end
    round.over, round.out, round.turn, round.box, round.laid, round.bonus = true, turn, turn, box, laid, false
    return V.Score(round)
end

-- How good a round's points are for a seat. In the last round of a match it is
-- what the seat would win or lose; before that, how far ahead of the others it is.
function V.Worth(totals, pts, seat, last)
    local after, others = {}, 0
    for i = 1, V.SEATS do
        after[i] = totals[i] + pts[i]
        if i ~= seat then others = others + after[i] end
    end
    local ahead = others / (V.SEATS - 1) - after[seat]
    if last then return V.Standing(after, seat) + ahead / 1000 end
    return ahead
end

-- The seat's choice: a card to lay, or false to pass up the extra card after an
-- ace or a king. Ask only when the seat has a card it can lay.
-- totals: the match points so far. last: is this the match's final round.
-- The thinking comes in three steps so the Casino can spread it over a few
-- frames: ThinkStart, ThinkMore (as often as wanted), ThinkBest.
function V.ThinkStart(round, seat, totals, last)
    local plays = V.Plays(round, seat)
    local st = { round = round, seat = seat, totals = totals, last = last, done = 0 }
    if V.THINK < 1 or (#plays == 1 and not round.bonus) then
        st.pick = V.SimplePick(round, seat)       -- one choice, or no thinking asked for
        return st
    end
    st.options, st.sum, st.pool = {}, {}, {}
    for i, c in ipairs(plays) do st.options[i] = c end
    if round.bonus then st.options[#st.options + 1] = false end
    for i = 1, #st.options do st.sum[i] = 0 end
    st.a, st.b = seat % V.SEATS + 1, (seat + 1) % V.SEATS + 1      -- the two seats whose cards it can't see
    for _, c in ipairs(round.hands[st.a]) do st.pool[#st.pool + 1] = c end
    for _, c in ipairs(round.hands[st.b]) do st.pool[#st.pool + 1] = c end
    V.Sort(st.pool)                               -- so the choice can't depend on who really holds what
    st.na = #round.hands[st.a]
    return st
end

-- Deal the unseen cards at random this many more times and play each deal out. rng(n) -> 1..n
function V.ThinkMore(st, deals, rng)
    if st.pick ~= nil then return end
    local pool, options, sum, seat = st.pool, st.options, st.sum, st.seat
    for _ = 1, deals do
        for i = #pool, 2, -1 do
            local j = rng(i)
            pool[i], pool[j] = pool[j], pool[i]
        end
        local base = V.Copy(st.round)
        local ha, hb = {}, {}
        for i, c in ipairs(pool) do
            if i <= st.na then ha[#ha + 1] = c else hb[#hb + 1] = c end
        end
        V.Sort(ha); V.Sort(hb)
        base.hands[st.a], base.hands[st.b] = ha, hb
        for i, c in ipairs(options) do
            local r = V.Copy(base)
            if c then V.Lay(r, seat, c) else V.EndBonus(r, seat) end
            sum[i] = sum[i] + V.Worth(st.totals, V.PlayOut(r), seat, st.last)
        end
        st.done = st.done + 1
    end
end

function V.ThinkBest(st)
    if st.pick ~= nil then return st.pick end
    local best, bv = 1, -math.huge
    for i = 1, #st.options do
        if st.sum[i] > bv then best, bv = i, st.sum[i] end
    end
    return st.options[best]
end

-- All three steps at once. deals: how many times to deal the unseen cards (V.THINK if not given).
function V.Think(round, seat, totals, last, rng, deals)
    deals = deals or V.THINK
    if deals < 1 then return V.SimplePick(round, seat) end
    local st = V.ThinkStart(round, seat, totals, last)
    V.ThinkMore(st, deals, rng)
    return V.ThinkBest(st)
end

---------------------------------------------------------------------------
-- The numbers. Unlike the Casino's other games, this one's edge can't be
-- worked out from the rules: it depends on how well the player plays. So it
-- was measured, by playing matches with tools/sevens_sim.lua, which runs this
-- file. One player of a given kind sat in seat 1 against the house as it is
-- above (V.THINK = 48). "won" and "lost" are stakes per match before the cut;
-- the house's edge with the cut is  lost - won * (100 - V.CUT_PCT) / 100.
--
--   player                       rounds  matches    won     lost   house edge
--   as strong as the house          1     2000    0.3405  0.3417      6.9%
--   thinks 4 times as hard          1     3000    0.3612  0.3095      2.1%
--   thinks 4 times as hard          3      600    0.3142  0.3142      6.3%
--   rule of thumb, no counting      1     2000    0.2998  0.4440     20.4%
--   rule of thumb, no counting      3      700    0.2386  0.5000     30.9%
--   rule of thumb, no counting      5      400    0.1762  0.5463     40.5%
--   lays any legal card             1     1500    0.1450  0.5150     39.9%
--
-- A player exactly as strong as the house wins as much as it loses before the
-- cut, because the three seats are then alike; its edge is the cut on what it
-- wins. These are samples: good to about 3 points in a hundred on the larger
-- runs and 6 to 8 on the smaller. At a cut of 15% the player thinking four
-- times as hard came out level with the house (0.2%, well inside the error),
-- so the cut is 20%. A longer match favours the stronger player, which is why
-- the rule-of-thumb player does worse over three and five rounds.
-- Change V.THINK, V.CUT_PCT or the rules and this table must be measured again.
