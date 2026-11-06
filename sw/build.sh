#!/bin/bash
# Build every program into build/progs/<name>/{imem.hex,dmem.hex,prog.dis}
#   sw/legacy/*.c : the 3-stage course programs, built exactly like the
#                   3-stage flow (gcc -c, no linking, -O0)
#   sw/bench/*.c  : benchmarks, linked with start.S + link.ld at -O2
#   sw/tests/*.S  : directed assembly tests, linked with link.ld
set -e
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SW="$ROOT/sw"
OUT="$ROOT/build/progs"
WORDS=4096                                    # 16 KB per memory (AW = 14)

CC=riscv-none-elf-gcc
OBJCOPY=riscv-none-elf-objcopy
OBJDUMP=riscv-none-elf-objdump
ARCH="-march=rv32i -mabi=ilp32"
CFLAGS="$ARCH -O2 -ffreestanding -fno-builtin -nostdlib -msmall-data-limit=0"
LDFLAGS=(-T "$SW/link.ld" -Wl,--no-warn-rwx-segments)

mkdir -p "$OUT"

finish() {   # finish <name> <elf> <text-sections> <data-sections>
    local d="$OUT/$1"
    $OBJCOPY $3 -O binary "$2" "$d/imem.bin"
    $OBJCOPY $4 -O binary "$2" "$d/dmem.bin"
    $OBJDUMP -d "$2" > "$d/prog.dis"
    sh "$SW/bin2hex.sh" "$d/imem.bin" "$d/imem.hex" $WORDS
    sh "$SW/bin2hex.sh" "$d/dmem.bin" "$d/dmem.hex" $WORDS
    local n=$(grep -cE '^\s+[0-9a-f]+:' "$d/prog.dis" || true)
    local au=$(grep -cE '\sauipc\s' "$d/prog.dis" || true)
    printf "  %-12s %5d instr  %6d B data  auipc=%d\n" "$1" "$n" "$(stat -c %s "$d/dmem.bin")" "$au"
}

echo "legacy (3-stage flow):"
for f in "$SW"/legacy/*.c; do
    n=$(basename "$f" .c); mkdir -p "$OUT/$n"
    $CC -c "$f" -o "$OUT/$n/prog.elf" $ARCH
    finish "$n" "$OUT/$n/prog.elf" "" "-j .data"
done

echo "benchmarks:"
for f in "$SW"/bench/*.c; do
    n=$(basename "$f" .c); mkdir -p "$OUT/$n"
    $CC $CFLAGS "${LDFLAGS[@]}" "$SW/start.S" "$f" -o "$OUT/$n/prog.elf"
    finish "$n" "$OUT/$n/prog.elf" "-j .text" "-j .data"
done

echo "directed tests:"
for f in "$SW"/tests/*.S; do
    n=$(basename "$f" .S); mkdir -p "$OUT/$n"
    $CC $ARCH -nostdlib "${LDFLAGS[@]}" "$f" -o "$OUT/$n/prog.elf"
    finish "$n" "$OUT/$n/prog.elf" "-j .text" "-j .data"
done

# sw/board/*.hex : instruction hex files given ready-made (the lab's board demo
# program); data memory starts as zeros
echo "board (given hex):"
for f in "$SW"/board/*.hex; do
    n=$(basename "$f" .hex); d="$OUT/$n"; mkdir -p "$d"
    cp "$f" "$d/imem.hex"
    : > "$d/dmem.bin"; sh "$SW/bin2hex.sh" "$d/dmem.bin" "$d/dmem.hex" $WORDS
    # listing: hex words -> little-endian bytes -> objdump
    awk '{ w = $1; print substr(w,7,2) substr(w,5,2) substr(w,3,2) substr(w,1,2) }' "$f" | xxd -r -p > "$d/imem.bin"
    $OBJDUMP -D -b binary -m riscv:rv32 -M no-aliases "$d/imem.bin" > "$d/prog.dis" 2>/dev/null || true
    printf "  %-12s %5d instr (given)\n" "$n" "$(grep -cv '^0\{8\}' "$f")"
done

# sw/accel/*.c : programs that use the systolic accelerator, kept apart from
# build/progs because they only run on configurations with SA_EN=1 (make accel)
echo "accelerator programs:"
OUT="$ROOT/build/progs_sa"
for f in "$SW"/accel/*.c; do
    n=$(basename "$f" .c); mkdir -p "$OUT/$n"
    $CC $CFLAGS "${LDFLAGS[@]}" "$SW/start.S" "$f" -o "$OUT/$n/prog.elf"
    finish "$n" "$OUT/$n/prog.elf" "-j .text" "-j .data"
done
