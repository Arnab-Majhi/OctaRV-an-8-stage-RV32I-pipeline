# Byte / halfword loads, each followed by an instruction whose address low
# bits differ (the case that exposed the 3-stage line-337 bug)
    .section .text.start
    .globl _start
_start:
    lui  x1, 0x10
    lui  x2, 0x81F28
    addi x2, x2, 0x374          # x2 = 0x81F28374
    sw   x2, 0(x1)
    nop
    nop
    nop
    lb   x3, 0(x1)              # 116
    addi x10, x0, 3
    lb   x4, 1(x1)              # -125
    addi x10, x0, 0
    lbu  x5, 1(x1)              # 131
    addi x10, x0, 2
    lb   x6, 2(x1)              # -14
    addi x10, x0, 1
    lbu  x7, 3(x1)              # 129
    addi x10, x0, 0
    lh   x8, 2(x1)              # -32270
    addi x10, x0, 0
    lhu  x9, 0(x1)              # 33652
    addi x10, x0, 2
    lh   x11, 0(x1)             # -31884
    addi x10, x0, 2
    lw   x12, 0(x1)             # 0x81F28374
    addi x10, x0, 1
    j    _start                 # end
