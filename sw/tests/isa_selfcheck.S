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