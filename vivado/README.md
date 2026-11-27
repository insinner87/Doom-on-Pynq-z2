# vivado/ — bitstream build scripts

**Status: not tested.** No Vivado installation was available while these were written, so expect to fix small details (IP version strings, address-segment names) the first time you run them.

## LED blink (milestone 2): no PS, no Linux

```
./sw/build.sh                                         # makes sw/build/blink.hex
vivado -mode batch -source vivado/build_blink.tcl     # single-cycle core
vivado -mode batch -source vivado/build_blink.tcl -tclargs 1   # pipelined core
```
Output: `vivado/out/blink.bit`. Program it with the Hardware Manager over JTAG (set the JP1 jumper to JTAG). The four LEDs should count in binary, roughly 2 steps per second. Holding BTN0 resets the CPU.

## Doom system (milestones 5–7)

```
vivado -mode batch -source vivado/build_doom.tcl
```
What the script does:
1. Creates the project `vivado/rv32_doom`.
2. Builds a block design:
   - Zynq PS7 with M_AXI_GP0, S_AXI_HP0 (32-bit) and FCLK_CLK0 = 50 MHz
   - two SmartConnects and a proc_sys_reset
   - the module reference `soc_ddr_board` (cell `rv32`)
3. Places our registers at 0x4000_0000 and runs synthesis and implementation.
4. Copies `rv32_doom.bit` and `rv32_doom.hwh` into `pynq/`.

Intended Vivado version: 2022.1 (the version PYNQ v3.0 images use). If the PYNQ-Z2 board files are installed, the board preset is applied; otherwise only the PS options listed above are set. That is enough because PYNQ Linux has already configured the DDR controller.

Things to check in the reports (`vivado/out/doom_timing.rpt`):
- WNS ≥ 0 at 50 MHz. The likeliest critical path is forwarding → branch compare → instruction-cache address.
- Utilization should be roughly 6–10k LUTs and about 45 BRAM36 (64 KiB framebuffer, 48 KiB caches, console FIFO); an estimate, not measured.
