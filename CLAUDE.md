# Bloodgrove, for whoever works on it next

A viking horde survivor in Blood with a small C engine. Read this, `docs/PROGRESS.md` and `git log`, and you know what the last person knew.

## Commands

- `.\build.ps1` or `./build.sh`: fetch, bake sound if its recipe changed, build to `out/`. `-Run`, `-Test`, `-Dist` on Windows; `run`, `test`, `dist` on Linux.
- `blood check game` takes about four seconds. Run it constantly. `blood test game --engine vm` runs the tests.
- `out/bloodgrove --verify 12`: plays runs twice in parallel and fails if any pair ends differently. Run it after touching `game/sim`.
- `out/bloodgrove --sim 200 --weapons`: unattended runs on every core, with tables per hero, god, weapon, relic, gift and killer. `--new` plays as a fresh save. `--hero`, `--first`, `--limit`, `--oaths MASK` narrow it. `--voyages 10 --yard 0..5` does the same for the sea.
- `out/bloodgrove --bench 5 --stress 500 --warp 30 --god`: frame and tick times at 2560x1440.
- `out/bloodgrove --shot x.png`: a picture of any state, offscreen. Combine with `--seed --warp SECS --phase NAME --realm --hero --give 0,1,100,200 --showcase 0..31 --rich --quality --yaw --pitch --turn DEG --dist --w --h`. `--showcase` frames the creature (0 to 23 foes, 24 to 31 heroes) and there `--dist` counts tenths of its height; `--wide` keeps the normal camera. `--burst N --every K` writes a run of pictures, and `tools/sheet.py` tiles them.
- `blender -b --factory-startup --python-exit-code 3 --python tools/models.py -- [regex | i/n | -]`: carves the parts whose name matches (or shard i of n, which does not pack; `-` packs what is cached), then writes `pkg/engine/models.pack` and `game/render/parts.blood`. Everything takes about five minutes in six shards. Only needed after a change to the models.
- At sea: `--sea 0..4` starts a voyage, with `--at off|isle|stone|tale|quiz|find|fish|race|warden|edge|home|sunk`, `--isle N`, `--find N`, `--wrath 0..9`. In a hunt `--fame 0..8` and `--oaths MASK`. Screens: `--phase chart|yard|crew|hoard|tales|catch|oaths|boasts` and the older ones.
- `out/bloodgrove --film x.bgra --listen x.wav --secs N`: the bot plays and picture and sound are written in step, 30 frames a second, with the seconds worth cutting to printed. `tools/shorts.json` holds the scripts, `tools/voices.py` speaks them and `tools/shorts.py film|cut` makes the clips.
- For filming: `--clean` hides the interface, `--ship N` sets every longship upgrade to level N, `--phase at --site K` stands next to a chest, trader or anvil, `--phase moon` and `--phase ghost` stage those moments, `--orbit DEG` turns the camera.
- Live flags: `--autopilot --trace --save DIR/ --windowed --novsync --mute --no-input --exit-after SECS --loop --name`.

## Layout

- `pkg/engine`: one C file and the shaders. Window, input, GPU, mixer. It takes flat arrays and knows no game rules. Keep it that way.
- `tools/sculpt.py` and `tools/models.py`: the carving kit and every part. A part has three levels of detail (hero and close up, normal, far and shadows), painted corners and a material per corner that the shader gives its grain.
- `pkg/sound`: the score and every effect as code. Runs at build time and writes `sound.pack`.
- `game/data`: tables. New content starts here.
- `game/sim`: the rules, 60 ticks a second. Nothing here may read the clock, the screen or the save, and all chance goes through `s.rng`. It tells the outside world what happened through `s.events`.
- `game/voyage`: the sea. `sea.blood` holds its rules under the same law as `game/sim` (it borrows a `Sim` for the hero and the ground), `lore.blood` the myths, treasures and upgrades, `crew.blood` who comes along, `sea_view.blood` the look, `sea_ui.blood` and `port_ui.blood` the screens.
- `game/render`: turns a `Sim` into instances, lights, decals and particles. `view.blood` holds everything that moves only for show.
- `game/ui`: immediate mode screens. `game/app`: saves, settings, input, the loop, the mixer.

## Traps in Blood

- Untyped number literals inside `if` and `match` arms need a suffix or an annotated `let`.
- A trailing closure cannot sit in a condition. Bind it to a `let` first.
- Running `blood check` while the tests run cancels some of them. One at a time.
- Integer overflow and bad indexes stop the program. Never remove from a list that a caller further up may be walking: mark the item and `retain` it after the loop.
- `std.os.args()` does not include the program's own name.
- `Vec.remove` can fail, `Vec.insert` too. `sort_by` wants an ordering, not a bool.
- On Windows the native test engine cannot find the engine's DLLs, and the VM engine stops at 64 MB. A test that runs too long also ends with "trap 7" and no verdict. That is why determinism, of hunts and voyages, is proven by `--verify` and not by a test.
- Boasts are saved by their place in the list. Only ever add at the end.

## Rules for the look

- Dark Norse saga, stylised and sculpted but never low poly: no visible facets, no bare spheres and cylinders for anything the player looks at. Cold mist and warm fire. Effects are light, not white: keep the ground visible through them, and keep the camera shake gentle. Danger is red, always, and drawn over the player's own effects. Blood on the ground is dark and dull, danger is bright: keep the two apart.
- Look at a picture before calling anything visual done.
- No glow on interface elements. Flat fills, hairlines, plain shadows. No dashes in copy, no exclamation marks, dry jokes only.
- Nothing from outside the repo except fonts with an open licence.

## Git

Work on `viking-aaa`. Never push to `viking-game` or `main`; Mikku decides about merging. Do not file issues upstream without asking. No binaries in commits, with one exception: `pkg/engine/models.pack`, because a build must not need Blender.
