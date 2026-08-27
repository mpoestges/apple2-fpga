`timescale 1ns/1ps
// ---------------------------------------------------------------------------
// Apple 1 - M1: Taktkette
// Master 14,31818 MHz -> Dot Clock (/2) -> Zeichentakt = CPU Phi0 (/14)
// Zaehlerkette: Zeichenposition 0..64, Rasterzeile 0..7,
//               Zeichenzeile 0..23, Bildzeile 0..261
//
// Alle Zaehler laufen in der Master-Domaene mit Clock-Enables.
// Kein zweiter Takt, keine Taktteiler-Register als Clock benutzt.
// ---------------------------------------------------------------------------
`default_nettype none

module clockgen #(
    parameter CHARS_PER_LINE  = 65,   // Zeichenzeiten pro Zeile (40 sichtbar)
    parameter RASTER_PER_CHAR = 8,    // Rasterzeilen pro Zeichenzeile
    parameter LINES_PER_FRAME = 262,  // Bildzeilen, non-interlaced
    parameter DOT_DIV         = 2,    // Master -> Dot Clock
    parameter CHAR_DIV        = 7,    // Dot Clock -> Zeichentakt
    parameter V_TEXT_START    = 20    // erste sichtbare Bildzeile, muss mit
                                      // V_START in video_sync uebereinstimmen
) (
    input  wire        clk,       // 14,31818 MHz Master
    input  wire        rst_n,

    output reg         dot_ce,    // 1 Takt breit @ 7,15909 MHz
    output reg         char_ce,   // 1 Takt breit @ 1,0227 MHz
    output wire        phi0,      // CPU-Takt, ~50% Duty
    output wire [3:0]  phase,     // 0..13 innerhalb eines CPU-Zyklus

    output reg  [6:0]  char_x,    // 0..CHARS_PER_LINE-1
    output reg  [2:0]  raster_y,  // 0..RASTER_PER_CHAR-1
    output reg  [4:0]  char_row,  // 0..23
    output reg  [8:0]  line_y,    // 0..LINES_PER_FRAME-1

    // Vorausschau auf die naechste Position, fuer den Zeichengenerator
    output wire [6:0]  char_x_next,
    output wire [2:0]  raster_y_next,
    output wire [4:0]  char_row_next,
    output wire [8:0]  line_y_next,

    output wire        eol,       // letzte Zeichenposition der Zeile
    output wire        eof        // letzte Zeile des Bildes
);

    // -- Teiler Master -> Dot ------------------------------------------------
    reg [3:0] dot_cnt;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            dot_cnt <= 0;
            dot_ce  <= 1'b0;
        end else if (dot_cnt == DOT_DIV-1) begin
            dot_cnt <= 0;
            dot_ce  <= 1'b1;
        end else begin
            dot_cnt <= dot_cnt + 1'b1;
            dot_ce  <= 1'b0;
        end
    end

    // -- Teiler Dot -> Zeichentakt -------------------------------------------
    reg [3:0] char_cnt;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            char_cnt <= 0;
            char_ce  <= 1'b0;
        end else begin
            char_ce <= 1'b0;
            if (dot_ce) begin
                if (char_cnt == CHAR_DIV-1) begin
                    char_cnt <= 0;
                    char_ce  <= 1'b1;
                end else begin
                    char_cnt <= char_cnt + 1'b1;
                end
            end
        end
    end

    // -- Phi0: eigener /14-Zaehler auf dem Master ----------------------------
    // Nicht per Toggle auf char_ce erzeugen - das ergaebe /28.
    // 7 Takte high, 7 Takte low, phasenstarr zum Zeichentakt.
    localparam PHI_DIV = DOT_DIV * CHAR_DIV;   // 14
    reg [3:0] phi_cnt;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n)                       phi_cnt <= 0;
        else if (phi_cnt == PHI_DIV-1)    phi_cnt <= 0;
        else                              phi_cnt <= phi_cnt + 1'b1;
    end
    assign phi0  = (phi_cnt < PHI_DIV/2);
    assign phase = phi_cnt;

    // -- Positionszaehler ----------------------------------------------------
    assign eol = (char_x == CHARS_PER_LINE-1);
    assign eof = (line_y == LINES_PER_FRAME-1) & eol;

    // Vorausschau auf die naechste Position. Der Zeichengenerator braucht den
    // Code fuer die kommende Position bereits waehrend der aktuellen, weil
    // char_ce die Zaehler weiterstellt. Die Logik steht hier und nicht im
    // aufrufenden Modul, damit es nur eine Quelle der Wahrheit gibt.
    wire ry_wrap = eol & (raster_y == RASTER_PER_CHAR-1);

    // Die Zeichenzeilen-Aufteilung wird am Anfang des sichtbaren Bereichs neu
    // aufgesetzt, nicht am Bildanfang. Sonst beginnt der Text mitten in einer
    // Zeichenzeile - und die erste sichtbare Position zeigt eine falsche
    // Rasterzeile.
    wire v_reset = eol & (line_y == V_TEXT_START-1);

    assign char_x_next   = eol ? 7'd0 : char_x + 7'd1;

    assign line_y_next   = !eol                       ? line_y
                         : (line_y == LINES_PER_FRAME-1) ? 9'd0
                                                         : line_y + 9'd1;

    assign raster_y_next = v_reset ? 3'd0
                         : !eol    ? raster_y
                         : ry_wrap ? 3'd0
                                   : raster_y + 3'd1;

    assign char_row_next = v_reset ? 5'd0
                         : !ry_wrap ? char_row
                         : (char_row == 23) ? 5'd0
                                            : char_row + 5'd1;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            char_x   <= 0;
            raster_y <= 0;
            char_row <= 0;
            line_y   <= 0;
        end else if (char_ce) begin
            char_x   <= char_x_next;
            line_y   <= line_y_next;
            raster_y <= raster_y_next;
            char_row <= char_row_next;
        end
    end

endmodule

`default_nettype wire
