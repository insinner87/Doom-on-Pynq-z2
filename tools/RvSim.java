// RvSim.java - reference instruction-set simulator (ISS) for the RV32IM SoC.
//
// PURPOSE
//   This is a *test oracle*, not part of the FPGA design. It executes the same
//   program images as the Verilog SoCs, one instruction at a time, with the
//   same memory map and memory-mapped I/O registers. It is used to:
//     1. produce a "commit log" (one line per retired instruction) that the RTL
//        testbenches also produce, so the two can be diffed instruction by
//        instruction (this is how the single-cycle core, the pipeline and the
//        cached DDR SoC are all checked);
//     2. debug the Doom port quickly (the ISS runs ~100x faster than the RTL
//        simulation), before running Doom on the actual Verilog core.
//   It is deliberately written independently from the RTL (plain Java switch
//   on opcodes) so that a misunderstanding in one is likely to show up as a
//   mismatch against the other.
//
// MEMORY MAP (must match rtl/rv32_defs.vh)
//   0x0000_0000  on-chip RAM (size given by -ramsize, default 64 KiB)
//   0x1000_0000  framebuffer, 320x200 bytes, 8-bit palette indices (write only)
//   0x1001_0000  palette, 256 words 0x00RRGGBB (write only)
//   0x2000_0000  MMIO registers (see rtl/rv32_mmio.v)
//   0x8000_0000  DDR window, 64 MiB
//
// COMMIT LOG FORMAT (identical in sim/*.v testbenches)
//   "pppppppp iiiiiiii[ xN=vvvvvvvv][ Maaaaaaaa=dddddddd/b]"
//   p = pc, i = instruction, xN = destination register written (never x0),
//   M = store: word address, data with unwritten bytes zeroed, byte-enable mask.
//
// USAGE
//   java RvSim [options]
//     -ram file.hex        load word-hex image into on-chip RAM at 0
//     -ramsize N           on-chip RAM size in bytes (default 65536)
//     -bin file@addr       load raw binary at address (e.g. doom.bin@0x80000000)
//     -wad file            load a WAD and the boot-info block (see sw/doom)
//     -args "string"       command line passed to Doom via the boot-info block
//     -pc addr             reset PC (default 0, or 0x80000000 if -bin targets DDR)
//     -trace file          write commit log
//     -max N               stop after N instructions
//     -frames dir          dump a PNG of the framebuffer on every PRESENT write
//     -every N             ... only every Nth frame (default 1)
//     -lastframes N        stop after N frames have been presented
//     -keys spec           key events: "frame:code:down,frame:code:up,..."
//     -mhz F  -cpi C       timer model: time_us = instret*C/F (defaults 50, 1)
//     -quiet               do not echo console output
//   Exit status: the value written to the EXIT register (0 = pass),
//   or 100+ for simulator-detected errors (illegal instruction etc.).

import java.io.*;
import java.nio.file.*;
import java.util.*;
import java.awt.image.BufferedImage;
import javax.imageio.ImageIO;

public class RvSim {
    // ---- memory map ---------------------------------------------------------
    static final int FB_BASE   = 0x10000000;
    static final int FB_BYTES  = 64000;
    static final int PAL_BASE  = 0x10010000;
    static final int IO_BASE   = 0x20000000;
    static final int DDR_BASE  = 0x80000000;
    static final int DDR_BYTES = 64 << 20;
    static final int BOOTINFO  = 0x81FFF000;   // boot-info block (Doom loader)
    static final int WAD_ADDR  = 0x82000000;   // WAD image

    // MMIO register offsets (rtl/rv32_mmio.v)
    static final int IO_LED = 0x00, IO_CONSOLE = 0x04, IO_EXIT = 0x08, IO_KEY = 0x0C,
                     IO_TIME_MS = 0x10, IO_TIME_US = 0x14, IO_CYC_LO = 0x18, IO_CYC_HI = 0x1C,
                     IO_BUTTONS = 0x20, IO_PRESENT = 0x24, IO_VSYNC = 0x28;

