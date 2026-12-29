# Blind Tiger

Made by **Kitch** for WoW Forever. Want to follow the addon? Join us on Discord: https://discord.gg/mh7M8EuCvy

**For guilds only.** Blind Tiger works inside one guild and shares only with its members. Its games use play chips among guildmates and are not for the public.

Guild management for **World of Warcraft: Forever**: DKP and loot, raid sign-ups, roster, professions and crafting orders, BiS check, warlock summons, recruiting and tickets. Free, open source, and no website or account needed.

> Blind Tiger is a fan-made addon. It is not made, endorsed, sponsored or supported by Blizzard Entertainment. World of Warcraft and Blizzard Entertainment are trademarks or registered trademarks of Blizzard Entertainment, Inc.

## What it does

- **Standings.** Every guild member's DKP balance, earned and spent, kept in sync across the guild.
- **Raid awards.** One click for the on-time and full-raid bonuses. Boss kills are awarded automatically when the raid leader is an Officer or above, with a "progression night" switch for the higher amount. Custom awards and deductions for named players.
- **Loot.** Fixed-price charging by tier (best-in-slot, major, minor, off spec). The raid list is sorted by DKP so the highest balance wins ties. Balances can't go below zero.
- **Decay.** The Guild Master runs a percentage decay on every positive balance.
- **Undo.** Officers can void their own last award or charge. Nothing is ever deleted; corrections are recorded.
- **Recruit tab** (Veteran, the fourth rank, and above). Three shared recruiting messages (Social, Raiding, Crafting) and a /who scan that lists players without a guild: your own zone, one of your faction's starting zones, or every zone for a level range up to 60. Each click is one search; a level band with too many players for one search is split into smaller ones automatically. Click a name to whisper that player the picked message, one whisper per click; right-click opens a whisper to type your own. Nothing is searched or whispered without a click. When someone replies "inv", their name is listed exactly as the game spells it; a click puts `/ginvite` and the name in a copy box, and you copy it and paste it into chat yourself, so special letters never have to be typed. (The game blocks an invite whose chat line an addon wrote.)

## Roster

Roster > Statics holds the guild's fixed 10-player raid teams, one per Team Captain: the captain adds members and sets who tanks, heals and deals damage, and everyone can see the teams. The Roster tab lists every member with rank, class, level, zone, join date and when they were last online. Its Classes view draws the guild by class as a pie chart; click a class to list only its members, and a Team Captain or above can whisper the online members of that one class with a single click. The guild log records joins, leaves, kicks, promotions and demotions, and who made the change when the game reports it. Each member shows their alts and rank history. Officers link and unlink alts by name. Changes are written to the same synced log as DKP, so every officer sees the same history. Tracking starts the first time a Team Captain or above runs Blind Tiger; join dates from before that aren't known.

Crafting orders stay inside the guild. Orders > New order lists every recipe the guild has shared, by profession, so you can order without finding a crafter first; Wanted orders show in To craft for every crafter who has shared that recipe. If you have the Auctionator addon, recipes and orders show an estimated material cost from its last auction scan (Blind Tiger never scans or buys anything itself). Press Order on any recipe in a crafter's list to ask that crafter, or Post as Wanted to ask any guild crafter who has shared the recipe. The crafter accepts with a promised turnaround (2, 8, 24 or 48 hours), marks it ready, and the member who asked confirms delivery; everyone sees the status. Orders travel only on the guild's addon channel, the one whisper goes to a guild member from the player's own click, and the item is handed over by the players themselves. At a mailbox, Blind Tiger lists the orders you have accepted and fills in the game's Send Mail form for one of them (the member who ordered, the item as the subject, a message, and the items from your bags); you check it and press Send, and the game takes the postage. Blind Tiger never sends mail on its own. Once the full amount is mailed the order reads In transit for the whole guild, and it is complete when the member who ordered confirms they have it.

PvP rank shows on the Roster as the game's own rank badge to the left of each name; hover a row for the rank's number and title. The guild roster doesn't carry PvP rank, so each player's addon reads their own and shares it when it changes. `/tiger pvp` does it on demand.

Loot history comes from the loot charges officers record in Raid & Loot. Select a member in the Roster and press Loot to see what they've received (linked alts count together), or open Raid & Loot > Loot history for the guild's loot night by night, visible to every member. Item names, icons and the stats tooltip are the game's own, looked up by item id; nothing is bundled or downloaded. Only loot charged through Blind Tiger with the item attached is listed.

