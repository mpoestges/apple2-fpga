`timescale 1ns/1ps
`default_nettype none
module clockgen #(
    parameter CHARS_PER_LINE = 65, parameter RASTER_PER_CHAR = 8,
    parameter LINES_PER_FRAME = 262, parameter DOT_DIV = 2,
    parameter CHAR_DIV = 7, parameter V_TEXT_START = 20
) (
    input wire clk, input wire rst_n,
    output reg dot_ce, output reg char_ce,
    output wire phi0, output wire [3:0] phase,
    output reg [6:0] char_x, output reg [2:0] raster_y,
    output reg [4:0] char_row, output reg [8:0] line_y,
    output wire [6:0] char_x_next, output wire [2:0] raster_y_next,
    output wire [4:0] char_row_next, output wire [8:0] line_y_next,
    output wire eol, output wire eof
);
    reg [3:0] dot_cnt;
    always @(posedge clk) begin
        if (!rst_n) begin dot_cnt <= 0; dot_ce <= 1'b0; end
        else if (dot_cnt == DOT_DIV-1) begin dot_cnt <= 0; dot_ce <= 1'b1; end
        else begin dot_cnt <= dot_cnt + 1'b1; dot_ce <= 1'b0; end
    end
    reg [3:0] char_cnt;
    always @(posedge clk) begin
        if (!rst_n) begin char_cnt <= 0; char_ce <= 1'b0; end
        else begin
            char_ce <= 1'b0;
            if (dot_ce) begin
                if (char_cnt == CHAR_DIV-1) begin char_cnt <= 0; char_ce <= 1'b1; end
                else char_cnt <= char_cnt + 1'b1;
            end
        end
    end
    localparam PHI_DIV = DOT_DIV * CHAR_DIV;
    reg [3:0] phi_cnt;
    always @(posedge clk) begin
        if (!rst_n) phi_cnt <= 0;
        else if (phi_cnt == PHI_DIV-1) phi_cnt <= 0;
        else phi_cnt <= phi_cnt + 1'b1;
    end
    assign phi0 = (phi_cnt < PHI_DIV/2);
    assign phase = phi_cnt;
    assign eol = (char_x == CHARS_PER_LINE-1);
    assign eof = (line_y == LINES_PER_FRAME-1) & eol;
    wire ry_wrap = eol & (raster_y == RASTER_PER_CHAR-1);
    wire v_reset = eol & (line_y == V_TEXT_START-1);
    assign char_x_next = eol ? 7'd0 : char_x + 7'd1;
    assign line_y_next = !eol ? line_y
                       : (line_y == LINES_PER_FRAME-1) ? 9'd0 : line_y + 9'd1;
    assign raster_y_next = v_reset ? 3'd0 : !eol ? raster_y
                         : ry_wrap ? 3'd0 : raster_y + 3'd1;
    assign char_row_next = v_reset ? 5'd0 : !ry_wrap ? char_row
                         : (char_row == 23) ? 5'd0 : char_row + 5'd1;
    always @(posedge clk) begin
        if (!rst_n) begin
            char_x <= 0; raster_y <= 0; char_row <= 0; line_y <= 0;
        end else if (char_ce) begin
            char_x <= char_x_next; line_y <= line_y_next;
            raster_y <= raster_y_next; char_row <= char_row_next;
        end
    end
endmodule
`default_nettype wire
