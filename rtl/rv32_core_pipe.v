// rv32_core_pipe.v - five-stage pipelined RV32IM core (milestones 3-7).
//
// PURPOSE
//   The core that runs Doom. Classic IF / ID / EX / MEM / WB pipeline with
//   full forwarding, a one-cycle load-use stall, branches resolved in EX with
//   a one-instruction flush, and stall inputs so it can run from caches.
//
// STAGES
//   IF   The fetch address is presented to the instruction memory/cache. The
//        memory has a registered output, so the instruction arrives in ID.
//   ID   Decode (rv32_decoder), register read (rv32_regfile with write
//        bypass), immediate generation, load-use hazard detection.
//   EX   Forwarding muxes, ALU, branch comparison and target, jumps,
//        multiply/divide unit, store-data alignment. The data address is
//        presented to the data memory/cache here (registered output again).
//   MEM  Load data arrives; stores are performed at the end of this stage.
//   WB   Load data alignment/extension, register write, retire record.
//
// HAZARDS
//   * Forwarding into EX from MEM (ALU/link/mul-div result) and from WB
//     (any result, including load data). The register file bypass covers WB
//     -> ID.
//   * Load-use: a load in EX whose rd is a source of the instruction in ID
//     freezes IF/ID for one cycle and sends a bubble into EX.
//   * Control: branches and jumps are resolved in EX ("predict not taken").
//     When taken, the single wrong-path instruction in ID is squashed and the
//     target address is presented to the instruction memory in that same
//     cycle, so a taken branch costs one cycle.
//   * Structural / memory stalls: i_stall (instruction miss), d_stall (data
//     miss) and a busy multiply/divide freeze the whole pipeline. While
//     frozen, every stage holds its contents.
//
// MEMORY INTERFACES (both use "address now, data next cycle")
//   Instruction side:
//     i_addr   address presented this cycle; i_req = 0 only during reset
//     i_rdata  instruction for the address presented in the previous cycle
//     i_stall  i_rdata is not valid yet (cache miss); the core re-presents
//              the same address until it drops
//   Data side:
//     d_pre_addr / d_pre_req   address of the access that will be in MEM
//              next cycle (the EX-stage access, or the current MEM access
//              again when the pipeline is frozen). Synchronous memories read
//              this address so the data is ready in MEM.
//     d_addr, d_req, d_we, d_be, d_wdata   the access currently in MEM
//     d_rdata  word read for the MEM access (raw, aligned by the core)
//     d_stall  the MEM access cannot complete this cycle
//     advance  the MEM access completes at this clock edge. Stores and read
//              side effects (MMIO FIFO pops) must only happen when it is 1.
//
// TIMING
//   CPI = 1 except: taken branch/jump +1, load-use +1, multiply +2 (0 if the
//   same operands were just multiplied), divide +34, cache misses.
//   Critical paths: forwarding mux -> branch compare -> next-pc mux ->
//   instruction-memory address; and forwarding -> ALU -> data address.
//
// RETIRE PORTS
//   One record per instruction leaving WB, in the commit-log format of
//   tools/RvSim.java (stores included), plus trap for illegal/misaligned.

