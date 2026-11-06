// One 4x4 multiplication in software (same matrices and checksum as matmul_hw).
#include "matmul_data.h"

static int C[16];

int main(void) {
    matmul_software(EX_A, EX_B, C);
    return checksum(C);
}
