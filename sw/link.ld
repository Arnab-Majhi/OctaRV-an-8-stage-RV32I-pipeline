/* Harvard layout: code in instruction memory at 0, data at 0x10000
   (the data memory decodes only the low address bits, so 0x10000 = word 0) */
OUTPUT_ARCH(riscv)
ENTRY(_start)
SECTIONS
{
    . = 0x00000000;
    .text : { *(.text.start) *(.text .text.*) }

    . = 0x00010000;
    .data : {
        *(.rodata .rodata.* .srodata .srodata.*)
        *(.data .data.* .sdata .sdata.*)
        *(.sbss .sbss.* .bss .bss.* COMMON)
    }

    /DISCARD/ : { *(.comment) *(.riscv.attributes) *(.note*) *(.eh_frame*) }
}
