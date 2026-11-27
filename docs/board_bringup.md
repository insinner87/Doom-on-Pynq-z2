# Board bring-up checklist (PYNQ-Z2)

None of these steps has been carried out yet. Do them in order: each one isolates one new piece of hardware.

## 0. Tools and SD card
- Install Vivado (2022.1 matches the PYNQ v3.0 image; WebPACK is free and covers the Zynq-7020).
- Write the PYNQ v3.0 (or 2.7) image for the PYNQ-Z2 to an SD card, boot the board (JP1 jumper on **SD**), and log in over SSH (`xilinx`/`xilinx`).

## 1. LED blink: the core itself, no PS
```
./sw/build.sh
vivado -mode batch -source vivado/build_blink.tcl          # single-cycle core
```
- Program `vivado/out/blink.bit` from the Hardware Manager (JTAG), or from PYNQ: `from pynq import Bitstream; Bitstream("blink.bit").download()`.
- **Expected:** LD0–LD3 count in binary, about 2 steps per second. Holding BTN0 freezes and restarts the count.
- Repeat with `-tclargs 1` (pipelined core; slightly slower count).
- If nothing happens, check the `sysclk` pin (H16, not verified; see `constraints/README.md`) and the timing report.

## 2. Doom system bitstream
```
vivado -mode batch -source vivado/build_doom.tcl
```
Check `vivado/out/doom_timing.rpt`: worst negative slack must be ≥ 0. Copy `pynq/*` plus `sw/build/doom.bin` and `freedoom1.wad` to the board.

## 3. Registers and DDR: memtest over the loader
```
sudo python3 doom_loader.py --prog memtest.bin      # sw/build/memtest.bin
```
**Expected:** `RESULT: PASS` and "program exited with code 0". (The loader also writes the WAD; that's harmless.)

## 4. Display and keyboard: fbtest
```
sudo python3 doom_loader.py --prog fbtest.bin
```
**Expected:**
- **Monitor on HDMI OUT:** the test picture (8 colour bars, a gradient, a white border and a diagonal), the same as `sim/work/m6/fb_00001.png`.
- **Keyboard:** keys pressed within the first ~50 ms are echoed. To test keys at leisure, temporarily change the `< 3` loop bound in `fbtest.c` to `< 600` (10 s).

## 5. Doom
```
sudo python3 doom_loader.py                 # title screen, demos
sudo python3 doom_loader.py --args "-warp 1 1"
```
The loader prints Doom's start-up messages, then an `fps:` line every 5 s.
