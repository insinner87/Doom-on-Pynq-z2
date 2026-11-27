// tb_soc.v - testbench for the on-chip-RAM SoCs (milestones 1-4).
//
// PURPOSE
//   Runs a program image on either
//     soc_single (single-cycle core)                    - default
//     soc_bram   (five-stage pipeline), compile with -DPIPE
//   and reports how it ended. Optionally writes a commit log in exactly the
//   format of tools/RvSim.java so runs can be diffed against the reference
//   simulator and against each other.
//
// PLUSARGS
//   +hex=<file>     program image, one 32-bit word per line (required)
//   +trace=<file>   write the commit log
//   +max=<n>        give up after n clock cycles (default 20,000,000)
//   +quiet          do not echo console output
//
// RESULT LINES (scripts grep for these)
//   "EXIT <code> ..."      program wrote the EXIT register (0 = pass)
//   "TRAP pc=..."          illegal or misaligned instruction retired
//   "TIMEOUT"              cycle limit reached

`timescale 1ns/1ps

module tb_soc;
    reg clk = 1'b0;
    reg rst = 1'b1;
    always #10 clk = ~clk;                    // 50 MHz

    wire [3:0]  leds;
    wire        con_valid, exit_valid, retire_valid, retire_rd_we, trap, st_valid;
    wire [7:0]  con_data;
    wire [31:0] exit_code, retire_pc, retire_instr, retire_rd_data, st_addr, st_data;
    wire [4:0]  retire_rd;
    wire [3:0]  st_be;

`ifdef PIPE
    soc_bram #(.RAM_WORDS(16384)) dut (
`else
    soc_single #(.RAM_WORDS(16384)) dut (
`endif
        .clk(clk), .rst(rst), .leds(leds), .btns(4'd0), .sws(2'd0),
        .con_valid(con_valid), .con_data(con_data),
        .exit_valid(exit_valid), .exit_code(exit_code),
        .retire_valid(retire_valid), .retire_pc(retire_pc), .retire_instr(retire_instr),
        .retire_rd_we(retire_rd_we), .retire_rd(retire_rd), .retire_rd_data(retire_rd_data),
        .trap(trap), .st_valid(st_valid), .st_addr(st_addr), .st_data(st_data), .st_be(st_be)
    );

    reg [1023:0] hexfile, tracefile;
    integer      tfd = 0;
    integer      maxcyc;
    integer      cyc = 0;
    integer      retired = 0;
    reg          quiet;
    reg [3:0]    last_leds = 4'd0;
    reg          exit_seen = 1'b0;
    reg [31:0]   exit_val  = 32'd0;

    initial begin
        if (!$value$plusargs("hex=%s", hexfile)) begin
            $display("ERROR: +hex=<file> required");
            $finish;
        end
        if (!$value$plusargs("max=%d", maxcyc)) maxcyc = 20000000;
        quiet = $test$plusargs("quiet");
`ifdef PIPE
        $readmemh(hexfile, dut.u_imem.mem);
        $readmemh(hexfile, dut.u_dmem.mem);
        if (dut.u_imem.mem[0] === 32'd0) begin
`else
        $readmemh(hexfile, dut.u_ram.mem);
        if (dut.u_ram.mem[0] === 32'd0) begin
`endif
            // Every program starts with a real instruction; an all-zero first
            // word means the file could not be read (e.g. briefly locked).
            $display("ERROR: program image %0s empty or unreadable", hexfile);
            $finish;
        end
        if ($value$plusargs("trace=%s", tracefile)) tfd = $fopen(tracefile, "w");
        repeat (3) @(posedge clk);
        rst <= 1'b0;
    end

    always @(posedge clk) begin
        if (!rst) begin
            cyc = cyc + 1;
            if (retire_valid) begin
                retired = retired + 1;
                if (tfd != 0) begin
                    $fwrite(tfd, "%08x %08x", retire_pc, retire_instr);
                    if (retire_rd_we) $fwrite(tfd, " x%0d=%08x", retire_rd, retire_rd_data);
                    if (st_valid)     $fwrite(tfd, " M%08x=%08x/%1x", st_addr, st_data, st_be);
                    $fwrite(tfd, "\n");
                end
            end
            if (con_valid && !quiet) $write("%c", con_data);
            if (leds != last_leds) begin
                if (!quiet) $display("[cycle %0d] LEDs = %b", cyc, leds);
                last_leds = leds;
            end
            if (trap) begin
                $display("TRAP pc=%08x instr=%08x", retire_pc, retire_instr);
                finish_run;
            end
            // EXIT is written in the memory stage; the run ends when that
            // store retires (same cycle for the single-cycle core, a cycle
            // later for the pipeline) so the commit log ends exactly where
            // the reference simulator's does.
            if (exit_valid) begin
                exit_seen = 1'b1;
                exit_val  = exit_code;
            end
            if (exit_seen && retire_valid && st_valid && st_addr == 32'h2000_0008) begin
                $display("EXIT %0d cycles=%0d instret=%0d", exit_val, cyc, retired);
                finish_run;
            end
            if (cyc >= maxcyc) begin
                $display("TIMEOUT after %0d cycles (pc=%08x)", cyc, retire_pc);
                finish_run;
            end
        end
    end

    task finish_run;
        begin
            if (tfd != 0) $fclose(tfd);
            $finish;
        end
    endtask
endmodule
