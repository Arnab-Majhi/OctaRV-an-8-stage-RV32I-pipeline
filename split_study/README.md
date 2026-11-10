# Split study: from 3 to 8 stages, one split at a time

Method: start from the 3-stage, find the longest stage with Vivado, split it in two,
check the new pipeline against the reference model, time it again, repeat.

- `p3` is a clean rewrite of `baseline3/` (same stages, same memories, same 2-cycle
  branch penalty, bsort 192,794 cycles vs 192,795). Every later step is a copy of
  the previous one with one more pipeline register and the hazard logic it needs.
- Decode, ALU, load alignment and store formatting are shared (`common/units.v`),
  so only the pipeline registers change between steps.
- No branch prediction in any step (all predict not-taken), register file in
  flip-flops, same memories and wrapper as the r1 timing run (`timing/timing_top3.v`).
- Every step passes all 17 programs, every register write checked against the
  reference model (`run.sh <step>`). Timing: Vivado 2025.2, xc7a100tcsg324-1, out of
  context, placed and routed, 5 ns constraint (`time.sh <step>`).

## Results

| Step | Stages | Split (longest stage of the previous step) | Fmax (MHz) | Longest stage now | bsort cycles | CPI (7 benchmarks) | Time, 7 benchmarks (µs) |
|---|---|---|---|---|---|---|---|
| p3 | 3: IF/ID, EX, WB | (start) | 96.9 | EX: register read → ALU → branch → PC, 10.27 ns | 192,794 | 1.25 | 11,711 |
| p4 | 4: + RR | EX → RR \| EX: register read gets its own stage | 120.6 | EX: load data in WB → align → forward → ALU → PC, 8.28 ns | 222,504 | 1.37 | 10,350 |
| p5 | 5: + MEM | EX's path started at the load data → MEM stage, load data registered after alignment | 133.2 | EX: forward → address add → data memory, 7.32 ns | 242,195 | 1.43 | 9,730 |
| p6 | 6: EX → EX1 \| EX2 | EX1 computes, EX2 redirects the PC and addresses memory | **175.7** | EX1: forward → ALU, 5.64 ns | 291,595 | 1.61 | **8,346** |
| p7 | 7: EX1 → FW \| ALU | forwarding in its own stage | 179.6 | IF/ID: instruction memory → decode, 5.31 ns | 363,064 | 2.13 | 10,761 |
| p8 | 8: IF/ID → IF \| ID | instruction register after the memory | 186.9 | RR / ALU: 5.03 ns | 392,774 | 2.25 | 10,947 |

Hazard cost at each step:

| Step | Branch / jump taken | Load result used by the next instruction | ALU result used by the next instruction |
|---|---|---|---|
| p3 | 2 | 0 | 0 |
| p4 | 3 | 0 | 0 |
| p5 | 3 | 1 | 0 |
| p6 | 4 | 2 | 0 |
| p7 | 5 | 3 | 1 |
| p8 | 6 | 3 | 1 |

## What it shows

1. **3 → 6 stages pays off**: Fmax ×1.81, CPI ×1.29, run time 29 % shorter.
2. **6 → 7 is where it turns**: the longest stage is forwarding + ALU, a loop
   (a result must go back into the ALU for the next instruction). Cutting it gains
   2 % clock but costs a stall after every dependent instruction: CPI 1.61 → 2.13,
   run time 29 % longer. p8 then gains clock (186.9 MHz) but loses more cycles.
3. **With "always split the longest stage" alone, 8 stages is slower than 6.**
   The real 8-stage (`rtl/`) avoids this by not cutting the loop: ID already
   bypasses most results and EX1 keeps a one-LUT forward mux in front of the ALU
   (0-cycle ALU-use), and the BTB predictor hides most of the larger branch penalty
   (r3: bsort 217,885 cycles at 173 MHz = 1,259 µs; p6: 1,660 µs; p8: 2,102 µs).

Per-step details: `pN/core.v` (header says what was split and why),
`pN/sim.csv` (all programs), `pN/timing.txt` (worst path ending in every register group).
