#!/bin/sh
# bin2hex.sh <in.bin> <out.hex> <words>
# Little-endian 32-bit words, one per line, padded with zeros to <words>.
# Same output format as the 3-stage project's bin2hex.py (needs no Python).
in="$1"; out="$2"; words="$3"
{ [ -s "$in" ] && od -An -v -tx4 -w4 "$in" | tr -d ' '; yes 00000000 | head -n "$words"; } \
  | head -n "$words" \
  | awk '{ printf "%s // 32'"'"'h%08x\n", $1, (NR-1)*4 }' > "$out"
