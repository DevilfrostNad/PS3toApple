#!/bin/sh
# Usage: check_runtime.sh PATCHED_ENGINE PACKAGED_SDK GENERATED_PPU_DIRECTORY
set -eu
tests=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
engine=$(CDPATH= cd -- "$1" && pwd)
sdk=$(CDPATH= cd -- "$2" && pwd)
lift=$(CDPATH= cd -- "$3" && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cd "$engine"
xcrun clang -O2 -std=gnu17 -I include -I runtime -I runtime/syscalls \
    "$tests/SPUEventQueues.c" -Wl,-dead_strip "$sdk/libps3recomp_runtime.a" -o "$tmp/spu-events"
"$tmp/spu-events"
xcrun clang -O2 -std=gnu17 -I include -I runtime/spu "$tests/SPUDispatch.c" \
    -Wl,-dead_strip "$sdk/libps3recomp_runtime.a" -o "$tmp/spu-dispatch"
"$tmp/spu-dispatch"
xcrun clang -O2 -std=gnu17 -DPS3TOAPPLE_SPU_NEON_CONVERT=1 -I "$sdk/runtime/spu" -I include "$tests/SPUConversions.c" -o "$tmp/spu-conversions"
"$tmp/spu-conversions"
xcrun clang++ -O2 -std=c++17 -I "$lift" -I include -I runtime/ppu -I runtime -I runtime/platform \
    "$tests/LwCondition.cpp" -Wl,-dead_strip "$sdk/libps3recomp_runtime.a" -o "$tmp/lwcond"
"$tmp/lwcond"

xcrun clang -O2 -std=gnu17 -I include -I libs/video "$tests/RSXFragmentInputs.c" \
    libs/video/rsx_fp_decompiler.c -Wl,-dead_strip -o "$tmp/fragment-inputs"
"$tmp/fragment-inputs"
xcrun clang -O2 -std=gnu17 -I include -I libs/video "$tests/VideoOutput.c" \
    -Wl,-dead_strip -o "$tmp/video-output"
PS3TOAPPLE_VIDEO_MODE= "$tmp/video-output"
PS3TOAPPLE_VIDEO_MODE=480p "$tmp/video-output" 480p
