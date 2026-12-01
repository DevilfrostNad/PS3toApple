# Build and test PS3toApple

Use an Apple silicon Mac with macOS 14 or later, Xcode or Command Line Tools, Git, CMake and Python 3.10 or later. Run the following in the root of the checkout. Choose a new output path on each build.

```sh
PYTHON="$(command -v python3)" ./rebuild.sh ./build/PS3toApple.app
codesign --verify --deep --strict ./build/PS3toApple.app
```

The script fetches four exact dependency revisions, applies the integration patch to ps3recomp, compiles the arm64 runtime and links the Swift launcher. The bundled build tools and local signing step are also used for exports from the GUI. A complete developer build needs network access to GitHub. Building Signal from the packaged app works offline.

## Check the release

```sh
python3 -B Tests/test_disc_self.py
python3 -B Tests/check_release.py ./build/PS3toApple.app
xcrun swiftc -parse-as-library InterfaceLanguage.swift Controllers.swift Tests/ControllerRouting.swift -o ./build/controller-check
./build/controller-check
xcrun swiftc -parse-as-library InterfaceLanguage.swift TestReport.swift Tests/TestReports.swift -o ./build/report-check
./build/report-check
Tests/check_language.sh ./build/PS3toApple.app
```

The release check builds Signal into a temporary directory, tests invalid inputs, plays the four puzzles, relaunches the game with the saved level, and checks both normal and failed termination records. The release check also verifies cleanup after abrupt launcher exit and termination of a guest that ignores SIGTERM. Finder launches use quiet event tracing by default. Use `PS3_VERBOSE=1` to capture per-event diagnostics. The controller check uses two virtual controllers to exercise exclusive input capture and disconnect handling.

## Export a game from the command line

```sh
builder="./build/PS3toApple.app/Contents/Resources/build.sh"
"$builder" --inspect "/path/to/PS3_GAME"
"$builder" "/path/to/PS3_GAME" "/path/to/My Game.app"
```

The first command prints input metadata as JSON. The second runs the same exporter as **Собрать приложение…** in the UI. Keep the output outside the source game folder and choose a new app name.

To compare the experimental ARM64 integer-to-float conversions in recompiled SPU jobs, export a second copy with `PS3TOAPPLE_SPU_NEON_CONVERT=1 "$builder" "/path/to/PS3_GAME" "/path/to/Conversion Test.app"`. The game's `Contents/Resources/Build.json` records this choice under `spu_neon_convert`. Normal exports use the scalar conversions.

Graphical exports cache translated Metal shader source under `~/Library/Caches/<game bundle ID>/MetalShaders`. To measure a cold launch, run `Contents/MacOS/Launch` with `PS3RECOMP_MSL_CACHE` set to an empty temporary directory. Reuse that directory for the warm launch. An empty environment value disables disk caching. Measure gameplay separately once both runs reach the same scene.

## Source layout

- `PS3toApple.swift`, `ConsoleViews.swift`, `Controllers.swift` and `Library.swift` implement the library and launcher UI.
- `BuildModel.swift`, `preflight.py`, `build.sh` and `builder.py` validate the input and export each game.
- `GameMain.swift`, `TextGameWindow.swift`, `LaunchOptions.swift`, `RunRecord.swift` and `GameReport.swift` implement standalone launches, the text display, settings and reports.
- `rebuild.sh`, `runtime.patch` and `package.py` assemble the developer build. `make_signal.py` and `make_sample.py` generate the original test inputs.

## Publish a release

Create a release note in `docs/releases/vX.Y.md`. The app version in `package.py` must match the tag. A `vX.Y` tag pushed to GitHub starts the release workflow, which checks out that revision, builds and tests the app on Apple silicon, then attaches the macOS ZIP and its SHA-256 checksum to the release. GitHub provides source archives for the same tag.
