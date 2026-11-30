`timescale 1ns/1ps
`default_nettype none
// ---------------------------------------------------------------------------
// Spurenschreiber
//
// Zeichnet die letzten 256 Buszyklen auf und haelt sie fest, sobald die CPU
// den BRK-Vektor bei $FFFE holt - also genau im Augenblick des Absturzes.
//
// WARUM GERADE DORT
//
// Ein Programm, das ins Nirgendwo springt, fuehrt dort meist Nullbytes aus,
// und ein Nullbyte ist BRK. Die CPU holt daraufhin ihren Vektor bei $FFFE.
// Das ist der verlaesslichste Augenblick, den es gibt: Er tritt bei jedem
// solchen Absturz ein, und nur dann.
//
// Im Ring stehen danach die Zyklen davor - darunter der Sprung, der alles
// ausgeloest hat.
//
// AUSLESEN
//
//   $C0DC schreiben   Nummer des Eintrags, 0 bis 255
//   $C0DD schreiben   wieder laufen lassen
//   $C0DE schreiben   Haltepunkt, unteres Byte
//   $C0DF schreiben   Haltepunkt, oberes Byte - und scharf stellen
//   $C0DC lesen       Adresse, unteres Byte
//   $C0DD lesen       Adresse, oberes Byte
//   $C0DE lesen       Datenbyte
//   $C0DF lesen       Bit 7 geschrieben, Bits 6-4 die Fassung, Bit 0 haelt
//
// Eintrag 0 ist der aelteste, 255 der juengste - also der Vektorzugriff
// selbst.
// ---------------------------------------------------------------------------

module tracer (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        ce,              // ein Buszyklus
    input  wire [15:0] bus_a,
    input  wire [7:0]  bus_d,
    input  wire        bus_we,

    input  wire [7:0]  reg_a,           // unteres Byte der Registeradresse
    input  wire        reg_sel,
    input  wire        reg_we,
    input  wire [7:0]  reg_di,
    output reg  [7:0]  reg_do
);

    reg [24:0] ring [0:255];
    reg [7:0]  schreibzeiger;
    reg        steht;                   // festgehalten
    reg [7:0]  lesezeiger;

    // -- Feste Haltepunkte ----------------------------------------------------
    //
    // Nichts mehr einzustellen: Angehalten wird bei den drei Adressen, an
    // denen ein abstuerzendes Programm vorbeikommt.
    //
    //   $FFFE  der BRK-Vektor - ausgefuehrte Nullbytes
    //   $FFFC  der Reset-Vektor - die Maschine startet sich neu
    //   $E000  der Einstieg ins BASIC - dorthin springt unser Startcode,
    //          wenn das Lesen scheitert
    //
    // Zusaetzlich laesst sich ein eigener setzen, aber noetig ist es nicht.
    reg [15:0] haltepunkt = 16'hFFFE;

    wire halt_an = (bus_a == haltepunkt)
                 | (bus_a == 16'hFFFE)
                 | (bus_a == 16'hFFFC)
                 | (bus_a == 16'hE000);

    always @(posedge clk) begin
        if (!rst_n) begin
            schreibzeiger <= 8'd0;
            steht         <= 1'b0;
            haltepunkt    <= 16'hFFFE;
        end else begin
            if (ce && !steht) begin
                ring[schreibzeiger] <= {bus_we, bus_d, bus_a};
                schreibzeiger <= schreibzeiger + 8'd1;
                if (halt_an) steht <= 1'b1;
            end
            // Ein Schreibzugriff auf $C0DC setzt den Lesezeiger; ein
            // Schreibzugriff auf $C0DF laesst ihn wieder laufen.
            if (reg_sel && reg_we) begin
                case (reg_a)
                    8'hDC: lesezeiger        <= reg_di;
                    8'hDD: steht             <= 1'b0;   // weiterlaufen
                    8'hDE: haltepunkt[7:0]   <= reg_di;
                    8'hDF: begin
                               haltepunkt[15:8] <= reg_di;
                               steht            <= 1'b0; // neu scharf stellen
                           end
                    default: ;
                endcase
            end
        end
    end

    // Eintrag 255 soll der juengste sein: vom Schreibzeiger aus rueckwaerts
    wire [7:0] stelle = schreibzeiger + lesezeiger;
    wire [24:0] e = ring[stelle];

    always @(*) begin
        case (reg_a)
            8'hDC:   reg_do = e[7:0];
            8'hDD:   reg_do = e[15:8];
            8'hDE:   reg_do = e[23:16];
            // Bits 6 bis 4 tragen die Fassung dieses Bausteins. Damit
            // laesst sich nachsehen, ob wirklich der neue Bitstream laeuft -
            // die Datei heisst in jedem Meilenstein gleich, und Vivado
            // zeigt leicht noch auf den alten Ordner.
            8'hDF:   reg_do = {e[24], 1'b0, 3'd3, 2'd0, steht};
            default: reg_do = 8'h00;
        endcase
    end

endmodule
`default_nettype wire
