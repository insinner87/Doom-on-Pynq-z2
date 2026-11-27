// rv32_store_align.v - places store data on the correct byte lanes.
//
// PURPOSE
//   Memories in this design are 32 bits wide with one write-enable per byte.
//   SB/SH write only part of a word: this module replicates the store data
//   into every lane and computes which byte enables to raise for the address.
//
// PORTS
//   f3        store width from funct3: 00 = byte, 01 = half, 10 = word
//   addr_lo   address bits [1:0]
//   data      rs2 value
//   be        byte enables, bit i writes bits [8i+7:8i]
//   wdata     lane-replicated write data
//   misalign  half-word at odd address or word not 4-byte aligned. The core
//             suppresses such stores and reports a trap; GCC never emits them
//             for correctly aligned C code.
//
// TIMING
//   Purely combinational.

module rv32_store_align (
    input  wire [1:0]  f3,
    input  wire [1:0]  addr_lo,
    input  wire [31:0] data,
    output reg  [3:0]  be,
    output reg  [31:0] wdata,
    output reg         misalign
);
    always @* begin
        case (f3)
            2'b00: begin                                    // SB
                be       = 4'b0001 << addr_lo;
                wdata    = {4{data[7:0]}};
                misalign = 1'b0;
            end
            2'b01: begin                                    // SH
                be       = addr_lo[1] ? 4'b1100 : 4'b0011;
                wdata    = {2{data[15:0]}};
                misalign = addr_lo[0];
            end
            default: begin                                  // SW
                be       = 4'b1111;
                wdata    = data;
                misalign = (addr_lo != 2'b00);
            end
        endcase
        if (misalign) be = 4'b0000;
    end
endmodule
