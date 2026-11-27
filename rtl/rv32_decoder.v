// rv32_decoder.v - control unit: decodes one RV32IM instruction into control
// signals for the datapath.
//
// PURPOSE
//   Shared by the single-cycle and the pipelined core so that both interpret
//   instructions identically. Anything that is not a legal RV32IM instruction
//   (including compressed 16-bit encodings, CSR/ECALL/EBREAK, reserved funct
//   fields) raises 'illegal' and has every side effect disabled, so the core
//   treats it as a no-op and the testbench reports it.
//
// PORTS (all outputs combinational from 'instr')
//   reg_we     instruction writes rd
//   uses_rs1   instruction reads rs1 (for hazard detection)
//   uses_rs2   instruction reads rs2
//   alu_op     ALU operation (rv32_defs.vh)
//   a_sel      ALU operand A: rs1 / pc / zero
//   b_imm      ALU operand B: 1 = immediate, 0 = rs2
//   imm_type   immediate format for rv32_imm_gen
//   wb_sel     write-back source: ALU / memory / pc+4 / mul-div unit
//   mem_re     load
//   mem_we     store
//   is_branch, is_jal, is_jalr   control-transfer kind
//   is_md      RV32M multiply/divide instruction (funct3 selects the op)
//   illegal    not a supported instruction
//
// TIMING
//   Purely combinational.
//
// NOTES
//   FENCE and FENCE.I decode as legal no-ops: this core has no store buffer,
//   and the caches are only filled from memory the CPU does not write as
//   code (Doom never generates code), so neither needs any action.

`include "rv32_defs.vh"

module rv32_decoder (
    input  wire [31:0] instr,
    output reg         reg_we,
    output reg         uses_rs1,
    output reg         uses_rs2,
    output reg  [3:0]  alu_op,
    output reg  [1:0]  a_sel,
    output reg         b_imm,
    output reg  [2:0]  imm_type,
    output reg  [1:0]  wb_sel,
    output reg         mem_re,
    output reg         mem_we,
    output reg         is_branch,
    output reg         is_jal,
    output reg         is_jalr,
    output reg         is_md,
    output reg         illegal
);
    wire [6:0] opcode = instr[6:0];
    wire [2:0] f3     = instr[14:12];
    wire [6:0] f7     = instr[31:25];

    always @* begin
        // Defaults: a harmless no-op.
        reg_we    = 1'b0;
        uses_rs1  = 1'b0;
        uses_rs2  = 1'b0;
        alu_op    = `ALU_ADD;
        a_sel     = `A_RS1;
        b_imm     = 1'b1;
        imm_type  = `IMM_I;
        wb_sel    = `WB_ALU;
        mem_re    = 1'b0;
        mem_we    = 1'b0;
        is_branch = 1'b0;
        is_jal    = 1'b0;
        is_jalr   = 1'b0;
        is_md     = 1'b0;
        illegal   = 1'b0;

        case (opcode)
            `OP_LUI: begin
                reg_we = 1'b1; a_sel = `A_ZERO; imm_type = `IMM_U;
            end
            `OP_AUIPC: begin
                reg_we = 1'b1; a_sel = `A_PC; imm_type = `IMM_U;
            end
            `OP_JAL: begin
                reg_we = 1'b1; wb_sel = `WB_PC4; is_jal = 1'b1; imm_type = `IMM_J;
            end
            `OP_JALR: begin
                reg_we = 1'b1; wb_sel = `WB_PC4; is_jalr = 1'b1; uses_rs1 = 1'b1;
                illegal = (f3 != 3'b000);
            end
            `OP_BRANCH: begin
                is_branch = 1'b1; uses_rs1 = 1'b1; uses_rs2 = 1'b1;
                imm_type = `IMM_B; b_imm = 1'b0;
                illegal = (f3 == 3'b010) || (f3 == 3'b011);
            end
            `OP_LOAD: begin
                reg_we = 1'b1; mem_re = 1'b1; uses_rs1 = 1'b1; wb_sel = `WB_MEM;
                // LB LH LW LBU LHU are funct3 000 001 010 100 101
                illegal = (f3 == 3'b011) || (f3 == 3'b110) || (f3 == 3'b111);
            end
            `OP_STORE: begin
                mem_we = 1'b1; uses_rs1 = 1'b1; uses_rs2 = 1'b1; imm_type = `IMM_S;
                illegal = (f3[2] == 1'b1) || (f3 == 3'b011);   // SB SH SW only
            end
            `OP_IMM: begin
                reg_we = 1'b1; uses_rs1 = 1'b1;
                // Bit 30 only means "arithmetic" for SRAI; for every other
                // OP-IMM it is part of the immediate and must not be used.
                alu_op = {(f3 == 3'b101) & instr[30], f3};
                if (f3 == 3'b001) illegal = (f7 != 7'b0000000);                       // SLLI
                if (f3 == 3'b101) illegal = (f7 != 7'b0000000) && (f7 != 7'b0100000); // SRLI/SRAI
            end
            `OP_REG: begin
                reg_we = 1'b1; uses_rs1 = 1'b1; uses_rs2 = 1'b1; b_imm = 1'b0;
                if (f7 == 7'b0000001) begin
                    is_md = 1'b1; wb_sel = `WB_MD;                   // RV32M
                end else begin
                    alu_op = {instr[30], f3};
                    illegal = !((f7 == 7'b0000000) ||
                                (f7 == 7'b0100000 && (f3 == 3'b000 || f3 == 3'b101)));
                end
            end
            `OP_FENCE: begin
                illegal = (f3 != 3'b000) && (f3 != 3'b001);          // FENCE, FENCE.I
            end
            default: illegal = 1'b1;   // includes OP_SYSTEM (no CSRs / traps)
        endcase

        // Low two bits must be 11 (32-bit encoding); 00/01/10 are compressed.
        if (instr[1:0] != 2'b11) illegal = 1'b1;

        if (illegal) begin
            reg_we = 1'b0; mem_re = 1'b0; mem_we = 1'b0;
            is_branch = 1'b0; is_jal = 1'b0; is_jalr = 1'b0; is_md = 1'b0;
            uses_rs1 = 1'b0; uses_rs2 = 1'b0;
        end
    end
endmodule
