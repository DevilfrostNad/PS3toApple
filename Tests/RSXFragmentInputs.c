#include "rsx_draw_engine.c"
#include <assert.h>
static void put_word(u8* p, u32 h)
{
    u32 be = (h << 16) | (h >> 16);
    p[0] = (u8)(be >> 24); p[1] = (u8)(be >> 16);
    p[2] = (u8)(be >> 8);  p[3] = (u8)(be);
}


static void check(u8 *code, u32 bytes, u32 unit, u32 constant)
{
    eng_fp_inputs inputs = {0};
    g.fp_constants.count = 0;
    memset(g.fp_constants.values, 0xCD, 16);
    assert(eng_fp_inputs_get(code, bytes, &inputs));
    assert(inputs.sampled == (1u << unit) && inputs.gamma == inputs.sampled && inputs.expand == inputs.sampled);
    assert(g.fp_constants.count == 1 && g.fp_constants.values[0][0] == constant);
}
int main(void)
{
    u8 code[2080] = {0};
    const u32 tex = 0x17000000;
    put_word(code, tex | (3u << 17));
    put_word(code+16, 0x04000001);
    put_word(code+24, 2);
    put_word(code+32, 0x3f800000);
    check(code,48,3,0x3f800000);
    check(code,48,3,0x3f800000);
    put_word(code,tex | (7u << 17));
    put_word(code+32,0x40000000);
    check(code,48,7,0x40000000);
    check(code,sizeof code,7,0x40000000);
    eng_fp_inputs inputs = {0};
    assert(!eng_fp_inputs_get(code,32,&inputs));
    put_word(code+32,0x7f800000);
    const unsigned long long before = g_rsx_fp_nonfinite_constants;
    check(code,48,7,0);
    check(code,48,7,0);
    assert(g_rsx_fp_nonfinite_constants == before+2);
    puts("PASS: fragment reflection, inline constants, invalidation, truncation and fallback");
}
