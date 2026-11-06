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

int main(void) {
    int wrong = 0;

    // extreme values, the largest result in size (4 x -128 x -128 = 65,536)
    static const signed char ext[] = {-128, 127, 0, 1, -1};
    for (int x = 0; x < 5; x++)
        for (int y = 0; y < 5; y++) {
            fill(A, ext[x]);
            fill(B, ext[y]);
            wrong += check_one();
        }

    // identity x B = B, with an A and B that are not symmetric
    for (int i = 0; i < 4; i++)
        for (int j = 0; j < 4; j++) {
            A[i][j] = (i == j);
            B[i][j] = EX_B[i][j];
        }
    wrong += check_one();

    // random matrices
    for (int n = 0; n < N_RANDOM; n++) {
        for (int i = 0; i < 4; i++) {
            unsigned ra = xorshift(), rb = xorshift();
            for (int j = 0; j < 4; j++) {
                A[i][j] = (signed char)(ra >> (8 * j));
                B[i][j] = (signed char)(rb >> (8 * j));
            }
        }
        wrong += check_one();
    }

    SA[SA_USER] = wrong ? 0xBAD : 0x600D;
    return wrong;
}
