#!/bin/bash
# terminal_demo.sh [-y] : the terminal part of the demo (docs/demo_script.md, part 1).
# Runs each step with make, prints what to say first, and waits for Enter
# between steps (-y: run everything without waiting).
# Run from Git Bash in the project folder:  bash demo/terminal_demo.sh
cd "$(dirname "$0")/.." || exit 1
WAIT=1; [ "$1" = "-y" ] && WAIT=0

step() {   # step <number> <title> <what to say> <command ...>
  n="$1"; title="$2"; say="$3"; shift 3
  echo
  echo "=================================================================="
  echo " Step $n: $title"
  echo "------------------------------------------------------------------"
  echo " Say: $say"
  echo " \$ $*"
  echo "=================================================================="
  [ $WAIT = 1 ] && read -r -p " [Enter] to run, Ctrl+C to stop " _
  "$@" 2>&1 | grep -vE '^make|Entering directory|Leaving directory' | cut -c1-200
}

step 1 "one program, every instruction checked" \
  "Bubble sort of 200 numbers on the 8-stage with branch prediction. PASS = all 133,372 instructions gave the same register writes and stores as the reference model." \
  make bsort

step 2 "the same program on the 3-stage" \
  "Same result (a0), fewer cycles, but each 3-stage cycle is 9.98 ns instead of 5.78 ns: 1,924 us vs 1,259 us, 1.53x faster." \
  make compare PROG=bsort

step 3 "branch prediction off" \
  "Without the predictor every taken branch is a wrong guess: compare mispred with step 1." \
  make bsort CFG=r2

step 4 "slow main memory without and with caches" \
  "25-cycle main memory: millions of cycles without caches (r5), about the same as on-chip memory with two 1 KB caches (r6)." \
  make bsort CFG=r5
step 4b "... and with the caches" "Look at cycles, ic_miss and dc_miss." make bsort CFG=r6

step 5 "inside the pipeline" \
  "One line per cycle, one column per stage. lu=1 is the load-use stall; f1=10 forwards the load data from WB." \
  make trace PROG=hazards LINES=70

step 6 "module unit tests" \
  "Every stage and memory module also has its own self-checking testbench." \
  make units

step 7 "the board design in simulation" \
  "The exact board top level, clock gate included: bsort checked in lockstep, then 5 button presses must give 5 clocks." \
  make boardsim

step 8 "random programs" \
  "Five new random programs on all five configurations, every instruction checked. Different every time we change SEED." \
  make fuzz N=5 SEED=$RANDOM

echo
echo "Terminal demo finished. Results: build/make_*.csv; all report tables: results/RESULTS.md"
