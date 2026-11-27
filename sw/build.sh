#!/usr/bin/env bash
# build.sh - build all bare-metal test programs (milestones 1-6).
#
# Usage (from Git Bash):   ./sw/build.sh            # build everything
#                          ./sw/build.sh isa_test   # build one program
#
# For each program P this produces, in sw/build/:
#   P.elf   linked executable
#   P.bin   raw memory image (objcopy -O binary)
#   P.hex   same image, one 32-bit little-endian word per line, for $readmemh
#   P.lst   disassembly listing (useful when reading simulation traces)
#
# Programs that run from on-chip RAM use sw/common/link_ram.ld (address 0);
# programs that run from DDR (milestone 5/6) use sw/common/link_ddr.ld
# (address 0x8000_0000).
#
# Compiler flags:
#   -march=rv32im -mabi=ilp32   our core: base integer + multiply/divide, no FPU,
#                               no compressed instructions
#   -nostdlib -nostartfiles     we provide crt0.S and a tiny library (bare.c)
#   libgcc from the rv32i multilib supplies helpers such as 64-bit division.
set -e
source "$(dirname "$0")/../tools/env.sh"

SW="$RV_ROOT/sw"
OUT="$SW/build"
mkdir -p "$OUT"

CFLAGS="$RV_ARCH -O2 -g -ffreestanding -fno-builtin -fno-tree-loop-distribute-patterns -Wall -I$SW/common"
LDLIBS="-L$RV_LIBGCC_DIR -lgcc"

finish() {   # name : make bin/hex/lst from the elf and check it
    local n="$1"
    "$RV_OBJCOPY" -O binary "$OUT/$n.elf" "$OUT/$n.bin"
    bin2hex "$OUT/$n.bin" "$OUT/$n.hex"
    "$RV_OBJDUMP" -d -M no-aliases,numeric "$OUT/$n.elf" > "$OUT/$n.lst"
    # Guard: a 16-bit (compressed) instruction would be illegal on our core.
    if "$RV_OBJDUMP" -d "$OUT/$n.elf" | grep -E '^\s+[0-9a-f]+:\s+[0-9a-f]{4}\s+' >/dev/null; then
        echo "ERROR: $n contains compressed instructions"; exit 1
    fi
    printf "  %-14s %7d bytes\n" "$n" "$(stat -c %s "$OUT/$n.bin")"
}

# Assembly program, no C runtime: build_asm name file.S linker-script
build_asm() {
    "$RV_CC" $RV_ARCH -nostdlib -nostartfiles -T "$3" -o "$OUT/$1.elf" "$2" "${@:4}"
    finish "$1"
}

# C program with crt0 + bare.c: build_c name linker-script sources...
build_c() {
    local n="$1" ld="$2"; shift 2
    "$RV_CC" $CFLAGS -nostdlib -nostartfiles -T "$ld" -o "$OUT/$n.elf" \
        "$SW/common/crt0.S" "$SW/common/bare.c" "$@" $LDLIBS
    finish "$n"
}

RAM_LD="$SW/common/link_ram.ld"
DDR_LD="$SW/common/link_ddr.ld"

want() { [ -z "$ONLY" ] || [ "$ONLY" = "$1" ]; }
ONLY="$1"

echo "Building test programs into sw/build:"
# Programs for the on-chip-RAM SoCs (milestones 1-4)
want isa_test     && build_asm isa_test     "$SW/asm/isa_test.S" "$RAM_LD"
want blink_sim    && build_asm blink_sim    "$SW/asm/blink.S"    "$RAM_LD" -DDELAY=20
want blink        && build_asm blink        "$SW/asm/blink.S"    "$RAM_LD" -DDELAY=12500000
want arith        && build_c   arith        "$RAM_LD" "$SW/c/arith.c"
# The same tests linked for the DDR window (milestone 5), plus DDR-only tests
want isa_test_ddr && build_asm isa_test_ddr "$SW/asm/isa_test.S" "$DDR_LD"
want arith_ddr    && build_c   arith_ddr    "$DDR_LD" "$SW/c/arith.c"
want memtest      && build_c   memtest      "$DDR_LD" "$SW/c/memtest.c"
want fbtest       && build_c   fbtest       "$DDR_LD" "$SW/c/fbtest.c"
# Random programs written by tools/RandGen.java (sim/run_m3.sh, run_m5.sh)
for r in "$SW"/build/rand_*.S; do
    [ -e "$r" ] || continue
    n=$(basename "$r" .S)
    want "$n"     && build_asm "$n"     "$r" "$RAM_LD"
    want "${n}_ddr" && build_asm "${n}_ddr" "$r" "$DDR_LD"
done
echo "done."
