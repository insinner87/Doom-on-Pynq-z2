// tb_ddr.v - testbench for soc_ddr, the complete Doom system (milestones 5-7).
//
// WHAT IT MODELS
//   * The PS DDR: sim/axi_mem_model.v at physical address 0x1000_0000
//     (any address works; the point is that the bridge adds DDR_BASE).
//   * The ARM: AXI4-Lite master tasks that do what pynq/doom_loader.py does:
//     write DDR_BASE, release CTRL.reset, push key events, and keep popping
//     the CONSOLE register to print program output.
//   * The monitor (+video): TMDS-encodes the video output exactly as
//     dvi_out.v does, DECODES the symbols again, and checks every visible
//     pixel against the framebuffer/palette contents. Decoded frames can be
//     written out as images.
//
// PLUSARGS
//   +hex=<file>          program image, loaded at CPU 0x8000_0000 (required)
//   +wad=<file>          WAD image (word hex), loaded at CPU 0x8200_0000
//   +boot=<file>         boot-info block (word hex), loaded at CPU 0x81FF_F000
//   +trace=<file>        commit log (format of tools/RvSim.java)
//   +max=<n>             cycle limit (default 50,000,000)
//   +frames=<dir>        on every PRESENT write, dump the framebuffer as
//                        <dir>/fb_NNNNN.ppm (320x200)
//   +lastframes=<n>      stop after n PRESENT writes
//   +keys=<file>         key schedule, lines "frame code down" (down = 1/0);
//                        events are pushed through AXI-Lite KEY when the
//                        program presents that frame
//   +video               run the pixel clock and check the TMDS output
//   +vidframes=<n>       with +video: stop after n fully checked video frames
//   +quiet               do not print console output
//
// RESULT LINES: "EXIT <code> ...", "TRAP ...", "TIMEOUT ...", "VIDEO ...".

