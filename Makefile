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
# board builds: MEM=1 caches + slow memory, MEM=0 1-cycle on-chip memory
MEM   ?= 1

# program names (same as build/progs/<name>)
LEGACY  := code_addition code_negative code_sort fibonacci xor_test
BENCH   := bsort crc32 sieve transpose listchase fibrec bsearch
TESTS   := hazards byteload isa_selfcheck nohazard btb_alias
ACCEL   := matmul matmul_hw matmul_sw
PROGRAMS := $(LEGACY) $(BENCH) $(TESTS)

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
        $(PROGRAMS) trace regress base3 compare timing stage-paths bitstream bitstream-sa board-ui accel accel-regress $(ACCEL) tables clean fuzz fuzz3 check coverage

help:
	@echo "Programs (run on CFG=$(CFG), every instruction checked against the reference model):"
	@echo "  make addition | sort | negative | fibonacci | xor      the 3-stage course programs"
	@echo "  make bsort | crc32 | sieve | transpose | listchase | fibrec | bsearch"
	@echo "  make hazards | byteload | isa_selfcheck | nohazard | btb_alias   directed tests"
	@echo "  make sim PROG=crc32 CFG=r6                             same thing with variables"
	@echo "  CFG = r2 (no predictor) r3 (predictor, default) r4/r6 (caches) r5 (no cache, slow memory)"
	@echo "  r1 = the 3-stage: make base3 PROG=bsort (CFG=r1 is an error)"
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
	@echo "  make base3 PROG=..   the program on the corrected 3-stage (r1)"
	@echo "  make compare PROG=.. 3-stage vs 8-stage (CFG) for one program"
	@echo "  make boardsim        board top level (clock gate, step mode) with PROG, checked against the reference model"
	@echo "  make timing CFGS=\"r1 r3\"   Vivado Fmax/area (slow; writes results/timing_results.csv)"
	@echo "  make stage-paths CFG=r3     slowest path ending in each stage (after make timing)"
	@echo "  make bitstream PROG=addition   Nexys A7 bitstream for any program -> bitstreams/addition.bit"
	@echo "  make bit-addition    the same, shorter: bit-bsort, bit-bsearch, bit-matmul (accelerator added) ..."
	@echo "                       MEM=0: 1-cycle on-chip memory -> bitstreams/<name>_mem0.bit"
	@echo "  make bitstream-sa    = make bitstream PROG=matmul (accelerator board demo)"
	@echo "  make board-ui        window to program the Nexys A7 and show the switch settings"
	@echo "  make matmul | matmul_hw | matmul_sw   one accelerator program on s3 (hardware vs software)"
	@echo "  make accel           systolic accelerator programs on s3..s6 (r3..r6 + accelerator)"
	@echo "  make accel-regress   all normal programs with the accelerator present (s3, s6)"
	@echo "  make boardsim PROG=matmul SA=1   board top level with the accelerator"
	@echo "  make boardsim PROG=code_addition MEM=0   board top level with 1-cycle on-chip memory"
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

# --- systolic accelerator (programs in build/progs_sa, configurations s3..s6) --
SA_CFGS ?= s3 s4 s5 s6
$(ACCEL):
	@bash sim/run_sim.sh -d "$(CURDIR)/build/progs_sa" -c "s3" -p "$@" -w simsa -o "$(CURDIR)/build/make_accel.csv"

accel:
	@rm -f build/make_accel.csv build/make_accel_cover.txt
	@bash sim/run_sim.sh -d "$(CURDIR)/build/progs_sa" -c "$(SA_CFGS)" -w simsa -o "$(CURDIR)/build/make_accel.csv"

accel-regress:
	@rm -f build/make_accel_regress.csv build/make_accel_regress_cover.txt
	@bash sim/run_sim.sh -c "s3 s6" -w simsa -o "$(CURDIR)/build/make_accel_regress.csv"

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

# memory unit tests at other latencies and cache sizes (LINES 16 = 256 B, 256 = 4 KB)
UNIT_SWEEP := "tb_slow_mem L=1" "tb_slow_mem L=10" "tb_slow_mem L=50" \
              "tb_icache L=10" "tb_icache L=50" "tb_icache LINES=16" "tb_icache LINES=256" \
              "tb_dcache_wb L=10" "tb_dcache_wb L=50" "tb_dcache_wb LINES=16" "tb_dcache_wb LINES=256"
units-sweep:
	@fail=0; for t in $(UNIT_SWEEP); do echo "== $$t"; bash sim/unit/run_unit.sh $$t || fail=$$((fail+1)); done; \
	 echo "unit sweep: 11 runs, $$fail failed"; [ $$fail -eq 0 ]

UNITS := $(basename $(notdir $(wildcard sim/unit/tb_*.v)))
units:
	@fail=0; for t in $(UNITS); do bash sim/unit/run_unit.sh $$t || fail=$$((fail+1)); done; \
	 echo "unit tests: $(words $(UNITS)) run, $$fail failed"; [ $$fail -eq 0 ]