    int ramBytes = 65536;
    int[] ram;
    int[] ddr;
    byte[] fb = new byte[FB_BYTES];
    int[] pal = new int[256];
    int[] x = new int[32];
    int pc;
    long instret;

    // MMIO state
    int leds;
    ArrayDeque<Integer> keyFifo = new ArrayDeque<Integer>();
    int frameCount;
    boolean exited;
    int exitCode;

    // options
    PrintWriter trace;
    long maxInstr = Long.MAX_VALUE;
    String frameDir;
    int frameEvery = 1;
    int lastFrames = -1;
    double mhz = 50.0, cpi = 1.0;
    boolean quiet;
    List<int[]> keyEvents = new ArrayList<int[]>();   // {frame, code, down}
    StringBuilder consoleLine = new StringBuilder();

    // ---- errors -------------------------------------------------------------
    static class SimError extends RuntimeException {
        final int code;
        SimError(int code, String m) { super(m); this.code = code; }
    }

    // ---- memory access ------------------------------------------------------
    // Returns the word at word-aligned address a. 'fetch' restricts to RAM/DDR.
    int readWord(int a, boolean fetch) {
        if (Integer.compareUnsigned(a, ramBytes) < 0) return ram[a >>> 2];
        if ((a & 0xFC000000) == DDR_BASE) return ddr[(a & 0x03FFFFFF) >>> 2];
        if (!fetch) {
            if ((a & 0xFFFFFF00) == IO_BASE) return mmioRead(a & 0xFF);
            if (inFb(a) || inPal(a)) return 0;           // write-only in hardware
        }
        throw new SimError(102, String.format("bad %s address %08x at pc %08x",
                fetch ? "fetch" : "load", a, pc));
    }

    boolean inFb(int a)  { return Integer.compareUnsigned(a - FB_BASE, FB_BYTES) < 0; }
    boolean inPal(int a) { return Integer.compareUnsigned(a - PAL_BASE, 1024) < 0; }

    // Write word-aligned address a with byte-enable mask be (bit i = byte i).
    void writeWord(int a, int data, int be) {
        int mask = 0;
        for (int i = 0; i < 4; i++) if ((be >> i & 1) != 0) mask |= 0xFF << (8 * i);
        if (Integer.compareUnsigned(a, ramBytes) < 0) {
            int i = a >>> 2; ram[i] = (ram[i] & ~mask) | (data & mask); return;
        }
        if ((a & 0xFC000000) == DDR_BASE) {
            int i = (a & 0x03FFFFFF) >>> 2; ddr[i] = (ddr[i] & ~mask) | (data & mask); return;
        }
        if (inFb(a)) {
            int off = a - FB_BASE;
            for (int b = 0; b < 4; b++)
                if ((be >> b & 1) != 0 && off + b < FB_BYTES) fb[off + b] = (byte) (data >>> (8 * b));
            return;
        }
        if (inPal(a)) { pal[(a - PAL_BASE) >>> 2] = data & 0xFFFFFF; return; }
        if ((a & 0xFFFFFF00) == IO_BASE) { mmioWrite(a & 0xFF, data, be); return; }
        throw new SimError(103, String.format("bad store address %08x at pc %08x", a, pc));
    }

    // ---- MMIO (behaviour mirrors rtl/rv32_mmio.v) ---------------------------
    long timeUs() { return (long) (instret * cpi / mhz); }

    int mmioRead(int off) {
        switch (off) {
            case IO_LED:     return leds;
            case IO_KEY: {
                Integer k = keyFifo.poll();
                return k == null ? 0 : (0x80000000 | k);
            }
            case IO_TIME_MS: return (int) (timeUs() / 1000);
            case IO_TIME_US: return (int) timeUs();
            case IO_CYC_LO:  return (int) (instret * cpi);
            case IO_CYC_HI:  return (int) ((long) (instret * cpi) >>> 32);
            case IO_BUTTONS: return 0;
            case IO_VSYNC:   return (int) (timeUs() / 16683);   // ~60 Hz
            default:         return 0;
        }
    }

