"""Build a self-contained macOS title from an owned PS3 PPU ELF or disc tree."""
import argparse
from concurrent.futures import ThreadPoolExecutor
import ctypes
import hashlib
import json
import os
from pathlib import Path
import plistlib
import shutil
import signal
import stat
import errno
import struct
import subprocess
import sys
import tempfile

RES = Path(__file__).resolve().parent
SDK = RES / "SDK"
TOOLS = SDK / "tools"
sys.path[:0] = [str(RES), str(TOOLS)]
from disc_self import decrypt_disc
from preflight import locate, inspect_boot, inspect_source, inspect_details
from wws_jobs import build_wws_jobs

TARGET = ["-arch", "arm64", "-mmacosx-version-min=14.0"]


def stage(message):
    print("◆ " + message, flush=True)


def run(*args, **kwargs):
    subprocess.run([str(x) for x in args], check=True, **kwargs)


def tool(name, *args):
    run(sys.executable, "-B", TOOLS / (name + ".py"), *args)


def prepare_elf(source, elf, kind, build_stage):
    if kind == "SELF":
        decrypt_disc(source, elf, build_stage)
    elif kind == "fSELF":
        tool("unfself", source, "-o", elf)
    else:
        shutil.copyfile(source, elf)
    if inspect_boot(elf)[0] != "ELF":
        raise ValueError("После подготовки ожидался исполняемый файл ELF для PS3.")


def copy_disc(source, target):
    def validate(directory, names):
        for name in names:
            mode = (Path(directory) / name).lstat().st_mode
            if not (stat.S_ISDIR(mode) or stat.S_ISREG(mode)):
                raise ValueError(f"В папке игры есть ссылка или специальный файл: {name}")
        return {".DS_Store"} & set(names)
    shutil.copytree(source, target, ignore=validate, copy_function=shutil.copyfile)


def named_descriptors(elf, functions):
    # PSL1GHT may put its boot descriptor in .rodata. Walking that section as
    # a function table lifts textures and strings. Prefer the actual .opd.
    from elf_parser import ELFFile
    image = ELFFile(str(elf))
    image.load()
    code = [(s.sh_addr, s.sh_addr + s.sh_size) for s in image.section_headers
            if s.sh_flags & 4 and s.sh_size and any(p.p_type == 1 and p.p_flags & 1 and
            p.p_vaddr <= s.sh_addr and s.sh_addr + s.sh_size <= p.p_vaddr + p.p_filesz
            for p in image.program_headers)]
    opd = next((s for s in image.section_headers if s.name_str == ".opd"), None)
    if opd and code:
        table = image.raw_data[opd.sh_offset:opd.sh_offset + opd.sh_size]
        hybrid = len(table) >= 24 and len(table) % 24 == 0
        if hybrid:
            first = struct.unpack_from(">6I", table)
            hybrid = first[0] == first[2] == 0 and first[1:4:2] == first[4:6]
        records = {}
        for pos in range(16 if hybrid else 0, len(table)-7, 24 if hybrid else 8):
            addr, toc = struct.unpack_from(">II", table, pos)
            end = next((end for lo, end in code if lo <= addr < end and addr % 4 == 0), None)
            if end is not None:
                records[addr] = dict(start=hex(addr), end=hex(end), toc=hex(toc), opd=hex(opd.sh_addr+pos))
        if records:
            starts = sorted(records)
            for a, b in zip(starts, starts[1:]):
                records[a]["end"] = hex(min(b, int(records[a]["end"], 16)))
            functions.write_text(json.dumps([records[k] for k in starts]))
    return ["--code-end", hex(max(end for _, end in code))] if code else []


