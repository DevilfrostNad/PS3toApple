"""Generate an original ELF64 big-endian Cell PPU program with a real entry OPD."""
import struct
import sys
from pathlib import Path


def build():
    code_base, data_base = 0x10000, 0x20000
    text = b"PS3 to Mac: 6 x 7 = "
    # Compute the two decimal digits in guest registers, write the string
    # through LV2 sys_tty_write(403), then return to the PS3 entry trampoline.
    def imm(op, dest, src, value):
        return op << 26 | dest << 21 | src << 16 | value & 0xffff
    def reg(op, dest, a, b):
        return 31 << 26 | dest << 21 | a << 16 | b << 11 | op << 1
    code = [
        imm(14, 7, 0, 6), imm(7, 7, 7, 7), imm(14, 8, 0, 10),
        reg(491, 9, 7, 8), imm(7, 10, 9, 10), reg(40, 10, 10, 7),
        imm(14, 9, 9, 48), imm(14, 10, 10, 48), imm(15, 4, 0, 2),
        imm(14, 4, 4, 0x100), imm(38, 9, 4, len(text)),
        imm(38, 10, 4, len(text) + 1), imm(14, 3, 0, 0),
        imm(14, 5, 0, len(text) + 3), imm(14, 6, 4, 0x40),
        imm(14, 11, 0, 403), 0x44000002, 0x4e800020,
    ]
    machine = struct.pack(">" + "I" * len(code), *code)
    data = bytearray(512)
    struct.pack_into(">II", data, 0, code_base, data_base + 0x100)
    data[0x100:0x100+len(text)+3] = text + b"??\n"
    buf = bytearray(0x2300)
    buf[:16] = b"\x7fELF\x02\x02\x01" + bytes(9)
    struct.pack_into(">HHIQQQIHHHHHH", buf, 16, 2, 21, 1, data_base, 64, 0x2200, 0, 64, 56, 2, 64, 3, 0)
    for i, (offset, addr, size, flags) in enumerate([(0x1000, code_base, len(machine), 5), (0x2000, data_base, len(data), 6)]):
        struct.pack_into(">IIQQQQQQ", buf, 64 + i*56, 1, flags, offset, addr, addr, size, size, 0x1000)
    # OPD and code section descriptors. All strings and assets are our own.
    for i, (offset, addr, size, flags) in enumerate([(0x2000, data_base, 8, 3), (0x1000, code_base, len(machine), 6)], 1):
        struct.pack_into(">IIQQQQIIQQ", buf, 0x2200+i*64, 0, 1, flags, addr, offset, size, 0, 0, 4, 0)
    buf[0x1000:0x1000+len(machine)] = machine
    buf[0x2000:0x2200] = data
    return buf


if __name__ == "__main__":
    Path(sys.argv[1]).write_bytes(build())
