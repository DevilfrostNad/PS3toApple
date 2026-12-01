# Changelog

## 0.4.2

- Build from an encrypted disc EBOOT.BIN directly. PS3toApple downloads and verifies RPCS3 on first use and prepares the executable in a temporary directory.

## 0.4.1

- Switch the launcher between Russian and English in Settings. Build messages and test reports follow the interface language.

## 0.4

- Inspect additional PRX modules and standalone SPU executables before starting a build.
- Track the current stage, elapsed time and the number of compiled files.
- Preview and save a text report after a failed build or a game launch. Reports include structured diagnostics and selected runtime events.

## 0.3

- Inspect a disc folder, ELF or debug fSELF before compiling. The launcher shows available metadata and a build-space estimate.
- Open a per-game launch report from the library. Standalone Finder launches record their progress, exit result and log.
- Build Signal offline. All four puzzles run as recompiled PowerPC code and save progress through PS3 filesystem calls.

[Full release notes](docs/releases/v0.3.md)

## 0.2.1

- Isolated controller diagnostics from launcher navigation, including the Options button. Held inputs must be released before menu navigation resumes.

## 0.2

- Added the console-style library, game artwork, controller navigation and live input diagnostics.
- Added shared and per-game launch settings for display, antialiasing, sound, keyboard input and PS3 system language.

## 0.1

- Introduced standalone game export for Apple silicon, a bundled PPU test, and the Basic Water homebrew build option.