The Professions tab lists the guild by profession: pick one on the left and see who has it on the right, with their skill level and a bar against their current cap. Only a player's own client can read their skills, so each player's addon reads them (two professions plus First Aid, Cooking and Fishing) and shares them with the guild when they change. Press Level to flip the order; filter by player name, online only, or alts. The profession icons are the game's own; none are bundled. If your own professions don't show, type `/tiger prof`.

Click a crafter to see the recipes they know. The game shows a character's recipes only to that character, and only while the profession window is open, so each player opens each profession once and Blind Tiger records and shares the list (recipe ids only; names come from each viewer's own game). Newly learned recipes are added the next time the window is open. `/tiger recipes` does it on demand.

Activity counts per player: a main is active if any of their alts was online, or they signed up for or attended a raid. The Officer tasks view lists cleanup candidates, Initiates who meet the guild's promotion rule, alts whose rank doesn't match their main, and new members to check for alts. Officers claim tasks and mark them done for everyone. WoW Forever doesn't let addons change ranks or remove members, so each task copies the command for an officer to run by hand.

## Summons

WoW Forever has no summoning stones, so a warlock's Ritual of Summoning is the only summon, and it needs the warlock plus two more group members to click the portal. The Summon tab lists the guild's online warlocks with how many guildmates are in each one's zone. Anyone can ask for a summon; warlocks with the addon are alerted. The warlock picks the request and presses one button to invite the asker and up to two guildmates from their zone, or calls for clickers. Every invite and message is a click by a player. A warlock who is in a group they don't lead can't invite, so the same click asks the group's leader to do it, with one whisper.

Warlocks also get a summon queue. Anyone types `123` in raid, party or guild chat, or whispers it to the warlock, and their name joins a small list on the warlock's screen. Clicking a name casts Ritual of Summoning on that player through the game's own secure button (one click, one cast); right-click targets them. Only guild members and people already in the warlock's group are listed. The warlock can change the keyword, and `/tiger summon` opens the list. Blind Tiger reads the keyword from chat the player already sees; it sends nothing in reply.

Warlocks of Team Captain rank and above also get two summon messages, sent only while they cast their own Ritual of Summoning: a whisper to the player being summoned, and, if the portal is still short of clickers a few seconds after it appears, one line in raid or party chat naming the group members standing nearby who aren't clicking. Both texts can be edited and each has an off switch (Messages, at the top of the summon queue).

## Raids and attendance

Team Captains and above schedule raids in the Raids tab, with presets for Barrow Deeps (10) and Hyjal Summit (20). Everyone signs up as Tank, Healer or DPS, or answers Maybe or Can't. Signing up asks for a spot: a Team Captain or above selects who gets one by clicking names in the sign-up list, up to the raid's size. Attendance is taken on every boss kill while a Team Captain or above leads the raid, or with one click. Standings shows each player's attendance over the last 10 raid nights, with alts counted for their main. Raids are scheduled in a US time zone or your PC's time, and everyone sees them in their own PC's time. Each raid is marked progression or farm, which sets the boss-kill DKP that night. New raids go on the in-game calendar when your rank allows it. Everyone who signs up gets reminders on their own screen 30 and 15 minutes before, and leaders can whisper the sign-ups with one click. Sign-ups and attendance sync through the guild like DKP, with no website needed.

## BiS Check and readiness

**Raid Caller.** The Call-outs tab holds a plan of call-outs for each boss, built by Team Captains and above from a list of common calls or their own words. Timed call-outs are spoken by each player's own text-to-speech voice, counted from the pull. WoW Forever hides boss health, stacks and casts from addons and blocks addon messages inside instances, so health, stack and phase call-outs are an on-screen checklist that a click reads aloud, and plans have to sync before the raid zones in. Each player can switch the voice and the overlay off.

**Buy materials.** The Mats button on a recipe opens a window that works out the materials for 1 to 20 crafts, less what is already in your bags and bank. At the auction house each material takes two clicks: Get price, then Buy at the total the auction house quoted. Blind Tiger never buys more than one material per click and never buys on its own. The "How does this work?" button in the window lists the steps.

**Upgrades for sale.** On the BiS Check tab, "Find upgrades for sale" scans the auction house for the items on your spec's pre-raid list that rank above what you own. It works for every class and spec. You set a gold range per item, and the window lists what is for sale with the cheapest buyout for each. One Buy click buys one item at the price on the button; Blind Tiger never bids and never buys on its own. Two boxes choose what is scanned, "BiS list" and "Usable gear". Usable gear covers what isn't on the list and needs the Pawn addon: Pawn's stat weights decide what is an upgrade. Column headings sort the list, and clicking a row shows the item in the auction window.

