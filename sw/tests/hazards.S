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
