# OctaRV: An 8-Stage RV32I Pipeline with BTB Branch Prediction and L1 Caches, Plus a 4×4 INT8 Systolic Matrix Accelerator

RV32I processor split from the 3-stage course design into 8 stages:

```
 IF1 ──► IF2 ──► ID ──► EX1 ──► EX2 ──► MEM1 ──► MEM2 ──► WB
 PC +    instr   decode  ALU    branch  D-mem    load     register
 BTB     arrives regfile adders resolve request  align    write
```

with a 64-entry BTB + 2-bit predictor, a 1 KB L1 I-cache and a 1 KB write-back L1 D-cache in front of a slow (25-cycle) main memory.Every configuration is checked instruction by instruction against a reference model, and the 3-stage is measured with the same programs and the same Vivado flow for comparison.
