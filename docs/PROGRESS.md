# Progress

## Done

- Engine: SDL3 and wgpu, Vulkan and Direct3D 12, one C file. Cascaded shadows, HDR, bloom, ambient occlusion, fog, light shafts, clustered lights, GPU particles, distortion.
- Simulation at a fixed 60 ticks with interpolated drawing, separate from rendering and input.
- Content: 8 heroes, 13 weapons with an evolution each, 24 gifts, 43 relics, 7 gods, 4 realms, 18 kinds of foe, 6 bosses, altars, trader, chests, urns, 100 boasts, 8 longship upgrades, daily hunt.
- Screens: title, heroes, longship, boasts, codex, settings with rebinding, cards, pause, results. Mouse, keyboard and controller.
- Saves: versioned, checksummed, written atomically, with a backup.
- Sound: 181 baked one-shots and 32 loops, music in six layers and a weather bed per realm, mixed live by what is happening.
- Balance runs, determinism check, build scripts, packages, CI.

## Decisions

- The old renderer and the vendored `ui` package are gone. The new engine replaced both.
- `sound.pack` is baked, not committed. It is 83 MB because it is plain samples. Compressing it would cost a decoder and save about 20 MB of download.
- A run lasts eight minutes a realm. Staying for Ragnarok is allowed and gets 30% harder with every wave, so leaving is right sooner or later.
- Silver buys choices and never strength.
- The same seed gives the same run, and CI has seen Windows and Linux end on the same fingerprint. Another compiler version may round differently, so the daily hunt is only sure to match between people on the same build.
- The exe gets its icon and windowed flag after linking (`tools/brand.ps1`), because Blood 0.0.25 has no setting for either.
- Online co-op is out of scope.

## Measurements

Laptop: i7-10750H, RTX 2060, Vulkan, High quality, 2560x1440, offscreen.

| | p50 | p99 |
|---|---|---|
| Simulation tick, about 500 foes | 0.18 ms | 0.31 ms |
| CPU frame | 2.13 ms | 3.28 ms |
| GPU frame | 5.81 ms | 7.59 ms |
| CPU and GPU one after the other | 8.33 ms | 10.55 ms |

The target was a p99 frame under 8.3 ms. The GPU makes it. The two added together do not, though a live frame overlaps them.
The old renderer took 13 ms for its scene at 1280x800 on the same machine.

160 balance runs: median 23 minutes, all see the first jarl fall, 60% leave the first realm, 10% win. Every starting weapon lands between 84% and 112% of the average.

## Not tested

- Nobody has played it on Linux. CI builds it there, checks determinism and draws a frame on a software renderer.
- No physical controller has been used on it.
- Nobody has listened to the sound yet. It was checked by loudness, spectrum, clicks and loop seams.
- No AMD or Intel graphics card.

## Next

- Tune sounds by ear.
- Play it with a controller.
