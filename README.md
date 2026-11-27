# RV32: Doom on a home-made RISC-V CPU on the PYNQ-Z2

This project is a 32-bit RISC-V processor (RV32IM), written from scratch in Verilog, plus everything needed to run **Doom** on it on a TUL PYNQ-Z2 board (Xilinx Zynq-7020):

- a five-stage pipeline with hardware multiply/divide
- instruction and data caches in front of the board's DDR, reached over the Zynq AXI ports
- a framebuffer with its own HDMI (DVI) output
- keyboard input forwarded by the board's ARM
- a doomgeneric port that runs the Freedoom WAD

> **Honest status in one sentence:** every milestone has been verified in RTL simulation, and Doom boots and renders its first level on the Verilog system in Icarus, but **nothing has been run on the actual board yet**: no board, monitor or Vivado installation was available here, so the bitstream scripts and board-level parts are written but untested.

| Doom on the Verilog SoC (RTL simulation, frame 6) | Doom on the reference ISS, E1M1 after moving | HDMI output decoded from TMDS (fbtest) |
|---|---|---|
| ![](docs/images/doom_rtl_frame6.png) | ![](docs/images/doom_iss_e1m1.png) | ![](docs/images/m6_hdmi_decoded.png) |

---

## Status

| # | Milestone | Status | How it was verified |
|---|---|---|---|
| 1 | Single-cycle RV32I core | ✅ Verified in simulation | `isa_test`: 171 hand-computed checks pass; commit log identical to the reference ISS; planted bug caught |
| 2 | Test programs: asm LED blink, C program, GCC → .hex | ✅ Verified in simulation · ⬜ board | `blink_sim` and `arith` (17 checks) pass on both cores, logs identical to the ISS. Blink bitstream not built |
| 3 | 5-stage pipeline: forwarding, load-use stall, branch flush | ✅ Verified in simulation | Commit logs identical to the single-cycle core and the ISS on all directed tests and 40 random hazard-heavy programs; 11/11 planted bugs caught |
| 4 | RV32M in hardware | ✅ Verified in simulation | 47 hand-computed M checks (div-by-0, overflow, signs); random operands vs ISS |
| 5 | Program and data in DDR via PS–PL AXI | ✅ Verified in simulation (AXI DDR model) · ⬜ board | ISA test, `arith`, 8.9M-instruction `memtest`, 10 random programs: all from DDR, logs identical to the ISS, with normal and 256-byte caches |
| 6 | Framebuffer → HDMI, keyboard input | ✅ Verified in simulation (up to TMDS symbols) · ⬜ board | HDMI output decoded from TMDS: 614,400 pixels, 0 errors; keys via AXI-Lite echoed by the CPU. Serializer primitives, monitor and USB keyboard untested |
| 7 | Doom (doomgeneric + Freedoom) | ✅ Runs on the Verilog SoC in simulation · ⬜ board | `doom.bin` + `freedoom1.wad` from reset on `soc_ddr` in Icarus: boots (153M cycles), the first 6 frames are **pixel-identical** to the reference ISS, frame 6 shows E1M1 rendered in 3D ([image](docs/images/doom_rtl_frame6.png)). Full gameplay and input shown on the ISS only |

Details per milestone: [docs/milestones.md](docs/milestones.md).

---

## Architecture

```
 PYNQ-Z2 / Zynq-7020
 ┌───────────────────────────── PS: dual Cortex-A9, PYNQ Linux ─────────────────────────────┐
 │  pynq/doom_loader.py: copies doom.bin + WAD into DDR, releases CPU reset,                 │
 │  forwards USB-keyboard events, prints the console.  (Runs no game code.)                  │
 │      M_AXI_GP0 (control)                                         S_AXI_HP0 (DDR)  ▲       │
 └──────────┬──────────────────────────────────────────────────────────────────────┼───────┘
            ▼                                                                       │
 ┌──────────┴────────────────────────── PL: our logic, 50 MHz ──────────────────────┼───────┐
 │  axil_regs ── reset / DDR base / keys / console / status                         │       │
 │                                                                                   │       │
 │  rv32_core_pipe (RV32IM, IF→ID→EX→MEM→WB, forwarding, hazards, mul/div)           │       │
 │     │ fetch                │ load/store                                           │       │
 │  I-cache 16 KiB        D-cache 32 KiB (write-back) ── rv32_axi_bridge (bursts) ───┘       │
 │                            │                                                              │
 │          MMIO (LEDs, timers, key FIFO)    rv32_video: 320×200×8 framebuffer + palette     │
 │                                           → 640×480 → TMDS encoders → OSERDES ──► HDMI OUT │
 └───────────────────────────────────────────────────────────────────────────────────────────┘
```

**CPU memory map:**

| Address | Contents |
|---|---|
| 0x8000_0000 | 64 MiB DDR window: program, heap, stack, boot info at 0x81FF_F000, WAD at 0x8200_0000 |
| 0x1000_0000 | Framebuffer |
| 0x1001_0000 | Palette |
| 0x2000_0000 | MMIO |

More diagrams and the reasoning behind the design: [docs/architecture.md](docs/architecture.md).

## Folder layout

