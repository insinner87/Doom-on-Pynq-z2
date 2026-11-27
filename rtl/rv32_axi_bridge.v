// rv32_axi_bridge.v - turns cache line transfers into AXI4 bursts to DDR.
//
// PURPOSE
//   Both caches move whole 32-byte lines. This module arbitrates between the
//   data cache (client 0, higher priority) and the instruction cache
//   (client 1) and performs each transfer as one 8-beat, 32-bit INCR burst on
//   an AXI4 master port. In the FPGA build that port connects (through an
//   AXI interconnect) to the Zynq PS "S_AXI_HP0" port, i.e. to the PS DDR
//   controller.
//
// ADDRESSING
//   Clients give a 26-bit offset inside the CPU's 64 MiB DDR window. The AXI
//   address is ddr_base + offset, where ddr_base is the physical address of
//   the buffer the ARM allocated for us (written through axil_regs).
//
// PORTS
//   c0_* (data cache):  req, we, addr[25:0], wline[255:0] -> rvalid, done
//   c1_* (instr cache): req, addr[25:0]                   -> rvalid, done
//   rdata               read beat data, shared by both clients (only the
//                       granted client sees rvalid)
//   ddr_base            physical base address of the window
//   m_axi_*             AXI4 master (ID 0, 32-bit data, len 7, size 2)
//
// TIMING
//   One transaction at a time. Write: AW handshake, 8 W beats, wait for B.
//   Read: AR handshake, 8 R beats forwarded as they arrive. 'done' pulses for
//   one cycle at the end (with the last R beat for reads, with B for writes).
//   AXI rules followed: valid is never withdrawn before ready, and no
//   valid depends combinationally on a ready.

