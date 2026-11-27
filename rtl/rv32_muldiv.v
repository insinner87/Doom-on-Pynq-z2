// rv32_muldiv.v - RV32M multiply/divide unit (hardware).
//
// PURPOSE
//   Executes MUL, MULH, MULHSU, MULHU, DIV, DIVU, REM, REMU.
//
// PORTS
//   clk, rst   clock, synchronous active-high reset
//   valid      an M instruction is waiting in the issuing stage (EX of the
//              pipeline, or the only stage of the single-cycle core). It must
//              stay asserted, with stable op/a/b, until 'ready' is seen with
//              'advance'. (Both cores freeze the issuing stage while the unit
//              is busy, which guarantees this.)
//   advance    the issuing stage moves on this cycle, i.e. the result is
//              consumed; the unit returns to idle
//   op         funct3 of the instruction (000 MUL ... 111 REMU)
//   a, b       rs1, rs2
//   ready      'result' is valid this cycle
//   result     32-bit result
//
// TIMING
//   * MUL/MULH/MULHSU/MULHU: 2 cycles after 'valid' rises (operands are
//     registered, then the 33x33 signed product is registered). Splitting it
//     like this keeps the DSP multiplier off the pipeline's critical path.
//   * Fast path: the full 64-bit product of the last multiply is remembered.
//     A following multiply with the same operands (Doom's FixedMul compiles to
//     a MULH + MUL pair on the same registers) is ready in the same cycle.
//   * DIV/DIVU/REM/REMU: 34 cycles: setup, 32 iterations of a radix-2
//     restoring divider on magnitudes, then a sign-fix cycle.
//   Division by zero and signed overflow follow the RISC-V spec exactly:
//     x / 0 = -1 (all ones), x % 0 = x, (-2^31) / -1 = -2^31, (-2^31) % -1 = 0.

module rv32_muldiv (
    input  wire        clk,
    input  wire        rst,
    input  wire        valid,
    input  wire        advance,
    input  wire [2:0]  op,
    input  wire [31:0] a,
    input  wire [31:0] b,
    output wire        ready,
    output wire [31:0] result
);
    localparam S_IDLE = 3'd0, S_MUL = 3'd1, S_DIV = 3'd2, S_FIX = 3'd3, S_DONE = 3'd4;

    reg [2:0]  state;
    reg [2:0]  op_q;
    reg [31:0] result_q;

    // ---------------- multiplier ----------------
    // Operands extended to 33 bits so one signed multiplier covers all cases:
    // a is sign-extended for MULH/MULHSU, b for MULH only. MUL (low half) is
    // the same for every signedness; we compute it as signed x signed so a
    // following MULH on the same operands can reuse the product.
    wire a_signed = (op == 3'b000) || (op == 3'b001) || (op == 3'b010);
    wire b_signed = (op == 3'b000) || (op == 3'b001);
    reg  [32:0] ma, mb;                  // registered multiplier operands
    reg  [65:0] prod;                    // registered product
    reg  [31:0] last_a, last_b;          // operands that produced 'prod'
    reg  [1:0]  last_mode;               // {a_signed, b_signed} of 'prod'
    reg         prod_valid;

    // Same operands as last time? MUL accepts any previous mode (low bits are
    // identical); MULH/MULHSU/MULHU need the same signedness.
    wire same_ops = prod_valid && (a == last_a) && (b == last_b) &&
                    ((op == 3'b000) || (last_mode == {a_signed, b_signed}));
    wire fast     = (state == S_IDLE) && valid && !op[2] && same_ops;
    wire [31:0] fast_result = (op == 3'b000) ? prod[31:0] : prod[63:32];

    // ---------------- divider ----------------
    reg  [31:0] quo;                     // quotient bits / dividend being shifted
    reg  [32:0] rem;                     // partial remainder
    reg  [31:0] dvs;                     // divisor magnitude
    reg  [5:0]  count;
    reg         neg_q, neg_r, div_zero;
    reg  [31:0] a_orig;
    wire        div_signed = !op[0];     // DIV/REM have funct3 bit0 = 0

    wire [32:0] rem_sh = {rem[31:0], quo[31]};
    wire [32:0] diff   = rem_sh - {1'b0, dvs};

    // Multiplies take their result straight from the product register;
    // divides from result_q (written in S_FIX).
    wire [31:0] mul_result = (op_q == 3'b000) ? prod[31:0] : prod[63:32];

    assign ready  = (state == S_DONE) || fast;
    assign result = fast ? fast_result : (op_q[2] ? result_q : mul_result);

    always @(posedge clk) begin
        if (rst) begin
            state      <= S_IDLE;
            prod_valid <= 1'b0;
        end else begin
            case (state)
                S_IDLE: if (valid && !fast) begin
                    op_q <= op;
                    if (!op[2]) begin
                        ma        <= {a_signed & a[31], a};
                        mb        <= {b_signed & b[31], b};
                        last_a    <= a;
                        last_b    <= b;
                        last_mode <= {a_signed, b_signed};
                        prod_valid <= 1'b0;
                        state     <= S_MUL;
                    end else begin
                        // Divide magnitudes; remember the result signs.
                        neg_q    <= div_signed & (a[31] ^ b[31]);
                        neg_r    <= div_signed & a[31];
                        div_zero <= (b == 32'd0);
                        a_orig   <= a;
                        quo      <= (div_signed & a[31]) ? -a : a;
                        dvs      <= (div_signed & b[31]) ? -b : b;
                        rem      <= 33'd0;
                        count    <= 6'd32;
                        state    <= S_DIV;
                    end
                end else if (fast && advance) begin
                    state <= S_IDLE;            // result consumed this cycle
                end
                S_MUL: begin
                    prod       <= $signed(ma) * $signed(mb);
                    prod_valid <= 1'b1;
                    state      <= S_DONE;
                end
                S_DIV: begin
                    // One restoring-division step per cycle.
                    if (!diff[32]) begin
                        rem <= diff;
                        quo <= {quo[30:0], 1'b1};
                    end else begin
                        rem <= rem_sh;
                        quo <= {quo[30:0], 1'b0};
                    end
                    count <= count - 6'd1;
                    if (count == 6'd1) state <= S_FIX;
                end
                S_FIX: begin
                    if (div_zero) begin
                        result_q <= op_q[1] ? a_orig : 32'hFFFF_FFFF;    // REM : DIV
                    end else if (op_q[1]) begin
                        result_q <= neg_r ? -rem[31:0] : rem[31:0];     // REM/REMU
                    end else begin
                        result_q <= neg_q ? -quo : quo;                  // DIV/DIVU
                    end
                    state <= S_DONE;
                end
                S_DONE: if (advance) state <= S_IDLE;
                default: state <= S_IDLE;
            endcase
        end
    end
endmodule
