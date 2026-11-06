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

## Part 2a: lab-style PC demo (about 2 minutes)

The same demo as the lab's 3-stage board: the lab's program (`sw/board/lab_addition.hex`,
the lab's `imem.hex` unchanged: 100 + 2, then `ret` to address 0, so it repeats forever)
and the PC on the 16 LEDs.

Set-up: Program Device → `build/fpga/riscv8_lab.bit` (`make bitstream-lab`; 1-cycle on-chip
memory, so the PC moves on every clock). Switches: **SW12 up** (LED15–0 = PC), **SW15–14 = 01**
(slow) and **SW13 up** (1 Hz). Press CPU_RESETN.

1. The LEDs count the PC in binary: 0, 4, 8, … 0x3c, then back to 0. "One clock per second,
   the PC goes up by 4 every second, like the lab's 3-stage."
2. The LEDs show the **fetch** PC (IF1). At 0x2c and again at 0x38 it stops for 3 extra
   seconds: two stages further on, the instruction in ID (`add` at 0x24, `addi a0` at 0x30)
   needs the value a `lw` just read and waits 3 cycles (load-use stall). After the `jalr` at
   0x3c the PC runs on to 0x4c, then jumps to 0: the jump is resolved in EX2, so the 4
   wrong-path instructions behind it are flushed. One pass takes 26 clocks.
3. SW15–14 = 00: one clock per BTNC press, to walk through it slowly. SW3–0 = D, SW4 up shows the
   PC on the 7-segment in hex; SW3–0 = 1 the number of instructions committed.

`make boardsim PROG=lab_addition LAB=1` simulates exactly this build (PC after each press on the
`LAB` line).

## Part 2: board (about 5 minutes)

Set-up: USB, power on; Vivado Hardware Manager → Open Target → Auto Connect →
Program Device → `build/fpga/riscv8_demo.bit`. All switches down, press CPU_RESETN.

| Control | Function |
|---|---|
| SW15–14 | clock: 00 step (BTNC), 01 slow (8 Hz; 1 Hz with SW13 up), 1x full speed (100 MHz) |
| SW12 | LED15–0 show PC[15:0] (as in the lab) instead of the event LEDs |
| SW3–0 | display: 0 cycles, 1 instructions, 2 branches, 3 mispredicts, 4/5 I-cache accesses/misses, 6/7 D-cache accesses/misses, 8 load-use stalls, 9 I-miss stalls, A D-miss stalls, B taken, C write-backs, D PC |
| SW4 | decimal (0) / hex (1) |
| BTNU / CPU_RESETN | clear counters / reset |
| LED9–0 | PC bits 11–2 |
| LED15/14/13/12/11/10 | taken / predicted taken / mispredict / load-use / I-miss / D-miss |
| RGB LD16 / LD17 | D-cache hit (green) or miss (red) / branch predicted right (green) or wrong (red) |

1. **Step mode: the pipeline fills.** The register clear after reset runs by itself. Press
   BTNC: the first instruction is fetched at once, and the instruction counter (SW3–0 = 1)
   stays 0 until press 9, one press per stage (longer when the first fetch misses the cold
   I-cache, about 30 presses per miss).
2. **Slow mode (SW15–14 = 01).** LED9–0 count through the code and jump back at every
   loop. The first D-cache miss keeps LED10 and red LD16 on for about 4 s (31 cycles at
   8 Hz). LD17 flashes green on predicted loop branches, red at loop exits.
3. **Full speed (SW15 = 1).** bsort runs in about 4.8 ms and restarts forever; counters race.
4. **Freeze and read (SW15 back to 0).** Read the counters and the ratios:
   CPI ≈ 3.6, prediction accuracy ≈ 84 %, D-cache miss rate ≈ 7 %
   (256 B caches; simulation numbers in `docs/board_vs_sim.md`).

## Part 3: accelerator on the board (about 2 minutes)

Set-up: Program Device → `build/fpga/riscv8_sa.bit` (`make bitstream-sa`). Press CPU_RESETN.
SW15 up (full speed), SW4 up (hex).

1. SW3–0 = E: the display shows `0000600D`. "The program multiplied 46 matrices in the array
   and in a software loop. All 16 results of every matrix were equal, so it wrote PASS."
2. SW3–0 = F: `0000001D` = 29 cycles for one matrix (1 clear + 12 compute + 16 copy).
3. In the terminal: `make accel`. "Same matrices, same checksum: 334 cycles against 4,455 on
   on-chip memory, 13.3× fewer. With cold caches at latency 25 it is 6.4×, because cache misses
   take most of such a short program."

## Questions to expect

| Question | Short answer |
|---|---|
| Why 8 stages, not 7? | One EX stage would again hold forwarding + ALU + branch check in one cycle; EX1/EX2 balances the stages. |
| How do you know it is correct? | Every committed instruction (10.9 M in 124 runs) is compared with an independent reference model, plus a self-checking test and 9 module unit tests. |
| Why is load-use 3 cycles? | Load data is forwarded only from WB, so memory + alignment never share a cycle with the ALU. |
| What limits the clock now? | EX1: forwarding mux + 32-bit ALU adder (5.73 ns). |
| 173 MHz, but the board runs 100 MHz? | The board oscillator is 100 MHz and no MMCM is used; timing is met with 2.213 ns to spare. |
| Why are caches slower in r4? | With 1-cycle memory there is nothing to gain; they pay off with slow memory (9.5× at latency 25). |
| Why is fibrec predicted worst? | Returns go to different callers; the BTB keeps only the last target. A return-address stack would fix it. |
