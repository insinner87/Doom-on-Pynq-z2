/* link_ram.ld - linker script for programs that run from on-chip RAM.
 *
 * Target: soc_single / soc_bram (milestones 1-4). One 64 KiB RAM at address 0
 * holds code, read-only data, data, bss and the stack (the SoCs present it to
 * the core through an instruction port and a data port, see soc_bram.v).
 *
 * Layout:  0x0000  _start (crt0)          <- reset vector
 *                  .text .rodata .data .bss
 *          0x10000 __stack_top (stack grows down)
 */
OUTPUT_ARCH("riscv")
ENTRY(_start)

MEMORY
{
    RAM (rwx) : ORIGIN = 0x00000000, LENGTH = 64K
}

SECTIONS
{
    .text : {
        KEEP(*(.text.start))        /* crt0 must be at the reset address */
        *(.text .text.*)
    } > RAM

    .rodata : ALIGN(4) {
        *(.rodata .rodata.* .srodata .srodata.*)
    } > RAM

    .data : ALIGN(4) {
        *(.data .data.*)
        __global_pointer$ = . + 0x800;
        *(.sdata .sdata.*)
    } > RAM

    .bss (NOLOAD) : ALIGN(4) {
        __bss_start = .;
        *(.sbss .sbss.* .bss .bss.* COMMON)
        . = ALIGN(4);
        __bss_end = .;
    } > RAM

    __heap_start = ALIGN(16);
    __stack_top  = ORIGIN(RAM) + LENGTH(RAM);
    __heap_end   = __stack_top - 4K;
}
