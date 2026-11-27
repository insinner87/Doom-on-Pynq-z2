// MkBoot.java - writes the Doom boot-info block (and optionally the WAD) as
// word-per-line hex files for the RTL testbench (sim/tb_ddr.v).
//
// The boot-info block tells sw/doom/doomgeneric_rv32.c where the WAD is and
// which extra command-line arguments to use. On the board the same block is
// written by pynq/doom_loader.py; tools/RvSim.java builds it internally.
//
// Layout at CPU address 0x81FF_F000 (see sw/doom/platform.h):
//   word 0  magic 0x544F4F42 ("BOOT")
//   word 1  WAD address 0x82000000
//   word 2  WAD size in bytes
//   word 3  reserved (0)
//   bytes 16..255  command line, NUL-terminated
//
// USAGE
//   java MkBoot <wadfile> "<args>" <boot.hex> [<wad.hex>]

import java.io.*;
import java.nio.file.*;

public class MkBoot {
    public static void main(String[] a) throws IOException {
        byte[] wad = Files.readAllBytes(Paths.get(a[0]));
        byte[] args = a[1].getBytes("US-ASCII");
        byte[] blk = new byte[256];
        putWord(blk, 0, 0x544F4F42);
        putWord(blk, 4, 0x82000000);
        putWord(blk, 8, wad.length);
        System.arraycopy(args, 0, blk, 16, Math.min(args.length, 239));
        writeHex(blk, a[2]);
        if (a.length > 3) writeHex(wad, a[3]);
    }

    static void putWord(byte[] b, int off, int v) {
        for (int i = 0; i < 4; i++) b[off + i] = (byte) (v >>> (8 * i));
    }

    static void writeHex(byte[] data, String file) throws IOException {
        try (BufferedWriter w = new BufferedWriter(new FileWriter(file), 1 << 20)) {
            for (int i = 0; i < data.length; i += 4) {
                int v = 0;
                for (int k = 3; k >= 0; k--) v = (v << 8) | (i + k < data.length ? data[i + k] & 0xFF : 0);
                w.write(String.format("%08x\n", v));
            }
        }
    }
}
