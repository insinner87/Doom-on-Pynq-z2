// rv32_branch_unit.v - conditional-branch comparator.
//
// PURPOSE
//   Decides whether a BEQ/BNE/BLT/BGE/BLTU/BGEU is taken. Kept separate from
//   the ALU so the comparison and the target-address adder can work in the
//   same cycle as the ALU.
//
// PORTS
//   f3      instruction funct3 (branch type)
//   a, b    rs1 and rs2 values
//   taken   1 = branch condition true
//
// TIMING
//   Purely combinational. The caller must AND 'taken' with "this is a branch".

module rv32_branch_unit (
    input  wire [2:0]  f3,
    input  wire [31:0] a,
    input  wire [31:0] b,
    output reg         taken
);
    always @* begin
        case (f3)
            3'b000:  taken = (a == b);                       // BEQ
            3'b001:  taken = (a != b);                       // BNE
            3'b100:  taken = ($signed(a) <  $signed(b));     // BLT
            3'b101:  taken = ($signed(a) >= $signed(b));     // BGE
            3'b110:  taken = (a <  b);                       // BLTU
            3'b111:  taken = (a >= b);                       // BGEU
            default: taken = 1'b0;                           // illegal, decoder flags it
        endcase
    end
endmodule
