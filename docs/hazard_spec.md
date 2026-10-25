# Hazard and forwarding specification

Pipeline: IF1 → IF2 → ID → EX1 → EX2 → MEM1 → MEM2 → WB.
Registers are read in ID, results are written in WB, so up to five older
instructions can hold a newer value than the register file.

## 1. Where an operand comes from

"Distance" = how many instructions earlier the producer is (1 = directly ahead).

| Distance | Producer is in … while the consumer is in ID | ALU result taken from | Load data taken from | Extra cycles (ALU / load) |
|---|---|---|---|---|
| 1 | EX1 | `ex2_res`, forwarded in EX1 (select `01`) | stall, then `wb_val` (select `10`) | 0 / 3 |
| 2 | EX2 | `ex2_res`, bypass in ID | stall, then `wb_val` | 0 / 2 |
| 3 | MEM1 | `m1_res`, bypass in ID | stall, then `wb_val` | 0 / 1 |
| 4 | MEM2 | `m2_res`, bypass in ID | `wb_val` in EX1 (select `10`) | 0 / 0 |
| 5 | WB | `wb_val`, bypass in ID | `wb_val`, bypass in ID | 0 / 0 |
| ≥ 6 | already written | register file | register file | 0 / 0 |

Two steps, to keep the EX1 critical path short:

1. **ID bypass** (`id_stage.v`): `d_byp = EX2 > MEM1 > MEM2 > WB > register file`
   (the youngest producer wins). The WB case is needed because the register file
   is written only at the end of the cycle.
2. **EX1 forward** (`ex1_stage.v`): only two sources left, chosen by the 2-bit
   select `{from WB, from EX2}` computed in ID:
   `a = f[0] ? ex2_res : f[1] ? wb_val : value_from_ID` (one LUT level).

x0 needs no special case: `d_wr` is 0 when rd = x0, so no stage ever forwards a
write to x0, and the start-up sweep writes 0 into x0.

Only real source registers count: `d_use1` / `d_use2` say whether the
instruction reads rs1 / rs2 (the rs2 bits of `addi` are immediate bits, they must
not cause a stall).

## 2. Load-use interlock

Load data exists only in `wb_val` (after MEM2 alignment). A dependent instruction
waits in ID while the load is in EX1, EX2 or MEM1:

```
dep_x     = x_v && x_ld && x_wr && ((use1 && x_rd == rs1) || (use2 && x_rd == rs2))   x in {ex1, ex2, m1}
lu_hazard = id_v && (dep_ex1 || dep_ex2 || dep_m1)
```

While `lu_hazard` = 1: IF1, IF2, ID hold; EX1 gets a bubble; EX2…WB move on.

| Load → user distance | stall cycles |
|---|---|
| 1 | 3 |
| 2 | 2 |
| 3 | 1 |
| ≥ 4 | 0 |

Forwarding the load data straight from MEM2 would save one cycle but would put
memory read + alignment + forward mux + ALU into one cycle (rejected for timing).

## 3. Branches

Predicted in IF1 (BTB), checked in EX2:

```
mispredict = ex2_v && (ctrl ? (taken != pt) || (taken && tgt != ptgt) : pt)
redirect   = mispredict && !gstall
```

On `redirect`: PC := `redirect_pc` (target if taken, else PC + 4); IF2, ID, EX1
cleared; the instruction entering EX2 cancelled. **Penalty: 4 cycles.**
A correctly predicted taken branch costs 0 cycles.

## 4. Stall and flush priority

Checked in this order in every pipeline register (the oldest problem wins):

| # | Condition | Cause | PC (IF1) | IF2 | ID | EX1 | EX2 … WB |
|---|---|---|---|---|---|---|---|
| 1 | `gstall` | data port busy (D-cache miss) | hold | hold | hold | hold | hold |
| 2 | `redirect` | misprediction in EX2 | ← `redirect_pc` | flush | flush | flush | EX2 gets a bubble |
| 3 | `lu_hazard` | load-use in ID | hold | hold | hold | bubble | move |
| 4 | `i_stall` | I-cache miss | hold | bubble | move | move | move |
| – | none | | ← `pc_pred` | move | move | move | move |

## 5. Cycle formula (1-cycle memory, r2/r3)

```
cycles = instructions + 4 × mispredictions + load-use stall cycles + 3
```

Example, bsort on r3: 133,372 + 4 × 6,360 + 59,070 + 3 = 217,885 (simulation: 217,885).

## 6. Tests

`sw/tests/hazards.S` covers every row of section 1 (ALU distance 1–5, load
distance 1–4), x0, store → load, byte/half accesses, all 6 branch types on
forwarded and loaded operands, loops and JAL/JALR. Result: PASS in r2–r6.
