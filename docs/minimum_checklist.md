# Minimum system (commitment) checklist

From the project abstract. "Done" in the status report means **working on the FPGA**.
Tick an item only with its evidence (commit hash, log file, photo).

## Commitment

| # | Item | Evidence needed | Done? | Evidence |
|---|---|---|---|---|
| 1 | 8-stage RV32I core with forwarding, load-use interlock and branch flush | `make regress` → failures: 0 | ☐ | |
| 2 | Every committed instruction matches the reference model on ≥ 10 programs | `results/sim_results.csv`: 15 programs × r2–r6 PASS | ☐ | |
| 3 | Directed tests pass (`hazards`, `byteload`, `isa_selfcheck` with a0 = 0) | `make hazards`, `make byteload`, `make isa_selfcheck` | ☐ | |
| 4 | Module unit tests pass | `make units` → 9 run, 0 failed | ☐ | |
| 5 | Board design meets 100 MHz (WNS ≥ 0) | `build/fpga/<program>_timing.rpt` | ☐ | |
| 6 | C programs run on the Nexys A7 in step / slow / full mode | photo or video in `docs/demo/` | ☐ | |
| 7 | Counters on the 7-segment display equal simulation for ≥ 5 programs | `docs/board_vs_sim.md` filled | ☐ | |
| 8 | 3-stage vs 8-stage comparison: cycles, CPI, Fmax, run time | `docs/compare_3_vs_8.md` | ☐ | |

## Goal

| # | Item | Evidence | Done? | Evidence |
|---|---|---|---|---|
| 9 | 64-entry BTB with 2-bit counters, accuracy ≥ 80 % sort / ≥ 90 % loops | `docs/bp_results.md` | ☐ | |
| 10 | 1 KB I-cache + write-back D-cache, latency sweep with caches on/off | `docs/cache_study.md`, `make sweep` | ☐ | |
| 11 | Cache misses and mispredictions visible on the board (LEDs, counters) | slow-mode photo/video | ☐ | |

## Sign-off

| Date | Regression log | Bitstream | Tag | Signed by |
|---|---|---|---|---|
| | | | `v0.9-minimum` | |
