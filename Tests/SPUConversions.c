#include "spu_helpers.h"
#include <stdio.h>
#include <stdlib.h>

static unsigned long long compared_lanes;

static void check(u128 value, int imm)
{
    u128 signed_result = spu_csflt(value, imm);
    u128 signed_ref = spu_csflt_ref(value, imm);
    u128 unsigned_result = spu_cuflt(value, imm);
    u128 unsigned_ref = spu_cuflt_ref(value, imm);
    if (memcmp(&signed_result, &signed_ref, 16) || memcmp(&unsigned_result, &unsigned_ref, 16)) {
        fprintf(stderr, "conversion mismatch at scale %d\n", imm);
        exit(1);
    }
    compared_lanes += 8;
}

int main(void)
{
    uint32_t rng = 1;
    for (int scale = 0; scale < 256; scale++) {
        for (unsigned bit = 0; bit < 32; bit++) {
            uint32_t p = 1u << bit;
            u128 x = {0};
            x._u32[0] = p - 1;
            x._u32[1] = p;
            x._u32[2] = p + 1;
            x._u32[3] = 0u - p;
            check(x, scale);
            for (int lane = 0; lane < 4; lane++) x._u32[lane] = ~x._u32[lane];
            check(x, scale);
        }
        for (int i = 0; i < 8192; i++) {
            u128 x;
            for (int lane = 0; lane < 4; lane++) {
                rng ^= rng << 13;
                rng ^= rng >> 17;
                rng ^= rng << 5;
                x._u32[lane] = rng;
            }
            check(x, scale);
        }
    }
    printf("PASS %llu lane comparisons, all 256 scales\n", compared_lanes);
}
