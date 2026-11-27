// rv32i_core.v
// Single-cycle RV32I processor core (milestone 1).
//
// Supported instructions:
//   LUI, AUIPC, JAL, JALR, BEQ/BNE/BLT/BGE/BLTU/BGEU,
//   LW, SW, ADDI/SLTI/SLTIU/XORI/ORI/ANDI/SLLI/SRLI/SRAI,
//   ADD/SUB/SLL/SLT/SLTU/XOR/SRL/SRA/OR/AND.
//
// Memory-mapped output: a word store to address 0x1000 updates `led`.
// Instruction and data memories are word-addressed block RAM arrays.
// Program is loaded from a hex file (one 32-bit word per line) at start-up.

module rv32i_core #(
    parameter MEM_WORDS = 256,            // words in instruction and data memory (power of 2)
    parameter INIT_HEX  = "prog.hex"      // program image loaded into instruction memory
) (
    input  wire        clk,
    input  wire        rst,               // synchronous, active high
    output reg  [31:0] led                // written by SW to address 0x1000
);

    localparam AW = $clog2(MEM_WORDS);

    // Opcodes (instruction bits [6:0])
    localparam [6:0] OP_LUI    = 7'b0110111,
                     OP_AUIPC  = 7'b0010111,
                     OP_JAL    = 7'b1101111,
                     OP_JALR   = 7'b1100111,
                     OP_BRANCH = 7'b1100011,
                     OP_LOAD   = 7'b0000011,
                     OP_STORE  = 7'b0100011,
                     OP_IMM    = 7'b0010011,
                     OP_REG    = 7'b0110011;

    reg [31:0] imem [0:MEM_WORDS-1];      // instruction memory
    reg [31:0] dmem [0:MEM_WORDS-1];      // data memory
    reg [31:0] rf   [0:31];               // register file, x0 is always 0
    reg [31:0] pc;

    integer i;
    initial begin
        for (i = 0; i < 32; i = i + 1) rf[i] = 32'd0;
        for (i = 0; i < MEM_WORDS; i = i + 1) dmem[i] = 32'd0;
        $readmemh(INIT_HEX, imem);
    end

    // ---------------- Fetch and decode ----------------
    wire [31:0] inst   = imem[pc[AW+1:2]];
    wire [6:0]  opcode = inst[6:0];
    wire [4:0]  rd     = inst[11:7];
    wire [2:0]  f3     = inst[14:12];
    wire [4:0]  rs1    = inst[19:15];
    wire [4:0]  rs2    = inst[24:20];
    wire        f7b5   = inst[30];         // selects SUB and SRA

    // Immediates, sign-extended
    wire [31:0] immI = {{20{inst[31]}}, inst[31:20]};
    wire [31:0] immS = {{20{inst[31]}}, inst[31:25], inst[11:7]};
    wire [31:0] immB = {{19{inst[31]}}, inst[31], inst[7], inst[30:25], inst[11:8], 1'b0};
    wire [31:0] immU = {inst[31:12], 12'b0};
    wire [31:0] immJ = {{11{inst[31]}}, inst[31], inst[19:12], inst[20], inst[30:21], 1'b0};

    // Register reads (x0 reads as zero)
    wire [31:0] rs1v = (rs1 == 5'd0) ? 32'd0 : rf[rs1];
    wire [31:0] rs2v = (rs2 == 5'd0) ? 32'd0 : rf[rs2];

    // ---------------- ALU ----------------
    // Second operand: register for OP, immediate for OP-IMM and address calculation
    wire [31:0] opb   = (opcode == OP_REG) ? rs2v : immI;
    wire [4:0]  shamt = opb[4:0];
    reg  [31:0] alu;

    always @* begin
        case (f3)
            3'b000: alu = (opcode == OP_REG && f7b5) ? (rs1v - opb) : (rs1v + opb); // SUB / ADD / ADDI
            3'b001: alu = rs1v << shamt;                                               // SLL / SLLI
            3'b010: alu = ($signed(rs1v) < $signed(opb)) ? 32'd1 : 32'd0;              // SLT / SLTI
            3'b011: alu = (rs1v < opb) ? 32'd1 : 32'd0;                                // SLTU / SLTIU
            3'b100: alu = rs1v ^ opb;                                                  // XOR / XORI
            3'b101: alu = f7b5 ? ($signed(rs1v) >>> shamt) : (rs1v >> shamt);          // SRA / SRL
            3'b110: alu = rs1v | opb;                                                  // OR / ORI
            3'b111: alu = rs1v & opb;                                                  // AND / ANDI
        endcase
    end

    // ---------------- Branch condition ----------------
    reg taken;
    always @* begin
        case (f3)
            3'b000: taken = (rs1v == rs2v);                       // BEQ
            3'b001: taken = (rs1v != rs2v);                       // BNE
            3'b100: taken = ($signed(rs1v) <  $signed(rs2v));    // BLT
            3'b101: taken = ($signed(rs1v) >= $signed(rs2v));    // BGE
            3'b110: taken = (rs1v <  rs2v);                       // BLTU
            3'b111: taken = (rs1v >= rs2v);                       // BGEU
            default: taken = 1'b0;
        endcase
    end

    // ---------------- Memory access ----------------
    wire [31:0] ldaddr = rs1v + immI;
    wire [31:0] staddr = rs1v + immS;
    wire [31:0] dload  = dmem[ldaddr[AW+1:2]];

    // ---------------- Write-back and next PC ----------------
    wire [31:0] pc4 = pc + 32'd4;
    reg  [31:0] wb;
    reg         wen;

    always @* begin
        wen = 1'b0;
        wb  = 32'd0;
        case (opcode)
            OP_LUI:    begin wen = 1'b1; wb = immU;        end
            OP_AUIPC:  begin wen = 1'b1; wb = pc + immU;   end
            OP_JAL:    begin wen = 1'b1; wb = pc4;         end
            OP_JALR:   begin wen = 1'b1; wb = pc4;         end
            OP_LOAD:   begin wen = 1'b1; wb = dload;       end
            OP_IMM:    begin wen = 1'b1; wb = alu;         end
            OP_REG:    begin wen = 1'b1; wb = alu;         end
            default:   ;
        endcase
    end

    wire [31:0] next_pc =
        (opcode == OP_JAL)                        ? (pc + immJ)               :
        (opcode == OP_JALR)                       ? ((rs1v + immI) & ~32'd1)  :
        (opcode == OP_BRANCH && taken)            ? (pc + immB)               :
                                                    pc4;

    // ---------------- State update ----------------
    always @(posedge clk) begin
        if (rst) begin
            pc  <= 32'd0;
            led <= 32'd0;
        end else begin
            pc <= next_pc;
            if (wen && rd != 5'd0)
                rf[rd] <= wb;
            if (opcode == OP_STORE && f3 == 3'b010) begin      // SW
                if (staddr == 32'h0000_1000)
                    led <= rs2v;                               // memory-mapped LED register
                else
                    dmem[staddr[AW+1:2]] <= rs2v;
            end
        end
    end

endmodule
