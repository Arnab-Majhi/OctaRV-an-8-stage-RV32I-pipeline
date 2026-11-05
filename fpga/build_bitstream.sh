#!/bin/bash
# build_bitstream.sh [program] [mem_mode] [sa_en]
# Builds the Nexys A7-100T demo bitstream with the given program (default
# bsort) preloaded in the main memory.
#   mem_mode 1 (default): caches + 25-cycle memory -> build/fpga/riscv8_demo.bit
#   mem_mode 0: 1-cycle on-chip memory, lab demo  -> build/fpga/riscv8_lab.bit
#   sa_en 1: with the systolic accelerator        -> build/fpga/riscv8_sa.bit
set -e
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
RW="$(cd "$ROOT" && pwd -W)"
VIVADO="/c/AMDDesignTools/2025.2/Vivado/bin/vivado.bat"
PROG="${1:-bsort}"
MODE="${2:-1}"
SA="${3:-0}"
if [ "$SA" = 1 ]; then BIT=riscv8_sa; RPT=sa_
elif [ "$MODE" = 0 ]; then BIT=riscv8_lab; RPT=lab_
else BIT=riscv8_demo; RPT=; fi

W="$ROOT/build/fpga"
mkdir -p "$W"; cd "$W"
PD="$ROOT/build/progs"; [ -d "$PD/$PROG" ] || PD="$ROOT/build/progs_sa"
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
report_timing_summary -file ${RPT}timing.rpt
report_utilization -file ${RPT}util.rpt
write_bitstream -force ${BIT}.bit
EOF
"$VIVADO" -mode batch -nojournal -nolog -source build.tcl > vivado.out 2>&1 || { tail -30 vivado.out; exit 1; }
grep -A3 "WNS(ns)" ${RPT}timing.rpt | head -4
ls -la ${BIT}.bit
