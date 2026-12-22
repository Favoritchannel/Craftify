# Changelog

All notable changes to this project are listed here. The format follows [Keep a Changelog](https://keepachangelog.com/).

## [2.2.4] — 2026-12-21

### Added
- **A reminder when your prices are old.** When the prices behind your route were checked more than a day ago, the Quest and Leveling pages say so on top: open the Auction House, press Check prices (or run Auctionator's Scan), and Craftify recalculates the route.
- **Back after a break? A cheaper route is offered.** You bought materials for a route, came back some hours or days later and checked prices again: Craftify now offers any route that saves more than switching costs, with [Show changes] and [Keep my plan]. Before, a route you had bought for was only questioned when a material doubled in price or another route cost half as much. Nothing changes without your click, and what you already hold counts against the switch.

### Changed
- **Each character keeps its own route mode.** The mode Craftify picks from a character's gold no longer switches your other characters. A mode you pick in Settings still applies to all of them.
- **Vendor and trainer prices follow each NPC's own discount** instead of the last one you visited.
- **Patterns are never "sold by any trade supplies vendor".** A pattern names its real seller or goes to the auction.
- **Tailoring 280–300 no longer leans on Mooncloth Robe.** On Forever its pattern is a Dire Maul drop, not a vendor pattern. With an auction scan the route takes the cheapest pattern on sale (Wizardweave and Runecloth pieces in today's prices). Without auction prices the page says no recipe covers 280–300 and points you to Rare recipes.

### Fixed
- **Learn skills corrected for about 60 recipes.** Leatherworking: Thick Leather and Cured Thick Hide are taught at 175 (the route said 155), Rugged Leather, Cured Rugged Hide and Rugged Armor Kit at 225 (was 205), Dusky Bracers at 160. Also Heavy Copper Broadsword, Big Bronze Knife, Bronze Warhammer, Linen Belt, Nightscape Pants, the camp stations (their blueprints need 125, 140, 200 or 300) and the First Aid poultices, tourniquets and potions.
- **First Aid recipes have a source.** Minor and Lesser Healing Potion, Simple Poultice and the First Aid Kit are taught by First Aid trainers. Clever, Superior and Powerful Poultice, Leather and Surgical Tourniquet, Potent Anti-Venom and the Greater, Superior and Major Healing Potions are learned from their Manuals, bought at the auction.
- **A tool for an in-between item is on the shopping list.** A Copper Modulator needs a Blacksmith Hammer; when no step of the route asked for the hammer, it was missing from the list.
- **Trainers you are sent to really teach it.** A trainer whose list you saw without the recipe is skipped. A list seen on another character only moves that trainer down the order.
- **Seen every trainer of your side without a recipe?** The route stops planning on it, or takes its recipe item from the auction where one exists.
- **Recipes no trainer teaches on Forever are learned from their recipe item:** Troll's Blood Elixir, Barbecued Buzzard Wing, Thorium Grenade, Thorium Widget, Truesilver Transformer, Goblin Mining Helmet and Goblin Rocket Boots. Goldthorn Tea is learned at 215.
- **Alliance characters get Alliance trainers** when the data knew only Horde ones for a recipe.
- **Higher Cooking and First Aid recipes have a trainer again.**
- **No trainers or vendors in the other side's zones.** A neutral NPC standing in an enemy zone is not offered, and a recipe only the other side sells has no vendor price.
- **Mining between smelts:** no empty stage; the page says how far to mine ore veins. At a rank cap it shows the next rank and the level it needs.
- **A third primary profession:** the page says both slots are taken instead of showing a route you cannot start.
- **Every quest row's click does what its tooltip says.** A learn row with no known trainer tells you what to do, an any-vendor row opens Shopping, and writ rows name the map pin, the auction search or the price in chat.
- **Fishing trainers, the "here" hint and vendor stops work on non-English clients**, with your capital listed before far zones.
- **Cooldown reminders stop for a profession you dropped** and for characters gone 90 days.

## [2.2.3] — 2026-12-13

### Performance
- **No hitch when you open a profession.** Reading the recipe list stops at a few milliseconds per frame, and the route for a newly opened profession is planned in its own frame.

## [2.2.2] — 2026-12-13

### Performance
- **Smoother profession overview and route updates.** Each route plan makes about a third less garbage for the game to clean up, and the overview of all professions (the profession book) costs every recipe once instead of once per pass of the planner.
- **Enchanting's Shopping tab no longer recounts every disenchanting source on each redraw**; it reuses them until prices change.
- **Lighter login.** The achievements window builds its badges the first time you open it, not at every login.

## [2.2.1] — 2026-12-13

### Performance
- **Faster login, /reload and logout.** Craftify's saved file shrinks from about 3 MB to about 0.6 MB the first time you log in with this version. The game reads that file at every login and writes it at every logout. Craftify had been saving a full copy of every recipe, trainer and merchant it saw. That copy now comes from the add-on's own data. Your own records stay: where trainers and vendors stand, limited stock, your drops, writs, and the game's "where from" text for the few recipes Craftify has no source for. The test log keeps its newest 1500 entries, plus your sales for 30 days.
- **No more freeze when you open a profession.** Craftify used to re-read every recipe in the window two or three times, and again after every craft or list change. Now it reads each recipe once when the window opens, a few per frame, and reads the list again only when your skill or the number of recipes changes.
- **A lighter auction house.** A page of search results, or a full scan of your bags, now builds the writ board once instead of once per writ. After each of your searches, Auctionator's fresh prices are still picked up, but the hunt for new writ ids runs after a full scan or at most every 5 minutes, not after every search. Auctionator prices are read when you log in, so opening the auction no longer throws away the profession overview.
- **Calmer first minute.** After login, Craftify prepares only your own professions in the background. The others are planned when you open the page. A re-plan now asks the game for each item count once, not up to 1400 times.
- **`/craftify perf`** notes anything Craftify does that takes over 30 ms. Play as usual, then type it again to see what was slow. `/craftify perf off` stops it.

## [2.2.0] — 2026-12-12

### Added
- **Mining leveled by smelting.** Mining is a route profession now: buy ore or bars, smelt them at a forge, and the route names each smelt, where to learn it and every trainer rank on the way. The skill ranges come from the WoW Forever client itself. Where no smelt gives points (140–155, and from 185 on, where Steel, Mithril, Truesilver and Thorium go grey the moment you learn them), the route says "mine ore" for that range and carries on after it instead of stopping. Where to mine is not in this version yet.

### Fixed
- **No camp station before you can place it.** The Sewing Machine, Loom, Master Forge, Iron Oven, Arcane Forge, Anarchist's Workbench and Alchemy Laboratory need 300 in their profession to place (Tanning Rack 125, Spinning Wheel and Fermenter 140). A leatherworker at 294 was sent to buy a Sewing Machine for Blue Suede Hats he couldn't make; recipes that need a station now wait for the skill the station needs.

## [2.1.4] — 2026-12-09

### Changed
- **Craftsman's Writs follow the December 8 hotfixes.** Each order is done once, not once a day: a writ you handed in now reads "handed in" and the daily-reset wording is gone. The reputation shown before your first hand-in is 175 / 225 / 300 by rank (was 75 / 125 / 200), and hand-ins recorded at the old rewards are read as the same rank's new reward.
- **Reputation recipes carry their new materials.** The December 8 hotfixes made 191 recipes cheaper to craft (Tailoring 101, Leatherworking 35, Blacksmithing 32, Enchanting 18, Engineering 5); routes, writ costs and profit now count the new amounts.
- **Too low for a writ? The row says so.** Expert writs need character level 20 and Artisan writs level 35 to hand in; a lower character sees "needs level N" on the row before buying the writ.
- **Recipe materials are re-read from the game once a day** when you open a profession, so a hotfix that changes a recipe reaches the collected data.

## [2.1.3] — 2026-12-09

### Fixed
- **Specialization recipes stay off other players' routes.** Craftify now knows every recipe only one specialization can learn (Dragonscale, Elemental and Tribal leatherworking; Armorsmith, Weaponsmith and the master sword, hammer and axe smiths). A leatherworker without Tribal was sent to Winterspring for Frostsaber Boots at 250; that route now uses recipes anyone can learn. With a specialization, its recipes join your route on their own.
- **The next rank is never hidden.** At the cap, when the rank's trainer is in your town, learning the rank is the first step. When the trainer is elsewhere, the tracker always names the rank (buy here first, then the trip). The last stage before a cap ends with where the next rank is taught.
- **Artisan Enchanting has its trainer** (Annora, Uldaman), and the First Aid doctors teach their bandages on the route.
- **A click opens your profession.** The current step card, the step rows, writ rows, Craft on a held writ, profit rows and "Use what you have" now open a shut profession window (or switch from another profession) before picking the recipe. A second click no longer closes a window that just opened, a disenchant step no longer opens Enchanting, and a step's skip button stays its own button.
- **Monster tooltips in Russian and Ukrainian no longer show boxes** on an English client: the "drops … chance" lines use a font with Cyrillic, like item tooltips already did.
- **Fewer hitches at the auction with Auctionator.** Auctionator saves its prices after every search; Craftify re-planned the whole route each time. It now re-plans only when a price it uses has moved.
- **The Costs tab opens without a stall.** The "Cheapest Legacy point" lists are worked out when you open one, not every time prices change, and disenchanting tables are counted once per price update instead of about fifty times per plan.
- **Six blacksmithing plans** (Wildthorn Mail, Storm Gauntlets, Helm of the Great Chief, Invulnerable Mail, Heavy Timbermaw Belt and Boots) were filed under leatherworking; they are blacksmithing now. Gnomish Alarm-O-Bot and Blue Dragonscale Leggings count as specialization recipes again.
- **Selling leftovers at the auction is counted honestly.** The quest priced every spare craft at the auction price, even when the market takes one or two a day; now only the market's share counts at the auction and the rest at the vendor, as the route itself plans it.
- **A target below the cap** (say 200 of 225) no longer asks you to learn a rank you already have.
- **No more freeze when you first open Craftify.** The "every profession" page planned all nine professions in one go, which stalled the game for about a second. It now plans one per frame (the rest show "…" for a moment), and after you log in it prepares the page quietly in the background, out of combat, so it is usually ready when you open it.

### Added
- **Settings: "Opens by itself".** Three ticks: Professions, Auction, Trainers. Untick one and Craftify no longer pops up there; its button (on the profession window and the auction), the minimap button and /craftify still open it.

### Changed
- **Writs apart from leveling.** Your writs run as their own quest at the top of the Writs tab: learn, buy, craft, hand in, with the run's stops and time. The Quest tab keeps the leveling quest whole and shows one line for your writs; a click opens the Writs tab. Leveling no longer lists order rows between its steps.

## [2.1.2] — 2026-12-07

### Fixed
- **Skill colours now come from the game client itself.** About 900 recipes had a yellow and green range worked out by rule instead of read from the game, so the route sometimes kept a recipe too long or dropped it too early (pants before a belt that gives more points for less). Every recipe now uses the client's own thresholds.
- **Recipe skill requirements from the client.** A pattern's required skill is read from the item itself, so the route no longer sends you to learn a recipe before you can.
- **Almost 1,000 recipes with an unknown source are now plannable.** When the client knows the pattern that teaches a recipe, the route can buy it at the auction (only when it really sells there). Recipes the game gives you with the skill count as known.
- **A recipe only one far vendor sells is no longer sent to the wrong merchant**, and a far vendor's trip is counted there and back: an auction copy or a weaker local recipe wins unless the far one clearly pays.
- **Tooltip text in Russian and Ukrainian no longer turns into boxes** on an English client.
- **Elixirs and other stackable items** count by their real stack size when the route asks you to free bag space.

### Changed
- **One clear leveling path per profession.** Each profession has a base route, planned by Craftify itself. The route follows it and steps aside only where today's prices make another recipe at least 20% cheaper per skill point, travel and trainer fees included. Chapter by chapter (1–75, 75–150, 150–225, 225–300), keeping to the base route may cost at most 10% more than the cheapest plan: past that the route first leans away a little, then takes the cheapest recipes for that chapter. Fewer jumps between recipes, and the recipe tooltip says whether a step is on the base route or left it.
- **What one craft costs you.** The recipe tooltip shows the materials of one craft, what the result sells for (vendor or auction) and what you lose or gain on each craft.
- **Selling: the vendor by default.** A craft counts at its vendor price. The auction counts only for items Craftsman's Writs ask for, and only at a price your own scan or Auctionator saw. Settings still has "Auction + vendor" and "Vendor only".
- **Orders as one run.** The writs you hold or ordered get numbered steps on the Quest and Writs tabs: learn the recipes (only for professions you have, only what your book lacks, in as few cities as teach them all), buy at the auction, craft, hand in. The cities come in the order that makes the whole trip shortest, and that order stays put as you move.
- **Writs: your order of the board.** Cheapest first, least gold per reputation point, or most reputation first.
- **Writs: Where to learn.** A writ whose recipe you could learn has a button for who teaches or sells it; a recipe sold on the auction shows its price.
- **Writs: names spelled differently.** A writ whose name differs a little from its item's name now finds its item instead of showing "?".
- **Waylaid Crates.** Each crate row has the crate's icon and the icon of today's cheapest fill; a click on either searches the auction. Crates on the auction now come first, with what the crate and its fill cost together.
- **Check prices.** Always in sight on the Writs tab, and it pulses at the auction until you press it on this visit.
- **Recalculate** on the chapter's head of the Quest tab: a fresh route any time you ask.
- **Prices update by themselves** after a full auction scan and whenever Auctionator updates its prices: no /reload.
- **Every line of the quest answers a click:** a craft opens the recipe in your profession window, a purchase opens Shopping or searches the auction, a trainer or vendor gets a map pin, bag room and leftovers open your bags.
- **Map:** right-click the "?" marker to hide it until the next place. Fishing spots and crafting resources are hidden by default; two checkboxes on the map show them.
- **Recalculate button** on a fixed route, and a full re-plan when you change the route mode in Settings.
- **Stations (Fermenter, Spinning Wheel, Loom and others)** count as tools you can buy ready-made at the auction.
- **Clicking a recipe in Craftify** tells you when the profession window's filters or search box hide it.

## [2.1.1] — 2026-12-06

### Fixed
- **Herbs and other goods a vendor holds only a few of are no longer planned as vendor buys.** Herb sellers keep 1–4 of each herb and restock every 2 hours; the route now buys those at the auction or crafts them. The same goes for Strange Dust, Lesser Magic Essence, engineering parts (tubes, modulators, contacts) and a few potions and scrolls. Recipes from such vendors are still bought there (you need just one). If a merchant you visit sells one without a limit, Craftify follows what you saw.
- **One "To Auctionator" button.** The Shopping tab showed a second one in the "At the auction" header; it now lives only on the top row.

### Changed
- **An old CraftPath folder is switched off by itself.** If the pre-2.1 copy is still installed, Craftify turns it off and offers one interface reload, so you no longer get two of everything.

## [2.1] — 2026-12-06

### Changed
- **The add-on is now called Craftify everywhere**, including its folder and saved variables (`CraftifyDB`, `CraftifyCharDB`). **When updating, delete the old `CraftPath` folder** from `Interface/AddOns`. Your Craftify data starts fresh once (prices, the plan and achievements are rebuilt as you play); `/craftpath` and `/cpath` still work.

### Added
- **Hands-on walkthrough** (`/craftify practice`, or "Walk me through" at the end of the tour). Pick one profession and Craftify leads you through its first real steps: open its window, open the Quest tab, go to the auction, check prices, buy the first material, learn, craft, then your first Craftsman's Writ (check orders, find the writ, Craft myself). The button to press glows, each step ticks when the game shows you did it, and you can skip any step. Esc closing the auction doesn't end it; Stop does.
- **Four more languages:** German, French, Spanish and Portuguese (first versions: corrections from native speakers are welcome). The client language is picked up automatically; Settings can switch it.
- **Cooldowns on every profession and every character.** When a cooldown is ready (Arcanite, Mooncloth, Transmutes, Salt Shaker…) a Craftify card pops up after combat, naming the character, whether it's this one or an alt ("log in to craft"). It repeats every 10 minutes until "Don't remind". Settings > Cooldown reminders > Choose picks which ones remind you; daily ones are on by default, hourly ones off.
- **Make or buy for intermediates** (sharpening stones, bolts, threads, powders…). Fast buys the ready item when that saves time; the row tells you how much crafting it from the lower material would save, and the reverse ("or buy it ready: +X, N fewer crafts").
- **Why so many materials?** The tooltip on bought raw materials explains the count: it covers the crafts of the whole step, the skill-up chance and the intermediates made from it.
- **Quest givers on the map.** On the Reputation tab, a quest shows who gives it and where; a click pins the giver on the map.
- **Orders: how many to make.** Each order on Purchases has a "How many to make" row (- / +, Shift for 10); the materials follow. The ordered item's header shows its icon and the game's tooltip, so you can see it's the right item.
- **To Auctionator, always in sight.** The button sits on the top row of Purchases. One list holds the route's auction buys and your orders' materials (one search per item). Away from the auction the list waits in Auctionator; at the auction it searches right away.
- **`/craftify fit`** lists any text cut off in your language and font.
- **Auction button** with a background in your chosen theme and the Craftify logo, so it no longer looks transparent.
- **Price history in item tooltips:** from your own scans over the last 35 days (and Auctionator's history if you have it): now, low, high, a small up/down bar chart and the 7- and 30-day change.
- **Leveling orders with details:** item icon, how many, materials you have, cost, reputation and the customer's zone.
- **Your orders say where the writ is:** in your bags, or in the bank (take it out first).
- **Dungeon entrances on the map:** a reputation quest given inside a dungeon, or a recipe that drops there, pins the dungeon's entrance; hovering the pin lists the mobs and their drop chances.
- **A bigger quest mark:** a violet pearl "?" in a pulsing ring on the world map and the minimap.
- **Minimap button in button collectors and broker bars** (LibDataBroker / LibDBIcon, when another add-on loaded them).
- **Disenchant tooltip shows the best deal in green:** disenchant, vendor or auction.
- **`/craftify about`** shows the version and the copyright.

### Fixed
- Writ cards no longer overlap their lines in any language: item, state and prices each have their own line.
- Waylaid Crate tooltips and a few other texts showed empty boxes for symbols the game fonts can't draw. All texts now use characters every game font has.
- Clickable rows, vendor and trainer recipe tasks, unknown-recipe tasks, font choices and the close button from the 2.0.x builds are included.
- Hovering the "skip this step" X raised a Lua error; it now shows its tooltip.
- Reputation names show for factions you haven't met (Zandalar Tribe instead of "faction 270"); internal test quests no longer appear.
- Faster: the route planner runs about 20% quicker, and tooltips, bags and the trainer window do less work per update (same results).

### Licence
- From 2.1 the code is **GPL-2.0-or-later** (it was MIT). Copyright (c) 2026 Favoritchannel. Copies and changed versions must stay open source, keep the copyright notice and use a different name. Earlier MIT releases keep their licence. See NOTICE.

## [2.0] — 2026-12-06

### Added
- **Route algorithm v2: a plan that holds.**
  - The committed stage keeps its exact step list through `/reload`, relogs, mail and bag changes. Only "Recalculate route" or a finished price check can change it.
  - A cheaper plan waits until it is clearly better and newer prices back it. It shows as an offer you can keep or decline; a declined offer stays declined.
  - Two professions that share materials don't fight: the younger one is told to buy more.
  - When a stage ends, the route moves on and may show a "stage finished" banner.
- **Live skill-up chance.** The recipe colour from your profession window and your own misses feed the chance. A recipe that turns grey early is skipped ("grey here") without a full re-plan.
- **Leftovers and top-ups.** "Keep crafting X: n left, ~p points" when a step ends with materials in your bags. Exact top-ups with a target ("craft first, then N more"), portions that fit your purse, and an honest "sold out on the auction" only after your own search found none.
- **Margin from the real cost of running short.** A far vendor gets a bigger safety margin than the auction next door. Auction prices can be read for the whole amount you need, not only the first lot.
- **Travel.** Flight paths and boats from the world database; each stage gets one tour ("Trip ~N min, K stops") with purchases in other towns placed on the way and a hearthstone return when it is ready. Learned flight paths and flight times are collected in game.
- **Craftsman's Writs.** Each taken writ is its own quest with a map mark, a turn-in route on the Writs tab, and a "Check prices" sweep on that tab's button only.
- **Writ orders as small daily quests.** Craft on a writ you hold (or Craft myself on the board) puts its materials in Purchases > Orders. The Quest tab, Leveling and the tracker then show its steps: learn the recipe (nearest trainer, click for the map pin), buy materials, craft, turn in. Turning the writ in ends the order.
- **Writ reputation estimate.** Until you have turned a writ in, its reputation shows as "~", taken from writs of the same rank you have turned in.
- **Calm quest view.** Done rows fold into "Done (N)", rows never jump after a flight, rows in your zone say "Here:", stage numbers stay put, at most 12 rows with "N more", and the tracker shows "· 7/12".
- **Recipes ahead.** "Learn later at skill N", recipes in your bags to learn or sell, and optional rows you can hide.
- **Bank and mail.** "Take from the bank: X ×n"; buy rows say "(+B in the bank)", "(+M in the mail)" and what you just mailed to an alt.
- **Pause.** `/craftify pause` / `resume`, or right-click the tracker: no new commitments, banners, arrow or screen messages until you resume.
- **One hint at a time.** For example "prices are N% above your usual", "you left <zone> with N errands open", or a writ the route will craft anyway.
- **"Why this recipe"** in the step tooltip.
- **Purse-aware first plan.** A new character starts in Balanced or Fast depending on the gold it has; your own choice always wins.
- **Master Chef and the earn route** for a mastered profession, on live prices, with the ledger after mastery.
- **Disenchant tooltip** on items (chance, count and value of each outcome). Characters who know Enchanting always see it; for your other characters tick "Disenchant info without Enchanting" in Settings.
- **Zoom the window.** Drag the corner of the panel or the quest tracker to zoom it from 70% to 150%; right-click the corner for 100%. Settings > Reset window also resets the zoom. It doesn't work in combat.
- **Auction button** now sits above the auction window, where other add-ons don't put their bars. You can drag it anywhere.
- **Create All for the whole step**, the rank shown at the skill cap, and auction sell advice for leftovers.
- **Buying line.** A Craftify row click opens the merchant's quantity box with the amount; each Buy click buys one stack and keeps the rest of the count.
- **Font per language** in Settings.
- **Data that grows while you play** (all local): the game's own recipe source text from your profession window fills recipes whose source was unknown, your own measured sales a day replace the guess, and loot and fishing catches give your own drop rates.
- **Click helpers.** These are game secure buttons that act only on your click or key press:
  - **Target button** beside the quest tracker: targets the quest's next trainer, vendor or writ customer (`/targetexact`). On a non-English client the button appears once you have moused over or targeted that NPC, because names are learned in your own client.
  - **Next-item button** beside the tracker: a route recipe in your bags that you can learn now, then a writ to open, then a crate whose bundle you hold. It goes away at a vendor, bank, mailbox, auction or trade window, and during a fight, so a key press there can never sell or store the item.
  - **Sell greys (N)** next to an open vendor: one grey item per click. Crafting materials are never offered, nothing is sold by itself, and nothing is deleted.
  - Key bindings are under Key Bindings > AddOns > Craftify. None of these buttons changes in combat.
- **This session** in the report ("i"): time played, time crafting, crafts, skill points and net gold. From 3 points on it also shows minutes, gold and crafts per point.
- **Bag space before Create All** counts the partial stack of what you craft and names the grey items you could sell.

### Changed
- **Best of two planners.** Each plan is worked out twice, by the step-by-step picker and by a whole-range optimiser, on the same prices. The optimiser's plan is used only when it is at least 2% cheaper by the plan's own measure, and never inside a stage you have already started. In the simulation (Horde, two seeds) this made Alchemy, Enchanting and Cooking 15-31% cheaper from a cold start, and Engineering 32% cheaper with a price scan (but 16 minutes longer). No route jumps were added.
- **Honest comparison.** In the same simulation, with steady prices, Blacksmithing and Tailoring cost 23-90% less gold than a careful player following a fixed recipe list, at no more time. The other six professions are close to that player, so no "10% cheaper everywhere" claim is made. The route never jumped in any of the eight professions.
- **Clean-room data.** Every data file is rebuilt from the game itself, the VMaNGOS world database (GPL-2.0) and LibCrafts-1.0 (MIT). Map positions ship as world coordinates and the game client turns them into map coordinates. No other add-on's or site's data is used.
- Before your first price check, prices are estimated at 4× the vendor price (never for soulbound or quest items).
- The cost comparison is against Craftify's own plain plan (newest trainer recipe, everything bought). Penny Pincher counts savings against it.
- Far pattern vendors and trainers pay the real trip; one trip covers the whole Undercity / Tirisfal / Silverpine / Hillsbrad / Alterac / Arathi region.

### Fixed
- No "add-on blocked" messages: the profession window is never opened from a timer, and hidden (secret) game values are never compared or stored.
- The quest no longer tells you to sell what the route or the current stage still buys. In Leatherworking, Light Leather was bought and then listed to sell, over and over; the simulated run dropped from 117 to 77 minutes.
- Many planner fixes (sub-recipes in steps, Create All counts bags only, the stage summary uses the ledger).

### Licence
- The code is MIT. The release package also contains data generated from VMaNGOS, so the package as a whole is GPL-2.0 (LICENSE; the MIT text is LICENSE-MIT.txt). See NOTICE.

## [1.4] — 2026-12-05

### Added
- **Craftify** is the player-facing name. `/craftify` joins `/craftpath` and `/cpath`; the folder and saved variables stay `CraftPath`.
- **Stability rules.**
  - A started chapter is committed, and the order of equal choices is fixed.
  - A plan-level switch needs a real gain, and the stock you hold counts at resale value.
  - A cheaper route is offered as "Show changes / Keep my plan". A forced change can be undone for 60 s and shows a short diff.
- **Ledger.** The header line shows spent / sold / net per profession. It books only purchases and sales that really moved your purse, plus auction deposits. A stage summary and an account-wide view are included.
- **Crafting time report** (the "i" button). Covers time crafting, crafts per minute, cost and time per point, and plan versus actual per stage, for all characters.
- **Achievements.** 33 badges with toasts. You can share one with a click to the chat you pick.
- **Announcements.** Milestones, ranks and epic recipes go to guild (on by default), party or raid (opt-in). Never say, yell or channels; at most one message a minute; optionally always in English.
- **Cooldown reminders.** Per character, for transmutes, Mooncloth, the Salt Shaker and similar, with one chat line for you when ready.
- **Sell advice.** For leftovers: auction or vendor, and how many to post now given daily sales.
- **Open a profession from its quest row.** A secure button under your click opens it, out of combat only.
- **Minimap button** and a compact two-column Settings window.
- **Errands first.** The quest list starts with this town's errands, then errands elsewhere, then crafting. In-between materials are made for the whole current step at once.

### Changed
- The Profit page shows sustainable income per day, based on daily demand, instead of a per-hour figure that demand can't support.
- Skill-up chance uses a curve fitted on logged crafts, and adjusts to your own crafts per colour band.
- The luck margin is capped at max(2 crafts, 15%).

### Removed
- Every reference to other add-ons and sites, except the Auctionator integration and the data credits in NOTICE. This includes another add-on's bag widget and price source, and outside web links.
- The "All professions" label is now "Every profession".

### Fixed
- The tracker and arrow now follow the trainer whose window is open.
- Trainer ranks are matched by required skill and level. NPC marks are matched by creature ID, so they also work on Russian clients.
- Leftover sales stay at the bottom of the quest list in a folding section.

## [1.3] — 2026-12-03

### Added
- **In-game collector** (`Collect.lua`). It records recipes (learned or not), trainer services with their skill and price, and vendor goods with their prices and locations. This is the base of the project's own database.
- **Your own prices.** Your reputation discount at trainers and vendors is measured and applied to every cost.
- **Net cost header.** The real cost of your range (spend minus what comes back), with spend and returns on the line below.
- **One rank chapter per quest stage.** Shopping never spans two chapters.
- **Disenchanting in the Enchanting route**, with buy plans from real auction lots.
- **Labelled map, minimap and arrow pins.** They now say "Blacksmithing: learn the Apprentice rank" and "Blacksmithing trainer".
- **Beginner glossary card**, a cost comparison, and RU/UA translations for the reputation hints.
- **Arcane** is the default theme.

### Changed
- The planner counts on selling at most 10% of an item's daily auction volume, and puts a higher price on long green-skill grinds.
- The bad-luck margin is now one margin for the whole shopping list, not one per step summed.
- A recipe's learning cost is spread over the points it serves.
- The window now behaves like the game's windows: a click raises it, and bags dragged over it stay on top.

### Fixed
- Stages no longer ask for a tool whose recipe can't be learned yet, for example the Runed Silver Rod before skill 100.
- Rank trainers are matched to the ranks they actually teach. A rank costs the same on every screen.
- The farmed amount no longer stretches the farming trip you are on.
