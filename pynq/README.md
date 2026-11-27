# pynq/ — running Doom on the board

**Status: not tested on hardware.**

The ARM runs PYNQ Linux. It's used only as a **loader and keyboard/console bridge**. All game code runs on the RISC-V core in the FPGA.

## Files to copy to the board (e.g. `/home/xilinx/rv32/`)

| File | From |
|---|---|
| `doom_loader.py` | this folder |
| `rv32_doom.bit`, `rv32_doom.hwh` | `vivado/build_doom.tcl` puts them here |
| `doom.bin` | `sw/build/doom.bin` (`./sw/doom/build_doom.sh`) |
| `freedoom1.wad` | `third_party/freedoom/freedoom1.wad` |

## Run

```
ssh xilinx@pynq          # default password: xilinx
cd ~/rv32
sudo python3 doom_loader.py                       # attract mode / title screen
sudo python3 doom_loader.py --args "-warp 1 1"    # start straight in E1M1
sudo python3 doom_loader.py --term                # take keys from the SSH terminal
```

- **Display:** connect the monitor to **HDMI OUT** (not HDMI IN). The picture is 640×480 at 59.5 Hz, with Doom's 320×200 doubled and centred.
- **Keyboard:** plug a USB keyboard into the PYNQ-Z2's USB host port. Arrows move, Ctrl fires, Space opens doors, Shift runs, Alt strafes, Esc opens the menu, Enter selects.
  - In `--term` mode: arrows, `f` fires, space uses. A terminal has no key-up events, so each press lasts 0.15 s.
- **No keyboard at all:**
  - BTN0 / BTN1: turn left / right
  - BTN2: forward
  - BTN3: fire
  - SW0: use
  - Flipping SW1: Enter
- **Output:** the console (Doom's start-up text and an fps figure every 5 s) is printed by the loader.

## Possible problems

- **`allocate` fails:** the loader needs one 64 MiB physically contiguous buffer, taken from the kernel CMA pool. If the pool is smaller, enlarge it (`cma=` on the kernel command line in `boot.scr`/`uEnv`) or reduce `WINDOW` in the loader. Shrinking the window also requires moving the WAD/boot-info addresses in `sw/doom/platform.h`, `sw/common/link_ddr.ld` and `rtl/soc_ddr.v`, so prefer the CMA fix.
- **"control registers not found":** the overlay isn't loaded, or the address map isn't 0x4000_0000 (see `ol.ip_dict`).
- **No picture:** check the monitor accepts 640×480 at 59.5 Hz over DVI. The `[loader] frames=` counter tells you whether Doom itself is running.
