// Accelerator self-check: every matrix pair goes through the hardware and the
// software loop, and all 16 results must be equal. Returns the number of wrong
// matrices (0 = pass) and writes 0x600D or 0xBAD to the USER register, which
// the board shows on the 7-segment display and the testbench checks.
#include "matmul_data.h"

#define N_RANDOM 20

static signed char A[4][4], B[4][4];
static int C_hw[16], C_sw[16];

static unsigned rng = 2463534242u;
static unsigned xorshift(void) {
    rng ^= rng << 13; rng ^= rng >> 17; rng ^= rng << 5;
    return rng;
}

static int check_one(void) {
    matmul_hardware((const signed char (*)[4])A, (const signed char (*)[4])B, C_hw);
    matmul_software((const signed char (*)[4])A, (const signed char (*)[4])B, C_sw);
    for (int i = 0; i < 16; i++)
        if (C_hw[i] != C_sw[i]) return 1;
    return 0;
}

static void fill(signed char M[4][4], int v) {
    for (int i = 0; i < 4; i++)
        for (int j = 0; j < 4; j++) M[i][j] = (signed char)v;
}

