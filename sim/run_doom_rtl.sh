#!/usr/bin/env bash
# run_doom_rtl.sh - milestone 7 in simulation: Doom on the Verilog SoC.
#
# Runs the real doom.bin with the real freedoom1.wad on soc_ddr (pipelined
# core + caches + AXI + DDR model) in Icarus Verilog - no ISS involved. Every
# frame Doom presents is dumped from the RTL framebuffer RAM and converted to
# PNG. Console output goes to sim/work/doom_rtl/console.txt.
#
# Usage:  ./sim/run_doom_rtl.sh [frames] ["doom args"]
#   default: 6 frames, "-warp 1 1" (start in E1M1 so 3D rendering is shown),
#   with the up-arrow key pressed from frame 2 to frame 5.
# Prerequisites: ./sw/doom/build_doom.sh, third_party/freedoom/freedoom1.wad
#
# TIME: ~70 million instructions before the first 3D frame; Icarus runs the
# SoC at ~13-20k cycles/s; the first frame came at 148 M cycles, about 2.5 hours.
source "$(dirname "$0")/lib.sh"
FRAMES="${1:-6}"
ARGS="${2:--warp 1 1}"
OUTD="$WORK/doom_rtl"
WAD="$RV_ROOT/third_party/freedoom/freedoom1.wad"
mkdir -p "$OUTD"

DDR_SRCS="$SIM/tb_ddr.v $SIM/axi_mem_model.v $RTL/soc_ddr.v $RTL/rv32_core_pipe.v \
$RTL/rv32_icache.v $RTL/rv32_dcache.v $RTL/rv32_axi_bridge.v $RTL/rv32_video.v \
$RTL/video_timing.v $RTL/tmds_encoder.v $RTL/axil_regs.v $RTL/rv32_fifo.v $CORE_SRCS"
compile_tb "$WORK/ddr_doom.vvp" -- $DDR_SRCS || exit 1

if [ -f "$WORK/freedoom1.hex" ]; then
    rv_java MkBoot "$WAD" "-iwad freedoom1.wad $ARGS" "$OUTD/boot.hex"
else
    rv_java MkBoot "$WAD" "-iwad freedoom1.wad $ARGS" "$OUTD/boot.hex" "$WORK/freedoom1.hex"
fi
printf "2 173 1\n5 173 0\n" > "$OUTD/keys.txt"

"$VVP" -n "$WORK/ddr_doom.vvp" +hex="$RV_ROOT/sw/build/doom.hex" +wad="$WORK/freedoom1.hex" \
    +boot="$OUTD/boot.hex" +frames="$OUTD" +lastframes="$FRAMES" +keys="$OUTD/keys.txt" \
    +max=600000000 2>&1 | grep -v "Not enough words" | tee "$OUTD/console.txt"
rv_java ImgConv "$OUTD"
echo "frames: $OUTD/fb_*.png"
