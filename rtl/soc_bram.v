// soc_bram.v - system around the pipelined core using on-chip block RAM
// (milestones 3 and 4).
//
// PURPOSE
//   rv32_core_pipe + instruction RAM + data RAM + MMIO. Same memory map and
//   ports as soc_single, so the same programs and testbench run on both and
//   their commit logs can be compared.
//
// MEMORY ORGANISATION
//   A block RAM has at most two ports, but the pipeline needs three accesses
//   per cycle (instruction read, data read, data write). So the 64 KiB
//   program image is loaded into TWO simple-dual-port RAMs:
//     u_imem  read port = instruction fetch            (never written)
//     u_dmem  read port = loads, write port = stores
//   Code is never written at run time, so the two copies stay consistent for
//   everything the core executes. (Self-modifying code is not supported.)
//
// STORE -> LOAD COLLISION
//   A load in EX reads u_dmem in the same cycle a store in MEM writes it. If
//   both touch the same word the read returns stale data (and on real block
//   RAM the result is undefined). We detect that case and stall the load one
//   cycle in MEM, during which the RAM is re-read with the load's address.
//
// PORTS
//   As soc_single. st_* report the store of the *retiring* instruction so
//   the commit log lines up with the ISS.
//
// TIMING
//   Single clock domain; all RAM outputs registered.

`include "rv32_defs.vh"

module soc_bram #(
    parameter RAM_WORDS = 16384,          // 64 KiB per copy
    parameter INIT_HEX  = "",
    parameter US_DIV    = 50
) (
    input  wire        clk,
    input  wire        rst,
    output wire [3:0]  leds,
    input  wire [3:0]  btns,
    input  wire [1:0]  sws,
    output wire        con_valid,
    output wire [7:0]  con_data,
    output wire        exit_valid,
    output wire [31:0] exit_code,

    output wire        retire_valid,
    output wire [31:0] retire_pc,
    output wire [31:0] retire_instr,
    output wire        retire_rd_we,
    output wire [4:0]  retire_rd,
    output wire [31:0] retire_rd_data,
    output wire        trap,
    output wire        st_valid,
    output wire [31:0] st_addr,
    output wire [31:0] st_data,
    output wire [3:0]  st_be
);
    localparam AW = $clog2(RAM_WORDS);

    wire [31:0] i_addr, i_rdata;
    wire        i_req;
    wire [31:0] d_pre_addr, d_addr, d_wdata, d_rdata;
    wire        d_pre_req, d_req, d_we, d_stall, advance;
    wire [3:0]  d_be;

    rv32_core_pipe #(.RESET_PC(32'h0)) u_core (
        .clk(clk), .rst(rst),
        .i_addr(i_addr), .i_req(i_req), .i_rdata(i_rdata), .i_stall(1'b0),
        .d_pre_addr(d_pre_addr), .d_pre_req(d_pre_req),
        .d_addr(d_addr), .d_req(d_req), .d_we(d_we), .d_be(d_be), .d_wdata(d_wdata),
        .d_rdata(d_rdata), .d_stall(d_stall), .advance(advance),
        .retire_valid(retire_valid), .retire_pc(retire_pc), .retire_instr(retire_instr),
        .retire_rd_we(retire_rd_we), .retire_rd(retire_rd), .retire_rd_data(retire_rd_data),
        .retire_st(st_valid), .retire_st_addr(st_addr), .retire_st_data(st_data),
        .retire_st_be(st_be), .trap(trap)
    );

    // ---------------- instruction RAM ----------------
    rv32_ram_sdp #(.WIDTH(32), .DEPTH(RAM_WORDS), .NB(4), .INIT_HEX(INIT_HEX)) u_imem (
        .wclk(clk), .we(4'b0000), .waddr({AW{1'b0}}), .wdata(32'd0),
        .rclk(clk), .re(1'b1), .raddr(i_addr[AW+1:2]), .rdata(i_rdata)
    );

    // ---------------- data RAM ----------------
    wire m_sel_ram   = (d_addr[31:28] == `ADDR_RAM_HI);
    wire m_sel_io    = (d_addr[31:28] == `ADDR_IO_HI);
    wire pre_sel_ram = (d_pre_addr[31:28] == `ADDR_RAM_HI);

    wire        ram_write = d_we && m_sel_ram && advance;
    wire [31:0] ram_rdata;

    rv32_ram_sdp #(.WIDTH(32), .DEPTH(RAM_WORDS), .NB(4), .INIT_HEX(INIT_HEX)) u_dmem (
        .wclk(clk), .we(ram_write ? d_be : 4'b0000), .waddr(d_addr[AW+1:2]), .wdata(d_wdata),
        .rclk(clk), .re(1'b1), .raddr(d_pre_addr[AW+1:2]), .rdata(ram_rdata)
    );

    // Collision: this cycle's write hits the word being read for next cycle.
    reg coll_q;
    always @(posedge clk) begin
        if (rst) coll_q <= 1'b0;
        else     coll_q <= ram_write && d_pre_req && pre_sel_ram &&
                           (d_pre_addr[AW+1:2] == d_addr[AW+1:2]);
    end
    assign d_stall = coll_q;

    // ---------------- MMIO ----------------
    wire [31:0] io_rdata;
    wire        unused_present;
    rv32_mmio #(.US_DIV(US_DIV)) u_io (
        .clk(clk), .rst(rst),
        .req(d_req && m_sel_io), .we(d_we), .addr(d_addr), .be(d_be), .wdata(d_wdata),
        .advance(advance), .rdata(io_rdata),
        .leds(leds), .btns(btns), .sws(sws),
        .con_valid(con_valid), .con_data(con_data),
        .exit_valid(exit_valid), .exit_code(exit_code), .present(unused_present),
        .key_push(1'b0), .key_data(9'd0), .vsync_count(32'd0)
    );

    assign d_rdata = m_sel_io ? io_rdata : ram_rdata;
endmodule
