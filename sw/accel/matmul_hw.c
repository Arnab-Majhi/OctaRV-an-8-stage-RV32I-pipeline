// One 4x4 multiplication with the accelerator (compare the cycles with matmul_sw).
#include "matmul_data.h"

static int C[16];

int main(void) {
    matmul_hardware(EX_A, EX_B, C);
    return checksum(C);
}
