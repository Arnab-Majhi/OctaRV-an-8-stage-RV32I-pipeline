#!/bin/bash
# make_tables.sh : builds results/RESULTS.md from
#   results/base3_results.csv   (3-stage cycles, sim/run_base3.sh)
#   results/sim_results.csv     (8-stage cycles + counters, sim/run_sim.sh)
#   results/timing_results.csv  (Fmax / area, timing/run_timing.sh)
# Run time = cycles / Fmax.  Speedup = run time of row 1 / run time of row N.
D="$(cd "$(dirname "$0")" && pwd)"
BENCH="bsort crc32 sieve transpose listchase fibrec bsearch"
CFGS="r1 r2 r3 r4 r5 r6"
OUT="$D/RESULTS.md"

awk -F, -v bench="$BENCH" -v cfgs="$CFGS" '
FNR == 1 { file++; next }
file == 1 { c3[$1] = $3; st3[$1] = $2; ins[$1] = $4 }                      # base3
file == 2 { cy[$1, $2] = $4; ins[$1] = $5; st[$1, $2] = $3;               # sim
            ctrl[$1, $2] = $6; mis[$1, $2] = $7;
            dacc[$1, $2] = $11; dmiss[$1, $2] = $12; dwb[$1, $2] = $13;
            iacc[$1, $2] = $9;  imiss[$1, $2] = $10;
            lu[$1, $2] = $14; ist[$1, $2] = $15; dst[$1, $2] = $16 }
