# Progress

## Done

- Engine: SDL3 and wgpu, Vulkan and Direct3D 12, one C file. Cascaded shadows, HDR, bloom, ambient occlusion, fog, light shafts, clustered lights, GPU particles, distortion.
- Models: 181 parts carved as distance fields in code and thinned by Blender, three levels of detail each: every foe, hero, weapon, spell, tree, rock and standing stone.
- Simulation at a fixed 60 ticks with interpolated drawing, separate from rendering and input.
- Content: 8 heroes, 13 weapons with an evolution each, 24 gifts, 43 relics, 7 gods, 4 realms, 18 kinds of foe, 6 bosses, altars, trader, chests, urns, 100 boasts, 8 longship upgrades, daily hunt.
- Screens: title, heroes, longship, boasts, codex, settings with rebinding, cards, pause, results. Mouse, keyboard and controller.
- Saves: versioned, checksummed, written atomically, with a backup.
- Sound: 183 baked one-shots and 30 loops, music in six layers and a weather bed per realm, mixed live by what is happening.
- Balance runs, determinism check, build scripts, packages, CI.

## Cut

- Hidden caves. A mound with a door is scenery.
- Online co-op, out of scope from the start.

## Decisions

- The old renderer and the vendored `ui` package are gone. The new engine replaced both.
- `sound.pack` is baked, not committed. It is 83 MB because it is plain samples. Compressing it would cost a decoder and save about 20 MB of download.
- A run lasts eight minutes a realm. Staying for Ragnarok is allowed and gets 30% harder with every wave, so leaving is right sooner or later.
- Silver buys choices and never strength.
- The same seed gives the same run, and CI has seen Windows and Linux end on the same fingerprint. Another compiler version may round differently, so the daily hunt is only sure to match between people on the same build.
- The exe gets its icon and windowed flag after linking (`tools/brand.ps1`), because Blood 0.0.25 has no setting for either.
- `models.pack` is committed (12 MB) so that nobody needs Blender to build the game.
- Camera shake takes the strongest shock and never adds them up, and spell light is capped, so a full build stays readable.

## Measurements

Laptop: i7-10750H, RTX 2060, Vulkan, High quality, 2560x1440, offscreen.

Three runs of `--bench 6 --stress 500 --warp 30 --god`, 402 foes alive on average because the bot keeps killing them. Right before, the same laptop ran the build without the sculpted models, to tell a slower game from a warmer laptop:

| | p50 | p99 | without the models, p99 |
|---|---|---|---|
| Simulation tick | 0.13 to 0.14 ms | 0.26 to 0.31 ms | 0.27 to 0.29 ms |
| CPU frame | 1.5 ms | 2.2 to 2.7 ms | 2.9 to 3.0 ms |
| GPU frame | 7.2 to 8.6 ms | 10.3 to 13.4 ms | 9.8 to 10.9 ms |

The target was a p99 frame under 8.3 ms with 500 foes. The simulation target (2 ms) is met with a lot to spare. The frame target is missed on High: the GPU's p99 is 2 to 5 ms over, and a hot laptop has been seen at 17.7 ms. Medium is closer: GPU p50 6.3 ms, p99 8.9 ms, on a warm laptop.
The old renderer took 13 ms for its scene at 1280x800 on the same machine.

208 balance runs: all see the first jarl fall, 62% leave the first realm, 35% reach Muspelheim, 12% Helheim, 9% win. Every starting weapon lands between 82% and 114% of the average.

## Not tested

- Nobody has played it on Linux. CI builds it there, checks determinism and draws a frame on a software renderer.
- No physical controller has been used on it.
- Nobody has listened to the sound yet. It was checked by loudness, spectrum, clicks and loop seams.
- No AMD or Intel graphics card.

## Next

- Tune sounds by ear.
- Play it with a controller.
