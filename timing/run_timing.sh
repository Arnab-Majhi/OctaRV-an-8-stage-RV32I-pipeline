#!/bin/bash
# run_timing.sh [cfg ...]
# Vivado synthesis + place + route (out-of-context, xc7a100tcsg324-1) for each
# configuration, all with the same clock constraint, and a summary of
# WNS -> Fmax plus LUT/FF/BRAM use in results/timing_results.csv.
#
#   r1 : 3-stage baseline (baseline3/, corrected copy of RISCV_Three_Stage)
#   r2..r6 : 8-stage configurations (same meaning as sim/run_sim.sh)
#   s3, s6 : r3, r6 with the systolic accelerator (only when named)
set -e
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
RW="$(cd "$ROOT" && pwd -W)"                 # Windows-style path for Vivado
VIVADO="/c/AMDDesignTools/2025.2/Vivado/bin/vivado.bat"
PERIOD="${PERIOD:-5.0}"
PROG="${PROG:-bsort}"                       # program image used to initialise memories
CFGS="${*:-r1 r2 r3 r4 r5 r6}"
CSV="$ROOT/results/timing_results.csv"

declare -A GEN=(
  [r2]="BP_EN=0 MEM_MODE=0"
  [r3]="BP_EN=1 MEM_MODE=0"
  [r4]="BP_EN=1 MEM_MODE=1 LATENCY=1"
  [r5]="BP_EN=1 MEM_MODE=2 LATENCY=25"
  [r6]="BP_EN=1 MEM_MODE=1 LATENCY=25"
  [s3]="BP_EN=1 MEM_MODE=0 SA_EN=1"
  [s6]="BP_EN=1 MEM_MODE=1 LATENCY=25 SA_EN=1"
)

mkdir -p "$ROOT/results"
[ -f "$CSV" ] || echo "cfg,period_ns,wns_ns,fmax_mhz,lut,lutram,ff,bram36,worst_from,worst_to" > "$CSV"

for c in $CFGS; do
  W="$ROOT/build/timing/$c"
  rm -rf "$W"; mkdir -p "$W"; cd "$W"
  cp "$ROOT/build/progs/$PROG/imem.hex" "$ROOT/build/progs/$PROG/dmem.hex" .

  if [ "$c" = r1 ]; then
    B="$RW/baseline3"
    cat > run.tcl <<EOF
read_verilog [list "$B/pipeline.v" "$B/IF_ID.v" "$B/execute.v" "$B/wb.v" "$B/memory.v" "$RW/timing/timing_top3.v"]
synth_design -top timing_top3 -part xc7a100tcsg324-1 -mode out_of_context -include_dirs [list "$B"]
EOF
  else
    gens=""
    for g in ${GEN[$c]}; do gens="$gens -generic $g"; done
    cat > run.tcl <<EOF
read_verilog [glob "$RW/rtl/*.v"]
synth_design -top soc8 -part xc7a100tcsg324-1 -mode out_of_context -include_dirs [list "$RW/rtl"] $gens
EOF
  fi
  cat >> run.tcl <<EOF
create_clock -period $PERIOD -name clk [get_ports clk]
opt_design
place_design
phys_opt_design
route_design
write_checkpoint -force routed.dcp
report_timing_summary -max_paths 10 -file summary.rpt
report_timing -max_paths 3 -nworst 1 -file paths.rpt
report_utilization -file util.rpt
set p [get_timing_paths -max_paths 1 -setup]
puts "TIMING|[get_property SLACK \$p]|[get_property STARTPOINT_PIN \$p]|[get_property ENDPOINT_PIN \$p]"
EOF
  echo "== $c: running Vivado"
  "$VIVADO" -mode batch -nojournal -nolog -source run.tcl > vivado.out 2>&1 || { tail -20 vivado.out; exit 1; }

  t=$(grep '^TIMING|' vivado.out | tail -1)
  wns=$(echo "$t" | cut -d'|' -f2)
  from=$(echo "$t" | cut -d'|' -f3); to=$(echo "$t" | cut -d'|' -f4)
  fmax=$(awk -v p="$PERIOD" -v w="$wns" 'BEGIN { printf "%.1f", 1000 / (p - w) }')
  u() { grep -E "^\| $1 " util.rpt | head -1 | awk -F'|' '{gsub(/ /,"",$3); print $3}'; }
  lut=$(u "Slice LUTs"); lutram=$(u "  LUT as Memory"); ff=$(u "Slice Registers"); bram=$(u "Block RAM Tile")
  [ -n "$lut" ] || lut=$(grep -E "^\| CLB LUTs|^\| Slice LUTs" util.rpt | head -1 | awk -F'|' '{gsub(/ /,"",$3); print $3}')
  echo "$c,$PERIOD,$wns,$fmax,$lut,$lutram,$ff,$bram,$from,$to" >> "$CSV"
  echo "   WNS=$wns ns  Fmax=$fmax MHz  LUT=$lut LUTRAM=$lutram FF=$ff BRAM=$bram"
  echo "   worst path: $from -> $to"
done
