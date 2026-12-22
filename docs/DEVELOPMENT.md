# Development

## Requirements

- A Lua 5.1 interpreter for the tests and simulators.
- Python 3.10+ for the tools. They use the standard library only.
- The locally built `Data_*.lua` tables, from the pipeline described in [ARCHITECTURE.md](ARCHITECTURE.md).

## Run

```
lua tests/Craftify_ui_test.lua        # UI and quest logic: must end with ALL PASSED
lua tests/Craftify_test.lua           # planner and pricing: must end with ALL PASSED
ITEMS=scan/Data_Items.lua lua sim/sim300.lua all 2 P0   # every profession 1 -> 300, 2 seeds, on a price scan
```

`ITEMS` points at a copy of `Craftify/Data_Items.lua` whose third column (auction price) is filled from an auction scan; the bundled file ships with no auction prices. Without it the run still works on estimates, but Tailoring stops at 280: its last patterns come only from the auction or drops.

More simulator options (see the header of `sim/sim300.lua`): `START=125` installs the add-on at that skill, `STOPS=75,225` logs the player out at those skills and back in `AWAY` days later, `DRIFT=15` moves the prices by up to that percent while away.

Run everything from the repository root: the scripts load `Craftify/Craftify.toc` by that path.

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
