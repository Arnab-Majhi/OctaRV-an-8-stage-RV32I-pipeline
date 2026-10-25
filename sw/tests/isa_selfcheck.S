# Self-checking ISA test with hand-computed expected values (independent of
# the reference model). a0 counts failures: a0 == 0 means every check passed.
    .section .text.start
    .globl _start

    .macro CHECK reg, val
    li    t6, \val
    beq   \reg, t6, 1f
    addi  a0, a0, 1
1:
    .endm

_start:
    li    a0, 0
    li    s0, 0x10000
    li    t0, 0x80000001
    li    t1, 33

    srai  t2, t0, 1
    CHECK t2, 0xC0000000
    srli  t2, t0, 1
    CHECK t2, 0x40000000
    sra   t2, t0, t1            # shift amount = 33 & 31 = 1
    CHECK t2, 0xC0000000
    srl   t2, t0, t1
    CHECK t2, 0x40000000
    sll   t2, t0, t1
    CHECK t2, 0x00000002
    srai  t2, t0, 31
    CHECK t2, 0xFFFFFFFF
    slli  t2, t0, 4
    CHECK t2, 0x00000010

    li    t3, -5
    li    t4, 3
    add   t2, t3, t4
    CHECK t2, -2
    sub   t2, t4, t3
    CHECK t2, 8
    slt   t2, t3, t4
    CHECK t2, 1
    sltu  t2, t3, t4            # 0xFFFFFFFB < 3 unsigned? no
    CHECK t2, 0
    slti  t2, t3, -4
    CHECK t2, 1
    sltiu t2, t4, -1            # 3 < 0xFFFFFFFF
    CHECK t2, 1
    xor   t2, t3, t4            # 0xFFFFFFFB ^ 3
    CHECK t2, 0xFFFFFFF8
    or    t2, t3, t4
    CHECK t2, 0xFFFFFFFB
    and   t2, t3, t4
    CHECK t2, 3
    xori  t2, t4, -1
    CHECK t2, -4
    andi  t2, t3, 0x0F0
    CHECK t2, 0x0F0
    ori   t2, x0, -2048
    CHECK t2, 0xFFFFF800
    lui   t2, 0xABCDE
    CHECK t2, 0xABCDE000

    li    t2, 0x81F28374
    sw    t2, 0(s0)
    lb    t2, 1(s0)
    CHECK t2, -125
    lbu   t2, 1(s0)
    CHECK t2, 131
    lh    t2, 2(s0)
    CHECK t2, -32270
    lhu   t2, 0(s0)
    CHECK t2, 33652
    li    t3, 0x5A
    sb    t3, 3(s0)
    lw    t2, 0(s0)
    CHECK t2, 0x5AF28374
    li    t3, 0x1234
    sh    t3, 0(s0)
    lw    t2, 0(s0)
    CHECK t2, 0x5AF21234

    jal   t5, 2f                # link value = address of the next instruction
3:  j     4f
2:  la    t2, 3b
    beq   t5, t2, 5f
    addi  a0, a0, 1
5:  jr    t5
4:  j     _start
