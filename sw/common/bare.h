/* bare.h - declarations for bare.c (tiny console output library). */
#ifndef BARE_H
#define BARE_H
#include <stdint.h>

void     putch(int c);
void     puts_(const char *s);        /* no trailing newline added */
void     print_dec(int32_t v);
void     print_hex(uint32_t v);       /* always 8 digits */
uint32_t cycles(void);                /* CPU clock cycles since reset */

#endif
