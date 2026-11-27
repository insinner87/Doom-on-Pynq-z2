#!/usr/bin/env bash
# run_m3.sh - milestones 3 and 4: five-stage pipeline with RV32M.
#
# 1. compiles tb_soc.v with -DPIPE (soc_bram = pipelined core)
# 2. runs every test program and expects EXIT 0
# 3. diffs each commit log against the single-cycle core's AND the ISS's.
#    Identical logs mean the pipeline retired the same instructions with the
#    same register and memory results, in the same order - the definition of
#    "matches the single-cycle results".
# 4. random programs (tools/RandGen.java) stress forwarding, load-use and
#    branch flushing far more densely than hand-written tests.
#
# Run from Git Bash:  ./sim/run_m3.sh [number-of-random-programs]
source "$(dirname "$0")/lib.sh"
B="$RV_ROOT/sw/build"
NRAND="${1:-20}"
fail=0

compile_tb "$WORK/single.vvp" -- "$SIM/tb_soc.v" "$RTL/soc_single.v" "$RTL/rv32_core_single.v" $CORE_SRCS || exit 1
compile_tb "$WORK/pipe.vvp" -DPIPE -- "$SIM/tb_soc.v" "$RTL/soc_bram.v" "$RTL/rv32_core_pipe.v" $CORE_SRCS || exit 1

check_prog() {   # hexfile label
    local hex="$1" p="$2"
    local rs rp
    rs=$(run_prog "$WORK/single.vvp" "$hex" "$WORK/$p.single.log" +quiet)
    rp=$(run_prog "$WORK/pipe.vvp"   "$hex" "$WORK/$p.pipe.log" +quiet)
    iss_trace "$hex" "$WORK/$p.iss.log"
    expect_exit0 "$rp" "pipeline $p" || fail=1
    compare "$WORK/$p.pipe.log" "$WORK/$p.single.log" "pipeline vs single-cycle, $p" || fail=1
    compare "$WORK/$p.pipe.log" "$WORK/$p.iss.log"    "pipeline vs ISS, $p" || fail=1
    echo "      cycles: single-cycle ${rs#*cycles=}  |  pipeline ${rp#*cycles=}"
}

for p in ${DIRECTED-isa_test blink_sim arith}; do
    [ -f "$B/$p.hex" ] || { echo "SKIP  $p (not built)"; continue; }
    check_prog "$B/$p.hex" "$p"
done

# Random programs
if [ "$NRAND" -gt 0 ]; then
    nok=0
    for i in $(seq 1 "$NRAND"); do
        rv_java RandGen "$i" > "$B/rand_$i.S" || { echo "FAIL  RandGen"; exit 1; }
        "$RV_ROOT/sw/build.sh" "rand_$i" > /dev/null || { echo "FAIL  build rand_$i"; fail=1; continue; }
        out=$(check_prog "$B/rand_$i.hex" "rand_$i")
        if echo "$out" | grep -q "^FAIL"; then
            echo "$out" | grep -A6 "^FAIL"; fail=1
        else
            nok=$((nok + 1))
        fi
    done
    if [ "$nok" -eq "$NRAND" ]; then
        echo "PASS  random programs: $nok/$NRAND identical on pipeline, single-cycle and ISS"
    else
        echo "FAIL  random programs: only $nok/$NRAND passed"
    fi
fi
exit $fail
