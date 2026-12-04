# Development

## Requirements

- A Lua 5.1 interpreter for the tests and simulators.
- Python 3.10+ for the tools. They use the standard library only.
- The locally built `Data_*.lua` tables, from the pipeline described in [ARCHITECTURE.md](ARCHITECTURE.md).

## Run

```
lua tests/CraftPath_ui_test.lua        # UI and quest logic: must end with ALL PASSED
lua tests/CraftPath_test.lua           # planner and pricing: must end with ALL PASSED
lua sim/sim300.lua all 2 P0            # every profession 1 -> 300, 2 seeds, snapshot prices
```

Run everything from the repository root: the scripts load `CraftPath/CraftPath.toc` by that path.

```
python3 -I tools/safety_audit.py .     # must print "safety audit: clean"
```

## CI

`.github/workflows/ci.yml` runs on every push and pull request:

1. `luac5.1 -p` on every Lua file;
2. the safety audit;
3. the two test suites, when the data tables are present. On GitHub they aren't (see [DATA_POLICY.md](DATA_POLICY.md)), so this step only prints a notice. The full tests run locally before every release.

## Rules of the house

- **Information only.** Nothing may click, buy, sell, post, mail or train for the player. Protected actions go only through a secure button the player clicks, never in combat. Automatic chat goes only to guild, party or raid, and can be switched off.
- **Nothing borrowed.** No other add-on's or site's names, data or links. The only exception is the optional Auctionator integration.
- **Every change to the planner or the quests is checked with the simulator.** All professions must still reach 300.
- **New logic comes with a test.**
- **New UI text needs a translation row in `Locale.lua` for RU and UA,** and must pass the text-fit check.
- **Corrections in `Fixes.lua` say why.** Each one cites its evidence: the game or a screenshot.
