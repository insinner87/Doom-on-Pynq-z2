#!/usr/bin/env bash
# run_m6.sh - milestone 6: framebuffer -> HDMI (TMDS) output, keyboard input.
#
# Runs sw/c/fbtest.c on soc_ddr with the pixel clock enabled (+video):
#   * the program draws a test picture and loads a palette
#   * the testbench TMDS-encodes the video output (same encoder as dvi_out.v),
#     decodes the 10-bit symbols back, and compares every visible pixel of
#     two complete 640x480 frames with palette[framebuffer] computed directly
#     from the RAM contents (also checks blanking, hsync and vsync)
#   * the testbench pushes key events through the AXI-Lite KEY register the
#     way the ARM loader does; the program must print them back
#   * the decoded HDMI frame is saved as an image, and the framebuffer dump
#     is compared with the reference ISS's picture of the same program
#
# Run from Git Bash:  ./sim/run_m6.sh
source "$(dirname "$0")/lib.sh"
B="$RV_ROOT/sw/build"
OUTD="$WORK/m6"
mkdir -p "$OUTD"
rm -f "$OUTD"/*
fail=0

DDR_SRCS="$SIM/tb_ddr.v $SIM/axi_mem_model.v $RTL/soc_ddr.v $RTL/rv32_core_pipe.v \
$RTL/rv32_icache.v $RTL/rv32_dcache.v $RTL/rv32_axi_bridge.v $RTL/rv32_video.v \
$RTL/video_timing.v $RTL/tmds_encoder.v $RTL/axil_regs.v $RTL/rv32_fifo.v $CORE_SRCS"
compile_tb "$WORK/ddr.vvp" -- $DDR_SRCS || exit 1

# key 13 (Enter) down/up and 173 (up arrow) down, pushed after frame 1
printf "1 13 1\n1 13 0\n1 173 1\n" > "$OUTD/keys.txt"

"$VVP" -n "$WORK/ddr.vvp" +hex="$B/fbtest.hex" +video +frames="$OUTD" \
    +keys="$OUTD/keys.txt" +max=20000000 > "$OUTD/console.txt" 2>&1
grep -v "Not enough words" "$OUTD/console.txt" | sed 's/^/      /'

if grep -q "^VIDEO PASS" "$OUTD/console.txt"; then
    echo "PASS  HDMI/TMDS output: $(grep '^VIDEO PASS' "$OUTD/console.txt")"
else
    echo "FAIL  HDMI/TMDS output check"; fail=1
fi
if grep -q "^key 13 down" "$OUTD/console.txt" && grep -q "^key 13 up" "$OUTD/console.txt" \
   && grep -q "^key 173 down" "$OUTD/console.txt"; then
    echo "PASS  keyboard path: ARM AXI-Lite KEY -> FIFO -> CPU IO_KEY (3 events echoed)"
else
    echo "FAIL  keyboard events not echoed"; fail=1
fi

# Framebuffer picture vs reference ISS picture of the same program
rv_java RvSim -quiet -bin "$B/fbtest.bin@0x80000000" -frames "$OUTD/iss" -lastframes 1 2>/dev/null
if rv_java ImgConv cmp "$OUTD/fb_00001.ppm" "$OUTD/iss/frame_00001.png" > "$OUTD/cmp.txt"; then
    echo "PASS  RTL framebuffer identical to ISS picture ($(cat "$OUTD/cmp.txt"))"
else
    echo "FAIL  RTL framebuffer differs from ISS: $(cat "$OUTD/cmp.txt")"; fail=1
fi
rv_java ImgConv "$OUTD" && echo "      images: $OUTD/*.png"
exit $fail
