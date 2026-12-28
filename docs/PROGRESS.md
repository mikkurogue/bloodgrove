# Progress

## Done

- Engine: SDL3 and wgpu, Vulkan and Direct3D 12, one C file. Cascaded shadows, HDR, bloom, ambient occlusion, fog, light shafts, clustered lights, GPU particles, distortion.
- Models: 189 parts carved as distance fields in code and thinned by Blender, three levels of detail each: every foe, hero, weapon, spell, tree, rock, standing stone, chest, anvil and the longship. People are built like people: about six heads tall, long legs, real calves.
- Simulation at a fixed 60 ticks with interpolated drawing, separate from rendering and input.
- Content: 8 heroes, 13 weapons with an evolution each, 32 gifts, 63 relics, 7 gods, 4 realms, 18 kinds of foe, 6 bosses, altars, trader, locked chests, anvil, urns, 160 boasts, 25 longship upgrades in seven ranks you can see on the ship, hero mastery to 50, a twelve notch difficulty horn, daily hunt.
- Nothing runs out. Weapon and gift levels have no end (weapons wake at 20, 40, 70 and 110), relics stack, cards come in five rarities that follow luck, and unwanted cards can be banished for the run.
- Blood moons, champions, and the ghost: the hero of your last failed hunt walks the realm where they fell, carrying a relic you can win back.
- The camera backs away by itself as weapons grow.
- The results screen writes a three line verse about the run and can start the same land again.
- Screens: title, heroes, longship, boasts, codex, settings with rebinding, cards, pause, results. Mouse, keyboard and controller.
- Saves: versioned, checksummed, written atomically, with a backup.
- Sound: 183 baked one-shots and 30 loops, music in six layers and a weather bed per realm, mixed live by what is happening.
- Balance runs, determinism check, build scripts, packages, CI.

## Cut

- Hidden caves. A mound with a door is scenery.
- Online co-op, out of scope from the start.
- Letting stream chat vote on cards. It needs a network connection in the engine and an account to test it with.
- Steam achievements. The 160 boasts are ready to become them once there is an app id.

## Decisions

- The old renderer and the vendored `ui` package are gone. The new engine replaced both.
- `sound.pack` is baked, not committed. It is 83 MB because it is plain samples. Compressing it would cost a decoder and save about 20 MB of download.
- A run lasts eight minutes a realm. Staying for Ragnarok is allowed and gets 30% harder with every wave, so leaving is right sooner or later.
- Silver used to buy only choices. It now buys small strength too, because the first players asked for more to work towards. The finished ship is worth about 70% more damage and about twice the health of a new hero, and the horde was hardened to match.
- Every multiplier multiplies every other, so past twenty times the starting damage the total bends (`tame` in `stats.blood`), and after minute twelve the horde grows faster every minute. Without those two a finished build stopped being a fight.
- Weapon width, count and speed settle at a limit while damage keeps growing, so the screen and the frame rate survive any build.
- Escape closes the pause screen and opens it, so whoever handles a press eats it (`Pad.eat`). Two screens answering the same press is what made pausing look broken.
- The same seed gives the same run, and CI has seen Windows and Linux end on the same fingerprint. Another compiler version may round differently, so the daily hunt is only sure to match between people on the same build.
- The exe gets its icon and windowed flag after linking (`tools/brand.ps1`), because Blood 0.0.25 has no setting for either.
- `models.pack` is committed (12 MB) so that nobody needs Blender to build the game.
- Camera shake takes the strongest shock and never adds them up, and spell light is capped, so a full build stays readable.

## Measurements

Laptop: i7-10750H, RTX 2060, Vulkan, High quality, 2560x1440, offscreen.

On 27 December, with 402 foes on screen and nothing else running: tick p99 0.3 ms, CPU frame p99 2.7 ms, GPU frame p50 7.2 to 8.6 ms and p99 10.3 to 13.4 ms. The target was a p99 frame under 8.3 ms with 500 foes. The tick meets it easily, the GPU on High does not. Medium was closer, p50 6.3 ms and p99 8.9 ms.

The build after that has not had a quiet machine. On 28 December another game was using the same graphics card, so only the comparison means anything: run back to back in that state, the build of the day before took 24.6 ms of GPU time at p50 and this one 15.8 ms. Measure again on an idle machine before quoting a number.

Balance, played by the bot. Everything unlocked, 60 runs: half are over by 10:41, 33% leave the first realm, 23% reach Muspelheim, 6% Helheim, 3% win. A fresh save, 40 runs, measured just before the last damage limits went in: half are over by 11:18, 37% leave the first realm, none win. Before this pass the bot won 9%, and people found the game far too easy.

## Not tested

- Nobody has played it on Linux. CI builds it there, checks determinism and draws a frame on a software renderer.
- No physical controller has been used on it.
- Nobody has listened to the sound yet. It was checked by loudness, spectrum, clicks and loop seams.
- No AMD or Intel graphics card.
- The new difficulty has only been played by the bot. How hard it feels to a person is open.

## Next

- Tune sounds by ear.
- Play it with a controller.
