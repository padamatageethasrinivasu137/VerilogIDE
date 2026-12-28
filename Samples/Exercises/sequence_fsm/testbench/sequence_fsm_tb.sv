`timescale 1ns/1ps
module sequence_fsm_tb;
    reg clk = 0, reset = 1, din = 0;
    reg [7:0] pattern = 8'b10101101;
    reg [2:0] history = 0;
    wire hit;
    integer i;
    sequence_fsm dut(clk, reset, din, hit);
    always #5 clk = ~clk;

    initial begin
        $dumpfile("sequence_fsm.vcd");
        $dumpvars(0, sequence_fsm_tb);
        @(negedge clk);
        if (hit !== 0) $fatal(1, "Reset failed");
        reset = 0;
        for (i = 7; i >= 0; i = i - 1) begin
            din = pattern[i];
            history = {history[1:0], din};
            @(negedge clk);
            if (hit !== (history == 3'b101)) $fatal(1, "Bit %d", i);
        end
        $display("PASS sequence_fsm");
        $finish;
    end
endmodule
