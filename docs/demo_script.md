# Demo script

Two parts: the **terminal** (simulation, every instruction checked) and the **board**
(Nexys A7, real hardware). Git Bash in `RISCV_8_stage/`, Vivado 2025.2 installed.
Before the demo: programs are in `build/progs/`, the bitstream in
`build/fpga/riscv8_demo.bit`. Every simulation command writes to `build/make_*.csv`,
never to `results/`.

## Part 1: terminal (about 5 minutes)

| Step | Command | What to say |
|---|---|---|
| 1 | `make bsort` | "Bubble sort of 200 numbers on the 8-stage with prediction. PASS means all 133,372 instructions gave exactly the same register writes and stores as the reference model. 217,885 cycles = 133,372 + 4 × 6,360 mispredicts + 59,070 load-use stalls + 3." |
| 2 | `make compare PROG=bsort` | "Same program on the 3-stage: same result (a0 = 714,900,041), 192,795 cycles, but each cycle is 9.98 ns instead of 5.78 ns: 1,924 µs vs 1,259 µs, 1.53× faster." |
| 3 | `make bsort CFG=r2` | "Without the predictor every taken branch is a wrong guess: 29,709 mispredicts, 311,281 cycles. The BTB saves 93,396 cycles." |
| 4 | `make bsort CFG=r5` then `make bsort CFG=r6` | "25-cycle main memory: 4.3 million cycles without caches, 219,710 with two 1 KB caches: 19.5× fewer, only 1 % more than ideal memory." |
| 5 | `make trace PROG=hazards LINES=70` | "One line per cycle, one column per stage. The load at 0x68 is in EX1, its user at 0x6c in ID: lu=1, three bubbles, then f1=10 forwards the data from WB." |
| 6 | `make units` | "Every memory and predictor module also has its own testbench: 9 of 9 pass." |
| 7 | `cat results/RESULTS.md` | "All results in one place: 1.73× clock, 1.75× faster on average." |

1. **Step mode: the pipeline fills.** The register clear after reset runs by itself. Press
   BTNC: the first instruction is fetched at once, and the instruction counter (SW3–0 = 1)
   stays 0 until press 9, one press per stage (longer when the first fetch misses the cold
   I-cache, about 30 presses per miss).
