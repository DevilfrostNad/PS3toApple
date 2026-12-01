/* Exercise the packaged HLE against the same big-endian cache line used by
 * the SPU. All addresses are offsets into the synthetic guest memory below. */
#include <assert.h>
#include <pthread.h>
#include <stdint.h>
#include <string.h>

extern int32_t _cellSpursLFQueueInitialize(uint64_t, uint64_t, uint64_t, uint32_t, uint32_t, uint32_t);
extern int32_t _cellSpursLFQueuePushBody(uint64_t, uint64_t, uint32_t);
extern void spu_taskset_register(uint32_t);
extern void spu_lockline_lock(void);
extern void spu_lockline_unlock(void);

enum { Q = 0x80, SRC = 0x200, BUF = 0x300, TS = 0x800, INSTANCE = 0x4000 };
static uint8_t memory[0x8000];
uint8_t *vm_base = memory;
uint32_t ppu_vm_size = sizeof memory;

static unsigned read16(unsigned addr) { return memory[addr] * 256u + memory[addr + 1]; }
static void write16(unsigned addr, unsigned n) { memory[addr] = n >> 8; memory[addr + 1] = n; }
static void init(unsigned owner, unsigned direction) {
    assert(_cellSpursLFQueueInitialize(owner, Q, BUF, 16, 2, direction) == 0);
}
static void *blocking_push(void *unused) {
    (void)unused;
    assert(_cellSpursLFQueuePushBody(Q, SRC, 3) == 0);
    return 0;
}
int main(void) {
    for (unsigned dir = 2; dir <= 3; dir++) {
        init(TS, dir);
        memset(memory + SRC, 42, 16);
        assert(_cellSpursLFQueuePushBody(Q, SRC, 0) == 0);
        memset(memory + SRC, 43, 16);
        assert(_cellSpursLFQueuePushBody(Q, SRC, 0) == 0);
        assert(read16(Q + 8) == 2 && read16(Q + 14) == 2);
        assert(memory[BUF] == 42 && memory[BUF + 16] == 43);
        assert((uint32_t)_cellSpursLFQueuePushBody(Q, SRC, 0) == 0x80410901u);
        assert(memory[BUF] == 42 && read16(Q + 8) == 2);
        pthread_t thread;
        assert(pthread_create(&thread, 0, blocking_push, 0) == 0);
        spu_lockline_lock();
        write16(Q, 2); write16(Q + 6, 2); /* two completed SPU pops */
        spu_lockline_unlock();
        assert(pthread_join(thread, 0) == 0);
        assert(_cellSpursLFQueuePushBody(Q, SRC, 0) == 0);
        assert(read16(Q + 8) == 0 && read16(Q + 14) == 0 && memory[BUF] == 43);
    }
    init(TS, 2);
    write16(Q + 14, 1); /* slot zero still belongs to another producer */
    assert(_cellSpursLFQueuePushBody(Q, SRC, 0) == 0);
    assert(read16(Q + 14) == 2 && read16(Q + 8) == 0 && read16(Q + 10) == 0x4000);
    init(INSTANCE | 1, 3);
    write16(TS + 0x66, INSTANCE);
    write16(TS + 0x76, 2); /* workload 2 in INSTANCE */
    spu_taskset_register(TS);
    write16(Q + 4, 1);
    write16(Q + 0x32, 0x0207); /* workload 2, task 7 */
    assert(_cellSpursLFQueuePushBody(Q, SRC, 1) == 0);
    assert(read16(Q + 4) == 0x0401 && memory[TS + 0x40] == 1);
    init(TS, 1);
    assert((uint32_t)_cellSpursLFQueuePushBody(Q, SRC, 0) == 0x80410909u);
    assert((uint32_t)_cellSpursLFQueuePushBody(Q + 1, SRC, 0) == 0x80410910u);
    assert((uint32_t)_cellSpursLFQueuePushBody(Q, 0, 0) == 0x80410911u);
    return 0;
}
