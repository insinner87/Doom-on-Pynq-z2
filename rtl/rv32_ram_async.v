// rv32_ram_async.v - small unified RAM with two combinational read ports.
//
// PURPOSE
//   Program + data memory for the single-cycle core, which needs the
//   instruction and the load data in the same cycle they are addressed.
//   Port I reads instructions, port D reads and writes data. Both see the same
//   storage, so code, constants and variables share one address space.
//
// PORTS
//   clk                 write clock
//   i_addr / i_rdata    instruction read (word address = i_addr[AW+1:2])
//   d_addr / d_rdata    data read, same addressing
//   d_we, d_be, d_wdata byte-enabled write at d_addr on the rising edge
//
// TIMING
//   Reads are combinational; writes occur at the clock edge. Vivado maps this
//   to distributed (LUT) RAM, so keep it small (a few KiB) on the FPGA.
//   Addresses beyond the size wrap around (upper bits ignored).
//
// PARAMETERS
//   WORDS     size in 32-bit words (power of two)
//   INIT_HEX  optional $readmemh image (one word per line) loaded at start-up

module rv32_ram_async #(
    parameter WORDS    = 1024,
    parameter INIT_HEX = ""
) (
    input  wire        clk,
    input  wire [31:0] i_addr,
    output wire [31:0] i_rdata,
    input  wire [31:0] d_addr,
    output wire [31:0] d_rdata,
    input  wire        d_we,
    input  wire [3:0]  d_be,
    input  wire [31:0] d_wdata
);
    localparam AW = $clog2(WORDS);

    reg [31:0] mem [0:WORDS-1];

    integer k;
    initial begin
        for (k = 0; k < WORDS; k = k + 1) mem[k] = 32'd0;
        if (INIT_HEX != "") $readmemh(INIT_HEX, mem);
    end

    wire [AW-1:0] iw = i_addr[AW+1:2];
    wire [AW-1:0] dw = d_addr[AW+1:2];

    assign i_rdata = mem[iw];
    assign d_rdata = mem[dw];

    always @(posedge clk) begin
        if (d_we) begin
            if (d_be[0]) mem[dw][7:0]   <= d_wdata[7:0];
            if (d_be[1]) mem[dw][15:8]  <= d_wdata[15:8];
            if (d_be[2]) mem[dw][23:16] <= d_wdata[23:16];
            if (d_be[3]) mem[dw][31:24] <= d_wdata[31:24];
        end
    end
endmodule
