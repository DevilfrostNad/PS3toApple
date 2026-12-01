"""Read-only input checks shared by the GUI, CLI and final export."""
import os
from pathlib import Path
import shutil
import stat
import struct
import subprocess
import tempfile

MIB = 1024 * 1024

def locate(source):
    if source.is_dir():
        game = source / "PS3_GAME" if (source / "PS3_GAME").is_dir() else source
        for name in ("EBOOT.ELF", "EBOOT.elf", "EBOOT.BIN"):
            boot = game / "USRDIR" / name
            if boot.is_file():
                return boot, game
        raise ValueError("В выбранной папке нет USRDIR/EBOOT.ELF или USRDIR/EBOOT.BIN. Выберите папку PS3_GAME с файлами игры.")
    if not source.is_file():
        raise ValueError("Не удалось найти выбранный файл.")
    return source, source.parent.parent if source.parent.name.upper() == "USRDIR" else None

def validate(stream, header, size, table, container_size):
    if len(header) != 64 or header[:7] != b"\x7fELF\x02\x02\x01" or struct.unpack_from(">HH", header, 16) != (2, 21):
        raise ValueError("Нужен исполняемый файл PowerPC 64 для PS3 (ELF64, big-endian, ET_EXEC).")
    stride, count = struct.unpack_from(">HH", header, 54)
    if stride != 56 or not count or table + count * stride > container_size:
        raise ValueError("Повреждена таблица сегментов ELF.")
    entry = struct.unpack_from(">Q", header, 24)[0]
    executable = mapped_entry = False
    stream.seek(table)
    for _ in range(count):
        kind, flags, off, addr, _, length, memory, _ = struct.unpack(">IIQQQQQQ", stream.read(56))
        if kind == 1:
            if length > memory or off + length > size or addr + memory > 2**32:
                raise ValueError("Сегмент ELF выходит за пределы файла или памяти PS3.")
            executable |= bool(flags & 1 and length)
            mapped_entry |= addr <= entry < addr + length
    if not executable or not mapped_entry:
        raise ValueError("В ELF отсутствует исполняемый сегмент или адрес входа.")

def inspect_disc_self(stream, header, size):
    invalid = "Повреждён заголовок зашифрованного SELF."
    if len(header) < 112 or struct.unpack_from(">I", header, 4)[0] != 2 or header[10:12] != b"\0\1":
        raise ValueError(invalid)
    header_size, data_size = struct.unpack_from(">QQ", header, 16)
    app, elf, table, sections, infos = struct.unpack_from(">5Q", header, 40)
    if not (112 <= header_size <= size and data_size <= size - header_size and
            112 <= app <= header_size - 32 and 112 <= elf <= header_size - 64):
        raise ValueError(invalid)
    stream.seek(app + 12)
    if struct.unpack(">I", stream.read(4))[0] != 4:  # SELF application type APP (disc executables)
        raise ValueError("Автоматическая расшифровка поддерживает дисковые приложения PS3. Для этого типа SELF выберите готовый ELF.")
    stream.seek(elf)
    image = stream.read(64)
    stride, count, sh_stride, sh_count = struct.unpack_from(">4H", image, 54)
    if (table < 112 or table + stride * count > header_size or infos < 112 or infos + count * 32 > header_size or
            (sh_count and (sh_stride != 64 or sections + sh_count * sh_stride > size))):
        raise ValueError(invalid)
    validate(stream, image, 1 << 32, table, header_size)
    # Segment offsets are relative to the decrypted ELF; compressed SELF size can be much smaller.
    length = max(64, struct.unpack_from(">Q", image, 32)[0] + stride * count,
                 struct.unpack_from(">Q", image, 40)[0] + sh_stride * sh_count)
    for index in range(count):
        stream.seek(table + index * stride)
        _, _, offset, _, _, payload, _, _ = struct.unpack(">IIQQQQQQ", stream.read(56))
        length = max(length, offset + payload)
        stream.seek(infos + index * 32)
        offset, packed = struct.unpack(">QQ", stream.read(16))
        if packed and offset + packed > size:
            raise ValueError(invalid)
    if length > 1 << 32:
        raise ValueError(invalid)
    return "SELF", max(length, data_size)


def inspect_boot(path):
    size = path.stat().st_size
    with path.open("rb") as f:
        h = f.read(112)
        if h.startswith(b"SCE\0"):
            if h[8:10] != b"\x80\x00":
                return inspect_disc_self(f, h, size)
            if len(h) < 112 or h[10:12] != b"\0\1":
                raise ValueError("Повреждён заголовок fSELF.")
            elf_size = struct.unpack_from(">Q", h, 24)[0]
            hdr, table, sections, infos = struct.unpack_from(">4Q", h, 48)
            if hdr + 64 > size or elf_size < 64 or elf_size > 2**32:
                raise ValueError("Повреждён заголовок ELF внутри fSELF.")
            f.seek(hdr)
            header = f.read(64)
            validate(f, header, elf_size, table, size)
            count, shsize, shcount = struct.unpack_from(">3H", header, 56)
            if infos + 32*count > size or sections + shsize*shcount > size:
                raise ValueError("Повреждена таблица fSELF.")
            f.seek(infos)
            for _ in range(count):
                off, length = struct.unpack_from(">QQ", f.read(32))
                if off + length > size:
                    raise ValueError("Данные сегмента fSELF обрываются.")
            return "fSELF", elf_size
        if not h.startswith(b"\x7fELF"):
            raise ValueError("Нужен исполняемый файл ELF для PS3. Образы ISO и пакеты PKG сначала нужно распаковать.")
        table = struct.unpack_from(">Q",h,32)[0] if len(h)>=64 else 0
        validate(f,h[:64],size,table,size)
        return "ELF", size

