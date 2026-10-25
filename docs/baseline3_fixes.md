# 3-stage bugs and fixes

The course's 3-stage processor (`RISCV_Three_Stage/modules`) passes its own five
programs, which only check one final value. When we ran longer programs and compared
**every register write** with an independent reference model (`sim/tb3.v` +
`sim/iss.vh`), four real bugs appeared. `baseline3/` is our corrected copy; every
change is marked `BASELINE FIX`, so `grep -n "BASELINE FIX" baseline3/*.v` lists them.
We compare the 8-stage against this corrected copy (row r1), so the comparison is fair.

| # | Bug | Symptom | How the lockstep test showed it | Fix | Where |
|---|---|---|---|---|---|
| 1 | Load alignment used the address of the instruction **now in EX**, not of the load in WB | `lb`/`lh`/`lbu`/`lhu` return the wrong byte whenever the next instruction uses another address; 3 combinational loops; 5.4 ns of the 14 ns critical path | first byte/half load followed by an instruction with a different address: wrong register value | connect the registered `wb_read_address` | `baseline3/pipeline.v` 105, 309, 354 (also fixed in `RISCV_Three_Stage`, line 337) |
| 2 | Branch-shadow squash one cycle late | `jal`/`jalr` never wrote the return address, so function calls broke; the 2nd wrong-path instruction after a taken branch wrote its register | first `jal` with rd = ra: the reference wrote `ra`, the 3-stage did not | squash window moved one cycle later (`wb_squash_late`) | `baseline3/pipeline.v` 81, 235–246 |
| 3 | Fetch PC frozen during the branch stall | the first two instructions at a jump target carried a stale PC, so their PC-based results (branch targets, return addresses) were wrong | wrong link value / branch target right after a jump | always track `fetch_pc` | `baseline3/wb.v` 71–74 |
| 4 | SRA/SRAI did a logical shift; register shifts used all 32 bits of rs2 | negative numbers shifted right came out wrong; `sll x, y, 33` gave 0 instead of a shift by 1 | first `sra` of a negative value; shift by 33 in `isa_selfcheck` | compute the arithmetic shift on its own line (a `?:` with an unsigned operand turns `>>>` into a logical shift); use `rs2[4:0]` | `baseline3/execute.v` 192–194, 214–215 |
| 5 | First instruction runs twice after reset | harmless for these programs | – | left as is; `sim/tb3.v` models it | – |

## Effect

| | Original 3-stage | Corrected 3-stage (`baseline3/`, r1) |
|---|---|---|
| Slowest path | 14.0 ns, 25 logic levels (≈ 71 MHz) | 9.98 ns, 10 logic levels (100.2 MHz) |
| Combinational loops | 3 | 0 |
| Programs passing the reference check | only the 5 course programs' final answers | 13 of 15 (the other 2 need `auipc`, which the 3-stage does not have) |

Fixing bug 1 alone removed the loops and much of the long path.

## Lessons for the 8-stage

- Check **every** committed instruction, not only final values: all four bugs
  produced correct final answers in the course programs.
- Each pipeline stage must use **its own** registered copy of the address, PC and
  instruction fields (the 8-stage carries `m2_addr`, `ex2_pc` etc. with the instruction).
- Compute `$signed(a) >>> s` on its own line (`rtl/ex1_stage.v`, `sra_res`).

Reproduce: `make base3 PROG=bsort` (corrected copy, PASS) and `sim/tb3.v` on the
original `RISCV_Three_Stage/modules` (mismatches).
