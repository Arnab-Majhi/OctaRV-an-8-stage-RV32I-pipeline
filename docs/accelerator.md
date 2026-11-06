# 4×4 systolic matrix accelerator

Computes **C = A × B** for 4×4 matrices of signed INT8, with INT32 results. RV32I has no
multiply instruction, so software needs a shift-and-add loop for every one of the 64
products. Register map: `docs/mmio_map.md`.

**Status:** implemented and verified in simulation, timing met at 100 MHz in the board
build (`build/fpga/riscv8_sa.bit`). Not yet run on the real board.

It is switched on with the `soc8` parameter `SA_EN = 1` (default 0). With `SA_EN = 0` the
design is the same as before, so r2–r6 keep their measured results. Configurations s3, s4,
s5, s6 are r3, r4, r5, r6 with the accelerator.

## 1. Blocks

| Module | File | Job |
|---|---|---|
| `sa_pe` | `rtl/sa_pe.v` | one processing element: `acc += a × b` (one DSP48); passes `a` to the right and `b` down |
| `sa_array4x4` | `rtl/sa_array4x4.v` | 16 PEs in a 4×4 grid; PE(i, j) ends with C[i][j] (**output-stationary**) |
| `sa_ctrl` | `rtl/sa_ctrl.v` | FSM IDLE → LOAD → COMPUTE → DRAIN → DONE; feeds A and B with the skew; counts cycles |
| `sa_top` | `rtl/sa_top.v` | joins control and array |
| `sa_mmio` | `rtl/sa_mmio.v` | A and B registers, C buffer, CTRL/STATUS/CYCLES/USER registers |

