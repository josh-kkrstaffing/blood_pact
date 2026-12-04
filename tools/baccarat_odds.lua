-- Prints baccarat's exact chances and the house's edge under this addon's rules.
-- Run from the repo root: texlua tools/baccarat_odds.lua
local ns = {}
local chunk = assert(loadfile("Modules/Cards.lua"))
chunk("BlindTiger", ns)
local K = ns.Cards
local won, edge = K.BacOdds()
print(("Player wins %.4f%%   Banker wins %.4f%%   tie %.4f%%"):format(won.Player * 100, won.Banker * 100, won.Tie * 100))
print(("House edge: Player bet %.3f%% (cut %d%%)   Banker bet %.3f%% (cut %d%%)   Tie bet %.3f%% (pays %d to 1)"):format(
    edge.Player * 100, K.BAC_CUT.Player, edge.Banker * 100, K.BAC_CUT.Banker, edge.Tie * 100, K.BAC_TIE_PAYS))
local usual = { Player = won.Banker - won.Player, Banker = won.Player - won.Banker * 0.95 }
print(("With a casino's usual cuts (0%% and 5%%): Player bet %.3f%%   Banker bet %.3f%%"):format(usual.Player * 100, usual.Banker * 100))
