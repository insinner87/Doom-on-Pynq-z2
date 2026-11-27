// soc_ddr.v - the complete RISC-V system that runs Doom (milestones 5-7).
//
// PURPOSE
//   rv32_core_pipe with instruction and data caches in front of the Zynq DDR
//   (through rv32_axi_bridge -> AXI4 master), a 320x200 framebuffer and
//   palette scanned out as 640x480 video (rv32_video), the MMIO block, and
//   AXI4-Lite registers (axil_regs) through which the ARM loads and controls
//   the system. Everything here is portable Verilog; the board-specific
//   clocking and the HDMI output primitives live in soc_ddr_board.v.
//
// CPU MEMORY MAP
//   0x8000_0000 - 0x83FF_FFFF  DDR window (cached; code, data, heap, WAD)
//   0x1000_0000 - 0x1000_F9FF  framebuffer, write-only, uncached
//   0x1001_0000 - 0x1001_03FF  palette, write-only, uncached
//   0x2000_0000 - 0x2000_00FF  MMIO (rv32_mmio)
//   The CPU starts at 0x8000_0000 when the ARM releases CTRL.reset.
//
// PORTS
//   clk, rst              CPU/AXI clock and reset (active high)
//   s_axil_*              control registers (from the PS GP0 master)
//   m_axi_*               DDR access (to the PS HP0 slave)
//   pix_clk, pix_rst      video pixel clock domain
//   vid_*                 RGB + sync out, pixel clock domain
//   leds, btns, sws       board I/O
//   dbg_*                 simulation/debug taps (left open on the board)
//
// RESETS
//   'rst' resets everything. The ARM-controlled CTRL.reset additionally
//   resets the core, caches and MMIO (not the AXI bridge, which must never
//   abandon an AXI transaction half-way, and not the video).

