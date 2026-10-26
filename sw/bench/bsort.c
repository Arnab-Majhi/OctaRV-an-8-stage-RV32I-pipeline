// Bubble sort of 200 pseudo-random words: branch-heavy, small data set
#define N 200
static int arr[N];

static unsigned rng = 12345u;
static unsigned xorshift(void) {
    rng ^= rng << 13; rng ^= rng >> 17; rng ^= rng << 5;
    return rng;
}

int main(void) {
    for (int i = 0; i < N; i++) arr[i] = (int)(xorshift() & 0xFFFF) - 0x8000;

    for (int n = N; n > 1; n--) {
        int swapped = 0;
        for (int j = 0; j < n - 1; j++) {
            if (arr[j] > arr[j + 1]) {
                int t = arr[j]; arr[j] = arr[j + 1]; arr[j + 1] = t;
                swapped = 1;
            }
        }
        if (!swapped) break;
    }

    int sum = 0;                         // order-sensitive checksum
    for (int i = 0; i < N; i++) sum = (sum << 1) ^ arr[i] ^ (sum >> 31);
    return sum;
}
