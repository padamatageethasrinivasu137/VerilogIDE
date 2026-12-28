`timescale 1ns/1ps
module counter #(parameter WIDTH = 8) (
    input wire clk, reset, enable, output reg [WIDTH-1:0] q
);
    always @(posedge clk)
        if (reset) q <= 0;
        else if (enable) q <= q + 1'b1;
endmodule
