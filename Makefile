# Makefile for the 8-stage RV32I pipeline. Run from Git Bash in this folder.
# It wraps the scripts in sw/, sim/, timing/, fpga/ and results/.
#
#   make addition              run one program (same names as the 3-stage flow)
#   make bsort CFG=r6          any program on any configuration (r2 .. r6)
#   make help                  list everything
#
# Simulation runs write their CSV to build/make_*.csv, never to results/.

SHELL := bash

CFG   ?= r3
PROG  ?= bsort
LINES ?= 40

# program names (same as build/progs/<name>)
LEGACY  := code_addition code_negative code_sort fibonacci xor_test
BENCH   := bsort crc32 sieve transpose listchase fibrec bsearch
TESTS   := hazards byteload isa_selfcheck nohazard btb_alias
BOARD   := lab_addition
PROGRAMS := $(LEGACY) $(BENCH) $(TESTS) $(BOARD)

# generics of each configuration (same as sim/run_sim.sh)
GEN_r2 := BP_EN=0,MEM_MODE=0
GEN_r3 := BP_EN=1,MEM_MODE=0
GEN_r4 := BP_EN=1,MEM_MODE=1,LATENCY=1
GEN_r5 := BP_EN=1,MEM_MODE=2,LATENCY=25
GEN_r6 := BP_EN=1,MEM_MODE=1,LATENCY=25

# cache studies of report chapter 7 (all with BP_EN=1, MEM_MODE=1)
SWEEP_CFGS := r6_l10=BP_EN=1,MEM_MODE=1,LATENCY=10 \
              r6_l50=BP_EN=1,MEM_MODE=1,LATENCY=50 \
              r6_wt=BP_EN=1,MEM_MODE=1,LATENCY=25,DC_WB=0 \
              r6_256=BP_EN=1,MEM_MODE=1,LATENCY=25,IC_LINES=16,DC_LINES=16 \
              r6_4k=BP_EN=1,MEM_MODE=1,LATENCY=25,IC_LINES=256,DC_LINES=256
SWEEP_PROGS ?= $(BENCH)

VIVADO_BIN := /c/AMDDesignTools/2025.2/Vivado/bin

.PHONY: help programs sim unit units units-sweep sweep boardsim all-progs addition sort negative fibonacci xor \
        $(PROGRAMS) trace regress base3 compare timing stage-paths bitstream bitstream-lab tables clean fuzz fuzz3 check coverage

help:
	@echo "Programs (run on CFG=$(CFG), every instruction checked against the reference model):"
	@echo "  make addition | sort | negative | fibonacci | xor      the 3-stage course programs"
	@echo "  make bsort | crc32 | sieve | transpose | listchase | fibrec | bsearch"
	@echo "  make hazards | byteload | isa_selfcheck | nohazard | btb_alias   directed tests"
	@echo "  make sim PROG=crc32 CFG=r6                             same thing with variables"
	@echo "  CFG = r2 (no predictor) r3 (predictor, default) r4/r6 (caches) r5 (no cache, slow memory)"
	@echo ""
	@echo "Other targets:"
	@echo "  make programs        compile all programs to build/progs/ (needs riscv-none-elf-gcc)"
	@echo "  make all-progs       every program on CFG"
	@echo "  make trace PROG=hazards   pipeline trace, first LINES (=$(LINES)) cycles"
	@echo "  make regress         all programs x r2..r6 (several minutes)"
	@echo "  make sweep           cache studies: latency 10/50, write-through, 256 B and 4 KB caches"
	@echo "  make unit TB=tb_x    one unit testbench from sim/unit/ (prints PASS/FAIL)"
	@echo "  make units           every unit testbench in sim/unit/"
	@echo "  make units-sweep     memory unit tests at latency 1/10/50 and 256 B / 4 KB caches"
	@echo "  make fuzz N=20 SEED=1 [DENSE=1]   N random programs x r2..r6, checked against the reference model"
	@echo "  make fuzz3 N=20 SEED=1            random programs on the 3-stage and the 8-stage: same checksum"
	@echo "  make check           units + regress + fuzz N=20 (everything that must pass before a merge)"
	@echo "  make coverage        instruction / forwarding coverage table -> build/coverage.md"
	@echo "  make base3 PROG=..   the program on the corrected 3-stage"
	@echo "  make compare PROG=.. 3-stage vs 8-stage (CFG) for one program"
	@echo "  make boardsim        board top level (clock gate, step mode) with PROG, checked against the reference model"
	@echo "  make timing CFGS=\"r1 r3\"   Vivado Fmax/area (slow; writes results/timing_results.csv)"
	@echo "  make stage-paths CFG=r3     slowest path ending in each stage (after make timing)"
	@echo "  make bitstream PROG=bsort  Nexys A7 bitstream -> build/fpga/riscv8_demo.bit"
	@echo "  make bitstream-lab   lab-style demo (lab program, PC on LEDs, 1 Hz) -> build/fpga/riscv8_lab.bit"
	@echo "  make boardsim PROG=lab_addition LAB=1   simulate that lab-style build"
	@echo "  make tables          rebuild results/RESULTS.md from the CSV files"
	@echo "  make clean           delete simulation outputs (keeps programs and the bitstream)"

programs:
	bash sw/build.sh

# --- one program --------------------------------------------------------
$(PROGRAMS):
	@bash sim/run_sim.sh -c "$(CFG)" -p "$@" -o "$(CURDIR)/build/make_sim.csv"

sim:
	@bash sim/run_sim.sh -c "$(CFG)" -p "$(PROG)" -o "$(CURDIR)/build/make_sim.csv"

# short names of the 3-stage Makefile
addition:  code_addition
sort:      code_sort
negative:  code_negative
xor:       xor_test

all-progs:
	@bash sim/run_sim.sh -c "$(CFG)" -p "$(PROGRAMS)" -o "$(CURDIR)/build/make_sim.csv"

# --- pipeline trace -----------------------------------------------------
trace:
	@bash sim/run_sim.sh -c "trace=$(GEN_$(CFG)),TRACE=1" -p "$(PROG)" -w simtrace -o "$(CURDIR)/build/make_trace.csv" > /dev/null
	@cd build/simtrace && cp "../progs/$(PROG)/imem.hex" "../progs/$(PROG)/dmem.hex" . && \
	  PATH="$$PATH:$(VIVADO_BIN)" xsim snap_trace -R | grep " IF1 " | head -n $(LINES)

# --- regression and baseline --------------------------------------------
regress:
	@bash sim/run_sim.sh -o "$(CURDIR)/build/make_regress.csv"

sweep:
	@bash sim/run_sim.sh -c "$(SWEEP_CFGS)" -p "$(SWEEP_PROGS)" -w simsweep -o "$(CURDIR)/build/make_sweep.csv"

TB ?= tb_regfile
unit:
	@bash sim/unit/run_unit.sh $(TB) $(P)