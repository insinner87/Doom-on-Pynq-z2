# sw/ — software for the RISC-V core

Build everything from Git Bash:
```
./sw/build.sh               # test programs        -> sw/build/*.hex/.bin/.elf/.lst
./sw/doom/build_doom.sh     # Doom                 -> sw/build/doom.bin/.hex/.elf
```
Toolchain: the RISC-V GCC 8.4 found in PlatformIO's ESP32-C3 package (`tools/env.sh` sets the path; override it with `RV_PREFIX=...`). Everything is compiled with `-march=rv32im -mabi=ilp32` and linked against the **rv32i** multilib of newlib/libgcc, so the output has no compressed or FPU instructions. Each build script checks this.

| Path | Contents |
|---|---|
| `common/crt0.S` | Start-up: stack, gp, zero .bss, call `main`, write return value to EXIT |
| `common/link_ram.ld` | Linker script, 64 KiB on-chip RAM at 0 (milestones 1–4) |
| `common/link_ddr.ld` | Linker script, DDR window at 0x8000_0000 (milestones 5–7) |
| `common/mmio.h` | Register addresses (LED, console, keys, timers, framebuffer, palette) |
| `common/bare.c/.h` | Tiny print library + memcpy/memset for the small tests |
| `asm/isa_test.S` | Self-checking test of all RV32I + RV32M instructions and pipeline hazards (171 checks; expected values worked out by hand) |
| `asm/blink.S` | **Milestone 2** assembly LED blink (`blink` for the board, `blink_sim` exits after 8 steps) |
| `c/arith.c` | **Milestone 2** C test: loops, recursion, sieve, CRC-32, sorting, 64-bit and fixed-point arithmetic (17 checks against known constants) |
| `c/memtest.c` | **Milestone 5** DDR/cache stress test (512 KiB region, sequential, byte/half, random, store-then-load) |
| `c/fbtest.c` | **Milestone 6** framebuffer/palette picture and keyboard echo |
| `doom/doomgeneric_rv32.c` | **Milestone 7** doomgeneric platform layer: `DG_Init`, `DG_DrawFrame`, `DG_GetTicksMs`, `DG_SleepMs`, `DG_GetKey`, `DG_SetWindowTitle`, `main` |
| `doom/syscalls.c` | newlib system calls: console, a read-only one-file "file system" for the WAD in DDR, heap, time; fast memcpy/memset |
| `doom/platform.h` | Boot-info block layout shared with the loaders |
| `doom/build_doom.sh` | Compiles the 79 doomgeneric files + the platform layer |

## Doom memory layout (CPU addresses)

```
0x8000_0000  doom.bin: .text (434 KB) .rodata .data .bss
             heap (newlib malloc; Doom's 6 MiB zone is allocated here)
0x81EF_F000  heap limit / 1 MiB stack below 0x81FF_F000
0x81FF_F000  boot-info block: magic, WAD address, WAD size, command line
0x8200_0000  freedoom1.wad (28.8 MB)
0x8400_0000  end of the 64 MiB window
```
