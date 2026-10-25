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