#!/bin/bash
# run_sim.sh [-c "cfg ..."] [-p "prog ..."] [-o results.csv] [-w workdir] [-d progs_dir]
# Runs programs on the 8-stage configurations in Vivado xsim and checks each
# against the reference model. Default: all report configurations x all programs.
#
#   r2 : 8-stage, predict not-taken, on-chip 1-cycle memory
#   r3 : 8-stage + branch prediction, on-chip memory
#   r4 : 8-stage + BP + L1 caches, fast main memory (latency 1)
#   r5 : 8-stage + BP, no cache, slow main memory (latency 25)
#   r6 : 8-stage + BP + L1 caches, slow main memory (latency 25)
#   s3, s4, s5, s6 : r3, r4, r5, r6 with the systolic accelerator (SA_EN=1)
# Extra configs can be given as name=GENERICS, e.g. "r6_l50=BP_EN=1,MEM_MODE=1,LATENCY=50"
set -e
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
export PATH="$PATH:/c/AMDDesignTools/2025.2/Vivado/bin"

declare -A GEN=(
  [r2]="BP_EN=0,MEM_MODE=0"
  [r3]="BP_EN=1,MEM_MODE=0"
  [r4]="BP_EN=1,MEM_MODE=1,LATENCY=1"
  [r5]="BP_EN=1,MEM_MODE=2,LATENCY=25"
  [r6]="BP_EN=1,MEM_MODE=1,LATENCY=25"
  [s3]="BP_EN=1,MEM_MODE=0,SA_EN=1"
  [s4]="BP_EN=1,MEM_MODE=1,LATENCY=1,SA_EN=1"
  [s5]="BP_EN=1,MEM_MODE=2,LATENCY=25,SA_EN=1"
  [s6]="BP_EN=1,MEM_MODE=1,LATENCY=25,SA_EN=1"
)
CFGS="r2 r3 r4 r5 r6"
PD="$ROOT/build/progs"                    # -d: folder with <prog>/imem.hex, dmem.hex
PROGS=""
CSV="$ROOT/results/sim_results.csv"

WD=sim
while getopts "c:p:o:w:d:" o; do
  case $o in c) CFGS="$OPTARG";; p) PROGS="$OPTARG";; o) CSV="$OPTARG";; w) WD="$OPTARG";; d) PD="$OPTARG";; esac
done
[ -n "$PROGS" ] || PROGS=$(ls "$PD")

W="$ROOT/build/$WD"
mkdir -p "$W" "$(dirname "$CSV")"
cd "$W"

# one wrapper top per configuration (the xelab .bat wrapper mangles "-generic_top A=B")
: > cfg_tops.v
for c in $CFGS; do
  name="${c%%=*}"
  if [[ "$c" == *=* ]]; then g="${c#*=}"; else g="${GEN[$c]}"; fi
  if [[ "$c" != *=* && -z "${GEN[$c]+x}" ]]; then
    if [ "$c" = r1 ]; then
      echo "r1 is the 3-stage baseline: use  make base3 PROG=<program>  or  make compare PROG=<program>" >&2
    else
      echo "unknown configuration '$c' (known: ${!GEN[*]})" >&2
    fi
    exit 1
  fi
  params=$(echo "$g" | sed -E 's/([A-Z_]+)=([0-9]+)/.\1(\2)/g')
  echo "module top_$name; tb_soc8 #($params) t(); endmodule" >> cfg_tops.v
done

xvlog -i "$ROOT/rtl" -i "$ROOT/sim" "$ROOT"/rtl/*.v "$ROOT/sim/tb_soc8.v" cfg_tops.v > xvlog.out 2>&1 || { cat xvlog.out; exit 1; }

for c in $CFGS; do
  name="${c%%=*}"
  xelab "top_$name" -s "snap_$name" > "xelab_$name.out" 2>&1 || { cat "xelab_$name.out"; exit 1; }
done

[ -f "$CSV" ] || echo "prog,cfg,status,cycles,instret,ctrl,mispred,taken,ic_acc,ic_miss,dc_acc,dc_miss,dc_wb,lu_stall,i_stall,d_stall,a0,exc" > "$CSV"

fails=0
for p in $PROGS; do
  for c in $CFGS; do
    name="${c%%=*}"
    cp "$PD/$p/imem.hex" "$PD/$p/dmem.hex" .
    line=$(xsim "snap_$name" -R 2>&1 | grep -E '^(RESULT|MISMATCH|COVER)' || true)
    # coverage line (instructions, forwarding paths, load-use cases) next to the CSV
    cov=$(echo "$line" | grep '^COVER' || true)
    [ -z "$cov" ] || echo "$p $name ${cov#COVER }" >> "${CSV%.csv}_cover.txt"
    line=$(echo "$line" | grep -v '^COVER' || true)
    res=$(echo "$line" | grep '^RESULT' || echo "RESULT status=FAIL why=no_result")
    echo "$line" | grep '^MISMATCH' || true
    st=$(echo "$res" | sed -E 's/.*status=([A-Z]+).*/\1/')
    [ "$st" = PASS ] || fails=$((fails+1))
    printf "%-14s %-8s %s\n" "$p" "$name" "$(echo "$res" | sed 's/^RESULT //')"
    v() { echo "$res" | sed -nE "s/.* $1=([-0-9]+).*/\1/p"; }
    echo "$p,$name,$st,$(v cycles),$(v instret),$(v ctrl),$(v mispred),$(v taken),$(v ic_acc),$(v ic_miss),$(v dc_acc),$(v dc_miss),$(v dc_wb),$(v lu_stall),$(v i_stall),$(v d_stall),$(v a0),$(v exc)" >> "$CSV"
  done
done
echo "failures: $fails"
