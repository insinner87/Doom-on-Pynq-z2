# archive/ — the files that were in the folder before this work started

- `rv32i_core.v`: an earlier single-file single-cycle core (LW/SW only)
- `tb_rv32i.v`, `prog.hex`, `run_sim.bat`: its testbench and 6-instruction program
- `STATUS.txt`: its status note

I ran it once (Icarus 12): it printed `PASS: led = 12`. It's been replaced by the modular cores in `rtl/` and is kept here only for reference.
