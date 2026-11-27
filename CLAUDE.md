# CLAUDE.md

## Git workflow

- After each build-order step works in playtest, commit with a clear message.
- Never commit without me confirming the playtest passed.
- When I say "commit this", write the commit message yourself.
- Use a branch for risky features (e.g. `git checkout -b trading`); merge once it works.
- Tag releases when publishing (e.g. `git tag v1.0`).

## Studio side

Git only tracks the Rojo-synced scripts. Anything built by hand in Studio lives in the
place file, which is not committed (`*.rbxl` / `*.rbxlx` are ignored). Back it up via
Creator Hub version history and File → Save to File As, stored outside this repo.
