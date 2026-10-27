# Branch prediction results

Predictor: 64-entry BTB (`rtl/bpu.v`), 10-bit partial tag, 2-bit saturating counter
per entry, looked up in IF1, updated in EX2. Jumps (`jal`/`jalr`) are marked
`uncond` and always predicted taken. New entries start at `10` (weakly taken).

Compared: **r2** = 8-stage, always predict not-taken; **r3** = 8-stage + BTB.
Both with 1-cycle on-chip memory. Every run checked instruction by instruction.

## 1. Accuracy

| Benchmark | Branches + jumps | Taken | Mispredicts r2 | Mispredicts r3 | Accuracy r2 | Accuracy r3 |
|---|---|---|---|---|---|---|
| bsort | 40,140 | 29,709 | 29,709 | 6,360 | 26.0 % | **84.2 %** |
| crc32 | 8,195 | 8,193 | 8,193 | 7 | 0.0 % | **99.9 %** |
| sieve | 36,101 | 26,320 | 26,320 | 1,523 | 27.1 % | **95.8 %** |
| transpose | 6,343 | 6,144 | 6,144 | 209 | 3.1 % | **96.7 %** |
| listchase | 7,265 | 6,749 | 6,749 | 356 | 7.1 % | **95.1 %** |
| fibrec | 9,318 | 5,059 | 5,059 | 2,040 | 45.7 % | **78.1 %** |
| bsearch | 62,418 | 31,193 | 31,193 | 11,937 | 50.0 % | **80.9 %** |

- **Loops** are predicted almost perfectly (crc32, transpose, sieve, listchase: 95–99.9 %).
- **Data-dependent branches** are harder: bsort's swap decision (84.2 %), bsearch's
  left/right decision (80.9 %).
- **Returns** limit fibrec (78.1 %): the BTB stores only the last target of `ret`,
  and fib(n−1) / fib(n−2) return to two different call sites.

## 2. Effect on speed

| | r2 (not-taken) | r3 (BTB) |
|---|---|---|
| CPI, geometric mean of 7 benchmarks | 1.70 | **1.25** |
| Speedup over the 3-stage | 1.29× | **1.75×** |
| Fmax | 172.7 MHz | 173.0 MHz |

The predictor alone makes programs **1.36× faster** and costs no clock frequency.
Its cost: +211 LUTs, +233 flip-flops, +58 LUTRAM.

Every misprediction costs 4 cycles. bsort without the BTB loses 29,709 × 4 = 118,836
cycles (38 % of its run time); with the BTB 6,360 × 4 = 25,440.

## 3. Proposal target check

| Target (abstract) | Result | Status |
|---|---|---|
| ≥ 80 % on sorting | 84.2 % (bsort) | met |
| ≥ 90 % on loop kernels | 95.1–99.9 % | met |
| CPI with BTB ≥ 5 % lower than not-taken | 1.70 → 1.25 (26 % lower) | met |

## 4. Next step

A small return-address stack for `jalr` returns would raise fibrec from 78 % towards
100 %.
