# build_doom.tcl - Vivado project + block design + bitstream for the Doom system.
#
# Usage:
#   vivado -mode batch -source vivado/build_doom.tcl
# Output:
#   vivado/rv32_doom/            Vivado project (open it in the GUI to inspect)
#   pynq/rv32_doom.bit           bitstream  } copy both to the board next to
#   pynq/rv32_doom.hwh           hardware   } doom_loader.py
#
# Block design ("system"):
#
#   Zynq PS7 ---M_AXI_GP0---> SmartConnect ---> rv32/s_axil   (control regs @ 0x4000_0000)
#   Zynq PS7 <--S_AXI_HP0---- SmartConnect <--- rv32/m_axi    (DDR, all 512 MiB visible)
#   FCLK_CLK0 (50 MHz) clocks everything; proc_sys_reset makes aresetn.
#   rv32 = module reference to rtl/soc_ddr_board.v; its HDMI / LED / button /
#   switch ports become top-level ports constrained by constraints/pynq_z2_doom.xdc.
#
# The PS DDR controller is configured by PYNQ Linux at boot, not by this
# bitstream, so only the PS options below matter (HP0, GP0, FCLK0 = 50 MHz).
# If the PYNQ-Z2 board files are installed, the board preset is applied too.
#
# NOT TESTED: written without access to Vivado. Vivado 2022.1 (the version
# PYNQ v3.0 uses) is the intended version; newer versions should also work.

set root [file normalize [file join [file dirname [info script]] ..]]
set proj [file join $root vivado rv32_doom]
set rtl  [file join $root rtl]

create_project rv32_doom $proj -part xc7z020clg400-1 -force
set bp [lindex [get_board_parts -quiet *pynq-z2*] end]
if {$bp ne ""} { set_property board_part $bp [current_project] }

foreach f {rv32_regfile rv32_alu rv32_imm_gen rv32_decoder rv32_branch_unit rv32_store_align
           rv32_load_align rv32_muldiv rv32_mmio rv32_ram_sdp rv32_fifo rv32_core_pipe
           rv32_icache rv32_dcache rv32_axi_bridge video_timing rv32_video tmds_encoder
           dvi_out axil_regs soc_ddr soc_ddr_board} {
    add_files -norecurse [file join $rtl $f.v]
}
add_files -norecurse [file join $rtl rv32_defs.vh]
set_property file_type {Verilog Header} [get_files rv32_defs.vh]
set_property include_dirs $rtl [current_fileset]
add_files -fileset constrs_1 -norecurse [file join $root constraints pynq_z2_doom.xdc]
update_compile_order -fileset sources_1

# ---------------------------------------------------------------- block design
create_bd_design system

set ps [create_bd_cell -type ip -vlnv xilinx.com:ip:processing_system7 ps7]
if {$bp ne ""} {
    apply_bd_automation -rule xilinx.com:bd_rule:processing_system7 \
        -config {make_external "FIXED_IO, DDR" apply_board_preset "1"} $ps
} else {
    make_bd_intf_pins_external [get_bd_intf_pins ps7/DDR]
    make_bd_intf_pins_external [get_bd_intf_pins ps7/FIXED_IO]
}
set_property -dict [list \
    CONFIG.PCW_USE_M_AXI_GP0 {1} \
    CONFIG.PCW_USE_S_AXI_HP0 {1} \
    CONFIG.PCW_S_AXI_HP0_DATA_WIDTH {32} \
    CONFIG.PCW_EN_CLK0_PORT {1} \
    CONFIG.PCW_EN_RST0_PORT {1} \
    CONFIG.PCW_FPGA0_PERIPHERAL_FREQMHZ {50} ] $ps

set rv  [create_bd_cell -type module -reference soc_ddr_board rv32]
set rst [create_bd_cell -type ip -vlnv xilinx.com:ip:proc_sys_reset rst0]
set scg [create_bd_cell -type ip -vlnv xilinx.com:ip:smartconnect sc_gp0]
set sch [create_bd_cell -type ip -vlnv xilinx.com:ip:smartconnect sc_hp0]
set_property -dict [list CONFIG.NUM_SI {1} CONFIG.NUM_MI {1}] $scg
set_property -dict [list CONFIG.NUM_SI {1} CONFIG.NUM_MI {1}] $sch