    void mmioWrite(int off, int data, int be) {
        switch (off) {
            case IO_LED: leds = data & 0xF; break;
            case IO_CONSOLE: {
                char c = (char) (data & 0xFF);
                if (!quiet) { System.out.print(c); if (c == '\n') System.out.flush(); }
                break;
            }
            case IO_EXIT: exited = true; exitCode = data; break;
            case IO_PRESENT: presentFrame(); break;
            default: break;
        }
    }

    void presentFrame() {
        frameCount++;
        for (int[] ev : keyEvents)
            if (ev[0] == frameCount) keyFifo.add((ev[2] != 0 ? 0x100 : 0) | (ev[1] & 0xFF));
        if (frameDir != null && frameCount % frameEvery == 0) {
            try { writePng(new File(frameDir, String.format("frame_%05d.png", frameCount))); }
            catch (IOException e) { throw new SimError(104, "cannot write frame: " + e); }
        }
        if (lastFrames > 0 && frameCount >= lastFrames) { exited = true; exitCode = 0; }
    }

    void writePng(File f) throws IOException {
        BufferedImage img = new BufferedImage(320, 200, BufferedImage.TYPE_INT_RGB);
        for (int y = 0; y < 200; y++)
            for (int xx = 0; xx < 320; xx++)
                img.setRGB(xx, y, pal[fb[y * 320 + xx] & 0xFF]);
        ImageIO.write(img, "png", f);
    }

    // ---- execution ----------------------------------------------------------
    static int sext(int v, int bits) { return (v << (32 - bits)) >> (32 - bits); }

    void illegal(int inst) {
        throw new SimError(101, String.format("illegal instruction %08x at pc %08x", inst, pc));
    }

