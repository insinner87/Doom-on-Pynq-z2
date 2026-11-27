#!/usr/bin/env bash
# run_m1.sh - milestone 1 (+2): single-cycle core.
#
# 1. compiles tb_soc.v with soc_single (single-cycle core)
# 2. runs isa_test (self-checking, every RV32I/M instruction) and expects EXIT 0
# 3. diffs its commit log against the reference simulator (tools/RvSim.java)
# 4. runs the milestone 2 programs (blink_sim, arith) the same way
#
# Run from Git Bash:  ./sim/run_m1.sh     (build software first: ./sw/build.sh)
source "$(dirname "$0")/lib.sh"
B="$RV_ROOT/sw/build"
fail=0

compile_tb "$WORK/single.vvp" -- "$SIM/tb_soc.v" "$RTL/soc_single.v" "$RTL/rv32_core_single.v" $CORE_SRCS || exit 1

for p in isa_test blink_sim arith; do
    [ -f "$B/$p.hex" ] || { echo "SKIP  $p (not built)"; continue; }
    r=$(run_prog "$WORK/single.vvp" "$B/$p.hex" "$WORK/$p.single.log" +quiet)
    expect_exit0 "$r" "single-cycle $p" || fail=1
    iss_trace "$B/$p.hex" "$WORK/$p.iss.log"
    compare "$WORK/$p.single.log" "$WORK/$p.iss.log" "single-cycle vs ISS, $p" || fail=1
done
exit $fail
