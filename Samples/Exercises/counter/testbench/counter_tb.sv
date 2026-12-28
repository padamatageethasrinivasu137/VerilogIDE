`timescale 1ns/1ps
module counter_tb;
    reg clk = 0, reset = 1, enable = 0;
    wire [2:0] q;
    integer i;
    counter #(.WIDTH(3)) dut(clk, reset, enable, q);
    always #5 clk = ~clk;

    initial begin
        $dumpfile("counter.vcd");
        $dumpvars(0, counter_tb);
        @(negedge clk);
        if (q !== 0) $fatal(1, "Reset failed");
        reset = 0;
        enable = 1;
        for (i = 1; i <= 10; i = i + 1) begin
            @(negedge clk);
            if (q !== i[2:0]) $fatal(1, "Cycle %d", i);
        end
        enable = 0;
        @(negedge clk);
        if (q !== 2) $fatal(1, "Hold failed");
        $display("PASS counter");
        $finish;
    end
endmodule
