# OctaRV: An 8-Stage RV32I Pipeline with BTB Branch Prediction and L1 Caches, Plus a 4×4 INT8 Systolic Matrix Accelerator

RV32I processor split from the 3-stage course design into 8 stages:

```
 IF1 ──► IF2 ──► ID ──► EX1 ──► EX2 ──► MEM1 ──► MEM2 ──► WB
 PC +    instr   decode  ALU    branch  D-mem    load     register
 BTB     arrives regfile adders resolve request  align    write
```

with a 64-entry branch target buffer (BTB) and 2-bit predictor, a 1 KB L1
instruction cache and a 1 KB write-back L1 data cache in front of a slow
(25-cycle) main memory, plus an optional 4x4 systolic matrix accelerator.
Every configuration is checked instruction by instruction against a
reference model. A 3-stage RV32I processor runs the same programs through
the same Vivado flow, for comparison.

## Quick start (Git Bash, in this folder)

The `Makefile` calls the scripts in `sw/`, `sim/`, `timing/`, `fpga/` and
`results/`. Simulation targets write their CSV to `build/make_*.csv`, never
to `results/`.

```
make help                     # list all targets

# run programs (every committed instruction checked against the reference model)
make addition                 # course programs: addition, sort, negative, fibonacci, xor
make bsort                    # any program: bsort crc32 sieve transpose listchase fibrec bsearch
make hazards                  # directed tests: hazards byteload isa_selfcheck nohazard btb_alias
make bsort CFG=r6             # any configuration r2..r6 (default r3)
make all-progs CFG=r6         # every program on one configuration
make base3 PROG=bsort         # the 3-stage baseline (r1)
make compare PROG=fibonacci   # same program on the 3-stage and the 8-stage
make trace PROG=hazards       # cycle-by-cycle pipeline trace (LINES=80 for more)

# test suites
make units                    # all module unit tests in sim/unit/ (stages, memories, caches, BTB)
make unit TB=tb_bpu           # one unit test; parameters: make unit TB=tb_icache P="L=50 LINES=256"
make units-sweep              # memory unit tests at latency 1/10/50 and 256 B / 4 KB caches
make regress                  # all programs x r2..r6
make sweep                    # cache studies: latency 10/50, write-through, 256 B and 4 KB caches
make fuzz N=20 SEED=1         # N random programs x r2..r6 (DENSE=1: dense data dependencies)
make fuzz3 N=20               # random programs on the 3-stage and the 8-stage: same checksum
make boardsim                 # board top level (clock gate, step mode), PROG=bsort by default
make boardsim PROG=code_addition MEM=0 # the same with 1-cycle on-chip memory
make check                    # units + regress + fuzz N=20: run before every merge
make coverage                 # which instructions / forwarding cases the tests reach -> build/coverage.md
make matmul                   # accelerator result checked against software (on s3)
make matmul_hw                # one matrix multiplication on the accelerator (334 cycles on s3)
make matmul_sw                # the same multiplication in software (4,455 cycles on s3)
make accel                    # systolic accelerator programs on s3..s6
make accel-regress            # all normal programs with the accelerator present
make boardsim PROG=matmul SA=1   # board top level with the accelerator

# build and measure
make programs                 # recompile all programs (needs riscv-none-elf-gcc)
make timing CFGS="r1 r3"      # Vivado Fmax/area (slow; writes results/timing_results.csv)
make stage-paths CFG=r3       # slowest path ending in each stage (after make timing)
make bit-addition             # Nexys A7 bitstream for any program -> bitstreams/addition.bit
make bit-bsort                # -> bitstreams/bsort.bit (same as: make bitstream PROG=bsort)
make bit-matmul               # accelerator program: accelerator added -> bitstreams/matmul.bit
make bit-addition MEM=0       # 1-cycle on-chip memory instead of caches -> bitstreams/addition_mem0.bit
make board-ui                 # window: program the board and show the switch settings
make tables                   # rebuild results/RESULTS.md from the CSV files
make clean                    # delete simulation outputs (keeps programs and the bitstream)
```

