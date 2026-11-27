# Architecture

## System (soc_ddr on the Zynq-7020)

```
                         Zynq-7020
 +-------------------------- PS (ARM, PYNQ Linux) ----------------------------+
 |  doom_loader.py: load images into DDR, release reset,                      |
 |  forward USB-keyboard events, print the console                            |
 |        |  M_AXI_GP0 (AXI-Lite)                 S_AXI_HP0 (AXI3, 32-bit)  ^  |
 +--------|--------------------------------------------------------------|---+
          v                                    DDR3 512 MiB <---- PS DDR ctrl
 +--------|----------------------- PL (FPGA fabric) --------------------|---+
 |  SmartConnect                                              SmartConnect |
 |        |                                                         ^      |
 |  +-----v------+   cpu_reset, ddr_base,             +-------------+--+   |
 |  | axil_regs  |---keys, console, status----+       | rv32_axi_bridge|   |
 |  +------------+                            |       | 8-beat bursts  |   |
 |                                            v       +--^---------^---+   |
 |  +------------------------------------------------+   |         |       |
 |  |               rv32_core_pipe (RV32IM)           |   |         |       |
 |  |  IF -> ID -> EX -> MEM -> WB                     |  |         |       |
 |  |  regfile, ALU, branch, muldiv, forwarding,       |  |         |       |
 |  |  load-use stall, branch flush                    |  |         |       |
 |  +---+-------------------------+-------------------+   |         |       |
 |      | fetch                   | load/store            |         |       |
 |  +---v---------+    +----------v-----+-------+  +------+-----+   |       |
 |  | I-cache     |    | address decode         |  | D-cache    |   |       |
 |  | 16 KiB      |----+-----------------------+-->| 32 KiB WB  |---+       |
 |  +-------------+    |  0x2000_0000 MMIO      |  +------------+           |
 |                     |  0x1000_0000 FB/palette|                           |
 |   +-----------+     +---+------------+-------+                           |
 |   | rv32_mmio |<------+            |                                     |
 |   | LED timer |                    v                                     |
 |   | key FIFO  |        +-----------------------+ 25 MHz  +-----------+   |
 |   +-----------+        | rv32_video            |-------->| dvi_out   |---+--> HDMI OUT
 |                        | 320x200x8 FB, palette |   RGB   | TMDS +    |   |
 |                        | 640x480 scan-out (2x) |  sync   | OSERDES   |   |
 |                        +-----------------------+         +-----------+   |
 +--------------------------------------------------------------------------+
```

- **Clocks:** CPU, caches and AXI run at 50 MHz (FCLK_CLK0). An MMCM makes the 25 MHz pixel clock and the 125 MHz serial clock from it.

## Pipeline

```
        +----+     +----+     +----+     +-----+     +----+
 pc --->| IF |---->| ID |---->| EX |---->| MEM |---->| WB |---> regfile write
        +----+     +----+     +----+     +-----+     +----+
          ^  i_addr   | regfile read  | ALU, branch,   | load data    | align/extend
          |  (sync    | decode        | target, M-unit | arrives,     | retire
          |   memory) | hazard detect | d_pre_addr     | stores done  |
          +-----------+---------------+                |              |
            redirect on taken branch/jump (1-cycle penalty, squash ID)
                         ^ forwarding: MEM -> EX, WB -> EX, WB -> ID (bypass)
```

- **Load-use:** ID holds for one cycle and a bubble enters EX.
- **Freezing:** an instruction-cache miss, a data-cache miss or a busy multiply/divide freezes all stages.
- **Memories:** both are synchronous: the address is presented one stage early and the data arrives in the next stage.
- **Re-presenting addresses:** while frozen, the core keeps presenting the addresses of the instructions already in ID/MEM, so block RAM outputs stay valid.

## Why these choices

- **Caches instead of running from block RAM:** Doom needs ~7 MiB of heap and a 28.8 MB WAD, but the Zynq-7020 has only 630 KiB of block RAM.
- **8-bit framebuffer in block RAM:** Doom renders palettised 320×200. Keeping that format makes a frame a single 64 000-byte copy, and the video side never touches DDR bandwidth.
- **The ARM as loader and keyboard bridge:** the PYNQ-Z2's USB host and SD card belong to the PS. Using it to copy files and forward keys avoids writing a USB stack for the RISC-V core. The ARM runs no game code.
- **Own DVI encoder instead of the PYNQ base overlay:** the base overlay is a complete bitstream and can't share the FPGA with a custom CPU. Driving the HDMI-out pins directly from our logic is simple at 640×480.
