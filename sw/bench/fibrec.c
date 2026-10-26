// Recursive Fibonacci: call/return heavy (JAL/JALR), stack traffic
static int fib(int n) { return n < 2 ? n : fib(n - 1) + fib(n - 2); }

int main(void) {
    return fib(18);                      // 2584
}
