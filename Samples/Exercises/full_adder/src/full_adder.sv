`timescale 1ns/1ps
module full_adder(input wire a, b, cin, output wire sum, carry);
    wire partial, c0, c1;
    half_adder low(a, b, partial, c0);
    half_adder high(partial, cin, sum, c1);
    assign carry = c0 | c1;
endmodule
