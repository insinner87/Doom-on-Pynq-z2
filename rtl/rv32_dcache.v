// rv32_dcache.v - direct-mapped, write-back, write-allocate data cache.
//
// PURPOSE
//   Lets the pipelined core use the 64 MiB DDR window (0x8000_0000) at
//   close to block-RAM speed. Doom's heap, WAD, stack, globals and its 8-bit
//   render buffer all live in DDR; most accesses hit in this cache.
//
// ORGANISATION
//   LINES lines of 32 bytes (8 words). Default 1024 lines = 32 KiB.
//   Data array: rv32_ram_sdp, one 32-bit word per entry, byte-write enables.
//   Tag array : rv32_ram_sdp, one tag per line.
//   Valid and dirty bits: flip-flops (so reset can clear them in one cycle).
//   Address split (window offset = addr[25:0]):
//     [4:2] word in line, [IW+4:5] line index, [25:IW+5] tag.
//
// PORTS (core side, see rv32_core_pipe.v for the protocol)
//   pre_addr, pre_req   access that will be in MEM next cycle (pre_req must be
//                       qualified with "address is in the DDR window")
//   addr, req, we,      the access in MEM this cycle (same qualification)
//   be, wdata
//   advance             MEM completes this cycle (store hits write only then)
//   rdata               word for the MEM access (valid when !stall)
//   stall               MEM access not ready
// PORTS (memory side, to rv32_axi_bridge)
//   mem_req/we/addr     line transfer request, held until mem_done
//   mem_wline           256-bit victim line for write-backs
//   mem_rvalid/rdata    refill data, one word per beat, words 0..7 in order
//   mem_done            transfer finished (one-cycle pulse)
//
// TIMING
//   Hit: data in MEM one cycle after the address was presented, no stall.
//   Miss, clean victim: request + DDR latency + 8 beats + 1 restart cycle.
//   Miss, dirty victim: + 9 cycles to read the victim + the write burst.
//   Store hit followed by a load of the same word in the next instruction:
//   one stall cycle (block-RAM read/write collision, re-read).

