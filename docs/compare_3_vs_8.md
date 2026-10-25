# 3-stage vs 8-stage

Same 7 compiled benchmarks, same Vivado flow and constraint, every run checked
against the reference model. **r1** = corrected 3-stage (`baseline3/`, 4 bugs fixed),
**r3** = 8-stage + branch prediction, both with 1-cycle on-chip memory.

Run time = cycles ÷ Fmax. Speedup = run time r1 ÷ run time r3.

## 1. Summary

| | 3-stage (r1) | 8-stage (r3) | Change |
|---|---|---|---|
| Fmax | 100.2 MHz | **173.0 MHz** | **1.73×** |
| Clock period | 9.98 ns | 5.78 ns | −42 % |
| CPI (geometric mean) | 1.27 | 1.25 | −2 % |
| Run time (geometric mean) | 1.00 | 0.57 | **1.75× faster** |
| Taken branch | 2 cycles, always | 0 if predicted, 4 if not | |
| Using a loaded value | 0 cycles | up to 3 cycles | |
| Logic LUTs (excl. memory) | 1,759 | 1,323 | −25 % |
| Programs passing (of 15) | 13 (no `auipc`) | 15 | |
| Hardware counters | 0 | 13 | |

## 2. Per benchmark

| Benchmark | Instructions | Cycles r1 | Cycles r3 | CPI r1 | CPI r3 | Time r1 (µs) | Time r3 (µs) | Speedup |
|---|---|---|---|---|---|---|---|---|
| bsort | 133,372 | 192,795 | 217,885 | 1.45 | 1.63 | 1,924 | 1,259 | **1.53×** |
| crc32 | 266,271 | 282,662 | 282,686 | 1.06 | 1.06 | 2,821 | 1,634 | **1.73×** |
| sieve | 135,284 | 187,929 | 165,949 | 1.39 | 1.23 | 1,876 | 959 | **1.96×** |
| transpose | 38,919 | 51,212 | 45,902 | 1.32 | 1.18 | 511 | 265 | **1.93×** |
| listchase | 41,417 | 54,920 | 47,965 | 1.33 | 1.16 | 548 | 277 | **1.98×** |
| fibrec | 84,019 | 94,142 | 92,584 | 1.12 | 1.10 | 940 | 535 | **1.76×** |
| bsearch | 208,784 | 271,175 | 316,400 | 1.30 | 1.52 | 2,706 | 1,829 | **1.48×** |
| **geo. mean** | | | | **1.27** | **1.25** | | | **1.75×** |

## 3. Why

- **Clock.** The 3-stage does register read, forwarding, ALU, branch decision and the
  load address in one EX cycle (9.98 ns). The 8-stage spreads that over ID, EX1 and
  EX2; its slowest path is 5.73 ns.
- **Cycles.** The 3-stage pays 2 cycles on *every* taken branch:
  `cycles = instructions + 2 × taken + 5` (exact for all 13 programs it runs).
  The 8-stage pays 4 cycles only on a *misprediction*, plus load-use stalls:
  `cycles = instructions + 4 × mispredictions + load-use stalls + 3`.
  With the BTB the two balance out (CPI 1.25 vs 1.27).
- **Where the 8-stage gains least:** bsort and bsearch compare a value in the very
  next instruction after loading it (3 load-use stall cycles each time) and have
  the hardest branches.
- **Even without prediction** (r2) the 8-stage wins on every benchmark (1.07–1.55×,
  geo-mean 1.29×): the faster clock alone pays for the bigger penalties.

## 4. Proposal targets

| Target | Result | Status |
|---|---|---|
| Fmax ≥ 1.3× the 3-stage | 1.73× | met |
| Speedup ≥ 1.15× on ≥ 3 workloads | 1.48–1.98× on all 7 | met |
| Load-use stall ≤ 2 cycles | up to 3 (timing trade-off) | not met |
| Misprediction penalty 3 cycles | 4 (extra EX2 stage) | not met |

Reproduce: `make compare PROG=bsort`, `make regress`, `make tables` (writes `results/RESULTS.md`).
