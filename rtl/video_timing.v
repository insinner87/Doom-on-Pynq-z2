// video_timing.v - 640x480 @ 60 Hz video timing generator (VESA/DVI).
//
// PURPOSE
//   Produces the pixel position and sync signals for a 640x480 display.
//
// TIMING (pixel clock nominally 25.175 MHz; we use 25.000 MHz, which gives
// 59.5 Hz and is accepted by practically every monitor)
//              visible  front  sync  back  total
//   horizontal   640     16     96    48    800 pixels
//   vertical     480     10      2    33    525 lines
//   hsync and vsync are active low.
//
// PORTS
//   clk, rst       pixel clock and reset
//   hcount,vcount  current pixel position (0..799, 0..524)
//   de             1 inside the visible 640x480 area
//   hsync, vsync   sync outputs (active low)
//   frame_start    one-cycle pulse at pixel (0,0) - used to count frames
//
// All outputs are registered and refer to the same pixel.

module video_timing (
    input  wire       clk,
    input  wire       rst,
    output reg  [9:0] hcount,
    output reg  [9:0] vcount,
    output reg        de,
    output reg        hsync,
    output reg        vsync,
    output reg        frame_start
);
    localparam H_VIS = 640, H_FP = 16, H_SYNC = 96, H_BP = 48, H_TOT = 800;
    localparam V_VIS = 480, V_FP = 10, V_SYNC = 2,  V_BP = 33, V_TOT = 525;

    reg [9:0] h, v;

    always @(posedge clk) begin
        if (rst) begin
            h <= 10'd0;
            v <= 10'd0;
        end else if (h == H_TOT - 1) begin
            h <= 10'd0;
            v <= (v == V_TOT - 1) ? 10'd0 : v + 10'd1;
        end else begin
            h <= h + 10'd1;
        end
    end

    always @(posedge clk) begin
        hcount      <= h;
        vcount      <= v;
        de          <= (h < H_VIS) && (v < V_VIS);
        hsync       <= !((h >= H_VIS + H_FP) && (h < H_VIS + H_FP + H_SYNC));
        vsync       <= !((v >= V_VIS + V_FP) && (v < V_VIS + V_FP + V_SYNC));
        frame_start <= (h == 10'd0) && (v == 10'd0);
    end
endmodule
