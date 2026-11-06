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

