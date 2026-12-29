-- Measures Go Fish by playing it. One player of a chosen kind sits in seat 1
-- against the house, and this counts how often the player wins. Run from the
-- repo root:
--     texlua tools/gofish_sim.lua <player> <games> [seed]
-- players: random, most, memory. It runs the addon's own rules and the addon's
-- own house (Modules/GoFish.lua), not copies of them.
local ns = {}
assert(loadfile("Modules/GoFish.lua"))("BlindTiger", ns)
local F = ns.GoFish

local seed = tonumber(arg[3]) or 20261228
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

-- Ways to play seat 1. Each returns the rank to ask for.
local P = {}
function P.random(game)                                 -- asks for any rank it holds
    local asks = F.Asks(game, 1)
    return asks[rng(#asks)]
end
function P.most(game)                                   -- asks for the rank it holds most of, remembers nothing
    local best, bn, ties = nil, 0, 0
    for _, r in ipairs(F.Asks(game, 1)) do
        local n = F.Count(game.hands[1], r)
        if n > bn then best, bn, ties = r, n, 1
        elseif n == bn then ties = ties + 1; if rng(ties) == 1 then best = r end end
    end
    return best
end
function P.memory(game) return F.Pick(game, 1, rng) end -- plays exactly as the house does

local kind, games = arg[1] or "memory", tonumber(arg[2]) or 20000
local play = assert(P[kind], "player: random, most or memory")
local won, turns, cards = 0, 0, 0
for _ = 1, games do
    local game = F.Deal(shuffled(), rng(2))
    local guard = 0
    while not game.over do
        guard = guard + 1
        assert(guard < 2000, "a game that doesn't end")
        local seat = game.turn
        local rank = seat == 1 and play(game) or F.Pick(game, 2, rng)
        assert(F.Ask(game, seat, rank))
    end
    assert(#game.books[1] + #game.books[2] == 13 and #game.pond == 0 and #game.hands[1] + #game.hands[2] == 0)
    turns = turns + guard
    if game.winner == 1 then won = won + 1 end
end
local share = won / games
print(("%s: %d games, player won %.2f%%, %.1f asks a game, house edge %.2f%% at a cut of %d%%"):format(
    kind, games, share * 100, turns / games, (1 - share * (2 - F.CUT_PCT / 100)) * 100, F.CUT_PCT))
