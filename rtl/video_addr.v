`timescale 1ns/1ps
`default_nettype none
module video_addr (
    input  wire [4:0]  char_row,
    input  wire [6:0]  char_x,
    input  wire        page2,
    output wire [15:0] addr
);
    wire [2:0] row_lo = char_row[2:0];
    wire [1:0] row_hi = char_row[4:3];
    wire [15:0] base   = page2 ? 16'h0800 : 16'h0400;
    wire [15:0] off_lo = {6'b0, row_lo, 7'b0};
    wire [15:0] off_hi = {10'b0, row_hi, 3'b0} + {8'b0, row_hi, 5'b0};
    assign addr = base + off_lo + off_hi + {9'b0, char_x};
endmodule
`default_nettype wire
