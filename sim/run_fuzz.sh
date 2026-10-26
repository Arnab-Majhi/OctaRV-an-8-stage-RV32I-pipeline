#!/bin/bash
# run_fuzz.sh [-n N] [-s SEED] [-l LENGTH] [-d] [-c "cfg ..."] [-o results.csv] [-j JOBS] [-3]
# Random-program testing: generates N random RV32I programs (sw/fuzz/gen_fuzz.py),
# builds them, and runs each on the 8-stage configurations with every committed
# instruction checked against the reference model (sim/run_sim.sh).
#   -d   dense mode: most instructions depend on one of the previous 3 results
#   -3   cross-check: programs without auipc, also run on the 3-stage (sim/run_base3.sh);
#        the final checksum a0 must be the same on both processors
# Programs go to build/fuzz/<tag>/ (never into build/progs, so make regress is unchanged).
set -e
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SW="$ROOT/sw"
N=10; SEED=1; LEN=300; DENSE=""; CFGS="r2 r3 r4 r5 r6"; CSV="$ROOT/build/make_fuzz.csv"; THREE=0; J=4
while getopts "n:s:l:dc:o:j:3" o; do
  case $o in n) N="$OPTARG";; s) SEED="$OPTARG";; l) LEN="$OPTARG";; d) DENSE="--dense";;
             c) CFGS="$OPTARG";; o) CSV="$OPTARG";; j) J="$OPTARG";; 3) THREE=1;; esac
done
if command -v py >/dev/null 2>&1; then PY="py -3"; elif command -v python3 >/dev/null 2>&1; then PY=python3; else PY=python; fi

NOAUIPC=""; TAG="seed${SEED}${DENSE:+_dense}"
if [ $THREE = 1 ]; then NOAUIPC="--no-auipc"; TAG="${TAG}_noauipc"; fi
F="$ROOT/build/fuzz/$TAG"
rm -rf "$F"; mkdir -p "$F/src" "$F/progs"
$PY "$SW/fuzz/gen_fuzz.py" --out "$F/src" --count "$N" --seed "$SEED" --length "$LEN" $DENSE $NOAUIPC

# build exactly like the directed tests in sw/build.sh
CC=riscv-none-elf-gcc; OBJCOPY=riscv-none-elf-objcopy; OBJDUMP=riscv-none-elf-objdump
for s in "$F"/src/*.S; do
  n=$(basename "$s" .S); d="$F/progs/$n"; mkdir -p "$d"
  $CC -march=rv32i -mabi=ilp32 -nostdlib -T "$SW/link.ld" -Wl,--no-warn-rwx-segments "$s" -o "$d/prog.elf"
  $OBJCOPY -j .text -O binary "$d/prog.elf" "$d/imem.bin"
  $OBJCOPY -j .data -O binary "$d/prog.elf" "$d/dmem.bin"
  $OBJDUMP -d "$d/prog.elf" > "$d/prog.dis"
  sh "$SW/bin2hex.sh" "$d/imem.bin" "$d/imem.hex" 4096
  sh "$SW/bin2hex.sh" "$d/dmem.bin" "$d/dmem.hex" 4096
done
PROGS=$(ls "$F/progs")
echo "built $N programs in $F/progs"

# same configurations as run_sim.sh, with a short cycle limit: a random program runs
# a few thousand cycles, so a hang fails in seconds instead of after 60 M cycles
declare -A GEN=([r2]="BP_EN=0,MEM_MODE=0" [r3]="BP_EN=1,MEM_MODE=0" [r4]="BP_EN=1,MEM_MODE=1,LATENCY=1"
                [r5]="BP_EN=1,MEM_MODE=2,LATENCY=25" [r6]="BP_EN=1,MEM_MODE=1,LATENCY=25")
CFG_LIST=""
for c in $CFGS; do CFG_LIST="$CFG_LIST $c=${GEN[$c]},MAXCYC=200000"; done

# -j J: split the programs over J simulators running at the same time
# (each in its own work folder), then merge their CSV files
parts=()                                    # array: the paths contain spaces ("Hardware Lab")
for g in $(seq 0 $((J - 1))); do
  sub=$(echo $PROGS | tr ' ' '\n' | awk -v g=$g -v j=$J 'NR % j == g' | tr '\n' ' ')
  [ -n "$sub" ] || continue
  rm -f "$CSV.part$g"
  bash "$ROOT/sim/run_sim.sh" -d "$F/progs" -p "$sub" -c "$CFG_LIST" -w "simfuzz$g" -o "$CSV.part$g" \
       > "$F/run$g.log" 2>&1 &
  parts+=("$CSV.part$g")
done
wait
[ -s "$CSV" ] || head -1 "${parts[0]}" > "$CSV"
for p in "${parts[@]}"; do
  tail -n +2 "$p" >> "$CSV"; rm -f "$p"
  [ ! -f "${p}_cover.txt" ] || { cat "${p}_cover.txt" >> "${CSV%.csv}_cover.txt"; rm -f "${p}_cover.txt"; }
done
total=$(echo $PROGS | wc -w); runs=$((total * $(echo $CFGS | wc -w)))
fails=$(grep -c ',FAIL,' "$CSV" || true)
grep -h '^MISMATCH' "$F"/run*.log || true
echo "random programs: $total programs x $(echo $CFGS | wc -w) configurations = $runs runs, failures in $CSV: $fails"
[ "$fails" -eq 0 ]

if [ $THREE = 1 ]; then
  C3="${CSV%.csv}_3stage.csv"
  bash "$ROOT/sim/run_base3.sh" -d "$F/progs" -p "$PROGS" -o "$C3" | tail -1
  # same final checksum on both processors (8-stage: first configuration given)
  first=${CFGS%% *}
  diff=0
  for p in $PROGS; do
    a8=$(grep "^$p,$first," "$CSV" | tail -1 | cut -d, -f17)
    a3=$(grep "^$p," "$C3" | tail -1 | cut -d, -f5)
    [ "$a8" = "$a3" ] || { echo "CHECKSUM DIFFERS $p: 8-stage $a8, 3-stage $a3"; diff=$((diff+1)); }
  done
  echo "3-stage vs 8-stage checksums: $N programs, $diff different"
  [ $diff -eq 0 ]
fi
