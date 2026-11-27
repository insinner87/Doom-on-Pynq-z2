# Programs the PYNQ-Z2 FPGA fabric over JTAG. Run from the RV32 folder.
open_hw_manager
connect_hw_server -allow_non_jtag
open_hw_target
# Pick the FPGA (xc7z020), not the ARM debug port (arm_dap_*).
set dev ""
foreach d [get_hw_devices] {
    if {[string match "xc7z*" $d]} { set dev $d }
}
if {$dev eq ""} {
    puts "ERROR: no xc7z device found. Devices seen: [get_hw_devices]"
    close_hw_manager
    exit 1
}
current_hw_device $dev
set_property PROGRAM.FILE [file normalize pynq/rv32_doom.bit] $dev
program_hw_devices $dev
puts "PROGRAMMED: $dev"
close_hw_manager
