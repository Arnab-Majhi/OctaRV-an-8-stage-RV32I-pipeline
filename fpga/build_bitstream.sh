#!/bin/bash
# build_bitstream.sh [program] [mem_mode] [name]
# Builds the Nexys A7-100T bitstream with the given program (default bsort)
# preloaded in the main memory, and names it after the program:
#   bitstreams/<name>.bit      (local copy, not in git; also build/fpga/<name>.bit)
#   build/fpga/<name>_timing.rpt, build/fpga/<name>_util.rpt
# program  : a folder in build/progs/ or build/progs_sa/ (run `make programs` first).
#            Programs in build/progs_sa/ (sw/accel/) get the accelerator (SA_EN=1).
# mem_mode : 1 (default) caches + 25-cycle memory, 0 1-cycle on-chip memory
#            (the name then ends in _mem0)
# name     : file name to use (default: the program name); the Makefile passes the
#            short name you typed, e.g. `make bit-addition` -> addition.bit
set -e
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
RW="$(cd "$ROOT" && pwd -W)"
VIVADO="/c/AMDDesignTools/2025.2/Vivado/bin/vivado.bat"
PROG="${1:-bsort}"
MODE="${2:-1}"
NAME="${3:-$PROG}"
[ "$MODE" = 0 ] && NAME="${NAME}_mem0"

if [ -d "$ROOT/build/progs/$PROG" ]; then PD="$ROOT/build/progs"; SA=0
elif [ -d "$ROOT/build/progs_sa/$PROG" ]; then PD="$ROOT/build/progs_sa"; SA=1
else echo "no compiled program '$PROG' in build/progs or build/progs_sa (run make programs)"; exit 1; fi
echo "building $NAME.bit: program $PROG, MEM_MODE=$MODE, SA_EN=$SA (takes several minutes)"

W="$ROOT/build/fpga"
mkdir -p "$W"; cd "$W"
cp "$PD/$PROG/imem.hex" "$PD/$PROG/dmem.hex" .

cat > build.tcl <<EOF
read_verilog [glob "$RW/rtl/*.v"]
read_verilog [list "$RW/fpga/top_nexys.v"]
read_xdc [list "$RW/fpga/nexys_a7.xdc"]
synth_design -top top_nexys -part xc7a100tcsg324-1 -include_dirs [list "$RW/rtl"] -generic MEM_MODE=$MODE -generic SA_EN=$SA
opt_design
place_design
phys_opt_design
route_design
report_timing_summary -file ${NAME}_timing.rpt
report_utilization -file ${NAME}_util.rpt
write_bitstream -force ${NAME}.bit
EOF
"$VIVADO" -mode batch -nojournal -nolog -source build.tcl > vivado.out 2>&1 || { tail -30 vivado.out; exit 1; }
grep -A3 "WNS(ns)" ${NAME}_timing.rpt | head -4
mkdir -p "$ROOT/bitstreams"
cp "${NAME}.bit" "$ROOT/bitstreams/${NAME}.bit"
echo "-> bitstreams/${NAME}.bit"
