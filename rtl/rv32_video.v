// rv32_video.v - 320x200 8-bit framebuffer + palette, scanned out as 640x480.
//
// PURPOSE
//   Doom renders a 320x200 picture of 8-bit palette indices. The CPU writes
//   those bytes into this module's framebuffer RAM and the 256 colours into
//   its palette RAM. The display side reads them continuously at the pixel
//   clock and produces 24-bit RGB with each source pixel doubled in both
//   directions (640x400), centred vertically in a 640x480 frame with black
//   bars of 40 lines above and below.
//
// MEMORIES (both dual-clock block RAM, rv32_ram_sdp)
//   framebuffer  16384 x 32 bit (64000 bytes used), byte-writable by the CPU
//   palette      256 x 24 bit, 0xRRGGBB
//   The CPU cannot read them back (Doom never needs to).
//
// PORTS (CPU clock domain)
//   cpu_clk
//   fb_we[3:0], fb_waddr, fb_wdata     framebuffer word write with byte enables
//   pal_we, pal_waddr, pal_wdata       palette entry write
// PORTS (pixel clock domain)
//   pix_clk, pix_rst
//   rgb, hsync, vsync, de              video out (registered, aligned)
//   frame_start                        pulse once per frame (for VSYNC count)
//
// TIMING
//   Pixel pipeline, 3 pixel clocks deep:
//     t0  timing counters -> framebuffer word address
//     t1  framebuffer word -> select byte -> palette address
//     t2  palette colour
//     t3  registered output; sync/de delayed to match
//   The two clock domains share nothing but the dual-clock RAMs, so no other
//   synchronisation is needed (a pixel read during a CPU write may show the
//   old or new value for one frame, which is invisible).

module rv32_video (
    input  wire        cpu_clk,
    input  wire [3:0]  fb_we,
    input  wire [13:0] fb_waddr,
    input  wire [31:0] fb_wdata,
    input  wire        pal_we,
    input  wire [7:0]  pal_waddr,
    input  wire [23:0] pal_wdata,

    input  wire        pix_clk,
    input  wire        pix_rst,
    output reg  [23:0] rgb,
    output reg         hsync,
    output reg         vsync,
    output reg         de,
    output wire        frame_start
);
    // ---------------- t0: timing ----------------
    wire [9:0] h, v;
    wire       t_de, t_hs, t_vs;
    video_timing u_tim (
        .clk(pix_clk), .rst(pix_rst), .hcount(h), .vcount(v),
        .de(t_de), .hsync(t_hs), .vsync(t_vs), .frame_start(frame_start)
    );

    // Picture area: lines 40..439 of the visible 480.
    wire       in_pic = t_de && (v >= 10'd40) && (v < 10'd440);
    wire [9:0] vy     = v - 10'd40;
    wire [8:0] fx     = h[9:1];                    // 0..319
    wire [7:0] fy     = vy[8:1];                   // 0..199
    // byte offset = fy*320 + fx = fy*256 + fy*64 + fx  (< 64000)
    wire [15:0] boff  = {fy, 8'd0} + {2'd0, fy, 6'd0} + {7'd0, fx};

    // ---------------- framebuffer ----------------
    wire [31:0] fb_word;
    rv32_ram_sdp #(.WIDTH(32), .DEPTH(16384), .NB(4)) u_fb (
        .wclk(cpu_clk), .we(fb_we), .waddr(fb_waddr), .wdata(fb_wdata),
        .rclk(pix_clk), .re(1'b1), .raddr(boff[15:2]), .rdata(fb_word)
    );

    // ---------------- t1: byte select -> palette ----------------
    reg [1:0] sel1;
    reg       pic1, de1, hs1, vs1;
    always @(posedge pix_clk) begin
        sel1 <= boff[1:0];
        pic1 <= in_pic;
        de1  <= t_de;
        hs1  <= t_hs;
        vs1  <= t_vs;
    end
    wire [7:0] index = fb_word[sel1*8 +: 8];

    wire [23:0] colour;
    rv32_ram_sdp #(.WIDTH(24), .DEPTH(256), .NB(1)) u_pal (
        .wclk(cpu_clk), .we(pal_we), .waddr(pal_waddr), .wdata(pal_wdata),
        .rclk(pix_clk), .re(1'b1), .raddr(index), .rdata(colour)
    );

    // ---------------- t2 -> t3: output ----------------
    reg pic2, de2, hs2, vs2;
    always @(posedge pix_clk) begin
        pic2  <= pic1;
        de2   <= de1;
        hs2   <= hs1;
        vs2   <= vs1;
        rgb   <= pic2 ? colour : 24'd0;
        de    <= de2;
        hsync <= hs2;
        vsync <= vs2;
    end
endmodule
