# Changelog

All notable changes to this project are listed here. The format follows [Keep a Changelog](https://keepachangelog.com/).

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
