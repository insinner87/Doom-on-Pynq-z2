#!/usr/bin/env bash
# run_all.sh - build the software and run every simulation check (milestones 1-6).
#
# Usage (Git Bash, from the project root):   ./sim/run_all.sh
# Takes roughly 30-60 minutes (Icarus Verilog is slow on the DDR system).
# The Doom-on-RTL run (milestone 7) takes hours and is separate: sim/run_doom_rtl.sh
#
# Prints a summary of all PASS/FAIL lines at the end; exit status 0 = all passed.
cd "$(dirname "$0")/.." || exit 1
LOG=sim/work/run_all.log
mkdir -p sim/work
: > "$LOG"

step() { echo "=== $*" | tee -a "$LOG"; "$@" 2>&1 | tee -a "$LOG"; }

step ./sw/build.sh
step ./sim/run_m1.sh
step ./sim/run_m3.sh 40
step ./sim/run_mutation.sh
step ./sim/run_m5.sh 10
step ./sim/run_m6.sh

echo
echo "================ SUMMARY ================"
grep -E "^(PASS|FAIL)" "$LOG"
npass=$(grep -c "^PASS" "$LOG"); nfail=$(grep -c "^FAIL" "$LOG")
echo "$npass passed, $nfail failed"
[ "$nfail" -eq 0 ]
