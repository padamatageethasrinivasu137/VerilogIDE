`timescale 1ns/1ps
module alu_tb;
    reg [3:0] a, b, expected;
    reg [1:0] op;
    wire [3:0] y;
    integer i;
    alu dut(a, b, op, y);

    initial begin
        $dumpfile("alu.vcd");
        $dumpvars(0, alu_tb);
        for (i = 0; i < 1024; i = i + 1) begin
            {op, a, b} = i;
            case (op)
                0: expected = a + b;
                1: expected = a + (~b) + 1;
                2: expected = (a | b) & ~(a & b);
                3: expected = ~(~a | ~b);
            endcase
            #1;
            if (y !== expected) $fatal(1, "Vector %d produced %h", i, y);
        end
        $display("PASS alu");
        $finish;
    end
endmodule
