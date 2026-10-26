# Memory system specification

`soc8` connects `core8` to one of three memory systems, chosen by `MEM_MODE`.
The core does not know which one it talks to: all instruction ports share one
interface and all data ports share another.

| MEM_MODE | Instruction side | Data side | Rows |
|---|---|---|---|
| 0 | `iport_tcm`: 16 KB BRAM, 1 cycle | `dport_tcm`: 16 KB BRAM, 1 cycle | r2, r3 |
| 1 | `icache` + `slow_mem` (read-only) | `dcache_wb` (or `dcache` with `DC_WB = 0`) + `slow_mem` | r4, r6 |
| 2 | `iport_unc` + `slow_mem` | `dport_unc` + `slow_mem` | r5 |

## 1. Instruction-port interface (`rtl/iport.v`)

| Signal | Dir (port view) | Bits | Meaning |
|---|---|---|---|
| `pc` | in | 32 | IF1 address (`if1_pc_o`) |
| `adv` | in | 1 | IF1 → IF2 transfer at this edge (`if1_adv_o`) |
| `redirect` | in | 1 | cache ports only: do not start a refill for this (wrong-path) PC |
| `stall` | out | 1 | instruction for `pc` not ready → core `i_stall` |
| `instr` | out | 32 | instruction for IF2: valid the cycle after `adv`, held until the next `adv` |

## 2. Data-port interface (`rtl/dport.v`, `rtl/dcache_wb.v`)

| Signal | Dir (port view) | Bits | Meaning |
|---|---|---|---|
| `valid`, `load`, `store` | in | 1 each | MEM1 holds a real load / store |
| `addr` | in | 32 | byte address (from the `m1_addr` register) |
| `wdata`, `wstrb` | in | 32, 4 | store data, already replicated, and byte enables |
| `adv` | in | 1 | MEM1 → MEM2 at this edge; stores are written exactly here |
| `next_addr` | in | 32 | `dcache_wb` only: address now in EX2 (early tag lookup) |
| `stall` | out | 1 | access cannot finish → core `gstall` (every stage holds) |
| `rdata` | out | 32 | raw word for the load in MEM2, held until the next `adv` |

**Hold register (every port).** The BRAM reads its address every cycle. After a
cycle without `adv`, the port saves the RAM output and shows the saved copy until
the pipeline moves again, so IF2 / MEM2 never lose their word during a stall.

## 3. Caches

| | I-cache (`icache`) | D-cache (`dcache_wb`, default) | D-cache (`dcache`, `DC_WB = 0`) |
|---|---|---|---|
| Size / lines | 1 KB, 64 × 16 B (`IC_LINES`) | 1 KB, 64 × 16 B (`DC_LINES`) | same |
| Mapping | direct-mapped | direct-mapped | direct-mapped |
| Tags / valid | LUTRAM / flip-flops, checked in IF1 | LUTRAM / flip-flops, looked up in EX2, result registered into MEM1 | checked in MEM1 |
| Data | BRAM, read at IF1 → IF2 | BRAM | BRAM |
| Stores | – | write-back, write-allocate, dirty bit per line | write-through, no-write-allocate, 4-entry write buffer |
| Miss | refill 4 words; no refill while `redirect` | (write back dirty victim) → refill 4 words | load waits for buffer drain, then refill |

Address split for 1 KB caches and a 16 KB space: tag = bits 13–10, index = bits 9–4,
word = bits 3–2, byte = bits 1–0.

`dcache_wb` states: `S_IDLE` → (`S_EVRD` → `S_EVWR` if the victim is dirty) → `S_RF` → `S_IDLE`.


Measured miss penalties (unit tests `tb_icache` and `tb_dcache_wb` at three latencies,
`make units-sweep`):

| Miss | Latency 10 | Latency 25 (default) | Latency 50 | Formula |
|---|---|---|---|---|
| I-cache miss | 15 | 30 | 55 | LATENCY + 5 |
| D-cache miss, clean victim | 16 | 31 | 56 | LATENCY + 6 |
| D-cache miss, dirty victim | 36 | 66 | 116 | 2 × LATENCY + 16 |

A dirty miss costs two memory accesses (write the victim line back, then refill),
which is why its penalty grows twice as fast with the latency.

## 4. Main-memory model (`rtl/slow_mem.v`)

| Request (1 cycle, accepted when `!busy`) | Meaning |
|---|---|
| `line = 1, we = 0` | read the 16-byte line containing `addr`: 4 words on 4 consecutive cycles (`rvalid`) |
| `line = 1, we = 1` | write `wline` (4 words) to that line; ends with a 1-cycle `wack` |
| `line = 0` | read (`we = 0`) or write (`we = 1`, `wstrb`) one word |

The first word (or `wack` of a single write) comes exactly `LATENCY` cycles after the
request; a line write ends `LATENCY + 3` cycles after it. `WRITABLE = 0` makes the
instruction-side copy read-only. Both copies load `imem.hex` / `dmem.hex`.

## 5. Tests

`make units` runs `tb_iport`, `tb_dport`, `tb_slow_mem`, `tb_unc`, `tb_icache`,
`tb_dcache_wb`, `tb_dcache_wt` and the random stress tests `tb_dcache_wb_rand` /
`tb_dcache_wt_rand` (2,000 random loads and stores of every size to 5 regions that
share cache lines, every load checked against a reference memory; for write-through,
main memory must equal the reference at the end). `make units-sweep` repeats the
memory tests at latency 1/10/50 and with 256 B / 4 KB caches. All pass. At system level
the programs pass on r4, r5, r6, the cache sweeps (`make sweep`) and the random
programs (`make fuzz`).

