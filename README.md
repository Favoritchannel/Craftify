<div align="center">

# Craftify (CraftPath)

**The cheapest way to level a profession in World of Warcraft: Forever, as a simple quest log.**

[![CI](https://github.com/Favoritchannel/Craftify/actions/workflows/ci.yml/badge.svg)](https://github.com/Favoritchannel/Craftify/actions/workflows/ci.yml)
![WoW Forever](https://img.shields.io/badge/WoW-Forever%201.60-6f42c1)
![Lua](https://img.shields.io/badge/Lua-5.1-2C2D72?logo=lua)
![Locales](https://img.shields.io/badge/locales-EN%20%7C%20RU%20%7C%20UA-0e8a16)
![License](https://img.shields.io/badge/license-MIT-blue)
![Information only](https://img.shields.io/badge/automation-none-lightgrey)

[Features](#features) · [Safety](#safety) · [Data](#data) · [Install](#install) · [Commands](#slash-commands) · [Русский](README.ru.md)

</div>

---

Craftify plans your profession from your current skill to the next rank, or all the way from 1 to 300, at **your own auction prices**. Then it walks you through the plan like a quest: *learn this at that trainer, buy these materials here, craft this until skill X, sell the leftovers*. It counts what's already in your bags, bank and mail, and it updates as prices and your skill change.

The add-on folder and its saved variables are still called `CraftPath`. Players see the name Craftify.

## Features

- **Route 1 → 300 from your AH prices.** For every skill point, Craftify picks the recipe that loses the least gold. It counts:
  - vendor, auction and farmed materials;
  - what the crafts sell back for, capped at a realistic share of daily auction volume;
  - learning costs and a margin for bad luck.
- **Quest list.** Each stage is a short checklist: learn, buy, make the in-between materials, craft, sell.
  - Errands in the town you're in come first.
  - You get one rank chapter at a time, so you never buy for 1–300 at once.
- **Where to go.** The nearest trainer who really teaches the recipe or rank, vendor locations, a labelled world-map pin, a minimap pin and an on-screen arrow.
- **Auctionator shopping list.** One click turns the stage's auction purchases into an Auctionator shopping list. When Auctionator is installed, Craftify also reads its prices. Craftify has its own auction check too.
- **Stability rules.** The route doesn't flip-flop.
  - Once you start a chapter, its steps are committed.
  - A cheaper route is offered with "Show changes / Keep my plan". It is never swapped in silently.
  - A forced change can be undone.
- **A plan that holds.** A committed stage keeps its steps through reloads, mail and bag changes. Only a finished price check or "Recalculate route" can offer a new plan, and you choose.
- **Trips and flights.** Each stage gets one tour with the purchases in other towns on the way, timed with flight paths and boats.
- **Live chance and leftovers.** The recipe colour from your window feeds the skill-up chance; a recipe gone grey is skipped; leftover materials become "keep crafting" rows.
- **Bank, mail and pause.** It counts what's in your bank and mail, and `/craftify pause` stops every prompt until you resume.
- **Ledger.** Spent, sold and net per profession (vendors, auction, trainers, recipes), per character and for all characters.
- **Crafting time report.** Per stage: time spent crafting, crafts per minute, cost and time per skill point, and plan versus actual.
- **Achievements.** 33 badges for levelling (Journeyman, Master, Penny Pincher, One Trip and more), each with a small toast.
- **Cooldown reminders.** Covers transmutes, Mooncloth and other daily crafts. When a character's cooldown is ready, you get one chat line, visible only to you.
- **Sell advice.** For each leftover, it tells you whether the auction beats a vendor, and how many to post now given daily sales.
- **More pages:**
  - Craftsman's Writs;
  - reputation recipes;
  - rare recipes;
  - fishing: where to fish at your skill, with a map overlay;
  - disenchanting, as part of the Enchanting route;
  - an optional Workshop.
- **Three themes.**
- **Three languages:** English, Russian and Ukrainian. Every text is checked to fit its box.

## Safety

Craftify gives information. It does not play for you.

- **It never buys, posts, crafts or moves for you.** It reads the game state and draws panels, pins and an arrow. Purchases, auctions, crafting and travel are always up to you.
- **Protected actions happen only when you click.** Two optional helpers use the game's secure buttons:
  - a button on a quest row that opens the profession window;
  - the enchant button (off by default).

  Each acts only when you click it, and neither works in combat.
- **Chat.**
  - Automatic announcements (milestones, ranks, epic recipes) go only to guild, party or raid. Each one can be switched off.
  - Announcements are limited to one message a minute. They never go to say, yell or chat channels.
  - An achievement is shared only when you click "Share" and pick the chat yourself.
- **No internet.** World of Warcraft add-ons can't reach the internet. Craftify has no outside links or URLs.
- **The Workshop is optional and off by default.** It lets players on your realm find who crafts an item.
  - When you switch it on, it exchanges small hidden add-on messages with other Craftify users through the game's own add-on channel.
  - The messages carry only your craftable items and your prices.
  - It never trades, whispers or mails for you.
- **Your data stays with you.** Everything Craftify remembers is saved in your own `WTF` folder (`CraftPathDB`, `CraftPathCharDB`). Nothing is written anywhere else.
- **Every push is checked.** CI runs [`tools/safety_audit.py`](tools/safety_audit.py). The build fails if the add-on:
  - calls a protected action (casting, using items, trading, buying, posting);
  - sends automatic chat outside guild, party or raid;
  - uses any network-like API;
  - runs text as code;
  - names another add-on or site;
  - contains a secret.

## Data

The game data is built **clean-room**, from these sources only:

- **Your own game client.** `Collect.lua` records recipes (with the game's own source text), trainers, vendors, flight paths, loot and fishing catches as the game shows them, and your own sales feed the sales-a-day numbers. Item, spell and zone names come from the client at run time.
- **Map positions** ship as VMaNGOS world coordinates; the game client turns them into map coordinates, so no zone-bounds table from anywhere else is used.
- **The [VMaNGOS](https://github.com/vmangos/core) world database (GPL-2.0).** Used for drops, fishing and farming.
- **[LibCrafts-1.0](https://github.com/refaim/LibCrafts-1.0) (MIT).** Used for classic recipe facts.

The data files (`CraftPath/Data_*.lua`) are generated locally and are **not in this repository**. The code, tests and tools are. See [docs/DATA_POLICY.md](docs/DATA_POLICY.md) and [NOTICE](NOTICE).

## Install

1. Download the latest release and extract the `CraftPath` folder into `World of Warcraft/_forever_/Interface/AddOns/`.
2. Restart the game. Then open any profession window, click the minimap button, or type `/craftify`.

## Slash commands

| Command | What it does |
|---|---|
| `/craftify` (also `/craftpath`, `/cpath`) | Opens or closes the window |
| `/craftify fish` | Opens the fishing page |
| `/craftify fishmap` | Switches the fishing map overlay between always on and only while Fishing is picked |
| `/craftify auctionator` | Sends the current shopping list to Auctionator |
| `/craftify workshop` | Opens the Workshop window (optional, off by default) |
| `/craftify pause` / `/craftify resume` | Pauses or resumes every prompt, banner and arrow |

Everything else is in the window: the tabs, Settings, achievements (the medal) and the report (the "i").

## Development

The tests and simulators need Lua 5.1, and the tools need Python 3. See [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md) and [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md).

CI checks every Lua file with `luac5.1` and runs the safety audit. The full tests (`tests/`) need the locally built data tables, so they run before each release rather than on GitHub.

## License and credits

- Code: [MIT](LICENSE).
- Release package (the code plus the data files generated from VMaNGOS): GPL-2.0, because of that data. The MIT code inside stays MIT.
- Data credits: VMaNGOS (GPL-2.0) and LibCrafts-1.0 (MIT). See [NOTICE](NOTICE).
- Fonts: PT Sans and Philosopher, under the SIL Open Font License (the licence texts are in `CraftPath/media/fonts/`).
- Art: made for this project.

World of Warcraft and Blizzard Entertainment are trademarks or registered trademarks of Blizzard Entertainment, Inc. Craftify is a fan project. It is not affiliated with or endorsed by Blizzard Entertainment.
