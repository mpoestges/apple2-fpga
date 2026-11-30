`timescale 1ns/1ps
// ---------------------------------------------------------------------------
// M15 - HiRes-Grafik mit Artefaktfarben
//
// Der Apple II hatte keinen Farbspeicher. Die Farbe entstand erst im
// Fernseher: Das Videosignal lief mit 7,16 MHz, der NTSC-Farbtraeger mit
// 3,58 MHz - also genau halb so schnell. Zwei aufeinanderfolgende Bildpunkte
// bilden damit eine volle Periode des Farbtraegers, und ob ein einzelner
// Punkt auf einer geraden oder ungeraden Position sitzt, bestimmt seine
// Phase - und damit seine Farbe.
//
// Daraus ergeben sich sechs Farben:
//
//   Punkt aus                       -> Schwarz
//   Punkt an, Nachbar an            -> Weiss  (die Phase mittelt sich weg)
//   Punkt an, allein, gerade        -> Violett bzw. Blau
//   Punkt an, allein, ungerade      -> Gruen   bzw. Orange
//
// Welches der beiden Paare gilt, entscheidet Bit 7 des jeweiligen Bytes.
// Es verschiebt das Ausgabemuster um einen halben Punkt und dreht damit die
// Farbphase - deshalb heisst es im Original "Farbbit".
//
// SPIELE RECHNEN MIT DIESEM VERHALTEN. Wer HiRes nur schwarzweiss ausgibt,
// bekommt bei Choplifter oder Lode Runner ein falsches Bild.
//
// HINWEIS ZUR PHASENLAGE: Ob gerade Positionen Violett und ungerade Gruen
// ergeben oder umgekehrt, haengt davon ab, wo man die Zaehlung beginnen
// laesst. Die Quellen widersprechen sich. Sollte auf dem Schirm Gruen und
// Violett vertauscht sein, genuegt es, PHASE_FLIP auf 1 zu setzen.
// ---------------------------------------------------------------------------
`default_nettype none

