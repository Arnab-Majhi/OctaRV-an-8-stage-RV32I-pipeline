#!/bin/bash
# run_base3.sh [-p "prog ..."] [-o results.csv] [-d progs_dir]
# Runs the programs on the fixed 3-stage pipeline (RISCV_Three_Stage/modules,
# used unmodified) and checks every register write against the reference model.
set -e
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
THREE="${THREE:-$ROOT/baseline3}"
export PATH="$PATH:/c/AMDDesignTools/2025.2/Vivado/bin"
PD="$ROOT/build/progs"
PROGS=""
CSV="$ROOT/results/base3_results.csv"
while getopts "p:o:d:" o; do case $o in p) PROGS="$OPTARG";; o) CSV="$OPTARG";; d) PD="$OPTARG";; esac; done
[ -n "$PROGS" ] || PROGS=$(ls "$PD")

W="$ROOT/build/sim3"
mkdir -p "$W" "$(dirname "$CSV")"
cd "$W"
xvlog -i "$THREE" -i "$ROOT/sim" "$THREE/pipeline.v" "$THREE/IF_ID.v" "$THREE/execute.v" \
      "$THREE/wb.v" "$ROOT/sim/tb3.v" > xvlog.out 2>&1 || { cat xvlog.out; exit 1; }
xelab tb3 -s snap3 > xelab.out 2>&1 || { cat xelab.out; exit 1; }

[ -f "$CSV" ] || echo "prog,status,cycles,instret,a0" > "$CSV"
fails=0
for p in $PROGS; do
  cp "$PD/$p/imem.hex" "$PD/$p/dmem.hex" .
  out=$(xsim snap3 -R 2>&1 | grep -E '^(RESULT|MISMATCH)' || true)
  echo "$out" | grep '^MISMATCH' || true
  res=$(echo "$out" | grep '^RESULT' || echo "RESULT status=FAIL why=no_result")
  v() { echo "$res" | sed -nE "s/.* $1=([-0-9]+).*/\1/p"; }
  st=$(echo "$res" | sed -E 's/.*status=([A-Z]+).*/\1/')
  [ "$st" = PASS ] || fails=$((fails+1))
  printf "%-14s %s\n" "$p" "$(echo "$res" | sed 's/^RESULT //')"
  echo "$p,$st,$(v cycles),$(v instret),$(v a0)" >> "$CSV"
done
echo "failures: $fails"
