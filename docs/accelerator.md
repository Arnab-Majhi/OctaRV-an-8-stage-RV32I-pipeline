## 1. Blocks

| Module | File | Job |
|---|---|---|
| `sa_pe` | `rtl/sa_pe.v` | one processing element: `acc += a × b` (one DSP48); passes `a` to the right and `b` down |
| `sa_array4x4` | `rtl/sa_array4x4.v` | 16 PEs in a 4×4 grid; PE(i, j) ends with C[i][j] (**output-stationary**) |
| `sa_ctrl` | `rtl/sa_ctrl.v` | FSM IDLE → LOAD → COMPUTE → DRAIN → DONE; feeds A and B with the skew; counts cycles |
| `sa_top` | `rtl/sa_top.v` | joins control and array |
| `sa_mmio` | `rtl/sa_mmio.v` | A and B registers, C buffer, CTRL/STATUS/CYCLES/USER registers |

## 2. How the array computes

```
            b[0][0..]  b[.][1]   b[.][2]   b[.][3]      (columns of B enter from the top,
               |          |         |         |          column j delayed by j cycles)
 a[0][..] -> PE00 ----> PE01 ---> PE02 ---> PE03
               |          |         |         |
 a[1][..] -> PE10 ----> PE11 ---> PE12 ---> PE13        (rows of A enter from the left,
               |          |         |         |          row i delayed by i cycles)
 a[2][..] -> PE20 ----> ...
 a[3][..] -> PE30 ----> ...
```

- At count t, row i of A receives A[i][t − i] and column j of B receives B[t − j][j].
- So A[i][k] and B[k][j] meet in PE(i, j) at t = i + j + k, which is exactly the pair that
  PE(i, j) must multiply. Everywhere else one of the two inputs is 0, so `acc` does not change.
- The last pair meets in PE(3, 3) at t = 9. The feeder register and the two PE registers
  (product, then sum) are included in the count: **C is complete after 12 compute cycles.**

| Phase | Cycles | What happens |
|---|---|---|
| LOAD | 1 | clear the accumulators |
| COMPUTE | 12 | feed the matrices, wait for the last sum |
| DRAIN | 16 | copy C into the buffer the CPU reads, one word per cycle |
| **Total** | **29** | read from the CYCLES register |

## 3. Measured results

Vivado 2025.2, xc7a100tcsg324-1, routed (`results/timing_results.csv`, `results/board_reports/`):

| Build | Fmax / slack | LUTs | FFs | BRAM | DSP |
|---|---|---|---|---|---|
| r3 → s3, on-chip memory, 5 ns target | 173.0 → **173.5 MHz** | 1,426 → 1,841 | 1,245 → 1,647 | 7.5 | 0 → **16** |
| r6 → s6, caches, 5 ns target | 168.5 → **170.0 MHz** | 2,155 → 2,435 | 2,071 → 2,565 | 8.5 | 0 → **16** |
| Board build, 100 MHz | WNS **+2.179 ns** | 2,526 (4.0 %) | 2,861 (2.3 %) | 9 (6.7 %) | **16 (6.7 %)** |

The accelerator does not slow the processor: the Fmax differences are within normal
place-and-route variation. The slowest paths are still in the core.

One 4×4 multiplication, whole program from reset to the end (start-up and checksum included,
same matrices, `results/accel_results.csv`). Both programs return the same checksum (12818421):

| Configuration | Hardware `matmul_hw` | Software `matmul_sw` | Fewer cycles |
|---|---|---|---|
| s3, on-chip memory | 334 | 4,455 | **13.3×** |
| s4, caches, latency 1 | 428 | 4,586 | **10.7×** |
| s5, no cache, latency 25 | 7,119 | 108,227 | **15.2×** |
| s6, caches, latency 25 | 793 | 5,045 | **6.4×** |
| board setup (256 B caches, latency 25) | 793 | 5,076 | **6.4×** |

The ≥ 10× target is met in three configurations, **but not with caches at latency 25**. These
are single short runs that start with empty caches, and `matmul_hw` is so short that cache
misses take most of its time (498 of 793 cycles). The array itself takes 29 cycles.

## 4. Verification

| Test | What it checks |
|---|---|
| `tb_sa_pe` | products of −128, 127, 0, ±1 and others, a and b passed on, 16-step accumulation, clear |
| `tb_sa_array4x4` | the grid alone: clear, one a and one b meet in exactly one PE (all 16 PEs), 27 matrices, finish time, results stay |
| `tb_sa_ctrl` | the control alone, every cycle compared: clear, feeding delay, drain order, busy, done, 29 cycles; START in every busy cycle; reset during a run |
| `tb_sa_top` | I × B = B, A × I = A, A × 0 = 0, all ones, all −128, A × B ≠ B × A; drain order; 29 cycles; START ignored while busy |
| `tb_sa_mmio` | every register, byte writes, stores wait for `adv`, loads hold, no A/B writes while busy |
| `tb_sa_full` | 25 extreme + 100 random matrices through the registers: 2,000 results bit-exact against the formula |
| `matmul` on s3–s6 | 46 matrices: hardware result = software result on the real pipeline; writes PASS code `0x600D` |
| `make accel-regress` | all 18 normal programs on s3 and s6: identical to r3 and r6 |
| `make boardsim PROG=matmul SA=1` | board top level: 0 errors, display shows `0x600D` and 29 cycles |

Ten bugs planted on purpose (no skew, drain too early, unsigned multiply, b not passed on, no
clear, A writable while busy, store ignoring `adv`, wrong C word, store also reaching memory,
decode on one address bit) were each caught by these tests.
Sixteen more, planted in `sa_array4x4` and `sa_ctrl`, were caught by those modules' own tests.

The reference model does not model the accelerator: a load from it takes the value the
hardware returned. Accelerator results are checked by `matmul` (against software) and by the
unit tests, not by the lockstep check.

## 5. How to run

```
make units                      # includes the six tb_sa_* tests
make accel                      # matmul, matmul_hw, matmul_sw on s3..s6
make matmul                     # one program, on s3
make accel-regress              # all normal programs with the accelerator present
make boardsim PROG=matmul SA=1  # board top level with the accelerator
make bitstream-sa               # board build -> build/fpga/riscv8_sa.bit
```

On the board (`build/fpga/riscv8_sa.bit`): SW15 up (full speed), SW4 up (hex), then SW3–0 = E shows
`0000600D` (PASS; `00000BAD` = FAIL) and SW3–0 = F shows the cycle count (`0000001D` = 29).
# 4×4 systolic matrix accelerator

Computes **C = A × B** for 4×4 matrices of signed INT8, with INT32 results. RV32I has no
multiply instruction, so software needs a shift-and-add loop for every one of the 64
products. Register map: `docs/mmio_map.md`.

**Status:** implemented and verified in simulation, timing met at 100 MHz in the board
build (`build/fpga/riscv8_sa.bit`). Not yet run on the real board.

It is switched on with the `soc8` parameter `SA_EN = 1` (default 0). With `SA_EN = 0` the
design is the same as before, so r2–r6 keep their measured results. Configurations s3, s4,
s5, s6 are r3, r4, r5, r6 with the accelerator.

