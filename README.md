<div align="center">

# Craftify

**Profession leveling for World of Warcraft: Forever, planned at your own auction prices and played like a quest log.**

[![CI](https://github.com/Favoritchannel/Craftify/actions/workflows/ci.yml/badge.svg)](https://github.com/Favoritchannel/Craftify/actions/workflows/ci.yml)
![WoW Forever](https://img.shields.io/badge/WoW-Forever%201.60-6f42c1)
![Lua](https://img.shields.io/badge/Lua-5.1-2C2D72?logo=lua)
![Locales](https://img.shields.io/badge/locales-7-0e8a16)
![License](https://img.shields.io/badge/license-GPL--2.0--or--later-blue)
![Automation](https://img.shields.io/badge/automation-none-lightgrey)

[What it does](#what-it-does) · [How it works](#how-it-works) · [Safety](#safety) · [Data](#data) · [Install](#install) · [Commands](#commands) · [Development](#development) · [Русский](README.ru.md)

</div>

---

Most leveling guides give you one fixed list of recipes. That list was cheap on someone else's server, on some other day. Craftify builds the list from **today's prices on your realm**: what you pay at the auction, what vendors sell, what's already in your bags, bank and mail. It then hands you the route one short stage at a time: learn this, buy that, craft until skill X, sell the leftovers.

It's an information add-on. It never clicks, buys or crafts for you.

## What it does

**Leveling route**
- Plans from your current skill to the next rank, or all the way from 1 to 300, for every crafting profession plus Cooking, First Aid, Fishing and Mining (by smelting, with the ranges smelting can't cover marked for mining).
- Each stage is a checklist: learn, buy, make the in-between materials, craft, sell. Errands in the town you're in come first.
- One rank at a time, so you never buy materials for 1–300 up front.
- Counts what you already own (bags, bank, mail) and what crafts sell back for.
- Make or buy for intermediates (bolts, stones, threads…), with how much each choice saves.
- The route holds. A started stage is committed. A cheaper route is offered, never swapped in silently, and a forced change can be undone.

**Getting around**
- The nearest trainer who really teaches the recipe, the vendor who sells the material, and one tour through the towns, timed with flights and boats.
- A violet "?" pin on the world map and minimap, plus an on-screen arrow with the distance.
- For quests and recipe drops inside a dungeon, the pin goes on the dungeon's entrance. Hover it to see which mobs drop the recipe and how often.

**Auction**
- A price check for just your route's materials. If you use Auctionator, Craftify reads its prices too.
- One button sends the route's purchases and your orders' materials to an Auctionator shopping list.
- Price history in item tooltips: now, low and high over 35 days, a small up/down chart, and the 7- and 30-day change.
- Sell advice for leftovers: auction or vendor, and how many to post given daily sales.

**More**
- **Craftsman's Writs:** which orders pay best today, gold per reputation point, how many to make, and whether the writ is in your bags or your bank.
- **Reputation and rare recipes,** with quest givers on the map.
- **Cooldowns** across all your characters (transmutes, Mooncloth, Salt Shaker…), with a card when one is ready.
- **Disenchanting** as part of the Enchanting route. The tooltip shows what an item gives, and whether disenchanting, a vendor or the auction pays most.
- **Fishing:** where to fish at your skill, with a map overlay.
- **Ledger and report:** spent, sold and net per profession and character; crafting time and gold per skill point, plan versus actual.
- **A first-run tour and a hands-on walkthrough** (`/craftify practice`) that takes one profession through its first real steps and highlights the button to press.
- **33 achievements, three themes, seven languages** (English, Russian, Ukrainian, German, French, Spanish, Portuguese). Every text is checked to fit its box in each language and font.

## How it works

1. **Prices.** Each material gets a price from your auction scan or Auctionator, a vendor, or your bags. Before your first scan, a conservative estimate (4× the vendor price) is used.
2. **Plan.** For every skill point the planner picks the recipe with the lowest expected cost. That covers materials, the skill-up chance at the recipe's colour, learning costs, what the crafts sell back for, and travel. A dynamic-programming pass is compared with a greedy walk, and the cheaper plan wins.
3. **Stages.** The route is cut at rank caps and trainer visits into stages you can finish in one go. A stage becomes a committed list of steps, and it changes only at a breakpoint or when you ask.
4. **Learning from you.** Your crafts tune the skill-up chance, your casts tune crafting time, your sales tune the sales-a-day numbers. All of it stays in your saved variables.

Before each release a simulator replays 1 → 300 for every profession under several price scenarios: noise, items missing from the auction, a player who goes off-plan. It checks that the route doesn't flip-flop inside a stage and that leftovers stay small.

## Safety

- **No automation.** Craftify reads the game state and draws panels, pins and an arrow. Buying, posting, crafting and travel are up to you.
- **Protected actions only on your click.** Two optional helpers use the game's secure buttons: "open this profession" on a quest row, and the enchant button (off by default). Neither works in combat.
- **Chat.** Automatic announcements (ranks, milestones, epic recipes) go only to guild, party or raid. Each can be switched off, and they're limited to one a minute. Nothing goes to say, yell or public channels.
- **No network.** WoW add-ons can't reach the internet. The optional Workshop exchanges small hidden add-on messages on your realm. It's off by default and carries only craftable items and prices.
- **Your data stays local,** in `WTF` (`CraftifyDB`, `CraftifyCharDB`).
- **Checked on every push.** [`tools/safety_audit.py`](tools/safety_audit.py) fails the build if the code could call a protected action, chat outside guild/party/raid, run text as code, use a network-like API, name another add-on or site, or contain a secret.

## Data

Built clean-room, from:

- **The game client.** `Collect.lua` records recipes (with the game's own source text), trainers, vendors, flight paths, loot and fishing catches as you play. Item, spell and zone names come from the client.
- **[VMaNGOS](https://github.com/vmangos/core) (GPL-2.0)** for drop chances, spawns, trainers, vendors, dungeon entrances and classic recipe data. Positions ship as world coordinates; the client turns them into map coordinates.
- **[LibCrafts-1.0](https://github.com/refaim/LibCrafts-1.0) (MIT)** for classic recipe facts.

The generated `Craftify/Data_*.lua` files are **not in this repository**. They are built locally and ship in the release zip. See [docs/DATA_POLICY.md](docs/DATA_POLICY.md) and [NOTICE](NOTICE).

## Install

1. Download the latest release and extract the `Craftify` folder into `World of Warcraft/_forever_/Interface/AddOns/`.
2. Coming from CraftPath (before 2.1)? Delete the old `CraftPath` folder first. Its saved settings don't carry over.
3. Restart the game, then open a profession window, click the minimap button or type `/craftify`.

## Commands

| Command | What it does |
|---|---|
| `/craftify` | Opens or closes the window |
| `/craftify practice` | Hands-on walkthrough for one profession |
| `/craftify fish` | Fishing page |
| `/craftify fishmap` | Fishing overlay: always on, or only while Fishing is picked |
| `/craftify auctionator` | Sends the shopping list to Auctionator |
| `/craftify workshop` | Workshop window (optional, off by default) |
| `/craftify pause` / `resume` | Stops or resumes every prompt, banner and arrow |
| `/craftify fit` | Lists any text cut off in your language and font |
| `/craftify perf` | Notes anything Craftify does that takes over 30 ms; type it again for the list, `/craftify perf off` to stop |
| `/craftify about` | Version and copyright |

Everything else is in the window: tabs, Settings (the gear), achievements (the medal) and the report.

## Development

Plain Lua 5.1, no build step. The tests run the add-on against a stubbed game API:

```sh
lua tests/Craftify_test.lua      # planner, prices, writs
lua tests/Craftify_ui_test.lua   # panel, quests, walkthrough, locales
```

Both must end with `ALL PASSED`. They need the locally built data tables, so CI runs `luac5.1` and the safety audit only. The full suite and the simulator run before every release.

More in [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md) and [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md). Bug reports and data corrections are welcome through the issue templates.

## License and credits

- **Code:** [GPL-2.0-or-later](LICENSE), Copyright (c) 2026 Favoritchannel. Copies and changed versions must stay open source under the same licence, keep the copyright notice, and use a different name. Releases before 2.1 were MIT and keep that licence.
- **Release package** (code plus data generated from VMaNGOS): GPL-2.0.
- **Data:** VMaNGOS (GPL-2.0), LibCrafts-1.0 (MIT). See [NOTICE](NOTICE).
- **Fonts:** PT Sans and Philosopher, SIL Open Font License (`Craftify/media/fonts/`).
- **Art:** made for this project.

World of Warcraft and Blizzard Entertainment are trademarks or registered trademarks of Blizzard Entertainment, Inc. Craftify is a fan project, not affiliated with or endorsed by Blizzard Entertainment.