    void step() {
        int inst = readWord(pc, true);
        if ((pc & 3) != 0) throw new SimError(105, String.format("misaligned pc %08x", pc));
        int op = inst & 0x7F, rd = (inst >>> 7) & 31, f3 = (inst >>> 12) & 7;
        int rs1 = (inst >>> 15) & 31, rs2 = (inst >>> 20) & 31, f7 = inst >>> 25;
        int a = x[rs1], b = x[rs2];
        int immI = inst >> 20;
        int immS = ((inst >> 25) << 5) | ((inst >>> 7) & 31);
        int immB = sext(((inst >>> 31) << 12) | (((inst >>> 7) & 1) << 11)
                      | (((inst >>> 25) & 0x3F) << 5) | (((inst >>> 8) & 0xF) << 1), 13);
        int immU = inst & 0xFFFFF000;
        int immJ = sext(((inst >>> 31) << 20) | (((inst >>> 12) & 0xFF) << 12)
                      | (((inst >>> 20) & 1) << 11) | (((inst >>> 21) & 0x3FF) << 1), 21);

        int nextPc = pc + 4;
        boolean wr = false;      // writes rd
        int val = 0;
        boolean st = false; int stAddr = 0, stData = 0, stBe = 0;

        switch (op) {
            case 0x37: wr = true; val = immU; break;                  // LUI
            case 0x17: wr = true; val = pc + immU; break;             // AUIPC
            case 0x6F: wr = true; val = pc + 4; nextPc = pc + immJ; break;          // JAL
            case 0x67:                                                // JALR
                if (f3 != 0) illegal(inst);
                wr = true; val = pc + 4; nextPc = (a + immI) & ~1; break;
            case 0x63: {                                              // branches
                boolean t;
                switch (f3) {
                    case 0: t = a == b; break;
                    case 1: t = a != b; break;
                    case 4: t = a < b; break;
                    case 5: t = a >= b; break;
                    case 6: t = Integer.compareUnsigned(a, b) < 0; break;
                    case 7: t = Integer.compareUnsigned(a, b) >= 0; break;
                    default: illegal(inst); return;
                }
                if (t) nextPc = pc + immB;
                break;
            }
            case 0x03: {                                              // loads
                int ad = a + immI;
                int size = f3 & 3;
                if (f3 == 3 || f3 > 5) illegal(inst);
                if ((size == 1 && (ad & 1) != 0) || (size == 2 && (ad & 3) != 0))
                    throw new SimError(106, String.format("misaligned load %08x at pc %08x", ad, pc));
                int w = readWord(ad & ~3, false);
                int sh = (ad & 3) * 8;
                switch (f3) {
                    case 0: val = (byte) (w >>> sh); break;
                    case 1: val = (short) (w >>> sh); break;
                    case 2: val = w; break;
                    case 4: val = (w >>> sh) & 0xFF; break;
                    case 5: val = (w >>> sh) & 0xFFFF; break;
                }
                wr = true;
                break;
            }
            case 0x23: {                                              // stores
                int ad = a + immS;
                if (f3 > 2) illegal(inst);
                if ((f3 == 1 && (ad & 1) != 0) || (f3 == 2 && (ad & 3) != 0))
                    throw new SimError(107, String.format("misaligned store %08x at pc %08x", ad, pc));
                int sh = (ad & 3) * 8;
                if (f3 == 0)      { stBe = 1 << (ad & 3); stData = (b & 0xFF) << sh; }
                else if (f3 == 1) { stBe = 3 << (ad & 3); stData = (b & 0xFFFF) << sh; }
                else              { stBe = 0xF;           stData = b; }
                st = true; stAddr = ad & ~3;
                writeWord(stAddr, stData, stBe);
                break;
            }
            case 0x13: {                                              // OP-IMM
                int sh = immI & 31;
                switch (f3) {
                    case 0: val = a + immI; break;
                    case 1: if (f7 != 0) illegal(inst); val = a << sh; break;
                    case 2: val = a < immI ? 1 : 0; break;
                    case 3: val = Integer.compareUnsigned(a, immI) < 0 ? 1 : 0; break;
                    case 4: val = a ^ immI; break;
                    case 5:
                        if (f7 == 0) val = a >>> sh;
                        else if (f7 == 0x20) val = a >> sh;
                        else illegal(inst);
                        break;
                    case 6: val = a | immI; break;
                    case 7: val = a & immI; break;
                }
                wr = true;
                break;
            }
            case 0x33: {                                              // OP
                if (f7 == 1) { val = muldiv(f3, a, b); }
                else if (f7 == 0) {
                    switch (f3) {
                        case 0: val = a + b; break;
                        case 1: val = a << (b & 31); break;
                        case 2: val = a < b ? 1 : 0; break;
                        case 3: val = Integer.compareUnsigned(a, b) < 0 ? 1 : 0; break;
                        case 4: val = a ^ b; break;
                        case 5: val = a >>> (b & 31); break;
                        case 6: val = a | b; break;
                        case 7: val = a & b; break;
                    }
                } else if (f7 == 0x20 && f3 == 0) val = a - b;
                else if (f7 == 0x20 && f3 == 5) val = a >> (b & 31);
                else illegal(inst);
                wr = true;
                break;
            }
            case 0x0F: break;                                         // FENCE / FENCE.I: no-op
            default: illegal(inst);
        }

        if (wr && rd != 0) x[rd] = val;
        if (trace != null) {
            StringBuilder sb = new StringBuilder();
            sb.append(String.format("%08x %08x", pc, inst));
            if (wr && rd != 0) sb.append(String.format(" x%d=%08x", rd, val));
            if (st) {
                int mask = 0;
                for (int i = 0; i < 4; i++) if ((stBe >> i & 1) != 0) mask |= 0xFF << (8 * i);
                sb.append(String.format(" M%08x=%08x/%x", stAddr, stData & mask, stBe));
            }
            trace.println(sb);
        }
        pc = nextPc;
        instret++;
    }