// ---------------------------------------------------------------------------
// Adressierung der HiRes-Seite
//
// Noch verschachtelter als beim Text. Die 192 Zeilen liegen in drei Ebenen
// ineinander:
//
//   Adresse = $2000 + (Zeile mod 8) * $400
//                   + ((Zeile div 8) mod 8) * $80
//                   + (Zeile div 64) * $28
//                   + Spalte
//
// Zeile  0 -> $2000     Zeile  1 -> $2400     Zeile  8 -> $2080
// Zeile 64 -> $2028     Zeile 65 -> $2428
//
// Der Grund ist derselbe wie beim Text: Wozniak sparte sich Zaehler, indem
// er die Adressbits direkt aus den Positionszaehlern des Videos nahm.
//
// Seite 2 liegt bei $4000.
// ---------------------------------------------------------------------------
module hires_addr (
    input  wire [7:0]  line,       // 0..191
    input  wire [6:0]  col,        // 0..39 sichtbar
    input  wire        page2,
    output wire [15:0] addr
);
    wire [2:0] lo  = line[2:0];        // Zeile mod 8
    wire [2:0] mid = line[5:3];        // (Zeile div 8) mod 8
    wire [1:0] hi  = line[7:6];        // Zeile div 64

    wire [15:0] base   = page2 ? 16'h4000 : 16'h2000;
    // lo gehoert an die Bits 12:10, damit daraus lo * $400 wird. Ein Bit
    // weiter rechts ergaebe lo * $200, und jede zweite Bildzeile laege auf
    // der Adresse einer anderen - genau die Sorte Fehler, die man im Bild
    // als fehlende Zeilen sieht.
    wire [15:0] off_lo = {3'b0, lo, 10'b0};                 // lo * $400
    wire [15:0] off_md = {6'b0, mid, 7'b0};                 // mid * $80
    wire [15:0] off_hi = {10'b0, hi, 3'b0} +
                         {8'b0,  hi, 5'b0};                 // hi*8 + hi*32 = *40

    assign addr = base + off_lo + off_md + off_hi + {9'b0, col};
endmodule


// ---------------------------------------------------------------------------
// Pixelschieber fuer HiRes
//
// Sieben Punkte je Byte, Bit 0 zuerst. Bit 7 ist kein Bildpunkt, sondern
// das Farbbit - es wird fuer die ganze Zelle festgehalten.
// ---------------------------------------------------------------------------
module hires_shift (
    input  wire       clk,
    input  wire       rst_n,
    input  wire       dot_ce,
    input  wire       char_ce,
    input  wire [7:0] data,        // Byte aus dem Bildspeicher
    output wire       pixel,
    output reg        palette      // Bit 7 des laufenden Bytes
);
    reg [6:0] sr;

    always @(posedge clk) begin
        if (!rst_n) begin
            sr      <= 7'b0;
            palette <= 1'b0;
        end else if (char_ce) begin
            sr      <= data[6:0];
            palette <= data[7];
        end else if (dot_ce) begin
            sr      <= {1'b0, sr[6:1]};     // Bit 0 zuerst
        end
    end

    assign pixel = sr[0];
endmodule


// ---------------------------------------------------------------------------
// Artefaktdekoder
//
// Bekommt drei aufeinanderfolgende Bildpunkte - den linken Nachbarn, den
// aktuellen und den rechten -, dazu die Position und das Farbbit. Daraus
// entsteht der Farbcode fuer den mittleren Punkt.
//
// Farbcodes:
//   0 Schwarz   1 Violett   2 Gruen   3 Weiss   4 Blau   5 Orange
// ---------------------------------------------------------------------------
module hires_color #(
    parameter PHASE_FLIP = 0        // 1 = Gruen und Violett tauschen
) (
    input  wire       ll,           // zwei Punkte links
    input  wire       l,            // linker Nachbar
    input  wire       c,            // der Punkt selbst
    input  wire       r,            // rechter Nachbar
    input  wire       rr,           // zwei Punkte rechts
    input  wire       pal_l,        // Farbbit des Bytes, in dem l liegt
    input  wire       pal_c,        // Farbbit des eigenen Bytes
    input  wire       pal_r,        // Farbbit des Bytes, in dem r liegt
    input  wire       odd,          // Position ungerade?
    output reg  [4:0] colour
);
    wire pos = PHASE_FLIP ? ~odd : odd;

    function [4:0] tint(input p, input pal);
        tint = pal ? (p ? 5'd5 : 5'd4)     // Orange / Blau
                   : (p ? 5'd2 : 5'd1);    // Gruen  / Violett
    endfunction

    // WARUM EIN FUENF-PUNKT-FENSTER
    //
    // Eine Farbflaeche besteht im Original aus jedem zweiten gesetzten
    // Punkt - der Fernseher verschmiert das Paar zu einer vollen Farbe.
    // Wer nur den gesetzten Punkt einfaerbt und die Luecke schwarz laesst,
    // bekommt ein gestreiftes Bild statt einer Flaeche.
    //
    // Deshalb uebernimmt ein leerer Punkt die Farbe seines Nachbarn, wenn
    // dieser allein steht. Dafuer muss man wissen, ob der Nachbar wirklich
    // allein ist - und das verlangt den Blick zwei Punkte weit.
    //
    // WICHTIG: Das Farbbit gilt je BYTE, nicht je Punkt. Beim Uebernehmen
    // zaehlt deshalb das Farbbit des Nachbarn, nicht das eigene. Sonst
    // bekommt eine orange Flaeche an ihrem linken Rand einen gruenen
    // Saum - dort liegt der leere Punkt noch im vorigen, schwarzen Byte.
    always @(*) begin
        if (c) begin
            if (l || r)        colour = 5'd3;                 // Weiss
            else               colour = tint(pos, pal_c);
        end else begin
            if (l && !ll)      colour = tint(~pos, pal_l);
            else if (r && !rr) colour = tint(~pos, pal_r);
            else               colour = 5'd0;                 // Schwarz
        end
    end
endmodule


// ---------------------------------------------------------------------------
// Farbcode zu RGB, je zwei Bit pro Kanal
//
// Die Werte sind Naeherungen. Das Original hatte keine festen Farben -
// was der Fernseher zeigte, hing vom Geraet und seiner Einstellung ab.
// Diese Werte orientieren sich an den ueblichen Rekonstruktionen.
// ---------------------------------------------------------------------------
module hires_palette (
    input  wire [3:0] colour,
    output reg  [1:0] r,
    output reg  [1:0] g,
    output reg  [1:0] b
);
    // Die sechzehn Farben des Apple II. HiRes kommt mit sechs davon aus -
    // seine Artefaktfarben sind in dieser Palette enthalten, teils genau,
    // teils sehr nah. Das spart ein Bit je Bildpunkt und damit zwei
    // Bloecke im FPGA.
    //
    // Die LoRes-Farben waren echte Farbwerte, keine Artefakte - der
    // Apple II legte je Zelle direkt eine Phase und eine Amplitude auf
    // den Farbtraeger. Mit zwei Bit je Kanal sind die Werte unten
    // Naeherungen; gegen einen echten Fernseher gehalten war ohnehin
    // jedes Geraet anders eingestellt.
    always @(*) begin
        case (colour)
            4'd0:     begin r = 2'd0; g = 2'd0; b = 2'd0; end   // Schwarz
            4'd1:     begin r = 2'd3; g = 2'd0; b = 2'd1; end   // Magenta
            4'd2:     begin r = 2'd0; g = 2'd0; b = 2'd2; end   // Dunkelblau
            4'd3:     begin r = 2'd3; g = 2'd0; b = 2'd3; end   // Violett, auch HiRes
            4'd4:     begin r = 2'd0; g = 2'd2; b = 2'd0; end   // Dunkelgruen
            4'd5:     begin r = 2'd1; g = 2'd1; b = 2'd1; end   // Grau 1
            4'd6:     begin r = 2'd0; g = 2'd2; b = 2'd3; end   // Mittelblau, auch HiRes
            4'd7:     begin r = 2'd1; g = 2'd2; b = 2'd3; end   // Hellblau
            4'd8:     begin r = 2'd2; g = 2'd1; b = 2'd0; end   // Braun
            4'd9:     begin r = 2'd3; g = 2'd2; b = 2'd0; end   // Orange, auch HiRes
            4'd10:    begin r = 2'd2; g = 2'd2; b = 2'd2; end   // Grau 2
            4'd11:    begin r = 2'd3; g = 2'd1; b = 2'd2; end   // Rosa
            4'd12:    begin r = 2'd0; g = 2'd3; b = 2'd0; end   // Hellgruen, auch HiRes
            4'd13:    begin r = 2'd2; g = 2'd3; b = 2'd0; end   // Gelb
            4'd14:    begin r = 2'd1; g = 2'd3; b = 2'd2; end   // Aquamarin
            4'd15:    begin r = 2'd3; g = 2'd3; b = 2'd3; end   // Weiss, auch HiRes
            default:  begin r = 2'd0; g = 2'd0; b = 2'd0; end
        endcase
    end
endmodule


// ---------------------------------------------------------------------------
// LoRes
//
// LoRes ist Text mit anderer Deutung: dieselbe Seite $0400, dieselben
// 40 x 24 Zellen, derselbe Adressrechner. Nur enthaelt jedes Byte keine
// Zeichennummer, sondern zwei Farbnibbles:
//
//   Bit 3..0   obere Haelfte der Zeichenzelle
//   Bit 7..4   untere Haelfte
//
// Daraus werden 40 x 48 Farbbloecke mit je sechzehn Farben. Der Apple II
// erzeugte sie, indem er je Zelle ein festes Bitmuster auf den Farbtraeger
// gab - anders als bei HiRes waren das echte Farbwerte, keine Artefakte.
// ---------------------------------------------------------------------------
module lores_colour (
    input  wire [7:0] data,        // Byte aus der Textseite
    input  wire [2:0] raster_y,    // Rasterzeile innerhalb der Zelle
    output wire [4:0] colour
);
    // Rasterzeilen 0..3 zeigen das untere Nibble, 4..7 das obere.
    wire [3:0] nib = raster_y[2] ? data[7:4] : data[3:0];
    assign colour = {1'b1, nib};   // Codes 16..31
endmodule

`default_nettype wire
