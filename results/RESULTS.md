## Timing and area (Vivado, xc7a100tcsg324-1, routed, same constraint)

| Row | Configuration | WNS (ns) | Fmax (MHz) | LUTs | LUTRAM | FFs | BRAM36 |
|---|---|---|---|---|---|---|---|
| r1 | 3-stage (fixed baseline) | -4.985 | **100.2** | 2783 | 1024 | 1375 | 1 |
| r2 | 8-stage, predict not-taken | -0.790 | **172.7** | 1215 | 45 | 1012 | 7.5 |
| r3 | 8-stage + branch prediction | -0.781 | **173.0** | 1426 | 103 | 1245 | 7.5 |
| r4 | 8-stage + BP + L1 caches, fast memory (1 cycle) | -1.138 | **162.9** | 2174 | 121 | 2066 | 8.5 |
| r5 | 8-stage + BP, no cache, slow memory (25 cycles) | -0.729 | **174.6** | 1518 | 103 | 1500 | 7.5 |
| r6 | 8-stage + BP + L1 caches, slow memory (25 cycles) | -0.933 | **168.5** | 2155 | 121 | 2071 | 8.5 |

## Cycles per benchmark (all runs checked instruction-by-instruction against the reference model)

| Benchmark | Instructions | r1 | r2 | r3 | r4 | r5 | r6 |
|---|---|---|---|---|---|---|---|
| bsort | 133372 | 192795 | 311281 | 217885 | 218294 | 4285523 | 219710 |
| crc32 | 266271 | 282662 | 315430 | 282686 | 292257 | 7771158 | 321561 |
| sieve | 135284 | 187929 | 265137 | 165949 | 356009 | 4070911 | 865913 |
| transpose | 38919 | 51212 | 69642 | 45902 | 139291 | 1175414 | 399787 |
| listchase | 41417 | 54920 | 73537 | 47965 | 86115 | 1261556 | 206787 |
| fibrec | 84019 | 94142 | 104588 | 92584 | 101195 | 2615542 | 131670 |
| bsearch | 208784 | 271175 | 393424 | 316400 | 413746 | 6472839 | 743986 |

## CPI (cycles / instruction)

| Benchmark | r1 | r2 | r3 | r4 | r5 | r6 |
|---|---|---|---|---|---|---|
| bsort | 1.45 | 2.33 | 1.63 | 1.64 | 32.13 | 1.65 |
| crc32 | 1.06 | 1.18 | 1.06 | 1.10 | 29.19 | 1.21 |
| sieve | 1.39 | 1.96 | 1.23 | 2.63 | 30.09 | 6.40 |
| transpose | 1.32 | 1.79 | 1.18 | 3.58 | 30.20 | 10.27 |
| listchase | 1.33 | 1.78 | 1.16 | 2.08 | 30.46 | 4.99 |
| fibrec | 1.12 | 1.24 | 1.10 | 1.20 | 31.13 | 1.57 |
| bsearch | 1.30 | 1.88 | 1.52 | 1.98 | 31.00 | 3.56 |
| **geo. mean** | **1.27** | **1.70** | **1.25** | **1.88** | **30.59** | **3.23** |

## Run time (us) = cycles / Fmax, and speedup over the 3-stage

| Benchmark | r1 | r2 | r3 | r4 | r5 | r6 |
|---|---|---|---|---|---|---|
| bsort | 1924 (1.00x) | 1802 (1.07x) | 1259 (1.53x) | 1340 (1.44x) | 24545 (0.08x) | 1304 (1.48x) |
| crc32 | 2821 (1.00x) | 1826 (1.54x) | 1634 (1.73x) | 1794 (1.57x) | 44508 (0.06x) | 1908 (1.48x) |
| sieve | 1876 (1.00x) | 1535 (1.22x) | 959 (1.96x) | 2185 (0.86x) | 23316 (0.08x) | 5139 (0.36x) |
| transpose | 511 (1.00x) | 403 (1.27x) | 265 (1.93x) | 855 (0.60x) | 6732 (0.08x) | 2373 (0.22x) |
| listchase | 548 (1.00x) | 426 (1.29x) | 277 (1.98x) | 529 (1.04x) | 7225 (0.08x) | 1227 (0.45x) |
| fibrec | 940 (1.00x) | 606 (1.55x) | 535 (1.76x) | 621 (1.51x) | 14980 (0.06x) | 781 (1.20x) |
| bsearch | 2706 (1.00x) | 2278 (1.19x) | 1829 (1.48x) | 2540 (1.07x) | 37072 (0.07x) | 4415 (0.61x) |
| **geo. mean speedup** | **1.00x** | **1.29x** | **1.75x** | **1.10x** | **0.07x** | **0.66x** |

