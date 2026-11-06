# Accelerator register map

Implemented in `rtl/sa_mmio.v`, present when `soc8` has `SA_EN = 1`.

The CPU talks to the 4×4 systolic array through memory-mapped registers: normal
`sw` / `lw` instructions to a reserved address range.

## 1. Address decode

The data memory decodes only address bits 13–0 (16 KB), and programs place data at
`0x0001_0000`. The accelerator uses one exact 256-byte range, comparing **address bits 31–8**.
One address bit would not be enough: the course programs start with `sp = 0`, so their stack
is at negative addresses (`0xFFFF_FFxx`), which have every high bit set.

| Address range | Goes to |
|---|---|
| `0x0002_0000` – `0x0002_00FF` | accelerator registers (`sa_mmio`) |
| any other address | data memory (on-chip or D-cache), as without the accelerator |

Rules for the decode in `soc8`:

- An MMIO access **bypasses the D-cache**: it is never cached and never allocates a line.
- An MMIO access **never stalls** (`d_stall` stays 0): every register answers in one
  cycle, so the MEM1/MEM2 timing and the hold registers are unchanged.
- MMIO read data is selected into `m2_rdata` in MEM2, like a normal load.
- The address compare is done on the EX2 address and registered as it moves into MEM1, so
  it adds no logic in front of the data port.

## 2. Registers (offsets from `0x0002_0000`)

| Offset | Name | Access | Bits | Meaning |
|---|---|---|---|---|
| `0x00` | CTRL | W | 0 | write 1 = START (ignored while BUSY) |
| `0x04` | STATUS | R | 1–0 | bit 0 DONE (stays 1 until the next START), bit 1 BUSY |
| `0x08` | CYCLES | R | 31–0 | cycles from START to DONE (measured by `sa_ctrl`) |
| `0x0C` | USER | R/W | 31–0 | free register; shown on the 7-segment display with SW3–0 = E (PASS = `0x0000600D`, FAIL = `0x00000BAD`); the testbench fails a run that ends with `0xBAD` |
| `0x10`–`0x1C` | A[0..3] | R/W | 4 × INT8 per word | row i of A in word `0x10 + 4i`: byte j = A[i][j]; writes ignored while BUSY |
| `0x20`–`0x2C` | B[0..3] | R/W | 4 × INT8 per word | row k of B in word `0x20 + 4k`: byte j = B[k][j]; writes ignored while BUSY |
| `0x40`–`0x7C` | C[0..15] | R | INT32 | C[i][j] in word `0x40 + 16i + 4j` |

INT8 values are signed (−128 … 127); every C element is the exact INT32 sum of 4
products (|C| ≤ 4 × 16,384 = 65,536, so no overflow). Byte and half-word stores work on A,
B and USER. Other offsets read 0. CYCLES is also shown on the display with SW3–0 = F.

## 3. Driver sequence (`sw/accel/matmul_data.h`)

```c
#define SA ((volatile unsigned *)0x00020000)
for (i = 0; i < 4; i++) SA[4 + i] = pack(A[i]);    // A rows
for (k = 0; k < 4; k++) SA[8 + k] = pack(B[k]);    // B rows
SA[0] = 1;                                          // START
while (!(SA[1] & 1)) ;                              // wait for DONE
for (i = 0; i < 16; i++) C[i] = SA[16 + i];         // read C
SA[3] = equal(C, C_software) ? 0x600D : 0xBAD;      // result to the display
```

## 4. Testing

- `tb_sa_mmio`: every register written and read back; START; DONE readable; stalls.
- Lockstep testbench: the reference model has no accelerator, so loads from
  `0x0002_00xx` take the value the hardware returned (stores are still checked).
- `make accel-regress`: all 18 normal programs pass with the accelerator present, with the
  same cycle counts as without it.
