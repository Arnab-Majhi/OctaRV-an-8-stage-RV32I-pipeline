#!/bin/bash
# run_unit.sh <tb_name> [NAME=VALUE ...] : compile rtl/*.v + sim/unit/<tb_name>.v, run it,
# exit 0 only if the testbench printed a line starting with PASS.
# NAME=VALUE overrides a testbench parameter, e.g.  run_unit.sh tb_icache L=50 LINES=256
set -e
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
export PATH="$PATH:/c/AMDDesignTools/2025.2/Vivado/bin"
TB="$1"; shift
TOP="$TB"; TAG="$TB"; EXTRA=""
W_PARAMS=""
if [ $# -gt 0 ]; then
  TOP=top_u
  TAG="$TB$(printf '_%s' "$@" | tr '=' '-')"
  W_PARAMS=$(printf '.%s,' "$@" | sed -E 's/\.([A-Za-z_]+)=([^,]+)/.\1(\2)/g; s/,$//')
fi
W="$ROOT/build/unit/$TAG"
mkdir -p "$W" && cd "$W"
if [ "$TOP" = top_u ]; then        # wrapper module (the xelab .bat mangles -generic_top A=B)
  echo "module top_u; $TB #($W_PARAMS) t(); endmodule" > top_u.v
  EXTRA=top_u.v
fi
xvlog -i "$ROOT/rtl" -i "$ROOT/sim" "$ROOT"/rtl/*.v "$ROOT/sim/unit/$TB.v" $EXTRA > xvlog.out 2>&1 || { cat xvlog.out; exit 1; }
xelab "$TOP" -s "$TAG" > xelab.out 2>&1 || { cat xelab.out; exit 1; }
xsim "$TAG" -R > xsim.out 2>&1
grep -E '^(PASS|FAIL|ERROR)' xsim.out
grep -q '^PASS' xsim.out
