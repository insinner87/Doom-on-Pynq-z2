// RandGen.java - random RV32IM test-program generator.
//
// PURPOSE
//   Writes an assembly program (to stdout) made of thousands of random
//   instructions, built to provoke pipeline hazards: most source registers are
//   ones written in the last few instructions (forwarding from every stage),
//   loads are often followed immediately by a use (load-use stall), stores are
//   followed by loads of the same word (RAM read/write collision), and there
//   are taken/not-taken forward branches, jumps, counted backward loops and
//   multiply/divide operations with random (including zero) operands.
//   The program does not check itself: correctness is established by running
//   it on the RTL and on tools/RvSim.java and requiring identical commit logs.
//
// USAGE
//   java RandGen <seed> [instructions]  > rand.S
//
// REGISTER CONVENTIONS INSIDE THE GENERATED PROGRAM
//   x10  base address of a 256-byte random data area (never overwritten)
//   x31  loop counter for counted loops (only written by loop code)
//   others: random

import java.util.*;

public class RandGen {
    static Random rnd;
    static StringBuilder out = new StringBuilder();
    static int[] recent = new int[4];        // recently written registers
    static int recentPos;

    static int pickRd() {
        int r;
        do { r = rnd.nextInt(32); } while (r == 10 || r == 31);
        recent[recentPos++ & 3] = r;
        return r;
    }

    // 70% of the time use a recently written register to create dependencies.
    static int pickRs() {
        if (rnd.nextInt(10) < 7) return recent[rnd.nextInt(4)];
        return rnd.nextInt(32);
    }

    static String x(int r) { return "x" + r; }
    static void emit(String s) { out.append("    ").append(s).append('\n'); }

    static int randImm12() {
        switch (rnd.nextInt(4)) {
            case 0: return rnd.nextInt(4096) - 2048;
            case 1: return rnd.nextInt(32);
            case 2: return -1 - rnd.nextInt(4);
            default: return rnd.nextBoolean() ? 2047 : -2048;
        }
    }

    static long randVal() {
        switch (rnd.nextInt(5)) {
            case 0: return rnd.nextInt() & 0xFFFFFFFFL;
            case 1: return rnd.nextInt(16);
            case 2: return 0xFFFFFFFFL - rnd.nextInt(4);
            case 3: return 0x80000000L + rnd.nextInt(3) - 1;
            default: return (rnd.nextInt(256) - 128) & 0xFFFFFFFFL;
        }
    }

    static final String[] RR = { "add", "sub", "sll", "slt", "sltu", "xor", "srl", "sra", "or", "and",
                                 "mul", "mulh", "mulhsu", "mulhu", "div", "divu", "rem", "remu" };
    static final String[] RI = { "addi", "slti", "sltiu", "xori", "ori", "andi" };
    static final String[] SH = { "slli", "srli", "srai" };
    static final String[] LD = { "lb", "lh", "lw", "lbu", "lhu" };
    static final String[] ST = { "sb", "sh", "sw" };
    static final String[] BR = { "beq", "bne", "blt", "bge", "bltu", "bgeu" };

    static int memOff(String op) {
        int size = op.endsWith("w") ? 4 : (op.startsWith("lh") || op.equals("sh")) ? 2 : 1;
        return rnd.nextInt(256 / size) * size;
    }

