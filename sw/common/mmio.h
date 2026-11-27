/* mmio.h - addresses of the memory-mapped devices (see rtl/rv32_mmio.v).
 *
 * All registers are 32-bit and must be accessed with word loads/stores
 * (the volatile pointers below guarantee that).
 */
#ifndef MMIO_H
#define MMIO_H

#include <stdint.h>

#define MMIO_BASE     0x20000000u
#define REG(off)      (*(volatile uint32_t *)(MMIO_BASE + (off)))

#define IO_LED        REG(0x00)   /* RW  bits [3:0] = LEDs                    */
#define IO_CONSOLE    REG(0x04)   /* W   character out                        */
#define IO_EXIT       REG(0x08)   /* W   end program, value = exit code       */
#define IO_KEY        REG(0x0C)   /* R   bit31 valid, bit8 down, [7:0] key; pops */
#define IO_TIME_MS    REG(0x10)   /* R   ms since reset                       */
#define IO_TIME_US    REG(0x14)   /* R   us since reset                       */
#define IO_CYCLE_LO   REG(0x18)   /* R   clock cycles, low word               */
#define IO_CYCLE_HI   REG(0x1C)   /* R   clock cycles, high word              */
#define IO_BUTTONS    REG(0x20)   /* R   {sw[1:0], btn[3:0]}                  */
#define IO_PRESENT    REG(0x24)   /* W   frame complete                       */
#define IO_VSYNC      REG(0x28)   /* R   display vsync count                  */

/* Framebuffer and palette (soc_ddr only). */
#define FB_BASE       ((volatile uint8_t  *)0x10000000u)   /* 320x200 bytes   */
#define FB_WORDS      ((volatile uint32_t *)0x10000000u)
#define PAL_BASE      ((volatile uint32_t *)0x10010000u)   /* 256 x 0x00RRGGBB */
#define FB_WIDTH      320
#define FB_HEIGHT     200

#endif
