// dvi_out.v - DVI/HDMI transmitter: TMDS encoders + 10:1 serialisers +
// differential output buffers (synthesis only: uses Xilinx 7-series
// primitives OSERDESE2 and OBUFDS).
//
// PURPOSE
//   Drives the PYNQ-Z2 "HDMI OUT" connector directly from the FPGA fabric.
//   HDMI monitors accept plain DVI signalling (no audio/infoframes), which
//   is what this produces.
//
// PORTS
//   pix_clk     pixel clock, 25 MHz for 640x480
//   pix_clk5x   5 x pixel clock (125 MHz), phase-aligned with pix_clk (both
//               from the same MMCM). OSERDESE2 in DDR mode sends 10 bits per
//               pixel clock using both edges of this clock.
//   rst         reset, synchronous to pix_clk; hold for a few cycles after
//               the MMCM locks
//   rgb, hsync, vsync, de   video in (pixel clock domain)
//   tmds_*_p/n  differential pairs to the connector: 3 data + clock
//
// TIMING
//   Channel 0 = blue (carries hsync/vsync in blanking), 1 = green, 2 = red.
//   Clock channel sends 0000011111 each pixel = a clock at the pixel rate.
//
// VERIFICATION
//   tmds_encoder.v is verified in simulation (sim/tb_video.v decodes the
//   symbols back to pixels). This file only adds vendor primitives, which
//   Icarus cannot simulate; it has NOT been tested on the board.

module dvi_out (
    input  wire        pix_clk,
    input  wire        pix_clk5x,
    input  wire        rst,
    input  wire [23:0] rgb,
    input  wire        hsync,
    input  wire        vsync,
    input  wire        de,
    output wire [2:0]  tmds_d_p,
    output wire [2:0]  tmds_d_n,
    output wire        tmds_clk_p,
    output wire        tmds_clk_n
);
    wire [9:0] sym [0:3];

    tmds_encoder enc_b (.clk(pix_clk), .d(rgb[7:0]),   .c0(hsync), .c1(vsync), .de(de), .q(sym[0]));
    tmds_encoder enc_g (.clk(pix_clk), .d(rgb[15:8]),  .c0(1'b0),  .c1(1'b0),  .de(de), .q(sym[1]));
    tmds_encoder enc_r (.clk(pix_clk), .d(rgb[23:16]), .c0(1'b0),  .c1(1'b0),  .de(de), .q(sym[2]));
    assign sym[3] = 10'b0000011111;

    wire [3:0] ser;

    genvar c;
    generate
        for (c = 0; c < 4; c = c + 1) begin : g_ch
            wire shift1, shift2;
            // Master: bits 0..7. Slave: bits 8,9 via its D3/D4, cascaded
            // through SHIFTOUT -> SHIFTIN (UG471, "OSERDESE2 width expansion").
            OSERDESE2 #(
                .DATA_RATE_OQ("DDR"), .DATA_RATE_TQ("SDR"), .DATA_WIDTH(10),
                .SERDES_MODE("MASTER"), .TRISTATE_WIDTH(1),
                .TBYTE_CTL("FALSE"), .TBYTE_SRC("FALSE")
            ) u_master (
                .OQ(ser[c]), .OFB(), .TQ(), .TFB(), .SHIFTOUT1(), .SHIFTOUT2(), .TBYTEOUT(),
                .CLK(pix_clk5x), .CLKDIV(pix_clk),
                .D1(sym[c][0]), .D2(sym[c][1]), .D3(sym[c][2]), .D4(sym[c][3]),
                .D5(sym[c][4]), .D6(sym[c][5]), .D7(sym[c][6]), .D8(sym[c][7]),
                .OCE(1'b1), .RST(rst), .SHIFTIN1(shift1), .SHIFTIN2(shift2),
                .T1(1'b0), .T2(1'b0), .T3(1'b0), .T4(1'b0), .TBYTEIN(1'b0), .TCE(1'b0)
            );
            OSERDESE2 #(
                .DATA_RATE_OQ("DDR"), .DATA_RATE_TQ("SDR"), .DATA_WIDTH(10),
                .SERDES_MODE("SLAVE"), .TRISTATE_WIDTH(1),
                .TBYTE_CTL("FALSE"), .TBYTE_SRC("FALSE")
            ) u_slave (
                .OQ(), .OFB(), .TQ(), .TFB(), .SHIFTOUT1(shift1), .SHIFTOUT2(shift2), .TBYTEOUT(),
                .CLK(pix_clk5x), .CLKDIV(pix_clk),
                .D1(1'b0), .D2(1'b0), .D3(sym[c][8]), .D4(sym[c][9]),
                .D5(1'b0), .D6(1'b0), .D7(1'b0), .D8(1'b0),
                .OCE(1'b1), .RST(rst), .SHIFTIN1(1'b0), .SHIFTIN2(1'b0),
                .T1(1'b0), .T2(1'b0), .T3(1'b0), .T4(1'b0), .TBYTEIN(1'b0), .TCE(1'b0)
            );
        end
    endgenerate

    OBUFDS #(.IOSTANDARD("TMDS_33")) ob_d0  (.I(ser[0]), .O(tmds_d_p[0]), .OB(tmds_d_n[0]));
    OBUFDS #(.IOSTANDARD("TMDS_33")) ob_d1  (.I(ser[1]), .O(tmds_d_p[1]), .OB(tmds_d_n[1]));
    OBUFDS #(.IOSTANDARD("TMDS_33")) ob_d2  (.I(ser[2]), .O(tmds_d_p[2]), .OB(tmds_d_n[2]));
    OBUFDS #(.IOSTANDARD("TMDS_33")) ob_clk (.I(ser[3]), .O(tmds_clk_p),  .OB(tmds_clk_n));
endmodule
