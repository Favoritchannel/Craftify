# Data policy

Craftify's game data must come from sources we are allowed to use and share. It is built clean-room: nothing is copied from other add-ons, guide sites or databases whose terms forbid it.

## What we use

| Source | How | Licence |
|---|---|---|
| The game's add-on API in the player's own client | `Collect.lua` reads what the game shows in windows the player opens: profession, trainer and merchant windows. Names of items, spells and zones come from the client at run time. | The player's own game |
| [VMaNGOS](https://github.com/vmangos/core) world database | Drops, farming and fishing sources, spawns, trainers, vendor goods and classic recipe data. The snapshot used is named in each generated file's header. | GPL-2.0, credited in [NOTICE](../NOTICE) |
| [LibCrafts-1.0](https://github.com/refaim/LibCrafts-1.0), Vanilla data | Classic recipe products, reagents, learn skills and recipe items. | MIT, credited in [NOTICE](../NOTICE) |
| Facts checked in game | A correction in `Fixes.lua` cites what was seen in game or a player's screenshot. | — |

## What we don't use

- **Other add-ons' data, guide sites and fan databases.** We don't scrape, mirror or copy them, and the add-on doesn't link to them.
- **Anything extracted from the game client's files.**

## Why the repository has no `Data_*.lua`

The data tables are generated locally from the sources above, and each player's collector keeps improving their own copy. The repository holds the code, tests and tools, so anyone can check how the data is used and verified. Generated files that use VMaNGOS data carry its GPL-2.0 licence in their header.

## Reporting a data error

Open a **Data correction** issue with a screenshot from the game. It can show a trainer's list, a merchant's goods, or a recipe's tooltip or colour. A screenshot is evidence we can use. A link to another database is not.
