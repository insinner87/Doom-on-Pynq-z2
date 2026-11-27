## pynq_z2_doom.xdc - pins for the Doom system (block design top, ports
## created by vivado/build_doom.tcl).
##
## All pins below were checked against the official PYNQ base overlay
## constraints (Xilinx/PYNQ, boards/Pynq-Z2/base/vivado/constraints/base.xdc,
## tag v3.0.1). Clocks come from the PS (FCLK_CLK0 = 50 MHz) and an MMCM in
## soc_ddr_board.v, so no board clock pin is needed.

## ---- HDMI OUT connector (J10): TMDS data pairs 0..2 and clock pair, bank 35 ----
## Channel 0 = blue (+hsync/vsync), 1 = green, 2 = red.
set_property -dict {PACKAGE_PIN L16 IOSTANDARD TMDS_33} [get_ports hdmi_tx_clk_p]
set_property -dict {PACKAGE_PIN L17 IOSTANDARD TMDS_33} [get_ports hdmi_tx_clk_n]
set_property -dict {PACKAGE_PIN K17 IOSTANDARD TMDS_33} [get_ports {hdmi_tx_d_p[0]}]
set_property -dict {PACKAGE_PIN K18 IOSTANDARD TMDS_33} [get_ports {hdmi_tx_d_n[0]}]
set_property -dict {PACKAGE_PIN K19 IOSTANDARD TMDS_33} [get_ports {hdmi_tx_d_p[1]}]
set_property -dict {PACKAGE_PIN J19 IOSTANDARD TMDS_33} [get_ports {hdmi_tx_d_n[1]}]
set_property -dict {PACKAGE_PIN J18 IOSTANDARD TMDS_33} [get_ports {hdmi_tx_d_p[2]}]
set_property -dict {PACKAGE_PIN H18 IOSTANDARD TMDS_33} [get_ports {hdmi_tx_d_n[2]}]

## ---- green LEDs LD0..LD3 (CPU MMIO LED register) ----
set_property -dict {PACKAGE_PIN R14 IOSTANDARD LVCMOS33} [get_ports {leds[0]}]
set_property -dict {PACKAGE_PIN P14 IOSTANDARD LVCMOS33} [get_ports {leds[1]}]
set_property -dict {PACKAGE_PIN N16 IOSTANDARD LVCMOS33} [get_ports {leds[2]}]
set_property -dict {PACKAGE_PIN M14 IOSTANDARD LVCMOS33} [get_ports {leds[3]}]

## ---- buttons BTN0..BTN3 and switches SW0..SW1 (fallback Doom controls) ----
set_property -dict {PACKAGE_PIN D19 IOSTANDARD LVCMOS33} [get_ports {btns[0]}]
set_property -dict {PACKAGE_PIN D20 IOSTANDARD LVCMOS33} [get_ports {btns[1]}]
set_property -dict {PACKAGE_PIN L20 IOSTANDARD LVCMOS33} [get_ports {btns[2]}]
set_property -dict {PACKAGE_PIN L19 IOSTANDARD LVCMOS33} [get_ports {btns[3]}]
set_property -dict {PACKAGE_PIN M20 IOSTANDARD LVCMOS33} [get_ports {sws[0]}]
set_property -dict {PACKAGE_PIN M19 IOSTANDARD LVCMOS33} [get_ports {sws[1]}]

## ---- timing exceptions ----
## Board I/O is slow and asynchronous. (The CPU reads btns/sws through MMIO;
## a metastable sample only delays a key press by a frame.)
set_false_path -from [get_ports {btns[*] sws[*]}]
set_false_path -to   [get_ports {leds[*]}]
## The CPU (FCLK_CLK0) and pixel clock domains only meet in dual-clock block
## RAMs and in the 3-flop frame-count synchroniser in soc_ddr.v.
set_clock_groups -asynchronous \
    -group [get_clocks -of_objects [get_pins -hier -filter {NAME =~ */u_mmcm/CLKOUT0}]] \
    -group [get_clocks clk_fpga_0]