**Party.** A Party button in the title bar sends the raid a fun raid warning ("Take a drink!") from a sound board of lines the guild owns, and speaks it for raiders who have the addon. Only the raid leader and assists can press it. Team Captains edit the lines.

**Drink of the Night.** Whoever schedules a raid can give it a drink from a Nashville-flavoured menu, or type the guild's own. The drink and a Recipe button show on the raid's header in the Raids tab, and the Party window can announce it. Just for fun.

**Guild chips.** Donate gold to the guild bank with the "Donate for chips" button and get play chips one for one. An Officer's addon confirms each donation from the bank's money log. Chips are one-way: they never turn back into gold. They are for guild games and a leaderboard.

**The Casino.** Opened by the Casino button in the title bar. It holds the chips page (your chips, donating at the guild bank, the leaderboard) and the games. The ADMIN can also assign chips to a guild member from Settings; that is written to the guild's log. Play chips against the house, which is the guild: roulette on the American wheel (house edge 5.26%), a three-reel slot machine (7.34%), blackjack (2.14%) and Hold'em against the house (2.16%). The edges come from the rules and are checked by the tests. Chips never turn back into gold. The games play in pictures: a spinning wheel, rolling reels and playing cards dealt onto felt. Blackjack and Hold'em can also be played as a shared table: one guildmate hosts and deals, and up to five play their own hands against the same dealer cards. Tables use the guild's addon channel, so they don't run inside instances.

**Baccarat.** In the Casino's Card Room. Bet on the Player hand, the Banker hand or a tie; the cards are dealt by the game's fixed rules and the hand closer to 9 wins. The house takes 5% of a Player win and 10% of a Banker win, and a Tie bet pays 8 to 1, which gives the house 3.46%, 3.36% and 14.12% (`tools/baccarat_odds.lua` prints the exact figures).

**Seven of Clubs.** The Finnish card game Ristiseiska, in the Casino's Card Room, played as a match of 1, 3 or 5 rounds against two house seats. A suit opens with its 7, then the 6, then the 8, then runs out to the ace and the king; a player who can't lay a card takes the penalty Box. The seat with the most points pays its stake to the seat with the fewest, and the house keeps 20% of a win. Unlike the other games this one is a game of skill: the house counts cards and thinks each move through (never looking at your hand), so its edge depends on how you play. It was measured over thousands of test matches with `tools/sevens_sim.lua`, which runs the addon's own rules: about 7% against a player as strong as the house, about 2% in a one-round match against one who thinks four times as hard, and about 20%, 31% and 40% over one, three and five rounds against a careful player who doesn't count cards. These are samples of a few hundred to a few thousand matches each, good to a few points; the table is at the end of `Modules/Sevens.lua`.

**Go Fish.** You against the Dealer in the Card Room: seven cards each, the rest in the pond, and the most books of four wins the stake. A win pays the stake again less the house's 10%. Like Seven of Clubs it is a game of skill. The Dealer remembers what you ask for and never looks at your hand or the pond, so its edge depends on how you play. It was measured over 200,000 games per kind of player with `tools/gofish_sim.lua`, which runs the addon's own rules: 5.0% against a player who remembers as well as the Dealer, 24.3% against one who asks for the rank they hold most of and remembers nothing, and 27.8% against one who asks for any rank. The table is at the end of `Modules/GoFish.lua`.

**Raid Kit.** The Raid Kit tab lists the consumables each role is expected to bring and counts your bags and bank against it. A flask, elixirs, food and a weapon buff are counted to last the raid; potions and runes use the number your Team Captains set, doubled on progression nights. Anything a guildmate can craft can be ordered onto the Wanted board from the same row. Your kit count shows on raid sign-ups to Team Captains and above. At a ready check each player's addon reports its own flask, food, weapon buff and elixirs for the raid leader, and an Officer can charge DKP for a missing flask or food. Team Captains and above edit the rules and the lists. The game hides buffs in combat and gives addons no combat log, so nothing records each potion used.

