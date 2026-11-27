# tools/ — host-side helpers (Java, Bash)

| File | Purpose |
|---|---|
| `env.sh` | Tool paths (RISC-V GCC, Java, Icarus) and helper functions; sourced by every script. Override paths with environment variables. |
| `RvSim.java` | **Reference instruction-set simulator** (test oracle). Executes the same images and MMIO as the RTL and writes the same commit-log format. It is used to diff the Verilog cores instruction by instruction, and to debug the Doom port quickly (~50 MIPS). It is *not* part of the FPGA design. |
| `RandGen.java` | Random RV32IM program generator, biased towards pipeline hazards |
| `MkBoot.java` | Writes Doom's boot-info block (and the WAD) as hex for the RTL testbench |
| `ImgConv.java` | PPM→PNG conversion and picture comparison for testbench frame dumps |

The Java tools compile on demand into `tools/classes/` (via `rv_java` in `env.sh`). They need JDK 8 or newer.

Example: Doom on the reference simulator, writing a PNG every 20 frames:
```
source tools/env.sh
rv_java RvSim -bin sw/build/doom.bin@0x80000000 -wad third_party/freedoom/freedoom1.wad \
              -args "-warp 1 1" -frames out_dir -every 20 -lastframes 200
```
