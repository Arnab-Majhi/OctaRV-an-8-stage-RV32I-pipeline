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
