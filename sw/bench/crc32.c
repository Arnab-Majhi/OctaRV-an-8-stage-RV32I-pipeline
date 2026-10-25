// Bit-serial CRC-32 over a 4 KB buffer: streaming data (4x the D-cache),
// data-dependent branches, byte loads
#define LEN 4096
static unsigned char buf[LEN];

int main(void) {
    unsigned x = 0x2545F491u;
    for (int i = 0; i < LEN; i++) {
        x ^= x << 13; x ^= x >> 17; x ^= x << 5;
        buf[i] = (unsigned char)x;
    }

    unsigned crc = 0xFFFFFFFFu;
    for (int i = 0; i < LEN; i++) {
        crc ^= buf[i];
        for (int k = 0; k < 8; k++) {
            if (crc & 1) crc = (crc >> 1) ^ 0xEDB88320u;
            else         crc =  crc >> 1;
        }
    }
    return (int)~crc;
}
