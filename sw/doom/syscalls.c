/* syscalls.c - the operating-system layer newlib needs, for bare metal.
 *
 * The C library (newlib, rv32i build from the ESP toolchain) implements
 * printf, fopen, malloc, ... on top of a handful of "reentrant system calls"
 * (_open_r, _read_r, _sbrk_r, ...). This file provides them:
 *
 *   console   fd 1 and 2 write to the MMIO CONSOLE register (the ARM prints
 *             it; in simulation the testbench prints it)
 *   files     a tiny read-only file system with exactly one file, the IWAD,
 *             which the loader placed in DDR. Any path whose last component
 *             matches the IWAD's name opens it. Writes (config, savegames)
 *             fail cleanly, which Doom tolerates.
 *   heap      _sbrk hands out memory between the end of .bss and __heap_end
 *             (linker script), about 29 MiB.
 *   time      gettimeofday from the hardware microsecond counter
 *   exit      writes the EXIT register
 *
 * Also: fast memcpy/memset. Doom copies the whole WAD lump data through
 * memcpy (in _read_r) and the screen every frame; newlib's versions in this
 * build are size-optimised byte loops.
 */
#include <errno.h>
#include <reent.h>
#include <stddef.h>
#include <stdint.h>
#include <string.h>
#include <strings.h>
#include <sys/stat.h>
#include <sys/time.h>
#include <sys/times.h>
#include "mmio.h"
#include "platform.h"

/* -------------------------------------------------------- libc set-up */
/* This newlib was configured for ESP-IDF: __DYNAMIC_REENT__ (the library asks
 * __getreent() for the current thread's state) and _REENT_SMALL. ESP-IDF
 * normally creates that state at boot; here there is one thread, so a single
 * static struct _reent is installed by platform_libc_init(), which main()
 * calls before using any library function. */
static struct _reent s_reent;
extern struct _reent *_global_impure_ptr;

struct _reent *__getreent(void) { return &s_reent; }

void platform_libc_init(void)
{
    _REENT_INIT_PTR(&s_reent);
    _global_impure_ptr = &s_reent;
}

/* Referenced by newlib's stdio for thread cancellation; no threads here. */
int pthread_setcancelstate(int state, int *oldstate)
{
    (void)state;
    if (oldstate) *oldstate = 0;
    return 0;
}

/* ------------------------------------------------------------------ files */

#define MAX_OPEN 4
#define FD_BASE  3

static struct { int used; uint32_t pos; } ofile[MAX_OPEN];

static int is_iwad(const char *path)
{
    const char *b = strrchr(path, '/');
    b = b ? b + 1 : path;
    return platform_iwad_name[0] && strcasecmp(b, platform_iwad_name) == 0;
}

int _open_r(struct _reent *r, const char *name, int flags, int mode)
{
    (void)mode;
    if ((flags & 3) != 0 /* O_RDONLY */ || !is_iwad(name)) {
        r->_errno = (flags & 3) ? EACCES : ENOENT;
        return -1;
    }
    for (int i = 0; i < MAX_OPEN; i++)
        if (!ofile[i].used) {
            ofile[i].used = 1;
            ofile[i].pos = 0;
            return FD_BASE + i;
        }
    r->_errno = EMFILE;
    return -1;
}

static int slot(struct _reent *r, int fd)
{
    int i = fd - FD_BASE;
    if (i < 0 || i >= MAX_OPEN || !ofile[i].used) { r->_errno = EBADF; return -1; }
    return i;
}

int _close_r(struct _reent *r, int fd)
{
    if (fd < FD_BASE) return 0;
    int i = slot(r, fd);
    if (i < 0) return -1;
    ofile[i].used = 0;
    return 0;
}

_ssize_t _read_r(struct _reent *r, int fd, void *buf, size_t len)
{
    int i = slot(r, fd);
    if (i < 0) return -1;
    uint32_t left = platform_wad_size - ofile[i].pos;
    if (len > left) len = left;
    memcpy(buf, platform_wad + ofile[i].pos, len);
    ofile[i].pos += len;
    return len;
}

_off_t _lseek_r(struct _reent *r, int fd, _off_t off, int whence)
{
    int i = slot(r, fd);
    if (i < 0) return -1;
    int32_t base = whence == 0 ? 0 : whence == 1 ? (int32_t)ofile[i].pos : (int32_t)platform_wad_size;
    int32_t np = base + off;
    if (np < 0) { r->_errno = EINVAL; return -1; }
    ofile[i].pos = np;
    return np;
}

_ssize_t _write_r(struct _reent *r, int fd, const void *buf, size_t len)
{
    if (fd == 1 || fd == 2) {
        const char *p = buf;
        for (size_t k = 0; k < len; k++) IO_CONSOLE = (uint8_t)p[k];
        return len;
    }
    r->_errno = EBADF;
    return -1;
}

