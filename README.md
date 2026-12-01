<div align="center">
  <img src="docs/images/icon.png" width="88" alt="">
  <h1>PS3toApple</h1>
  <p>Build a compatible PlayStation 3 game into a standalone app for your Mac.</p>
  <p><a href="https://github.com/DevilfrostNad/PS3toApple/releases/latest"><strong>Download for Apple silicon</strong></a> · <a href="README.ru.md">Русский</a> · <a href="BUILDING.md">Build from source</a></p>
  <p><img alt="macOS 14 or later" src="https://img.shields.io/badge/macOS-14%2B-252c38"> <img alt="Apple silicon" src="https://img.shields.io/badge/Apple_silicon-arm64-385985"> <a href="LICENSE"><img alt="MIT license" src="https://img.shields.io/badge/license-MIT-285c53"></a></p>
</div>

![PS3toApple library with Basic Water selected](docs/images/library.jpg)

PS3toApple takes a PS3 executable, recompiles it for Apple silicon and packages the game and its runtime in a macOS application. You can launch the result from Finder or keep it in the launcher's controller-friendly library. Open the gear icon and choose **Настройки → Язык интерфейса → English** to switch the launcher to English. The choice applies immediately and is remembered. The PS3 system language has its own setting.

**Version 0.4.13** reduces background CPU and log traffic. Finder launches keep a run report and skip the high-volume event and wait traces by default. Newly exported games stop when their launcher quits or is force-quit. During the inFamous save-load test on M2, the log shrank from 642 kB to 71 kB up to the same load-complete message. Rebuild an older export to pick up these changes.

## Try a game in a few minutes

1. On an **Apple silicon Mac running macOS 14 or later**, install Xcode or its Command Line Tools and Python 3.10 or later. These tools are needed on the Mac that builds the game. A Mac running an exported game only needs Apple silicon and macOS 14 or later.
2. Download **PS3toApple-macOS-arm64.zip**, extract it and open **PS3toApple**. The app uses a local ad hoc signature. [Latest release](https://github.com/DevilfrostNad/PS3toApple/releases/latest)
3. Open **Сборка** (Build), choose **Сигнал** (Signal), then **Собрать приложение…** (Build app). Save the new application. This four-puzzle homebrew game builds offline.
4. Open **Игры** (Games), select Signal and press **Играть** (Play). Solve the first puzzle, close the game and open the exported app from Finder to resume.

## Bring your own game

Drop the disc folder containing `PS3_GAME`, the `PS3_GAME` folder itself, a decrypted PS3 PowerPC ELF64 executable, or a debug fSELF onto the launcher. Use the complete folder for games with external assets. For a disc with an encrypted application SELF at `USRDIR/EBOOT.BIN`, the builder downloads a pinned official RPCS3 build on first use (36 MB on macOS 15+, 58 MB on macOS 14), checks its SHA-256, and decrypts a temporary copy. Later builds reuse the cached download. Extract ISO and PKG containers beforehand.

The build screen checks the executable and available space and reads the title, version and serial from `PARAM.SFO` when present. New exports appear in the library. Use **+** to add an existing PS3toApple export.

## What has been tested

- **Signal** — built from a PS3 game folder, played through all four puzzles, saved progress and resumed the second puzzle after a Finder relaunch. Its PowerPC source generator ships in this repository.
- **Basic Water 2.0.0** — reached the flight screen at 1280 × 720, rendered through Metal, responded to throttle input and exited normally. The demo option downloads the author's pinned homebrew release and checks its SHA-256. [Basic Water release](https://github.com/utkuhalis/ps3-homebrew/releases/tag/v2.0.0)
- **inFamous, European disc BCES00609 01.00** — disc installation, the opening mission, controller input, saving and reading a 32 KiB save on a fresh launch have been tested. On Apple M2 at 1280 × 720, **0.4.12 displayed 12.17 new frames/s** during movement in the crater. The slowest rolling second contained eight displayed frames. In a separate comparison the GPU completed 14.16 frames/s with 2,048 render records per submission and 11.94 with 8,192. Two control launches stalled before the crater. Later missions, campaign completion and sustained 30 FPS are unverified.
- Other retail games need individual checks for the PRX modules, SPU workloads and system functions they use. Each graphical export caches translated Metal shaders across launches. [Version history and measurements](CHANGELOG.md)

![Basic Water flight screen rendered on Metal](docs/images/basic-water-metal.png)

## Controls and launch reports

Use the D-pad or left stick to navigate, × to select, ○ to go back and L1/R1 to switch sections. **Контроллеры → Проверка ввода** shows buttons, sticks and triggers in isolation. Leave the test with Esc or the on-screen finish button.

Set display, antialiasing, audio, keyboard input and PS3 system language globally or per game. Open **… → Отчёт запуска** to see the last launch time, first graphics frame or text screen, exit result and log. You can mark gameplay as tested after playing it yourself.

The launcher lists additional PRX modules and standalone SPU programs in the build screen. During export, the screen shows the stage, elapsed time and number of compiled files. After a failed build or a game launch, choose **Сохранить отчёт о тесте…** to preview a text report and save it locally.

## Project

The SwiftUI launcher and packaging tools use **ps3recomp** for static recompilation and runtime support. SDL2 handles game input. glslang and SPIRV-Cross are part of the shader toolchain. NX2Apple inspired the launcher workflow and the layout of this project page. [ps3recomp](https://github.com/sp00nznet/ps3recomp) · [NX2Apple](https://github.com/LNPANDY/NX2Apple)

[Release notes](CHANGELOG.md) · [Build and test](BUILDING.md) · [Russian user guide](docs/guide.ru.md) · [Report an issue](https://github.com/DevilfrostNad/PS3toApple/issues/new/choose) · [MIT license](LICENSE) · [Third-party notices](THIRD_PARTY.md)
