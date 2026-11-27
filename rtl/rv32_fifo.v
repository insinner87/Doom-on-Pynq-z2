// rv32_fifo.v - single-clock FIFO with registered (block-RAM style) read.
//
// PURPOSE
//   Buffers console characters from the CPU until the ARM reads them over
//   AXI-Lite (axil_regs CONSOLE register).
//
// PORTS
//   clk, rst
//   push, din      write one entry (ignored when full; 'overflow' then sticks)
//   pop            remove the oldest entry; dout shows it on the NEXT cycle
//   dout           data of the most recently popped entry
//   empty, full
//   overflow       sticky: a push was dropped because the FIFO was full
//
// TIMING
//   One push and one pop per cycle. Read data is registered (1 cycle).

module rv32_fifo #(
    parameter WIDTH = 8,
    parameter DEPTH = 4096
) (
    input  wire             clk,
    input  wire             rst,
    input  wire             push,
    input  wire [WIDTH-1:0] din,
    input  wire             pop,
    output reg  [WIDTH-1:0] dout,
    output wire             empty,
    output wire             full,
    output reg              overflow
);
    localparam AW = $clog2(DEPTH);

    reg [WIDTH-1:0] mem [0:DEPTH-1];
    reg [AW:0]      wp, rp;              // one extra bit tells full from empty

    assign empty = (wp == rp);
    assign full  = (wp[AW] != rp[AW]) && (wp[AW-1:0] == rp[AW-1:0]);

    always @(posedge clk) begin
        if (rst) begin
            wp <= 0; rp <= 0; overflow <= 1'b0;
        end else begin
            if (push) begin
                if (!full) begin
                    mem[wp[AW-1:0]] <= din;
                    wp <= wp + 1'b1;
                end else
                    overflow <= 1'b1;
            end
            if (pop && !empty) begin
                dout <= mem[rp[AW-1:0]];
                rp   <= rp + 1'b1;
            end
        end
    end
endmodule
