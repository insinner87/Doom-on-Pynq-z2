// axi_mem_model.v - behavioural AXI4 slave memory standing in for the Zynq
// DDR (simulation only, not synthesisable).
//
// PURPOSE
//   Lets the cached SoC (soc_ddr) be simulated end to end: the caches issue
//   real AXI bursts, this model answers them from a large array.
//
// BEHAVIOUR
//   * Covers physical addresses BASE .. BASE + 4*WORDS - 1.
//   * INCR bursts of any length, 32-bit beats, write strobes honoured.
//   * LATENCY cycles between the address handshake and the first read beat
//     or the write response (the Zynq HP-port DDR read latency is in the
//     same tens-of-cycles range at 50 MHz).
//   * Pseudo-random ready/valid stalls (when STALLS = 1) exercise the AXI
//     handshakes of rv32_axi_bridge.
//   * Uses 2-state 'bit' storage so unwritten memory reads as 0 (like the
//     zero-filled buffer the ARM allocates), not X.
//   Accesses outside the range print an error.
//
// The array is public (mem) so the testbench can preload program/WAD images
// with $readmemh and inspect memory.

`timescale 1ns/1ps

module axi_mem_model #(
    parameter [31:0] BASE    = 32'h1000_0000,
    parameter        WORDS   = 1 << 24,          // 64 MiB
    parameter        LATENCY = 20,
    parameter        STALLS  = 1
) (
    input  wire        clk,
    input  wire        rst,
    input  wire [31:0] awaddr,
    input  wire [7:0]  awlen,
    input  wire        awvalid,
    output reg         awready,
    input  wire [31:0] wdata,
    input  wire [3:0]  wstrb,
    input  wire        wlast,
    input  wire        wvalid,
    output reg         wready,
    output reg  [1:0]  bresp,
    output reg         bvalid,
    input  wire        bready,
    input  wire [31:0] araddr,
    input  wire [7:0]  arlen,
    input  wire        arvalid,
    output reg         arready,
    output reg  [31:0] rdata,
    output reg  [1:0]  rresp,
    output reg         rlast,
    output reg         rvalid,
    input  wire        rready
);
    bit [31:0] mem [0:WORDS-1];

    integer seed = 1;
    function automatic bit coin;      // ~25% chance of a stall cycle
        coin = STALLS ? (($random(seed) & 3) == 0) : 1'b0;
    endfunction

    function automatic integer widx(input [31:0] a);
        widx = (a - BASE) >> 2;
        if (a < BASE || widx >= WORDS) begin
            $display("ERROR: axi_mem_model access outside memory: %08x", a);
            widx = 0;
        end
    endfunction

    // ---------------- write channel ----------------
    reg [31:0] waddr_q;
    reg        wactive;
    integer    wlat;
    always @(posedge clk) begin
        if (rst) begin
            awready <= 1'b0; wready <= 1'b0; bvalid <= 1'b0; bresp <= 2'b00;
            wactive <= 1'b0; wlat <= 0;
        end else begin
            awready <= !wactive && !bvalid && !coin();
            if (awvalid && awready) begin
                waddr_q <= awaddr;
                wactive <= 1'b1;
                awready <= 1'b0;
            end
            wready <= wactive && !coin();
            if (wactive && wvalid && wready) begin
                integer k;
                reg [31:0] old, mask;
                k = widx(waddr_q);
                // Whole-word read-modify-write: Icarus 12 asserts on
                // part-select writes into a 2-state ('bit') array word.
                mask = {{8{wstrb[3]}}, {8{wstrb[2]}}, {8{wstrb[1]}}, {8{wstrb[0]}}};
                old  = mem[k];
                mem[k] = (old & ~mask) | (wdata & mask);
                waddr_q <= waddr_q + 32'd4;
                if (wlast) begin
                    wactive <= 1'b0;
                    wready  <= 1'b0;
                    wlat    <= LATENCY / 2;
                    bvalid  <= 1'b0;
                end
            end
            // write response after a short delay
            if (!wactive && wlat > 0) begin
                wlat <= wlat - 1;
                if (wlat == 1) bvalid <= 1'b1;
            end
            if (bvalid && bready) bvalid <= 1'b0;
        end
    end

    // ---------------- read channel ----------------
    reg [31:0] raddr_q;
    reg [7:0]  rleft;
    reg        ractive;
    integer    rlat;
    always @(posedge clk) begin
        if (rst) begin
            arready <= 1'b0; rvalid <= 1'b0; rlast <= 1'b0; rresp <= 2'b00;
            ractive <= 1'b0; rlat <= 0;
        end else begin
            arready <= !ractive && !coin();
            if (arvalid && arready) begin
                raddr_q <= araddr;
                rleft   <= arlen;
                ractive <= 1'b1;
                arready <= 1'b0;
                rlat    <= LATENCY;
            end
            if (ractive) begin
                if (rlat > 0) rlat <= rlat - 1;
                // Present a beat when none is pending (or the pending one is
                // being accepted this cycle).
                if (rlat == 0 && (!rvalid || rready)) begin
                    if (rvalid && rready && rlast) begin
                        rvalid  <= 1'b0;
                        rlast   <= 1'b0;
                        ractive <= 1'b0;
                    end else if (!coin()) begin
                        rdata   <= mem[widx(raddr_q)];
                        rlast   <= (rleft == 8'd0);
                        rvalid  <= 1'b1;
                        raddr_q <= raddr_q + 32'd4;
                        rleft   <= rleft - 8'd1;
                    end else begin
                        rvalid <= 1'b0;
                    end
                end
            end
        end
    end
endmodule