int _fstat_r(struct _reent *r, int fd, struct stat *st)
{
    memset(st, 0, sizeof *st);
    if (fd < FD_BASE) { st->st_mode = S_IFCHR; return 0; }
    if (slot(r, fd) < 0) return -1;
    st->st_mode = S_IFREG | 0444;
    st->st_size = platform_wad_size;
    return 0;
}

int _stat_r(struct _reent *r, const char *path, struct stat *st)
{
    memset(st, 0, sizeof *st);
    if (!is_iwad(path)) { r->_errno = ENOENT; return -1; }
    st->st_mode = S_IFREG | 0444;
    st->st_size = platform_wad_size;
    return 0;
}

int _isatty_r(struct _reent *r, int fd) { (void)r; return fd < FD_BASE; }

int _unlink_r(struct _reent *r, const char *p) { (void)p; r->_errno = EACCES; return -1; }
int _link_r(struct _reent *r, const char *a, const char *b) { (void)a; (void)b; r->_errno = EACCES; return -1; }
int _rename_r(struct _reent *r, const char *a, const char *b) { (void)a; (void)b; r->_errno = EACCES; return -1; }
int _fcntl_r(struct _reent *r, int fd, int cmd, int arg) { (void)fd; (void)cmd; (void)arg; r->_errno = ENOSYS; return -1; }
int mkdir(const char *p, mode_t m) { (void)p; (void)m; errno = EACCES; return -1; }

/* ------------------------------------------------------------------- heap */

extern char __heap_start[], __heap_end[];
static char *brk = __heap_start;

void *_sbrk_r(struct _reent *r, ptrdiff_t incr)
{
    char *old = brk;
    if (brk + incr > __heap_end || brk + incr < __heap_start) {
        r->_errno = ENOMEM;
        return (void *)-1;
    }
    brk += incr;
    return old;
}

/* This newlib build references it from free(); returning 0 = nothing trimmed. */
int _malloc_trim_r(struct _reent *r, size_t pad) { (void)r; (void)pad; return 0; }

/* -------------------------------------------------------- time / process */

int _gettimeofday_r(struct _reent *r, struct timeval *tv, void *tz)
{
    (void)r; (void)tz;
    uint32_t us = IO_TIME_US;
    tv->tv_sec = us / 1000000;
    tv->tv_usec = us % 1000000;
    return 0;
}

clock_t _times_r(struct _reent *r, struct tms *t)
{
    (void)r;
    clock_t c = IO_TIME_MS;
    if (t) { t->tms_utime = c; t->tms_stime = 0; t->tms_cutime = 0; t->tms_cstime = 0; }
    return c;
}

int _getpid_r(struct _reent *r) { (void)r; return 1; }
int _kill_r(struct _reent *r, int pid, int sig) { (void)pid; (void)sig; r->_errno = EINVAL; return -1; }
int _fork_r(struct _reent *r) { r->_errno = ENOSYS; return -1; }
int _wait_r(struct _reent *r, int *s) { (void)s; r->_errno = ENOSYS; return -1; }
int _execve_r(struct _reent *r, const char *n, char *const a[], char *const e[])
{ (void)n; (void)a; (void)e; r->_errno = ENOSYS; return -1; }

void _exit(int code)
{
    IO_EXIT = (uint32_t)code;
    for (;;) ;
}

/* ------------------------------------------------- fast memcpy / memset */

void *memcpy(void *dst, const void *src, size_t n)
{
    uint8_t *d = dst;
    const uint8_t *s = src;
    if ((((uintptr_t)d ^ (uintptr_t)s) & 3) == 0) {
        while (n && ((uintptr_t)d & 3)) { *d++ = *s++; n--; }
        uint32_t *dw = (uint32_t *)d;
        const uint32_t *sw = (const uint32_t *)s;
        while (n >= 16) {
            uint32_t a = sw[0], b = sw[1], c = sw[2], e = sw[3];
            dw[0] = a; dw[1] = b; dw[2] = c; dw[3] = e;
            dw += 4; sw += 4; n -= 16;
        }
        while (n >= 4) { *dw++ = *sw++; n -= 4; }
        d = (uint8_t *)dw;
        s = (const uint8_t *)sw;
    }
    while (n--) *d++ = *s++;
    return dst;
}

void *memset(void *dst, int c, size_t n)
{
    uint8_t *d = dst;
    uint32_t v = (uint8_t)c;
    v |= v << 8;
    v |= v << 16;
    while (n && ((uintptr_t)d & 3)) { *d++ = (uint8_t)c; n--; }
    uint32_t *dw = (uint32_t *)d;
    while (n >= 16) { dw[0] = v; dw[1] = v; dw[2] = v; dw[3] = v; dw += 4; n -= 16; }
    while (n >= 4) { *dw++ = v; n -= 4; }
    d = (uint8_t *)dw;
    while (n--) *d++ = (uint8_t)c;
    return dst;
}
