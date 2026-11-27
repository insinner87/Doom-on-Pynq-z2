// tmds_encoder.v - DVI 1.0 TMDS 8b/10b encoder for one colour channel.
//
// PURPOSE
//   HDMI/DVI send each 8-bit colour channel as 10-bit TMDS symbols that
//   minimise transitions (stage 1) and keep the line DC-balanced (stage 2).
//   During blanking, the two control bits are sent as one of four special
//   symbols; on the blue channel they carry hsync and vsync.
//
// PORTS
//   clk      pixel clock
//   d        8-bit pixel value (used when de = 1)
//   c0, c1   control bits (used when de = 0)
//   de       data enable (visible pixel)
//   q        10-bit symbol, bit 0 is transmitted first
//
// TIMING
//   q is registered: one pixel clock of latency.
//
// REFERENCE
//   DVI Specification 1.0, section 3.2.2, figure 3-5 (encoding algorithm).
//   sim/tb_video.v decodes the symbols back and checks the picture.

module tmds_encoder (
    input  wire       clk,
    input  wire [7:0] d,
    input  wire       c0,
    input  wire       c1,
    input  wire       de,
    output reg  [9:0] q
);
    // Stage 1: transition minimisation.
    function [3:0] ones8(input [7:0] x);
        integer k;
        begin
            ones8 = 4'd0;
            for (k = 0; k < 8; k = k + 1) ones8 = ones8 + x[k];
        end
    endfunction

    wire [3:0] n1d = ones8(d);
    wire       use_xnor = (n1d > 4'd4) || (n1d == 4'd4 && d[0] == 1'b0);

    reg [8:0] qm;
    integer i;
    always @* begin
        qm[0] = d[0];
        for (i = 1; i < 8; i = i + 1)
            qm[i] = use_xnor ? ~(qm[i-1] ^ d[i]) : (qm[i-1] ^ d[i]);
        qm[8] = ~use_xnor;
    end

    // Stage 2: DC balance. cnt = running disparity (ones minus zeros) / 2-ish,
    // kept as a signed number as in the specification.
    wire [3:0]        n1q  = ones8(qm[7:0]);
    wire signed [5:0] diff = $signed({2'b00, n1q}) - $signed(6'd4);   // (#1 - #0)/2
    reg  signed [5:0] cnt;

    always @(posedge clk) begin
        if (!de) begin
            cnt <= 6'sd0;
            case ({c1, c0})
                2'b00: q <= 10'b1101010100;
                2'b01: q <= 10'b0010101011;
                2'b10: q <= 10'b0101010100;
                default: q <= 10'b1010101011;
            endcase
        end else if (cnt == 0 || n1q == 4'd4) begin
            q   <= {~qm[8], qm[8], qm[8] ? qm[7:0] : ~qm[7:0]};
            cnt <= qm[8] ? cnt + 2*diff : cnt - 2*diff;
        end else if ((cnt > 0 && n1q > 4'd4) || (cnt < 0 && n1q < 4'd4)) begin
            q   <= {1'b1, qm[8], ~qm[7:0]};
            cnt <= cnt + (qm[8] ? 6'sd2 : 6'sd0) - 2*diff;
        end else begin
            q   <= {1'b0, qm[8], qm[7:0]};
            cnt <= cnt - (qm[8] ? 6'sd0 : 6'sd2) + 2*diff;
        end
    end
endmodule
