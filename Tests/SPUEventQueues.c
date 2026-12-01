#include "sys_event.h"
#include <assert.h>
#include <stdio.h>
#include <stdlib.h>

uint8_t *vm_base;
void ppu_thread_note_block(uint64_t tid) { (void)tid; }

static uint32_t make_queue(void)
{
    ppu_context ctx = {0};
    vm_base[0x207] = SYS_SPU_QUEUE;
    ctx.gpr[3] = 0x100;
    ctx.gpr[4] = 0x200;
    ctx.gpr[6] = 4;
    assert(sys_event_queue_create(&ctx) == CELL_OK);
    return vm_base[0x103];
}

int main(void)
{
    vm_base = calloc(1, 0x1000);
    assert(vm_base);
    spu_event_bindings first = {0}, second = {0};
    uint32_t data[3], key = 0x72616435, id = make_queue();
    assert(id && sys_event_spu_bind(&first, key, id) == CELL_OK);
    assert(sys_event_spu_bind(&first, key, id) != CELL_OK);
    assert(sys_event_spu_bind(&second, key, id) == CELL_OK);

    for (unsigned i = 1; i <= 2; ++i)
        sys_event_queue_push_by_id(id, 0xdead, 0x100000000ull + i, i + 2, i + 3);
    for (unsigned i = 1; i <= 2; ++i) {
        assert(sys_event_spu_receive(&first, key, data) == CELL_OK);
        assert(data[0] == i && data[1] == i + 2 && data[2] == i + 3);
    }
    assert(sys_event_spu_unbind(&second, key) == CELL_OK);
    assert(sys_event_spu_receive(&second, key, data) != CELL_OK);

    ppu_context ctx = {0};
    ctx.gpr[3] = id;
    assert(sys_event_queue_destroy(&ctx) == CELL_OK);
    assert(make_queue() == id);
    assert(sys_event_spu_receive(&first, key, data) != CELL_OK);
    assert(sys_event_spu_bind(&first, key, id) == CELL_OK);
    free(vm_base);
    puts("SPU event bindings / FIFO / recycled queue PASS");
}
