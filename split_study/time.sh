#!/bin/bash
# time.sh <step> : Vivado synthesis + place + route of split_study/<step>/core.v
# with the same wrapper, memories, part and 5 ns constraint as timing/run_timing.sh
# for r1. Writes split_study/<step>/timing.txt: WNS, Fmax, size, and the worst
# path ending in every register group (= the length of every stage).
set -e
S="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$S/.." && pwd)"
STEP="$1"
VIVADO="/c/AMDDesignTools/2025.2/Vivado/bin/vivado.bat"
W="$ROOT/build/split/time_$STEP"
rm -rf "$W"; mkdir -p "$W"; cd "$W"
cp "$ROOT/build/progs/bsort/imem.hex" "$ROOT/build/progs/bsort/dmem.hex" .
SW="$(cd "$S" && pwd -W)"; RW="$(cd "$ROOT" && pwd -W)"
cat > run.tcl <<EOF
read_verilog [list "$SW/common/units.v" "$SW/$STEP/core.v" "$RW/baseline3/memory.v" "$RW/timing/timing_top3.v"]
synth_design -top timing_top3 -part xc7a100tcsg324-1 -mode out_of_context
create_clock -period 5.0 -name clk [get_ports clk]
opt_design
place_design
phys_opt_design
route_design
write_checkpoint -force routed.dcp
report_utilization -file util.rpt
report_timing -max_paths 1 -file worst.rpt
set p [get_timing_paths -max_paths 1 -setup]
puts "WNS|[get_property SLACK \$p]"
# worst path ending in each register group (name without bit index / replica suffix)
set paths [get_timing_paths -setup -max_paths 30000 -nworst 1 -unique_pins]
array set best {}
foreach q \$paths {
    set end [get_property ENDPOINT_PIN \$q]
    set cell [file dirname \$end]
    regsub {^pipe_u/} \$cell {} cell
    regsub {_reg(\[[0-9]+\])*(_replica.*|_rep.*|_inv.*)?\$} \$cell {} key
    regsub {_reg_[0-9_]+.*\$} \$key {} key
    regsub {\[[0-9]+\]} \$key {} key
    set d [get_property DATAPATH_DELAY \$q]
    if {![info exists best(\$key)] || \$d > [lindex \$best(\$key) 0]} {
        set sp [get_property STARTPOINT_PIN \$q]
        regsub {^pipe_u/} \$sp {} sp
        set best(\$key) [list \$d [get_property LOGIC_LEVELS \$q] \$sp]
    }
}
foreach k [array names best] { puts "GRP|\$k|[join \$best(\$k) |]" }
EOF
"$VIVADO" -mode batch -nojournal -nolog -source run.tcl > vivado.out 2>&1 || { tail -20 vivado.out; exit 1; }
wns=$(grep '^WNS|' vivado.out | cut -d'|' -f2)
fmax=$(awk -v w="$wns" 'BEGIN { printf "%.1f", 1000 / (5 - w) }')
u() { grep -E "^\| $1 " util.rpt | head -1 | awk -F'|' '{gsub(/ /,"",$3); print $3}'; }
{
  echo "step=$STEP wns=$wns fmax=$fmax lut=$(u 'Slice LUTs') lutram=$(u '  LUT as Memory') ff=$(u 'Slice Registers')"
  grep '^GRP|' vivado.out | cut -d'|' -f2- | sort -t'|' -k2 -g -r | head -25 |
    awk -F'|' '{ printf "  %-34s %6.3f ns %3d levels  from %s\n", $1, $2, $3, $4 }'
} > "$S/$STEP/timing.txt"
cat "$S/$STEP/timing.txt"
