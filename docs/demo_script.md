1. **Step mode: the pipeline fills.** The register clear after reset runs by itself. Press
   BTNC: the first instruction is fetched at once, and the instruction counter (SW3–0 = 1)
   stays 0 until press 9, one press per stage (longer when the first fetch misses the cold
   I-cache, about 30 presses per miss).
