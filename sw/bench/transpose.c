// 32x32 matrix transpose + column sums: row vs. column (strided) access.
// Each matrix is 4 KB, so A[i][j] and B[j][i] fight over D-cache lines.
#define D 32
static int A[D][D];
static int B[D][D];

int main(void) {
    for (int i = 0; i < D; i++)
        for (int j = 0; j < D; j++)
            A[i][j] = (i << 8) ^ (j << 1) ^ (i + j);

    for (int r = 0; r < 4; r++)
        for (int i = 0; i < D; i++)
            for (int j = 0; j < D; j++)
                B[j][i] = A[i][j] + r;

    int sum = 0;
    for (int j = 0; j < D; j++)
        for (int i = 0; i < D; i++)
            sum += B[i][j] ^ i;
    return sum;
}