module rv32_dcache #(
    parameter LINES = 1024
) (
    input  wire         clk,
    input  wire         rst,

    input  wire [31:0]  pre_addr,
    input  wire         pre_req,
    input  wire [31:0]  addr,
    input  wire         req,
    input  wire         we,
    input  wire [3:0]   be,
    input  wire [31:0]  wdata,
    input  wire         advance,
    output wire [31:0]  rdata,
    output wire         stall,

    output reg          mem_req,
    output reg          mem_we,
    output reg  [25:0]  mem_addr,
    output reg  [255:0] mem_wline,
    input  wire         mem_rvalid,
    input  wire [31:0]  mem_rdata,
    input  wire         mem_done
);
    localparam IW = $clog2(LINES);          // index bits
    localparam TW = 26 - 5 - IW;            // tag bits

    localparam S_IDLE = 3'd0, S_WB_READ = 3'd1, S_WB = 3'd2, S_REFILL = 3'd3, S_RESTART = 3'd4;
    reg [2:0] state;

    // ---------------- address fields ----------------
    wire [IW-1:0] pre_idx  = pre_addr[IW+4:5];
    wire [IW-1:0] idx      = addr[IW+4:5];
    wire [TW-1:0] tag      = addr[25:IW+5];
    wire [2:0]    word     = addr[4:2];

    // ---------------- arrays ----------------
    reg  [LINES-1:0] valid, dirty;
    reg              valid_q;               // valid bit of the line read last cycle
    wire [TW-1:0]    tag_q;                 // tag read last cycle
    reg              req_q;                 // a cached access was presented last cycle
    reg  [31:0]      addr_q;

    // Read port address: the FSM borrows it to read out a dirty victim.
    reg  [2:0]       fsm_word;
    reg  [IW-1:0]    miss_idx;
    wire             core_port = (state == S_IDLE) || (state == S_RESTART);
    wire [IW+2:0]    rd_waddr  = core_port ? {pre_idx, pre_addr[4:2]} : {miss_idx, fsm_word};

    // Write port: store hits or refill beats.
    reg  [2:0]       beat;
    reg  [TW-1:0]    miss_tag;
    wire             hit       = req_q && valid_q && (tag_q == tag);
    wire             st_write  = (state == S_IDLE) && hit && we && advance;
    wire             rf_write  = (state == S_REFILL) && mem_rvalid;
    wire [IW+2:0]    wr_waddr  = rf_write ? {miss_idx, beat} : {idx, word};
    wire [3:0]       wr_be     = rf_write ? 4'b1111 : (st_write ? be : 4'b0000);
    wire [31:0]      wr_data   = rf_write ? mem_rdata : wdata;

    wire [31:0] data_q;
    rv32_ram_sdp #(.WIDTH(32), .DEPTH(LINES*8), .NB(4)) u_data (
        .wclk(clk), .we(wr_be), .waddr(wr_waddr), .wdata(wr_data),
        .rclk(clk), .re(1'b1), .raddr(rd_waddr), .rdata(data_q)
    );

    wire tag_we = (state == S_REFILL) && mem_done;
    rv32_ram_sdp #(.WIDTH(TW), .DEPTH(LINES), .NB(1)) u_tag (
        .wclk(clk), .we(tag_we), .waddr(miss_idx), .wdata(miss_tag),
        .rclk(clk), .re(core_port), .raddr(pre_idx), .rdata(tag_q)
    );

    // Store hit and the next read of the same word in the same cycle.
    reg coll_q;

    assign rdata = data_q;
    assign stall = (state != S_IDLE) || coll_q || (req_q && !hit);

    // ---------------- control ----------------
    integer i;
    always @(posedge clk) begin
        if (rst) begin
            state   <= S_IDLE;
            valid   <= {LINES{1'b0}};
            dirty   <= {LINES{1'b0}};
            req_q   <= 1'b0;
            valid_q <= 1'b0;
            coll_q  <= 1'b0;
            mem_req <= 1'b0;
        end else begin
            if (core_port) begin
                req_q   <= pre_req;
                addr_q  <= pre_addr;
                valid_q <= valid[pre_idx];
            end
            coll_q <= st_write && pre_req && ({pre_idx, pre_addr[4:2]} == {idx, word});
            if (st_write) dirty[idx] <= 1'b1;

            case (state)
                S_IDLE: if (req_q && !hit && !coll_q) begin
                    miss_idx <= idx;
                    miss_tag <= tag;
                    if (valid_q && dirty[idx]) begin
                        // Write the victim back first: read its 8 words.
                        mem_addr <= {tag_q, idx, 5'd0};
                        fsm_word <= 3'd0;
                        beat     <= 3'd0;
                        state    <= S_WB_READ;
                    end else begin
                        mem_req  <= 1'b1;
                        mem_we   <= 1'b0;
                        mem_addr <= {tag, idx, 5'd0};
                        beat     <= 3'd0;
                        state    <= S_REFILL;
                    end
                end
                S_WB_READ: begin
                    // fsm_word is the address being read this cycle; data_q
                    // holds the word requested the cycle before.
                    if (fsm_word != 3'd0 || beat != 3'd0)
                        mem_wline[beat*32 +: 32] <= data_q;
                    if (fsm_word != 3'd0 || beat != 3'd0) beat <= beat + 3'd1;
                    if (beat == 3'd7) begin
                        mem_req <= 1'b1;
                        mem_we  <= 1'b1;
                        state   <= S_WB;
                    end
                    fsm_word <= fsm_word + 3'd1;
                end
                S_WB: if (mem_done) begin
                    dirty[miss_idx] <= 1'b0;
                    mem_req  <= 1'b1;
                    mem_we   <= 1'b0;
                    mem_addr <= {miss_tag, miss_idx, 5'd0};
                    beat     <= 3'd0;
                    state    <= S_REFILL;
                end else begin
                    mem_req <= mem_req;
                end
                S_REFILL: begin
                    if (mem_rvalid) beat <= beat + 3'd1;
                    if (mem_done) begin
                        mem_req          <= 1'b0;
                        valid[miss_idx]  <= 1'b1;
                        dirty[miss_idx]  <= 1'b0;
                        state            <= S_RESTART;
                    end
                end
                S_RESTART: state <= S_IDLE;     // re-read with the new contents
                default:   state <= S_IDLE;
            endcase
        end
    end
endmodule
