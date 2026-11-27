// rv32_imm_gen.v - immediate generator.
//
// PURPOSE
//   Extracts and sign-extends the immediate of an instruction. RISC-V scatters
//   immediate bits across the instruction word differently for each format
//   (I, S, B, U, J); this module reassembles them into a 32-bit value.
//
// PORTS
//   instr     the 32-bit instruction
//   imm_type  format selector, `IMM_I .. `IMM_J (from the decoder)
//   imm       sign-extended immediate (B and J immediates are byte offsets,
//             i.e. already include the implicit zero LSB)
//
// TIMING
//   Purely combinational.

`include "rv32_defs.vh"

module rv32_imm_gen (
    input  wire [31:0] instr,
    input  wire [2:0]  imm_type,
    output reg  [31:0] imm
);
    always @* begin
        case (imm_type)
            `IMM_I:  imm = {{20{instr[31]}}, instr[31:20]};
            `IMM_S:  imm = {{20{instr[31]}}, instr[31:25], instr[11:7]};
            `IMM_B:  imm = {{19{instr[31]}}, instr[31], instr[7], instr[30:25], instr[11:8], 1'b0};
            `IMM_U:  imm = {instr[31:12], 12'd0};
            `IMM_J:  imm = {{11{instr[31]}}, instr[31], instr[19:12], instr[20], instr[30:21], 1'b0};
            default: imm = 32'd0;
        endcase
    end
endmodule
