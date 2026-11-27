## Doom over JTAG (no Ethernet, no HDMI needed)

Runs Doom on a custom 5-stage RV32IM core on the PYNQ-Z2, using only the USB/JTAG cable.

- `make_and_push.bat`: builds the bitstream if it's missing, then programs the PYNQ-Z2 over JTAG.
- `load_doom_jtag.bat`: initializes the Zynq PS, loads `doom.bin`, the WAD and the boot info into DDR over JTAG, and starts the RV32 core.
- `view_doom.bat` / `build/viewer.html`: reads Doom's frame and palette from DDR over JTAG and shows them in a browser.
- Controls: board buttons (BTN0/BTN1 turn, BTN2 forward, BTN3 fire, SW0 use, flip SW1 = Enter).

### Release files
- `rv32_doom.bit`, `rv32_doom.hwh`: FPGA bitstream and hardware description
- `doom.bin`: the RISC-V Doom program
- `freedoom1.wad`: Freedoom game data (free to redistribute)

### Known limits
- Laptop view runs at a few fps, limited by JTAG speed.
- Some stale rows can appear because the core's data cache is write-back.
- No laptop keyboard input yet; use the board buttons.
