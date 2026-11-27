/* bare.c - minimal support library for the small test programs.
 *
 * The test programs run in 64 KiB of on-chip RAM, too small for newlib's
 * printf, so this file provides just enough output support: characters,
 * strings, and decimal/hex numbers, all written to the MMIO CONSOLE register.
 * The compiler may also emit calls to memcpy/memset for structure copies and
 * array initialisation (-ffreestanding still allows that), so simple versions
 * are provided.
 */
#include <stdint.h>
#include <stddef.h>
#include "mmio.h"
#include "bare.h"

void putch(int c) { IO_CONSOLE = (uint32_t)c; }

void puts_(const char *s) { while (*s) putch(*s++); }

void print_dec(int32_t v)
{
    char buf[12];
    int i = 0;
    uint32_t u = v < 0 ? -(uint32_t)v : (uint32_t)v;
    if (v < 0) putch('-');
    do { buf[i++] = '0' + u % 10; u /= 10; } while (u);
    while (i) putch(buf[--i]);
}

void print_hex(uint32_t v)
{
    for (int i = 28; i >= 0; i -= 4) putch("0123456789abcdef"[(v >> i) & 15]);
}

void *memcpy(void *d, const void *s, size_t n)
{
    uint8_t *dp = d; const uint8_t *sp = s;
    while (n--) *dp++ = *sp++;
    return d;
}

void *memset(void *d, int c, size_t n)
{
    uint8_t *dp = d;
    while (n--) *dp++ = (uint8_t)c;
    return d;
}

uint32_t cycles(void) { return IO_CYCLE_LO; }