## Folders

| Folder | Contents |
|---|---|
| `rtl/` | the design (see below) |
| `sim/` | testbenches, reference model, run scripts |
| `sim/unit/` | one self-checking testbench per module + `run_unit.sh` (`make units`) |
| `sw/` | programs: course programs, benchmarks, directed tests, build script |
| `sw/fuzz/` | random program generator `gen_fuzz.py` (run by `sim/run_fuzz.sh`, `make fuzz`) |
| `sw/accel/` | programs that use the systolic accelerator |
| `demo/` | `terminal_demo.sh`: the terminal demo, step by step |
| `docs/` | short design notes and study results, one topic per file (see `docs/README.md`) |
| `baseline3/` | the 3-stage processor used as the comparison baseline (configuration r1) |
| `timing/` | Vivado synthesis/place/route scripts for Fmax and area |
| `fpga/` | Nexys A7-100T demo (top level, pins, bitstream script) |
| `tools/` | `board_ui.py`: window to program the board (`make board-ui`) |
| `results/` | CSV results, regression logs, Vivado reports and `make_tables.sh` (builds `RESULTS.md`) |
| `build/` | generated files (programs, simulations, Vivado runs); can be deleted |
| `bitstreams/` | board bitstreams, one per program (`make bit-<program>`); local only (in `.gitignore`) |

## Design files (`rtl/`)

| File | What it is |
|---|---|
| `core8.v` | pipeline top level: wires the 8 stages, register-file clear after reset, global stall/redirect control, events |
| `if1_stage.v` | IF1: PC register, BTB lookup (`bpu`), next PC |
| `if2_stage.v` | IF2: fetch register (PC + prediction); the instruction comes from the instruction port |
| `id_stage.v` | ID: decode, immediate, register file, bypass, load-use hazard, forward selects |
| `ex1_stage.v` | EX1: forwarding mux, ALU, branch compare, address and jump target |
| `ex2_stage.v` | EX2: prediction check / redirect, predictor update, store byte enables |
| `mem1_stage.v` | MEM1: data-port request |
| `mem2_stage.v` | MEM2: load alignment and sign extension |
| `wb_stage.v` | WB: register write, commit, illegal-instruction flag |
| `bpu.v` | branch prediction unit: direct-mapped BTB with 2-bit counters (lookup in IF1, update in EX2) |
| `regfile.v` | 32x32 register file in LUTRAM (cleared in 32 cycles after reset) |
| `iport.v` | instruction side: `iport_tcm` (1-cycle memory), `icache` (L1 I-cache), `iport_unc` (uncached) |
| `dport.v` | data side: `dport_tcm`, `dcache` (write-through + write buffer), `dport_unc` (uncached) |
| `dcache_wb.v` | default L1 D-cache: write-back + write-allocate, early tag lookup in EX2 |
| `slow_mem.v` | main memory with configurable latency and 4-word bursts (stands in for DDR2) |
| `soc8.v` | core + chosen memory system + 13 performance counters |
| `sa_pe.v`, `sa_array4x4.v`, `sa_ctrl.v`, `sa_top.v`, `sa_mmio.v` | 4x4 systolic matrix accelerator: processing element, grid, control, top, CPU registers (`docs/accelerator.md`) |
| `rv8_defs.vh` | opcode / funct3 constants |

`soc8` parameters:

| Parameter | Meaning | Default |
|---|---|---|
| `BP_EN` | 1 = BTB + 2-bit predictor, 0 = predict not-taken | 1 |
| `MEM_MODE` | 0 = on-chip 1-cycle memories, 1 = L1 caches + slow memory, 2 = uncached slow memory | 0 |
| `LATENCY` | main-memory latency in cycles | 25 |
| `IC_LINES`, `DC_LINES` | cache lines of 16 B (64 = 1 KB) | 64 |
| `DC_WB` | D-cache policy: 1 = write-back, 0 = write-through | 1 |
| `AW` | log2 of each memory's size in bytes (14 = 16 KB) | 14 |
| `SA_EN` | 1 = systolic accelerator at `0x0002_0000` (`docs/mmio_map.md`) | 0 |

