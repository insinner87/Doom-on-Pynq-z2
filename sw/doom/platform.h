/* platform.h - shared state between the Doom platform file and syscalls.c. */
#ifndef PLATFORM_H
#define PLATFORM_H
#include <stdint.h>

/* Boot-info block written by the loader (pynq/doom_loader.py, or
 * tools/RvSim.java / tools/MkBoot.java for simulation) just below the WAD. */
#define BOOTINFO_ADDR  0x81FFF000u
#define BOOTINFO_MAGIC 0x544F4F42u          /* "BOOT" little-endian */

typedef struct {
    uint32_t magic;      /* BOOTINFO_MAGIC                               */
    uint32_t wad_addr;   /* CPU address of the IWAD image (0x82000000)    */
    uint32_t wad_size;   /* size in bytes                                 */
    uint32_t reserved;
    char     args[240];  /* extra command line, NUL-terminated            */
} bootinfo_t;

extern const uint8_t *platform_wad;        /* IWAD image in DDR            */
extern uint32_t       platform_wad_size;
extern char           platform_iwad_name[64];   /* e.g. "freedoom1.wad"  */

void platform_libc_init(void);                  /* syscalls.c: call first */

#endif
