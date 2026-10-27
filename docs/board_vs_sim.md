# Board counters vs simulation

Goal of the minimum system: the 13 hardware counters read on the Nexys A7 must give
the same results as the simulation of the same configuration.

Board configuration (`fpga/top_nexys.v`): 8-stage + BTB, `MEM_MODE = 1`,
**256 B I-cache and 256 B D-cache**, 25-cycle memory, CPU clock 100 MHz.
Simulation of exactly this configuration: `r6_256B` in `results/sweep_results.csv`
(and `sim/tb_nexys.v` for bsort).

## How to read the board

1. Program the bitstream for the program (`make bitstream PROG=<name>`).
2. Full speed (SW15 = 1) for a second, then SW15 = 0: the CPU clock stops, counters freeze.
3. Read each counter with SW3–0 (0 = cycles, 1 = instructions, 3 = mispredicts,
   5 = I-cache misses, 7 = D-cache misses); SW4 = 1 shows hex.

The program restarts forever (`start.S` jumps back to 0), so absolute counts grow
with the number of runs. **Compare ratios**, which do not depend on how long it ran.
BTNU clears the counters; the counters lag the pipeline by one cycle (instructions
shows one less).

## Simulation values (one run, from `results/sweep_results.csv`, `r6_256B`)

| Program | Cycles | Instructions | Mispredicts | I-cache misses | D-cache misses | CPI | Mispredicts / 1000 instr | D-misses / 1000 instr |
|---|---|---|---|---|---|---|---|---|
| bsort | 480,338 | 133,372 | 6,360 | 12 | 4,229 | 3.60 | 47.7 | 31.7 |
| crc32 | 414,158 | 266,271 | 7 | 26 | 3,931 | 1.56 | 0.03 | 14.8 |
| sieve | 885,304 | 135,284 | 1,523 | 9 | 11,246 | 6.54 | 11.3 | 83.1 |
| listchase | 249,421 | 41,417 | 356 | 19 | 5,248 | 6.02 | 8.6 | 126.7 |
| fibrec | 670,391 | 84,019 | 2,040 | 18,869 | 17 | 7.98 | 24.3 | 0.2 |

`tb_nexys` (whole board design, bsort): 480,400 CPU clocks, errors = 0, counters
cycles = 480,336, instructions = 133,371, D-misses = 4,229, mispredicts = 6,360.

## Board readings (fill in)

| Program | Bitstream date | Cycles | Instructions | Mispredicts | I-misses | D-misses | CPI | Mispred / 1000 | D-miss / 1000 | Matches sim? |
|---|---|---|---|---|---|---|---|---|---|---|
| bsort | | | | | | | | | | |
| crc32 | | | | | | | | | | |
| sieve | | | | | | | | | | |
| listchase | | | | | | | | | | |
| fibrec | | | | | | | | | | |

A row matches when every ratio is within 1 % of the simulation (only the partial
run at the moment of freezing differs). A larger difference means the board and the
simulation are not running the same thing: check the program image, the clock mode
and the reset first.
