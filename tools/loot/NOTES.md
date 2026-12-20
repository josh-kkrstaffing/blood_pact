# Raid loot lists for the Reserve loot system

Source: Method, "All WoW Forever Phase 1 Raid Loot: Hyjal Summit, The Barrow Deeps and Onyxia's Lair",
updated 2026-12-19, read 2026-12-20.
https://www.method.gg/wow-forever/all-wow-forever-phase-1-raid-loot-hyjal-summit-the-barrow-deeps-and-onyxias-lair

- `method_2026-12-19.txt`: every loot table row on that page, in page order: item name and type, under its raid and boss.
- `ids.tsv`: one number per raid and item, kept for good. Reserves and loot records store the number, so never renumber; new items get the next number.
- `build.py`: writes `Modules/RaidLoot.lua`. Run `python3 tools/loot/build.py` from the repo root.

388 items: Barrow Deeps 125, Hyjal Summit 237, Onyxia's Lair 26. An item listed under several bosses (Undying Leaf) is one item with several bosses.

Things to know:
- The page was read once through a fetch tool, not copied by hand, and has not been checked against the game. Spot-check names in game.
- `method_item_numbers_2026-12-20.txt`: the game's item number for each name, from the item links on the same page (read 2026-12-20). All 388 names matched and no two share a number. They have not been checked in the game: a wrong number would show another item's icon and stats on the card.
- Some Barrow Deeps rows give only a slot or only an armor type (the last four bosses); they are kept as the page has them.
- GuildOrder's per-raid pages (Dec 11) list fewer items and differ on two bosses: they put Dreamless Sky Epaulets under Gharalis and Legplates of Mourning under Nythus. Method's later page is used. GuildOrder also lists Scale of Onyxia, which Method does not; it is not on the list (it can be recorded by typing its name).
- Blizzard's Dec 14 hotfix improved most raid gear. Whether any item names changed has not been checked. Rebuild when a newer page is out.
