`timescale 1ns/1ps
module half_adder_tb;
    reg a, b;
    wire sum, carry;
    integer i;
    half_adder dut(a, b, sum, carry);

    initial begin
        $dumpfile("half_adder.vcd");
        $dumpvars(0, half_adder_tb);
        for (i = 0; i < 4; i = i + 1) begin
            {a, b} = i;
            #1;
            if ({carry, sum} !== a + b) $fatal(1, "Vector %d", i);
        end
        $display("PASS half_adder");
        $finish;
    end
endmodule
