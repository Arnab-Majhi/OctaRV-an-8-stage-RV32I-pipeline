// Pointer chasing through a shuffled 512-node linked list (4 KB):
// every load depends on the previous one (load-use chain), poor locality
#define N 512
struct node { struct node *next; int val; };
static struct node pool[N];
static int order[N];

int main(void) {
    unsigned x = 0x1234567u;
    for (int i = 0; i < N; i++) order[i] = i;
    for (int i = N - 1; i > 0; i--) {    // Fisher-Yates with a power-of-2 mask
        x ^= x << 13; x ^= x >> 17; x ^= x << 5;
        int j = x & (N - 1);
        while (j > i) j -= i + 1;
        int t = order[i]; order[i] = order[j]; order[j] = t;
    }
    for (int i = 0; i < N; i++) {
        pool[order[i]].next = &pool[order[(i + 1) & (N - 1)]];
        pool[order[i]].val  = i ^ 0x55;
    }

    int sum = 0;
    struct node *p = &pool[order[0]];
    for (int pass = 0; pass < 8; pass++)
        for (int k = 0; k < N; k++) { sum += p->val; p = p->next; }
    return sum;
}
