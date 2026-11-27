/* arith.c - milestone 2 C test: loops, function calls and arithmetic.
 *
 * Each check computes something with a well-known answer and compares it.
 * The program prints one line per check and returns the number of failures
 * (crt0 writes the return value to the EXIT register, so 0 = pass).
 *
 * Coverage: nested loops and arrays (sieve, bubble sort), recursion (stack),
 * byte loads and shifts (CRC-32), 32-bit multiply/divide/remainder (gcd,
 * digits), 64-bit multiply and divide (libgcc helpers built on MUL/MULHU),
 * signed fixed-point maths as used by Doom (FixedMul / FixedDiv).
 */
#include <stdint.h>
#include "bare.h"

static int failures;

static void check(const char *name, uint32_t got, uint32_t want)
{
    puts_(got == want ? "ok   " : "FAIL ");
    puts_(name);
    puts_(" = ");
    print_dec((int32_t)got);
    puts_(" (0x");
    print_hex(got);
    puts_(")\n");
    if (got != want) failures++;
}

/* Sum of all primes below n, sieve of Eratosthenes. */
static uint32_t prime_sum(int n)
{
    static uint8_t composite[1000];
    uint32_t sum = 0;
    for (int i = 2; i < n; i++) {
        if (composite[i]) continue;
        sum += i;
        for (int j = i * i; j < n; j += i) composite[j] = 1;
    }
    return sum;
}

static uint32_t fib_iter(int n)
{
    uint32_t a = 0, b = 1;
    while (n--) { uint32_t t = a + b; a = b; b = t; }
    return a;
}

static uint32_t fib_rec(int n) { return n < 2 ? n : fib_rec(n - 1) + fib_rec(n - 2); }

/* Standard reflected CRC-32 (polynomial 0xEDB88320). */
static uint32_t crc32(const char *s)
{
    uint32_t crc = 0xFFFFFFFFu;
    while (*s) {
        crc ^= (uint8_t)*s++;
        for (int k = 0; k < 8; k++) crc = (crc >> 1) ^ (0xEDB88320u & -(crc & 1));
    }
    return ~crc;
}

static uint32_t gcd(uint32_t a, uint32_t b)
{
    while (b) { uint32_t t = a % b; a = b; b = t; }
    return a;
}

/* Bubble sort 64 pseudo-random numbers; returns 1 if the result is sorted
 * and has the same sum as the input. */
static uint32_t sort_test(void)
{
    int32_t v[64];
    uint32_t x = 12345, sum_in = 0, sum_out = 0;
    for (int i = 0; i < 64; i++) {
        x = x * 1103515245u + 12345u;            /* LCG */
        v[i] = (int32_t)(x >> 8) - (1 << 22);     /* mix of signs */
        sum_in += v[i];
    }
    for (int i = 0; i < 64; i++)
        for (int j = 0; j < 63 - i; j++)
            if (v[j] > v[j + 1]) { int32_t t = v[j]; v[j] = v[j + 1]; v[j + 1] = t; }
    for (int i = 0; i < 64; i++) {
        sum_out += v[i];
        if (i && v[i - 1] > v[i]) return 0;
    }
    return sum_in == sum_out;
}

/* Doom's 16.16 fixed point. */
typedef int32_t fixed_t;
static fixed_t FixedMul(fixed_t a, fixed_t b) { return (fixed_t)(((int64_t)a * b) >> 16); }
static fixed_t FixedDiv(fixed_t a, fixed_t b) { return (fixed_t)(((int64_t)a << 16) / b); }

/* volatile so the compiler cannot constant-fold the 64-bit operations away */
static volatile uint32_t v_ff = 0xFFFFFFFFu, v_7 = 7;
static volatile uint64_t v_tera = 1000000000000ull;

int main(void)
{
    puts_("arith.c: milestone 2 C test\n");

    check("sum of primes < 1000", prime_sum(1000), 76127);
    check("fib(30) iterative", fib_iter(30), 832040);
    check("fib(20) recursive", fib_rec(20), 6765);
    check("crc32(\"123456789\")", crc32("123456789"), 0xCBF43926u);
    check("gcd(1071, 462)", gcd(1071, 462), 21);
    check("bubble sort ok", sort_test(), 1);

    uint64_t p = (uint64_t)v_ff * v_ff;          /* 0xFFFFFFFE00000001 */
    check("u64 mul high", (uint32_t)(p >> 32), 0xFFFFFFFEu);
    check("u64 mul low", (uint32_t)p, 1);
    uint64_t q = v_tera / v_7;                  /* 142857142857 = 0x21_42F3_0249 */
    check("u64 div high", (uint32_t)(q >> 32), 0x21);
    check("u64 div low", (uint32_t)q, 0x42F30249u);
    check("u64 rem", (uint32_t)(v_tera % v_7), 1);

    check("FixedMul(3.0, 5.0)", FixedMul(3 << 16, 5 << 16), 15 << 16);
    check("FixedMul(-2.5, 4.0)", FixedMul(-(5 << 15), 4 << 16), (uint32_t)(-(10 << 16)));
    check("FixedDiv(1.0, 3.0)", FixedDiv(1 << 16, 3 << 16), 21845);   /* 0x5555 */
    check("FixedDiv(-7.0, 2.0)", FixedDiv(-(7 << 16), 2 << 16), (uint32_t)(-(7 << 15)));

    int32_t s = -1234567;
    check("signed div", (uint32_t)(s / 1000), (uint32_t)-1234);
    check("signed rem", (uint32_t)(s % 1000), (uint32_t)-567);

    /* No cycle count here: timer values differ between the RTL and the
     * reference simulator and would make the commit logs diverge. The
     * testbench prints the cycle count instead. */
    puts_(failures ? "RESULT: FAIL\n" : "RESULT: PASS\n");
    return failures;
}
