// rv32_mmio.v - memory-mapped I/O registers at 0x2000_0000.
//
// PURPOSE
//   The CPU-visible peripherals shared by all SoC variants: LEDs, a console
//   output port, an "exit" register used by test programs, a keyboard event
//   FIFO, free-running timers and the board buttons/switches.
//
// REGISTER MAP (offset from 0x2000_0000; also tools/RvSim.java, sw/common/mmio.h)
//   0x00 LED        RW  bits [3:0] drive the four green LEDs
//   0x04 CONSOLE    W   low byte = character to print (simulation: printed by
//                       the testbench; board: queued for the ARM, see axil_regs)
//   0x08 EXIT       W   program finished, value = exit code (0 = pass)
//   0x0C KEY        R   keyboard event FIFO; bit31 = an event was available,
//                       bit8 = 1 key down / 0 key up, bits [7:0] = Doom key code.
//                       Reading pops the event.
//   0x10 TIME_MS    R   milliseconds since reset
//   0x14 TIME_US    R   microseconds since reset (wraps after ~71 minutes)
//   0x18 CYCLE_LO   R   clock cycles since reset, low word
//   0x1C CYCLE_HI   R   ... high word
//   0x20 BUTTONS    R   {26'b0, sw[1:0], btn[3:0]}
//   0x24 PRESENT    W   "a frame is complete in the framebuffer" (counts frames;
//                       testbenches snapshot the framebuffer on this write)
//   0x28 VSYNC      R   number of display vertical syncs since reset
//
// PORTS
//   clk, rst          CPU clock and reset
//   req, we, addr,    the access in the core's memory stage (addr[7:0] used).
//   be, wdata         'req' must already be qualified with "address is MMIO".
//   advance           the access completes this cycle. Writes and the KEY pop
//                     only happen when advance=1, so a stalled pipeline that
//                     holds the same access for several cycles still causes
//                     exactly one side effect.
//   rdata             combinational read data (valid in the same cycle)
//   leds, btns, sws   board I/O
//   con_valid/data    one-cycle pulse per character written to CONSOLE
//   exit_valid/code   one-cycle pulse when EXIT is written
//   present           one-cycle pulse when PRESENT is written
//   key_push/data     push a keyboard event {down, code[7:0]} into the FIFO
//   vsync_count       frame counter from the video block (already in clk domain)
//
// TIMING
//   Reads are combinational from registered state. TIME_US advances every
//   US_DIV clocks (US_DIV = clock in MHz, e.g. 50 at 50 MHz).

module rv32_mmio #(
    parameter US_DIV = 50
) (
    input  wire        clk,
    input  wire        rst,
    input  wire        req,
    input  wire        we,
    input  wire [31:0] addr,
    input  wire [3:0]  be,
    input  wire [31:0] wdata,
    input  wire        advance,
    output reg  [31:0] rdata,

    output reg  [3:0]  leds,
    input  wire [3:0]  btns,
    input  wire [1:0]  sws,

    output wire        con_valid,
    output wire [7:0]  con_data,
    output wire        exit_valid,
    output wire [31:0] exit_code,
    output wire        present,

    input  wire        key_push,
    input  wire [8:0]  key_data,
    input  wire [31:0] vsync_count
);
    wire [7:0] off  = addr[7:0];
    wire       wr   = req && we && advance;
    wire       rd   = req && !we && advance;

    // ---------------- keyboard FIFO (16 entries) ----------------
    reg [8:0] kfifo [0:15];
    reg [3:0] k_wp, k_rp;
    reg [4:0] k_cnt;
    wire      k_empty = (k_cnt == 5'd0);
    wire      k_pop   = rd && (off == 8'h0C) && !k_empty;
    wire      k_put   = key_push && (k_cnt != 5'd16);    // drop if full

    always @(posedge clk) begin
        if (rst) begin
            k_wp <= 4'd0; k_rp <= 4'd0; k_cnt <= 5'd0;
        end else begin
            if (k_put) begin kfifo[k_wp] <= key_data; k_wp <= k_wp + 4'd1; end
            if (k_pop) k_rp <= k_rp + 4'd1;
            k_cnt <= k_cnt + {4'd0, k_put} - {4'd0, k_pop};
        end
    end

    // ---------------- timers ----------------
    reg [7:0]  us_pre;          // divides clk down to 1 MHz
    reg [9:0]  ms_pre;          // divides 1 MHz down to 1 kHz
    reg [31:0] time_us, time_ms;
    reg [63:0] cycles;

    always @(posedge clk) begin
        if (rst) begin
            us_pre <= 8'd0; ms_pre <= 10'd0;
            time_us <= 32'd0; time_ms <= 32'd0; cycles <= 64'd0;
        end else begin
            cycles <= cycles + 64'd1;
            if (us_pre == US_DIV - 1) begin
                us_pre  <= 8'd0;
                time_us <= time_us + 32'd1;
                if (ms_pre == 10'd999) begin
                    ms_pre  <= 10'd0;
                    time_ms <= time_ms + 32'd1;
                end else
                    ms_pre <= ms_pre + 10'd1;
            end else
                us_pre <= us_pre + 8'd1;
        end
    end

    // ---------------- LEDs ----------------
    always @(posedge clk) begin
        if (rst)                         leds <= 4'd0;
        else if (wr && off == 8'h00 && be[0]) leds <= wdata[3:0];
    end

    // ---------------- write pulses ----------------
    assign con_valid  = wr && (off == 8'h04);
    assign con_data   = wdata[7:0];
    assign exit_valid = wr && (off == 8'h08);
    assign exit_code  = wdata;
    assign present    = wr && (off == 8'h24);

    // ---------------- read mux ----------------
    always @* begin
        case (off)
            8'h00:   rdata = {28'd0, leds};
            8'h0C:   rdata = k_empty ? 32'd0 : {1'b1, 22'd0, kfifo[k_rp]};
            8'h10:   rdata = time_ms;
            8'h14:   rdata = time_us;
            8'h18:   rdata = cycles[31:0];
            8'h1C:   rdata = cycles[63:32];
            8'h20:   rdata = {26'd0, sws, btns};
            8'h28:   rdata = vsync_count;
            default: rdata = 32'd0;
        endcase
    end
endmodule