`timescale 1ns/1ps

module tb_ddr;
    // ---------------- clocks and reset ----------------
    reg clk = 1'b0, pix_clk = 1'b0;
    reg rst = 1'b1, pix_rst = 1'b1;
    reg video_on = 1'b0;
    always #10 clk = ~clk;                               // 50 MHz CPU / AXI
    always #20 if (video_on) pix_clk = ~pix_clk;         // 25 MHz pixel

    // ---------------- DUT ----------------
    wire [7:0]  s_awaddr, s_araddr;
    reg  [7:0]  awaddr_r, araddr_r;
    reg         awvalid = 0, wvalid = 0, bready = 0, arvalid = 0, rready = 0;
    reg  [31:0] wdata_r;
    wire        awready, wready, bvalid, arready, rvalid;
    wire [1:0]  bresp, rresp;
    wire [31:0] rdata;

    wire [0:0]  awid, arid;
    wire [31:0] m_awaddr, m_araddr, m_wdata, m_rdata;
    wire [7:0]  m_awlen, m_arlen;
    wire [2:0]  m_awsize, m_arsize, m_awprot, m_arprot;
    wire [1:0]  m_awburst, m_arburst, m_bresp, m_rresp;
    wire [3:0]  m_awcache, m_arcache, m_awqos, m_arqos, m_wstrb;
    wire        m_awlock, m_arlock, m_awvalid, m_awready, m_wlast, m_wvalid, m_wready;
    wire        m_bvalid, m_bready, m_arvalid, m_arready, m_rlast, m_rvalid, m_rready;

    wire [23:0] vid_rgb;
    wire        vid_hs, vid_vs, vid_de;
    wire [3:0]  leds;

    wire        con_valid, exit_valid, present, retire_valid, retire_rd_we, retire_st, trap, cpu_rst;
    wire [7:0]  con_data;
    wire [31:0] exit_code, retire_pc, retire_instr, retire_rd_data, retire_st_addr, retire_st_data;
    wire [4:0]  retire_rd;
    wire [3:0]  retire_st_be;

    // Cache sizes can be overridden at compile time (-DIC_LINES=8 ...) to
    // make nearly every access miss, which stresses the miss/eviction logic.
`ifndef IC_LINES
`define IC_LINES 512
`endif
`ifndef DC_LINES
`define DC_LINES 1024
`endif
`ifndef US_DIV
`define US_DIV 50
`endif
    soc_ddr #(.ICACHE_LINES(`IC_LINES), .DCACHE_LINES(`DC_LINES), .US_DIV(`US_DIV)) dut (
        .clk(clk), .rst(rst),
        .s_axil_awaddr(awaddr_r), .s_axil_awvalid(awvalid), .s_axil_awready(awready),
        .s_axil_wdata(wdata_r), .s_axil_wstrb(4'hF), .s_axil_wvalid(wvalid), .s_axil_wready(wready),
        .s_axil_bresp(bresp), .s_axil_bvalid(bvalid), .s_axil_bready(bready),
        .s_axil_araddr(araddr_r), .s_axil_arvalid(arvalid), .s_axil_arready(arready),
        .s_axil_rdata(rdata), .s_axil_rresp(rresp), .s_axil_rvalid(rvalid), .s_axil_rready(rready),
        .m_axi_awid(awid), .m_axi_awaddr(m_awaddr), .m_axi_awlen(m_awlen), .m_axi_awsize(m_awsize),
        .m_axi_awburst(m_awburst), .m_axi_awlock(m_awlock), .m_axi_awcache(m_awcache),
        .m_axi_awprot(m_awprot), .m_axi_awqos(m_awqos), .m_axi_awvalid(m_awvalid),
        .m_axi_awready(m_awready), .m_axi_wdata(m_wdata), .m_axi_wstrb(m_wstrb),
        .m_axi_wlast(m_wlast), .m_axi_wvalid(m_wvalid), .m_axi_wready(m_wready),
        .m_axi_bid(1'b0), .m_axi_bresp(m_bresp), .m_axi_bvalid(m_bvalid), .m_axi_bready(m_bready),
        .m_axi_arid(arid), .m_axi_araddr(m_araddr), .m_axi_arlen(m_arlen), .m_axi_arsize(m_arsize),
        .m_axi_arburst(m_arburst), .m_axi_arlock(m_arlock), .m_axi_arcache(m_arcache),
        .m_axi_arprot(m_arprot), .m_axi_arqos(m_arqos), .m_axi_arvalid(m_arvalid),
        .m_axi_arready(m_arready), .m_axi_rid(1'b0), .m_axi_rdata(m_rdata), .m_axi_rresp(m_rresp),
        .m_axi_rlast(m_rlast), .m_axi_rvalid(m_rvalid), .m_axi_rready(m_rready),
        .pix_clk(pix_clk), .pix_rst(pix_rst),
        .vid_rgb(vid_rgb), .vid_hsync(vid_hs), .vid_vsync(vid_vs), .vid_de(vid_de),
        .leds(leds), .btns(4'd0), .sws(2'd0),
        .dbg_con_valid(con_valid), .dbg_con_data(con_data),
        .dbg_exit_valid(exit_valid), .dbg_exit_code(exit_code), .dbg_present(present),
        .dbg_retire_valid(retire_valid), .dbg_retire_pc(retire_pc), .dbg_retire_instr(retire_instr),
        .dbg_retire_rd_we(retire_rd_we), .dbg_retire_rd(retire_rd), .dbg_retire_rd_data(retire_rd_data),
        .dbg_retire_st(retire_st), .dbg_retire_st_addr(retire_st_addr),
        .dbg_retire_st_data(retire_st_data), .dbg_retire_st_be(retire_st_be),
        .dbg_trap(trap), .dbg_cpu_reset(cpu_rst)
    );

    localparam [31:0] DDR_PHYS = 32'h1000_0000;

    axi_mem_model #(.BASE(DDR_PHYS), .WORDS(1 << 24), .LATENCY(20), .STALLS(1)) ddr (
        .clk(clk), .rst(rst),
        .awaddr(m_awaddr), .awlen(m_awlen), .awvalid(m_awvalid), .awready(m_awready),
        .wdata(m_wdata), .wstrb(m_wstrb), .wlast(m_wlast), .wvalid(m_wvalid), .wready(m_wready),
        .bresp(m_bresp), .bvalid(m_bvalid), .bready(m_bready),
        .araddr(m_araddr), .arlen(m_arlen), .arvalid(m_arvalid), .arready(m_arready),
        .rdata(m_rdata), .rresp(m_rresp), .rlast(m_rlast), .rvalid(m_rvalid), .rready(m_rready)
    );

    // ---------------- AXI4-Lite master tasks (the "ARM") ----------------
    task axil_write(input [7:0] a, input [31:0] d);
        begin
            @(posedge clk);
            awaddr_r <= a; wdata_r <= d; awvalid <= 1'b1; wvalid <= 1'b1;
            @(posedge clk);
            while (!(awready && wready)) @(posedge clk);
            awvalid <= 1'b0; wvalid <= 1'b0; bready <= 1'b1;
            @(posedge clk);
            while (!bvalid) @(posedge clk);
            bready <= 1'b0;
        end
    endtask

    task axil_read(input [7:0] a, output [31:0] d);
        begin
            @(posedge clk);
            araddr_r <= a; arvalid <= 1'b1;
            @(posedge clk);
            while (!arready) @(posedge clk);
            arvalid <= 1'b0; rready <= 1'b1;
            @(posedge clk);
            while (!rvalid) @(posedge clk);
            d = rdata;
            rready <= 1'b0;
        end
    endtask

    // ---------------- setup ----------------
    reg [1023:0] fname, framedir, tracefile, keyfile;
    integer tfd = 0, maxcyc, lastframes, vidframes;
    reg     quiet, dump_frames, started = 1'b0;

    // key schedule
    integer kn = 0, kframe [0:255], kcode [0:255], kdown [0:255];

    initial begin
        if (!$value$plusargs("hex=%s", fname)) begin
            $display("ERROR: +hex=<file> required"); $finish;
        end
        $readmemh(fname, ddr.mem, 0);
        if (ddr.mem[0] == 32'd0) begin
            $display("ERROR: program image %0s empty or unreadable", fname); $finish;
        end
        if ($value$plusargs("wad=%s", fname))  $readmemh(fname, ddr.mem, 32'h0200_0000 >> 2);
        if ($value$plusargs("boot=%s", fname)) $readmemh(fname, ddr.mem, 32'h01FF_F000 >> 2);
        if (!$value$plusargs("max=%d", maxcyc)) maxcyc = 50000000;
        if (!$value$plusargs("lastframes=%d", lastframes)) lastframes = -1;
        if (!$value$plusargs("vidframes=%d", vidframes)) vidframes = -1;
        dump_frames = $value$plusargs("frames=%s", framedir);
        quiet = $test$plusargs("quiet");
        video_on = $test$plusargs("video");
        if ($value$plusargs("trace=%s", tracefile)) tfd = $fopen(tracefile, "w");
        if ($value$plusargs("keys=%s", keyfile)) begin : rdkeys
            integer fd, r;
            fd = $fopen(keyfile, "r");
            while (fd != 0 && !$feof(fd) && kn < 256) begin
                r = $fscanf(fd, "%d %d %d\n", kframe[kn], kcode[kn], kdown[kn]);
                if (r == 3) kn = kn + 1;
            end
            if (fd != 0) $fclose(fd);
        end

        repeat (5) @(posedge clk);
        rst <= 1'b0;
        if (video_on) begin
            repeat (4) @(posedge pix_clk);
            pix_rst <= 1'b0;
        end
        // What the ARM loader does once the images are in DDR:
        axil_write(8'h04, DDR_PHYS);        // DDR_BASE
        axil_write(8'h00, 32'd0);           // release CPU reset
        started = 1'b1;
    end

    // ---------------- console: drain the AXI-Lite FIFO ----------------
    reg [31:0] cr;
    initial begin
        wait (started);
        forever begin
            axil_read(8'h0C, cr);
            if (cr[8] && !quiet) $write("%c", cr[7:0]);
            if (!cr[8]) repeat (16) @(posedge clk);
        end
    end

    // ---------------- per-cycle monitors ----------------
    integer cyc = 0, frame = 0, ki;
    reg     exit_seen = 1'b0;
    reg [31:0] exit_val;
    reg     key_busy = 1'b0;

    always @(posedge clk) begin
        if (!cpu_rst) begin
            cyc = cyc + 1;
            if (cyc % 10000000 == 0) begin
                $display("[tb] progress: %0d M cycles, pc=%08x, frames=%0d, time %0t",
                         cyc / 1000000, retire_pc, frame, $realtime);
                $fflush;   // so a log redirected to a file shows progress live
            end
            if (retire_valid && tfd != 0) begin
                $fwrite(tfd, "%08x %08x", retire_pc, retire_instr);
                if (retire_rd_we) $fwrite(tfd, " x%0d=%08x", retire_rd, retire_rd_data);
                if (retire_st)    $fwrite(tfd, " M%08x=%08x/%1x", retire_st_addr, retire_st_data, retire_st_be);
                $fwrite(tfd, "\n");
            end
            if (trap) begin
                $display("TRAP pc=%08x instr=%08x cycle=%0d", retire_pc, retire_instr, cyc);
                finish_run;
            end
            if (exit_valid) begin exit_seen = 1'b1; exit_val = exit_code; end
            if (exit_seen && retire_valid && retire_st && retire_st_addr == 32'h2000_0008) begin
                // let the console poller empty the FIFO first
                repeat (2000) @(posedge clk);
                $display("EXIT %0d cycles=%0d frames=%0d", exit_val, cyc, frame);
                finish_run;
            end
            if (present) begin
                frame = frame + 1;
                if (!quiet) $display("[tb] frame %0d presented at cycle %0d", frame, cyc);
                if (dump_frames) dump_fb(frame);
                if (lastframes > 0 && frame >= lastframes) begin
                    $display("EXIT 0 cycles=%0d frames=%0d (frame limit)", cyc, frame);
                    finish_run;
                end
            end
            if (cyc >= maxcyc) begin
                $display("TIMEOUT after %0d cycles (pc=%08x, frames=%0d)", cyc, retire_pc, frame);
                finish_run;
            end
        end
    end

    // Push scheduled key events for a newly presented frame (AXI-Lite KEY).
    // Wait half a cycle so the monitor block above has already counted this
    // frame (both blocks run on the same clock edge).
    always @(posedge clk) begin
        if (present && kn > 0) begin
            @(negedge clk);
            push_keys(frame);
        end
    end
    task push_keys(input integer f);
        integer j;
        begin
            for (j = 0; j < kn; j = j + 1)
                if (kframe[j] == f) begin
                    axil_write(8'h08, {23'd0, kdown[j][0], kcode[j][7:0]});
                    if (!quiet) $display("[tb] key %0d %s", kcode[j], kdown[j] ? "down" : "up");
                end
        end
    endtask

    // Write framebuffer + palette as a 320x200 ASCII PPM.
    task dump_fb(input integer f);
        integer fd, p, w, b;
        reg [7:0]  idx;
        reg [23:0] c;
        reg [1023:0] fn;
        begin
            $sformat(fn, "%0s/fb_%05d.ppm", framedir, f);
            fd = $fopen(fn, "w");
            $fwrite(fd, "P3\n320 200\n255\n");
            for (p = 0; p < 64000; p = p + 1) begin
                w   = dut.u_video.u_fb.mem[p >> 2];
                idx = w >> ((p & 3) * 8);
                c   = dut.u_video.u_pal.mem[idx];
                $fwrite(fd, "%0d %0d %0d\n", c[23:16], c[15:8], c[7:0]);
            end
            $fclose(fd);
        end
    endtask

    task finish_run;
        begin
            if (video_on)
                $display("VIDEO %0s: %0d frames, %0d pixels compared, %0d errors",
                         (verr == 0 && vframes > 0) ? "PASS" : "FAIL", vframes,
                         vframes * 307200, verr);
            if (tfd != 0) $fclose(tfd);
            $finish;
        end
    endtask

    // =====================================================================
    // Video check (+video): TMDS encode -> decode -> compare
    // =====================================================================
    wire [9:0] sym_b, sym_g, sym_r;
    tmds_encoder enc_b (.clk(pix_clk), .d(vid_rgb[7:0]),   .c0(vid_hs), .c1(vid_vs), .de(vid_de), .q(sym_b));
    tmds_encoder enc_g (.clk(pix_clk), .d(vid_rgb[15:8]),  .c0(1'b0),   .c1(1'b0),   .de(vid_de), .q(sym_g));
    tmds_encoder enc_r (.clk(pix_clk), .d(vid_rgb[23:16]), .c0(1'b0),   .c1(1'b0),   .de(vid_de), .q(sym_r));

    // TMDS decode of one symbol: returns {is_control, c1, c0, data[7:0]}
    function [10:0] tmds_dec(input [9:0] q);
        reg [7:0] d, o;
        integer k;
        begin
            case (q)
                10'b1101010100: tmds_dec = {1'b1, 2'b00, 8'd0};
                10'b0010101011: tmds_dec = {1'b1, 2'b01, 8'd0};
                10'b0101010100: tmds_dec = {1'b1, 2'b10, 8'd0};
                10'b1010101011: tmds_dec = {1'b1, 2'b11, 8'd0};
                default: begin
                    d = q[9] ? ~q[7:0] : q[7:0];
                    o[0] = d[0];
                    for (k = 1; k < 8; k = k + 1)
                        o[k] = q[8] ? (d[k] ^ d[k-1]) : ~(d[k] ^ d[k-1]);
                    tmds_dec = {3'b000, o};
                end
            endcase
        end
    endfunction

    wire [10:0] db = tmds_dec(sym_b), dg = tmds_dec(sym_g), dr = tmds_dec(sym_r);
    wire        dec_de = !db[10];

    // The encoder has one cycle of latency: compare with delayed inputs.
    reg [23:0] rgb_d;
    reg        de_d, hs_d, vs_d;
    always @(posedge pix_clk) begin rgb_d <= vid_rgb; de_d <= vid_de; hs_d <= vid_hs; vs_d <= vid_vs; end

    // Pixel position of the decoded stream and reference picture check.
    integer vx = 0, vy = 0, vframes = 0, verr = 0, vchecked = 0, verr_frame = 0;
    reg     dec_de_q = 1'b0, vs_q = 1'b1, in_frame = 1'b0;
    reg [23:0] exp_rgb;
    integer vfd = 0;
    reg [1023:0] vfn;

    always @(posedge pix_clk) if (video_on && !pix_rst) begin
        // 1) symbols decode back to exactly what was encoded
        if (dec_de != de_d) begin verr = verr + 1; if (verr < 5) $display("VIDEO: de mismatch"); end
        if (dec_de && {dr[7:0], dg[7:0], db[7:0]} != rgb_d) begin
            verr = verr + 1;
            if (verr < 5) $display("VIDEO: decode mismatch %06x vs %06x", {dr[7:0], dg[7:0], db[7:0]}, rgb_d);
        end
        if (!dec_de && (db[8] != hs_d || db[9] != vs_d)) begin
            verr = verr + 1;
            if (verr < 5) $display("VIDEO: sync mismatch");
        end

        // 2) decoded picture equals palette[framebuffer] (pixel doubled,
        //    centred), computed independently from the RAM contents
        if (dec_de) begin
            if (vy >= 40 && vy < 440) begin : pix
                integer bo;
                reg [31:0] w;
                reg [7:0]  ix;
                bo = ((vy - 40) / 2) * 320 + vx / 2;
                w  = dut.u_video.u_fb.mem[bo >> 2];
                ix = w >> ((bo & 3) * 8);
                exp_rgb = dut.u_video.u_pal.mem[ix];
            end else
                exp_rgb = 24'd0;
            if (in_frame) begin
                vchecked = vchecked + 1;
                if ({dr[7:0], dg[7:0], db[7:0]} != exp_rgb) begin
                    verr = verr + 1; verr_frame = verr_frame + 1;
                    if (verr < 5) $display("VIDEO: pixel (%0d,%0d) is %06x, expected %06x",
                                           vx, vy, {dr[7:0], dg[7:0], db[7:0]}, exp_rgb);
                end
                if (vfd != 0) $fwrite(vfd, "%0d %0d %0d\n", dr[7:0], dg[7:0], db[7:0]);
            end
            vx = vx + 1;
        end
        if (dec_de_q && !dec_de) begin vx = 0; vy = vy + 1; end
        dec_de_q <= dec_de;

        // frame boundary: falling edge of decoded vsync (active low)
        if (!dec_de && vs_q && !db[9]) begin
            if (in_frame) begin
                vframes = vframes + 1;
                if (vfd != 0) begin $fclose(vfd); vfd = 0; end
                $display("VIDEO frame %0d checked: %0d pixels, %0d errors", vframes, vchecked, verr_frame);
                if (vidframes > 0 && vframes >= vidframes) begin
                    $display("VIDEO %0s: %0d frames, %0d pixels compared, %0d errors",
                             verr == 0 ? "PASS" : "FAIL", vframes, vchecked, verr);
                    finish_run;
                end
            end
            // start checking from the first complete frame after the program
            // has drawn something
            in_frame = (frame > 0);
            vchecked = 0; verr_frame = 0;
            vx = 0; vy = 0;
            if (in_frame && dump_frames) begin
                $sformat(vfn, "%0s/video_%03d.ppm", framedir, vframes + 1);
                vfd = $fopen(vfn, "w");
                $fwrite(vfd, "P3\n640 480\n255\n");
            end
        end
        if (!dec_de) vs_q <= db[9];
    end
endmodule
