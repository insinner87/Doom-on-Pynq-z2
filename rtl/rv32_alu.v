// rv32_alu.v - RV32I arithmetic/logic unit.
//
// PURPOSE
//   Computes every RV32I integer operation: ADD/SUB, shifts, set-less-than
//   (signed and unsigned) and bitwise logic. Also used for address
//   calculation (loads/stores: ADD), LUI (0 + imm) and AUIPC (pc + imm).
//
// PORTS
//   op  [3:0]  operation code, {instruction bit 30, funct3} - see rv32_defs.vh
//   a, b       operands
//   y          result
//
// TIMING
//   Purely combinational.
//
// NOTES
//   Shifts use only b[4:0], as the ISA requires (both for register shifts and
//   for SLLI/SRLI/SRAI, whose shift amount sits in the immediate's low bits).

`include "rv32_defs.vh"

module rv32_alu (
    input  wire [3:0]  op,
    input  wire [31:0] a,
    input  wire [31:0] b,
    output reg  [31:0] y
);
    wire [4:0] shamt = b[4:0];

    always @* begin
        case (op)
            `ALU_ADD:  y = a + b;
            `ALU_SUB:  y = a - b;
            `ALU_SLL:  y = a << shamt;
            `ALU_SLT:  y = {31'd0, $signed(a) < $signed(b)};
            `ALU_SLTU: y = {31'd0, a < b};
            `ALU_XOR:  y = a ^ b;
            `ALU_SRL:  y = a >> shamt;
            `ALU_SRA:  y = $signed(a) >>> shamt;
            `ALU_OR:   y = a | b;
            `ALU_AND:  y = a & b;
            default:   y = a + b;
        endcase
    end
endmodule
