#include "cellVideoOut.c"
#include <assert.h>

static u8 guest[2048];
uint8_t *vm_base = guest;

int main(int argc, char **argv)
{
    const int sd = argc == 2 && !strcmp(argv[1], "480p");
    const unsigned info = 64, state = 640, cfg = 768;
    memset(guest, 0xA5, sizeof guest);
    assert(cellVideoOutGetDeviceInfo(0, 0, (void*)(uintptr_t)info) == 0);
    assert(guest[info-1] == 0xA5 && guest[info+456] == 0xA5);
    assert(guest[info] == 1);
    assert(guest[info+4] == (sd ? 1 : 4) && guest[info+5] == 1);
    assert(guest[info+32] == 4 && guest[info+33] == 1);
    assert(guest[info+38] == 0 && guest[info+39] == 1);
    assert(guest[info+40] == (sd ? 0 : 5));
    assert(!cellVideoOutGetState(0, 0, (void*)(uintptr_t)state));
    assert(guest[state+8] == (sd ? 4 : 2));
    assert(cellVideoOutGetResolutionAvailability(0, 4, 0, 0) == 1);
    assert(cellVideoOutGetResolutionAvailability(0, 2, 0, 0) == !sd);
    assert(!cellVideoOutGetConfiguration(0, (void*)(uintptr_t)cfg, NULL));
    assert(guest[cfg] == (sd ? 4 : 2));
    const u32 pitch = ((u32)guest[cfg+12] << 24) | ((u32)guest[cfg+13] << 16) |
                      ((u32)guest[cfg+14] << 8) | guest[cfg+15];
    assert(pitch == (sd ? 720*4 : 1280*4));
    puts("PASS: guest byte layout, size, mode discovery and pitch");
}
