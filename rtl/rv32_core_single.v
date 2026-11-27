// rv32_core_single.v - single-cycle RV32IM core (milestone 1, plus RV32M).
//
// PURPOSE
//   The simplest correct implementation: every instruction is fetched,
//   decoded, executed, and written back in one clock cycle. It serves as the
//   baseline that the five-stage pipeline is compared against.
//
// STRUCTURE
//   pc -> instruction memory (async) -> rv32_decoder + rv32_imm_gen
//      -> rv32_regfile (2 async reads) -> rv32_alu / rv32_branch_unit /
//      rv32_muldiv -> data memory (async) -> rv32_load_align -> regfile write
//
// PORTS
//   clk, rst          clock, synchronous active-high reset (pc <= RESET_PC)
//   i_addr            instruction address (= pc)
//   i_rdata           instruction word at i_addr, combinational (same cycle)
//   d_req             a load or store is being executed this cycle
//   d_we              ... and it is a store
//   d_addr            byte address (memory uses d_addr[31:2])
//   d_be, d_wdata     byte enables and lane-aligned store data
//   d_rdata           word at d_addr, combinational (same cycle)
//   advance           the current instruction completes at this clock edge.
//                     Memories/peripherals must only perform stores and
//                     read side effects (e.g. popping a FIFO) when this is 1.
//   retire_*          one record per completed instruction for the testbench
//                     commit log (see tools/RvSim.java for the format)
//   trap              the retiring instruction was illegal or misaligned
//                     (it was executed as a no-op)
//
// TIMING
//   One instruction per cycle, except RV32M instructions which hold the pc
//   (advance = 0) until rv32_muldiv says the result is ready (2 cycles for
//   multiplies, 34 for divides). Memories must be combinational-read, so the
//   whole fetch->execute->memory path is one long combinational path; that is
//   acceptable for milestone testing at 50 MHz with small LUT-RAM memories,
//   but is exactly why the pipelined core exists.

`include "rv32_defs.vh"

module rv32_core_single #(
    parameter [31:0] RESET_PC = 32'h0000_0000
) (
    input  wire        clk,
    input  wire        rst,

    output wire [31:0] i_addr,
    input  wire [31:0] i_rdata,

    output wire        d_req,
    output wire        d_we,
    output wire [31:0] d_addr,
    output wire [3:0]  d_be,
    output wire [31:0] d_wdata,
    input  wire [31:0] d_rdata,

    output wire        advance,

    output wire        retire_valid,
    output wire [31:0] retire_pc,
    output wire [31:0] retire_instr,
    output wire        retire_rd_we,
    output wire [4:0]  retire_rd,
    output wire [31:0] retire_rd_data,
    output wire        trap
);
    reg  [31:0] pc;
    wire [31:0] instr = i_rdata;
    assign i_addr = pc;

    // ---------------- decode ----------------
    wire        reg_we, uses_rs1, uses_rs2, b_imm, mem_re, mem_we;
    wire        is_branch, is_jal, is_jalr, is_md, illegal;
    wire [3:0]  alu_op;
    wire [1:0]  a_sel, wb_sel;
    wire [2:0]  imm_type;

    rv32_decoder u_dec (
        .instr(instr), .reg_we(reg_we), .uses_rs1(uses_rs1), .uses_rs2(uses_rs2),
        .alu_op(alu_op), .a_sel(a_sel), .b_imm(b_imm), .imm_type(imm_type),
        .wb_sel(wb_sel), .mem_re(mem_re), .mem_we(mem_we), .is_branch(is_branch),
        .is_jal(is_jal), .is_jalr(is_jalr), .is_md(is_md), .illegal(illegal)
    );

    wire [31:0] imm;
    rv32_imm_gen u_imm (.instr(instr), .imm_type(imm_type), .imm(imm));

    wire [4:0]  rd  = instr[11:7];
    wire [4:0]  rs1 = instr[19:15];
    wire [4:0]  rs2 = instr[24:20];
    wire [2:0]  f3  = instr[14:12];

    // ---------------- register file ----------------
    wire [31:0] rs1v, rs2v, wb_data;
    wire        rf_we;
    rv32_regfile #(.BYPASS(0)) u_rf (
        .clk(clk), .we(rf_we), .waddr(rd), .wdata(wb_data),
        .raddr1(rs1), .rdata1(rs1v), .raddr2(rs2), .rdata2(rs2v)
    );

    // ---------------- execute ----------------
    wire [31:0] alu_a = (a_sel == `A_PC)   ? pc   :
                        (a_sel == `A_ZERO) ? 32'd0 : rs1v;
    wire [31:0] alu_b = b_imm ? imm : rs2v;
    wire [31:0] alu_y;
    rv32_alu u_alu (.op(alu_op), .a(alu_a), .b(alu_b), .y(alu_y));

    wire taken;
    rv32_branch_unit u_br (.f3(f3), .a(rs1v), .b(rs2v), .taken(taken));

    wire        md_ready;
    wire [31:0] md_result;
    rv32_muldiv u_md (
        .clk(clk), .rst(rst), .valid(is_md && !rst), .advance(advance),
        .op(f3), .a(rs1v), .b(rs2v), .ready(md_ready), .result(md_result)
    );

    // ---------------- memory ----------------
    wire [3:0]  st_be;
    wire [31:0] st_data;
    wire        st_mis;
    rv32_store_align u_sta (.f3(f3[1:0]), .addr_lo(alu_y[1:0]), .data(rs2v),
                            .be(st_be), .wdata(st_data), .misalign(st_mis));

    wire [31:0] ld_data;
    wire        ld_mis;
    rv32_load_align u_lda (.f3(f3), .addr_lo(alu_y[1:0]), .word(d_rdata),
                           .data(ld_data), .misalign(ld_mis));

    wire mis = (mem_we && st_mis) || (mem_re && ld_mis);

    assign d_addr  = alu_y;
    assign d_req   = (mem_re || mem_we) && !mis && !rst;
    assign d_we    = mem_we && !mis && !rst;
    assign d_be    = st_be;
    assign d_wdata = st_data;

    // ---------------- write-back / next pc ----------------
    assign advance = !rst && !(is_md && !md_ready);

    assign wb_data = (wb_sel == `WB_MEM) ? ld_data   :
                     (wb_sel == `WB_PC4) ? pc + 32'd4 :
                     (wb_sel == `WB_MD)  ? md_result :
                                           alu_y;
    assign rf_we = advance && reg_we && !mis;

    wire [31:0] target  = (is_jalr ? rs1v : pc) + imm;
    wire        jump    = is_jal || is_jalr || (is_branch && taken);
    wire [31:0] next_pc = jump ? {target[31:1], 1'b0} : pc + 32'd4;

    always @(posedge clk) begin
        if (rst)          pc <= RESET_PC;
        else if (advance) pc <= next_pc;
    end

    // ---------------- retire record ----------------
    assign retire_valid   = advance;
    assign retire_pc      = pc;
    assign retire_instr   = instr;
    assign retire_rd_we   = rf_we && (rd != 5'd0);
    assign retire_rd      = rd;
    assign retire_rd_data = wb_data;
    assign trap           = advance && (illegal || mis);
endmodule
