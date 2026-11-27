// rv32_regfile.v - 32 x 32-bit integer register file.
//
// PURPOSE
//   Holds x0..x31. x0 always reads as zero and ignores writes.
//
// PORTS
//   clk            clock; writes happen on its rising edge
//   we, waddr,     write port (one write per cycle)
//   wdata
//   raddr1/rdata1  read port 1 (rs1), combinational
//   raddr2/rdata2  read port 2 (rs2), combinational
//
// TIMING
//   Reads are asynchronous (combinational), so on an FPGA this maps to
//   distributed LUT RAM (two copies, one per read port). Writes take effect at
//   the next rising edge.
//   BYPASS=1 adds write-to-read forwarding: a read of the register being
//   written in the same cycle returns the new value. The five-stage pipeline
//   needs this because its write-back stage writes in the same cycle that the
//   decode stage reads. The single-cycle core uses BYPASS=0 (it reads and
//   writes the same instruction's registers, and must see the old values).

module rv32_regfile #(
    parameter BYPASS = 0
) (
    input  wire        clk,
    input  wire        we,
    input  wire [4:0]  waddr,
    input  wire [31:0] wdata,
    input  wire [4:0]  raddr1,
    output wire [31:0] rdata1,
    input  wire [4:0]  raddr2,
    output wire [31:0] rdata2
);
    reg [31:0] regs [0:31];

    // Start from all-zero so simulation never sees X in an uninitialised
    // register (software must not rely on this; the ISS also starts at zero).
    integer i;
    initial for (i = 0; i < 32; i = i + 1) regs[i] = 32'd0;

    always @(posedge clk)
        if (we && waddr != 5'd0)
            regs[waddr] <= wdata;

    wire fwd1 = BYPASS && we && (waddr == raddr1);
    wire fwd2 = BYPASS && we && (waddr == raddr2);

    assign rdata1 = (raddr1 == 5'd0) ? 32'd0 : fwd1 ? wdata : regs[raddr1];
    assign rdata2 = (raddr2 == 5'd0) ? 32'd0 : fwd2 ? wdata : regs[raddr2];
endmodule
