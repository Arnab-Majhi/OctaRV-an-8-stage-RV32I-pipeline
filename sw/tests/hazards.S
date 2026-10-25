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

# ---- shifts and compares ------------------------------------------------------
    li    t0, 0x80000001
    srai  t1, t0, 4
    srli  t2, t0, 4
    slli  t3, t0, 31
    li    t4, 33
    sll   t5, t0, t4            # uses shamt = 1
    sra   t5, t0, t4
    srl   t5, t0, t4
    slt   t6, t0, x0            # negative < 0
    sltu  t6, t0, x0
    slti  t6, t0, -1
    sltiu t6, t0, -1            # compares against 0xFFFFFFFF
    sltiu t6, x0, 1             # seqz
    xori  t6, t0, -1
    ori   t6, t0, 0x7F0
    andi  t6, t0, -16
    lui   t6, 0xFFFFF
    auipc t6, 0x1

# ---- branches on forwarded / loaded operands ---------------------------------
    li    s1, 0
    li    t0, 5
    li    t1, -5
    beq   t0, t0, 1f
    addi  s1, s1, 100           # skipped
1:  bne   t0, t1, 2f
    addi  s1, s1, 100
2:  blt   t1, t0, 3f
    addi  s1, s1, 100
3:  bge   t0, t1, 4f
    addi  s1, s1, 100
4:  bltu  t0, t1, 5f            # 5 < 0xFFFFFFFB unsigned
    addi  s1, s1, 100
5:  bgeu  t1, t0, 6f
    addi  s1, s1, 100
6:  beq   t0, t1, 7f            # not taken
    addi  s1, s1, 1
7:  blt   t0, t1, 8f            # not taken
    addi  s1, s1, 1
8:  lw    t2, 0(s0)
    bne   t2, a2, 9f            # branch right after load (not taken)
    addi  s1, s1, 1
9:  addi  t3, t0, -5
    beq   t3, x0, 10f           # branch on a 1-cycle-old result
    addi  s1, s1, 100
10:

# ---- loops (predictor training) -----------------------------------------------
    li    t0, 20
    li    t1, 0
11: addi  t1, t1, 3
    addi  t0, t0, -1
    bne   t0, x0, 11b
    li    t0, 6                 # nested loop
12: li    t2, 5
13: addi  t1, t1, 1
    addi  t2, t2, -1
    bgt   t2, x0, 13b
    addi  t0, t0, -1
    bnez  t0, 12b
    li    t0, 16                # alternating taken / not-taken
14: andi  t2, t0, 1
    beqz  t2, 15f
    addi  t1, t1, 7
15: addi  t0, t0, -1
    bnez  t0, 14b

# ---- JAL / JALR -----------------------------------------------------------------
    jal   ra, func1
    addi  s1, s1, 2
    la    t0, func2
    jalr  ra, 0(t0)             # target from a just-computed register
    addi  s1, s1, 2
    la    t0, func3
    jalr  ra, 4(t0)             # target with offset
    addi  s1, s1, 2
    jal   ra, func4
    add   s1, s1, ra            # use the link register right away
    li    t0, 3                 # call the same function from 2 sites in a loop
16: jal   ra, func1
    jal   ra, func1
    addi  t0, t0, -1
    bnez  t0, 16b
    jal   x0, 17f               # plain jump
    addi  s1, s1, 100
17: mv    a0, s1
    j     _start                # jump to 0 = end of test

func1:
    addi  s1, s1, 10
    ret
func2:
    addi  s1, s1, 20
    jr    ra
func3:
    addi  s1, s1, 1000          # skipped by the +4 offset
    addi  s1, s1, 30
    ret
func4:
    mv    t5, ra
    addi  s1, s1, 40
    jalr  x0, 0(t5)