# AXI
connect_bd_intf_net [get_bd_intf_pins ps7/M_AXI_GP0]  [get_bd_intf_pins sc_gp0/S00_AXI]
connect_bd_intf_net [get_bd_intf_pins sc_gp0/M00_AXI] [get_bd_intf_pins rv32/s_axil]
connect_bd_intf_net [get_bd_intf_pins rv32/m_axi]     [get_bd_intf_pins sc_hp0/S00_AXI]
connect_bd_intf_net [get_bd_intf_pins sc_hp0/M00_AXI] [get_bd_intf_pins ps7/S_AXI_HP0]

# Clock and reset
set clk [get_bd_pins ps7/FCLK_CLK0]
foreach p {ps7/M_AXI_GP0_ACLK ps7/S_AXI_HP0_ACLK sc_gp0/aclk sc_hp0/aclk rv32/clk rst0/slowest_sync_clk} {
    connect_bd_net $clk [get_bd_pins $p]
}
connect_bd_net [get_bd_pins ps7/FCLK_RESET0_N] [get_bd_pins rst0/ext_reset_in]
foreach p {sc_gp0/aresetn sc_hp0/aresetn rv32/aresetn} {
    connect_bd_net [get_bd_pins rst0/peripheral_aresetn] [get_bd_pins $p]
}

# Board-level ports (names match constraints/pynq_z2_doom.xdc)
foreach {port dir width} {hdmi_tx_d_p O 3 hdmi_tx_d_n O 3 leds O 4 btns I 4 sws I 2} {
    create_bd_port -dir $dir -from [expr {$width - 1}] -to 0 $port
    connect_bd_net [get_bd_ports $port] [get_bd_pins rv32/$port]
}
foreach port {hdmi_tx_clk_p hdmi_tx_clk_n} {
    create_bd_port -dir O $port
    connect_bd_net [get_bd_ports $port] [get_bd_pins rv32/$port]
}

# Address map: control registers at 0x4000_0000; the RISC-V master sees all DDR.
assign_bd_address
# The PS-side segment is named e.g. SEG_rv32_reg0; place it explicitly at 0x4000_0000 (4 KiB).
foreach seg [get_bd_addr_segs -of_objects [get_bd_addr_spaces ps7/Data]] {
    if {[string match *rv32* [get_property NAME $seg]]} {
        set_property offset 0x40000000 $seg
        set_property range  4K         $seg
    }
}

validate_bd_design
save_bd_design

set wrapper [make_wrapper -files [get_files system.bd] -top]
add_files -norecurse $wrapper
set_property top system_wrapper [current_fileset]
update_compile_order -fileset sources_1

# ---------------------------------------------------------------- implementation
launch_runs impl_1 -to_step write_bitstream -jobs 4
wait_on_run impl_1
if {[get_property PROGRESS [get_runs impl_1]] ne "100%"} { error "implementation failed" }

open_run impl_1
file mkdir [file join $root vivado out]
report_timing_summary -file [file join $root vivado out doom_timing.rpt]
report_utilization    -file [file join $root vivado out doom_util.rpt]

# Copy the files PYNQ needs: .bit and .hwh with the same base name.
file mkdir [file join $root pynq]
file copy -force [file join $proj rv32_doom.runs impl_1 system_wrapper.bit] [file join $root pynq rv32_doom.bit]
set hwh [lindex [glob -nocomplain [file join $proj rv32_doom.gen sources_1 bd system hw_handoff system.hwh] \
                                  [file join $proj rv32_doom.srcs sources_1 bd system hw_handoff system.hwh]] 0]
file copy -force $hwh [file join $root pynq rv32_doom.hwh]
puts "Wrote pynq/rv32_doom.bit and pynq/rv32_doom.hwh"