def policy_module_args(elf, segments, work):
    # inFamous BCES00609 01.00 passes this raw module to cellSpursAddWorkload.
    # Use only file-backed guest bytes matching the complete reviewed module.
    address, size = 0x0069CD80, 11648
    expected = "2fedf78bc38dd708d5e950c220baec9e987db677cf776614fc4bdf5e289d1b56"
    for segment in segments:
        offset = address - int(segment["vaddr"], 16)
        if offset < 0 or offset + size > int(segment["filesz"], 16):
            continue
        with elf.open("rb") as stream:
            stream.seek(int(segment["file_offset"], 16) + offset)
            raw = stream.read(size)
        if hashlib.sha256(raw).hexdigest() != expected:
            continue
        # SPURS loads a policy at LS 0xA00. The ELF wrapper lets the normal
        # pipeline register the original raw bytes by its PT_LOAD fingerprint.
        from wrap_spu_elf import wrap
        image = wrap(raw, base=0xA00, entry=0xA00)
        path = work / "wws_policy.elf"
        path.write_bytes(image)
        name = "spu_" + hashlib.sha256(image).hexdigest()
        # The PM installs the interrupt vector and emits a save/restore routine
        # in high local store. The runtime already dispatches generated LS code.
        return ["--input", path, "--extra-funcs", name + "=0xA2C",
                "--generated-call", name + "=0x3FEC0"]
    return []


def compile_title(elf, work, binary, stage):
    stage("Анализ кода PowerPC")
    meta = work / "meta"
    lift = work / "lift"
    tool("ppu_loader", elf, "-o", meta)
    functions = meta / "Boot.functions.json"
    limits = named_descriptors(elf, functions)
    entries = json.loads(functions.read_text())
    loader = json.loads((meta / "Boot.loader.json").read_text())
    entry = int(loader["entry_code"], 16)
    segments = json.loads((meta / "Boot.image.json").read_text())
    if not any(s["flags"] & 1 and int(s["vaddr"], 16) <= entry < int(s["vaddr"], 16) + int(s["filesz"], 16) for s in segments):
        raise ValueError("Адрес входа за пределами исполняемого сегмента. Требуется профиль порта.")
    stage("Перевод инструкций PPU в C++")
    bounds = ["--functions", functions] if entries else []
    tool("ppu_lifter", elf, *bounds, *limits, "--hle-stubs", meta / "Boot.imports.json", "--jobs", "1", "-o", lift)
    ppu = sorted(lift.glob("*.cpp"))
    if not ppu:
        raise ValueError("Движок не нашёл функций для перекомпиляции.")
    translation_gaps = 0
    for part in ppu:
        with part.open(encoding="utf-8") as lines:
            translation_gaps += sum("/* TODO:" in line for line in lines)
    if translation_gaps:
        print(f"Предупреждение: непереведённых инструкций PPU — {translation_gaps}. Для игры потребуется доработка.", flush=True)

    stage("Поиск и перевод встроенных программ SPU")
    spu = work / "spu"
    tool("build_spu_workloads", "--input", elf, *policy_module_args(elf, segments, work),
         "--lifted", spu, "--out", spu / "spu_workloads.c", "--constructor")
    inventory = json.loads((spu / "inventory.json").read_text())
    if not inventory["complete"]:
        raise ValueError("Не все обнаруженные программы SPU удалось перевести.")
    sources = sorted(spu.glob("*/spu_recomp.c"))
    spu_units = [*sources, spu / "spu_workloads.c", SDK / "runtime/spu/spu_dispatch_mt.c"] if sources else []
    job_units = build_wws_jobs(elf, work / "wws_jobs")
    spu_units.extend(job_units)
    total = len(ppu) + len(spu_units)
    objects = []

    def progress():
        print(f"◇ {len(objects)}/{total}", flush=True)

    stage("Компиляция для Apple Silicon")
    progress()
    for i, path in enumerate(ppu):
        obj = work / f"ppu-{i}.o"
        run("/usr/bin/xcrun", "clang++", *TARGET, "-std=c++20", "-O1", "-w", "-fwrapv", "-fno-strict-aliasing",
            "-ffp-contract=off", "-I", SDK / "runtime/ppu", "-c", path, "-o", obj)
        objects.append(obj)
        progress()
    neon_convert = bool(spu_units) and os.environ.get("PS3TOAPPLE_SPU_NEON_CONVERT") == "1"
    if spu_units:
        conversion_flags = ["-DPS3TOAPPLE_SPU_NEON_CONVERT=1"] if neon_convert else []

        def compile_spu(unit):
            i, path = unit
            obj = work / f"spu-{i}.o"
            run("/usr/bin/xcrun", "clang", *TARGET, "-std=c17", "-O2", "-fwrapv", "-fno-strict-aliasing",
                "-ffp-contract=off", "-DSPU_USE_DISPATCH_MT", *conversion_flags, "-I", SDK / "runtime/spu", "-c", path, "-o", obj)
            return obj

        with ThreadPoolExecutor(max_workers=min(2, os.cpu_count() or 1)) as workers:
            for obj in workers.map(compile_spu, enumerate(spu_units)):
                objects.append(obj)
                progress()
    stage("Компоновка приложения")
    flags = json.loads((SDK / "link.json").read_text())
    flags = [SDK / flag if flag.endswith(".a") else flag for flag in flags]
    run("/usr/bin/xcrun", "clang++", *TARGET, *objects, *sorted((SDK / "objects").glob("*.o")),
        SDK / "libps3recomp_runtime.a", SDK / "libSDL2.a", *flags, "-o", binary)
    return dict(compiledFiles=total, entry=hex(entry), spu_programs=len(sources),
                wws_jobs=max(0, len(job_units) - 1), infamous_runtime=bool(job_units),
                spu_neon_convert=neon_convert, untranslated_ppu_instructions=translation_gaps)


