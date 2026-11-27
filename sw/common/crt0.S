/* crt0.S - C runtime start-up for every program in this project.
 *
 * What it does, in order:
 *   1. sets the stack pointer to __stack_top (defined by the linker script)
 *   2. sets gp to __global_pointer$ so the linker's gp-relative relaxation of
 *      small-data accesses is valid
 *   3. zeroes .bss (C requires uninitialised globals to start at 0)
 *   4. calls main(0, NULL)
 *   5. writes main's return value to the MMIO EXIT register (0x2000_0008),
 *      which ends a simulation; on hardware it is reported to the ARM
 *   6. spins forever
 *
 * .data needs no copy: every program image is loaded into RAM/DDR exactly as
 * linked (load address = run address).
 */
    .section .text.start, "ax"
    .globl _start
_start:
    la      sp, __stack_top

    .option push
    .option norelax                 /* must not relax the gp load itself */
    la      gp, __global_pointer$
    .option pop

    la      t0, __bss_start
    la      t1, __bss_end
1:  bgeu    t0, t1, 2f
    sw      zero, 0(t0)
    addi    t0, t0, 4
    j       1b
2:
    li      a0, 0
    li      a1, 0
    call    main

    .globl _exit_to_host
_exit_to_host:
    li      t0, 0x20000008          /* MMIO EXIT */
    sw      a0, 0(t0)
3:  j       3b