    static int muldiv(int f3, int a, int b) {
        long sa = a, ua = a & 0xFFFFFFFFL, sb = b, ub = b & 0xFFFFFFFFL;
        switch (f3) {
            case 0: return a * b;                                          // MUL
            case 1: return (int) ((sa * sb) >> 32);                        // MULH
            case 2: return (int) ((sa * ub) >> 32);                        // MULHSU
            case 3: return (int) (multiplyHighUnsigned(ua, ub));           // MULHU
            case 4: if (b == 0) return -1;                                 // DIV
                    if (a == Integer.MIN_VALUE && b == -1) return a;
                    return a / b;
            case 5: if (b == 0) return -1;                                 // DIVU
                    return (int) (ua / ub);
            case 6: if (b == 0) return a;                                  // REM
                    if (a == Integer.MIN_VALUE && b == -1) return 0;
                    return a % b;
            default: if (b == 0) return a;                                 // REMU
                    return (int) (ua % ub);
        }
    }

    // Upper 32 bits of a 32x32 unsigned product (fits in a long: < 2^64, but
    // the product itself can exceed Long.MAX_VALUE, so split it).
    static long multiplyHighUnsigned(long ua, long ub) {
        long lo = (ua & 0xFFFF) * ub;
        long hi = (ua >>> 16) * ub;
        return ((hi + (lo >>> 16)) >>> 16);
    }

    // ---- loading ------------------------------------------------------------
    static int parseNum(String s) {
        s = s.trim().toLowerCase();
        if (s.startsWith("0x")) return (int) Long.parseLong(s.substring(2), 16);
        return (int) Long.parseLong(s);
    }

    void loadHexIntoRam(String file) throws IOException {
        int i = 0;
        for (String line : Files.readAllLines(Paths.get(file))) {
            line = line.trim();
            if (line.isEmpty() || line.startsWith("//")) continue;
            if (line.startsWith("@")) { i = (int) Long.parseLong(line.substring(1), 16); continue; }
            ram[i++] = (int) Long.parseLong(line, 16);
        }
    }

    void loadBytes(byte[] data, int addr) {
        for (int i = 0; i < data.length; i++) {
            int a = addr + i;
            int w = readWordRaw(a & ~3);
            int sh = (a & 3) * 8;
            w = (w & ~(0xFF << sh)) | ((data[i] & 0xFF) << sh);
            writeWordRaw(a & ~3, w);
        }
    }

    int readWordRaw(int a) {
        if (Integer.compareUnsigned(a, ramBytes) < 0) return ram[a >>> 2];
        if ((a & 0xFC000000) == DDR_BASE) return ddr[(a & 0x03FFFFFF) >>> 2];
        throw new SimError(108, String.format("load address %08x outside RAM/DDR", a));
    }

    void writeWordRaw(int a, int v) {
        if (Integer.compareUnsigned(a, ramBytes) < 0) { ram[a >>> 2] = v; return; }
        if ((a & 0xFC000000) == DDR_BASE) { ddr[(a & 0x03FFFFFF) >>> 2] = v; return; }
        throw new SimError(108, String.format("load address %08x outside RAM/DDR", a));
    }

    // Boot-info block read by sw/doom/doomgeneric_rv32.c (layout documented there).
    void loadWad(String file, String args) throws IOException {
        byte[] wad = Files.readAllBytes(Paths.get(file));
        loadBytes(wad, WAD_ADDR);
        writeWordRaw(BOOTINFO + 0, 0x544F4F42);        // 'BOOT'
        writeWordRaw(BOOTINFO + 4, WAD_ADDR);
        writeWordRaw(BOOTINFO + 8, wad.length);
        byte[] ab = (args == null ? "" : args).getBytes("US-ASCII");
        byte[] z = new byte[Math.min(ab.length, 250) + 1];
        System.arraycopy(ab, 0, z, 0, z.length - 1);
        loadBytes(z, BOOTINFO + 16);
    }

