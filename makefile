# cache studies of report chapter 7 (all with BP_EN=1, MEM_MODE=1)
SWEEP_CFGS := r6_l10=BP_EN=1,MEM_MODE=1,LATENCY=10 \
              r6_l50=BP_EN=1,MEM_MODE=1,LATENCY=50 \
              r6_wt=BP_EN=1,MEM_MODE=1,LATENCY=25,DC_WB=0 \
              r6_256=BP_EN=1,MEM_MODE=1,LATENCY=25,IC_LINES=16,DC_LINES=16 \
              r6_4k=BP_EN=1,MEM_MODE=1,LATENCY=25,IC_LINES=256,DC_LINES=256
SWEEP_PROGS ?= $(BENCH)

sweep:
	@bash sim/run_sim.sh -c "$(SWEEP_CFGS)" -p "$(SWEEP_PROGS)" -w simsweep -o "$(CURDIR)/build/make_sweep.csv"
