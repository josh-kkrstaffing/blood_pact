# Leveling talent orders for the Builds tab

Source: classicwowforever.com, the "talent order, level by level" table on each spec's talent page
(https://classicwowforever.com/talents/), read 2026-12-21. Four specs (Assassination Rogue, Destruction
Warlock, Balance Druid, Survival Hunter) were read from the same site's leveling guide for that spec, which
lists the same one-point-a-level order. The site's footer licenses its guides, data and images CC BY 4.0
(reuse with credit and a link): https://creativecommons.org/licenses/by/4.0/

- `classicwowforever_2026-12-21.txt`: for each class, its three trees with every talent and top rank, then one
  order per spec: the page it came from, the game build and date the site checked it against, and one row per
  step (levels, talent, rank reached). The site's explanation of each pick is not copied.
- `build.py`: writes `Modules/BuildData.lua`. Run `python3 tools/builds/build.py` from the repo root. It stops
  if an order does not add up: levels 10 to 60 each covered once, every rank following from the points spent,
  no talent past its top rank, and the points per tree equal to the split the site gives.

27 orders, 51 points each. All but one were checked by the site against game build 1.60.1.71542; Destruction
Warlock against 1.60.1.71427. Blizzard changes talents between patches, so the tab compares the order with
the game's own talent list and says when a talent is missing.

Changes from the source: none to the orders. Tree membership comes from the site's class talent pages.
