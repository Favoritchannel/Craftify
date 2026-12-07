# Security policy

Craftify runs inside the game's add-on sandbox. It has no internet access, no file access outside the game's own saved variables, and no automation. The README's [Safety](README.md#safety) section lists exactly what it may and may not do, and [`tools/safety_audit.py`](tools/safety_audit.py) checks that on every push.

## Reporting a problem

Please report it through GitHub's **private vulnerability reporting** (Security tab → "Report a vulnerability"), not in a public issue. Include the version (from the add-on's About line, `/craftify about` or `Craftify.toc`), what you did, and what happened.

Examples of what to report:

- anything that could make the add-on act for the player (buy, post, craft, cast, move, trade or chat without a click);
- automatic chat that reaches say, yell or a chat channel;
- anything that leaks data from the player's saved variables, or Workshop messages carrying more than craftable items and prices;
- a tool in `tools/` that reads anything other than the files named in its usage line, or sends data anywhere.

Confirmed issues are fixed in the next release and noted in the [changelog](CHANGELOG.md).

## Supported versions

Only the latest release gets fixes.
