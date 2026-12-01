"""Compile verified WWS workloads from the local inFamous BCES00609 01.00 ELF."""
import hashlib
import struct


ELF_SIZE = 8_039_416
ELF_SHA256 = "095d851432f3b55179cd725b46838ffedb3e5eb9f73889e52b6f11f3d3f494fd"

# Profiled indirect entries and compiler-generated helper continuations.
# Each offset applies only to the exact module digest below.
INDIRECT_ENTRIES = {
    "6eee76a0262208cd1f8f7fe3ad45bbb8264cade39bb58ee973cb6b131fc9624d": (0xE120,),
    "256da0d227f5eb658e1875224b4fbe199ff55243126a233afe993f34f6b0dffa": (0x7B58, 0x7D5C, 0x7E24, 0x9D00, 0x9D14, 0x9DA8),
    "a26486eae1022044a5ee968d56aaf924f6d98bfb810c47e63e3c5f4d03ebd094": (0xA8D8, 0xA8EC, 0xA980),
    "79175e01034fa6e1246e656e3cc2acf26c3baa4ef4e3a8aa196f635e79614775": (0x7ED8, 0x7EEC),
    "06aec5534f4a214c7a47110f864588622e99e0f12d38f00598fc76a43ed43bb6": (0x8C30, 0x8C44, 0x8CD8),
    "57b03bceb34efda2d815a3d35fadd23fc86b76db921ce753747b6fb2b92c91ae": (0x105A0, 0x12088, 0x1209C),
    "1c87904ed5433b76f562e082aec401bf2faeaf2aa5fd40b9023f683df43b1df3": (0xA628, 0xA63C, 0xA6D0),
    "441363a8c2b885950e312788a19bc73d9ae222fc50295e6d47b67a9c44e9cd64": (0x6540, 0x6554, 0x65E8),
    "b56b8f4589063a0645f757f37221cd4bb3ffb9e01eb8187b9061c20c921a2939": (0x6878,),
    "2fb8615e11d5324c76b6ce397b7d13422f3c01f02f9da13a7840e4a5ab90f7bf": (0xFD08,),
    "1460da55f241a2f062ffa44f34b828a11b800e7a86a55f560e2e2b79c9d78d08": (0x6958, 0x696C),
    "5716a26a46e31b122c377abcc5d7e474244f5f779c26328c41ae4107d8165251":
        (0x1804C, 0x181EC, 0x182F4, 0x1836C, 0x183EC, 0x184D4, 0x18F9C),
    "edba9117318a3b7738f267d6065eb86aa1e69213caf3d9ab858f13e4aba43892":
        (0x12724, 0x12904, 0x133CC),
}
# The decoder's constant and string tables follow its last branch and padding.
CODE_LIMITS = {"e0e35e07f0241eef6cfa1680ef763f49dabb028aa295e68877c6a6611fdc350e": 0x16758}


def build_wws_jobs(elf, output):
    if elf.stat().st_size != ELF_SIZE:
        return []
    image = elf.read_bytes()
    if hashlib.sha256(image).hexdigest() != ELF_SHA256:
        return []

    import lift_jobmods as lift

    output.mkdir()
    modules = {}
    for ea, raw in lift.find_engine_modules(image):
        digest = hashlib.sha256(raw).hexdigest()
        modules.setdefault(digest, (raw, []))[1].append(ea)
    units, manifest, code = [], [], {}
    for digest, (raw, addresses) in modules.items():
        entry = struct.unpack_from(">I", raw, 0x10)[0]
        name = f"jobmod_{hashlib.sha1(raw).hexdigest()[:12]}_e{entry:04X}"
        seeds = INDIRECT_ENTRIES.get(digest, ())
        end = lift.module_code_end(raw, name, extra_entries=seeds)
        if end is None:
            continue
        end = min(end, CODE_LIMITS.get(digest, end))
        item = lift.lift_module(raw, name, output, output / "module.elf",
                                merge_chunks=True, code_end=end, extra_entries=seeds)
        if not item or not item["funcs"] or item["unsupported"]:
            continue
        item.update(ea=addresses[0], eas=addresses, code_end=end)
        manifest.append(item)
        code[name] = raw[0x30:end - lift.BASE]
        units.append(output / name / "spu_recomp.c")
    if units:
        registry = output / "register_jobs.c"
        lift.emit_register_verified(manifest, code, registry, "wws")
        units.append(registry)
    return units