## Branch prediction (EX2-resolved branches and jumps)

| Benchmark | branches+jumps | mispredicts r2 (not-taken) | mispredicts r3 (BTB) | accuracy r2 | accuracy r3 |
|---|---|---|---|---|---|
| bsort | 40140 | 29709 | 6360 | 26.0% | 84.2% |
| crc32 | 8195 | 8193 | 7 | 0.0% | 99.9% |
| sieve | 36101 | 26320 | 1523 | 27.1% | 95.8% |
| transpose | 6343 | 6144 | 209 | 3.1% | 96.7% |
| listchase | 7265 | 6749 | 356 | 7.1% | 95.1% |
| fibrec | 9318 | 5059 | 2040 | 45.7% | 78.1% |
| bsearch | 62418 | 31193 | 11937 | 50.0% | 80.9% |

## L1 caches (row 6: 1 KB I-cache + 1 KB write-back D-cache, 25-cycle memory)

| Benchmark | I-cache hit rate | D-cache hit rate | D-cache write-backs | load-use stall cycles | I-miss stall cycles | D-miss stall cycles |
|---|---|---|---|---|---|---|
| bsort | 99.99% | 99.91% | 0 | 59067 | 251 | 1581 |
| crc32 | 99.99% | 92.31% | 256 | 16380 | 627 | 38255 |
| sieve | 99.99% | 59.43% | 10335 | 24570 | 189 | 699780 |
| transpose | 99.96% | 36.56% | 4352 | 6141 | 205 | 353696 |
| listchase | 99.96% | 66.60% | 740 | 5118 | 435 | 158394 |
| fibrec | 98.59% | 99.95% | 0 | 344 | 38798 | 465 |
| bsearch | 100.00% | 35.66% | 256 | 59865 | 228 | 427367 |

## Main-memory latency sweep (cycles; caches 1 KB, write-back)

| Benchmark | no cache, lat 10 | cache, lat 10 | no cache, lat 25 | cache, lat 25 | no cache, lat 50 | cache, lat 50 |
|---|---|---|---|---|---|---|
| bsort | 2189573 | 218825 | 4285523 | 219710 | 7778794 | 221209 |
| crc32 | 3777018 | 303246 | 7771158 | 321561 | 14428079 | 352110 |
| sieve | 2020141 | 547223 | 4070911 | 865913 | 7488882 | 1397087 |
| transpose | 588524 | 236977 | 1175414 | 399787 | 2153585 | 671161 |
| listchase | 635336 | 131367 | 1261556 | 206787 | 2305277 | 332511 |
| fibrec | 1324687 | 112614 | 2615542 | 131670 | 4766988 | 163475 |
| bsearch | 3162054 | 537586 | 6472839 | 743986 | 11990835 | 1088010 |
| **geo. mean vs on-chip memory (r3)** | **12.18x slower** | **1.94x slower** | **24.41x slower** | **2.58x slower** | **44.79x slower** | **3.51x slower** |

## D-cache write policy (cycles, 1 KB caches, latency 25)

| Benchmark | write-through + write buffer | write-back + write-allocate | write-back speedup |
|---|---|---|---|
| bsort | 580947 | 219710 | 2.64x |
| crc32 | 382383 | 321561 | 1.19x |
| sieve | 607535 | 865913 | 0.70x |
| transpose | 221588 | 399787 | 0.55x |
| listchase | 212576 | 206787 | 1.03x |
| fibrec | 434642 | 131670 | 3.30x |
| bsearch | 748713 | 743986 | 1.01x |

## Cache size (cycles and D-cache hit rate, latency 25, write-back)

| Benchmark | 256 B | 1 KB (default) | 4 KB |
|---|---|---|---|
| bsort | 480338 (92.9%) | 219710 (99.9%) | 219710 (99.9%) |
| crc32 | 414158 (68.0%) | 321561 (92.3%) | 300671 (96.0%) |
| sieve | 885304 (58.2%) | 865913 (59.4%) | 691945 (69.4%) |
| transpose | 402763 (35.6%) | 399787 (36.6%) | 167979 (75.5%) |
| listchase | 249421 (59.0%) | 206787 (66.6%) | 73022 (95.7%) |
| fibrec | 670391 (99.9%) | 131670 (100.0%) | 94886 (100.0%) |
| bsearch | 824710 (23.3%) | 743986 (35.7%) | 324582 (98.8%) |
