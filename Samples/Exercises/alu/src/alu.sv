`timescale 1ns/1ps
module alu(input wire [3:0] a, b, input wire [1:0] op, output reg [3:0] y);
    always @* begin
        case (op)
            0: y = a + b;
            1: y = a - b;
            2: y = a ^ b;
            3: y = a & b;
            default: y = 4'bxxxx;
        endcase
    end
endmodule
