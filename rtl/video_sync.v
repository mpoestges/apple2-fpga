`timescale 1ns/1ps
`default_nettype none
module video_sync #(
    parameter CHARS_PER_LINE = 65, parameter LINES_PER_FRAME = 262,
    parameter H_VISIBLE = 40, parameter H_START = 0,
    parameter H_SYNC_START = 45, parameter H_SYNC_WIDTH = 5,
    parameter V_START = 20, parameter V_SYNC_START = 4, parameter V_SYNC_WIDTH = 3
) (
    input wire clk, input wire rst_n, input wire dot_ce,
    input wire [6:0] char_x, input wire [2:0] raster_y, input wire [8:0] line_y,
    input wire pixel_in,
    output wire h_blank, output wire v_blank, output wire visible,
    output reg sync_n, output reg video
);
    localparam V_VISIBLE = 24*8;
    assign h_blank = (char_x < H_START) || (char_x >= H_START + H_VISIBLE);
    assign v_blank = (line_y < V_START) || (line_y >= V_START + V_VISIBLE);
    assign visible = ~h_blank & ~v_blank;
    wire h_sync = (char_x >= H_SYNC_START) && (char_x < H_SYNC_START + H_SYNC_WIDTH);
    wire v_sync = (line_y >= V_SYNC_START) && (line_y < V_SYNC_START + V_SYNC_WIDTH);
    wire csync = v_sync ? ~h_sync : h_sync;
    always @(posedge clk) begin
        if (!rst_n) begin sync_n <= 1'b1; video <= 1'b0; end
        else if (dot_ce) begin
            sync_n <= ~csync;
            video <= csync ? 1'b0 : (visible & pixel_in);
        end
    end
endmodule
`default_nettype wire
