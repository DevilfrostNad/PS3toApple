#include "spu_interp.h"
#include <assert.h>
#include <pthread.h>
#include <stdio.h>

/* The linked SPU channel helpers reference these PPU diagnostics. */
uint8_t *vm_base;
uint32_t g_ww_lo, g_ww_hi, g_barrier_sync_watch;
uint32_t g_spu_image_ls_start, g_spu_image_span, g_spu_image_src_ea;
void ps3_ww_report_inline(uint32_t addr, uint64_t value, int width)
{
    (void)addr; (void)value; (void)width;
}

void spu_register_function(uint32_t addr, spu_lifted_fn fn);
void spu_begin_image(int image);

static void lifted(spu_context *ctx) { (void)ctx; }

static void *interpret_stop(void *argument)
{
    uint32_t pc = (uint32_t)(uintptr_t)argument;
    spu_context ctx;
    spu_context_init(&ctx, 0);
    ctx.image_id = -1;
    ctx.ls[pc + 3] = 2;
    assert(spu_interp_run(&ctx, pc) == 2);
    assert(g_spu_interp_last_pc == pc && g_spu_interp_steps == 1);
    return NULL;
}

int main(void)
{
    static spu_context ctx;
    spu_context_init(&ctx, 0);
    ctx.image_id = 3;
    spu_begin_image(3);
    assert(!spu_lifted_lookup(&ctx, 0x800));
    spu_register_function(0x800, lifted);
    assert(spu_lifted_lookup(&ctx, 0x800) == lifted);

    /* An image-specific miss shares a nonempty address bucket. Appending a
     * matching registration must also invalidate that negative cache entry. */
    spu_begin_image(4);
    spu_register_function(0x900, lifted);
    assert(!spu_lifted_lookup(&ctx, 0x900));
    assert(!spu_lifted_lookup(&ctx, 0x900));
    spu_begin_image(3);
    spu_register_function(0x900, lifted);
    assert(spu_lifted_lookup(&ctx, 0x900) == lifted);

    /* A relocated target can resolve even when its own hash bucket is empty. */
    ctx.resident_code[0].image_id = 3;
    ctx.resident_code[0].lsa = 0x2000;
    ctx.resident_code[0].size = 0x300;
    ctx.resident_code[0].canon = 0x800;
    assert(spu_lifted_lookup(&ctx, 0x2000) == lifted && ctx.reloc_delta == 0x1800);

    interpret_stop((void *)(uintptr_t)0x400);
    pthread_t worker;
    assert(!pthread_create(&worker, NULL, interpret_stop, (void *)(uintptr_t)0x600));
    assert(!pthread_join(worker, NULL));
    assert(g_spu_interp_last_pc == 0x400 && g_spu_interp_steps == 1);
    puts("SPU dispatch and per-worker diagnostics passed");
    return 0;
}
