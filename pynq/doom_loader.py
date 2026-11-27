#!/usr/bin/env python3
"""doom_loader.py - load and run Doom on the RV32IM soft CPU (runs on the
PYNQ-Z2's ARM under PYNQ Linux, as root / with sudo).

What it does
  1. Loads the overlay rv32_doom.bit (+ rv32_doom.hwh) into the FPGA.
  2. Holds the RISC-V CPU in reset (CTRL register).
  3. Allocates one physically contiguous 64 MiB buffer in DDR and copies in:
       offset 0x0000_0000  doom.bin   (the RISC-V program, CPU address 0x8000_0000)
       offset 0x01FF_F000  boot-info block (WAD location/size, command line)
       offset 0x0200_0000  the IWAD   (CPU address 0x8200_0000)
     then flushes the ARM caches so the FPGA's HP0 port sees the data.
  4. Writes the buffer's physical address to DDR_BASE and releases reset.
     From here on Doom runs entirely on the RISC-V core; the ARM only
  5. forwards keyboard events (USB keyboard on the PYNQ-Z2's USB host port,
     read through Linux evdev; or the SSH terminal with --term) to the KEY
     register, and prints the CPU's console output (CONSOLE register).

The ARM does no rendering and no game logic.

Usage
  sudo python3 doom_loader.py [--wad freedoom1.wad] [--args "-warp 1 1"] [--term]

Register map: rtl/axil_regs.v. Boot-info layout: sw/doom/platform.h.
STATUS: not tested on hardware.
"""
import argparse
import glob
import os
import select
import struct
import sys
import time

import numpy as np
from pynq import Overlay, allocate, MMIO

HERE = os.path.dirname(os.path.abspath(__file__))

# ---- AXI-Lite registers (rtl/axil_regs.v) ----
CTRL, DDR_BASE, KEY, CONSOLE, STATUS, EXIT_CODE, MAGIC, PC, TRAP_PC, FRAMES, CYCLES = (
    0x00, 0x04, 0x08, 0x0C, 0x10, 0x14, 0x18, 0x1C, 0x20, 0x24, 0x28)
REG_BASE_DEFAULT = 0x40000000

WINDOW = 64 << 20           # CPU DDR window, 0x8000_0000 .. 0x83FF_FFFF
BOOTINFO_OFF = 0x01FFF000
WAD_OFF = 0x02000000

# ---- Linux input key codes -> Doom key codes (doomkeys.h) ----
DOOM = {
    103: 0xAD, 108: 0xAF, 105: 0xAC, 106: 0xAE,   # up down left right
    28: 13, 96: 13, 1: 27, 15: 9, 14: 0x7F,        # enter, kp-enter, esc, tab, backspace
    29: 0xA3, 97: 0xA3,                            # ctrl  -> fire
    57: 0xA2,                                      # space -> use
    42: 0xB6, 54: 0xB6,                            # shift -> run
    56: 0xB8, 100: 0xB8,                           # alt   -> strafe
    51: 0xA0, 52: 0xA1,                            # , .   -> strafe left/right
    12: ord('-'), 13: ord('='), 119: 0xFF,         # - = pause
}
for i, c in enumerate("1234567890"):
    DOOM[2 + i] = ord(c)
for code, c in zip(range(16, 26), "qwertyuiop"):
    DOOM[code] = ord(c)
for code, c in zip(range(30, 39), "asdfghjkl"):
    DOOM[code] = ord(c)
for code, c in zip(range(44, 51), "zxcvbnm"):
    DOOM[code] = ord(c)
for i in range(10):                                 # F1..F10
    DOOM[59 + i] = 0x80 + 0x3B + i

# Terminal mode: escape sequences / characters -> Doom keys
TERM_KEYS = {b"\x1b[A": 0xAD, b"\x1b[B": 0xAF, b"\x1b[D": 0xAC, b"\x1b[C": 0xAE,
             b"\r": 13, b"\n": 13, b"\x1b": 27, b" ": 0xA2, b"f": 0xA3, b"\t": 9}


