# Milestones: what was built, how it was verified, and its status

**Status words used:**
- **Verified in simulation:** an automated check passed on the Verilog in Icarus Verilog 12.
- **Not tested on hardware:** nothing has run on the PYNQ-Z2 yet, because no board, monitor or Vivado installation was available to me.

**Reference model:** many checks compare against `tools/RvSim.java`, an independent instruction-set simulator. It is a test oracle only; it never stands in for the core.

## 1. Single-cycle RV32I core

- **Built:**
  - `rtl/rv32_core_single.v`, from separate modules: register file, ALU, immediate generator, decoder/control unit, branch unit, load/store alignment
  - `soc_single.v`: RAM (instruction + data ports) and MMIO
- **Verified (simulation):**
  - `sw/asm/isa_test.S` passes: 171 self-checks with expected values worked out by hand from the RISC-V spec, covering every RV32I instruction, sign/zero extension, shift amounts, x0, and branch/jump targets.
  - The core's commit log is identical to the reference ISS's for every program (1,414 / 365 / 323,732 instructions).
  - A planted SRA bug was caught at the first SRA test.
- **Script:** `sim/run_m1.sh`
- **Board:** not tested.

## 2. Test programs (assembly LED blink, C program, GCC → .hex)

- **Built:**
  - `sw/asm/blink.S`
  - `sw/c/arith.c`: loops, recursion, sieve, CRC-32, bubble sort, 64-bit mul/div, Doom fixed-point; 17 checks against known constants
  - `sw/build.sh`: GCC 8.4, `-march=rv32im`, rv32i newlib/libgcc, hex output
  - `rtl/top_blink.v` + `constraints/pynq_z2_blink.xdc` + `vivado/build_blink.tcl`: board bitstream
- **Verified (simulation):**
  - `blink_sim` steps the LEDs 0…7 and exits.
  - `arith` prints 17 × `ok` and `RESULT: PASS`.
  - Both have commit logs identical to the ISS on both cores.
- **Not verified:** the blink bitstream has not been synthesized or run on the board.

## 3. Five-stage pipeline

- **Built:** `rtl/rv32_core_pipe.v`:
  - IF/ID/EX/MEM/WB
  - MEM→EX and WB→EX forwarding, plus register-file bypass
  - 1-cycle load-use stall
  - branches/jumps resolved in EX with a 1-instruction flush
  - a global freeze for memory and multiply/divide stalls
  - store→load block-RAM collision handling
- **Verified (simulation):**
  - Commit logs identical to the single-cycle core *and* the ISS for `isa_test`, `blink_sim`, `arith`, and **40 random programs** (~1,500–2,000 instructions each, biased to dependency chains, load-use, store→load, branches, jumps, loops and mul/div).
  - **11 of 11 planted bugs** were caught by `sim/run_mutation.sh` (e.g. no forwarding, no load-use stall, no flush, wrong SH byte enables, sign errors).
  - Cycles: `arith` takes 368,601 cycles on the pipeline vs 329,196 on the single-cycle core. The pipeline's clock period is much shorter; its CPI is about 1.14.
- **Scripts:** `sim/run_m3.sh`, `sim/run_mutation.sh`
- **Board:** not tested.

## 4. RV32M in hardware

- **Built:** `rtl/rv32_muldiv.v`, used by both cores:
  - multiply: 2 cycles, using a 33×33 signed multiplier for all four variants
  - product reuse: the second of a MULH/MUL pair on the same operands costs 0 extra cycles
  - divide: a 34-cycle restoring divider with exact RISC-V divide-by-zero and overflow results
- **Verified (simulation):**
  - 47 hand-computed M checks in `isa_test` (including −2³¹/−1, x/0, x%0, MULHSU signs, and the product-reuse path).
  - Random programs with random (including zero) operands match the ISS.
  - 3 of the planted bugs target this unit; all were caught.

## 5. Program and data in DDR over the PS–PL AXI interface

