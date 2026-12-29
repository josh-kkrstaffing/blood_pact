# BiS research for all specs (started 2026-11-19, for Blood Pact 0.7.0)
User ask: pre-raid + raid BiS for all specs from multiple sites, per-player score, score shown on raid sign-ups.
Method (decided earlier, don't re-ask): each guide's top pick = 2 pts, each alternative = 1; BiS = most points;
ties -> ForeverSpec order; score = points / BiS points. Guild is Horde: use Horde versions.
Specs: classic 27 + Feral split (cat/bear) = 28. Skip "Shockadin".
Sources used for every spec (3): FrostyBoost all-spec page (fb), ForeverSpec per spec (fs), ConquestCapped per spec (cc).
Raw data: raw/<class>.txt, lines verbatim from fetches under headers "@site|Class|Spec".
Raid BiS: Blizzard hasn't published raid loot tables (timesaver.gg, ~Nov 4); raids open Dec 9. Wowhead has raid BiS
pages (from beta files) but WebFetch can't read item names (JS). ConquestCapped raid sections are near-empty.
URL patterns that fetch: foreverspec.com/pre-raid-bis/<class>/<spec>/ ; conquestcapped.com/guides/wow-forever/wow-forever-<spec>-<class>-bis/
FrostyBoost: https://frostyboost.com/blog/guides/wow-forever-bis-list (153k chars; offset 100000 for the tail)
Progress: see raw/ files present.
Findings so far: Wowhead raid BiS pages are EMPTY placeholders ("will be filled in once more items are discovered at max level").
=> No raid BiS published anywhere readable. Ship raid lists empty + say so.
ConquestCapped: only URLs from search results fetch (fury-warrior done; hunter overview, discipline-priest, holy-paladin, subtlety-rogue known).
  mythicsim / wowtbc guessed URLs are blocked. So every spec gets fb + fs; cc where a URL is known.
Done raw: warrior (fb x3, fs x3, cc fury), paladin (fb x3, fs x3), hunter (fb x3, fs x3).
Done raw also: rogue (fb,fs x3), priest (fb,fs x3), shaman (fb x3), mage arcane (fb).
Done raw also: mage (fb,fs x3), shaman fs x3, warlock affliction fb, druid fb x4.
RAW COMPLETE for all 28 specs (fb + fs; cc for fury warrior, disc priest, holy paladin, sub rogue, hunters). ForeverSpec has no bear list (Feral Bear = fb only).
Horde twins: Theramore <shoulder> = Darkspear <shoulder>; Theramore Gloves/Gauntlets = Raider Gloves/Gauntlets; Sentinel's = Outrider's; Highlander's = Defiler's; Cloak of the Honor Guard = Deathguard's Cloak; Stormpike Insignia = Frostwolf Insignia. Items marked (A) with no Horde twin are dropped.
NEXT: write rank.py -> BiSData.lua + sheet; then addon score + Raids column; fix screenshot layout (prog checkbox label overflow, scrollbar look).
Warlock Demonology + Destruction: keep the earlier 6-7 guide rankings (work/demo.py DATA; Destro = sheet tab "Ranked: Destro Lock").
Note: fs sources were edited to Horde (Darkspear Raiders / Warsong / Frostwolf / Defilers) where the page gave the Alliance faction.

# 2026-11-23 rebuild (Blood Pact 1.4.0): Wowhead guides replace the generator sites
Why: guild feedback that the lists were auto-generated slop (FrostyBoost / ForeverSpec / ConquestCapped rank by stat weights).
Source now: Wowhead WoW Forever class guides, one named author per spec. URL pattern
  https://www.wowhead.com/forever/guide/classes/<class>/<spec>/bis-gear  (feral: bis-gear-dps, bis-gear-tank).
  WebFetch reads them, but only after the URL has shown up in a WebSearch result. Warlock pages are ~200k chars (3 offsets).
Icy Veins WoW Forever gear pages: mostly empty slots on Nov 23, not used.
Files: wowhead.txt (rows as copied), build.py (writes Modules/BiSData.lua), legacy/ (old lists kept for 4 specs).
rank.py + raw/ + presets.json are the OLD pipeline; kept for history, no longer run.
No list readable for: Fury Warrior (fetch returned an old placeholder copy; a search snippet shows the page now has a list
  by Babyhoof: retry), Retribution Paladin, Assassination Rogue, Discipline Priest (pages only have tier set overviews).
Score rule is ours: BiS 1 / Great 0.75 / Good 0.5 / Option 0.25, divided by the slot's best label.
Edits made while copying: raid drops and PvP rank gear dropped; Horde name first with =Alliance name; rep sources list both
  factions; Shadow Priest "Master's X" / "Tearfall Bracers" / "Emperor's Seal" given "of Shadow Wrath" (page prints no suffix);
  Demonology "of {Magic,Shadow Wrath}" where the page accepts both builds; Demonology head rows 2-3 come from the page's prose;
  Holy Priest and Balance "A / B" ring and trinket rows split into two rows; Feral Cat slots below Back come from the page's
  overview table (its ranked tables there were empty); Paladin "Sentinel's Lamellar Legguards" Horde name is a guess by pattern.
Not checked in game: that these item names match the live client exactly.

# 2026-12-17 rebuild (Blind Tiger 2.12.0): rerun of all 28 Wowhead guides after the raids opened (Dec 9)
Source files: dec/CLASS_Spec.txt, one per spec (AUTHOR/UPDATED header, then Slot|Label|Item|Source). build.py reads dec/.
The guides now rank raid drops and pre-raid gear in one table. build.py sorts each row by its source:
  raid = Hyjal Summit / Barrow Deeps / Onyxia bosses, "Raid drop/token (unconfirmed)", "Unknown", Hyjal/Barrow trash,
         legendary questline. The Watchers rep (Barrow Deeps) goes to the raid list only but doesn't by itself make one.
  slots (pre-raid list, readiness score) = every other row. Labels "Pre-raid BiS" / "Pre-BiS" / "Pre-raid Technical"
         score 1 there, "Realistic" / "Budget" 0.75.
  raid list = all rows; a row whose only label is a pre-raid one scores as Good (0.5).
Thin pre-raid slots (under 3 rows, rings/trinkets under 4) are backed up from wowhead.txt (the Nov 23 read), at half
  weight, never with an item the new page lists in that slot. wowhead.txt is kept for that reason only.
13 specs have a raid list; Hunters, Rogues, Demonology (page last updated Dec 1), Prot/Ret Paladin, Disc Priest,
  Resto Shaman, Fire/Frost Mage and Feral Bear/Cat guides had no raid picks on Dec 17.
Edits while copying: Horde name first (=Alliance name); "Level 50+ greens of the Tiger" rows (Feral Cat) dropped, not a
  real item name; PvP rank rows dropped; Shadow Priest / Affliction random-suffix items named "of Shadow Wrath";
  Demonology "of {Magic,Shadow Wrath}" (page lists both, Magic first); Bear "Slaghide Gauntlets"/"Atal'ai Spaulders" accept
  the six suffixes the page names; raid boss sources prefixed with the raid name by build.py.
Fury: the Onyxia Tooth Pendant quest needs the Head of Onyxia, so it is a raid row.
legacy/ removed: all four specs that used it (Fury, Ret, Assassination, Disc) now have readable guide pages.

# 2026-12-23 (Blind Tiger 2.19.2): Affliction Warlock reread
Wowhead guide by Zephan, updated 2026-12-22 (page read in three parts, offsets 0 / 100000 / 200000). Pre-raid labels are the
same items as on Dec 16. Added the ranked rows that are new on the page; unranked rows and PvP rank rows are left out as before.
The page gives simulated DPS for its Raid BiS set (1,099) and the Demonheart set (1,057); it lists no pre-raid set figure
that could be tied to a set, so none is recorded here.
Crafted Demonheart pieces stay on the raid list: the patterns are sold in Mount Hyjal, but every one needs Malleable Essence
of Nature, which only comes from disenchanting Hyjal Summit / Barrow Deeps loot.
Boss names kept as the addon's raid loot data has them (The Wild King for King's Covenant and Bracers of the Unmade King,
where the page now says Valdrus Blackthorne). Tempestwing Circlet stays first in Head: it carries the page's Raid BiS tag.
build.py: a label part "BiS vs X" / "BiS in X" no longer counts as BiS (it was scoring situational picks as 1). Changes
rows for Affliction, Destruction Warlock and Protection Paladin only.

# 2026-12-29 (Blind Tiger 2.20.2): Headmaster's Charge, a guild pick
Affliction Warlock, Two-hand: "Pre-raid BiS (guild pick)|Headmaster's Charge|Darkmaster Gandling (Scholomance)". Added at the
guild master's request as a 100% pre-raid item. It is not a row of the Wowhead guide; the "(guild pick)" part of the label
shows as the row's note so nobody takes it for the guide's ranking. If the guide file is reread, keep this row.
