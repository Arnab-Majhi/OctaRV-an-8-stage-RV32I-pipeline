# Startup code for the benchmarks (placed at address 0).
# Data memory is linked at 0x10000; the memories only decode the low
# address bits, so 0x10000 is data word 0 and 0x14000 is the top of 16 KB.
    .section .text.start
    .globl _start
_start:
    lui   sp, 0x14          # sp = 0x14000 (top of the 16 KB data memory)
    jal   ra, main          # a0 = checksum returned by main
    j     _start            # jump to 0 = end of program (testbench stops here)