file == 3 { fmax[$1] = $4; lut[$1] = $5; lr[$1] = $6; ff[$1] = $7; br[$1] = $8; wns[$1] = $3 }
file == 4 { cy[$1, $2] = $4; dacc[$1, $2] = $11; dmiss[$1, $2] = $12; dwb[$1, $2] = $13 }                 # sweeps
END {
    nb = split(bench, B, " "); nc = split(cfgs, C, " ")
    for (b = 1; b <= nb; b++) cy[B[b], "r1"] = c3[B[b]]
    name["r1"] = "3-stage (fixed baseline)"
    name["r2"] = "8-stage, predict not-taken"
    name["r3"] = "8-stage + branch prediction"
    name["r4"] = "8-stage + BP + L1 caches, fast memory (1 cycle)"
    name["r5"] = "8-stage + BP, no cache, slow memory (25 cycles)"
    name["r6"] = "8-stage + BP + L1 caches, slow memory (25 cycles)"

    print "## Timing and area (Vivado, xc7a100tcsg324-1, routed, same constraint)\n"
    print "| Row | Configuration | WNS (ns) | Fmax (MHz) | LUTs | LUTRAM | FFs | BRAM36 |"
    print "|---|---|---|---|---|---|---|---|"
    for (c = 1; c <= nc; c++) { k = C[c]
        printf "| %s | %s | %s | **%s** | %s | %s | %s | %s |\n", k, name[k], wns[k], fmax[k], lut[k], lr[k], ff[k], br[k] }

    print "\n## Cycles per benchmark (all runs checked instruction-by-instruction against the reference model)\n"
    printf "| Benchmark | Instructions |"; for (c = 1; c <= nc; c++) printf " %s |", C[c]; print ""
    printf "|---|---|"; for (c = 1; c <= nc; c++) printf "---|"; print ""
    for (b = 1; b <= nb; b++) { p = B[b]; printf "| %s | %d |", p, ins[p]
        for (c = 1; c <= nc; c++) printf " %d |", cy[p, C[c]]; print "" }

    print "\n## CPI (cycles / instruction)\n"
    printf "| Benchmark |"; for (c = 1; c <= nc; c++) printf " %s |", C[c]; print ""
    printf "|---|"; for (c = 1; c <= nc; c++) printf "---|"; print ""
    for (c = 1; c <= nc; c++) gl[C[c]] = 0
    for (b = 1; b <= nb; b++) { p = B[b]; printf "| %s |", p
        for (c = 1; c <= nc; c++) { k = C[c]; v = cy[p, k] / ins[p]; gl[k] += log(v); printf " %.2f |", v }
        print "" }
    printf "| **geo. mean** |"; for (c = 1; c <= nc; c++) printf " **%.2f** |", exp(gl[C[c]] / nb); print ""

    print "\n## Run time (us) = cycles / Fmax, and speedup over the 3-stage\n"
    printf "| Benchmark |"; for (c = 1; c <= nc; c++) printf " %s |", C[c]; print ""
    printf "|---|"; for (c = 1; c <= nc; c++) printf "---|"; print ""
    for (c = 1; c <= nc; c++) gs[C[c]] = 0
    for (b = 1; b <= nb; b++) { p = B[b]; printf "| %s |", p
        t1 = cy[p, "r1"] / fmax["r1"]
        for (c = 1; c <= nc; c++) { k = C[c]; t = cy[p, k] / fmax[k]; s = t1 / t; gs[k] += log(s)
            printf " %.0f (%.2fx) |", t, s }
        print "" }
    printf "| **geo. mean speedup** |"; for (c = 1; c <= nc; c++) printf " **%.2fx** |", exp(gs[C[c]] / nb); print ""

    print "\n## Branch prediction (EX2-resolved branches and jumps)\n"
    print "| Benchmark | branches+jumps | mispredicts r2 (not-taken) | mispredicts r3 (BTB) | accuracy r2 | accuracy r3 |"
    print "|---|---|---|---|---|---|"
    for (b = 1; b <= nb; b++) { p = B[b]
        printf "| %s | %d | %d | %d | %.1f%% | %.1f%% |\n", p, ctrl[p, "r3"], mis[p, "r2"], mis[p, "r3"],
            100 * (1 - mis[p, "r2"] / ctrl[p, "r2"]), 100 * (1 - mis[p, "r3"] / ctrl[p, "r3"]) }

    print "\n## L1 caches (row 6: 1 KB I-cache + 1 KB write-back D-cache, 25-cycle memory)\n"
    print "| Benchmark | I-cache hit rate | D-cache hit rate | D-cache write-backs | load-use stall cycles | I-miss stall cycles | D-miss stall cycles |"
    print "|---|---|---|---|---|---|---|"
    for (b = 1; b <= nb; b++) { p = B[b]; k = "r6"
        printf "| %s | %.2f%% | %.2f%% | %d | %d | %d | %d |\n", p,
            100 * (1 - imiss[p, k] / iacc[p, k]), 100 * (1 - dmiss[p, k] / dacc[p, k]), dwb[p, k],
            lu[p, k], ist[p, k], dst[p, k] }

    print "\n## Main-memory latency sweep (cycles; caches 1 KB, write-back)\n"
    print "| Benchmark | no cache, lat 10 | cache, lat 10 | no cache, lat 25 | cache, lat 25 | no cache, lat 50 | cache, lat 50 |"
    print "|---|---|---|---|---|---|---|"
    for (k = 1; k <= 6; k++) lg[k] = 0
    split("r5_l10 r6_l10 r5 r6 r5_l50 r6_l50", L, " ")
    for (b = 1; b <= nb; b++) { p = B[b]; printf "| %s |", p
        for (k = 1; k <= 6; k++) { printf " %d |", cy[p, L[k]]; lg[k] += log(cy[p, L[k]] / cy[p, "r3"]) }
        print "" }
    printf "| **geo. mean vs on-chip memory (r3)** |"; for (k = 1; k <= 6; k++) printf " **%.2fx slower** |", exp(lg[k] / nb); print ""

    print "\n## D-cache write policy (cycles, 1 KB caches, latency 25)\n"
    print "| Benchmark | write-through + write buffer | write-back + write-allocate | write-back speedup |"
    print "|---|---|---|---|"
    for (b = 1; b <= nb; b++) { p = B[b]
        printf "| %s | %d | %d | %.2fx |\n", p, cy[p, "r6_wt"], cy[p, "r6"], cy[p, "r6_wt"] / cy[p, "r6"] }

    print "\n## Cache size (cycles and D-cache hit rate, latency 25, write-back)\n"
    print "| Benchmark | 256 B | 1 KB (default) | 4 KB |"
    print "|---|---|---|---|"
    split("r6_256B r6 r6_4K", S, " ")
    for (b = 1; b <= nb; b++) { p = B[b]; printf "| %s |", p
        for (k = 1; k <= 3; k++) printf " %d (%.1f%%) |", cy[p, S[k]], 100 * (1 - dmiss[p, S[k]] / dacc[p, S[k]])
        print "" }
}' "$D/base3_results.csv" "$D/sim_results.csv" "$D/timing_results.csv" "$D/sweep_results.csv" > "$OUT"
echo "wrote $OUT"