module rv32_axi_bridge (
    input  wire         clk,
    input  wire         rst,

    input  wire         c0_req,
    input  wire         c0_we,
    input  wire [25:0]  c0_addr,
    input  wire [255:0] c0_wline,
    output wire         c0_rvalid,
    output wire         c0_done,

    input  wire         c1_req,
    input  wire [25:0]  c1_addr,
    output wire         c1_rvalid,
    output wire         c1_done,

    output wire [31:0]  rdata,
    input  wire [31:0]  ddr_base,

    // AXI4 master - write address
    output wire [0:0]   m_axi_awid,
    output reg  [31:0]  m_axi_awaddr,
    output wire [7:0]   m_axi_awlen,
    output wire [2:0]   m_axi_awsize,
    output wire [1:0]   m_axi_awburst,
    output wire         m_axi_awlock,
    output wire [3:0]   m_axi_awcache,
    output wire [2:0]   m_axi_awprot,
    output wire [3:0]   m_axi_awqos,
    output reg          m_axi_awvalid,
    input  wire         m_axi_awready,
    // write data
    output wire [31:0]  m_axi_wdata,
    output wire [3:0]   m_axi_wstrb,
    output wire         m_axi_wlast,
    output reg          m_axi_wvalid,
    input  wire         m_axi_wready,
    // write response
    input  wire [0:0]   m_axi_bid,
    input  wire [1:0]   m_axi_bresp,
    input  wire         m_axi_bvalid,
    output reg          m_axi_bready,
    // read address
    output wire [0:0]   m_axi_arid,
    output reg  [31:0]  m_axi_araddr,
    output wire [7:0]   m_axi_arlen,
    output wire [2:0]   m_axi_arsize,
    output wire [1:0]   m_axi_arburst,
    output wire         m_axi_arlock,
    output wire [3:0]   m_axi_arcache,
    output wire [2:0]   m_axi_arprot,
    output wire [3:0]   m_axi_arqos,
    output reg          m_axi_arvalid,
    input  wire         m_axi_arready,
    // read data
    input  wire [0:0]   m_axi_rid,
    input  wire [31:0]  m_axi_rdata,
    input  wire [1:0]   m_axi_rresp,
    input  wire         m_axi_rlast,
    input  wire         m_axi_rvalid,
    output reg          m_axi_rready
);
    // Constant burst attributes: 8 beats of 4 bytes, incrementing, normal
    // non-cacheable bufferable memory (AxCACHE = 0011).
    assign m_axi_awid    = 1'b0;
    assign m_axi_awlen   = 8'd7;
    assign m_axi_awsize  = 3'd2;
    assign m_axi_awburst = 2'b01;
    assign m_axi_awlock  = 1'b0;
    assign m_axi_awcache = 4'b0011;
    assign m_axi_awprot  = 3'b000;
    assign m_axi_awqos   = 4'd0;
    assign m_axi_arid    = 1'b0;
    assign m_axi_arlen   = 8'd7;
    assign m_axi_arsize  = 3'd2;
    assign m_axi_arburst = 2'b01;
    assign m_axi_arlock  = 1'b0;
    assign m_axi_arcache = 4'b0011;
    assign m_axi_arprot  = 3'b000;
    assign m_axi_arqos   = 4'd0;
    assign m_axi_wstrb   = 4'b1111;

    localparam S_IDLE = 3'd0, S_AW = 3'd1, S_W = 3'd2, S_B = 3'd3, S_AR = 3'd4, S_R = 3'd5, S_DONE = 3'd6;
    reg [2:0]   state;
    reg         grant;              // 0 = data cache, 1 = instruction cache
    reg [255:0] wbuf;
    reg [2:0]   wbeat;

    assign m_axi_wdata = wbuf[31:0];
    assign m_axi_wlast = (wbeat == 3'd7);

    wire rbeat   = (state == S_R) && m_axi_rvalid && m_axi_rready;
    assign rdata     = m_axi_rdata;
    assign c0_rvalid = rbeat && (grant == 1'b0);
    assign c1_rvalid = rbeat && (grant == 1'b1);

    reg done_r;
    // Reads finish with the last beat; writes with the B response.
    wire done_now = (rbeat && m_axi_rlast) || (state == S_B && m_axi_bvalid);
    assign c0_done = done_now && (grant == 1'b0);
    assign c1_done = done_now && (grant == 1'b1);

    always @(posedge clk) begin
        if (rst) begin
            state         <= S_IDLE;
            m_axi_awvalid <= 1'b0;
            m_axi_wvalid  <= 1'b0;
            m_axi_bready  <= 1'b0;
            m_axi_arvalid <= 1'b0;
            m_axi_rready  <= 1'b0;
            grant         <= 1'b0;
        end else begin
            case (state)
                S_IDLE: begin
                    if (c0_req) begin
                        grant <= 1'b0;
                        if (c0_we) begin
                            m_axi_awaddr  <= ddr_base + {6'd0, c0_addr};
                            m_axi_awvalid <= 1'b1;
                            wbuf          <= c0_wline;
                            wbeat         <= 3'd0;
                            state         <= S_AW;
                        end else begin
                            m_axi_araddr  <= ddr_base + {6'd0, c0_addr};
                            m_axi_arvalid <= 1'b1;
                            state         <= S_AR;
                        end
                    end else if (c1_req) begin
                        grant         <= 1'b1;
                        m_axi_araddr  <= ddr_base + {6'd0, c1_addr};
                        m_axi_arvalid <= 1'b1;
                        state         <= S_AR;
                    end
                end
                S_AW: if (m_axi_awready) begin
                    m_axi_awvalid <= 1'b0;
                    m_axi_wvalid  <= 1'b1;
                    state         <= S_W;
                end
                S_W: if (m_axi_wready) begin
                    wbuf  <= {32'd0, wbuf[255:32]};
                    wbeat <= wbeat + 3'd1;
                    if (wbeat == 3'd7) begin
                        m_axi_wvalid <= 1'b0;
                        m_axi_bready <= 1'b1;
                        state        <= S_B;
                    end
                end
                S_B: if (m_axi_bvalid) begin
                    m_axi_bready <= 1'b0;
                    state        <= S_DONE;
                end
                S_AR: if (m_axi_arready) begin
                    m_axi_arvalid <= 1'b0;
                    m_axi_rready  <= 1'b1;
                    state         <= S_R;
                end
                S_R: if (m_axi_rvalid && m_axi_rlast) begin
                    m_axi_rready <= 1'b0;
                    state        <= S_DONE;
                end
                // One idle cycle so the client can drop (or change) its
                // request before we look at it again.
                S_DONE: state <= S_IDLE;
                default: state <= S_IDLE;
            endcase
        end
    end
endmodule
