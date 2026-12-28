# Bloodgrove

A third-person viking horde survivor, written in [Blood](https://github.com/anomalyco/blood). The dead have the hill. You have an axe.

Your weapons swing on their own. You run, hop, surf downhill on your shield, choose a god, build something unreasonable, beat the guardian and cross the bridge to the next realm before Ragnarok catches up.

![A hunt](docs/shots/hunt.jpg)
![Muspelheim](docs/shots/muspelheim.jpg)
![A Jotun](docs/shots/models.jpg)
![The longship](docs/shots/title.jpg)
![At sea](docs/shots/sea.jpg)

Eight heroes, thirteen weapons that all evolve and never stop levelling, thirty two gifts, sixty three relics that stack, seven gods, four realms, eighteen kinds of foe, six guardians and jarls, a longship with thirty three upgrades and two hundred and thirty eight boasts to make true. If you die, your ghost waits for you in the next run.

Then take the longship out. Five seas, sea monsters, races, thirty treasures to dig up, twelve people from the sagas to crew her, and thirty five rune stones that each tell a real Norse myth and say which old book it comes from. Every model, animation, sound and note of music is made in code.

## Play it

Take the newest build from the [Actions page](https://github.com/mikkurogue/bloodgrove/actions), unpack it and start `bloodgrove`. It needs a graphics card with Direct3D 12 or Vulkan. The controls are in [PLAY.txt](docs/PLAY.txt).

## Build it

You need [Blood 0.0.25](https://github.com/anomalyco/blood) on your PATH. The first build also downloads the pinned native libraries, checks their hashes and bakes the sound, so it takes a few minutes. After that it takes seconds.

Windows, with LLVM 19 or newer and the Visual Studio C++ build tools:

```powershell
git clone -b viking-aaa https://github.com/mikkurogue/bloodgrove; cd bloodgrove; .\build.ps1 -Run
```

Linux, with Clang 19 or newer, CMake and the development packages listed in [build.yml](.github/workflows/build.yml):

```sh
git clone -b viking-aaa https://github.com/mikkurogue/bloodgrove && cd bloodgrove && ./build.sh run
```

`.\build.ps1 -Dist` and `./build.sh dist` pack a build for someone else into `dist/`. `-Test` and `test` check and test first.

## Work on it

[CLAUDE.md](CLAUDE.md) explains how the code is laid out, how to take pictures of any state, and what to watch out for in Blood. [docs/PROGRESS.md](docs/PROGRESS.md) has what is done, what is not, the decisions and the measurements.

SDL, wgpu-native, stb_truetype and the two fonts belong to their authors. See [LICENSES.txt](docs/LICENSES.txt).
