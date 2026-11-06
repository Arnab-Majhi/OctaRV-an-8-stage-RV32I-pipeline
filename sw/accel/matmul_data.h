// Shared by the accelerator programs: register addresses, the software
// multiply and one example pair of matrices.
#define SA      ((volatile unsigned *)0x00020000)
#define SA_CTRL   0
#define SA_STATUS 1
#define SA_CYCLES 2
#define SA_USER   3
#define SA_A      4
#define SA_B      8
#define SA_C      16

static const signed char EX_A[4][4] = {
    {  1,   -2,    3,   -4},
    {127, -128,   64,  -64},
    {  5,    6,    7,    8},
    {-11,   12,  -13,   14},
};
static const signed char EX_B[4][4] = {
    { -9,    8,   -7,    6},
    { 50,  -60,   70,  -80},
    {127, -128,  127, -128},
    {  1,    2,    3,    4},
};

// RV32I has no multiply instruction: shift and add over the 8 bits of b
static int mul8(int a, int b) {
    int r = 0, x = a;
    unsigned u = (unsigned)b & 0xFF;
    while (u) {
        if (u & 1) r += x;
        x <<= 1;
        u >>= 1;
    }
    if (b < 0) r -= a << 8;
    return r;
}

static void matmul_software(const signed char A[4][4], const signed char B[4][4], int C[16]) {
    for (int i = 0; i < 4; i++)
        for (int j = 0; j < 4; j++) {
            int s = 0;
            for (int k = 0; k < 4; k++) s += mul8(A[i][k], B[k][j]);
            C[4 * i + j] = s;
        }
}

static unsigned pack_row(const signed char *r) {
    return (unsigned char)r[0] | ((unsigned)(unsigned char)r[1] << 8) |
           ((unsigned)(unsigned char)r[2] << 16) | ((unsigned)(unsigned char)r[3] << 24);
}

static void matmul_hardware(const signed char A[4][4], const signed char B[4][4], int C[16]) {
    for (int i = 0; i < 4; i++) SA[SA_A + i] = pack_row(A[i]);
    for (int k = 0; k < 4; k++) SA[SA_B + k] = pack_row(B[k]);
    SA[SA_CTRL] = 1;
    while (!(SA[SA_STATUS] & 1)) ;
    for (int i = 0; i < 16; i++) C[i] = (int)SA[SA_C + i];
}

static int checksum(const int C[16]) {
    int sum = 0;
    for (int i = 0; i < 16; i++) sum = (sum << 1) ^ C[i] ^ (sum >> 31);
    return sum;
}
