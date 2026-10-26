# Cache study

1 KB direct-mapped I-cache and D-cache, 16-byte lines, in front of `slow_mem`
(main-memory model with configurable latency). Default D-cache: write-back,
write-allocate. All runs pass the instruction-by-instruction check.
Reproduce: `make sweep`, `make bsort CFG=r6`.

## 1. Hit rates and stall cycles (r6: 1 KB caches, latency 25)

| Benchmark | I-cache hit | D-cache hit | D misses | dirty write-backs | load-use stall | I-miss stall | D-miss stall |
|---|---|---|---|---|---|---|---|
| bsort | 99.99 % | 99.91 % | 51 | 0 | 59,067 | 251 | 1,581 |
| crc32 | 99.99 % | 92.31 % | 945 | 256 | 16,380 | 627 | 38,255 |
| sieve | 99.99 % | 59.43 % | 10,905 | 10,335 | 24,570 | 189 | 699,780 |
| transpose | 99.96 % | 36.56 % | 6,496 | 4,352 | 6,141 | 205 | 353,696 |
| listchase | 99.96 % | 66.60 % | 4,274 | 740 | 5,118 | 435 | 158,394 |
| fibrec | 98.59 % | 99.95 % | 15 | 0 | 344 | 38,798 | 465 |
| bsearch | 100.00 % | 35.66 % | 13,497 | 256 | 59,865 | 228 | 427,367 |

- The I-cache almost never misses (hot loops are a few hundred bytes).
- Small data (bsort 800 B array, fibrec stack) fits in 1 KB: 99.9 % hits.
- crc32 streams 4 KB byte by byte: after a miss the next 15 bytes hit (92 %).
- sieve (8 KB), listchase and bsearch (4 KB) do not fit: 36–67 % hits.
- transpose: A[i][j] and B[j][i] share index bits and evict each other (conflict misses).

## 2. Main-memory latency (cycles)

| Benchmark | no cache, lat 10 | cache, lat 10 | no cache, lat 25 | cache, lat 25 | no cache, lat 50 | cache, lat 50 |
|---|---|---|---|---|---|---|
| bsort | 2,189,573 | 218,825 | 4,285,523 | 219,710 | 7,778,794 | 221,209 |
| crc32 | 3,777,018 | 303,246 | 7,771,158 | 321,561 | 14,428,079 | 352,110 |
| sieve | 2,020,141 | 547,223 | 4,070,911 | 865,913 | 7,488,882 | 1,397,087 |
| transpose | 588,524 | 236,977 | 1,175,414 | 399,787 | 2,153,585 | 671,161 |
| listchase | 635,336 | 131,367 | 1,261,556 | 206,787 | 2,305,277 | 332,511 |
| fibrec | 1,324,687 | 112,614 | 2,615,542 | 131,670 | 4,766,988 | 163,475 |
| bsearch | 3,162,054 | 537,586 | 6,472,839 | 743,986 | 11,990,835 | 1,088,010 |
| **vs on-chip (r3), geo. mean** | **12.18× slower** | **1.94× slower** | **24.41× slower** | **2.58× slower** | **44.79× slower** | **3.51× slower** |

**Caches give 6.3× / 9.5× / 12.8× fewer cycles than no cache at latency 10 / 25 / 50.**
With 1-cycle memory (r4) caches only cost: 1.10× speedup over the 3-stage instead of 1.75×,
and Fmax drops from 173.0 to 162.9 MHz. Caches are for the slow-memory case.

## 3. Write policy (latency 25)

| Benchmark | write-through + 4-entry buffer | write-back + write-allocate | write-back speedup |
|---|---|---|---|
| bsort | 580,947 | 219,710 | **2.64×** |
| crc32 | 382,383 | 321,561 | 1.19× |
| sieve | 607,535 | 865,913 | 0.70× |
| transpose | 221,588 | 399,787 | 0.55× |
| listchase | 212,576 | 206,787 | 1.03× |
| fibrec | 434,642 | 131,670 | **3.30×** |
| bsearch | 748,713 | 743,986 | 1.01× |

Write-back wins when stores hit the same lines again (bsort swaps, fibrec stack);
write-through wins when stores are scattered over a big array (sieve, transpose:
write-allocate refills a whole line to change one byte). Write-back is the default
because it wins by more, on more benchmarks.

## 4. Cache size (latency 25, write-back): cycles (D-cache hit rate)

| Benchmark | 256 B | 1 KB (default) | 4 KB |
|---|---|---|---|
| bsort | 480,338 (92.9 %) | 219,710 (99.9 %) | 219,710 (99.9 %) |
| crc32 | 414,158 (68.0 %) | 321,561 (92.3 %) | 300,671 (96.0 %) |
| sieve | 885,304 (58.2 %) | 865,913 (59.4 %) | 691,945 (69.4 %) |
| transpose | 402,763 (35.6 %) | 399,787 (36.6 %) | 167,979 (75.5 %) |
| listchase | 249,421 (59.0 %) | 206,787 (66.6 %) | 73,022 (95.7 %) |
| fibrec | 670,391 (99.9 %) | 131,670 (100.0 %) | 94,886 (100.0 %) |
| bsearch | 824,710 (23.3 %) | 743,986 (35.7 %) | 324,582 (98.8 %) |

A bigger cache helps exactly the programs whose data did not fit (bsearch 2.3× faster
with 4 KB). The board demo uses 256 B caches on purpose, so misses are visible on the LEDs.

## 5. Miss penalties (unit tests, latency 25)

I-cache miss 30 cycles · D-cache clean miss 31 cycles · D-cache dirty miss 66 cycles.
