/* doomgeneric_rv32.c - doomgeneric platform layer for the RV32IM FPGA system.
 *
 * doomgeneric (third_party/doomgeneric) is Doom with every OS dependency
 * reduced to six functions. This file implements them for soc_ddr:
 *
 *   DG_Init        point doomgeneric's 8-bit screen buffer straight at the
 *                  hardware framebuffer (0x1000_0000)
 *   DG_DrawFrame   upload the palette when Doom changed it, signal PRESENT,
 *                  print a frames-per-second figure every few seconds
 *   DG_GetTicksMs  hardware millisecond counter (MMIO TIME_MS)
 *   DG_SleepMs     busy-wait on that counter
 *   DG_GetKey      keyboard events forwarded by the ARM (MMIO KEY FIFO), plus
 *                  the board's buttons/switches as a fallback controller
 *   DG_SetWindowTitle  nothing to do
 *
 * Build: doomgeneric is compiled with -DCMAP256 -DDOOMGENERIC_RESX=320
 * -DDOOMGENERIC_RESY=200, so its I_FinishUpdate() memcpy()s Doom's 320x200
 * 8-bit picture directly into DG_ScreenBuffer = the framebuffer, and keeps
 * the gamma-corrected palette in the global 'colors' array.
 *
 * main() reads the boot-info block the loader placed at 0x81FF_F000 (where
 * the WAD is and the extra command line), builds argv and runs the game.
 */
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "doomgeneric.h"
#include "doomkeys.h"
#include "i_video.h"        /* colors[] and palette_changed (CMAP256 build) */
#include "mmio.h"
#include "platform.h"

const uint8_t *platform_wad;
uint32_t       platform_wad_size;
char           platform_iwad_name[64];

/* ----------------------------------------------------------------- video */

void DG_Init(void)
{
    free(DG_ScreenBuffer);                     /* allocated by doomgeneric */
    DG_ScreenBuffer = (pixel_t *)FB_BASE;      /* draw into the hardware   */
    memset((void *)FB_BASE, 0, FB_WIDTH * FB_HEIGHT);
    printf("DG_Init: framebuffer at %p, 320x200x8\n", (void *)FB_BASE);
}

static uint32_t frames, fps_t0, fps_f0;

void DG_DrawFrame(void)
{
    if (palette_changed) {
        for (int i = 0; i < 256; i++)
            PAL_BASE[i] = (uint32_t)colors[i].r << 16 | (uint32_t)colors[i].g << 8 | colors[i].b;
        palette_changed = 0;
    }
    IO_PRESENT = 1;
    frames++;

    uint32_t now = IO_TIME_MS;
    if (now - fps_t0 >= 5000) {
        uint32_t f10 = (frames - fps_f0) * 10000 / (now - fps_t0);   /* fps x10 */
        printf("fps: %u.%u (frame %u)\n", (unsigned)(f10 / 10), (unsigned)(f10 % 10), (unsigned)frames);
        fps_t0 = now;
        fps_f0 = frames;
    }
}

void DG_SetWindowTitle(const char *title) { (void)title; }

/* ------------------------------------------------------------------ time */

uint32_t DG_GetTicksMs(void) { return IO_TIME_MS; }

void DG_SleepMs(uint32_t ms)
{
    uint32_t t0 = IO_TIME_MS;
    while (IO_TIME_MS - t0 < ms) ;
}

/* ----------------------------------------------------------------- input */

/* Board fallback controls (PYNQ-Z2), useful without a keyboard:
 *   BTN0 turn left   BTN1 turn right   BTN2 forward   BTN3 fire
 *   SW0  use (open doors) while on     SW1 any change = Enter (menus) */
static const unsigned char btn_key[6] = {
    KEY_LEFTARROW, KEY_RIGHTARROW, KEY_UPARROW, KEY_FIRE, KEY_USE, KEY_ENTER
};
static uint32_t btn_state;          /* last reported state, bit per input */
static int      enter_release;      /* pending Enter key-up after SW1 */

int DG_GetKey(int *pressed, unsigned char *key)
{
    /* 1. keyboard events from the ARM */
    uint32_t k = IO_KEY;
    if (k & 0x80000000u) {
        *pressed = (k >> 8) & 1;
        *key = (unsigned char)k;
        return 1;
    }

    /* 2. buttons and switches */
    if (enter_release) {
        enter_release = 0;
        *pressed = 0; *key = KEY_ENTER;
        return 1;
    }
    uint32_t b = IO_BUTTONS & 0x3F;
    uint32_t diff = b ^ btn_state;
    for (int i = 0; i < 6; i++) {
        if (!(diff & (1u << i))) continue;
        btn_state ^= 1u << i;
        if (i == 5) {                        /* SW1: a press+release of Enter */
            *pressed = 1; *key = KEY_ENTER;
            enter_release = 1;
            return 1;
        }
        *pressed = (b >> i) & 1;
        *key = btn_key[i];
        return 1;
    }
    return 0;
}

/* ------------------------------------------------------------------ main */

int main(void)
{
    const bootinfo_t *bi = (const bootinfo_t *)BOOTINFO_ADDR;
    static char  args[sizeof bi->args];
    static char *argv[32];
    int argc = 0;

    platform_libc_init();
    printf("\nRV32IM Doom (doomgeneric) on a home-made RISC-V core\n");
    if (bi->magic != BOOTINFO_MAGIC) {
        printf("No boot-info block at 0x%08x: the loader did not provide a WAD.\n",
               (unsigned)BOOTINFO_ADDR);
        return 2;
    }
    platform_wad = (const uint8_t *)bi->wad_addr;
    platform_wad_size = bi->wad_size;
    printf("WAD: %u bytes at 0x%08x, header '%.4s'\n", (unsigned)platform_wad_size,
           (unsigned)bi->wad_addr, (const char *)platform_wad);

    /* argv = "doom" + words of the boot command line. */
    memcpy(args, bi->args, sizeof args);
    args[sizeof args - 1] = 0;
    argv[argc++] = "doom";
    for (char *p = strtok(args, " "); p && argc < 30; p = strtok(NULL, " ")) argv[argc++] = p;

    /* The IWAD name decides which game Doom thinks it is (Freedoom Phase 1
     * is the "Ultimate Doom"-style four-episode game). Make sure there is
     * an -iwad argument and remember its file name for syscalls.c. */
    int have_iwad = 0;
    for (int i = 1; i < argc - 1; i++)
        if (!strcmp(argv[i], "-iwad")) {
            have_iwad = 1;
            strncpy(platform_iwad_name, argv[i + 1], sizeof platform_iwad_name - 1);
        }
    if (!have_iwad) {
        argv[argc++] = "-iwad";
        argv[argc++] = "freedoom1.wad";
        strcpy(platform_iwad_name, "freedoom1.wad");
    }
    argv[argc] = NULL;

    printf("command line:");
    for (int i = 0; i < argc; i++) printf(" %s", argv[i]);
    printf("\n");

    doomgeneric_Create(argc, argv);
    for (;;) doomgeneric_Tick();
}