| Folder | Contents |
|---|---|
| [rtl/](rtl/README.md) | Verilog: core modules, two cores, caches, AXI, video, SoCs, board wrappers |
| [sim/](sim/README.md) | Testbenches, AXI DDR model, simulation scripts |
| [sw/](sw/README.md) | Start-up code, linker scripts, asm and C tests, Doom platform code |
| [constraints/](constraints/README.md) | PYNQ-Z2 XDC files |
| [vivado/](vivado/README.md) | Bitstream build scripts (blink, Doom block design) |
| [pynq/](pynq/README.md) | ARM-side loader / keyboard bridge |
| [tools/](tools/README.md) | Reference ISS, random test generator, image tools, `env.sh` |
| [docs/](docs/README.md) | Milestone reports, architecture, board bring-up plan |
| [third_party/](third_party/README.md) | doomgeneric (GPL-2.0), Freedoom 0.13.0 WADs (downloaded, unmodified) |
| `archive/` | The original single-file core that was here before |

## Requirements (Windows, as used here)

- **Git Bash.** All scripts are bash.
- **Icarus Verilog 12** (`iverilog`, `vvp` on PATH).
- **A RISC-V GCC.** The scripts use the one in PlatformIO's ESP32 package (`~/.platformio/packages/toolchain-riscv32-esp`). Any `riscv32/64-unknown-elf-gcc` with an rv32i multilib works: set `RV_PREFIX`, `RV_LIBC_DIR` and `RV_LIBGCC_DIR` (see `tools/env.sh`).
- **JDK 8+** for the tools (`JDK_BIN` in `tools/env.sh`).
- **For the board:** Vivado (2022.1 recommended), a PYNQ-Z2 with a PYNQ v3.0 SD image, an HDMI monitor and a USB keyboard.

## Build the software
```
./sw/build.sh                 # test programs -> sw/build/
./sw/doom/build_doom.sh       # doom.bin (needs third_party/doomgeneric)
```

## Run the simulations
```
./sim/run_all.sh              # milestones 1-6, ~1 h, prints a PASS/FAIL summary
./sim/run_m1.sh               # or one milestone at a time (m1, m3, mutation, m5, m6)
./sim/run_doom_rtl.sh         # Doom on the Verilog SoC, ~2.5 h, frames -> sim/work/doom_rtl/*.png
```
Doom on the reference ISS takes seconds and is useful for software changes:
```
source tools/env.sh
rv_java RvSim -bin sw/build/doom.bin@0x80000000 -wad third_party/freedoom/freedoom1.wad \
              -args "-warp 1 1" -frames out -every 20 -lastframes 200
```

## Build the bitstream (untested)
```
vivado -mode batch -source vivado/build_blink.tcl     # milestone 2: LEDs count on the board
vivado -mode batch -source vivado/build_doom.tcl      # Doom system -> pynq/rv32_doom.bit + .hwh
```

## Load the game on the board (untested)

1. Boot the PYNQ-Z2 from a PYNQ v3.0 SD card and plug in:
   - **HDMI OUT** → monitor
   - USB keyboard → the USB host port
2. Copy these files to the board, e.g. `scp` into `~/rv32`:
   - `pynq/doom_loader.py`, `pynq/rv32_doom.bit`, `pynq/rv32_doom.hwh`
   - `sw/build/doom.bin`
   - `third_party/freedoom/freedoom1.wad`
3. Start it:
   ```
   sudo python3 doom_loader.py                  # or --args "-warp 1 1", or --term for SSH keys
   ```

**Controls:**
- **Keyboard:** arrows move, Ctrl fires, Space uses, Shift runs, Esc opens the menu, Enter selects.
- **Without a keyboard:** BTN0/BTN1 turn, BTN2 forward, BTN3 fire, SW0 use, flipping SW1 sends Enter.

The step-by-step bring-up order (blink → memtest → fbtest → Doom) is in [docs/board_bringup.md](docs/board_bringup.md).

## Known limitations

- **Nothing has run on hardware.** The Vivado Tcl, the XDC, the MMCM/OSERDES HDMI path, the PS block-design settings and the Python loader are written but unexecuted, and timing closure at 50 MHz is unknown.
- **One pin is unverified.** The blink design's `sysclk` pin (H16) has not been checked against an official file. The Doom design doesn't use it.
- **Performance is estimated, not measured.** Doom performance on the board is unknown. The ISS estimates about 21 fps at 1 cycle per instruction. The real core needs more cycles per instruction (cache misses, load-use, branches): during Doom start-up the RTL needed 2.1 cycles per instruction, which suggests roughly 10 fps at 50 MHz.
- **No sound.** doomgeneric's sound is disabled.
- **No saved settings or savegames.** The "file system" is read-only and holds just the WAD.
- **No exceptions or interrupts in the core.** Illegal instructions, ECALL and CSRs are treated as no-ops and reported as traps. Misaligned loads and stores are not supported; GCC doesn't generate them.
- **Framebuffer and palette are write-only** from the CPU. Code must not modify itself (no I/D cache coherence).
- **Display mode is 640×480 at 59.5 Hz**, using a 25.0 MHz pixel clock instead of 25.175 MHz. Most monitors accept it.
- **Simulation is slow.** Icarus runs the full SoC at about 20k cycles/s, so Doom on the RTL takes hours.
