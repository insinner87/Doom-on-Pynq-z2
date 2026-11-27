# rtl/ — Verilog source

Every module has a header comment covering its purpose, ports and timing. All of it is plain Verilog-2005 (plus `$clog2`), and none of it uses vendor IP, except `dvi_out.v`, `soc_ddr_board.v` and `top_blink.v`, which instantiate Xilinx 7-series primitives (MMCME2_BASE, BUFG, OSERDESE2, OBUFDS).

## The CPU (RV32IM)

| File | What it is |
|---|---|
| `rv32_defs.vh` | Opcodes, ALU codes, write-back selects, memory map |
| `rv32_decoder.v` | **Control unit**: instruction → control signals; flags illegal instructions |
| `rv32_regfile.v` | 32×32 register file, x0 = 0, optional write→read bypass |
| `rv32_alu.v` | ALU (add/sub/shifts/compares/logic) |
| `rv32_imm_gen.v` | I/S/B/U/J immediate extraction |
| `rv32_branch_unit.v` | Branch condition comparator |
| `rv32_store_align.v` / `rv32_load_align.v` | Byte/half-word lanes, sign/zero extension |
| `rv32_muldiv.v` | Hardware M extension: 2-cycle multiply (0 cycles when the operands repeat), 34-cycle divide |
| `rv32_core_single.v` | **Milestone 1**: single-cycle core |
| `rv32_core_pipe.v` | **Milestone 3**: 5-stage pipeline (IF ID EX MEM WB): forwarding, load-use stall, branch flush, cache stall inputs |

## Memories and systems

| File | What it is |
|---|---|
| `rv32_ram_async.v` | Small RAM with combinational reads (single-cycle core) |
| `rv32_ram_sdp.v` | Block-RAM-style simple dual-port RAM, optionally dual-clock |
| `rv32_mmio.v` | LEDs, console, exit, keyboard FIFO, timers, buttons (0x2000_0000) |
| `soc_single.v` | Single-cycle core + RAM + MMIO (milestones 1–2) |
| `soc_bram.v` | Pipeline + instruction/data block RAM + MMIO (milestones 3–4) |
| `rv32_icache.v` | 16 KiB direct-mapped instruction cache |
| `rv32_dcache.v` | 32 KiB direct-mapped write-back data cache |
| `rv32_axi_bridge.v` | Cache line ↔ AXI4 8-beat bursts, `ddr_base` offset |
| `rv32_fifo.v` | Console FIFO |
| `axil_regs.v` | AXI4-Lite registers for the ARM: reset, DDR base, keys, console, status |
| `video_timing.v` | 640×480@60 timing |
| `rv32_video.v` | 320×200×8 framebuffer + palette, 2× scaled scan-out |
| `tmds_encoder.v` | DVI TMDS 8b/10b encoder |
| `dvi_out.v` | Encoders + OSERDESE2 10:1 + TMDS_33 buffers (board only) |
| `soc_ddr.v` | **The Doom system** (milestones 5–7): pipeline + caches + AXI + video + MMIO + ARM registers |
| `soc_ddr_board.v` | `soc_ddr` + MMCM + `dvi_out`; the block-design cell |
| `top_blink.v` | Standalone LED-blink top level (milestone 2 on the board) |

## Memory map (CPU view)

| Address | Size | Device | Present in |
|---|---|---|---|
| 0x0000_0000 | 64 KiB | on-chip RAM | soc_single, soc_bram |
| 0x1000_0000 | 64 000 B | framebuffer (write-only) | soc_ddr |
| 0x1001_0000 | 1 KiB | palette (write-only) | soc_ddr |
| 0x2000_0000 | 256 B | MMIO (`rv32_mmio.v`) | all |
| 0x8000_0000 | 64 MiB | DDR window, cached | soc_ddr |
