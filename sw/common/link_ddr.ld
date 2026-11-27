/* link_ddr.ld - linker script for programs that run from DDR (soc_ddr).
 *
 * The CPU sees a 64 MiB window of the PS DDR at 0x8000_0000; the ARM loader
 * copies the program image to the start of that window and releases reset,
 * and the core starts executing at 0x8000_0000.
 *
 *   0x8000_0000  _start (crt0), .text, .rodata, .data, .bss
 *                heap   (newlib malloc via _sbrk, grows up to __heap_end)
 *   0x81FF_F000  stack top (grows down), then the boot-info block
 *   0x8200_0000  WAD image (32 MiB available), written by the loader
 */
OUTPUT_ARCH("riscv")
ENTRY(_start)

MEMORY
{
    DDR (rwx) : ORIGIN = 0x80000000, LENGTH = 0x01FFF000
}

SECTIONS
{
    .text : {
        KEEP(*(.text.start))
        *(.text .text.*)
    } > DDR

    .rodata : ALIGN(8) {
        *(.rodata .rodata.* .srodata .srodata.*)
    } > DDR

    .data : ALIGN(8) {
        *(.data .data.*)
        __global_pointer$ = . + 0x800;
        *(.sdata .sdata.*)
    } > DDR

    .bss (NOLOAD) : ALIGN(8) {
        __bss_start = .;
        *(.sbss .sbss.* .bss .bss.* COMMON)
        . = ALIGN(8);
        __bss_end = .;
    } > DDR

    __heap_start = ALIGN(16);
    __stack_top  = 0x81FFF000;
    __heap_end   = __stack_top - 0x100000;     /* leave 1 MiB of stack */
    end = __heap_start;                         /* newlib expects 'end' */
}
