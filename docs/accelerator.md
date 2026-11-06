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
