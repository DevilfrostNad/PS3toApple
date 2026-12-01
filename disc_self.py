"""Prepare a disc SELF with the official headless RPCS3 build for Apple silicon."""
import hashlib
import os
from pathlib import Path
import platform
import shutil
import subprocess
import tempfile

from preflight import inspect_boot

RELEASES = {
    # Release URL components and SHA-256 from the upstream GitHub release.
    "current": ("999876cf23b3d20f0670eaf032a50b447ce6f903", "rpcs3-v0.0.44-20681-999876cf_macos_aarch64.7z",
                "e24bf778b5d42a8b90fe5589e7d868669e08f38ff6c15c1e6407fa41ffbc0b36"),
    "sonoma": ("5ac4db752d3e6e3eae4d63d72a3f5ded4496a120", "rpcs3-v0.0.36-17784-5ac4db75_macos_arm64.7z",
               "5fc459c9e95292fe7c158a1db1f637c0a00ff8e9f20ee43d9c1c8ba54522768c"),
}
DOWNLOAD = "Загрузка компонента RPCS3 для расшифровки"
DECRYPT = "Расшифровка дискового EBOOT.BIN"
FETCH_ERROR = "Не удалось загрузить компонент RPCS3. Проверьте подключение к интернету и повторите сборку."
DIGEST_ERROR = "Контрольная сумма компонента RPCS3 не совпала. Повторите сборку."
RUN_ERROR = "Не удалось запустить компонент расшифровки RPCS3. Подробности в журнале сборки."
ELF_ERROR = "RPCS3 не смог подготовить исполняемый ELF. Проверьте целостность своей дисковой копии."


def checksum(path):
    digest = hashlib.sha256()
    with path.open("rb") as file:
        for chunk in iter(lambda: file.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def prepare_archive(work, stage):
    major = int(platform.mac_ver()[0].split(".")[0])
    revision, name, digest = RELEASES["sonoma" if major < 15 else "current"]
    archive = work / name
    cache = Path.home() / "Library/Caches/PS3toApple/RPCS3"
    cached = cache / name
    if cached.is_file():
        shutil.copyfile(cached, archive)
        if checksum(archive) == digest:
            return archive
    stage(DOWNLOAD)
    url = f"https://github.com/RPCS3/rpcs3-binaries-mac-arm64/releases/download/build-{revision}/{name}"
    try:
        subprocess.run(["/usr/bin/curl", "--proto", "=https", "--proto-redir", "=https", "--fail", "--location",
                        "--silent", "--show-error", "--retry", "2", "--connect-timeout", "15", "--max-time", "300",
                        "--output", archive, url], check=True)
    except (OSError, subprocess.SubprocessError) as error:
        raise ValueError(FETCH_ERROR) from error
    if checksum(archive) != digest:
        raise ValueError(DIGEST_ERROR)
    cache.mkdir(parents=True, exist_ok=True)
    # Concurrent builds may download the same pinned revision. Readers only see complete archives.
    with tempfile.TemporaryDirectory(dir=cache) as temp:
        ready = Path(temp) / name
        shutil.copyfile(archive, ready)
        os.replace(ready, cached)
    return archive


def decrypt_disc(source, destination, stage):
    with tempfile.TemporaryDirectory(prefix="disc-self-", dir=destination.parent) as temp:
        work = Path(temp)
        archive = prepare_archive(work, stage)
        stage(DECRYPT)
        # RPCS3 writes beside its input and creates a profile. Both belong to this build.
        home = work / "home"
        home.mkdir()
        boot = work / "EBOOT.BIN"
        shutil.copyfile(source, boot)
        try:
            subprocess.run(["/usr/bin/tar", "-xf", archive, "-C", work], check=True, timeout=120)
            executable = work / "RPCS3.app/Contents/MacOS/rpcs3"
            # The tool and its disposable profile intentionally live in a temporary build directory.
            result = subprocess.run([executable, "--allow-any-location", "--decrypt", boot], cwd=work, stdin=subprocess.DEVNULL,
                                    env={**os.environ, "HOME": str(home), "CFFIXED_USER_HOME": str(home)},
                                    timeout=120)
        except (OSError, subprocess.SubprocessError) as error:
            print(error, flush=True)
            raise ValueError(RUN_ERROR) from error
        elf = work / "EBOOT.elf"
        if result.returncode:
            raise ValueError(RUN_ERROR)
        if not elf.is_file():
            raise ValueError(ELF_ERROR)
        try:
            kind, _ = inspect_boot(elf)
        except (OSError, ValueError) as error:
            raise ValueError(ELF_ERROR) from error
        if kind != "ELF":
            raise ValueError(ELF_ERROR)
        os.replace(elf, destination)
