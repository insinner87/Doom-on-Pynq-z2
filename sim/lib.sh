#!/usr/bin/env bash
# lib.sh - helper functions shared by the sim/run_*.sh scripts.
#
#   compile_tb <out.vvp> <defines...> -- <verilog files...>
#   run_prog   <vvp> <hexfile> <tracefile|-> [extra plusargs]  -> prints result line
#   iss_trace  <hexfile> <tracefile> [extra RvSim args]
#   compare    <rtl.log> <iss.log> <label>                     -> PASS/FAIL line
#
# Every check prints exactly one line starting with PASS or FAIL; run_all.sh
# counts them.
source "$(dirname "${BASH_SOURCE[0]}")/../tools/env.sh"

SIM="$RV_ROOT/sim"
RTL="$RV_ROOT/rtl"
WORK="$SIM/work"
mkdir -p "$WORK"

# Core RTL shared by every SoC.
CORE_SRCS="$RTL/rv32_regfile.v $RTL/rv32_alu.v $RTL/rv32_imm_gen.v $RTL/rv32_decoder.v \
$RTL/rv32_branch_unit.v $RTL/rv32_store_align.v $RTL/rv32_load_align.v $RTL/rv32_muldiv.v \
$RTL/rv32_mmio.v $RTL/rv32_ram_async.v $RTL/rv32_ram_sdp.v"

compile_tb() {
    local out="$1"; shift
    local defs=()
    while [ "$1" != "--" ]; do defs+=("$1"); shift; done
    shift
    "$IVERILOG" -g2012 -Wall -Wno-timescale -Wno-implicit-dimensions -I "$RTL" "${defs[@]}" -o "$out" "$@" 2>&1 \
        | grep -v -E "warning: .*(sorry|@\* is sensitive to all|inherit timescale|Port .* has no connection)" || true
    [ -f "$out" ]
}

# Prints the testbench's result line (EXIT/TRAP/TIMEOUT).
run_prog() {
    local vvp="$1" hex="$2" trace="$3"; shift 3
    local targ=""
    [ "$trace" != "-" ] && targ="+trace=$trace"
    local r
    r=$("$VVP" -n "$vvp" +hex="$hex" $targ "$@" | grep -E "^(EXIT|TRAP|TIMEOUT|ERROR)" | tail -1)
    # A freshly written file is occasionally locked for a moment on Windows
    # (virus scanner); the testbench reports that as ERROR - retry once.
    if [[ "$r" == ERROR* ]]; then
        sleep 1
        r=$("$VVP" -n "$vvp" +hex="$hex" $targ "$@" | grep -E "^(EXIT|TRAP|TIMEOUT|ERROR)" | tail -1)
    fi
    echo "$r"
}

iss_trace() {
    local hex="$1" trace="$2"; shift 2
    rv_java RvSim -quiet -max 50000000 -ram "$hex" -trace "$trace" "$@" 2>/dev/null
}

compare() {
    local a="$1" b="$2" label="$3"
    if cmp -s "$a" "$b"; then
        echo "PASS  $label: commit logs identical ($(wc -l < "$a") instructions)"
    else
        echo "FAIL  $label: commit logs differ; first difference:"
        diff "$a" "$b" | head -6
        return 1
    fi
}

# Checks a result line: expect "EXIT 0".
expect_exit0() {
    local line="$1" label="$2"
    if [[ "$line" == "EXIT 0 "* ]]; then echo "PASS  $label: $line"
    else echo "FAIL  $label: $line"; return 1; fi
}
