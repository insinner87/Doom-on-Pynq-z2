#!/usr/bin/env bash
# run_m5.sh - milestone 5: program and data in DDR through caches + AXI.
#
# Builds tb_ddr.v around soc_ddr (pipelined core, I-cache, D-cache, AXI
# bridge) with the AXI DDR model, twice:
#   normal caches (16 KiB I$, 32 KiB D$) - the configuration for the board
#   tiny caches   (8 lines = 256 B each) - nearly every access misses, so
#                 refills, dirty write-backs and AXI handshakes are hammered
# Every program runs from DDR at 0x8000_0000 and its commit log must be
# identical to the reference ISS running the same binary.
#
# Run from Git Bash:  ./sim/run_m5.sh [number-of-random-programs]
source "$(dirname "$0")/lib.sh"
B="$RV_ROOT/sw/build"
NRAND="${1:-10}"
fail=0

DDR_SRCS="$SIM/tb_ddr.v $SIM/axi_mem_model.v $RTL/soc_ddr.v $RTL/rv32_core_pipe.v \
$RTL/rv32_icache.v $RTL/rv32_dcache.v $RTL/rv32_axi_bridge.v $RTL/rv32_video.v \
$RTL/video_timing.v $RTL/tmds_encoder.v $RTL/axil_regs.v $RTL/rv32_fifo.v $CORE_SRCS"

compile_tb "$WORK/ddr.vvp" -- $DDR_SRCS || exit 1
compile_tb "$WORK/ddr_tiny.vvp" -DIC_LINES=8 -DDC_LINES=8 -- $DDR_SRCS || exit 1

check_ddr() {   # vvp-label vvp program
    local tag="$1" vvp="$2" p="$3"
    local r
    r=$(run_prog "$vvp" "$B/$p.hex" "$WORK/$p.$tag.log" +quiet)
    [ -f "$WORK/$p.ddr_iss.log" ] || \
        rv_java RvSim -quiet -max 50000000 -bin "$B/$p.bin@0x80000000" -trace "$WORK/$p.ddr_iss.log" 2>/dev/null
    expect_exit0 "$r" "$tag $p" || fail=1
    compare "$WORK/$p.$tag.log" "$WORK/$p.ddr_iss.log" "$tag vs ISS, $p" || fail=1
}

for p in ${DIRECTED-isa_test_ddr arith_ddr memtest}; do
    rm -f "$WORK/$p.ddr_iss.log"
    check_ddr ddr      "$WORK/ddr.vvp"      "$p"
    check_ddr ddr_tiny "$WORK/ddr_tiny.vvp" "$p"
done

nok=0
for i in $(seq 1 "$NRAND"); do
    [ -f "$B/rand_$i.S" ] || rv_java RandGen "$i" > "$B/rand_$i.S"
    "$RV_ROOT/sw/build.sh" "rand_${i}_ddr" > /dev/null || { fail=1; continue; }
    rm -f "$WORK/rand_${i}_ddr.ddr_iss.log"
    out=$(check_ddr ddr_tiny "$WORK/ddr_tiny.vvp" "rand_${i}_ddr")
    if echo "$out" | grep -q "^FAIL"; then echo "$out"; fail=1; else nok=$((nok + 1)); fi
done
[ "$NRAND" -gt 0 ] && {
    if [ "$nok" -eq "$NRAND" ]; then echo "PASS  random programs from DDR (tiny caches): $nok/$NRAND identical to ISS"
    else echo "FAIL  random programs from DDR: $nok/$NRAND"; fi
}
exit $fail
