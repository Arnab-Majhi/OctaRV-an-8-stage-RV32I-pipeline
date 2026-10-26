# Timing analysis

Vivado 2025.2, xc7a100tcsg324-1, out of context, synthesised + placed + routed, the
same 5 ns constraint for every row (`make timing` / `timing/run_timing.sh`).
Fmax = 1000 / (5 − WNS) MHz.

## 1. Fmax of every configuration

| Row | Configuration | WNS (ns) | Fmax (MHz) | LUTs | LUTRAM | FFs | BRAM36 |
|---|---|---|---|---|---|---|---|
| r1 | 3-stage (corrected baseline) | −4.985 | **100.2** | 2,783 | 1,024 | 1,375 | 1 |
| r2 | 8-stage, predict not-taken | −0.790 | **172.7** | 1,215 | 45 | 1,012 | 7.5 |
| r3 | 8-stage + branch prediction | −0.781 | **173.0** | 1,426 | 103 | 1,245 | 7.5 |
| r4 | + 1 KB caches, 1-cycle memory | −1.138 | **162.9** | 2,174 | 121 | 2,066 | 8.5 |
| r5 | no cache, 25-cycle memory | −0.729 | **174.6** | 1,518 | 103 | 1,500 | 7.5 |
| r6 | + 1 KB caches, 25-cycle memory | −0.933 | **168.5** | 2,155 | 121 | 2,071 | 8.5 |

**8-stage vs 3-stage: 173.0 / 100.2 = 1.73× faster clock** (5.78 ns vs 9.98 ns per cycle).

After the core was split into one file per stage (same logic, identical cycle counts),
a new r3 run gave 175.6 MHz (WNS −0.696 ns): normal place-and-route variation, so the
official number stays 173.0 MHz.

## 2. Slowest path ending in each stage (r3)

| Path ends in | What the path does | Delay | Logic levels | Slack at 5 ns |
|---|---|---|---|---|
| IF1: PC register | EX2 target → mispredict check → next-PC mux → PC | 5.36 ns | 7 | −0.416 |
| IF2 registers | instruction in ID → load-use check → hold IF2 | 5.20 ns | 5 | −0.499 |
| ID registers | instruction in ID → load-use check → hold ID | 5.11 ns | 5 | −0.401 |
| EX1 registers | EX2 target → mispredict → flush EX1 | 5.25 ns | 7 | −0.767 |
| **EX2 registers** | **forwarding mux → 32-bit ALU adder → result** | **5.73 ns** | **10** | **−0.781** |
| MEM1 / MEM2 registers | register-file init counter → enables (1 LUT, long wire) | 4.80 ns | 1 | −0.058 |
| WB registers | data BRAM → load align → WB value | 5.20 ns | 3 | −0.252 |
| register file | WB value → LUTRAM write | 3.55 ns | 1 | +0.992 |
| BTB | branch outcome → BTB update | 4.15 ns | 4 | +0.841 |

All stages are between 3.5 and 5.7 ns: the pipeline is balanced. **Critical path:
EX1 forwarding mux → ALU adder → EX2 register (5.73 ns).**

## 3. Same view of the 3-stage (r1)

| Path ends in | What the path does | Delay | Levels |
|---|---|---|---|
| PC register (`fetch_pc`) | register read → forwarding → compare → branch decision → next PC | 9.93 ns | 14 |
| data memory | register read → address add → data memory read | 9.93 ns | 10 |
| EX/WB registers | register read → forwarding → compare → branch flag | 9.57 ns | 14 |
| register file (992 FFs) | write enable → 992 flip-flop enables | 7.81 ns | 3 |
| ID/EX registers | `stall_read` → register enables (very long wire) | 7.06 ns | 1 |

The original (uncorrected) 3-stage had a 14.0 ns path (≈ 71 MHz) through the
wrong-address load alignment (bug 1) and 3 combinational loops.

## 4. Why 8 stages and not 7

With one EX stage, a single cycle would hold the forwarding mux, the 32-bit ALU, the
branch comparison, the prediction check and the PC redirect: the same kind of chain
that limited the 3-stage. Splitting EX into **EX1 (compute)** and **EX2 (decide)**
keeps the check of the prediction behind a pipeline register. Price: misprediction
4 cycles (instead of 3), load-use up to 3 (instead of 2).

## 5. Board build

The full board design (`top_nexys`, 256 B caches, 25-cycle memory) meets **100 MHz with
WNS +2.213 ns**. Running faster on the board needs a clock generator (MMCM).
