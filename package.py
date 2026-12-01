"""Assemble the builder from the pinned upstream CMake template build and SDL2."""
import argparse
from pathlib import Path
import json
import plistlib
import shlex
import shutil
import subprocess
import tempfile
import struct

from make_signal import install as install_signal
from make_sample import build as sample

HERE = Path(__file__).resolve().parent


def assemble(engine, sdl, build, glslang, spirvcross, app):
    r = app / "Contents/Resources"
    sdk = r / "SDK"
    mac = app / "Contents/MacOS"
    licenses = r / "Licenses"
    for folder in (mac, licenses, sdk / "tools", sdk / "objects"):
        folder.mkdir(parents=True, exist_ok=True)
    shutil.copytree(HERE / "en.lproj", r / "en.lproj", dirs_exist_ok=True)
    for name in ("build.sh", "builder.py", "preflight.py", "disc_self.py", "wws_jobs.py", "BasicWater.jpg"):
        shutil.copy2(HERE / name, r / name)
    for name in ("ppu_loader", "ppu_disasm", "ppu_lifter", "elf_parser", "unfself", "build_spu_workloads",
                 "spu_program_pipeline", "spu_elf", "spu_lifter", "spu_disasm", "find_spu_functions", "extract_spu_images", "wrap_spu_elf", "lift_jobmods"):
        shutil.copy2(engine / "tools" / (name + ".py"), sdk / "tools")
    for folder in ("include", "runtime/spu", "runtime/ppu", "runtime/platform"):
        for path in (engine / folder).rglob("*.h"):
            dest = sdk / path.relative_to(engine)
            dest.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(path, dest)
    shutil.copyfile(engine / "runtime/spu/spu_dispatch_mt.c", sdk / "runtime/spu/spu_dispatch_mt.c")
    objects = build / "CMakeFiles/MyGameRecomp.dir"
    subprocess.run(["xcrun", "clang", "-O2", "-target", "arm64-apple-macos14.0", "-c",
                    HERE / "parent_watch.c", "-o", sdk / "objects/parent_watch.o"], check=True)
    for name in ("main.cpp", "stubs.cpp", "port_extension.cpp", "ppu_loader.cpp", "ppu_hle.cpp",
                 "ppu_fs.cpp", "ppu_sysprx.cpp", "ppu_hle_nids.cpp"):
        path, = objects.rglob(name + ".o")
        shutil.copyfile(path, sdk / "objects" / path.name)
    shutil.copyfile(build / "ps3recomp_sdk/libps3recomp_runtime.a", sdk / "libps3recomp_runtime.a")
    shutil.copyfile(sdl / "lib/libSDL2.a", sdk / "libSDL2.a")
    link = shlex.split((objects / "link.txt").read_text())
    idx = next(i for i, v in enumerate(link) if v.endswith("/libSDL2.a"))
    flags = link[idx+1:]
    for i, flag in enumerate(flags):
        if Path(flag).is_absolute():
            archive = Path(flag)
            if archive.suffix != ".a":
                raise ValueError(f"Unexpected external dependency: {flag}")
            shutil.copyfile(archive, sdk / archive.name)
            flags[i] = archive.name
    (sdk / "link.json").write_text(json.dumps(flags))
    shutil.copyfile(HERE / "LICENSE", licenses / "PS3toApple.txt")
    shutil.copyfile(engine / "LICENSE", licenses / "ps3recomp.txt")
    shutil.copyfile(engine / "third_party/smaa/LICENSE.txt", licenses / "SMAA.txt")
    shutil.copyfile(sdl / "share/licenses/SDL2/LICENSE.txt", licenses / "SDL2.txt")
    shutil.copyfile(glslang / "LICENSE.txt", licenses / "glslang.txt")
    shutil.copyfile(spirvcross / "LICENSE", licenses / "SPIRV-Cross.txt")
    shutil.copytree(spirvcross / "LICENSES", licenses / "SPIRV-Cross", dirs_exist_ok=True)
    (r / "Sample.elf").write_bytes(sample())
    install_signal(r / "Signal/PS3_GAME")
    swift = ["xcrun", "swiftc", "-O", "-target", "arm64-apple-macos14.0"]
    subprocess.run([*swift, "-parse-as-library", HERE / "LaunchOptions.swift", HERE / "GameMain.swift", HERE / "TextGameWindow.swift", HERE / "RunRecord.swift", "-o", r / "GameMain"], check=True)
    subprocess.run([*swift, "-parse-as-library", *[HERE / name for name in ("PS3toApple.swift", "ConsoleViews.swift", "BuildModel.swift", "Controllers.swift", "LaunchOptions.swift", "Library.swift", "GameReport.swift", "RunRecord.swift", "TestReport.swift", "InterfaceLanguage.swift")], "-o", mac / "PS3toApple"], check=True)
    with tempfile.TemporaryDirectory() as temp:
        icons = Path(temp) / "AppIcon.iconset"
        subprocess.run(["xcrun", "swift", HERE / "icon.swift", icons], check=True)
        chunks = []
        sizes = {"icp4": "16x16", "icp5": "32x32", "ic07": "128x128", "ic08": "256x256",
                 "ic09": "512x512", "ic10": "512x512@2x", "ic11": "16x16@2x",
                 "ic12": "32x32@2x", "ic13": "128x128@2x", "ic14": "256x256@2x"}
        for kind, size in sizes.items():
            png = (icons / ("icon_" + size + ".png")).read_bytes()
            chunks.append(struct.pack(">4sI", kind.encode(), len(png) + 8) + png)
        body = b"".join(chunks)
        (r / "AppIcon.icns").write_bytes(struct.pack(">4sI", b"icns", len(body) + 8) + body)
    with (app / "Contents/Info.plist").open("wb") as stream:
        plistlib.dump(dict(CFBundleName="PS3toApple", CFBundleDisplayName="PS3toApple", CFBundleIconFile="AppIcon", CFBundleExecutable="PS3toApple",
                           CFBundleIdentifier="local.ps3toapple.builder", CFBundlePackageType="APPL",
                           CFBundleShortVersionString="0.4.13", CFBundleVersion="18", CFBundleLocalizations=["ru", "en"], LSMinimumSystemVersion="14.0",
                           CFBundleDevelopmentRegion="ru", NSHighResolutionCapable=True), stream)
    subprocess.run(["codesign", "--force", "--sign", "-", app], check=True)

if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__)
    for key in ("engine", "sdl", "build", "glslang", "spirvcross", "app"):
        p.add_argument(key, type=Path)
    a = p.parse_args()
    assemble(a.engine, a.sdl, a.build, a.glslang, a.spirvcross, a.app)
