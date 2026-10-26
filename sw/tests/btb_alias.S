# Branch target buffer corner cases. Only performance may change, never results:
# the testbench checks every instruction against the reference model.
#  1. Index aliasing: two branches 256 bytes apart use the same BTB entry
#     (index = PC[7:2]) with different tags (PC[17:8]). Branch A is taken,
#     branch B is not, and they run alternately, so each one keeps evicting the
#     other's entry.
#  2. Changing targets: one jalr jumps to three different places in turn (the
#     BTB only remembers the last target).
#  3. Counter patterns: a branch taken 3 times, then not, repeated (T T T N),
#     and a branch that alternates (T N T N), which a 2-bit counter mispredicts often.
# (A non-branch hitting a stale BTB entry cannot happen in a 16 KB program: the
#  10-bit tag covers every address bit above the index. The invalidate path is
#  tested in sim/unit/tb_bpu.v.)
    .section .text.start
    .globl _start
_start:
    li    s1, 0                 # checksum
    li    s2, 20                # outer loop count

# ---- 1. two branches on one BTB index -----------------------------------------
loop1:
    jal   x0, branch_a
back_a:
    jal   x0, branch_b
back_b:
    addi  s2, s2, -1
    bnez  s2, loop1

# ---- 2. one jalr, three targets ---------------------------------------------------
    li    s3, 9
    la    s4, targets
loop2:
    andi  t0, s3, 3             # 0, 1, 2 -> target index
    li    t1, 3
    bltu  t0, t1, 1f
    li    t0, 0
1:  slli  t0, t0, 2
    add   t0, t0, s4
    lw    t2, 0(t0)             # address from the table in data memory
    jalr  ra, 0(t2)
    addi  s3, s3, -1
    bnez  s3, loop2

# ---- 3. counter patterns ------------------------------------------------------------
    li    s5, 24
    li    s6, 0
loop3:
    addi  s6, s6, 1
    andi  t0, s6, 3
    beqz  t0, 2f                # taken every 4th time  (N N N T from the branch's view)
    addi  s1, s1, 1
2:  andi  t1, s6, 1
    bnez  t1, 3f                # alternates T N T N
    addi  s1, s1, 2
3:  addi  s5, s5, -1
    bnez  s5, loop3

    mv    a0, s1
    j     _start                # jump to 0 = end of test

tgt0: addi s1, s1, 10
      ret
tgt1: addi s1, s1, 20
      ret
tgt2: addi s1, s1, 30
      ret

# branch_a and branch_b are exactly 256 bytes apart: same index, different tag
    .balign 256
branch_a:
    beq   x0, x0, 1f            # always taken
    addi  s1, s1, 1000          # never executed
1:  addi  s1, s1, 1
    jal   x0, back_a
    .balign 256
branch_b:
    bne   x0, x0, 1f            # never taken
    addi  s1, s1, 3
1:  jal   x0, back_b

    .section .data
targets:
    .word tgt0, tgt1, tgt2
