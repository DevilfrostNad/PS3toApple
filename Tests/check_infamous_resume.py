"""Cold-boot an exported inFamous app against copies of an installed title and save.

Run on macOS with three paths: the game .app, its installed BCES00609 directory
from dev_hdd0/game, and its BCES00609_INFAMOUS_* save slot containing STATE.
The test checks the guest's complete STATE read and a subsequent Metal frame.
"""

import argparse
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import time


def copy_directory(source, destination):
    destination.parent.mkdir(parents=True, exist_ok=True)
    if subprocess.run(["cp", "-cR", str(source), str(destination)],
                      stderr=subprocess.DEVNULL).returncode:
        # A clone can fail across volumes. Complete the private copy.
        shutil.copytree(source, destination, dirs_exist_ok=True)


def verify(app, installed, slot, timeout):
    resources = app / "Contents/Resources"
    executable = app / "Contents/MacOS/Game"
    boot = resources / "Boot.elf"
    state = slot / "STATE"
    if not (executable.is_file() and boot.is_file() and (installed / "USRDIR").is_dir()
            and state.is_file() and state.stat().st_size > 0):
        raise ValueError("Expected an exported game, installed title/USRDIR and save slot/STATE")
    size = state.stat().st_size
    with tempfile.TemporaryDirectory(prefix="ps3toapple-resume-") as directory:
        root = Path(directory)
        disk = root / "dev_hdd0"
        cache = root / "dev_hdd1"
        cache.mkdir()
        (disk / "tmp").mkdir(parents=True)
        copy_directory(installed, disk / "game" / installed.name)
        copy_directory(slot, disk / "home/00000001/savedata" / slot.name)
        env = dict(os.environ, PS3_VFS_ROOT=str(resources / "Disc"),
                   PS3_GAMEDATA_ROOT=str(root), PS3_HDD0_ROOT=str(disk),
                   PS3_HDD1_ROOT=str(cache), PS3RECOMP_METAL_HEADLESS="1",
                   PS3RECOMP_METAL_FRAME_DUMP=str(root / "frame.ppm"),
                   PS3_STDIO_UNBUFFERED="1")
        log = root / "game.log"
        with log.open("wb") as writer, log.open("rb") as reader:
            game = subprocess.Popen([executable, boot], cwd=root, env=env,
                                    stdout=writer, stderr=subprocess.STDOUT)
            try:
                deadline = time.monotonic() + timeout
                loading = read_state = loaded = False
                partial = b""
                while time.monotonic() < deadline:
                    lines = (partial + reader.read()).split(b"\n")
                    partial = lines.pop()
                    for raw in lines:
                        line = raw.decode("utf-8", errors="replace")
                        if "[cellSaveData] LOAD dir=" in line:
                            loading = f"LOAD dir='{slot.name}' (new=0)" in line
                            read_state = loaded = False
                        elif loading and "file op=0" in line and "name='STATE'" in line:
                            read_state |= bool(re.search(rf"off=0 size={size} buf=\d+ -> {size}$", line))
                        elif read_state and f"LOAD complete for '{slot.name}'" in line:
                            loaded = True
                        elif loaded and "[rsx engine/metal] captured frame " in line:
                            if (root / "frame.ppm").stat().st_size > 16:
                                with (root / "frame.ppm").open("rb") as image:
                                    magic = image.readline().strip()
                                    dimensions = tuple(map(int, image.readline().split()))
                                if magic != b"P6" or len(dimensions) != 2:
                                    raise ValueError("Invalid Metal frame capture")
                                if env.get("PS3TOAPPLE_VIDEO_MODE") == "480p" and dimensions != (720, 480):
                                    raise ValueError(f"Expected a 720x480 capture, got {dimensions}")
                                print(f"PASS: loaded {slot.name}, read {size} STATE bytes and rendered "
                                      f"a {dimensions[0]}x{dimensions[1]} frame")
                                return
                    if game.poll() is not None:
                        raise RuntimeError(f"Game exited with status {game.returncode} before verification")
                    time.sleep(0.25)
                raise TimeoutError(f"Timed out after {timeout}s (slot={loading}, STATE={read_state}, load={loaded})")
            finally:
                if game.poll() is None:
                    game.kill()
                game.wait()


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    for argument in ("app", "installed", "slot"):
        parser.add_argument(argument, type=lambda s: Path(s).resolve())
    parser.add_argument("--timeout", type=int, default=300)
    args = parser.parse_args()
    verify(args.app, args.installed, args.slot, args.timeout)
