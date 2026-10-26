# Random-program (fuzz) testing

The hand-written programs in `sw/tests/` test what we thought of. Random programs
test the combinations we did not think of: random instruction orders, random
register dependences, random data and random branch outcomes.

## 1. How it works

| Step | File | What it does |
|---|---|---|
| generate | `sw/fuzz/gen_fuzz.py` | writes N random assembly programs (default 300 instructions each) |
| build | `sim/run_fuzz.sh` | assembles each one like `sw/build.sh` (gcc, objcopy, bin2hex) into `build/fuzz/<tag>/progs` |
| run | `sim/run_fuzz.sh` → `sim/run_sim.sh -d` | runs every program on every configuration, J simulators in parallel |
| check | `sim/tb_soc8.v` | compares **every committed instruction** with the reference model (lockstep) |

Because the testbench checks every instruction against the reference model, a random
program needs no expected result of its own: any difference in PC, destination register,
written value, or store address/data is reported as `MISMATCH` at the instruction where it happens.

Every program:

* loads random 32-bit values into all registers (`s0` = x8 holds the data base and is never written),
* runs random instructions: every RV32I computational instruction, loads and stores of every
  size inside a 2 KB data area filled with random words, forward branches and jumps
  (so the program always ends), `fence`, `auipc`, and an indirect `jalr`,
* folds every register into `a0` (a checksum) and jumps to address 0, which ends the test.

`--dense` makes most source registers one of the last 3 destinations, so almost every
instruction depends on a result that is still in the pipeline (more forwarding and load-use cases).
`--no-auipc` leaves out `auipc` so the programs also run on the 3-stage baseline, which has no `auipc`.

## 2. Results

200 programs (seed 1, 300 instructions each), run on r2–r6 (`results/fuzz_results.csv`):

| Row | Runs | PASS | Instructions | Cycles | CPI |
|---|---|---|---|---|---|
| r2 | 200 | 200 | 71,478 | 111,556 | 1.56 |
| r3 | 200 | 200 | 71,478 | 111,556 | 1.56 |
| r4 | 200 | 200 | 71,478 | 295,884 | 4.14 |
| r5 | 200 | 200 | 71,478 | 2,300,090 | 32.18 |
| r6 | 200 | 200 | 71,478 | 903,695 | 12.64 |
| **total** | **1,000** | **1,000** | | | |

**1,000 of 1,000 runs pass, with no mismatch.** Every RV32I instruction and every
forwarding / load-use case was reached (see [coverage.md](coverage.md)).

r2 and r3 take the same number of cycles because random programs have no loops: every
branch runs only once, so the branch predictor never sees a branch twice and cannot
help. Branch prediction is measured with the looping benchmarks instead
([bp_results.md](bp_results.md)). The high CPI of r4–r6 is cache misses and slow memory:
every program is new code touching new data, so it is almost all cold misses.

## 3. A bug found (in the generator, not the core)

The first runs had some programs that never ended. The indirect-jump trick
(`jal rX, L` / `L: jalr rd, 8(rX)`) could get one of the random forward-branch labels
placed on `L` or on the `jalr`, so a branch jumped into the middle of the trick and
the `jalr` jumped back. The fix writes the two instructions as one group that no label can land on.
At the same time `run_fuzz.sh` got a `MAXCYC=200000` limit per run, so a program that hangs
fails after a few seconds instead of running until the 60 M-cycle default.

## 4. How to run

| Command | What it does |
|---|---|
| `make fuzz` | 20 programs (`N=20`, `SEED=1`) × r2–r6 → `build/make_fuzz.csv` |
| `make fuzz N=200 SEED=7` | more programs, another seed |
| `make fuzz DENSE=1` | dense dependences (forwarding stress) |
| `make fuzz3` | `--no-auipc` programs on r3 **and** the 3-stage baseline; `a0` (checksum) must match |
| `bash sim/run_fuzz.sh -n 200 -s 1 -j 4 -o results/fuzz_results.csv` | the full campaign above |

`run_fuzz.sh` prints `random programs: N programs x C configurations = R runs, failures: n`
and exits with an error if `n` is not 0. Coverage counts go to the matching `*_cover.txt`.
