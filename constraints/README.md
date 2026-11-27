# constraints/ — PYNQ-Z2 pin constraints

| File | For | Pins |
|---|---|---|
| `pynq_z2_doom.xdc` | Doom block design (`vivado/build_doom.tcl`) | HDMI OUT (3 TMDS data pairs + clock pair), LEDs, buttons, switches, clock-domain exceptions |
| `pynq_z2_blink.xdc` | `top_blink.v` (`vivado/build_blink.tcl`) | 125 MHz `sysclk`, LEDs, buttons |

Every pin group has a comment. The LED, button, switch and HDMI-out pins were checked against the official PYNQ base-overlay constraints (Xilinx/PYNQ repository, tag v3.0.1, `boards/Pynq-Z2/base/vivado/constraints/base.xdc`).

**Not verified:** `sysclk` = H16. That file doesn't contain it, so it comes from TUL's PYNQ-Z2 master XDC and schematic. Only the blink design uses it; the Doom design takes its clock from the PS.
