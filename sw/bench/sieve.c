// Sieve of Eratosthenes over an 8 KB byte array: strided byte stores,
// large working set (8x the D-cache)
#define LIMIT 8192
static unsigned char comp[LIMIT];

int main(void) {
    int count = 0;
    for (int i = 2; i < LIMIT; i++) {
        if (!comp[i]) {
            count++;
            for (int j = i + i; j < LIMIT; j += i) comp[j] = 1;
        }
    }
    return count;                        // 1028 primes below 8192
}
