# FPGA builds

Board: Digilent Nexys A7-100T (xc7a100tcsg324-1). Top level `fpga/top_nexys.v`
(8-stage + BTB, 256 B caches, 25-cycle memory model, BUFGCE clock modes, counters on
the 7-segment display). Constraint: 10 ns on `clk100` (`fpga/nexys_a7.xdc`).
Build: `make bitstream PROG=<program>` → `build/fpga/riscv8_demo.bit`,
reports `build/fpga/timing.rpt`, `build/fpga/util.rpt`.

The program changes only the memory contents, so timing and size should be almost
the same for every build.

| Program | Date | WNS at 100 MHz | Failing endpoints | LUTs (of 63,400) | FFs (of 126,800) | BRAM (of 135) | DSP | Notes |
|---|---|---|---|---|---|---|---|---|
| bsort | 24 Oct | **+2.213 ns** | 0 of 6,650 | 2,086 (3.3 %) | 2,352 (1.85 %) | 8.5 (6.3 %) | 0 | stage-file core; `results/board_reports/` (18 Oct, single-file core: +1.878 ns) |
| lab_addition, lab build (`make bitstream-lab`, 1-cycle on-chip memory) | 24 Oct | **+2.604 ns** | 0 of 4,597 | 1,574 (2.5 %) | 1,537 (1.21 %) | 5 (3.7 %) | 0 | `build/fpga/riscv8_lab.bit`, PC on LEDs at 1 Hz (`docs/demo_script.md` Part 2a) |
| crc32 | | | | | | | | |
| sieve | | | | | | | | |
| listchase | | | | | | | | |
| fibrec | | | | | | | | |
| matmul, with accelerator (`make bitstream-sa`) | 5 Nov | **+2.179 ns** | 0 of 8,973 | 2,526 (4.0 %) | 2,861 (2.3 %) | 9 (6.7 %) | 16 (6.7 %) | `build/fpga/riscv8_sa.bit`; `results/board_reports/sa_*.rpt` |

Other numbers of the bsort build: 115 LUTs used as memory, 49 I/O pins, 2 global
clock buffers (board clock and the BUFGCE).

For comparison, the core alone (out of context, `docs/timing.md`) reaches 173 MHz;
the board runs it at the 100 MHz oscillator frequency, so it has 2.213 ns to spare.

Compared with the bsort build, the accelerator build adds 440 LUTs, 509 FFs, 0.5 BRAM and
16 DSPs, and it still meets 100 MHz.
