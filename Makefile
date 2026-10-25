BOARD   := lab_addition
PROGRAMS := $(LEGACY) $(BENCH) $(TESTS) $(BOARD)
VIVADO_BIN := /c/AMDDesignTools/2025.2/Vivado/bin
# board top level (top_nexys + BUFGCE) with PROG preloaded: full-speed run checked
# against the reference model, then step mode
boardsim:
	@mkdir -p build/simboard && cd build/simboard && cp "../progs/$(PROG)/imem.hex" "../progs/$(PROG)/dmem.hex" . && \
	  export PATH="$$PATH:$(VIVADO_BIN)" && \
	  xvlog $(if $(LAB),-d LAB_MEM) -i ../../rtl -i ../../sim ../../rtl/*.v ../../fpga/top_nexys.v ../../sim/tb_nexys.v \
	    $(VIVADO_BIN)/../data/verilog/src/glbl.v > xvlog.out 2>&1 || { cat xvlog.out; exit 1; } ; \
	  xelab -L unisims_ver tb_nexys glbl -s snapb > xelab.out 2>&1 || { cat xelab.out; exit 1; } ; \
	  xsim snapb -R | grep -E "FULL|STEP|LAB|MISMATCH|ERROR"
bitstream:
	bash fpga/build_bitstream.sh $(PROG)
# lab-style board demo: the lab's program, 1-cycle on-chip memory, PC on the LEDs
LAB_PROG ?= lab_addition
bitstream-lab:
	bash fpga/build_bitstream.sh $(LAB_PROG) 0

# cache studies of report chapter 7 (all with BP_EN=1, MEM_MODE=1)
SWEEP_CFGS := r6_l10=BP_EN=1,MEM_MODE=1,LATENCY=10 \
              r6_l50=BP_EN=1,MEM_MODE=1,LATENCY=50 \
              r6_wt=BP_EN=1,MEM_MODE=1,LATENCY=25,DC_WB=0 \
              r6_256=BP_EN=1,MEM_MODE=1,LATENCY=25,IC_LINES=16,DC_LINES=16 \
              r6_4k=BP_EN=1,MEM_MODE=1,LATENCY=25,IC_LINES=256,DC_LINES=256
SWEEP_PROGS ?= $(BENCH)

sweep:
	@bash sim/run_sim.sh -c "$(SWEEP_CFGS)" -p "$(SWEEP_PROGS)" -w simsweep -o "$(CURDIR)/build/make_sweep.csv"

# memory unit tests at other latencies and cache sizes (LINES 16 = 256 B, 256 = 4 KB)
UNIT_SWEEP := "tb_slow_mem L=1" "tb_slow_mem L=10" "tb_slow_mem L=50" \
              "tb_icache L=10" "tb_icache L=50" "tb_icache LINES=16" "tb_icache LINES=256" \
              "tb_dcache_wb L=10" "tb_dcache_wb L=50" "tb_dcache_wb LINES=16" "tb_dcache_wb LINES=256"
units-sweep:
	@fail=0; for t in $(UNIT_SWEEP); do echo "== $$t"; bash sim/unit/run_unit.sh $$t || fail=$$((fail+1)); done; \
	 echo "unit sweep: 11 runs, $$fail failed"; [ $$fail -eq 0 ]

tables:
	bash results/make_tables.sh
	@echo "  make bitstream-lab   lab-style demo (lab program, PC on LEDs, 1 Hz) -> build/fpga/riscv8_lab.bit"
	@echo "  make boardsim PROG=lab_addition LAB=1   simulate that lab-style build"