base3:
	@bash sim/run_base3.sh -p "$(PROG)" -o "$(CURDIR)/build/make_base3.csv"

# --- random programs (sw/fuzz/gen_fuzz.py) --------------------------------
N    ?= 20
SEED ?= 1
fuzz:
	@rm -f build/make_fuzz.csv build/make_fuzz_cover.txt
	@bash sim/run_fuzz.sh -n $(N) -s $(SEED) $(if $(DENSE),-d) -o "$(CURDIR)/build/make_fuzz.csv"

fuzz3:
	@rm -f build/make_fuzz3.csv build/make_fuzz3_3stage.csv build/make_fuzz3_cover.txt
	@bash sim/run_fuzz.sh -n $(N) -s $(SEED) -3 -c r3 -o "$(CURDIR)/build/make_fuzz3.csv"

# everything that must pass before a pull request is merged
check:
	@rm -f build/make_regress.csv build/make_regress_cover.txt
	@$(MAKE) --no-print-directory units
	@$(MAKE) --no-print-directory regress
	@$(MAKE) --no-print-directory fuzz N=20
	@echo "make check: all passed"

# coverage table from the COVER lines of the last regress and fuzz runs
if_exists = $(if $(wildcard $(2)),"$(1)=$(2)")
coverage:
	@py -3 sim/cover_report.py $(call if_exists,regression,build/make_regress_cover.txt) \
	   $(call if_exists,random,results/fuzz_results_cover.txt) \
	   $(call if_exists,random dense,results/fuzz_dense_results_cover.txt) \
	   $(call if_exists,random no-auipc,results/fuzz_3stage_results_cover.txt) > build/coverage.md
	@echo "written build/coverage.md"

# board top level (top_nexys + BUFGCE) with PROG preloaded: full-speed run checked
# against the reference model, then step mode
boardsim:
	@mkdir -p build/simboard && cd build/simboard && P=../progs/$(PROG); [ -d "$$P" ] || P=../progs_sa/$(PROG); cp "$$P/imem.hex" "$$P/dmem.hex" . && \
	  export PATH="$$PATH:$(VIVADO_BIN)" && \
	  xvlog $(if $(filter 0,$(MEM)),-d MEM0) $(if $(SA),-d SA_ON) -i ../../rtl -i ../../sim ../../rtl/*.v ../../fpga/top_nexys.v ../../sim/tb_nexys.v \
	    $(VIVADO_BIN)/../data/verilog/src/glbl.v > xvlog.out 2>&1 || { cat xvlog.out; exit 1; } ; \
	  xelab -L unisims_ver tb_nexys glbl -s snapb > xelab.out 2>&1 || { cat xelab.out; exit 1; } ; \
	  xsim snapb -R | grep -E "FULL|STEP|LAB|MISMATCH|ERROR"

compare: base3 sim

# --- Vivado ---------------------------------------------------------------
CFGS ?= r1 r3
timing:
	bash timing/run_timing.sh $(CFGS)

# slowest path ending in each stage, from the routed design of `make timing` (CFG=r3 default)
stage-paths:
	@cd build/timing/$(CFG) && $(VIVADO_BIN)/vivado.bat -mode batch -nojournal -nolog \
	   -source ../../../timing/stage_paths.tcl -tclargs routed.dcp > stage_paths.out 2>&1 || { tail -20 stage_paths.out; exit 1; }
	@cat build/timing/$(CFG)/stage_paths.rpt

# Board bitstream for any program, named after the program, in bitstreams/ (not in git):
#   make bitstream PROG=addition   -> bitstreams/addition.bit
#   make bit-addition              -> the same, shorter (bit-bsort, bit-bsearch, bit-matmul, ...)
#   MEM=0                          -> 1-cycle on-chip memory instead of caches: <name>_mem0.bit
# Accelerator programs (sw/accel: matmul, matmul_hw, matmul_sw) get the accelerator automatically.
# Short names of the course programs work too (addition, sort, negative, xor).
BITNAME_addition := code_addition
BITNAME_sort     := code_sort
BITNAME_negative := code_negative
BITNAME_xor      := xor_test
bitstream:
	bash fpga/build_bitstream.sh "$(or $(BITNAME_$(PROG)),$(PROG))" "$(MEM)" "$(PROG)"

bit-%:
	@$(MAKE) --no-print-directory bitstream PROG=$*

# accelerator board demo (PASS code on the display) = make bitstream PROG=matmul
bitstream-sa:
	@$(MAKE) --no-print-directory bitstream PROG=matmul

# window that programs the board with a chosen bitstream and shows the switch settings
board-ui:
	py -3 tools/board_ui.py

tables:
	bash results/make_tables.sh

clean:
	rm -rf build/sim build/sim3 build/simtrace build/simsweep build/unit build/simboard build/simfuzz* build/fuzz build/simdbg build/simsa
	rm -f build/make_sim.csv build/make_trace.csv build/make_regress.csv build/make_base3.csv build/make_sweep.csv
