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

