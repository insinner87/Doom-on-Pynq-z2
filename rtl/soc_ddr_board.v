// soc_ddr_board.v - board wrapper of soc_ddr for the PYNQ-Z2 (Zynq-7020).
//
// PURPOSE
//   Adds what only exists on real hardware around the portable soc_ddr:
//     * an MMCM that makes the 25 MHz pixel clock and the 125 MHz (5x) TMDS
//       serialiser clock from the 50 MHz PS clock FCLK_CLK0
//     * dvi_out: TMDS encoders, OSERDESE2 serialisers, TMDS_33 output buffers
//     * reset synchronisation for the pixel domain
//   This module is instantiated as a "module reference" cell in the Vivado
//   block design (vivado/build_doom.tcl), between the Zynq PS (GP0 -> our
//   AXI-Lite registers, our AXI master -> HP0 -> DDR) and the HDMI-out pins.
//
// PORTS
//   clk, aresetn       FCLK_CLK0 (50 MHz) and its synchronised active-low reset
//   s_axil_*           AXI4-Lite slave  (from PS M_AXI_GP0 via SmartConnect)
//   m_axi_*            AXI4 master       (to PS S_AXI_HP0 via SmartConnect)
//   hdmi_tx_*          HDMI OUT connector pins
//   leds, btns, sws    board LEDs LD0-3, buttons BTN0-3, switches SW0-1
//
// TIMING
//   CPU, caches, AXI: 50 MHz. Video: 25 MHz pixel, 125 MHz serial (DDR).
//
// STATUS
//   Not tested on hardware (no Vivado or board was available while writing).
//   soc_ddr itself is verified in simulation (sim/run_m5.sh, run_m6.sh).

