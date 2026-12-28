`timescale 1ns/1ps
module full_adder_tb;
    reg a, b, cin;
    wire sum, carry;
    integer i;
    full_adder dut(a, b, cin, sum, carry);

    initial begin
        $dumpfile("full_adder.vcd");
        $dumpvars(0, full_adder_tb);
        for (i = 0; i < 8; i = i + 1) begin
            {a, b, cin} = i;
            #1;
            if ({carry, sum} !== a + b + cin) $fatal(1, "Vector %d", i);
        end
        $display("PASS full_adder");
        $finish;
    end
endmodule
