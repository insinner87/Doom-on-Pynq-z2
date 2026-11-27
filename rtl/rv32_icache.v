// rv32_icache.v - direct-mapped, read-only instruction cache.
//
// PURPOSE
//   Feeds the pipeline's fetch stage from the DDR window. Code is never
//   written by the CPU, so the cache has no dirty state and no write path
//   other than refills.
//
// ORGANISATION
//   LINES lines of 32 bytes (default 512 = 16 KiB). Data and tags in block
//   RAM (rv32_ram_sdp), valid bits in flip-flops (cleared by reset, so a
//   freshly loaded program is always fetched from DDR).
//
// PORTS (core side)
//   addr, req     fetch address presented this cycle (rv32_core_pipe i_addr,
//                 req must be 0 during reset)
//   rdata         instruction for the address presented last cycle
//   stall         rdata not valid yet; the core re-presents the same address
// PORTS (memory side, to rv32_axi_bridge)
//   mem_req/addr  line read request (held until mem_done)
//   mem_rvalid/rdata/done   refill beats, words 0..7 in order
//
// TIMING
//   Hit: no stall. Miss: request + DDR latency + 8 beats + 1 restart cycle.

module rv32_icache #(
    parameter LINES = 512
) (
    input  wire        clk,
    input  wire        rst,

    input  wire [31:0] addr,
    input  wire        req,
    output wire [31:0] rdata,
    output wire        stall,

    output reg         mem_req,
    output reg  [25:0] mem_addr,
    input  wire        mem_rvalid,
    input  wire [31:0] mem_rdata,
    input  wire        mem_done
);
    localparam IW = $clog2(LINES);
    localparam TW = 26 - 5 - IW;

    localparam S_IDLE = 2'd0, S_REFILL = 2'd1, S_RESTART = 2'd2;
    reg [1:0] state;

    wire [IW-1:0] idx = addr[IW+4:5];

    reg  [LINES-1:0] valid;
    reg              valid_q, req_q;
    reg  [31:0]      addr_q;               // address presented last cycle
    wire [TW-1:0]    tag_q;
    wire [IW-1:0]    idx_q = addr_q[IW+4:5];
    wire [TW-1:0]    tagv_q = addr_q[25:IW+5];

    reg  [2:0]       beat;
    reg  [IW-1:0]    miss_idx;
    reg  [TW-1:0]    miss_tag;

    wire core_port = (state != S_REFILL);
    wire hit       = req_q && valid_q && (tag_q == tagv_q);

    wire [31:0] data_q;
    rv32_ram_sdp #(.WIDTH(32), .DEPTH(LINES*8), .NB(4)) u_data (
        .wclk(clk), .we({4{state == S_REFILL && mem_rvalid}}), .waddr({miss_idx, beat}),
        .wdata(mem_rdata),
        .rclk(clk), .re(core_port), .raddr({idx, addr[4:2]}), .rdata(data_q)
    );

    rv32_ram_sdp #(.WIDTH(TW), .DEPTH(LINES), .NB(1)) u_tag (
        .wclk(clk), .we(state == S_REFILL && mem_done), .waddr(miss_idx), .wdata(miss_tag),
        .rclk(clk), .re(core_port), .raddr(idx), .rdata(tag_q)
    );

    assign rdata = data_q;
    assign stall = (state != S_IDLE) || (req_q && !hit);

    always @(posedge clk) begin
        if (rst) begin
            state   <= S_IDLE;
            valid   <= {LINES{1'b0}};
            req_q   <= 1'b0;
            valid_q <= 1'b0;
            mem_req <= 1'b0;
        end else begin
            if (core_port) begin
                req_q   <= req;
                addr_q  <= addr;
                valid_q <= valid[idx];
            end
            case (state)
                S_IDLE: if (req_q && !hit) begin
                    miss_idx <= idx_q;
                    miss_tag <= tagv_q;
                    mem_req  <= 1'b1;
                    mem_addr <= {tagv_q, idx_q, 5'd0};
                    beat     <= 3'd0;
                    state    <= S_REFILL;
                end
                S_REFILL: begin
                    if (mem_rvalid) beat <= beat + 3'd1;
                    if (mem_done) begin
                        mem_req         <= 1'b0;
                        valid[miss_idx] <= 1'b1;
                        state           <= S_RESTART;
                    end
                end
                S_RESTART: state <= S_IDLE;
                default:   state <= S_IDLE;
            endcase
        end
    end
endmodule
