# Changelog

## 0.4.13

- Exported games monitor launcher exit through a macOS process notification. They exit when the launcher is killed, including during startup. The launcher forwards ordinary stop signals and terminates an unresponsive game after a three-second grace period.
- Finder launches default to `PS3_VERBOSE=0` so redirecting stderr to the run report does not enable per-event trace logging on guest threads. Explicit overrides and console diagnostics remain available. The latest measured crater FPS is from 0.4.12.
- On an M2, two successive inFamous launches loaded private copies of the same save. Up to the game's load-complete message, the full trace wrote 641,740 bytes including 4,582 port-send messages. The Finder default wrote 70,574 bytes and zero port-send messages. Both rendered a subsequent Metal frame and exited after the launcher was killed.

## 0.4.12

- The verified inFamous profile submits a Metal command buffer after 2,048 render records. In nine alternating ten-second windows during movement in the crater, the M2 completed 14.16 fresh frames/s at 2,048 records, 11.94 at 8,192 and 10.06 at 512. The 2,048-record intervals ranged from 12.9 to 14.9 FPS and the slowest rolling second contained five fresh frames. The source resolution was 1280×720. Screen presentation timestamps were unavailable during these intervals.
- Exported graphical games reuse translated Metal shader source across launches. Each game uses its own directory in the macOS caches folder. The launcher respects an explicit `PS3RECOMP_MSL_CACHE` setting, including an empty value. Concurrent launches write separate temporary files.
- On the M2, translating 96 vertex and 195 fragment shaders captured from inFamous took 1.92 s in a cold process. Three fresh processes loaded the same shaders from disk in 32–38 ms. The output matched byte for byte. A truncated entry triggered a single retranslation.
- In a separate crater run with 2,048 render records, macOS presentation timestamps showed 12.17 fresh frames/s with default SPU rounding and 12.24 with experimental native rounding. The slowest rolling second contained eight and six displayed frames respectively. The default SPU mode is unchanged. Two control launches stalled during the intro and were excluded from crater timings.

## 0.4.11

- Add an experimental export option for the SPU signed and unsigned integer-to-float instructions. Setting `PS3TOAPPLE_SPU_NEON_CONVERT=1` when running the builder translates these instructions with four integer NEON lanes on ARM64. The default uses the previous scalar implementation. The results matched in 16,908,288 lane comparisons across all 256 scales.
- On M2, a batch of 2,097,152 signed four-lane conversions at the two most frequent scales in the generated inFamous job code took 3.02 ms with NEON versus 13.76 ms with the scalar reference (median of four trials each).
- In a 720p window test on the crater route, macOS confirmed 445 new presentations over two complete 14-second intervals with fixed flip pacing, or 15.89 FPS combined. The slowest rolling second in these intervals contained seven new frames. Presentation timestamps were unavailable for the final fixed-pacing interval.
- Across all three fixed-pacing intervals the GPU completed 13.57 fresh frames/s in the experimental build and 16.05 in a separate scalar control run. Screen presentation timestamps were unavailable in the control. This comparison does not establish a gameplay gain from the NEON option.

## 0.4.10

- Initialize fragment shader temporary registers at constant indices on Metal. On the inFamous crater route at 1280×720 on M2, the GPU completed 14.00 fresh frames per second with this change and 10.09 with the previous shader. The slowest rolling second contained 11 fresh frames with the change. Display timing was unavailable for this comparison.
- Compile up to two independent SPU C files concurrently during game export. For six inFamous job modules on M2, both parallel trials finished in under 20 seconds and produced byte-identical objects to the serial build.

## 0.4.9

- Add a per-game PS3 video mode in Settings. Game default preserves the title’s choice. The optional 480p profile advertises a 720×480 widescreen output and presents it at 16:9.
- Fix the guest display mode list layout and HDMI identification. Reuse fragment shader metadata after validating the exact program bytes, including inline constants. Reuse unchanged Metal bindings within a render pass.
- On an M2, the instrumented build using the release rendering path showed 693 new frames in 62.01 seconds of movement in the inFamous crater at 480p, or 11.18 FPS. A 720p control with 0.4.8 averaged 10.74 FPS. The game still uses several 1280×720 internal render targets in 480p mode.

## 0.4.8

- Reuse validated decoded vertices in immutable Metal buffer regions for the verified inFamous profile. Reuse indices when their bytes match and stage changed indices independently. Recorded draws retain the original pages through GPU execution.
- On the M2 crater route at 1280×720, two runs of the same instrumented executable averaged 9.74 FPS with the mesh cache off and 10.66 FPS with it on. The 99th-percentile frame times were 141.5 and 121.7 ms respectively.
- In a separate 61-second Metal window test, macOS confirmed 21.63 presentations per second, including repeated shows of the scene. Presentations with fresh game draw calls averaged 11.04 per second (720p source, 2560×1440 drawable).
- Add CPU version checks and Metal pixel tests covering guest vertices changed at the same address, index changes, retained draws and page eviction.

## 0.4.7

- Compile additional indirect SPU helper entries for the verified inFamous BCES00609 01.00 executable. Cache indirect lookup misses until the code owner or registry changes.
- Reuse decoded vertices and shader hashes after validating their input bytes. Reuse unchanged Metal bindings within a render encoder and overlap bounded mid-frame submissions with command processing.
- On the same route at 1280×720 on M2, version 0.4.7 rendered 566 frames in 60.8 seconds (9.30 FPS, 99th-percentile frame time 146.6 ms) to an offscreen Metal surface.

## 0.4.6

- Compile 21 streamed WWS SPU workloads from the local inFamous BCES00609 01.00 executable to ARM64. The builder checks the executable SHA-256 and the runtime verifies the loaded code before dispatching it. Other executables retain their existing build path.
- Keep interpreter diagnostics on the worker that executed the instructions. Empty dispatch buckets now skip the full lookup when the SPU has no resident code spans. Relocated and verified spans still use the full resolver.

## 0.4.5

- Run SPU groups with sparse thread slots and deliver bound LV2 events to SPU mailboxes. Lightweight condition variables now wake the waiting PPU on a signal or timeout.
- Read the disc title ID at boot and install game data into the selected virtual HDD. Verified the first installation and a second boot of inFamous BCES00609 01.00.
- Sample the declared rectangle when an RSX texture reuses the start of a larger render target. This corrects the colours of the title screen and opening scene on Metal.
- Verified camera controls, movement in the crater, a pause-menu save and a complete STATE read after restarting inFamous. The optional `Tests/check_infamous_resume.py` repeats the cold-load check with local game data.

## 0.4.4

- Implement the PPU push operation for SPURS lock-free queues. In inFamous BCES00609 01.00 the SPU now receives decompression jobs, signals their completion, and the game opens its startup movie.

## 0.4.3

- Lift the raw WWS job manager policy module in inFamous BCES00609 01.00 and register it with SPURS using the fingerprint of the original game bytes.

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
