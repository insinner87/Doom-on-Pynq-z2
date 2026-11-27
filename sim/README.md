# sim/ — testbenches and simulation scripts

All scripts run in **Git Bash** from the project root and need Icarus Verilog (`iverilog`, `vvp`), Java and the RISC-V GCC (`tools/env.sh`). Build the software first with `./sw/build.sh`. Outputs go to `sim/work/`.

Each check prints one line starting with `PASS` or `FAIL`.

| Script | Milestone | What it checks |
|---|---|---|
| `run_m1.sh` | 1, 2 | Single-cycle core: `isa_test`, `blink_sim`, `arith` end with EXIT 0, and each commit log is **identical** to the reference ISS's |
| `run_m3.sh [N]` | 3, 4 | Pipeline (with hardware RV32M): same programs plus N random hazard-heavy programs. Commit logs must be identical to both the single-cycle core's and the ISS's |
| `run_mutation.sh` | 3, 4 | Plants 11 bugs (forwarding, stalls, flush, byte enables, divider sign, multiplier reuse, …) one at a time; each must be caught |
| `run_m5.sh [N]` | 5 | Full DDR system (`soc_ddr`: caches + AXI bridge + AXI DDR model with random back-pressure), with normal and with tiny (8-line) caches. ISA test, arith, memtest and N random programs, all from DDR, all commit-log-identical to the ISS |
| `run_m6.sh` | 6 | `fbtest`: the HDMI output is TMDS-encoded, **decoded back** and compared pixel by pixel with palette[framebuffer] over two full 640×480 frames (plus blanking/sync). Key events pushed through the ARM's AXI-Lite register must be echoed by the CPU. The RTL framebuffer must equal the ISS's picture |
| `run_doom_rtl.sh` | 7 | Doom + freedoom1.wad on the Verilog SoC; dumps every presented frame as PNG (takes about 2.5 h) |
| `run_all.sh` | 1–6 | All of the above except Doom, with a summary |

## Testbenches

- `tb_soc.v`: for `soc_single` (default) and `soc_bram` (`-DPIPE`). Loads `+hex=`, writes `+trace=` commit logs, and ends on the EXIT register.
- `tb_ddr.v`: for `soc_ddr`. Includes:
  - an AXI DDR model
  - an AXI-Lite "ARM" that sets DDR_BASE, releases reset, drains the console FIFO and pushes keys
  - framebuffer dumps (`+frames=`)
  - a TMDS encode/decode video checker (`+video`)
- `axi_mem_model.v`: behavioural AXI4 slave memory with latency and random stalls.
- `lib.sh`: shared shell functions.

## Commit log

One line per retired instruction, identical format in the RTL testbenches and `tools/RvSim.java`:
```
pc       instr    [xN=value]   [Maddr=data/byteenable]
80000164 01f52a23 M80001a04=5e351f2a/f
```
"Identical commit logs" means the same instructions retired in the same order with the same register results and the same memory writes.
