/* blink.S - LED blink test (milestone 2), pure assembly.
 *
 * Counts 0,1,2,...,15,0,... in binary on the four green LEDs (LD0-LD3) of the
 * PYNQ-Z2, changing every DELAY loop iterations.
 *
 * Timing on the board: the delay loop is two instructions (addi + bnez).
 * With DELAY = 12,500,000 at a 50 MHz CPU clock that is about 0.5 s per step
 * on the single-cycle core (one instruction per cycle) and about 0.75 s on
 * the pipeline (a taken branch costs one extra cycle).
 *
 * Build variants (sw/build.sh):
 *   blink      -DDELAY=12500000   for the board, loops forever
 *   blink_sim  -DDELAY=20 -DSIM   for simulation: exits after 8 LED steps,
 *                                 writing 0 to EXIT, so the testbench ends
 */
#ifndef DELAY
#define DELAY 12500000
#endif
#if DELAY < 1000
#define SIM 1
#endif

#define LED_ADDR  0x20000000
#define EXIT_ADDR 0x20000008

    .section .text.start, "ax"
    .globl _start
_start:
    li      s0, LED_ADDR        /* s0 = LED register address               */
    li      s1, 0               /* s1 = counter shown on the LEDs           */
loop:
    sw      s1, 0(s0)           /* LEDs <= low 4 bits of counter            */
    li      t0, DELAY           /* busy-wait DELAY iterations               */
wait:
    addi    t0, t0, -1
    bnez    t0, wait
    addi    s1, s1, 1           /* next pattern                             */
#ifdef SIM
    li      t1, 8               /* simulation: stop after 8 steps           */
    bne     s1, t1, loop
    li      t0, EXIT_ADDR
    sw      zero, 0(t0)
1:  j       1b
#else
    j       loop
#endif
