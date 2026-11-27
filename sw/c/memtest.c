/* memtest.c - milestone 5 test: DDR through the caches and the AXI bridge.
 *
 * Runs from DDR (link_ddr.ld). Uses a buffer much larger than the 32 KiB
 * data cache so nearly every access misses, evicts dirty lines (write-back
 * bursts) and refills (read bursts). Every check is self-contained, so the
 * same binary is meaningful on the board, and in simulation its commit log
 * is also compared instruction-by-instruction with the reference ISS.
 *
 * Returns the number of errors (0 = pass) through crt0 -> EXIT.
 */
#include <stdint.h>
#include "bare.h"

#define REGION_BYTES (512 * 1024)              /* 16x the data cache */
static uint8_t region[REGION_BYTES] __attribute__((aligned(32)));

static int errors;

static uint32_t hash(uint32_t x)
{
    x ^= x >> 16; x *= 0x7feb352dU; x ^= x >> 15; x *= 0x846ca68bU; x ^= x >> 16;
    return x;
}

static void report(const char *name, int errs)
{
    puts_(errs ? "FAIL " : "ok   ");
    puts_(name);
    if (errs) { puts_(" errors="); print_dec(errs); }
    putch('\n');
    errors += errs;
}

int main(void)
{
    volatile uint32_t *w = (volatile uint32_t *)region;
    volatile uint16_t *h = (volatile uint16_t *)region;
    volatile uint8_t  *b = (volatile uint8_t  *)region;
    const uint32_t nw = REGION_BYTES / 4;
    int e;

    puts_("memtest.c: DDR + cache test, ");
    print_dec(REGION_BYTES / 1024);
    puts_(" KiB region\n");

    /* 1. sequential words: write all, then read all back */
    for (uint32_t i = 0; i < nw; i++) w[i] = hash(i);
    e = 0;
    for (uint32_t i = 0; i < nw; i++) if (w[i] != hash(i)) e++;
    report("sequential word write/read", e);

    /* 2. bytes written, read back as words (byte lanes + merging) */
    for (uint32_t i = 0; i < 65536; i++) b[i] = (uint8_t)(i * 7 ^ i >> 8);
    e = 0;
    for (uint32_t i = 0; i < 65536 / 4; i++) {
        uint32_t want = 0;
        for (int k = 3; k >= 0; k--) {
            uint32_t a = i * 4 + k;
            want = want << 8 | (uint8_t)(a * 7 ^ a >> 8);
        }
        if (w[i] != want) e++;
    }
    report("byte writes, word reads", e);

    /* 3. half-words written, read back as signed and unsigned bytes */
    for (uint32_t i = 0; i < 32768; i++) h[i] = (uint16_t)(0x8000 | i * 3);
    e = 0;
    for (uint32_t i = 0; i < 32768; i++) {
        uint16_t want = (uint16_t)(0x8000 | i * 3);
        if (b[2 * i] != (uint8_t)want || (int8_t)b[2 * i + 1] != (int8_t)(want >> 8)) e++;
    }
    report("half-word writes, byte reads", e);

    /* 4. random access over the whole region: conflict misses everywhere.
     *    Every write stores the location's own hash, so any read can check. */
    for (uint32_t i = 0; i < nw; i++) w[i] = hash(i ^ 0x5555);
    uint32_t lfsr = 0xACE1u;
    e = 0;
    for (int n = 0; n < 40000; n++) {
        lfsr = lfsr * 1664525u + 1013904223u;
        uint32_t i = (lfsr >> 8) % nw;
        if (lfsr & 1) w[i] = hash(i ^ 0x5555);
        else if (w[i] != hash(i ^ 0x5555)) e++;
    }
    report("random read/write", e);

    /* 5. same-line store then load (cache read/write collision path) */
    e = 0;
    for (uint32_t i = 0; i < 4096; i++) {
        w[i] = i;
        if (w[i] != i) e++;
        b[4 * i + 1] = 0xAB;
        if (w[i] != ((i & 0xFFFF00FFu) | 0xAB00u)) e++;
    }
    report("store-then-load same word", e);

    puts_(errors ? "RESULT: FAIL\n" : "RESULT: PASS\n");
    return errors;
}
