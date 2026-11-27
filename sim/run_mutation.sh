#!/usr/bin/env bash
# run_mutation.sh - checks that the tests actually detect bugs.
#
# Each mutation deliberately breaks one piece of the pipeline (forwarding,
# load-use stall, branch flush, a byte-enable, the divider...). The mutated
# core is then run on isa_test and a random program. A mutation is "killed"
# if the run does not end with EXIT 0 or its commit log differs from the ISS.
# Every mutation must be killed; a surviving mutation means a test gap.
#
# Run from Git Bash:  ./sim/run_mutation.sh   (needs ./sim/run_m3.sh run once
#                                              for rand_3 to exist)
source "$(dirname "$0")/lib.sh"
B="$RV_ROOT/sw/build"
fail=0

[ -f "$B/rand_3.hex" ] || { rv_java RandGen 3 > "$B/rand_3.S"; "$RV_ROOT/sw/build.sh" rand_3 >/dev/null; }
iss_trace "$B/rand_3.hex" "$WORK/rand_3.iss.log"

mutate() {   # file  sed-expression  description
    local file="$1" expr="$2" desc="$3"
    local base; base=$(basename "$file")
    sed "$expr" "$RTL/$file" > "$WORK/mut_$base"
    if cmp -s "$WORK/mut_$base" "$RTL/$file"; then echo "ERROR mutation not applied: $desc"; fail=1; return; fi
    local srcs; srcs=$(echo "$CORE_SRCS $RTL/soc_bram.v $RTL/rv32_core_pipe.v" | sed "s#$RTL/$base#$WORK/mut_$base#")
    compile_tb "$WORK/mut.vvp" -DPIPE -- "$SIM/tb_soc.v" $srcs || { echo "ERROR compile: $desc"; fail=1; return; }
    local r1 r2 killed=""
    r1=$(run_prog "$WORK/mut.vvp" "$B/isa_test.hex" - +quiet +max=200000)
    [[ "$r1" == "EXIT 0 "* ]] || killed="isa_test: ${r1%% cycles*}"
    if [ -z "$killed" ]; then
        run_prog "$WORK/mut.vvp" "$B/rand_3.hex" "$WORK/mut.log" +quiet +max=200000 > /dev/null
        cmp -s "$WORK/mut.log" "$WORK/rand_3.iss.log" || killed="random program commit log differs"
    fi
    if [ -n "$killed" ]; then echo "PASS  mutation killed: $desc  ($killed)"
    else echo "FAIL  mutation SURVIVED: $desc"; fail=1; fi
}

mutate rv32_core_pipe.v "s/wire fwd_a_m = m_valid/wire fwd_a_m = 1'b0 \&\& m_valid/" "no MEM->EX forwarding (operand A)"
mutate rv32_core_pipe.v "s/wire fwd_b_w = wb_we/wire fwd_b_w = 1'b0 \&\& wb_we/"     "no WB->EX forwarding (operand B)"
mutate rv32_core_pipe.v "s/assign stall_lu = d_valid/assign stall_lu = 1'b0 \&\& d_valid/" "no load-use stall"
mutate rv32_core_pipe.v "s/ex_valid     <= d_valid \&\& !stall_lu \&\& !ex_redirect;/ex_valid     <= d_valid \&\& !stall_lu;/" "no branch flush"
mutate rv32_core_pipe.v "s/(m_rd != 5'd0) \&\& (m_rd == ex_rs1)/(m_rd == ex_rs1)/" "forwarding from x0"
mutate rv32_regfile.v   "s/wire fwd1 = BYPASS \&\& we/wire fwd1 = 1'b0 \&\& we/"      "no register-file write bypass"
mutate rv32_store_align.v "s/be       = addr_lo\[1\] ? 4'b1100 : 4'b0011;/be       = 4'b0011;/" "SH always writes low half"
mutate rv32_load_align.v  "s/3'b100:  data = {24'd0, shifted\[7:0\]};/3'b100:  data = {{24{shifted[7]}}, shifted[7:0]};/" "LBU sign-extends"
mutate rv32_muldiv.v    "s/result_q <= neg_r ? -rem\[31:0\] : rem\[31:0\];/result_q <= rem[31:0];/" "REM ignores sign"
mutate rv32_muldiv.v    "s/wire same_ops = prod_valid \&\& (a == last_a) \&\& (b == last_b) \&\&/wire same_ops = prod_valid \&\& (a == last_a) \&\&/" "multiply reuse ignores operand b"
mutate rv32_alu.v       "s/\`ALU_SLTU: y = {31'd0, a < b};/\`ALU_SLTU: y = {31'd0, \$signed(a) < \$signed(b)};/" "SLTU compares signed"
rm -f "$WORK"/mut_* "$WORK/mut.vvp" "$WORK/mut.log"
exit $fail
