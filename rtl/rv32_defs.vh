// rv32_defs.vh - shared constants for the RV32IM cores and SoCs.
//
// Included (`include "rv32_defs.vh") by every RTL module that decodes
// instructions or the memory map. Keeping them in one place guarantees the
// decoder, both cores and the SoCs agree on encodings and addresses.

`ifndef RV32_DEFS_VH
`define RV32_DEFS_VH

// ---------------------------------------------------------------------------
// Major opcodes, instruction bits [6:0] (RISC-V unprivileged spec, ch. 24)
// ---------------------------------------------------------------------------
`define OP_LUI      7'b0110111
`define OP_AUIPC    7'b0010111
`define OP_JAL      7'b1101111
`define OP_JALR     7'b1100111
`define OP_BRANCH   7'b1100011
`define OP_LOAD     7'b0000011
`define OP_STORE    7'b0100011
`define OP_IMM      7'b0010011
`define OP_REG      7'b0110011
`define OP_FENCE    7'b0001111
`define OP_SYSTEM   7'b1110011

// ---------------------------------------------------------------------------
// ALU operation = {alternate bit, funct3}. The alternate bit is instruction
// bit 30, which selects SUB over ADD and SRA over SRL. Using the instruction's
// own funct3 as the low bits keeps the decoder trivial.
// ---------------------------------------------------------------------------
`define ALU_ADD     4'b0000
`define ALU_SLL     4'b0001
`define ALU_SLT     4'b0010
`define ALU_SLTU    4'b0011
`define ALU_XOR     4'b0100
`define ALU_SRL     4'b0101
`define ALU_OR      4'b0110
`define ALU_AND     4'b0111
`define ALU_SUB     4'b1000
`define ALU_SRA     4'b1101

// ALU operand A source
`define A_RS1       2'd0
`define A_PC        2'd1        // AUIPC
`define A_ZERO      2'd2        // LUI (0 + imm)

// Immediate formats
`define IMM_I       3'd0
`define IMM_S       3'd1
`define IMM_B       3'd2
`define IMM_U       3'd3
`define IMM_J       3'd4

// Register write-back source
`define WB_ALU      2'd0        // ALU result
`define WB_MEM      2'd1        // load data
`define WB_PC4      2'd2        // link address for JAL/JALR
`define WB_MD       2'd3        // multiply/divide unit

// ---------------------------------------------------------------------------
// Memory map (also in tools/RvSim.java and sw/common/mmio.h)
// ---------------------------------------------------------------------------
//   0x0000_0000  on-chip RAM            (soc_single, soc_bram)
//   0x1000_0000  framebuffer 320x200x8  (soc_ddr, write-only)
//   0x1001_0000  palette 256 x 0x00RRGGBB (soc_ddr, write-only)
//   0x2000_0000  MMIO registers         (all SoCs, rv32_mmio.v)
//   0x8000_0000  64 MiB DDR window      (soc_ddr, cached)
`define ADDR_RAM_HI   4'h0      // addr[31:28] of on-chip RAM
`define ADDR_FB_HI    4'h1
`define ADDR_IO_HI    4'h2
`define ADDR_DDR_HI6  6'b100000 // addr[31:26] of the DDR window

`endif
