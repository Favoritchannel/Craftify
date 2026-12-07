# Architecture

Craftify is a plain Lua 5.1 add-on for WoW Forever (Interface 16001). It ships no libraries and automates nothing; it only talks to LibDataBroker/LibDBIcon and Auctionator at run time when another add-on has loaded them.

## Add-on files (`Craftify/`)

| File | Role |
|---|---|
| `Core.lua` | State, events, the recalculation loop, the auction price check, Auctionator import |
| `Prices.lua` | The pricing context: vendor, auction (your own check / external / snapshot) or own farm; your vendor and trainer price factors |
| `Plan.lua` | The planner. Per skill point it picks the recipe with the lowest expected loss, weighted by up-front capital and the effort per craft. It also handles bad-luck margins, learning costs, tools, and the shopping list with one pooled margin. |
| `Quest.lua` | Turns the plan into stages (one rank chapter at a time), with objectives such as learn, buy, make, craft and sell. Stages stop before a step whose tool or recipe can't be had yet. |
| `UI.lua`, `Theme.lua`, `Locale.lua` | The panel, the tabs, three themes, and text in 7 languages (EN, RU, UA, DE, FR, ES, PT) (each text is checked to fit its box) |
| `Nav.lua`, `FishMap.lua` | World-map and minimap pins, and the on-screen arrow |
| `Disenchant.lua` | Disenchanting as part of the Enchanting route, with buy plans from real auction lots |
| `Writs.lua`, `Market.lua`, `Profit.lua`, `Farm.lua`, `Fishing.lua` | The writs, workshop, profit, farming and fishing pages |
| `RouteChange.lua` | Stability rules: commitments, hysteresis, the change offer and undo |
| `Ledger.lua`, `SellAdvice.lua`, `CraftTime.lua`, `ReportUI.lua` | Spent / sold / net, sell advice for leftovers, crafting time and the report window |
| `Achievements.lua`, `AchievementsUI.lua`, `Announce.lua`, `Cooldowns.lua` | Badges, guild/party/raid announcements (switchable), cooldown reminders |
| `ProfOpen.lua` | The secure "open this profession" button under a quest row (your click, out of combat) |
| `Settings.lua`, `Minimap.lua` | Settings window, minimap button, broker launcher |
| `Onboarding.lua` | The first-run tour and the hands-on walkthrough (`/craftify practice`) |
| `Collect.lua` | The in-game collector (see the data policy) |
| `Fixes.lua` | Hand-checked corrections, each with its reason |
| `Data_*.lua` | Generated game data (not in the repository) |

## Data pipeline (`tools/`)

1. `sv_to_json.lua` reads the collector's data out of the player's SavedVariables. The file is read only, in a sandbox.
2. The local database combines the collector's facts with the credited sources (see [DATA_POLICY.md](DATA_POLICY.md)). Every fact keeps its evidence, and the game wins any disagreement.
3. `export_recipes.py` and `export_vendors.py` write the add-on's tables from the database.
4. `dump_recipes.lua` loads the tables exactly as the game would, for checking.
5. `safety_audit.py` checks the add-on code (see the README's Safety section). It runs in CI on every push.

## Tests and simulation

- `tests/Craftify_ui_test.lua` and `tests/Craftify_test.lua` run the add-on against a stubbed game API (any Lua 5.1, run from the repository root). They need the locally built data tables.
- `sim/sim300.lua` is a player who follows the quests from 1 to 300 in every profession, under several price scenarios. It reports gold spent, the estimate, leftovers, trips and impossible steps.
- `sim/perf.lua` measures the time to plan, build a quest and render.
