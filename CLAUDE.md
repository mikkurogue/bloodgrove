# Bloodgrove, for whoever works on it next

A viking horde survivor in Blood with a small C engine. Read this, `docs/PROGRESS.md` and `git log`, and you know what the last person knew.

## Commands

- `.\build.ps1` or `./build.sh`: fetch, bake sound if its recipe changed, build to `out/`. `-Run`, `-Test`, `-Dist` on Windows; `run`, `test`, `dist` on Linux.
- `blood check game` takes about four seconds. Run it constantly. `blood test game --engine vm` runs the tests.
- `out/bloodgrove --verify 12`: plays runs twice in parallel and fails if any pair ends differently. Run it after touching `game/sim`.
- `out/bloodgrove --sim 200 --weapons`: unattended runs on every core, with tables per hero, god, weapon, relic, gift and killer. `--new` plays as a fresh save. `--hero`, `--first`, `--limit` narrow it.
- `out/bloodgrove --bench 5 --stress 500 --warp 30 --god`: frame and tick times at 2560x1440.
- `out/bloodgrove --shot x.png`: a picture of any state, offscreen. Combine with `--seed --warp SECS --phase NAME --realm --hero --give 0,1,100,200 --showcase 0..31 --rich --quality --yaw --pitch --dist --w --h`. `--burst N --every K` writes a run of pictures, and `tools/sheet.py` tiles them.
- Live flags: `--autopilot --trace --save DIR/ --windowed --novsync --mute --no-input --exit-after SECS --loop --name`.

## Layout

- `pkg/engine`: one C file and the shaders. Window, input, GPU, mixer. It takes flat arrays and knows no game rules. Keep it that way.
- `pkg/sound`: the score and every effect as code. Runs at build time and writes `sound.pack`.
- `game/data`: tables. New content starts here.
- `game/sim`: the rules, 60 ticks a second. Nothing here may read the clock, the screen or the save, and all chance goes through `s.rng`. It tells the outside world what happened through `s.events`.
- `game/render`: turns a `Sim` into instances, lights, decals and particles. `view.blood` holds everything that moves only for show.
- `game/ui`: immediate mode screens. `game/app`: saves, settings, input, the loop, the mixer.

## Traps in Blood

- Untyped number literals inside `if` and `match` arms need a suffix or an annotated `let`.
- A trailing closure cannot sit in a condition. Bind it to a `let` first.
- Integer overflow and bad indexes stop the program. Never remove from a list that a caller further up may be walking: mark the item and `retain` it after the loop.
- `std.os.args()` does not include the program's own name.
- `Vec.remove` can fail, `Vec.insert` too. `sort_by` wants an ordering, not a bool.
- On Windows the native test engine cannot find the engine's DLLs, and the VM engine stops at 64 MB. That is why determinism is proven by `--verify` and not by a test.

## Rules for the look

- Dark Norse saga, low poly, cold mist and warm fire. Danger is red, always, and drawn over the player's own effects. Blood on the ground is dark and dull, danger is bright: keep the two apart.
- Look at a picture before calling anything visual done.
- No glow on interface elements. Flat fills, hairlines, plain shadows. No dashes in copy, no exclamation marks, dry jokes only.
- Nothing from outside the repo except fonts with an open licence.

## Git

Work on `viking-aaa`. Never push to `viking-game` or `main`; Mikku decides about merging. Do not file issues upstream without asking. No binaries in commits.
