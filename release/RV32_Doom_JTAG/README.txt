DOOM ON A CUSTOM RV32 CPU - PYNQ-Z2 - USB CABLE ONLY
=====================================================

You need
  - PYNQ-Z2 board, its power, and the micro-USB cable
  - A Windows PC with Vivado or Vivado Lab Edition (free) installed
  - Nothing else: no Ethernet, no HDMI monitor, no SD card

Steps
  1. Set jumper JP4 on the board to JTAG. Power the board on.
  2. Connect the micro-USB cable to the PC.
  3. Double-click RUN_DOOM.bat.
     It resets the board, programs the FPGA with the RV32 CPU,
     loads Doom and the game data into memory, and starts the CPU.
     The WAD is ~28 MB, so loading takes about a minute.
  4. A browser tab opens (build\viewer.html) and shows the game.

Controls (buttons on the board)
  BTN0 / BTN1  turn left / right
  BTN2         forward
  BTN3         fire
  SW0          use / open doors
  flip SW1     Enter (menus)

If you closed the window, double-click VIEW_ONLY.bat to see the game again.

Contents
  RUN_DOOM.bat              load and run everything
  VIEW_ONLY.bat             re-attach the laptop view
  files\rv32_doom.bit       FPGA bitstream (RV32IM 5-stage core + DDR + video)
  files\ps7_init.tcl        Zynq ARM/DDR setup (from Vivado)
  files\doom.bin            Doom compiled for the RV32 core (doomgeneric)
  files\freedoom1.wad       Freedoom game data (free, BSD license)
  scripts\                  xsdb loader and viewer scripts

Notes
  - The game runs at full speed on the FPGA. The laptop view is limited
    by JTAG speed, so it shows a few frames per second.
  - A few lines may look stale (the CPU's data cache is write-back).
  - The console window also prints Doom's startup messages and errors.
