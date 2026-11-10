#!/bin/bash
# run.sh <step> [prog ...] : simulate split_study/<step>/core.v on the programs
# (default: all of build/progs) and check every register write against the
# reference model. Output: one line per program, results in split_study/<step>/sim.csv
set -e
S="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$S/.." && pwd)"
STEP="$1"; shift
PROGS="${*:-$(ls "$ROOT/build/progs")}"
export PATH="$PATH:/c/AMDDesignTools/2025.2/Vivado/bin"
W="$ROOT/build/split/sim_$STEP"
mkdir -p "$W"; cd "$W"
xvlog -i "$ROOT/sim" "$S/common/units.v" "$S/$STEP/core.v" "$S/tb.v" > xvlog.out 2>&1 || { cat xvlog.out; exit 1; }
xelab tbs -s snap > xelab.out 2>&1 || { cat xelab.out; exit 1; }
CSV="$S/$STEP/sim.csv"
echo "prog,status,cycles,instret,a0" > "$CSV"
fails=0
for p in $PROGS; do
  cp "$ROOT/build/progs/$p/imem.hex" "$ROOT/build/progs/$p/dmem.hex" .
  out=$(xsim snap -R 2>&1 | grep -E '^(RESULT|MISMATCH)' || true)
  echo "$out" | grep '^MISMATCH' || true
  res=$(echo "$out" | grep '^RESULT' || echo "RESULT status=FAIL why=no_result")
  v() { echo "$res" | sed -nE "s/.* $1=([-0-9]+).*/\1/p"; }
  st=$(echo "$res" | sed -E 's/.*status=([A-Z]+).*/\1/')
  [ "$st" = PASS ] || fails=$((fails+1))
  printf "%-14s %s\n" "$p" "$(echo "$res" | sed 's/^RESULT //')"
  echo "$p,$st,$(v cycles),$(v instret),$(v a0)" >> "$CSV"
done
echo "failures: $fails"
