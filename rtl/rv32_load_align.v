// rv32_load_align.v - extracts and extends load data from a memory word.
//
// PURPOSE
//   Memories return a whole aligned 32-bit word. LB/LBU/LH/LHU need the
//   addressed byte or half-word shifted down to bit 0 and sign- or
//   zero-extended; LW passes the word through.
//
// PORTS
//   f3        funct3 of the load: 000 LB, 001 LH, 010 LW, 100 LBU, 101 LHU
//   addr_lo   address bits [1:0]
//   word      aligned memory word
//   data      value to write to rd
//   misalign  LH/LHU at odd address or LW not 4-byte aligned (reported as trap)
//
// TIMING
//   Purely combinational.

module rv32_load_align (
    input  wire [2:0]  f3,
    input  wire [1:0]  addr_lo,
    input  wire [31:0] word,
    output reg  [31:0] data,
    output wire        misalign
);
    wire [31:0] shifted = word >> {addr_lo, 3'b000};   // addressed byte/half at bit 0

    assign misalign = (f3[1:0] == 2'b01 && addr_lo[0]) ||
                      (f3[1:0] == 2'b10 && addr_lo != 2'b00);

    always @* begin
        case (f3)
            3'b000:  data = {{24{shifted[7]}},  shifted[7:0]};    // LB
            3'b001:  data = {{16{shifted[15]}}, shifted[15:0]};   // LH
            3'b100:  data = {24'd0, shifted[7:0]};                // LBU
            3'b101:  data = {16'd0, shifted[15:0]};               // LHU
            default: data = word;                                 // LW
        endcase
    end
endmodule