def metadata(path):
    if not path.is_file() or path.stat().st_size > MIB:
        return {}
    raw = path.read_bytes()
    if len(raw)<20 or raw[:4]!=b"\0PSF":
        return {}
    _, keys, values, n = struct.unpack_from("<4I",raw,4)
    if not 20 + 16*n <= keys <= values <= len(raw):
        return {}
    result = {}
    for i in range(n):
        k, fmt, length, _, off = struct.unpack_from("<HHIII",raw,20+16*i)
        end = raw.find(b"\0",keys+k,values)
        if fmt != 0x204 or end < 0 or values+off+length>len(raw):
            continue
        key = raw[keys+k:end].decode("ascii","replace")
        if key in ("TITLE","TITLE_ID","APP_VER","VERSION"):
            result[key] = raw[values+off:values+off+length].split(b"\0")[0].decode("utf-8","replace").strip()
    return result

def module_kind(path):
    if path.suffix.lower() in (".prx", ".sprx"):
        return "prx"
    with path.open("rb") as stream:
        header = stream.read(64)
        if len(header) >= 56 and header.startswith(b"SCE\0"):
            offset = struct.unpack_from(">Q", header, 48)[0]
            if offset > os.fstat(stream.fileno()).st_size - 20:
                return None
            stream.seek(offset)
            header = stream.read(20)
    if len(header) >= 20 and header[:4] == b"\x7fELF" and header[5] in (1, 2):
        kind, machine = struct.unpack_from(">HH" if header[5] == 2 else "<HH", header, 16)
        if machine == 23 and kind in (2, 3):
            return "spu"
        if machine == 21 and kind == 0xffa4:
            return "prx"
    return None


def disc_inventory(root, boot):
    modules = {"prx": [], "spu": []}
    total = 0
    def fail(e):
        raise e
    for directory, folders, files in os.walk(root,onerror=fail):
        for name in folders+files:
            path = Path(directory) / name
            st = path.lstat()
            if stat.S_ISREG(st.st_mode):
                total += st.st_size
                if path != boot:
                    kind = module_kind(path)
                    if kind:
                        modules[kind].append(path.relative_to(root).as_posix())
            elif not stat.S_ISDIR(st.st_mode):
                raise ValueError(f"В папке игры есть ссылка или специальный файл: {name}")
    return total, {kind: sorted(paths) for kind, paths in modules.items()}

def check_space(folder, required):
    free = shutil.disk_usage(folder).free
    if free < required:
        raise ValueError(f"Недостаточно места на томе «{folder}». Оценка для сборки — {(required+MIB-1)//MIB} МБ, свободно {free//MIB} МБ.")

def inspect_details(source, dest=None):
    game = source if source.is_dir() else (source.parent.parent if source.parent.name.upper() == "USRDIR" else None)
    if game and (game / "PS3_GAME").is_dir():
        game = game / "PS3_GAME"
    fields = metadata(game / "PARAM.SFO") if game else {}
    fallback = game.parent.name if game and game.name.upper() == "PS3_GAME" else (game.name if game else source.stem)
    info = dict(title=fields.get("TITLE") or fallback, version=fields.get("APP_VER") or fields.get("VERSION"),
                serial=fields.get("TITLE_ID"), modules=None, format=None, estimatedBytes=None)
    try:
        boot, _ = locate(source)
        copied = 0
        if game:
            copied, info["modules"] = disc_inventory(game, boot)
        kind, length = inspect_boot(boot)
        info["format"] = kind
        output = copied + length + 24*MIB
        scratch = 64*MIB + length*12 + output
        if kind == "SELF":
            scratch += boot.stat().st_size + 512 * MIB
        info["estimatedBytes"] = scratch
        temp = Path(tempfile.gettempdir())
        check_space(temp, scratch)
        if dest is not None and temp.stat().st_dev != dest.parent.stat().st_dev:
            check_space(dest.parent, output)
        probe = subprocess.run(["/usr/bin/xcrun", "--find", "clang++"], capture_output=True)
        if probe.returncode:
            raise ValueError("Для сборки установите Xcode или Command Line Tools для Xcode.")
    except (OSError, ValueError, struct.error) as error:
        info["issue"] = str(error)
    return info


def inspect_source(source, dest=None):
    info = inspect_details(source, dest)
    if "issue" in info:
        raise ValueError(info["issue"])
    return info