    // One straight-line instruction (no control flow).
    static void simple() {
        int k = rnd.nextInt(100);
        if (k < 35) {
            String op = RR[rnd.nextInt(RR.length)];
            int a = pickRs(), b = pickRs();
            emit(op + " " + x(pickRd()) + ", " + x(a) + ", " + x(b));
        } else if (k < 50) {
            int a = pickRs();
            emit(RI[rnd.nextInt(RI.length)] + " " + x(pickRd()) + ", " + x(a) + ", " + randImm12());
        } else if (k < 57) {
            int a = pickRs();
            emit(SH[rnd.nextInt(SH.length)] + " " + x(pickRd()) + ", " + x(a) + ", " + rnd.nextInt(32));
        } else if (k < 60) {
            emit("lui " + x(pickRd()) + ", " + rnd.nextInt(1 << 20));
        } else if (k < 62) {
            emit("auipc " + x(pickRd()) + ", " + rnd.nextInt(1 << 20));
        } else if (k < 78) {
            String op = LD[rnd.nextInt(LD.length)];
            emit(op + " " + x(pickRd()) + ", " + memOff(op) + "(x10)");
            if (rnd.nextBoolean()) {                     // immediate use: load-use stall
                int a = recent[(recentPos - 1) & 3];
                emit("add " + x(pickRd()) + ", " + x(a) + ", " + x(pickRs()));
            }
        } else if (k < 92) {
            String op = ST[rnd.nextInt(ST.length)];
            int off = memOff(op);
            emit(op + " " + x(pickRs()) + ", " + off + "(x10)");
            if (rnd.nextBoolean()) {                     // load the same word right away
                String l = LD[rnd.nextInt(LD.length)];
                emit(l + " " + x(pickRd()) + ", " + ((off & ~3) + (l.endsWith("w") ? 0 : 0)) + "(x10)");
            }
        } else {
            emit("nop");
        }
    }

    public static void main(String[] args) {
        long seed = Long.parseLong(args[0]);
        int n = args.length > 1 ? Integer.parseInt(args[1]) : 1500;
        rnd = new Random(seed * 7919 + 17);

        out.append("/* Random test program, seed ").append(seed)
           .append(", generated by tools/RandGen.java. Do not edit. */\n");
        out.append("    .section .text.start, \"ax\"\n    .globl _start\n_start:\n");
        emit("la x10, rdata");
        for (int r = 1; r < 32; r++) if (r != 10) emit("li " + x(r) + ", " + randVal());
        for (int i = 0; i < 4; i++) recent[i] = 1 + rnd.nextInt(9);

        int label = 0;
        int i = 0;
        while (i < n) {
            int k = rnd.nextInt(100);
            if (k < 8) {                                  // forward branch over 0-3 instructions
                String op = BR[rnd.nextInt(BR.length)];
                int a = pickRs(), b = rnd.nextInt(4) == 0 ? a : pickRs();
                emit(op + " " + x(a) + ", " + x(b) + ", L" + label);
                int skip = rnd.nextInt(4);
                for (int j = 0; j < skip; j++) simple();
                out.append("L").append(label++).append(":\n");
                i += skip + 1;
            } else if (k < 10) {                          // jal forward, link used soon
                emit("jal " + x(pickRd()) + ", L" + label);
                simple();
                out.append("L").append(label++).append(":\n");
                i += 2;
            } else if (k < 12) {                          // jalr through a computed address
                int r;
                do { r = pickRd(); } while (r == 0);      // la x0 would jump to address 0
                emit("la " + x(r) + ", L" + label);
                emit("jalr " + x(pickRd()) + ", " + rnd.nextInt(2) + "(" + x(r) + ")");
                simple();
                out.append("L").append(label++).append(":\n");
                i += 3;
            } else if (k < 14) {                          // counted loop
                int iters = 1 + rnd.nextInt(5);
                emit("li x31, " + iters);
                out.append("L").append(label).append(":\n");
                int body = 1 + rnd.nextInt(6);
                for (int j = 0; j < body; j++) simple();
                emit("addi x31, x31, -1");
                emit("bnez x31, L" + label++);
                i += body * iters;
            } else {
                simple();
                i++;
            }
        }
        emit("li t0, 0x20000008");
        emit("sw zero, 0(t0)");
        out.append("1:  j 1b\n");
        out.append("    .section .data\n    .align 4\nrdata:\n");
        for (int w = 0; w < 64; w++) out.append("    .word ").append(rnd.nextInt() & 0xFFFFFFFFL).append('\n');
        System.out.print(out);
    }
}
