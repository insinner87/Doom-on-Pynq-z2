# Loads Doom into DDR over JTAG (no PYNQ Linux, no network) and starts the RISC-V core.
# Run from the RV32 folder with xsdb (installed with Vivado).
# Same steps as pynq/doom_loader.py, using fixed physical addresses instead of a CMA buffer.

set PS7   "vivado/rv32_doom/rv32_doom.gen/sources_1/bd/system/ip/system_ps7_0/ps7_init.tcl"
set REGS  0x40000000      ;# AXI-Lite control registers (rtl/axil_regs.v)
set BASE  0x10000000      ;# DDR buffer, physical; must be unused by anything else
set WINDOW_BOOT [expr {$BASE + 0x01FFF000}]
set WINDOW_WAD  [expr {$BASE + 0x02000000}]
set WAD   "third_party/freedoom/freedoom1.wad"
set PROG  "sw/build/doom.bin"
set ARGS  "-warp 1 1"

connect
targets -set -nocase -filter {name =~ "APU*"}
# Reset the whole system first: clears any running OS (MMU on) so ps7_init can access registers.
targets -set -nocase -filter {name =~ "APU*"}
rst -system
after 2000
targets -set -nocase -filter {name =~ "APU*"}
stop
source $PS7
ps7_init

# The system reset cleared the FPGA, so load the bitstream again.
fpga -file [file normalize pynq/rv32_doom.bit]
ps7_post_config
# Let the debugger access the FPGA register block (otherwise xsdb blocks 0x4000_0000).
memmap -addr $REGS -size 0x1000
targets -set -nocase -filter {name =~ "APU*"}

# 1. Hold the RISC-V core in reset.
mwr $REGS 1

# 2. Program and WAD into DDR.
dow -data $PROG $BASE
dow -data $WAD $WINDOW_WAD

# 3. Boot-info block: magic 'BOOT', WAD address, WAD size, reserved, then the command line.
set wadsize [file size $WAD]
set cmdline "-iwad [file tail $WAD] $ARGS"
set f [open "build/boot.bin" wb]
fconfigure $f -translation binary
puts -nonewline $f [binary format iiii 0x544F4F42 0x82000000 $wadsize 0]
puts -nonewline $f "$cmdline\x00"
close $f
dow -data build/boot.bin $WINDOW_BOOT

# 4. Point the core at the DDR buffer and release reset.
mwr [expr {$REGS + 0x04}] $BASE
mwr $REGS 0
puts "Doom started. Starting laptop viewer..."
source scripts/view_doom_jtag.tcl
