# view_doom_jtag.tcl - shows Doom on the laptop (no HDMI) by reading frames over JTAG.
#
# How it works:
#   Doom renders each 320x200 frame as 8-bit palette indices into I_VideoBuffer (in DDR)
#   and keeps its 256-colour palette in the global 'colors' (bytes B,G,R,A = BMP format).
#   This script reads both through JTAG, writes them as build/frame.bmp, and repeats.
#   Open build/viewer.html in a browser: it reloads the picture continuously.
#
# Addresses come from sw/build/doom.map. If you rebuild doom.bin, check them again.
# CPU address 0x8000_0000 maps to physical BASE (set by the loader in DDR_BASE).
#
# Can be sourced at the end of load_doom_jtag.tcl, or run on its own (xsdb) while
# Doom is already running, to re-attach the viewer without reloading anything.

if {![info exists REGS]} {
    set REGS 0x40000000
    set BASE 0x10000000
    connect
    targets -set -nocase -filter {name =~ "APU*"}
    memmap -addr $REGS -size 0x1000
}

set SYM_COLORS       0x800b2c48   ;# struct color colors[256]
set SYM_VIDEOBUFFER  0x800b307c   ;# byte *I_VideoBuffer
set W 320
set H 200

proc phys {cpu_addr} {
    global BASE
    return [expr {($cpu_addr - 0x80000000 + $BASE) & 0xFFFFFFFF}]
}

# Fixed BMP headers: 8-bit, 320x200, 256-entry palette, bottom-up rows.
set bmp_hdr [binary format a2issi BM [expr {14 + 40 + 1024 + $W * $H}] 0 0 1078]
append bmp_hdr [binary format iiissiiiiii 40 $W $H 1 8 0 [expr {$W * $H}] 2835 2835 256 0]

proc read_raw {addr bytes fname} {
    mrd -bin -file $fname $addr [expr {$bytes / 4}]
    set f [open $fname rb]; set d [read $f]; close $f
    return $d
}

puts "Viewer running. Open build\\viewer.html in your browser. Ctrl-C here to stop."
puts "Controls are the board buttons: BTN0/BTN1 turn, BTN2 forward, BTN3 fire, SW0 use, flip SW1 = Enter."

set n 0
set t0 [clock milliseconds]
while {1} {
    set st [mrd -value [expr {$REGS + 0x10}]]
    if {$st & 2} { puts [format "CPU TRAP at pc 0x%08x" [mrd -value [expr {$REGS + 0x20}]]]; break }
    if {$st & 1} { puts [format "Program exited, code %d" [mrd -value [expr {$REGS + 0x14}]]]; break }

    # Show Doom's console text (startup messages, errors).
    set con ""
    for {set i 0} {$i < 512} {incr i} {
        set c [mrd -value [expr {$REGS + 0x0C}]]
        if {!($c & 0x100)} break
        append con [format %c [expr {$c & 0xFF}]]
    }
    if {$con ne ""} { puts -nonewline $con; flush stdout }

    set vb [mrd -value [phys $SYM_VIDEOBUFFER]]
    if {$vb == 0} { puts "waiting for Doom to set up its video buffer..."; after 1000; continue }

    set pal [read_raw [phys $SYM_COLORS] 1024 build/pal.raw]
    set pix [read_raw [phys $vb] [expr {$W * $H}] build/fb.raw]

    set out $bmp_hdr
    append out $pal
    for {set y [expr {$H - 1}]} {$y >= 0} {incr y -1} {
        append out [string range $pix [expr {$y * $W}] [expr {$y * $W + $W - 1}]]
    }
    set f [open build/frame_tmp.bmp wb]; fconfigure $f -translation binary
    puts -nonewline $f $out; close $f
    file rename -force build/frame_tmp.bmp build/frame.bmp

    incr n
    if {$n % 20 == 0} {
        set dt [expr {([clock milliseconds] - $t0) / 1000.0}]
        puts [format "\[view\] %d frames shown, %.1f fps on laptop, Doom frames=%d, pc=0x%08x" \
            $n [expr {$n / $dt}] [mrd -value [expr {$REGS + 0x24}]] [mrd -value [expr {$REGS + 0x1C}]]]
    }
}
