-- Measures Seven of Clubs by playing it. One player of a chosen kind sits in
-- seat 1 against the two house seats, and this counts what the player wins and
-- loses per stake before the house's cut. Run from the repo root:
--     texlua tools/sevens_sim.lua <player> <matches> [rounds] [seed]
-- players: random, simple, equal, sharp, peek. It runs the addon's own rules
-- and the addon's own house (Modules/Sevens.lua), not copies of them.
local ns = {}
assert(loadfile("Modules/Sevens.lua"))("BlindTiger", ns)
local V = ns.Sevens

local seed = tonumber(arg[4]) or 20261128
local function rng(n)                     -- a small fixed generator, so a run can be repeated exactly
    seed = (seed * 1103515245 + 12345) % 2147483648
    return math.floor(seed / 2147483648 * n) + 1
end

local CARDS = {}
for s = 1, 4 do for r = 2, 14 do CARDS[#CARDS + 1] = { r = r, s = s } end end
local function shuffled()
    local d = {}
    for i, c in ipairs(CARDS) do d[i] = c end
    for i = #d, 2, -1 do local j = rng(i); d[i], d[j] = d[j], d[i] end
    return d
end

-- Ways to play seat 1. Each returns a card, or false to pass up an extra card.
local P = {}
function P.random(round)                                -- lays any legal card, without thought
    local plays = V.Plays(round, 1)
    return plays[rng(#plays)]
end
function P.simple(round) return V.SimplePick(round, 1) end                              -- the rule of thumb, no counting
function P.equal(round, totals, last) return V.Think(round, 1, totals, last, rng, V.THINK) end        -- plays exactly as the house does
function P.sharp(round, totals, last) return V.Think(round, 1, totals, last, rng, V.THINK * 4) end    -- thinks four times as hard
function P.peek(round, totals, last)                    -- can see the house's cards: no honest player can
    local plays = V.Plays(round, 1)
    if #plays == 1 and not round.bonus then return plays[1] end
    if round.bonus then plays[#plays + 1] = false end
    local best, bv = nil, -math.huge
    for _, c in ipairs(plays) do
        local r = V.Copy(round)
        if c then V.Lay(r, 1, c) else V.EndBonus(r, 1) end
        local v = V.Worth(totals, V.PlayOut(r), 1, last)
        if v > bv then best, bv = c, v end
    end
    return best
end

local function match(pick, rounds)
    local totals, stuck = { 0, 0, 0 }, 0
    for n = 1, rounds do
        local last = n == rounds
        local round = V.Deal(shuffled(), rng(3))
        while not round.over do
            local seat = round.turn
            if #V.Plays(round, seat) == 0 then
                if round.bonus then V.EndBonus(round, seat) else V.TakeBox(round, seat) end
            else
                local c
                if seat == 1 then c = pick(round, totals, last) else c = V.Think(round, seat, totals, last, rng) end
                if c then assert(V.Lay(round, seat, c)) else assert(V.EndBonus(round, seat)) end
            end
        end
        local pts = V.Score(round)
        for i = 1, 3 do totals[i] = totals[i] + pts[i] end
        if round.box == 1 then stuck = stuck + 1 end
    end
    return V.Standing(totals, 1), stuck
end

local name, want, only = arg[1] or "simple", tonumber(arg[2]) or 1000, tonumber(arg[3])
for _, rounds in ipairs(V.ROUNDS) do
    if not only or only == rounds then
        local won, lost, wins, losses, clean, t0 = 0, 0, 0, 0, 0, os.clock()
        for _ = 1, want do
            local s, stuck = match(P[name], rounds)
            if s > 0 then won = won + s; wins = wins + 1 elseif s < 0 then lost = lost - s; losses = losses + 1 end
            if stuck == 0 then clean = clean + 1 end
        end
        print(("%s rounds=%d matches=%d won=%.4f lost=%.4f first=%.2f%% last=%.2f%% nobox=%.2f%% secs=%.0f")
            :format(name, rounds, want, won / want, lost / want, 100 * wins / want, 100 * losses / want, 100 * clean / want, os.clock() - t0))
    end
end
