
`timescale 1ns/1ps

module and_gate_tb;

    reg a;
    reg b;
    wire y;

    integer i;

    and_gate uut (
        .a(a),
        .b(b),
        .y(y)
    );

    initial begin

        $dumpfile("and_gate.vcd");
        $dumpvars(0, and_gate_tb);

        for (i = 0; i < 4; i = i + 1) begin

            {a, b} = i;

            #10;

        end

        $finish;

    end

endmodule
