## pynq_z2_blink.xdc - pins for top_blink.v (milestone 2, no PS involved).
##
## LED / button pins: checked against the official PYNQ base overlay
## constraints (Xilinx/PYNQ, boards/Pynq-Z2/base/vivado/constraints/base.xdc,
## tag v3.0.1). The sysclk pin is NOT in that file; H16 is taken from TUL's
## PYNQ-Z2 master XDC / schematic - check it against your board files before
## relying on it.

## ---- 125 MHz system oscillator (Ethernet PHY reference clock), bank 35 ----
set_property -dict {PACKAGE_PIN H16 IOSTANDARD LVCMOS33} [get_ports sysclk]
create_clock -name sysclk -period 8.000 [get_ports sysclk]

## ---- green LEDs LD0..LD3 ----
set_property -dict {PACKAGE_PIN R14 IOSTANDARD LVCMOS33} [get_ports {leds[0]}]
set_property -dict {PACKAGE_PIN P14 IOSTANDARD LVCMOS33} [get_ports {leds[1]}]
set_property -dict {PACKAGE_PIN N16 IOSTANDARD LVCMOS33} [get_ports {leds[2]}]
set_property -dict {PACKAGE_PIN M14 IOSTANDARD LVCMOS33} [get_ports {leds[3]}]

## ---- push buttons BTN0..BTN3 (BTN0 = CPU reset in top_blink) ----
set_property -dict {PACKAGE_PIN D19 IOSTANDARD LVCMOS33} [get_ports {btns[0]}]
set_property -dict {PACKAGE_PIN D20 IOSTANDARD LVCMOS33} [get_ports {btns[1]}]
set_property -dict {PACKAGE_PIN L20 IOSTANDARD LVCMOS33} [get_ports {btns[2]}]
set_property -dict {PACKAGE_PIN L19 IOSTANDARD LVCMOS33} [get_ports {btns[3]}]

## Buttons and LEDs are asynchronous to everything.
set_false_path -from [get_ports {btns[*]}]
set_false_path -to   [get_ports {leds[*]}]
