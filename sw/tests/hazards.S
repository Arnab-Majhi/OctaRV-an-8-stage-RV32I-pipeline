# Directed pipeline test: forwarding distances, load-use distances, branches
# on forwarded operands, JAL/JALR return addresses, store->load, byte/half
# accesses, x0 handling, shifts and compares. The testbench checks every
# instruction against the reference model, so no self-checking is needed.
    .section .text.start
    .globl _start
_start:
    lui   s0, 0x10              # s0 = 0x10000 = data base

# ---- ALU forwarding at distance 1..5 --------------------------------------
    addi  t0, x0, 7
    addi  t1, t0, 1             # dist 1 (EX2 -> EX1)
    add   t2, t1, t0            # dist 1 and 2
    nop
    sub   t3, t2, t1            # dist 2 (MEM1)
    nop
    nop
    xor   t4, t3, t2            # dist 3/4 (MEM2/WB)
    nop
    nop
    nop
    or    t5, t4, t0            # dist 4/5 (WB / regfile)
    add   t6, t5, t5            # same source twice
    add   t6, t6, t6            # rd == rs, back to back
    add   t6, t6, t6

# ---- writes to x0 must be ignored -------------------------------------------
    addi  x0, x0, 55
    add   a0, x0, x0
    addi  a0, a0, 1
    lui   x0, 0x12345
    add   a1, x0, a0

# ---- load-use at distance 1..4 --------------------------------------------
    li    a2, 0x1234ABCD
    sw    a2, 0(s0)
    li    a3, -77
    sw    a3, 4(s0)
    lw    a4, 0(s0)
    addi  a5, a4, 1             # dist 1: 3 bubbles
    lw    a4, 4(s0)
    nop
    add   a5, a5, a4            # dist 2
    lw    a6, 0(s0)
    nop
    nop
    sub   a7, a6, a5            # dist 3
    lw    a6, 4(s0)
    nop
    nop
    nop
    and   a7, a7, a6            # dist 4 (no stall)
    lw    t0, 0(s0)
    lw    t1, 4(s0)
    add   t2, t0, t1            # both sources from loads
    lw    t3, 0(s0)
    sw    t3, 8(s0)             # store data from a load
    lw    t4, 8(s0)             # load right after store, same address
    addi  t5, s0, 12
    lw    t6, -12(t5)           # address from a just-computed register
    sw    t6, 0(t5)
    lw    t6, 0(t5)

# ---- byte / halfword stores and loads ---------------------------------------
    li    t0, 0x81F28374
    sw    t0, 16(s0)
    lb    t1, 16(s0)
    addi  t2, x0, 3             # next instruction has a different offset
    lb    t1, 17(s0)
    lbu   t1, 17(s0)
    lb    t1, 18(s0)
    lbu   t1, 19(s0)
    lh    t1, 18(s0)
    lhu   t1, 16(s0)
    lh    t1, 16(s0)
    sb    t2, 17(s0)            # overwrite one byte
    lw    t3, 16(s0)
    li    t4, 0xBEEF
    sh    t4, 18(s0)
    lw    t3, 16(s0)
    lhu   t5, 18(s0)
    sb    t4, 21(s0)
    sh    t4, 22(s0)
    lw    t3, 20(s0)