def publish(app, dest):
    # Atomic no-replace rename on macOS, including races with another builder.
    rename = ctypes.CDLL(None, use_errno=True).renamex_np
    if rename(os.fsencode(app), os.fsencode(dest), 4) != 0:  # RENAME_EXCL
        err = ctypes.get_errno()
        raise OSError(err, os.strerror(err), dest)


def build_demo(dest):
    url = "https://github.com/utkuhalis/ps3-homebrew/releases/download/v2.0.0/basicwater.fake.self"
    digest = "2dd4b7b5eb94da0bba607fb675c21a0cf6e3ad8dd25ff8a036c1ca84b3f06768"
    with tempfile.TemporaryDirectory(prefix="basic-water-") as directory:
        boot = Path(directory) / "basicwater.fake.self"
        stage("Загрузка Basic Water 2.0.0 из релиза автора")
        run("/usr/bin/curl", "--proto", "=https", "--proto-redir", "=https", "--fail", "--location",
            "--silent", "--show-error", "--retry", "2", "--connect-timeout", "15", "--max-time", "300", "--output", boot, url)
        if hashlib.sha256(boot.read_bytes()).hexdigest() != digest:
            raise ValueError("Контрольная сумма загруженного файла отличается от опубликованной.")
        build(boot, dest)


