# Builds the bitstream from rtl/ with the PYNQ-Z2 blink constraints.
# Run from the RV32 folder (Vivado cwd). Output: pynq/rv32_doom.bit
set part xc7z020clg400-1
read_verilog [glob rtl/*.v]
read_xdc constraints/pynq_z2_blink.xdc
synth_design -top top_blink -part $part
opt_design
place_design
route_design
report_timing_summary -file build/timing.rpt
write_bitstream -force pynq/rv32_doom.bit
