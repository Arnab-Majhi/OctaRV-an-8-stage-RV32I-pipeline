int main() {
    int a = 0b10101010; // 170 in decimal
    int b = 0b11001100; // 204 in decimal
    int result = a ^ b;  // Bitwise XOR operation
    
    return result;       // Expected: 0b01100110 (102)
}