Blind Tiger ships a pre-raid best-in-slot list for all 28 specs. For 24 specs the list is taken from that spec's WoW Forever class guide on Wowhead, written by a named guide author; the BiS Check tab shows the author and the date their guide was last updated. A guide's BiS picks score 100%, Great 75%, Good 50% and Option 25%, relative to the best pick in the slot (that scale is Blind Tiger's own; the guides give labels, not numbers). Fury Warrior, Retribution Paladin, Assassination Rogue and Discipline Priest had no readable guide list on November 23, 2026, so they keep the earlier auto-ranked list and the tab says so. The lists use Horde names for faction items and match the Alliance names too, and where a guide accepts more than one random suffix ("of Magic" or "of Shadow Wrath") either one counts. The rows copied from the guides and the build script are in `tools/bis`.

The BiS Check tab picks your list from your talents, sorts your slots by the biggest upgrade, says where to get each item, and suggests a step-up item. It reads only your own equipped items, bags and bank (open your bank once so banked items count). Your readiness score is the share of the list you own. It is shared with the guild as your spec and two percentages, and shown on raid sign-ups and the roster so leaders can see who is prepared. The score is reported by each player's own addon, so it is a guide for leaders, not proof.

There are no raid lists yet: the raid loot tables aren't published. Item matching is by name, so English clients only for now.

## Builds

A leveling talent order for every class and spec: 27 in all, one point a level from 10 to 60. The tab opens on the class you are playing and marks off the talents you already have, names the next point, and says where any waiting points should go. It only shows the order; you spend the points in the game's talent window. If the game's talent list has no talent an order names, or you have points the order never takes, it says so.

The orders are talent names, levels and ranks from classicwowforever.com (https://classicwowforever.com/talents/), which licenses its guides and data under CC BY 4.0. Each order shows the game build and date the site checked it against. The site's explanations are not copied. The rows and the build script, which refuses an order that doesn't add up to 51 points and the stated split, are in `tools/builds`.

## Reserve loot (instead of DKP)

A guild runs one loot system. In Settings the Guild Master ticks **DKP** or **Reserve**, and every member's Blind Tiger follows it once it syncs: under Reserve the Standings and Raid & Loot tabs are hidden and a Reserves tab appears, with the reserve list, the loot history and the +1 balances behind one button.

Each raider has one role, picked once on Raids or Raid Kit from the roles their class can play. The sign-up, the Raid Kit list, the kit check and the Reserves loot filter all follow it. Switching deletes nothing.

Under Reserve, anyone signs up for a raid and a Team Captain or above selects who goes, as before. Each selected raider then opens Reserves and clicks an item on that raid's loot list. That opens the item card beside the window: the item's icon, the game's own tooltip with every stat, your character wearing it, who has reserved it, and the Reserve, Reserve x2 and Unreserve buttons. Each raider has two reserves in all: two different items, or a double on one item for two rolls, which uses both. Every guild member sees every pick. A raid leader can hold an item out (a hard reserve); nobody has to use that.

Before the raid goes in, the raid leader presses **Lock reserves**. The lock carries the whole list inside one record, so every raider holds the same copy inside the raid, where the game stops addons talking to each other. A raider whose ready check that day showed less than the full kit (a flask, food, every elixir on their role's kit list, and a weapon buff where the list has one) loses their second pick at the lock, and the raid leader can take a second pick by hand after it.

Progression nights pay a +1. A raider earns one +1 reserve for each progression night they attend while the guild is on Reserve (tick Progression night when scheduling, and take attendance that night; boss kills do it while you lead). A +1 is an extra pick on a later raid, on top of the two, placed from the item card and used up when that raid's list is locked. A raider caught without a full kit pays with a +1 if they have one, and keeps both picks; only a raider with no +1 loses their second pick. Raid & Loot lists everyone's +1 balance.

The loot list has a role filter: Tank, Melee DPS, Ranged DPS, Caster (Balance Druid, Mage, Warlock, Shadow Priest, Elemental Shaman) and Healer. Each item is tagged ahead of time from the main stats listed on ConquestCapped's WoW Forever raid loot pages; the rules, the stats they were read from and the hand corrections are in `tools/loot` (`tag.py`, `tags.tsv`). Items for everyone, or with no published stats, show under every role.

Rolls are called by the raid leader out loud, on Discord or in raid chat. Blind Tiger does not read rolls, roll for anyone or hand out loot. The raid leader gives the item out in the game. Blind Tiger reads the game's own "receives loot" chat line for items on the raid's list and offers each one to record with a click (Reserve, Need, Greed, Bank or Skip); the leader can also click the winner in the reserve list, or type an item and a name. A winner is out of line if the same item drops again, and their other pick still stands. Every record goes to the loot history.

The loot lists (Hyjal Summit, Barrow Deeps, Onyxia's Lair: 388 items by boss) are item names, slots, bosses and item numbers as listed in Method's "All WoW Forever Phase 1 Raid Loot" guide, updated December 19, 2026. They are facts copied from that page, with no text, art or game files; the rows and the build script are in `tools/loot`. Icons, stats and the try-on preview are not stored: Blind Tiger asks the game for them by item number when it shows them, as the game's own tooltips do. Blizzard changes loot between patches, so an item missing from the list can still be recorded by typing its name.

## Default DKP values

The defaults follow a published example setup (Raidium, "How to Build a Fair DKP System"). Your Guild Master should set your own values in the Settings tab.

| Setting | Default |
| --- | --- |
| On-time bonus | 10 |
| Full-raid bonus | 10 |
| Boss kill (farm / progression) | 5 / 15 |
| Decay | 15% |
| Prices: best-in-slot / major / minor / off spec | 100 / 60 / 30 / 10 |

## Who can do what

| Role | In-game rank | Can |
| --- | --- | --- |
| Guild Master | Rank 1 (top) | Everything below, plus settings and decay |
| Officer | Rank 2 | Award, charge, undo, link alts, edit recruiting messages |
| Team Captain | Rank 3 | Schedule raids and select sign-ups, read and work tickets |
| Veteran | Rank 4 | Use the Recruit tab |
| Member, Initiate | Ranks 5-6 | View standings, sign up for raids, send tickets and see their own |

Every client checks every record against the guild roster before accepting it, so editing your own copy of the addon can't grant you anything in anyone else's game. The addon's developer has a support role, listed in `Core/RBAC.lua`.

## Fair play

Blind Tiger never plays the game for you. It does not automate combat, movement, targeting or spells. Every /who search, whisper and guild invite starts from your own click (the one exception is the summon messages, below, which follow a warlock's own Ritual of Summoning cast and can be switched off): WoW Forever does not allow addons or macros to send guild invites at all, so you invite through Blizzard's own right-click menu.

## Tickets

Any member can report a problem with a player from the Tickets tab: what kind of problem, who it is about, and what happened. Team Captains and above work the reports from a queue: take it, add notes, resolve it with an outcome. The reporter sees the status of their own tickets, never the staff notes.

Tickets are not part of the guild's shared log. They are sent by addon whisper only to Team Captains and above, who keep each other's copies in step the same way, so no other member's game holds a copy. A ticket about a Team Captain or above is never sent to that person. Tickets stay in the saved data of the staff members' own game clients and go nowhere else. They are the guild's own follow-up and don't replace reporting a player to Blizzard.

## Privacy

Blind Tiger sends **no data outside the game**. It has no website, server or database, and it collects no IP addresses, usage statistics or personal information. Guild records (DKP, loot reserves and loot history, raid sign-ups, roster history, summon requests, and each player's own readiness score, profession levels, known recipes and PvP rank) are shared only with your guildmates over World of Warcraft's addon message channel, and saved on your computer in `WTF\Account\<account>\SavedVariables\BlindTiger.lua`. Delete that file to remove the addon's data.

## Commands

- `/tiger` opens the window (also in the addon compartment menu).
- The round tiger on the minimap does the same: click to open, right-click for the Casino, drag to move it. `/tiger minimap` hides it or brings it back.
- `/tiger casino` opens the Casino, as does the Casino button in the title bar.
- `/tiger whoami` shows your character ID and role.
- `/tiger mock on` starts a solo test mode with 19 fake guildmates. Try `/tiger mock boss`, `/tiger mock award` and `/tiger mock forge`, then `/tiger mock off`. Mock data never leaves your client.
- `/tiger status` shows sync details.

## Tests

`lua tests/run.lua` checks the rules (DKP math, permissions, sync safety). `lua tests/smoke.lua` loads the whole addon into a stand-in for the game client, runs three players in one guild, syncs them over a simulated addon channel, opens every tab and presses every button. Both run on every release.

## Credits and licenses

Made by Kitch. All code is original to Blind Tiger and released under the MIT License (see LICENSE). The leveling talent orders on the Builds tab are data from classicwowforever.com, used under CC BY 4.0 (https://creativecommons.org/licenses/by/4.0/) with only names, levels and ranks taken. It bundles no third-party libraries, images, sounds or game files. The logo is the author's own, and the games art (cards, wheel, reels, felt, chips) is drawn by `tools/art.py`, with letters and suit marks set in the freely licensed DejaVu fonts; window frames and icons are the game's own built-in UI textures, referenced by path.