def build(source, dest):
    stages = []

    def build_stage(message):
        stages.append(message)
        stage(message)

    build_stage("Проверка файлов игры")
    source, dest = source.resolve(), dest.parent.resolve() / dest.name
    if dest.suffix.lower() != ".app" or not dest.stem.strip():
        raise ValueError("Выберите имя с расширением .app.")
    if os.path.lexists(dest):
        raise ValueError("Приложение с таким именем уже существует. Выберите другое имя.")
    boot, game = locate(source)
    if game and dest.is_relative_to(game.resolve()):
        raise ValueError("Сохраните приложение за пределами исходной папки игры.")
    info = inspect_source(source, dest)
    with tempfile.TemporaryDirectory(prefix="ps3toapple-") as temp:
        work = Path(temp)
        app = work / "Export.app"
        resources = app / "Contents/Resources"
        mac = app / "Contents/MacOS"
        disc = resources / "Disc"
        mac.mkdir(parents=True)
        disc.mkdir(parents=True)
        elf = resources / "Boot.elf"
        build_stage("Подготовка исполняемого файла PS3")
        prepare_elf(boot, elf, info["format"], build_stage)
        report = compile_title(elf, work, mac / "Game", build_stage)
        build_stage("Упаковка приложения и файлов игры")
        if game:
            copy_disc(game, disc / "PS3_GAME")
        shutil.copy2(RES / "GameMain", mac / "Launch")
        shutil.copytree(RES / "Licenses", resources / "Licenses")
        with elf.open("rb") as stream:
            digest = hashlib.sha256()
            for chunk in iter(lambda: stream.read(1024*1024), b""):
                digest.update(chunk)
        with (app / "Contents/Info.plist").open("wb") as stream:
            plistlib.dump(dict(CFBundleName=dest.stem, CFBundleExecutable="Launch", CFBundlePackageType="APPL",
                            CFBundleIdentifier="local.ps3toapple.g" + digest.hexdigest()[:24], LSMinimumSystemVersion="14.0",
                            CFBundleVersion="17", CFBundleShortVersionString="0.4.12", NSHighResolutionCapable=True), stream)
        from datetime import datetime, timezone
        from hashlib import sha256
        sample = RES / "Signal/PS3_GAME/USRDIR/EBOOT.ELF"
        text_game = sample.is_file() and digest.digest() == sha256(sample.read_bytes()).digest()
        (resources / "Build.json").write_text(json.dumps({**report, **info, "buildStages": stages, "builtAt": datetime.now(timezone.utc).isoformat(),
            "textConsole": text_game, "elf_sha256": digest.hexdigest()}, indent=2))
        build_stage("Подпись и проверка приложения")
        run("/usr/bin/codesign", "--force", "--sign", "-", mac / "Game")
        run("/usr/bin/codesign", "--force", "--sign", "-", app)
        run("/usr/bin/codesign", "--verify", "--deep", "--strict", app)
        if source == (RES / "Sample.elf").resolve():
            build_stage("Проверка результата вычисления тестовой программы")
            env = dict(os.environ, PS3RECOMP_METAL_HEADLESS="1")
            # Exercise the native game executable and ELF from the final bundle.
            result = subprocess.run([mac / "Game", elf], capture_output=True, env=env, timeout=30, cwd=work)
            if result.returncode or b"PS3 to Mac: 6 x 7 = 42" not in result.stdout:
                raise ValueError("Тестовая программа не вернула ожидаемый результат.")
            print("PS3 to Mac: 6 x 7 = 42", flush=True)
        # Sign on local temporary storage. File providers may stamp FinderInfo
        # on bundles while codesign is reading them. Stage atomically on the
        # chosen volume only after verification, preserving the signed bytes.
        build_stage("Сохранение приложения")
        with tempfile.TemporaryDirectory(prefix=".ps3toapple-", dir=dest.parent) as transfer:
            staged = Path(transfer) / "bundle"
            try:
                publish(app, dest)
            except OSError as error:
                if error.errno != errno.EXDEV:
                    raise
                shutil.copytree(app, staged, copy_function=shutil.copy)
                publish(staged, dest)
    stage("Приложение собрано")


if __name__ == "__main__":
    os.environ["PYTHONDONTWRITEBYTECODE"] = "1"
    if os.getpgrp() != os.getpid():
        os.setpgid(0, 0)
    def cancel(signum, frame):
        raise KeyboardInterrupt
    signal.signal(signal.SIGTERM, cancel)
    parser = argparse.ArgumentParser(description=__doc__)
    inspection = parser.add_mutually_exclusive_group()
    inspection.add_argument("--inspect", action="store_true")
    inspection.add_argument("--inspect-details", action="store_true")
    parser.add_argument("--basic-water", action="store_true")
    parser.add_argument("source", type=Path, nargs="?")
    parser.add_argument("destination", type=Path)
    args = parser.parse_args()
    try:
        if args.inspect_details and args.source is None and not args.basic_water:
            print(json.dumps(inspect_details(args.destination.resolve()), ensure_ascii=False))
        elif args.inspect and args.source is None and not args.basic_water:
            print(json.dumps(inspect_source(args.destination.resolve()), ensure_ascii=False))
        elif args.basic_water and args.source is None and not args.inspect:
            build_demo(args.destination)
        elif args.source is not None and not args.basic_water:
            build(args.source, args.destination)
        else:
            parser.error("Выберите исходный файл или --basic-water.")
    except KeyboardInterrupt:
        print("Ошибка сборки: сборка отменена.", file=sys.stderr)
        sys.exit(130)
    except (ValueError, OSError, subprocess.SubprocessError, struct.error) as error:
        print("Ошибка сборки:", error, file=sys.stderr, flush=True)
        sys.exit(1)
