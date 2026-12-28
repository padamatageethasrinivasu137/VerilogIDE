`timescale 1ns/1ps
// Pulse on an overlapping 101 sequence.
module sequence_fsm(input wire clk, reset, din, output reg hit);
    localparam IDLE = 0, ONE = 1, TEN = 2;
    reg [1:0] state;
    always @(posedge clk) begin
        if (reset) begin
            hit <= 0;
            state <= IDLE;
        end else begin
            hit <= (state == TEN) && din;
            case (state)
                ONE: state <= din ? ONE : TEN;
                default: state <= din ? ONE : IDLE;
            endcase
        end
    end
endmodule