`include "rv32_defs.vh"

module soc_ddr #(
    parameter ICACHE_LINES = 512,     // 16 KiB
    parameter DCACHE_LINES = 1024,    // 32 KiB
    parameter US_DIV       = 50       // CPU clock in MHz
) (
    input  wire         clk,
    input  wire         rst,

    // AXI4-Lite slave (control)
    input  wire [7:0]   s_axil_awaddr,
    input  wire         s_axil_awvalid,
    output wire         s_axil_awready,
    input  wire [31:0]  s_axil_wdata,
    input  wire [3:0]   s_axil_wstrb,
    input  wire         s_axil_wvalid,
    output wire         s_axil_wready,
    output wire [1:0]   s_axil_bresp,
    output wire         s_axil_bvalid,
    input  wire         s_axil_bready,
    input  wire [7:0]   s_axil_araddr,
    input  wire         s_axil_arvalid,
    output wire         s_axil_arready,
    output wire [31:0]  s_axil_rdata,
    output wire [1:0]   s_axil_rresp,
    output wire         s_axil_rvalid,
    input  wire         s_axil_rready,

    // AXI4 master (DDR)
    output wire [0:0]   m_axi_awid,
    output wire [31:0]  m_axi_awaddr,
    output wire [7:0]   m_axi_awlen,
    output wire [2:0]   m_axi_awsize,
    output wire [1:0]   m_axi_awburst,
    output wire         m_axi_awlock,
    output wire [3:0]   m_axi_awcache,
    output wire [2:0]   m_axi_awprot,
    output wire [3:0]   m_axi_awqos,
    output wire         m_axi_awvalid,
    input  wire         m_axi_awready,
    output wire [31:0]  m_axi_wdata,
    output wire [3:0]   m_axi_wstrb,
    output wire         m_axi_wlast,
    output wire         m_axi_wvalid,
    input  wire         m_axi_wready,
    input  wire [0:0]   m_axi_bid,
    input  wire [1:0]   m_axi_bresp,
    input  wire         m_axi_bvalid,
    output wire         m_axi_bready,
    output wire [0:0]   m_axi_arid,
    output wire [31:0]  m_axi_araddr,
    output wire [7:0]   m_axi_arlen,
    output wire [2:0]   m_axi_arsize,
    output wire [1:0]   m_axi_arburst,
    output wire         m_axi_arlock,
    output wire [3:0]   m_axi_arcache,
    output wire [2:0]   m_axi_arprot,
    output wire [3:0]   m_axi_arqos,
    output wire         m_axi_arvalid,
    input  wire         m_axi_arready,
    input  wire [0:0]   m_axi_rid,
    input  wire [31:0]  m_axi_rdata,
    input  wire [1:0]   m_axi_rresp,
    input  wire         m_axi_rlast,
    input  wire         m_axi_rvalid,
    output wire         m_axi_rready,

    // video
    input  wire         pix_clk,
    input  wire         pix_rst,
    output wire [23:0]  vid_rgb,
    output wire         vid_hsync,
    output wire         vid_vsync,
    output wire         vid_de,

    // board I/O
    output wire [3:0]   leds,
    input  wire [3:0]   btns,
    input  wire [1:0]   sws,

    // debug / simulation taps
    output wire         dbg_con_valid,
    output wire [7:0]   dbg_con_data,
    output wire         dbg_exit_valid,
    output wire [31:0]  dbg_exit_code,
    output wire         dbg_present,
    output wire         dbg_retire_valid,
    output wire [31:0]  dbg_retire_pc,
    output wire [31:0]  dbg_retire_instr,
    output wire         dbg_retire_rd_we,
    output wire [4:0]   dbg_retire_rd,
    output wire [31:0]  dbg_retire_rd_data,
    output wire         dbg_retire_st,
    output wire [31:0]  dbg_retire_st_addr,
    output wire [31:0]  dbg_retire_st_data,
    output wire [3:0]   dbg_retire_st_be,
    output wire         dbg_trap,
    output wire         dbg_cpu_reset
);
    wire cpu_reset;
    wire core_rst = rst || cpu_reset;
    assign dbg_cpu_reset = core_rst;

    // =====================================================================
    // Core
    // =====================================================================
    wire [31:0] i_addr, i_rdata;
    wire        i_req, i_stall;
    wire [31:0] d_pre_addr, d_addr, d_wdata, d_rdata;
    wire        d_pre_req, d_req, d_we, d_stall, advance;
    wire [3:0]  d_be;

    rv32_core_pipe #(.RESET_PC(32'h8000_0000)) u_core (
        .clk(clk), .rst(core_rst),
        .i_addr(i_addr), .i_req(i_req), .i_rdata(i_rdata), .i_stall(i_stall),
        .d_pre_addr(d_pre_addr), .d_pre_req(d_pre_req),
        .d_addr(d_addr), .d_req(d_req), .d_we(d_we), .d_be(d_be), .d_wdata(d_wdata),
        .d_rdata(d_rdata), .d_stall(d_stall), .advance(advance),
        .retire_valid(dbg_retire_valid), .retire_pc(dbg_retire_pc),
        .retire_instr(dbg_retire_instr), .retire_rd_we(dbg_retire_rd_we),
        .retire_rd(dbg_retire_rd), .retire_rd_data(dbg_retire_rd_data),
        .retire_st(dbg_retire_st), .retire_st_addr(dbg_retire_st_addr),
        .retire_st_data(dbg_retire_st_data), .retire_st_be(dbg_retire_st_be),
        .trap(dbg_trap)
    );

    // =====================================================================
    // Address decode (data side)
    // =====================================================================
    wire pre_ddr  = (d_pre_addr[31:26] == `ADDR_DDR_HI6);
    wire m_ddr    = (d_addr[31:26] == `ADDR_DDR_HI6);
    wire m_io     = (d_addr[31:28] == `ADDR_IO_HI);
    wire m_fb     = (d_addr[31:16] == 16'h1000);
    wire m_pal    = (d_addr[31:16] == 16'h1001);

    // =====================================================================
    // Caches and AXI bridge
    // =====================================================================
    wire         ic_mem_req, dc_mem_req, dc_mem_we;
    wire [25:0]  ic_mem_addr, dc_mem_addr;
    wire [255:0] dc_mem_wline;
    wire         ic_rvalid, dc_rvalid, ic_done, dc_done;
    wire [31:0]  mem_rdata, ddr_base, dc_rdata;

    rv32_icache #(.LINES(ICACHE_LINES)) u_icache (
        .clk(clk), .rst(core_rst),
        .addr(i_addr), .req(i_req), .rdata(i_rdata), .stall(i_stall),
        .mem_req(ic_mem_req), .mem_addr(ic_mem_addr),
        .mem_rvalid(ic_rvalid), .mem_rdata(mem_rdata), .mem_done(ic_done)
    );

    rv32_dcache #(.LINES(DCACHE_LINES)) u_dcache (
        .clk(clk), .rst(core_rst),
        .pre_addr(d_pre_addr), .pre_req(d_pre_req && pre_ddr),
        .addr(d_addr), .req(d_req && m_ddr), .we(d_we), .be(d_be), .wdata(d_wdata),
        .advance(advance), .rdata(dc_rdata), .stall(d_stall),
        .mem_req(dc_mem_req), .mem_we(dc_mem_we), .mem_addr(dc_mem_addr),
        .mem_wline(dc_mem_wline), .mem_rvalid(dc_rvalid), .mem_rdata(mem_rdata),
        .mem_done(dc_done)
    );

    rv32_axi_bridge u_bridge (
        .clk(clk), .rst(rst),
        .c0_req(dc_mem_req), .c0_we(dc_mem_we), .c0_addr(dc_mem_addr), .c0_wline(dc_mem_wline),
        .c0_rvalid(dc_rvalid), .c0_done(dc_done),
        .c1_req(ic_mem_req), .c1_addr(ic_mem_addr), .c1_rvalid(ic_rvalid), .c1_done(ic_done),
        .rdata(mem_rdata), .ddr_base(ddr_base),
        .m_axi_awid(m_axi_awid), .m_axi_awaddr(m_axi_awaddr), .m_axi_awlen(m_axi_awlen),
        .m_axi_awsize(m_axi_awsize), .m_axi_awburst(m_axi_awburst), .m_axi_awlock(m_axi_awlock),
        .m_axi_awcache(m_axi_awcache), .m_axi_awprot(m_axi_awprot), .m_axi_awqos(m_axi_awqos),
        .m_axi_awvalid(m_axi_awvalid), .m_axi_awready(m_axi_awready),
        .m_axi_wdata(m_axi_wdata), .m_axi_wstrb(m_axi_wstrb), .m_axi_wlast(m_axi_wlast),
        .m_axi_wvalid(m_axi_wvalid), .m_axi_wready(m_axi_wready),
        .m_axi_bid(m_axi_bid), .m_axi_bresp(m_axi_bresp), .m_axi_bvalid(m_axi_bvalid),
        .m_axi_bready(m_axi_bready),
        .m_axi_arid(m_axi_arid), .m_axi_araddr(m_axi_araddr), .m_axi_arlen(m_axi_arlen),
        .m_axi_arsize(m_axi_arsize), .m_axi_arburst(m_axi_arburst), .m_axi_arlock(m_axi_arlock),
        .m_axi_arcache(m_axi_arcache), .m_axi_arprot(m_axi_arprot), .m_axi_arqos(m_axi_arqos),
        .m_axi_arvalid(m_axi_arvalid), .m_axi_arready(m_axi_arready),
        .m_axi_rid(m_axi_rid), .m_axi_rdata(m_axi_rdata), .m_axi_rresp(m_axi_rresp),
        .m_axi_rlast(m_axi_rlast), .m_axi_rvalid(m_axi_rvalid), .m_axi_rready(m_axi_rready)
    );

    // =====================================================================
    // MMIO
    // =====================================================================
    wire [31:0] io_rdata;
    wire        key_push;
    wire [8:0]  key_data;
    reg  [31:0] vsync_count;

    rv32_mmio #(.US_DIV(US_DIV)) u_io (
        .clk(clk), .rst(core_rst),
        .req(d_req && m_io), .we(d_we), .addr(d_addr), .be(d_be), .wdata(d_wdata),
        .advance(advance), .rdata(io_rdata),
        .leds(leds), .btns(btns), .sws(sws),
        .con_valid(dbg_con_valid), .con_data(dbg_con_data),
        .exit_valid(dbg_exit_valid), .exit_code(dbg_exit_code), .present(dbg_present),
        .key_push(key_push), .key_data(key_data), .vsync_count(vsync_count)
    );

    assign d_rdata = m_io ? io_rdata : dc_rdata;   // framebuffer/palette read as cache data (ignored)

    // =====================================================================
    // Video
    // =====================================================================
    wire fb_write  = d_we && m_fb && advance && (d_addr[15:0] < 16'd64000);
    wire pal_write = d_we && m_pal && advance;
    wire frame_start;

    rv32_video u_video (
        .cpu_clk(clk),
        .fb_we(fb_write ? d_be : 4'b0000), .fb_waddr(d_addr[15:2]), .fb_wdata(d_wdata),
        .pal_we(pal_write), .pal_waddr(d_addr[9:2]), .pal_wdata(d_wdata[23:0]),
        .pix_clk(pix_clk), .pix_rst(pix_rst),
        .rgb(vid_rgb), .hsync(vid_hsync), .vsync(vid_vsync), .de(vid_de),
        .frame_start(frame_start)
    );

    // Count frames in the CPU domain: toggle in the pixel domain, two-flop
    // synchroniser, edge detect.
    reg       fs_toggle;
    reg [2:0] fs_sync;
    always @(posedge pix_clk) begin
        if (pix_rst)          fs_toggle <= 1'b0;
        else if (frame_start) fs_toggle <= ~fs_toggle;
    end
    always @(posedge clk) begin
        fs_sync <= {fs_sync[1:0], fs_toggle};
        if (core_rst)                    vsync_count <= 32'd0;
        else if (fs_sync[2] ^ fs_sync[1]) vsync_count <= vsync_count + 32'd1;
    end

    // =====================================================================
    // Status for the ARM
    // =====================================================================
    wire       con_empty, con_full, con_overflow, con_pop;
    wire [7:0] con_rdata;
    rv32_fifo #(.WIDTH(8), .DEPTH(4096)) u_con (
        .clk(clk), .rst(core_rst), .push(dbg_con_valid), .din(dbg_con_data),
        .pop(con_pop), .dout(con_rdata), .empty(con_empty), .full(con_full),
        .overflow(con_overflow)
    );

    reg        exited, trapped;
    reg [31:0] exit_code_q, trap_pc_q, cur_pc_q, frames_q, cycles_q;
    always @(posedge clk) begin
        if (core_rst) begin
            exited <= 1'b0; trapped <= 1'b0; exit_code_q <= 32'd0; trap_pc_q <= 32'd0;
            cur_pc_q <= 32'd0; frames_q <= 32'd0; cycles_q <= 32'd0;
        end else begin
            cycles_q <= cycles_q + 32'd1;
            if (dbg_exit_valid) begin exited <= 1'b1; exit_code_q <= dbg_exit_code; end
            if (dbg_trap && !trapped) begin trapped <= 1'b1; trap_pc_q <= dbg_retire_pc; end
            if (dbg_retire_valid) cur_pc_q <= dbg_retire_pc;
            if (dbg_present) frames_q <= frames_q + 32'd1;
        end
    end

    axil_regs u_regs (
        .clk(clk), .rst(rst),
        .s_axil_awaddr(s_axil_awaddr), .s_axil_awvalid(s_axil_awvalid), .s_axil_awready(s_axil_awready),
        .s_axil_wdata(s_axil_wdata), .s_axil_wstrb(s_axil_wstrb), .s_axil_wvalid(s_axil_wvalid),
        .s_axil_wready(s_axil_wready), .s_axil_bresp(s_axil_bresp), .s_axil_bvalid(s_axil_bvalid),
        .s_axil_bready(s_axil_bready), .s_axil_araddr(s_axil_araddr), .s_axil_arvalid(s_axil_arvalid),
        .s_axil_arready(s_axil_arready), .s_axil_rdata(s_axil_rdata), .s_axil_rresp(s_axil_rresp),
        .s_axil_rvalid(s_axil_rvalid), .s_axil_rready(s_axil_rready),
        .cpu_reset(cpu_reset), .ddr_base(ddr_base),
        .key_push(key_push), .key_data(key_data),
        .con_pop(con_pop), .con_data(con_rdata), .con_empty(con_empty), .con_overflow(con_overflow),
        .exited(exited), .exit_code(exit_code_q), .trapped(trapped), .trap_pc(trap_pc_q),
        .cur_pc(cur_pc_q), .frames(frames_q), .cycles(cycles_q)
    );
endmodule