## Pipeline behaviour

| Situation | Handling | Cost |
|---|---|---|
| ALU result used by the next instructions | bypassed in ID from EX2/MEM1/MEM2/WB, or forwarded in EX1 from EX2 | 0 cycles |
| load result used by the next instruction | ID holds the instruction until the load reaches MEM2 | up to 3 cycles |
| branch/jump predicted correctly | BTB redirects fetch in IF1 | 0 cycles |
| branch/jump mispredicted | resolved in EX2, IF1..EX1 flushed | 4 cycles |
| I-cache miss | front end waits, older instructions continue | 30 cycles at latency 25 |
| D-cache miss | whole pipeline stalls (plus a write-back burst if the victim is dirty) | 31 cycles (clean) / 66 cycles (dirty) at latency 25 |

## Configurations

| Name | Configuration |
|---|---|
| r1 | 3-stage baseline (`baseline3/`): run with `make base3` or `make compare`, not `CFG=r1` |
| r2 | 8-stage, predict not-taken, on-chip memory |
| r3 | 8-stage + branch prediction, on-chip memory |
| r4 | 8-stage + branch prediction + L1 caches, fast main memory (latency 1): cost of the caches |
| r5 | 8-stage + branch prediction, no cache, slow main memory (latency 25): why caches are needed |
| r6 | 8-stage + branch prediction + L1 caches, slow main memory (latency 25): benefit of the caches |
| s3, s4, s5, s6 | r3, r4, r5, r6 with the systolic accelerator |

`CFG=` (and `run_sim.sh -c`) accepts only r2..r6 and s3..s6. Any other name stops
with an error instead of silently running the default r3. A custom configuration
can still be given as `name=GENERICS`, e.g. `r6_l50=BP_EN=1,MEM_MODE=1,LATENCY=50`.

## How to run the scripts directly (Git Bash, Vivado 2025.2)

The quick way is `make` (see "Quick start" above). These are the scripts the
Makefile calls; run them directly when you need their options. Without `-o`,
`run_sim.sh` and `run_base3.sh` append to the official CSV files in `results/`.
If Vivado is installed somewhere else, change `VIVADO_BIN` in the `Makefile`.

```bash
bash sw/build.sh                       # compile all programs -> build/progs/<name>/
bash sim/run_sim.sh                    # all programs x r2..r6 -> results/sim_results.csv
bash sim/run_sim.sh -c "r3" -p "bsort" # one program, one configuration
bash sim/run_base3.sh                  # all programs on the 3-stage -> results/base3_results.csv
bash timing/run_timing.sh              # Vivado Fmax/area for r1..r6 -> results/timing_results.csv
bash results/make_tables.sh            # result tables -> results/RESULTS.md
bash fpga/build_bitstream.sh bsort     # board bitstream -> bitstreams/bsort.bit
bash fpga/build_bitstream.sh code_addition 0  # 1-cycle on-chip memory -> bitstreams/code_addition_mem0.bit
bash fpga/build_bitstream.sh matmul    # accelerator program: accelerator added -> bitstreams/matmul.bit
```

Results kept in `results/`: `sim_results.csv` (r2-r6), `base3_results.csv`
(r1), `sweep_results.csv` (latency / policy / size sweeps),
`timing_results.csv`, `timing_reports/<configuration>/` (Vivado reports and
the Tcl used), `fuzz_results.csv` (random programs), `accel_results.csv`
(accelerator programs), the regression logs `regress_*.log` and `RESULTS.md`
(all tables).

### Board bitstreams