def find_keyboards():
    """Return open fds of evdev devices that look like keyboards."""
    fds = []
    for path in sorted(glob.glob("/dev/input/by-id/*-event-kbd")) or sorted(glob.glob("/dev/input/event*")):
        try:
            fds.append(os.open(path, os.O_RDONLY | os.O_NONBLOCK))
            print("keyboard:", path)
        except OSError:
            pass
    return fds


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--bit", default=os.path.join(HERE, "rv32_doom.bit"))
    ap.add_argument("--prog", default=os.path.join(HERE, "doom.bin"))
    ap.add_argument("--wad", default=os.path.join(HERE, "freedoom1.wad"))
    ap.add_argument("--args", default="", help='extra Doom arguments, e.g. "-warp 1 1"')
    ap.add_argument("--term", action="store_true", help="read keys from this terminal instead of evdev")
    a = ap.parse_args()

    print("Loading overlay", a.bit)
    ol = Overlay(a.bit)
    base = REG_BASE_DEFAULT
    for name, ip in ol.ip_dict.items():
        if "rv32" in name:
            base = ip["phys_addr"]
    regs = MMIO(base, 0x1000)
    magic = regs.read(MAGIC)
    if magic != 0x52563332:
        sys.exit("control registers not found at 0x%08x (magic 0x%08x)" % (base, magic))

    regs.write(CTRL, 1)                         # hold the CPU in reset

    prog = np.fromfile(a.prog, dtype=np.uint8)
    wad = np.fromfile(a.wad, dtype=np.uint8)
    if len(wad) > WINDOW - WAD_OFF:
        sys.exit("WAD too large for the 32 MiB slot")
    print("program %d bytes, WAD %d bytes" % (len(prog), len(wad)))

    buf = allocate(shape=(WINDOW,), dtype=np.uint8)   # physically contiguous (CMA)
    buf[:] = 0
    buf[0:len(prog)] = prog
    iwad = os.path.basename(a.wad)
    cmdline = ("-iwad %s %s" % (iwad, a.args)).strip().encode("ascii")[:239]
    boot = struct.pack("<IIII", 0x544F4F42, 0x82000000, len(wad), 0) + cmdline + b"\0"
    buf[BOOTINFO_OFF:BOOTINFO_OFF + len(boot)] = np.frombuffer(boot, dtype=np.uint8)
    buf[WAD_OFF:WAD_OFF + len(wad)] = wad
    buf.flush()                                 # write back ARM caches to DDR

    regs.write(DDR_BASE, buf.physical_address)
    print("DDR window at physical 0x%08x; releasing CPU reset" % buf.physical_address)
    regs.write(CTRL, 0)

    kbd = [] if a.term else find_keyboards()
    term = a.term or not kbd
    if term:
        import termios, tty
        old = termios.tcgetattr(sys.stdin)
        tty.setcbreak(sys.stdin.fileno())
        print("terminal keys: arrows move, f fire, space use, Enter, Esc; Ctrl-C quits")
    pending_up = []                             # (time, key) for terminal mode
    evsize = struct.calcsize("llHHi")
    t_status = time.time()
    try:
        while True:
            # console output
            out = bytearray()
            while True:
                c = regs.read(CONSOLE)
                if not c & 0x100:
                    break
                out.append(c & 0xFF)
            if out:
                sys.stdout.write(out.decode("ascii", "replace"))
                sys.stdout.flush()

            # keyboard
            if term:
                r, _, _ = select.select([sys.stdin], [], [], 0)
                if r:
                    s = os.read(sys.stdin.fileno(), 8)
                    k = TERM_KEYS.get(s) or (s[0] if len(s) == 1 and 32 < s[0] < 127 else None)
                    if k:
                        regs.write(KEY, 0x100 | k)
                        pending_up.append((time.time() + 0.15, k))
                now = time.time()
                for t, k in [p for p in pending_up if p[0] <= now]:
                    regs.write(KEY, k)
                    pending_up.remove((t, k))
            else:
                r, _, _ = select.select(kbd, [], [], 0.002)
                for fd in r:
                    try:
                        data = os.read(fd, evsize * 32)
                    except BlockingIOError:
                        continue
                    for i in range(0, len(data) - evsize + 1, evsize):
                        _, _, etype, code, value = struct.unpack("llHHi", data[i:i + evsize])
                        if etype == 1 and code in DOOM and value in (0, 1):   # EV_KEY, no repeats
                            regs.write(KEY, (0x100 if value else 0) | DOOM[code])

            # status
            st = regs.read(STATUS)
            if st & 2:
                print("\nCPU TRAP at pc 0x%08x" % regs.read(TRAP_PC))
                break
            if st & 1:
                print("\nprogram exited with code %d" % regs.read(EXIT_CODE))
                break
            if time.time() - t_status > 10:
                t_status = time.time()
                print("[loader] pc=0x%08x frames=%d" % (regs.read(PC), regs.read(FRAMES)))
            if term:
                time.sleep(0.002)
    except KeyboardInterrupt:
        pass
    finally:
        if term:
            termios.tcsetattr(sys.stdin, termios.TCSADRAIN, old)
        regs.write(CTRL, 1)
        buf.freebuffer()


if __name__ == "__main__":
    main()