module soc_ddr_board (
    (* X_INTERFACE_INFO = "xilinx.com:signal:clock:1.0 clk CLK" *)
    (* X_INTERFACE_PARAMETER = "ASSOCIATED_BUSIF s_axil:m_axi, ASSOCIATED_RESET aresetn, FREQ_HZ 50000000" *)
    input  wire         clk,
    (* X_INTERFACE_INFO = "xilinx.com:signal:reset:1.0 aresetn RST" *)
    (* X_INTERFACE_PARAMETER = "POLARITY ACTIVE_LOW" *)
    input  wire         aresetn,

    input  wire [7:0]   s_axil_awaddr,
    input  wire [2:0]   s_axil_awprot,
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
    input  wire [2:0]   s_axil_arprot,
    input  wire         s_axil_arvalid,
    output wire         s_axil_arready,
    output wire [31:0]  s_axil_rdata,
    output wire [1:0]   s_axil_rresp,
    output wire         s_axil_rvalid,
    input  wire         s_axil_rready,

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

    output wire [2:0]   hdmi_tx_d_p,
    output wire [2:0]   hdmi_tx_d_n,
    output wire         hdmi_tx_clk_p,
    output wire         hdmi_tx_clk_n,

    output wire [3:0]   leds,
    input  wire [3:0]   btns,
    input  wire [1:0]   sws
);
    // ---------------- pixel clocks: 50 MHz -> VCO 1000 MHz -> 25 / 125 ----
    wire clkfb, clk25_u, clk125_u, locked, pix_clk, pix_clk5x;
    MMCME2_BASE #(
        .CLKIN1_PERIOD(20.0), .DIVCLK_DIVIDE(1), .CLKFBOUT_MULT_F(20.0),
        .CLKOUT0_DIVIDE_F(40.0), .CLKOUT1_DIVIDE(8)
    ) u_mmcm (
        .CLKIN1(clk), .CLKFBIN(clkfb), .CLKFBOUT(clkfb), .CLKFBOUTB(),
        .CLKOUT0(clk25_u), .CLKOUT0B(), .CLKOUT1(clk125_u), .CLKOUT1B(),
        .CLKOUT2(), .CLKOUT2B(), .CLKOUT3(), .CLKOUT3B(), .CLKOUT4(), .CLKOUT5(), .CLKOUT6(),
        .LOCKED(locked), .PWRDWN(1'b0), .RST(!aresetn)
    );
    BUFG u_bufg_pix (.I(clk25_u),  .O(pix_clk));
    BUFG u_bufg_ser (.I(clk125_u), .O(pix_clk5x));

    // Pixel-domain reset: held until the MMCM is locked, then released
    // synchronously after a few pixel clocks.
    reg [3:0] pix_rst_sr = 4'hF;
    always @(posedge pix_clk or negedge locked)
        if (!locked) pix_rst_sr <= 4'hF;
        else         pix_rst_sr <= {pix_rst_sr[2:0], 1'b0};
    wire pix_rst = pix_rst_sr[3];

    // ---------------- the system ----------------
    wire [23:0] rgb;
    wire        hs, vs, de;

    soc_ddr #(.ICACHE_LINES(512), .DCACHE_LINES(1024), .US_DIV(50)) u_soc (
        .clk(clk), .rst(!aresetn),
        .s_axil_awaddr(s_axil_awaddr), .s_axil_awvalid(s_axil_awvalid), .s_axil_awready(s_axil_awready),
        .s_axil_wdata(s_axil_wdata), .s_axil_wstrb(s_axil_wstrb), .s_axil_wvalid(s_axil_wvalid),
        .s_axil_wready(s_axil_wready), .s_axil_bresp(s_axil_bresp), .s_axil_bvalid(s_axil_bvalid),
        .s_axil_bready(s_axil_bready), .s_axil_araddr(s_axil_araddr), .s_axil_arvalid(s_axil_arvalid),
        .s_axil_arready(s_axil_arready), .s_axil_rdata(s_axil_rdata), .s_axil_rresp(s_axil_rresp),
        .s_axil_rvalid(s_axil_rvalid), .s_axil_rready(s_axil_rready),
        .m_axi_awid(m_axi_awid), .m_axi_awaddr(m_axi_awaddr), .m_axi_awlen(m_axi_awlen),
        .m_axi_awsize(m_axi_awsize), .m_axi_awburst(m_axi_awburst), .m_axi_awlock(m_axi_awlock),
        .m_axi_awcache(m_axi_awcache), .m_axi_awprot(m_axi_awprot), .m_axi_awqos(m_axi_awqos),
        .m_axi_awvalid(m_axi_awvalid), .m_axi_awready(m_axi_awready), .m_axi_wdata(m_axi_wdata),
        .m_axi_wstrb(m_axi_wstrb), .m_axi_wlast(m_axi_wlast), .m_axi_wvalid(m_axi_wvalid),
        .m_axi_wready(m_axi_wready), .m_axi_bid(m_axi_bid), .m_axi_bresp(m_axi_bresp),
        .m_axi_bvalid(m_axi_bvalid), .m_axi_bready(m_axi_bready),
        .m_axi_arid(m_axi_arid), .m_axi_araddr(m_axi_araddr), .m_axi_arlen(m_axi_arlen),
        .m_axi_arsize(m_axi_arsize), .m_axi_arburst(m_axi_arburst), .m_axi_arlock(m_axi_arlock),
        .m_axi_arcache(m_axi_arcache), .m_axi_arprot(m_axi_arprot), .m_axi_arqos(m_axi_arqos),
        .m_axi_arvalid(m_axi_arvalid), .m_axi_arready(m_axi_arready), .m_axi_rid(m_axi_rid),
        .m_axi_rdata(m_axi_rdata), .m_axi_rresp(m_axi_rresp), .m_axi_rlast(m_axi_rlast),
        .m_axi_rvalid(m_axi_rvalid), .m_axi_rready(m_axi_rready),
        .pix_clk(pix_clk), .pix_rst(pix_rst),
        .vid_rgb(rgb), .vid_hsync(hs), .vid_vsync(vs), .vid_de(de),
        .leds(leds), .btns(btns), .sws(sws),
        .dbg_con_valid(), .dbg_con_data(), .dbg_exit_valid(), .dbg_exit_code(), .dbg_present(),
        .dbg_retire_valid(), .dbg_retire_pc(), .dbg_retire_instr(), .dbg_retire_rd_we(),
        .dbg_retire_rd(), .dbg_retire_rd_data(), .dbg_retire_st(), .dbg_retire_st_addr(),
        .dbg_retire_st_data(), .dbg_retire_st_be(), .dbg_trap(), .dbg_cpu_reset()
    );

    dvi_out u_dvi (
        .pix_clk(pix_clk), .pix_clk5x(pix_clk5x), .rst(pix_rst),
        .rgb(rgb), .hsync(hs), .vsync(vs), .de(de),
        .tmds_d_p(hdmi_tx_d_p), .tmds_d_n(hdmi_tx_d_n),
        .tmds_clk_p(hdmi_tx_clk_p), .tmds_clk_n(hdmi_tx_clk_n)
    );
endmodule
