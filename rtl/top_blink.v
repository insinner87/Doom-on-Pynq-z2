// top_blink.v - stand-alone FPGA top level for the milestone 2 LED blink.
//
// PURPOSE
//   Runs sw/asm/blink.S on the single-cycle core (USE_PIPE = 0, default) or
//   the pipelined core (USE_PIPE = 1) with the program baked into on-chip RAM
//   at synthesis time. Needs no ARM software at all: program the bitstream
//   and the four LEDs count in binary (about 1 step/s single-cycle, 0.75 s pipeline).
//
// PORTS
//   sysclk   125 MHz board oscillator (pin H16 on the PYNQ-Z2)
//   btns[0]  BTN0 held = CPU reset
//   leds     LD0..LD3
//
// CLOCKING
//   MMCM: 125 MHz -> VCO 1000 MHz -> CPU clock: 50 MHz for the pipeline,
//   25 MHz for the single-cycle core (its whole fetch-to-writeback path is
//   ~20.7 ns after place-and-route, too long for 50 MHz; measured with Vivado 2023.1).
//   Reset is held until the MMCM locks.
//
// STATUS
//   Builds with Vivado 2023.1 (vivado/build_blink.tcl). Not yet run on the board.
//   The SoCs and blink program are verified in simulation (sim/run_m1.sh, run_m3.sh).

module top_blink #(
    parameter USE_PIPE = 0,
    parameter INIT_HEX = "blink.hex"
) (
    input  wire       sysclk,
    input  wire [3:0] btns,
    output wire [3:0] leds
);
    wire clkfb, clk50_u, clk, locked;
    MMCME2_BASE #(
        .CLKIN1_PERIOD(8.0), .DIVCLK_DIVIDE(1), .CLKFBOUT_MULT_F(8.0), .CLKOUT0_DIVIDE_F(USE_PIPE ? 20.0 : 40.0)
    ) u_mmcm (
        .CLKIN1(sysclk), .CLKFBIN(clkfb), .CLKFBOUT(clkfb), .CLKFBOUTB(),
        .CLKOUT0(clk50_u), .CLKOUT0B(), .CLKOUT1(), .CLKOUT1B(), .CLKOUT2(), .CLKOUT2B(),
        .CLKOUT3(), .CLKOUT3B(), .CLKOUT4(), .CLKOUT5(), .CLKOUT6(),
        .LOCKED(locked), .PWRDWN(1'b0), .RST(1'b0)
    );
    BUFG u_bufg (.I(clk50_u), .O(clk));

    // Synchronous reset: MMCM not locked, or BTN0 pressed.
    reg [2:0] rst_sr = 3'b111;
    always @(posedge clk) rst_sr <= {rst_sr[1:0], !locked || btns[0]};
    wire rst = rst_sr[2];

    generate
        if (USE_PIPE) begin : g_pipe
            soc_bram #(.RAM_WORDS(1024), .INIT_HEX(INIT_HEX), .US_DIV(50)) u_soc (
                .clk(clk), .rst(rst), .leds(leds), .btns(btns), .sws(2'b00),
                .con_valid(), .con_data(), .exit_valid(), .exit_code(),
                .retire_valid(), .retire_pc(), .retire_instr(), .retire_rd_we(), .retire_rd(),
                .retire_rd_data(), .trap(), .st_valid(), .st_addr(), .st_data(), .st_be()
            );
        end else begin : g_single
            soc_single #(.RAM_WORDS(1024), .INIT_HEX(INIT_HEX), .US_DIV(25)) u_soc (
                .clk(clk), .rst(rst), .leds(leds), .btns(btns), .sws(2'b00),
                .con_valid(), .con_data(), .exit_valid(), .exit_code(),
                .retire_valid(), .retire_pc(), .retire_instr(), .retire_rd_we(), .retire_rd(),
                .retire_rd_data(), .trap(), .st_valid(), .st_addr(), .st_data(), .st_be()
            );
        end
    endgenerate
endmodule
