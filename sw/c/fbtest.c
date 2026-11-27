/* fbtest.c - milestone 6 test: framebuffer, palette, display, keyboard.
 *
 * 1. Loads a 256-colour palette and draws a test picture into the 320x200
 *    framebuffer: colour bars, a gradient, a white border and a diagonal, using
 *    byte, half-word and word stores.
 * 2. Writes PRESENT (frame 1) so testbenches/ISS capture the picture.
 * 3. For a few display frames (VSYNC register), echoes every keyboard event
 *    it receives (IO_KEY) on the console, e.g. "key 13 down".
 * 4. Exits with 0. On the board the picture stays on screen after exit.
 *
 * The simulation (sim/run_m6.sh) checks the HDMI output pixel-by-pixel
 * against this picture, and pushes key events through the AXI-Lite path.
 */
#include <stdint.h>
#include "bare.h"
#include "mmio.h"

#define W FB_WIDTH
#define H FB_HEIGHT

int main(int argc, char **argv)
{
    (void)argc; (void)argv;
    puts_("fbtest.c: framebuffer + keyboard test\n");

    /* Palette: 0 black, 255 white, 1..254 a hue ramp. */
    for (int i = 0; i < 256; i++) {
        uint32_t r = (i * 5) & 255, g = (i * 3 + 85) & 255, b = (255 - i) & 255;
        PAL_BASE[i] = r << 16 | g << 8 | b;
    }
    PAL_BASE[0] = 0x000000;
    PAL_BASE[255] = 0xFFFFFF;

    /* Top half: 8 vertical colour bars, written a word (4 pixels) at a time. */
    for (int y = 0; y < H / 2; y++)
        for (int x = 0; x < W; x += 4) {
            uint32_t c = 1 + (x / 40) * 32;            /* 8 bars */
            FB_WORDS[(y * W + x) / 4] = c | c << 8 | c << 16 | c << 24;
        }
    /* Bottom half: horizontal gradient, byte stores. */
    for (int y = H / 2; y < H; y++)
        for (int x = 0; x < W; x++)
            FB_BASE[y * W + x] = (uint8_t)(1 + (x * 253) / (W - 1));
    /* White border (half-word stores on the long edges) and a diagonal. */
    for (int x = 0; x < W; x += 2) {
        *(volatile uint16_t *)&FB_BASE[x] = 0xFFFF;
        *(volatile uint16_t *)&FB_BASE[(H - 1) * W + x] = 0xFFFF;
    }
    for (int y = 0; y < H; y++) {
        FB_BASE[y * W] = 255;
        FB_BASE[y * W + W - 1] = 255;
        FB_BASE[y * W + (y * W) / H] = 255;
    }

    IO_PRESENT = 1;
    puts_("picture drawn, frame presented\n");

    /* Echo keyboard events for a few display frames. */
    uint32_t start = IO_VSYNC;
    while (IO_VSYNC - start < 3) {
        uint32_t k = IO_KEY;
        if (k & 0x80000000u) {
            puts_("key ");
            print_dec(k & 0xFF);
            puts_(k & 0x100 ? " down\n" : " up\n");
        }
    }
    puts_("RESULT: PASS\n");
    return 0;
}
