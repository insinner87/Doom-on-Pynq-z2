// tb_rv32i.v
// Testbench for rv32i_core. Runs prog.hex and checks the LED register.
//
// Program (prog.hex):
//   addi x1, x0, 5      ; x1 = 5
//   addi x2, x0, 7      ; x2 = 7
//   add  x3, x1, x2     ; x3 = 12
//   lui  x4, 0x1        ; x4 = 0x1000 (LED address)
//   sw   x3, 0(x4)      ; led = 12
//   jal  x0, 0          ; spin forever

`timescale 1ns/1ps

module tb_rv32i;
    reg  clk = 1'b0;
    reg  rst = 1'b1;
    wire [31:0] led;

    rv32i_core #(.MEM_WORDS(256), .INIT_HEX("prog.hex")) dut (
        .clk(clk), .rst(rst), .led(led)
    );

    always #5 clk = ~clk;

    initial begin
        repeat (2) @(posedge clk);
        rst = 1'b0;
        repeat (20) @(posedge clk);

        $display("x1=%0d x2=%0d x3=%0d", dut.rf[1], dut.rf[2], dut.rf[3]);
        if (led === 32'd12)
            $display("PASS: led = %0d", led);
        else
            $display("FAIL: led = %0d (expected 12)", led);
        $finish;
    end
endmodule
