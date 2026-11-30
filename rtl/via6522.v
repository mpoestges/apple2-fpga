`timescale 1ns/1ps
`default_nettype none
// ---------------------------------------------------------------------------
// 6522 - der Baustein, ueber den die Mockingboard angesprochen wird
//
// Der AY-3-8910 haengt nicht am Bus des Apple, sondern an einem 6522. Der
// hat zwei achtstellige Anschlussgruppen und Zeitgeber:
//
//   Gruppe A  die acht Datenleitungen zum Klangerzeuger
//   Gruppe B  zwei Steuerleitungen, die sagen, was mit den Daten geschehen
//             soll
//   Zeitgeber 1  gibt den Takt der Musik vor und meldet sich per
//                Unterbrechung
//
// DIE STEUERLEITUNGEN
//
// Zwei Bits, vier Moeglichkeiten - so war der Klangerzeuger billiger zu
// bauen, als ihm eigene Leitungen fuer Lesen und Schreiben zu geben:
//
//   00  nichts tun
//   01  Register lesen
//   10  Register beschreiben
//   11  Registernummer uebernehmen
//
// Ein Programm setzt also erst die Nummer, dann den Wert - zwei Zugriffe
// je Register.
//
// WAS HIER FEHLT
//
// Zeitgeber 2, das Schieberegister und die Handschlagleitungen. Fuer Musik
// braucht es sie nicht; kaeme einmal Software, die sie anspricht, liesse
// sich das nachtragen.
// ---------------------------------------------------------------------------

module via6522 (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        ce,              // Takt des Apple, 1,0227 MHz

    input  wire [3:0]  addr,
    input  wire        we,
    input  wire        access,
    input  wire [7:0]  din,
    output reg  [7:0]  dout,

    output wire [7:0]  pa_out,
    input  wire [7:0]  pa_in,
    output wire [7:0]  pb_out,

    output wire        irq
);

    reg [7:0] ora, ddra, orb, ddrb, acr, ier, ifr;
    reg [15:0] t1c, t1l;

    assign pa_out = (ora & ddra) | (pa_in & ~ddra);
    assign pb_out = orb & ddrb;

    // Unterbrechung, wenn der Zeitgeber ablaeuft und sie freigegeben ist
    assign irq = |(ifr[6:0] & ier[6:0]);

    wire t1_frei = acr[6];              // fortlaufend statt einmalig

    always @(posedge clk) begin
        if (!rst_n) begin
            ora <= 8'h00; ddra <= 8'h00; orb <= 8'h00; ddrb <= 8'h00;
            acr <= 8'h00; ier <= 8'h00;  ifr <= 8'h00;
            t1c <= 16'hFFFF; t1l <= 16'hFFFF;
        end else begin
            // -- Zeitgeber 1 --------------------------------------------------
            if (ce) begin
                if (t1c == 16'd0) begin
                    ifr[6] <= 1'b1;                 // abgelaufen
                    t1c <= t1_frei ? t1l : 16'hFFFF;
                end else begin
                    t1c <= t1c - 16'd1;
                end
            end

            // -- Zugriffe der CPU ---------------------------------------------
            if (access && we) begin
                case (addr)
                    4'h0: orb  <= din;
                    4'h1: ora  <= din;
                    4'h2: ddrb <= din;
                    4'h3: ddra <= din;
                    4'h4: t1l[7:0]  <= din;
                    4'h5: begin
                              t1l[15:8] <= din;
                              t1c <= {din, t1l[7:0]};   // starten
                              ifr[6] <= 1'b0;           // Meldung loeschen
                          end
                    4'h6: t1l[7:0]  <= din;
                    4'h7: begin t1l[15:8] <= din; ifr[6] <= 1'b0; end
                    4'hB: acr <= din;
                    4'hD: ifr <= ifr & ~din;            // Meldungen loeschen
                    4'hE: if (din[7]) ier <= ier |  din[6:0];
                          else        ier <= ier & ~din[6:0];
                    default: ;
                endcase
            end else if (access && !we && addr == 4'h4) begin
                ifr[6] <= 1'b0;         // Lesen des Zaehlers loescht die Meldung
            end
        end
    end

    always @(*) begin
        case (addr)
            4'h0: dout = pb_out;
            4'h1: dout = pa_out;
            4'h2: dout = ddrb;
            4'h3: dout = ddra;
            4'h4: dout = t1c[7:0];
            4'h5: dout = t1c[15:8];
            4'h6: dout = t1l[7:0];
            4'h7: dout = t1l[15:8];
            4'hB: dout = acr;
            4'hD: dout = {irq, ifr[6:0]};
            4'hE: dout = {1'b1, ier[6:0]};
            default: dout = 8'h00;
        endcase
    end

endmodule
`default_nettype wire
