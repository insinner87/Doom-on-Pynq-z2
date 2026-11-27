// soc_single.v - system around the single-cycle core (milestones 1 and 2).
//
// PURPOSE
//   rv32_core_single + unified on-chip RAM (rv32_ram_async) at 0x0000_0000 +
//   MMIO block (rv32_mmio) at 0x2000_0000. Used by the milestone 1/2
//   testbench and by the stand-alone LED-blink bitstream (top_blink.v).
//
// PORTS
//   clk, rst            CPU clock, synchronous active-high reset
//   leds, btns, sws     board I/O through the MMIO block
//   con_valid/con_data  console character pulses (testbench prints them)
//   exit_valid/code     EXIT register write pulse (testbench ends the run)
//   retire_*, trap      commit-log record from the core (testbench only)
//
// TIMING
//   Everything is single-cycle; see rv32_core_single.v.

`include "rv32_defs.vh"

module soc_single #(
    parameter RAM_WORDS = 16384,          // 64 KiB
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
    // store info of the current instruction, for the commit log
    output wire        st_valid,
    output wire [31:0] st_addr,
    output wire [31:0] st_data,
    output wire [3:0]  st_be
);
    wire [31:0] i_addr, i_rdata, d_addr, d_wdata, d_rdata;
    wire        d_req, d_we, advance;
    wire [3:0]  d_be;

    rv32_core_single #(.RESET_PC(32'h0)) u_core (
        .clk(clk), .rst(rst),
        .i_addr(i_addr), .i_rdata(i_rdata),
        .d_req(d_req), .d_we(d_we), .d_addr(d_addr), .d_be(d_be),
        .d_wdata(d_wdata), .d_rdata(d_rdata), .advance(advance),
        .retire_valid(retire_valid), .retire_pc(retire_pc), .retire_instr(retire_instr),
        .retire_rd_we(retire_rd_we), .retire_rd(retire_rd), .retire_rd_data(retire_rd_data),
        .trap(trap)
    );

    // Address decode on the top address nibble.
    wire sel_ram = (d_addr[31:28] == `ADDR_RAM_HI);
    wire sel_io  = (d_addr[31:28] == `ADDR_IO_HI);

    wire [31:0] ram_rdata, io_rdata;

    rv32_ram_async #(.WORDS(RAM_WORDS), .INIT_HEX(INIT_HEX)) u_ram (
        .clk(clk),
        .i_addr(i_addr), .i_rdata(i_rdata),
        .d_addr(d_addr), .d_rdata(ram_rdata),
        .d_we(d_we && sel_ram && advance), .d_be(d_be), .d_wdata(d_wdata)
    );

    wire unused_present;
    rv32_mmio #(.US_DIV(US_DIV)) u_io (
        .clk(clk), .rst(rst),
        .req(d_req && sel_io), .we(d_we), .addr(d_addr), .be(d_be), .wdata(d_wdata),
        .advance(advance), .rdata(io_rdata),
        .leds(leds), .btns(btns), .sws(sws),
        .con_valid(con_valid), .con_data(con_data),
        .exit_valid(exit_valid), .exit_code(exit_code), .present(unused_present),
        .key_push(1'b0), .key_data(9'd0), .vsync_count(32'd0)
    );

    assign d_rdata = sel_io ? io_rdata : ram_rdata;

    assign st_valid = d_we && advance;
    assign st_addr  = {d_addr[31:2], 2'b00};
    assign st_data  = d_wdata & {{8{d_be[3]}}, {8{d_be[2]}}, {8{d_be[1]}}, {8{d_be[0]}}};
    assign st_be    = d_be;
endmodule