One process for every program: `make bit-<program>` (or `make bitstream PROG=<program>`)
builds the board design with that program preloaded and saves it as
`bitstreams/<program>.bit`, named exactly as you typed it (`bit-addition` →
`addition.bit`, `bit-code_addition` → `code_addition.bit`). Each program keeps its own
file, so building one never overwrites another.

- **Any program** from `make programs` works: course programs (short names `addition`,
  `sort`, `negative`, `xor` or the full names), benchmarks, directed tests.
- **Accelerator programs** (`matmul`, `matmul_hw`, `matmul_sw`) get the systolic
  accelerator (`SA_EN=1`) automatically; all others are built without it.
- **Memory:** caches + 25-cycle memory by default; `MEM=0` gives 1-cycle on-chip memory
  and the name ends in `_mem0`.
- The timing and size reports are `build/fpga/<name>_timing.rpt` and `<name>_util.rpt`;
  the build prints the WNS (must not be negative). Each build takes several minutes.
- `bitstreams/` is in `.gitignore`: bitstreams stay on your PC and are never pushed.
- `make bitstream-sa` is kept as a shortcut for `make bit-matmul`.

Each simulation prints one line, e.g.
`RESULT status=PASS cycles=217885 instret=133372 ctrl=40140 mispred=6360 ...`.
A run passes only if every committed instruction (PC, register write,
store) matched the reference model (`sim/iss.vh`).
Extra configurations can be given inline:
`-c "r6_l50=BP_EN=1,MEM_MODE=1,LATENCY=50"`.

## Programs (`sw/`)

| Group | Programs |
|---|---|
| course programs (`legacy/`, compiled at -O0) | code_addition, code_negative, code_sort, fibonacci, xor_test |
| benchmarks (`bench/`, -O2) | bsort, crc32, sieve, transpose, listchase, fibrec, bsearch |
| directed tests (`tests/`) | hazards, byteload, isa_selfcheck, nohazard, btb_alias |
| accelerator programs (`accel/`, -O2, need `SA_EN = 1`) | matmul (hardware checked against software), matmul_hw, matmul_sw (one multiplication each, to compare cycles) |

Benchmarks are linked with `start.S` + `link.ld`: code at address 0, data
at 0x10000 (the memories decode only the low address bits), stack at the
top of the 16 KB data memory. A program ends when it jumps to address 0.
The 3-stage baseline has no AUIPC, so `hazards`, `isa_selfcheck`,
`nohazard` and `btb_alias` run on the 8-stage only.

## Board demo (Nexys A7-100T)

| Control | Function |
|---|---|
| SW15-14 | 00 step (BTNC = one CPU clock), 01 slow (8 Hz, or 1 Hz with SW13 up), 1x full speed (100 MHz) |
| SW13 | slow mode at 1 Hz |
| SW12 | LED15..0 show the PC (bits 15..0) instead of the events below |
| SW3-0 | value on the 7-segment display: 0 cycles, 1 instructions, 2 branches, 3 mispredicts, 4/5 I$ accesses/misses, 6/7 D$ accesses/misses, 8 load-use stalls, 9 I-miss stalls, A D-miss stalls, B taken, C D$ write-backs, D PC, E accelerator USER register, F accelerator cycles |
| SW4 | display in decimal (0) or hex (1) |
| BTNU | clear the counters |
| CPU_RESETN | reset |
| LED15..10 | taken, predicted taken, mispredict/flush, load-use stall, I-miss stall, D-miss stall |
| LED9..0 | PC[11:2] |
| RGB LD16 | D-cache: green hit, red miss |
| RGB LD17 | branch: green predicted correctly, red mispredicted |

The board design uses 256 B caches so misses are easy to see (`bsort.bit` is the main demo).
A `_mem0` build (`make bit-<program> MEM=0`) uses 1-cycle on-chip memory, so with
SW12, SW13 and SW14 up the PC on the LEDs moves on every clock tick. `matmul.bit` runs `matmul`:
at full speed in hex (SW15, SW4 up), SW3-0 = E shows `0000600D` when the
accelerator's results equal the software's. Step-by-step instructions are in
`docs/demo_script.md`.

