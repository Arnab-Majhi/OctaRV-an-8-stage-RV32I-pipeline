// 2048 binary searches in a sorted 1024-word table (4 KB):
// hard-to-predict branches, scattered loads
#define N 1024
static int tab[N];

int main(void) {
    for (int i = 0; i < N; i++) tab[i] = (i << 2) + (i & 3);

    unsigned x = 0xACE1u;
    int found = 0;
    for (int q = 0; q < 2048; q++) {
        x ^= x << 13; x ^= x >> 17; x ^= x << 5;
        int key = (int)(x & 0x0FFF);
        int lo = 0, hi = N - 1;
        while (lo <= hi) {
            int mid = (lo + hi) >> 1;
            if (tab[mid] == key) { found++; break; }
            if (tab[mid] < key) lo = mid + 1; else hi = mid - 1;
        }
    }
    return found;
}
