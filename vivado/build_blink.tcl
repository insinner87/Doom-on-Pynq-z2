# build_blink.tcl - bitstream for milestone 2: LED blink, no PS, no Linux.
#
# Usage (Vivado Tcl shell or Windows command prompt with Vivado on PATH):
#   vivado -mode batch -source vivado/build_blink.tcl              (single-cycle core)
#   vivado -mode batch -source vivado/build_blink.tcl -tclargs 1   (pipelined core)
# Prerequisite: ./sw/build.sh (makes sw/build/blink.hex, baked into the RAM).
# Output: vivado/out/blink.bit (+ timing/utilisation reports)
#
# Program it with the Vivado Hardware Manager (board in JTAG mode, see
# docs/board_bringup.md), or from PYNQ Linux:  Bitstream("blink.bit").download()
#
# NOT TESTED: written without access to Vivado.

set root [file normalize [file join [file dirname [info script]] ..]]
set use_pipe [expr {[llength $argv] > 0 ? [lindex $argv 0] : 0}]
set out  [file join $root vivado out]
file mkdir $out

set rtl [file join $root rtl]
foreach f {rv32_regfile rv32_alu rv32_imm_gen rv32_decoder rv32_branch_unit rv32_store_align
           rv32_load_align rv32_muldiv rv32_mmio rv32_ram_async rv32_ram_sdp
           rv32_core_single rv32_core_pipe soc_single soc_bram top_blink} {
    read_verilog [file join $rtl $f.v]
}
read_xdc [file join $root constraints pynq_z2_blink.xdc]

set hex [file join $root sw build blink.hex]
if {![file exists $hex]} { error "missing $hex - run ./sw/build.sh first" }

synth_design -top top_blink -part xc7z020clg400-1 -include_dirs $rtl \
    -generic USE_PIPE=$use_pipe -generic "INIT_HEX=\"$hex\""
opt_design
place_design
route_design
report_timing_summary -file [file join $out blink_timing.rpt]
report_utilization    -file [file join $out blink_util.rpt]
write_bitstream -force [file join $out blink.bit]
puts "Wrote [file join $out blink.bit]"