- **Built:**
  - `rv32_icache.v`: 16 KiB direct-mapped I-cache
  - `rv32_dcache.v`: 32 KiB direct-mapped, write-back, write-allocate D-cache
  - `rv32_axi_bridge.v`: 8-beat AXI4 bursts, offset by `DDR_BASE`
  - `soc_ddr.v`: a 64 MiB DDR window at 0x8000_0000
  - `axil_regs.v`: the ARM-side registers
  - `vivado/build_doom.tcl`: PS7 HP0/GP0 block design
- **Verified (simulation)** with `sim/axi_mem_model.v`, an AXI slave with 20-cycle latency and random ready/valid stalls:
  - `isa_test`, `arith` and `memtest` all run from DDR. `memtest` covers a 512 KiB region (16× the D-cache) with sequential, byte, half-word, random and store-then-load patterns.
  - All three have commit logs identical to the ISS, with the real cache sizes and with 8-line (256-byte) caches where nearly every access misses and evicts.
  - Random programs from DDR with tiny caches are also checked: see the results table in the README.
- **Not verified:** the Zynq HP0 port, the SmartConnects and the PYNQ buffer allocation are untested. The block-design script has never been run.

## 6. Display and input

- **Built:**
  - `rv32_video.v`: 320×200×8 framebuffer and palette in dual-clock block RAM, 2× scaled 640×480 scan-out
  - `video_timing.v`
  - `tmds_encoder.v`
  - `dvi_out.v`: OSERDESE2 10:1 + TMDS_33 buffers driving the HDMI-OUT pins directly (no PYNQ base overlay)
  - keyboard: a USB keyboard on the ARM → `doom_loader.py` (evdev) → AXI-Lite KEY → 16-entry FIFO → CPU MMIO; board buttons/switches as a fallback
- **Verified (simulation):** `sim/run_m6.sh`
  - The video output of `fbtest` was TMDS-encoded and **decoded back**. Two complete frames (614,400 pixels) plus blanking and sync matched palette[framebuffer] with 0 errors.
  - The RTL framebuffer is pixel-identical to the ISS's picture.
  - 3 key events pushed through the AXI-Lite register were echoed by the CPU.
- **Not verified:**
  - OSERDESE2 serialisation and the MMCM (vendor primitives that Icarus can't simulate)
  - the HDMI electrical link and the monitor
  - the Python evdev reader

## 7. Doom (doomgeneric + Freedoom)

- **Built:**
  - `sw/doom/doomgeneric_rv32.c`: `DG_Init`, `DG_DrawFrame`, `DG_GetTicksMs`, `DG_SleepMs`, `DG_GetKey`, `DG_SetWindowTitle`, `main`
  - `sw/doom/syscalls.c`: newlib system calls; the WAD is a read-only in-memory file
  - `sw/doom/build_doom.sh`
  - `pynq/doom_loader.py`
- **Verified on the reference ISS (fast check of the software port only):**
  - Freedoom Phase 1 boots: W_Init, R_Init, title screen.
  - With `-warp 1 1`, E1M1 renders in 3D, and scripted key presses move, turn and fire the player.
- **Verified on the RTL** (`sim/run_doom_rtl.sh`: real `doom.bin` and `freedoom1.wad` on `soc_ddr` in Icarus, no ISS involved; took about 2 h 15 min):
  - Doom boots from reset. The console output matches the ISS line for line ([log](images/doom_rtl_console.txt)).
  - The first frame is presented at cycle 147,754,813.
  - All six presented frames are **pixel-identical** to the ISS's frames 1–6.
  - These frames are Doom's screen-melt transition into E1M1. By frame 6 the top of the 3D view (ceiling, walls, window) is visible ([frame 6](images/doom_rtl_frame6.png)), so the RTL core rendered 3D geometry correctly.
- **Shown only on the ISS, not on the RTL:** full-screen gameplay and visible movement from key presses. In the RTL run the melt was still going at frame 6, so the scripted key press had no visible effect yet. The key path itself was verified on the RTL in milestone 6.
- **Speed estimate:** from cycle counts, the RTL core needs about 2.1 cycles per instruction during start-up. In-game frame rate on the board is not measured.
- **Not verified:** everything on the board.
