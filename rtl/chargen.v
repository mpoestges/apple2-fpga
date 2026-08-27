`timescale 1ns/1ps
// ---------------------------------------------------------------------------
// Apple 1 - M3: Zeichengenerator (Ersatz fuer Signetics 2513) und
//              Pixel-Schieberegister
//
// 64 Zeichen, 5x7 Punkte, ASCII $20..$5F. Zeichencode ist ASCII minus $20,
// also 6 Bit. Rasterzeile 7 ist leer (Zeilenabstand).
//
// Pro Zeichenzeit werden 7 Dots ausgegeben: 5 Punkte + 2 Lueckenpunkte.
// Das Schieberegister wird bei char_ce geladen und danach mit dot_ce
// weitergeschoben; nachgeschobene Nullen erzeugen die Luecke von selbst.
//
// Der Zeichencode wird fuer die NAECHSTE Position geholt (char_x_next),
// weil char_ce gleichzeitig den Positionszaehler weiterstellt.
// ---------------------------------------------------------------------------
`default_nettype none

module chargen #(
    parameter HEXFILE = "rtl/chargen.hex"
) (
    input  wire        clk,
    input  wire [5:0]  code,       // ASCII - $20
    input  wire [2:0]  raster_y,
    output reg  [4:0]  slice       // 5 Punkte, Bit 4 = links
);

    reg [7:0] rom [0:511];
    initial $readmemh(HEXFILE, rom);

    always @(posedge clk)
        slice <= rom[{code, raster_y}][4:0];

endmodule


module pixel_shift (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        dot_ce,
    input  wire        char_ce,
    input  wire [4:0]  slice,
    output wire        pixel
);

    reg [4:0] sr;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n)          sr <= 5'b0;
        else if (char_ce)    sr <= slice;
        else if (dot_ce)     sr <= {sr[3:0], 1'b0};
    end

    assign pixel = sr[4];

endmodule

`default_nettype wire
