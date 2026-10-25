# Every RV32I instruction, with at least 5 independent instructions (nops)
# between a result and its first use. Distance >= 6 means the value is already
# in the register file when the user reads it in ID, so this test passes even
# before any bypass, forwarding, load-use stall or branch flush exists: it is the
# first program of the bring-up (commit guide step AR9). Branch and jump targets
# are followed by nops too, so a missing flush only executes nops.
# The testbench checks every instruction against the reference model; a0 is a
# checksum of all results (ISS value: see the RESULT line).
    .section .text.start
    .globl _start

    .macro N5
    nop
    nop
    nop
    nop
    nop
    .endm

_start:
    lui   s0, 0x10              # s0 = 0x10000 = data base
    lui   t0, 0x12345           # li of a 32-bit value is lui + addi (dependent):
    N5                          # written out with the gap
    addi  t0, t0, 0x678         # t0 = 0x12345678
    li    t1, -77
    li    t2, 5
    li    a0, 0
    N5
# ---- upper immediates ----------------------------------------------------------
    lui   s1, 0xABCDE
    auipc s2, 0x1
    N5
    xor   a0, a0, s1
    N5
    xor   a0, a0, s2
    N5
# ---- register-immediate ----------------------------------------------------------
    addi  s1, t0, -1000
    slti  s2, t1, -76
    sltiu s3, t1, 3
    xori  s4, t0, 0x555
    ori   s5, t1, 0x0F0
    andi  s6, t0, 0x7FF
    slli  s7, t0, 4
    srli  s8, t1, 3
    srai  s9, t1, 3
    N5
    xor   a0, a0, s1
    xor   a1, s2, s3
    xor   a2, s4, s5
    xor   a3, s6, s7
    xor   a4, s8, s9
    N5
    xor   a0, a0, a1
    xor   a2, a2, a3
    N5
    xor   a0, a0, a2
    N5
    xor   a0, a0, a4
    N5
# ---- register-register --------------------------------------------------------------
    add   s1, t0, t1
    sub   s2, t0, t1
    sll   s3, t0, t2
    slt   s4, t1, t0
    sltu  s5, t1, t0
    xor   s6, t0, t1
    srl   s7, t1, t2
    sra   s8, t1, t2
    or    s9, t0, t1
    and   s10, t0, t1
    N5
    xor   a1, s1, s2
    xor   a2, s3, s4
    xor   a3, s5, s6
    xor   a4, s7, s8
    xor   a5, s9, s10
    N5
    xor   a0, a0, a1
    xor   a2, a2, a3
    xor   a4, a4, a5
    N5
    xor   a0, a0, a2
    N5
    xor   a0, a0, a4
    N5
# ---- stores and loads (all sizes) ---------------------------------------------------
    sw    t0, 0(s0)
    sh    t1, 4(s0)
    sb    t1, 6(s0)
    sb    t0, 7(s0)
    N5
    lw    s1, 0(s0)
    lh    s2, 4(s0)
    lhu   s3, 4(s0)
    lb    s4, 6(s0)
    lbu   s5, 7(s0)
    N5
    xor   a1, s1, s2
    xor   a2, s3, s4
    N5
    xor   a0, a0, a1
    xor   a2, a2, s5
    N5
    xor   a0, a0, a2
    N5
# ---- branches: each type taken once and not taken once ------------------------------
    li    s1, 0
    N5
    beq   t2, t2, 1f
    N5
    addi  s1, s1, 1000          # skipped
1:  nop
    N5
    bne   t2, t2, 2f            # not taken
    N5
    addi  s1, s1, 1
2:  nop
    N5
    blt   t1, t2, 3f            # -77 < 5
    N5
    addi  s1, s1, 1000
3:  nop
    N5
    bge   t2, t1, 4f
    N5
    addi  s1, s1, 1000
4:  nop
    N5
    bltu  t2, t1, 5f            # 5 < 0xFFFFFFB3 unsigned
    N5
    addi  s1, s1, 1000
5:  nop
    N5
    bgeu  t1, t2, 6f
    N5
    addi  s1, s1, 1000
6:  nop
    N5
    blt   t2, t1, 7f            # not taken
    N5
    addi  s1, s1, 2
7:  nop
    N5
    xor   a0, a0, s1
    N5
# ---- jumps -----------------------------------------------------------------------------
    jal   ra, func
    N5
    xor   a0, a0, s2            # s2 = value set by func
    N5
1:  auipc t3, %pcrel_hi(func)  # la = auipc + addi (dependent): written out with the gap
    N5
    addi  t3, t3, %pcrel_lo(1b)
    N5
    jalr  ra, 0(t3)
    N5
    xor   a0, a0, s2
    N5
    fence
    j     _start                # jump to 0 = end of test
    N5

func:
    N5
    addi  s2, ra, 3             # depends on the link register, 6 instructions later
    N5
    ret
    N5
