# Track <id>: <title>

Copy this file to `docs/hd/tracks/<track>.md` (e.g. `docs/hd/tracks/t4b.md`); crops and
before/after images go in `docs/hd/tracks/<track>/` (both are the track's own files,
docs/hd/OWNERS.md). Keep it short: numbers and pictures over prose. A reviewer reads this
page and `game/tools/hd/check_owners.sh <track>` before anything else.

## Converted

| Element | Files (owned) | 1x path kept? | Notes |
|---|---|---|---|
| e.g. Prism Gecko body | scripts/enemies/prism_gecko.gd `_draw_hd` | yes, `_draw` when `_hd` is false | |

What is NOT converted yet, and why.

## Decisions

Every choice another track or the next session needs to know: palette keys added to
`scripts/hd/palettes/<file>.gd`, reserved hues used, energy-rule exceptions (HD_WORLD.md
§2.6), cache keys, anything that deviates from HD_WORLD.md (with the reason).

## Numbers

| Measure | Before | After | Budget (HD_WORLD.md §7) |
|---|---|---|---|
| Frame time, boss room, 2940x1846 (ms) | | | |
| Cached meshes / bakes on stage load | | | |
| Atlas size (px), VRAM (MB) | | | |
| Suites (counts) | | | equal to base |

## Crops

At 100 % (one device pixel per image pixel) from `--view=2940x1846` captures made with the
track's capture set `tools/hd/shots/<track>.gd`:

    godot --fixed-fps 60 --path game -- --hdshots=/abs/out --view=2940x1846 --hd-set=<track>

![before / after](<track>/before_after.png)

## Checks

- `godot --headless --path game -s res://tests/hd_<track>_test.gd`: N passed
- `godot --headless --path game -s res://tests/hd_kit_test.gd`: N passed
- `game/tools/hd/check_owners.sh <track>`: all owned (or each exception named)
- Suites (counts equal to the base): run_tests ..., flowcheck ...
