# Changelog

All notable changes to this project are listed here. The format follows [Keep a Changelog](https://keepachangelog.com/).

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
- **Honest comparison.** In the same simulation, with steady prices, Blacksmithing and Tailoring cost 23-90% less gold than a good guide player at no more time. The other six professions are close to a good guide player, so no "10% cheaper everywhere" claim is made. The route never jumped in any of the eight professions.
- **Clean-room data.** Every data file is rebuilt from the game itself, the VMaNGOS world database (GPL-2.0) and LibCrafts-1.0 (MIT). Map positions ship as world coordinates and the game client turns them into map coordinates. No other add-on's or site's data is used.
- Before your first price check, prices are estimated at 4× the vendor price (never for soulbound or quest items).
- The cost comparison is against Craftify's own plain plan (newest trainer recipe, everything bought). Penny Pincher counts savings against it.
- Far pattern vendors and trainers pay the real trip; one trip covers the whole Undercity / Tirisfal / Silverpine / Hillsbrad / Alterac / Arathi region.

### Fixed
- No "add-on blocked" messages: the profession window is never opened from a timer, and hidden (secret) game values are never compared or stored.
- The quest no longer tells you to sell what the route or the current stage still buys. In Leatherworking, Light Leather was bought and then listed to sell, over and over; the simulated run dropped from 117 to 77 minutes.
- Many planner fixes from QA (sub-recipes in steps, Create All counts bags only, the stage summary uses the ledger).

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
- **Beginner glossary card**, a guide comparison, and RU/UA translations for the reputation hints.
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
