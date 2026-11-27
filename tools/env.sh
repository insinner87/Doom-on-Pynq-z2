#!/usr/bin/env bash
# env.sh - shared tool locations for every build/simulation script in this project.
#
# Source it from other scripts:   source "$(dirname "$0")/../tools/env.sh"
# Every path can be overridden by setting the variable before sourcing,
# e.g.  RV_PREFIX=/opt/riscv/bin/riscv32-unknown-elf- ./sw/build.sh
#
# Why these particular tools:
#   * RISC-V GCC: the PlatformIO ESP32-C3 toolchain (GCC 8.4) is already installed on
#     this machine. It is a normal riscv32 bare-metal GCC; we only use it with
#     -march=rv32im -mabi=ilp32 and link explicitly against its *rv32i* newlib
#     multilib so that no compressed (RVC) or ESP-specific instructions sneak in.
#   * Icarus Verilog for RTL simulation.
#   * Java (JDK 21) for the reference instruction-set simulator and small tools.

# Project root = parent of this tools/ directory.
RV_ROOT="${RV_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"

# --- RISC-V cross compiler ----------------------------------------------------
RV_TC="${RV_TC:-/c/Users/legen/.platformio/packages/toolchain-riscv32-esp}"
RV_PREFIX="${RV_PREFIX:-$RV_TC/bin/riscv32-esp-elf-}"
RV_CC="${RV_PREFIX}gcc"
RV_OBJCOPY="${RV_PREFIX}objcopy"
RV_OBJDUMP="${RV_PREFIX}objdump"
RV_SIZE="${RV_PREFIX}size"
# Plain RV32I multilib (no compressed instructions) of newlib and libgcc.
RV_LIBC_DIR="${RV_LIBC_DIR:-$RV_TC/riscv32-esp-elf/lib/rv32i/ilp32}"
RV_LIBGCC_DIR="${RV_LIBGCC_DIR:-$RV_TC/lib/gcc/riscv32-esp-elf/8.4.0/rv32i/ilp32}"
RV_ARCH="-march=rv32im -mabi=ilp32"

# --- Java ---------------------------------------------------------------------
JDK_BIN="${JDK_BIN:-/c/Program Files/jdk/jdk/jdk-21_windows-x64_bin/jdk-21.0.2/bin}"
JAVA="${JAVA:-$JDK_BIN/java}"
JAVAC="${JAVAC:-$JDK_BIN/javac}"

# --- Icarus Verilog -------------------------------------------------------------
IVERILOG="${IVERILOG:-iverilog}"
VVP="${VVP:-vvp}"

# Compile the Java tools on demand (into tools/classes) and run one of them.
#   rv_java RvSim args...
rv_java() {
    local cls="$1"; shift
    local out="$RV_ROOT/tools/classes"
    if [ ! -f "$out/$cls.class" ] || [ "$RV_ROOT/tools/$cls.java" -nt "$out/$cls.class" ]; then
        mkdir -p "$out"
        "$JAVAC" -nowarn -d "$out" "$RV_ROOT/tools/$cls.java" || return 1
    fi
    "$JAVA" -Xmx2g -cp "$out" "$cls" "$@"
}

# Convert a raw binary into a hex file with one little-endian 32-bit word per
# line, the format $readmemh expects for a [31:0] memory array.
#   bin2hex in.bin out.hex
bin2hex() {
    local in="$1" out="$2" sz pad
    sz=$(stat -c %s "$in")
    pad=$(( (4 - sz % 4) % 4 ))
    { cat "$in"; head -c "$pad" /dev/zero; } | od -An -v -tx4 -w4 | tr -d ' ' > "$out"
}

# --- Vivado (bitstreams) ----------------------------------------------------------
# Batch builds:  cmd //c "$VIVADO_WIN -mode batch -source vivado\build_blink.tcl"
VIVADO_WIN="${VIVADO_WIN:-D:\Vivado\Vivado\2023.1\bin\vivado.bat}"
