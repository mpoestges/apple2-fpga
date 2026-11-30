`timescale 1ns/1ps
// ---------------------------------------------------------------------------
// M10 - VGA-Timing 640x480 bei 60 Hz
//
// Der Scaler im Displayboard erwartet Standardmodi. Das originale
// Apple-II-Signal mit 15,7 kHz und 262 Zeilen ist keiner - deshalb wird
// hier echtes VGA erzeugt und das Apple-Bild hineingeschrieben.
//
// Zeitwerte nach VESA, Pixeltakt 25,175 MHz:
//
//   horizontal   sichtbar 640, Vorlauf 16, Sync 96, Ruecklauf 48  = 800
//   vertikal     sichtbar 480, Vorlauf 10, Sync  2, Ruecklauf 33  = 525
//
//   Zeilenfrequenz  25,175 MHz / 800       = 31,469 kHz
//   Bildfrequenz    31,469 kHz / 525       = 59,94 Hz
//
// Beide Sync-Signale sind negativ, also im Sync-Bereich low.
//
// Das Apple-II-Bild ist 280 x 192 Punkte. Mit Faktor 2 wird daraus
// 560 x 384, mittig im 640x480-Fenster - links und rechts 40 Punkte
// Rand, oben und unten 48.
// ---------------------------------------------------------------------------
`default_nettype none

module vga_timing #(
    parameter H_VISIBLE = 640,
    parameter H_FRONT   = 16,
    parameter H_SYNC    = 96,
    parameter H_BACK    = 48,
    parameter V_VISIBLE = 480,
    parameter V_FRONT   = 10,
    parameter V_SYNC    = 2,
    parameter V_BACK    = 33
) (
    input  wire        clk,        // 25,175 MHz Pixeltakt
    input  wire        rst_n,

    output reg  [9:0]  hpos,       // 0..H_TOTAL-1
    output reg  [9:0]  vpos,       // 0..V_TOTAL-1
    output wire        hsync,      // negativ
    output wire        vsync,      // negativ
    output wire        visible,    // sichtbarer Bereich
    output wire        frame_start // ein Takt zu Bildbeginn
);

    localparam H_TOTAL = H_VISIBLE + H_FRONT + H_SYNC + H_BACK;   // 800
    localparam V_TOTAL = V_VISIBLE + V_FRONT + V_SYNC + V_BACK;   // 525

    // Synchroner Reset. Ein asynchroner waere hier schaedlich: hpos und vpos
    // bilden die Leseadresse des Bildspeichers, und ein Reset, der nicht zum
    // Takt passt, kann die Adresse mitten im Zugriff umschalten - Vivado
    // meldet das als REQP-Verletzung am RAMB-Adresspin.
    always @(posedge clk) begin
        if (!rst_n) begin
            hpos <= 10'd0;
            vpos <= 10'd0;
        end else if (hpos == H_TOTAL-1) begin
            hpos <= 10'd0;
            vpos <= (vpos == V_TOTAL-1) ? 10'd0 : vpos + 10'd1;
        end else begin
            hpos <= hpos + 10'd1;
        end
    end

    // Sync liegt nach dem sichtbaren Bereich und dem Vorlauf
    assign hsync = ~((hpos >= H_VISIBLE + H_FRONT) &&
                     (hpos <  H_VISIBLE + H_FRONT + H_SYNC));
    assign vsync = ~((vpos >= V_VISIBLE + V_FRONT) &&
                     (vpos <  V_VISIBLE + V_FRONT + V_SYNC));

    assign visible     = (hpos < H_VISIBLE) && (vpos < V_VISIBLE);
    assign frame_start = (hpos == 10'd0) && (vpos == 10'd0);

endmodule


// ---------------------------------------------------------------------------
// Testmuster fuer M10
//
// Erzeugt ohne Speicher und ohne CPU ein Bild, an dem sich Geometrie und
// Farbwiedergabe pruefen lassen:
//
//   - Rahmen um den sichtbaren Bereich (alle vier Raender sichtbar?)
//   - Rahmen um das Apple-Fenster 560x384 (sitzt es mittig?)
//   - Farbbalken in der Bildmitte (alle 64 Farben unterscheidbar?)
//   - Schachbrett aus 8x8-Bloecken (Pixelgenauigkeit)
// ---------------------------------------------------------------------------
module vga_testpattern (
    input  wire [9:0] hpos,
    input  wire [9:0] vpos,
    input  wire       visible,
    output reg  [1:0] r,
    output reg  [1:0] g,
    output reg  [1:0] b
);

    // Apple-II-Fenster: 560 x 384, mittig in 640 x 480
    localparam A_LEFT   = (640 - 560) / 2;   // 40
    localparam A_RIGHT  = A_LEFT + 560;      // 600
    localparam A_TOP    = (480 - 384) / 2;   // 48
    localparam A_BOTTOM = A_TOP + 384;       // 432

    wire edge_outer = (hpos == 0) || (hpos == 639) ||
                      (vpos == 0) || (vpos == 479);

    wire edge_apple = ((hpos == A_LEFT-1) || (hpos == A_RIGHT)) &&
                      (vpos >= A_TOP-1) && (vpos <= A_BOTTOM)
                   || ((vpos == A_TOP-1)  || (vpos == A_BOTTOM)) &&
                      (hpos >= A_LEFT-1) && (hpos <= A_RIGHT);

    // Farbbalken: 8 Streifen a 64 Punkte in der Bildmitte
    wire in_bars = (vpos >= 200) && (vpos < 280) &&
                   (hpos >= 64)  && (hpos < 576);
    wire [2:0] bar = (hpos - 64) >> 6;

    wire chk_pattern = hpos[3] ^ vpos[3];

    always @(*) begin
        if (!visible) begin
            r = 2'b00; g = 2'b00; b = 2'b00;
        end else if (edge_outer) begin
            r = 2'b11; g = 2'b11; b = 2'b11;      // weisser Aussenrahmen
        end else if (edge_apple) begin
            r = 2'b11; g = 2'b00; b = 2'b00;      // roter Fensterrahmen
        end else if (in_bars) begin
            r = bar[2] ? 2'b11 : 2'b00;
            g = bar[1] ? 2'b11 : 2'b00;
            b = bar[0] ? 2'b11 : 2'b00;
        end else begin
            r = chk_pattern ? 2'b01 : 2'b00;          // dunkles Schachbrett
            g = chk_pattern ? 2'b01 : 2'b00;
            b = chk_pattern ? 2'b01 : 2'b00;
        end
    end

endmodule

`default_nettype wire
