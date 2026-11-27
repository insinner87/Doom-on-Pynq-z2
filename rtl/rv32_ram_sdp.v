// rv32_ram_sdp.v - simple dual-port block RAM (one write port, one read port).
//
// PURPOSE
//   Generic synchronous RAM written in the style Vivado infers as block RAM
//   (RAMB36E1 in simple-dual-port mode). Used for the pipeline's instruction
//   and data memories, the cache data/tag arrays, the framebuffer and the
//   palette.
//
// PORTS
//   wclk                write clock
//   we [NB-1:0]         byte (lane) write enables, lane width = WIDTH/NB
//   waddr, wdata        write address / data
//   rclk                read clock (may equal wclk, or be another clock domain,
//                       e.g. the pixel clock for the framebuffer)
//   re                  read enable; when 0 the output register holds its value
//   raddr, rdata        read address / registered read data
//
// TIMING
//   rdata is valid one rclk cycle after raddr is presented (registered output,
//   i.e. the BRAM output latch). Reading the address that is being written in
//   the same cycle returns the OLD contents in simulation; on hardware the
//   result of such a collision is not guaranteed, so every user of this module
//   either avoids it or re-reads one cycle later (see soc_bram / rv32_dcache).
//
// PARAMETERS
//   WIDTH, DEPTH, NB (number of write lanes), INIT_HEX (optional image).

module rv32_ram_sdp #(
    parameter WIDTH    = 32,
    parameter DEPTH    = 1024,
    parameter NB       = 4,
    parameter INIT_HEX = ""
) (
    input  wire                     wclk,
    input  wire [NB-1:0]            we,
    input  wire [$clog2(DEPTH)-1:0] waddr,
    input  wire [WIDTH-1:0]         wdata,
    input  wire                     rclk,
    input  wire                     re,
    input  wire [$clog2(DEPTH)-1:0] raddr,
    output reg  [WIDTH-1:0]         rdata
);
    localparam LW = WIDTH / NB;

    (* ram_style = "block" *) reg [WIDTH-1:0] mem [0:DEPTH-1];

    integer k;
    initial begin
        for (k = 0; k < DEPTH; k = k + 1) mem[k] = {WIDTH{1'b0}};
        if (INIT_HEX != "") $readmemh(INIT_HEX, mem);
        rdata = {WIDTH{1'b0}};
    end

    integer i;
    always @(posedge wclk)
        for (i = 0; i < NB; i = i + 1)
            if (we[i]) mem[waddr][i*LW +: LW] <= wdata[i*LW +: LW];

    always @(posedge rclk)
        if (re) rdata <= mem[raddr];
endmodule