### Board UI (`tools/board_ui.py`)

A small window (Python 3 with tkinter, Windows) that programs the board without
opening Vivado:

```
make board-ui                                  # the window
py -3 tools/board_ui.py --check                # is a board connected? (no programming)
py -3 tools/board_ui.py --program bitstreams/matmul.bit   # program one bitstream, no window
```

It lists the bitstreams in `bitstreams/`, `build/fpga/` and `fpga/` (or browse to any `.bit`).
`bsort.bit` and `matmul.bit` get guided checks; any other program gets the general switch help.
It
programs the board through Vivado's hardware manager, and remembers the last
bitstream in `build/board_ui_last.json`. The board sends nothing back to the
PC, so the window cannot read the switches or the display: it shows which
switches to set and what the display should show, and you can click the
switches in the window to see what each setting does. Vivado is taken from
`C:/AMDDesignTools/2025.2/Vivado/bin`; set `VIVADO_BIN` to use another install.

## Comparative study: how many stages? (`split_study/`)

To check how we got from 3 to 8 stages, we repeated the design step by step: start
from the 3-stage, find its longest stage with Vivado, split that stage in two, check
the new pipeline against the reference model, time it again, and repeat up to 8.
Every step is a real pipeline (`split_study/p3` … `p8`): it passes all 17 programs with
every register write checked, and it is placed and routed with the same part, memories
and 5 ns constraint as r1. None of the steps has a branch predictor.

| Step | Stages | Split (longest stage of the step before) | Fmax (MHz) | CPI | Time, 7 benchmarks (µs) |
|---|---|---|---|---|---|
| p3 | 3 | start: clean copy of the 3-stage | 96.9 | 1.25 | 11,711 |
| p4 | 4 | EX → register read \| EX | 120.6 | 1.37 | 10,350 |
| p5 | 5 | + MEM stage (load data registered) | 133.2 | 1.43 | 9,730 |
| p6 | 6 | EX → EX1 (compute) \| EX2 (branch, memory) | **175.7** | 1.61 | **8,346** |
| p7 | 7 | EX1 → forwarding \| ALU | 179.6 | 2.13 | 10,761 |
| p8 | 8 | IF/ID → IF \| ID | 186.9 | 2.25 | 10,947 |

Compared with the full design on the same 7 benchmarks:

| Design | Stages | Branch predictor | Fmax (MHz) | CPI | Time (µs) |
|---|---|---|---|---|---|
| p6 | 6 | no | 175.7 | 1.61 | 8,346 |
| 8-stage, r2 | 8 | no | 172.7 | 1.69 | 8,877 |
| 8-stage, r3 | 8 | yes (BTB) | 173.0 | 1.29 | 6,759 |

What the study shows:

- Up to 6 stages every split pays: 1.81× the clock of the 3-stage and 29 % less run time.
- From 6 on, the longest stage is the forwarding mux + ALU. It is a loop (a result goes
  straight back into the ALU for the next instruction), so cutting it gains only 2 % of
  clock but adds a stall after every dependent instruction. p7 and p8 have a faster
  clock but are slower than p6.
- Without branch prediction, the 6-stage p6 is 6 % faster than our 8-stage (r2): about
  the same clock, fewer stall cycles.

**Conclusion: by this comparative study we found more improvement with 6 stages than
with 8.** Simply adding stages stops paying after 6 for this design on this FPGA. Our
8-stage (r3) is still the fastest design we measured, but its lead over p6 comes mainly
from the branch predictor, the bypass in ID and the forwarding in EX1, not from the two
extra stages. p6 resolves branches in EX2 like the 8-stage, so the same predictor
would very likely help it in the same way; a 6-stage with the BTB was not built.
Details: `split_study/README.md`.