    // ---- main ---------------------------------------------------------------
    public static void main(String[] argv) throws Exception {
        RvSim s = new RvSim();
        String ramHex = null, wad = null, args = null, traceFile = null;
        List<String> bins = new ArrayList<String>();
        Integer resetPc = null;
        for (int i = 0; i < argv.length; i++) {
            String o = argv[i];
            switch (o) {
                case "-ram": ramHex = argv[++i]; break;
                case "-ramsize": s.ramBytes = parseNum(argv[++i]); break;
                case "-bin": bins.add(argv[++i]); break;
                case "-wad": wad = argv[++i]; break;
                case "-args": args = argv[++i]; break;
                case "-pc": resetPc = parseNum(argv[++i]); break;
                case "-trace": traceFile = argv[++i]; break;
                case "-max": s.maxInstr = Long.parseLong(argv[++i]); break;
                case "-frames": s.frameDir = argv[++i]; break;
                case "-every": s.frameEvery = parseNum(argv[++i]); break;
                case "-lastframes": s.lastFrames = parseNum(argv[++i]); break;
                case "-mhz": s.mhz = Double.parseDouble(argv[++i]); break;
                case "-cpi": s.cpi = Double.parseDouble(argv[++i]); break;
                case "-quiet": s.quiet = true; break;
                case "-keys":
                    for (String ev : argv[++i].split(",")) {
                        String[] p = ev.split(":");
                        s.keyEvents.add(new int[] { parseNum(p[0]), parseNum(p[1]),
                                                    p[2].equals("down") ? 1 : 0 });
                    }
                    break;
                default: System.err.println("unknown option " + o); System.exit(2);
            }
        }
        s.ram = new int[s.ramBytes / 4];
        boolean needDdr = wad != null;
        for (String b : bins) if ((parseNum(b.substring(b.lastIndexOf('@') + 1)) & 0xFC000000) == DDR_BASE) needDdr = true;
        s.ddr = new int[needDdr ? DDR_BYTES / 4 : 1];
        if (ramHex != null) s.loadHexIntoRam(ramHex);
        int defaultPc = 0;
        for (String b : bins) {
            int at = b.lastIndexOf('@');
            int addr = parseNum(b.substring(at + 1));
            s.loadBytes(Files.readAllBytes(Paths.get(b.substring(0, at))), addr);
            if (defaultPc == 0) defaultPc = addr;
        }
        if (wad != null) s.loadWad(wad, args);
        s.pc = resetPc != null ? resetPc : defaultPc;
        if (s.frameDir != null) new File(s.frameDir).mkdirs();
        if (traceFile != null)
            s.trace = new PrintWriter(new BufferedWriter(new FileWriter(traceFile), 1 << 20));

        int status;
        long t0 = System.nanoTime();
        try {
            while (!s.exited && s.instret < s.maxInstr) s.step();
            if (s.exited) {
                status = s.exitCode;
                System.out.flush();
                System.err.printf("%nRvSim: EXIT %d after %d instructions%n", s.exitCode, s.instret);
            } else {
                status = 0;
                System.out.flush();
                System.err.printf("%nRvSim: stopped at instruction limit %d (pc %08x)%n", s.instret, s.pc);
            }
        } catch (SimError e) {
            System.out.flush();
            System.err.printf("%nRvSim: ERROR %s (after %d instructions)%n", e.getMessage(), s.instret);
            status = e.code;
        }
        double sec = (System.nanoTime() - t0) / 1e9;
        System.err.printf("RvSim: %.1f s, %.1f MIPS, %d frames presented%n",
                          sec, s.instret / sec / 1e6, s.frameCount);
        if (s.trace != null) s.trace.close();
        System.exit(status);
    }
}
