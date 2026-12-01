#!/bin/bash
# Developer build. Requires Apple silicon, Xcode/CLT, Git, CMake and Python >=3.10.
set -euo pipefail
src=$(cd "$(dirname "$0")" && pwd)
: "${1:?Specify a new output path ending in .app}"
case "$1" in /*) app=$1 ;; *) app="$PWD/$1" ;; esac
if [[ -e "$app" ]]; then echo "Output already exists: $app" >&2; exit 1; fi
py=${PYTHON:-python3}
"$py" -c 'import sys; assert sys.version_info >= (3,10), "Python 3.10+ required"'
w=$(mktemp -d)
trap 'rm -rf "$w"' EXIT
cd "$w"
checkout() {
    git init -q "$1"
    git -C "$1" fetch -q --depth=1 "https://github.com/$2.git" "$3"
    git -C "$1" checkout -q --detach FETCH_HEAD
}
checkout engine sp00nznet/ps3recomp e85647a33ce5f9391788f0e3f52ab395a7fe6a89
patch -s -d engine -p1 < "$src/runtime.patch"
checkout SDL2 libsdl-org/SDL 5d249570393f7a37e037abf22cd6012a4cc56a71
checkout glslang KhronosGroup/glslang c5cc7f5e8e10fb67e9ef973d08c22cdd70b3f005
checkout spirv-cross KhronosGroup/SPIRV-Cross 8c854b7768200b55b4e78899c316cde37f598e96
common=(-G "Unix Makefiles" -DCMAKE_BUILD_TYPE=Release -DCMAKE_OSX_ARCHITECTURES=arm64 -DCMAKE_OSX_DEPLOYMENT_TARGET=14.0)
install_dep() {
    local package=$1 prefix=$2
    shift 2
    cmake -S "$package" -B "$package-build" "${common[@]}" "-DCMAKE_INSTALL_PREFIX=$w/$prefix" "$@"
    cmake --build "$package-build" --parallel 6
    cmake --install "$package-build"
}
install_dep SDL2 sdl -DSDL_SHARED=OFF -DSDL_STATIC=ON -DSDL_TEST=OFF -DSDL_TESTS=OFF -DCMAKE_POLICY_VERSION_MINIMUM=3.5
install_dep glslang shaders -DGLSLANG_TESTS=OFF -DENABLE_GLSLANG_BINARIES=OFF -DENABLE_OPT=OFF -DBUILD_EXTERNAL=OFF
install_dep spirv-cross shaders -DSPIRV_CROSS_ENABLE_TESTS=OFF -DSPIRV_CROSS_CLI=OFF
"$py" "$src/make_sample.py" Sample.elf
"$py" engine/tools/ppu_loader.py Sample.elf -o meta
"$py" engine/tools/ppu_lifter.py Sample.elf --functions meta/Sample.functions.json --hle-stubs meta/Sample.imports.json -o lift --jobs 1
cmake -S engine/templates/project -B runtime "${common[@]}" "-DSDL2_DIR=$w/sdl/lib/cmake/SDL2" \
    "-DCMAKE_PREFIX_PATH=$w/shaders" "-DRECOMP_DIR=$w/lift" "-DPython3_EXECUTABLE=$(command -v "$py")" \
    -DPS3RECOMP_FIBER_BACKEND=aarch64 -DPS3RECOMP_ATRAC_LGPL=OFF
cmake --build runtime --target MyGameRecomp --parallel 6
"$py" -B "$src/package.py" engine sdl runtime glslang spirv-cross "$w/PS3toApple.app"
codesign --verify --deep --strict "$w/PS3toApple.app"
mkdir -p "$(dirname "$app")"
ditto --norsrc --noextattr --noqtn "$w/PS3toApple.app" "$app"
