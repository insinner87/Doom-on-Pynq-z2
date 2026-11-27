// axil_regs.v - AXI4-Lite control/status registers seen by the ARM (PS).
//
// PURPOSE
//   The ARM running PYNQ Linux uses these registers to load and supervise
//   the RISC-V system: hold the CPU in reset while it copies the program and
//   WAD into DDR, tell the bridge where that DDR buffer is, forward keyboard
//   events, and collect console output and the exit status.
//
// REGISTER MAP (byte offsets; the PS sees them at the AXI GP0 base address
// assigned in the Vivado block design, 0x4000_0000 by default)
//   0x00 CTRL       RW  bit0 = CPU reset (1 = held in reset; resets to 1)
//   0x04 DDR_BASE   RW  physical address of the 64 MiB buffer mapped at
//                       CPU address 0x8000_0000
//   0x08 KEY        W   push keyboard event: bit8 = 1 down / 0 up, [7:0] key
//   0x0C CONSOLE    R   pop console byte: bit8 = valid, [7:0] character
//   0x10 STATUS     R   bit0 exited, bit1 trapped, bit2 console overflowed
//   0x14 EXIT_CODE  R   value the program wrote to EXIT
//   0x18 MAGIC      R   0x52563332 ("RV32") - checks the overlay is loaded
//   0x1C PC         R   pc of the most recently retired instruction
//   0x20 TRAP_PC    R   pc of the first illegal/misaligned instruction
//   0x24 FRAMES     R   number of frames the program has presented
//   0x28 CYCLES     R   CPU clock cycles since reset released (low word)
//
// PORTS
//   clk, rst          AXI clock (= CPU clock) and reset
//   s_axil_*          AXI4-Lite slave (32-bit data, byte address)
//   cpu_reset         to the CPU subsystem
//   ddr_base          to rv32_axi_bridge
//   key_push/data     to rv32_mmio's keyboard FIFO
//   con_pop/con_data/con_empty   console FIFO read side
//   status inputs     from the CPU subsystem (already sticky where needed)
//
// TIMING
//   One transaction at a time; a read returns data one cycle after the
//   address handshake (two for CONSOLE, which pops a block-RAM FIFO).

module axil_regs (
    input  wire        clk,
    input  wire        rst,

    input  wire [7:0]  s_axil_awaddr,
    input  wire        s_axil_awvalid,
    output reg         s_axil_awready,
    input  wire [31:0] s_axil_wdata,
    input  wire [3:0]  s_axil_wstrb,
    input  wire        s_axil_wvalid,
    output reg         s_axil_wready,
    output wire [1:0]  s_axil_bresp,
    output reg         s_axil_bvalid,
    input  wire        s_axil_bready,
    input  wire [7:0]  s_axil_araddr,
    input  wire        s_axil_arvalid,
    output reg         s_axil_arready,
    output reg  [31:0] s_axil_rdata,
    output wire [1:0]  s_axil_rresp,
    output reg         s_axil_rvalid,
    input  wire        s_axil_rready,

    output reg         cpu_reset,
    output reg  [31:0] ddr_base,
    output reg         key_push,
    output reg  [8:0]  key_data,
    output reg         con_pop,
    input  wire [7:0]  con_data,
    input  wire        con_empty,
    input  wire        con_overflow,
    input  wire        exited,
    input  wire [31:0] exit_code,
    input  wire        trapped,
    input  wire [31:0] trap_pc,
    input  wire [31:0] cur_pc,
    input  wire [31:0] frames,
    input  wire [31:0] cycles
);
    assign s_axil_bresp = 2'b00;
    assign s_axil_rresp = 2'b00;

    // ---------------- writes ----------------
    always @(posedge clk) begin
        if (rst) begin
            s_axil_awready <= 1'b0;
            s_axil_wready  <= 1'b0;
            s_axil_bvalid  <= 1'b0;
            cpu_reset      <= 1'b1;
            ddr_base       <= 32'h0;
            key_push       <= 1'b0;
            key_data       <= 9'd0;
        end else begin
            key_push <= 1'b0;
            // Accept address and data together, once both are offered.
            if (!s_axil_bvalid && s_axil_awvalid && s_axil_wvalid && !s_axil_awready) begin
                s_axil_awready <= 1'b1;
                s_axil_wready  <= 1'b1;
                case (s_axil_awaddr[7:2])
                    6'h00: cpu_reset <= s_axil_wdata[0];
                    6'h01: ddr_base  <= s_axil_wdata;
                    6'h02: begin key_push <= 1'b1; key_data <= s_axil_wdata[8:0]; end
                    default: ;
                endcase
            end else begin
                s_axil_awready <= 1'b0;
                s_axil_wready  <= 1'b0;
            end
            if (s_axil_awready) s_axil_bvalid <= 1'b1;
            else if (s_axil_bvalid && s_axil_bready) s_axil_bvalid <= 1'b0;
        end
    end

    // ---------------- reads ----------------
    localparam R_IDLE = 2'd0, R_POP = 2'd1, R_DATA = 2'd2;
    reg [1:0] rstate;
    reg [5:0] raddr;
    reg       con_valid_q;

    always @(posedge clk) begin
        if (rst) begin
            rstate         <= R_IDLE;
            s_axil_arready <= 1'b0;
            s_axil_rvalid  <= 1'b0;
            con_pop        <= 1'b0;
        end else begin
            s_axil_arready <= 1'b0;
            con_pop        <= 1'b0;
            case (rstate)
                R_IDLE: if (s_axil_arvalid && !s_axil_arready) begin
                    s_axil_arready <= 1'b1;
                    raddr          <= s_axil_araddr[7:2];
                    if (s_axil_araddr[7:2] == 6'h03) begin
                        // Console: pop now, FIFO data is ready next cycle.
                        con_valid_q <= !con_empty;
                        con_pop     <= !con_empty;
                        rstate      <= R_POP;
                    end else
                        rstate <= R_DATA;
                end
                R_POP: rstate <= R_DATA;
                R_DATA: begin
                    if (!s_axil_rvalid) begin
                        s_axil_rvalid <= 1'b1;
                        case (raddr)
                            6'h00: s_axil_rdata <= {31'd0, cpu_reset};
                            6'h01: s_axil_rdata <= ddr_base;
                            6'h03: s_axil_rdata <= {23'd0, con_valid_q, con_valid_q ? con_data : 8'd0};
                            6'h04: s_axil_rdata <= {29'd0, con_overflow, trapped, exited};
                            6'h05: s_axil_rdata <= exit_code;
                            6'h06: s_axil_rdata <= 32'h52563332;
                            6'h07: s_axil_rdata <= cur_pc;
                            6'h08: s_axil_rdata <= trap_pc;
                            6'h09: s_axil_rdata <= frames;
                            6'h0A: s_axil_rdata <= cycles;
                            default: s_axil_rdata <= 32'd0;
                        endcase
                    end else if (s_axil_rready) begin
                        s_axil_rvalid <= 1'b0;
                        rstate        <= R_IDLE;
                    end
                end
                default: rstate <= R_IDLE;
            endcase
        end
    end
endmodule
