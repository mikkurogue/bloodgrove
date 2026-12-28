# Progress

## Done

- Engine: SDL3 and wgpu, Vulkan and Direct3D 12, one C file. Cascaded shadows, HDR, bloom, ambient occlusion, fog, light shafts, clustered lights, GPU particles, distortion.
- Models: 216 parts carved as distance fields in code and thinned by Blender, three levels of detail each: every foe, hero, weapon, spell, tree, rock, standing stone, chest, anvil and the longship. People are built like people: about six heads tall, long legs, real calves.
- Simulation at a fixed 60 ticks with interpolated drawing, separate from rendering and input.
- Content: 8 heroes, 13 weapons with an evolution each, 32 gifts, 63 relics, 7 gods, 4 realms, 18 kinds of foe, 6 bosses, altars, trader, locked chests, anvil, urns, 238 boasts, 25 longship upgrades in seven ranks you can see on the ship, hero mastery to 50, a twelve notch difficulty horn, daily hunt.
- The voyage, a second game inside the first (`game/voyage`). You steer the longship yourself over real waves: speed, turning, jumps off the crests, clean landings that chain, a surge, ramming, a crew that throws spears. Five seas, each with seven islands, raiders and serpents, a warden, a race, fishing, wrecks, whirlpools and a raven that finds the nearest thing worth finding. The longer you stay the angrier the sea gets, and the better it pays. Sail home to keep it all; sink and most of it goes down.
- 35 rune stones, each with a true myth and the old text it comes from, and a riddle game that asks about them. 30 treasures with five ranks each that can be worn in every hunt, 10 fish, and a hoard to walk past them in. Eight shipyard upgrades with five ranks, and a crew of twelve people from the sagas who join because of what you have done; three fit on the ship.
- Skill in the hunt: a dash as the blow lands is a perfect dodge (time slows, the dash comes back, the next blows bite), dropping out of the air is a slam that grows with the fall, and both feed a fame meter with eight ranks that fades when you play it safe or repeat yourself.
- Twelve oaths, chosen before a hunt, that take something away and pay for it.
- Boasts tell you when they are nearly true, sit on shelves, and hand out titles.
- Film mode: the game plays itself and writes picture and sound in step, which is where the shorts come from.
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
- Daily bounties. The daily hunt already gives a reason to come back tomorrow, and a list of chores is not a reason to play.
- Swimming. If she sinks, the voyage is over.
- Letting stream chat vote on cards. It needs a network connection in the engine and an account to test it with.
- Steam achievements. The 238 boasts are ready to become them once there is an app id.

## Decisions

- The old renderer and the vendored `ui` package are gone. The new engine replaced both.
- `sound.pack` is baked, not committed. It is 83 MB because it is plain samples. Compressing it would cost a decoder and save about 20 MB of download.
- A run lasts eight minutes a realm. Staying for Ragnarok is allowed and gets 30% harder with every wave, so leaving is right sooner or later.
- Silver used to buy only choices. It now buys small strength too, because the first players asked for more to work towards. The finished ship is worth about 70% more damage and about twice the health of a new hero, and the horde was hardened to match.
- Every multiplier multiplies every other, so past twenty times the starting damage the total bends (`tame` in `stats.blood`), and after minute twelve the horde grows faster every minute. Without those two a finished build stopped being a fight.
- At sea the ship is the only thing you control, and it always wants to go. Everything that slows it down (damage, bad landings, turning hard) is a mistake you can learn not to make.
- The myths are told straight from the Eddas and sagas and name their source. Jokes are allowed in the telling and not in the facts.
- What a voyage finds makes hunts easier and what a hunt earns builds the ship, so each game feeds the other. Neither is needed to finish the other.
- Perfect dodges made the bot live nearly twice as long, so the horde was made 5% stronger per step of the curve and the window was narrowed. Skill is meant to be the difference, not the default.
- A red moon lights the sky, not the grass. When the ground was red too, red danger marks could not be seen on it.
- Weapon width, count and speed settle at a limit while damage keeps growing, so the screen and the frame rate survive any build.
- Escape closes the pause screen and opens it, so whoever handles a press eats it (`Pad.eat`). Two screens answering the same press is what made pausing look broken.
- The same seed gives the same run, and CI has seen Windows and Linux end on the same fingerprint. Another compiler version may round differently, so the daily hunt is only sure to match between people on the same build.
- The exe gets its icon and windowed flag after linking (`tools/brand.ps1`), because Blood 0.0.25 has no setting for either.
- `models.pack` is committed (12 MB) so that nobody needs Blender to build the game.
- Light must not pile up: ground fire is painted on instead of added, a storm shows one full strike and flashes the screen once in 1.5 seconds, and trails fade near the lens.
- Whatever fades near the camera does so in dots. The ambient shading skips those dots (`depth.wgsl`), or it blackens what is behind them.
- Camera shake takes the strongest shock and never adds them up, and spell light is capped, so a full build stays readable.

## Measurements

Laptop: i7-10750H, RTX 2060, Vulkan, High quality, 2560x1440, offscreen.

28 December, 467 foes on screen: tick p50 0.17 and p99 0.30 ms, CPU frame p99 2.4 ms, GPU frame p50 8.2 and p99 10.3 ms. The target was a p99 frame under 8.3 ms with 500 foes. The tick and the CPU meet it easily, the GPU on High does not on this card.

Hunts played by the bot, everything unlocked, 60 runs: a tenth are over by 4:30, half by 12:31, a tenth last past 25:56. 43% leave the first realm and 5% win. About 12 perfect dodges a run. A fresh save, 40 runs: half are over by 12:11, 47% leave the first realm, 7% reach Muspelheim, none win.

Voyages played by the bot, ten a sea. With no upgrades it sinks after about 6 minutes in the Skerries, 3 in Aegir's Deep, and one and a half to two in the last three, bringing 140 to 240 silver. The bot sails straight at things and does not dodge, so a person should last longer.

## Not tested

- Nobody has played it on Linux. CI builds it there, checks determinism and draws a frame on a software renderer.
- No physical controller has been used on it.
- Nobody has listened to the sound yet. It was checked by loudness, spectrum, clicks and loop seams.
- No AMD or Intel graphics card.
- Difficulty, on land and at sea, has only been played by the bot. How hard it feels to a person is open.
- The voyage has been sailed by the bot in the live window, not by a hand on the keyboard.

## Next

- Tune sounds by ear.
- Play it with a controller.
