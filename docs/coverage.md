# Coverage: what the tests reach

`sim/tb_soc8.v` counts, for every run, how often each RV32I instruction committed and
how often each forwarding path and load-use stall was used. It prints one `COVER`
line before `RESULT`; `sim/run_sim.sh` saves it to `<csv>_cover.txt`, and
`sim/cover_report.py` (`make coverage`) adds the runs up into the tables below.

* **regression**: 17 programs (course programs, benchmarks, `hazards`, `byteload`,
  `isa_selfcheck`, `nohazard`, `btb_alias`) × r2–r6 = 85 runs, all PASS (`make regress`).
* **random**: 200 random programs × r2–r6 = 1,000 runs, all PASS (`results/fuzz_results.csv`, see [fuzz.md](fuzz.md)).

**Result: every one of the 38 RV32I instructions (including `fence`) and every
forwarding / load-use case is reached by both sets.** The regression alone reaches
some instructions only a few times (for example `sll`, `srl`, `sra` 15 times each,
from `isa_selfcheck`, `hazards` and `nohazard` on 5 rows); the random programs
reach each of them about 5,000 times with random operands.

Forwarding sources (see [hazard_spec.md](hazard_spec.md)): the ID bypass covers results 2–5
instructions old, the EX1 forward covers distance 1 (ALU result in EX2) and a load
result in WB; a load followed by a user stalls for 1–3 cycles while the load is
in EX1, EX2 or MEM1.

To regenerate: `make regress` then `make coverage` (writes `build/coverage.md`).

### Instructions committed

| | regression (85 runs) | random (1000 runs) |
|---|---|---|
| `lui` | 300 | 36,715 |
| `auipc` | 35 | 5,600 |
| `jal` | 9,890 | 20,115 |
| `jalr` | 3,805 | 9,925 |
| `beq` | 161,235 | 5,965 |
| `bne` | 276,430 | 5,850 |
| `blt` | 99,200 | 5,600 |
| `bge` | 295,405 | 5,610 |
| `bltu` | 55 | 5,545 |
| `bgeu` | 5,150 | 5,770 |
| `lb` | 40 | 8,670 |
| `lh` | 30 | 8,580 |
| `lw` | 472,650 | 8,510 |
| `lbu` | 61,460 | 8,535 |
| `lhu` | 25 | 8,235 |
| `sb` | 113,950 | 11,255 |
| `sh` | 20 | 11,330 |
| `sw` | 220,960 | 10,950 |
| `addi` | 786,860 | 38,960 |
| `slti` | 15 | 7,980 |
| `sltiu` | 20 | 7,345 |
| `xori` | 2,580 | 7,930 |
| `ori` | 15 | 7,345 |
| `andi` | 26,670 | 7,575 |
| `slli` | 431,715 | 4,715 |
| `srli` | 260,570 | 4,945 |
| `srai` | 100,795 | 4,740 |
| `add` | 492,915 | 4,950 |
| `sub` | 21,640 | 5,100 |
| `sll` | 15 | 5,190 |
| `slt` | 15 | 5,035 |
| `sltu` | 15 | 5,270 |
| `xor` | 161,310 | 34,285 |
| `srl` | 15 | 5,230 |
| `sra` | 15 | 4,940 |
| `or` | 204,815 | 5,115 |
| `and` | 337,935 | 5,275 |
| `fence` | 5 | 2,705 |

### Forwarding and load-use cases

| | regression (85 runs) | random (1000 runs) |
|---|---|---|
| ID bypass from EX2 (distance 2) | 1,371,474 | 19,488 |
| ID bypass from MEM1 (distance 3) | 342,362 | 1,940 |
| ID bypass from MEM2 (distance 4, ALU result) | 281,473 | 1,542 |
| ID bypass from WB (distance 5) | 351,311 | 9,425 |
| EX1 forward from EX2 (distance 1) | 1,147,487 | 48,108 |
| EX1 forward from WB (load at distance 4) | 283,235 | 2,647 |
| load-use stall cycle, load in EX1 | 191,626 | 1,052 |
| load-use stall cycle, load in EX2 | 228,568 | 1,875 |
| load-use stall cycle, load in MEM1 | 266,861 | 2,368 |

### Never reached

- **regression**: nothing: every instruction and every case was reached
- **random**: nothing: every instruction and every case was reached
- **all together**: nothing