`include "rv32_defs.vh"

module rv32_core_pipe #(
    parameter [31:0] RESET_PC = 32'h0000_0000
) (
    input  wire        clk,
    input  wire        rst,

    output wire [31:0] i_addr,
    output wire        i_req,
    input  wire [31:0] i_rdata,
    input  wire        i_stall,

    output wire [31:0] d_pre_addr,
    output wire        d_pre_req,
    output wire [31:0] d_addr,
    output wire        d_req,
    output wire        d_we,
    output wire [3:0]  d_be,
    output wire [31:0] d_wdata,
    input  wire [31:0] d_rdata,
    input  wire        d_stall,
    output wire        advance,

    output wire        retire_valid,
    output wire [31:0] retire_pc,
    output wire [31:0] retire_instr,
    output wire        retire_rd_we,
    output wire [4:0]  retire_rd,
    output wire [31:0] retire_rd_data,
    output wire        retire_st,
    output wire [31:0] retire_st_addr,
    output wire [31:0] retire_st_data,
    output wire [3:0]  retire_st_be,
    output wire        trap
);
    // =====================================================================
    // Pipeline control signals (defined further down)
    // =====================================================================
    wire stall_all;     // freeze every stage (memory miss or mul/div busy)
    wire stall_lu;      // load-use: freeze IF/ID, bubble into EX
    wire ex_redirect;   // taken branch / jump in EX
    wire [31:0] ex_target;

    // =====================================================================
    // IF / ID
    // =====================================================================
    reg  [31:0] pc_d;           // pc of the instruction in ID
    reg         d_valid;        // ID holds a real instruction

    // Next fetch address. When ID must hold, re-present its own address so
    // the synchronous memory outputs the same instruction again.
    wire        hold_d  = stall_all || stall_lu;
    wire [31:0] next_pc = ex_redirect ? ex_target : (pc_d + 32'd4);
    assign i_addr = hold_d ? pc_d : next_pc;
    assign i_req  = !rst;

    always @(posedge clk) begin
        if (rst) begin
            pc_d    <= RESET_PC - 32'd4;   // so the first fetch is RESET_PC
            d_valid <= 1'b0;
        end else if (!hold_d) begin
            pc_d    <= i_addr;
            d_valid <= 1'b1;
        end
    end

    wire [31:0] instr_d = i_rdata;

    // ---- decode ----
    wire        dc_reg_we, dc_uses_rs1, dc_uses_rs2, dc_b_imm, dc_mem_re, dc_mem_we;
    wire        dc_is_branch, dc_is_jal, dc_is_jalr, dc_is_md, dc_illegal;
    wire [3:0]  dc_alu_op;
    wire [1:0]  dc_a_sel, dc_wb_sel;
    wire [2:0]  dc_imm_type;

    rv32_decoder u_dec (
        .instr(instr_d), .reg_we(dc_reg_we), .uses_rs1(dc_uses_rs1), .uses_rs2(dc_uses_rs2),
        .alu_op(dc_alu_op), .a_sel(dc_a_sel), .b_imm(dc_b_imm), .imm_type(dc_imm_type),
        .wb_sel(dc_wb_sel), .mem_re(dc_mem_re), .mem_we(dc_mem_we), .is_branch(dc_is_branch),
        .is_jal(dc_is_jal), .is_jalr(dc_is_jalr), .is_md(dc_is_md), .illegal(dc_illegal)
    );

    wire [31:0] imm_d;
    rv32_imm_gen u_imm (.instr(instr_d), .imm_type(dc_imm_type), .imm(imm_d));

    wire [4:0] rs1_d = instr_d[19:15];
    wire [4:0] rs2_d = instr_d[24:20];
    wire [4:0] rd_d  = instr_d[11:7];

    // ---- register file (written by WB, bypassed to ID) ----
    wire        wb_we;
    wire [4:0]  wb_rd;
    wire [31:0] wb_value;
    wire [31:0] rs1v_d, rs2v_d;
    rv32_regfile #(.BYPASS(1)) u_rf (
        .clk(clk), .we(wb_we), .waddr(wb_rd), .wdata(wb_value),
        .raddr1(rs1_d), .rdata1(rs1v_d), .raddr2(rs2_d), .rdata2(rs2v_d)
    );

    // =====================================================================
    // ID / EX register
    // =====================================================================
    reg         ex_valid;
    reg  [31:0] ex_pc, ex_instr, ex_imm, ex_rs1v, ex_rs2v;
    reg  [4:0]  ex_rs1, ex_rs2, ex_rd;
    reg         ex_reg_we, ex_b_imm, ex_mem_re, ex_mem_we;
    reg         ex_is_branch, ex_is_jal, ex_is_jalr, ex_is_md, ex_illegal;
    reg  [3:0]  ex_alu_op;
    reg  [1:0]  ex_a_sel, ex_wb_sel;

    // Load-use hazard: the EX instruction is a load whose result the ID
    // instruction needs next cycle (it would only be available from WB).
    assign stall_lu = d_valid && ex_valid && ex_mem_re && (ex_rd != 5'd0) &&
                      ((dc_uses_rs1 && rs1_d == ex_rd) || (dc_uses_rs2 && rs2_d == ex_rd));

    always @(posedge clk) begin
        if (rst) begin
            ex_valid <= 1'b0;
        end else if (!stall_all) begin
            // A bubble goes into EX on a load-use stall, and the ID
            // instruction is squashed when EX redirects the fetch.
            ex_valid     <= d_valid && !stall_lu && !ex_redirect;
            ex_pc        <= pc_d;
            ex_instr     <= instr_d;
            ex_imm       <= imm_d;
            ex_rs1v      <= rs1v_d;
            ex_rs2v      <= rs2v_d;
            ex_rs1       <= rs1_d;
            ex_rs2       <= rs2_d;
            ex_rd        <= rd_d;
            ex_reg_we    <= dc_reg_we;
            ex_b_imm     <= dc_b_imm;
            ex_mem_re    <= dc_mem_re;
            ex_mem_we    <= dc_mem_we;
            ex_is_branch <= dc_is_branch;
            ex_is_jal    <= dc_is_jal;
            ex_is_jalr   <= dc_is_jalr;
            ex_is_md     <= dc_is_md;
            ex_illegal   <= dc_illegal;
            ex_alu_op    <= dc_alu_op;
            ex_a_sel     <= dc_a_sel;
            ex_wb_sel    <= dc_wb_sel;
        end
    end

    // =====================================================================
    // EX
    // =====================================================================
    // MEM-stage registers needed for forwarding (declared here).
    reg         m_valid, m_reg_we;
    reg  [4:0]  m_rd;
    reg  [31:0] m_result;

    wire [2:0]  ex_f3 = ex_instr[14:12];

    // Forwarding: newest value wins (MEM before WB). A load never sits in MEM
    // with a dependent in EX thanks to the load-use stall, so m_result is
    // always a computed value when selected.
    wire fwd_a_m = m_valid && m_reg_we && (m_rd != 5'd0) && (m_rd == ex_rs1);
    wire fwd_a_w = wb_we && (wb_rd == ex_rs1);
    wire fwd_b_m = m_valid && m_reg_we && (m_rd != 5'd0) && (m_rd == ex_rs2);
    wire fwd_b_w = wb_we && (wb_rd == ex_rs2);

    wire [31:0] fa = fwd_a_m ? m_result : fwd_a_w ? wb_value : ex_rs1v;
    wire [31:0] fb = fwd_b_m ? m_result : fwd_b_w ? wb_value : ex_rs2v;

    wire [31:0] alu_a = (ex_a_sel == `A_PC)   ? ex_pc :
                        (ex_a_sel == `A_ZERO) ? 32'd0 : fa;
    wire [31:0] alu_b = ex_b_imm ? ex_imm : fb;
    wire [31:0] alu_y;
    rv32_alu u_alu (.op(ex_alu_op), .a(alu_a), .b(alu_b), .y(alu_y));

    wire br_taken;
    rv32_branch_unit u_br (.f3(ex_f3), .a(fa), .b(fb), .taken(br_taken));

    wire [31:0] tgt_sum = (ex_is_jalr ? fa : ex_pc) + ex_imm;
    assign ex_target   = {tgt_sum[31:1], 1'b0};
    assign ex_redirect = ex_valid && (ex_is_jal || ex_is_jalr || (ex_is_branch && br_taken));

    // Multiply / divide
    wire        md_ready;
    wire [31:0] md_result;
    wire        md_valid = ex_valid && ex_is_md;
    rv32_muldiv u_md (
        .clk(clk), .rst(rst), .valid(md_valid), .advance(!stall_all),
        .op(ex_f3), .a(fa), .b(fb), .ready(md_ready), .result(md_result)
    );

    // Store data / byte enables, load misalignment check
    wire [3:0]  st_be;
    wire [31:0] st_data;
    wire        st_mis;
    rv32_store_align u_sta (.f3(ex_f3[1:0]), .addr_lo(alu_y[1:0]), .data(fb),
                            .be(st_be), .wdata(st_data), .misalign(st_mis));
    wire ld_mis = (ex_f3[1:0] == 2'b01 && alu_y[0]) || (ex_f3[1:0] == 2'b10 && alu_y[1:0] != 2'b00);
    wire ex_mis = (ex_mem_we && st_mis) || (ex_mem_re && ld_mis);

    wire [31:0] ex_result = (ex_wb_sel == `WB_PC4) ? ex_pc + 32'd4 :
                            (ex_wb_sel == `WB_MD)  ? md_result     : alu_y;
    wire ex_mem_req = ex_valid && (ex_mem_re || ex_mem_we) && !ex_mis;

    // =====================================================================
    // EX / MEM register
    // =====================================================================
    reg  [31:0] m_pc, m_instr, m_addr, m_wdata;
    reg  [3:0]  m_be;
    reg  [2:0]  m_f3;
    reg         m_mem_re, m_mem_we, m_trap;

    always @(posedge clk) begin
        if (rst) begin
            m_valid <= 1'b0;
        end else if (!stall_all) begin
            m_valid  <= ex_valid;
            m_pc     <= ex_pc;
            m_instr  <= ex_instr;
            m_rd     <= ex_rd;
            m_reg_we <= ex_reg_we && !ex_mis;
            m_result <= ex_result;
            m_addr   <= alu_y;
            m_wdata  <= st_data;
            m_be     <= st_be;
            m_f3     <= ex_f3;
            m_mem_re <= ex_mem_re && !ex_mis;
            m_mem_we <= ex_mem_we && !ex_mis;
            m_trap   <= ex_illegal || ex_mis;
        end
    end

    // =====================================================================
    // MEM
    // =====================================================================
    assign d_addr     = m_addr;
    assign d_req      = m_valid && (m_mem_re || m_mem_we);
    assign d_we       = m_valid && m_mem_we;
    assign d_be       = m_be;
    assign d_wdata    = m_wdata;
    assign d_pre_addr = stall_all ? m_addr : alu_y;
    assign d_pre_req  = stall_all ? d_req  : ex_mem_req;

    assign stall_all = i_stall || d_stall || (md_valid && !md_ready);
    assign advance   = !stall_all;

    // =====================================================================
    // MEM / WB register
    // =====================================================================
    reg         w_valid, w_reg_we, w_is_load, w_trap, w_st;
    reg  [4:0]  w_rd;
    reg  [31:0] w_pc, w_instr, w_result, w_raw, w_st_addr, w_st_data;
    reg  [2:0]  w_f3;
    reg  [1:0]  w_addr_lo;
    reg  [3:0]  w_st_be;

    always @(posedge clk) begin
        if (rst) begin
            w_valid <= 1'b0;
        end else if (!stall_all) begin
            w_valid   <= m_valid;
            w_pc      <= m_pc;
            w_instr   <= m_instr;
            w_rd      <= m_rd;
            w_reg_we  <= m_reg_we;
            w_is_load <= m_mem_re;
            w_result  <= m_result;
            w_raw     <= d_rdata;
            w_f3      <= m_f3;
            w_addr_lo <= m_addr[1:0];
            w_trap    <= m_trap;
            w_st      <= m_mem_we;
            w_st_addr <= {m_addr[31:2], 2'b00};
            w_st_data <= m_wdata & {{8{m_be[3]}}, {8{m_be[2]}}, {8{m_be[1]}}, {8{m_be[0]}}};
            w_st_be   <= m_be;
        end
    end

    // =====================================================================
    // WB
    // =====================================================================
    wire [31:0] ld_value;
    wire        ld_mis_unused;
    rv32_load_align u_lda (.f3(w_f3), .addr_lo(w_addr_lo), .word(w_raw),
                           .data(ld_value), .misalign(ld_mis_unused));

    assign wb_value = w_is_load ? ld_value : w_result;
    assign wb_we    = w_valid && w_reg_we && (w_rd != 5'd0);
    assign wb_rd    = w_rd;

    // Retire: WB is "consumed" when the pipeline advances.
    assign retire_valid   = w_valid && !stall_all;
    assign retire_pc      = w_pc;
    assign retire_instr   = w_instr;
    assign retire_rd_we   = wb_we;
    assign retire_rd      = w_rd;
    assign retire_rd_data = wb_value;
    assign retire_st      = w_st;
    assign retire_st_addr = w_st_addr;
    assign retire_st_data = w_st_data;
    assign retire_st_be   = w_st_be;
    assign trap           = retire_valid && w_trap;
endmodule
