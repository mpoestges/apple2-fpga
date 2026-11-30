`timescale 1ns/1ps
`default_nettype none
// ---------------------------------------------------------------------------
// Mockingboard - die Soundkarte des Apple II
//
// Zwei Klangerzeuger AY-3-8910, jeder an einem eigenen 6522. Zusammen sechs
// Stimmen - genug fuer mehrstimmige Musik statt des Gepiepses aus dem
// eingebauten Lautsprecher.
//
//   $C400-$C40F   erster 6522, linker Kanal
//   $C480-$C48F   zweiter 6522, rechter Kanal
//
// Die Karte hat KEIN ROM. Software, die sie nutzt, bringt ihren Abspieler
// selbst mit und findet die Karte, indem sie die Steckplaetze nach einem
// antwortenden 6522 absucht.
//
// DER WEG EINES TONES
//
// Das Programm schreibt die Registernummer auf Gruppe A, setzt die
// Steuerleitungen auf "Nummer uebernehmen", schreibt dann den Wert und
// setzt sie auf "beschreiben". Der Klangerzeuger uebernimmt beides und
// beginnt zu schwingen.
//
// WIE AUS DER ZAHL EIN TON WIRD
//
// Die sechs Stimmen ergeben zusammen eine Zahl. Daraus macht die
// Pulsweitenmodulation ein Signal, das nur zwischen null und voll
// umschaltet - aber so schnell, dass der Lautsprecher nur den Mittelwert
// wiedergibt. Mit 56 Kilohertz liegt die Schaltfrequenz weit ueber dem
// Hoerbaren.
// ---------------------------------------------------------------------------

module mockingboard (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        ce,              // Takt des Apple, 1,0227 MHz

    input  wire [7:0]  addr,            // innerhalb von $C400
    input  wire        we,
    input  wire        access,
    input  wire [7:0]  din,
    output wire [7:0]  dout,

    input  wire        piepser,         // der eingebaute Lautsprecher
    output wire        ton,             // pulsweitenmoduliert
    output wire        irq
);

    wire via1 = (addr[7] == 1'b0);      // $C400-$C47F
    wire via2 = (addr[7] == 1'b1);      // $C480-$C4FF

    // -- Erster Kanal ---------------------------------------------------------
    wire [7:0] v1_do, v1_pa, v1_pb, a1_do;
    wire       v1_irq;
    wire [9:0] a1_ton;

    via6522 u_via1 (
        .clk(clk), .rst_n(rst_n), .ce(ce),
        .addr(addr[3:0]), .we(we), .access(access & via1), .din(din),
        .dout(v1_do), .pa_out(v1_pa), .pa_in(a1_do), .pb_out(v1_pb),
        .irq(v1_irq)
    );

    ay_anschluss u_an1 (
        .clk(clk), .rst_n(rst_n), .ce(ce),
        .pa(v1_pa), .pb(v1_pb), .dout(a1_do), .ton(a1_ton)
    );

    // -- Zweiter Kanal --------------------------------------------------------
    wire [7:0] v2_do, v2_pa, v2_pb, a2_do;
    wire       v2_irq;
    wire [9:0] a2_ton;

    via6522 u_via2 (
        .clk(clk), .rst_n(rst_n), .ce(ce),
        .addr(addr[3:0]), .we(we), .access(access & via2), .din(din),
        .dout(v2_do), .pa_out(v2_pa), .pa_in(a2_do), .pb_out(v2_pb),
        .irq(v2_irq)
    );

    ay_anschluss u_an2 (
        .clk(clk), .rst_n(rst_n), .ce(ce),
        .pa(v2_pa), .pb(v2_pb), .dout(a2_do), .ton(a2_ton)
    );

    assign dout = via1 ? v1_do : v2_do;
    assign irq  = v1_irq | v2_irq;

    // -- Aus der Zahl ein Ton -------------------------------------------------
    //
    // Sechs Stimmen zu je 255 waeren 1530. Zusammen mit dem Piepser wird auf
    // acht Bit gebracht; die Schaltfrequenz liegt dann bei 56 Kilohertz.
    wire [10:0] summe = {1'b0, a1_ton} + {1'b0, a2_ton};
    wire [8:0]  mit_piepser = {1'b0, summe[10:3]} + (piepser ? 9'd96 : 9'd0);
    wire [7:0]  pegel = mit_piepser[8] ? 8'd255 : mit_piepser[7:0];

    // Der Zaehler MUSS zurueckgesetzt werden: Ohne Anfangswert bleibt er
    // unbestimmt, der Vergleich ergibt Unbestimmtes, und am Ausgang liegt
    // weder null noch eins - in der Simulation sichtbar, in der Hardware
    // ein zufaelliger Pegel.
    reg [7:0] pwm;
    always @(posedge clk)
        if (!rst_n) pwm <= 8'd0;
        else        pwm <= pwm + 8'd1;
    assign ton = (pegel > pwm);

endmodule

// ---------------------------------------------------------------------------
// Der Anschluss zwischen 6522 und Klangerzeuger
//
// Gruppe B traegt die beiden Steuerleitungen. Was sie bedeuten, steht oben
// im 6522. Hier wird daraus das Uebernehmen der Registernummer und das
// Beschreiben des Registers.
// ---------------------------------------------------------------------------
module ay_anschluss (
    input  wire       clk,
    input  wire       rst_n,
    input  wire       ce,
    input  wire [7:0] pa,
    input  wire [7:0] pb,
    output wire [7:0] dout,
    output wire [9:0] ton
);

    wire bc1  = pb[0];
    wire bdir = pb[1];
    wire res_n = pb[2];

    reg [3:0] nummer;
    reg [1:0] vorher;
    reg       schreiben;
    reg [7:0] wert;

    always @(posedge clk) begin
        if (!rst_n) begin
            nummer    <= 4'd0;
            vorher    <= 2'b00;
            schreiben <= 1'b0;
            wert      <= 8'h00;
        end else begin
            vorher    <= {bdir, bc1};
            schreiben <= 1'b0;
            // Erst auf die FLANKE hin handeln, nicht solange der Zustand
            // anliegt - sonst wuerde dasselbe Register immer wieder
            // beschrieben, solange das Programm die Leitungen stehen laesst.
            if ({bdir, bc1} != vorher) begin
                case ({bdir, bc1})
                    2'b11: nummer <= pa[3:0];      // Nummer uebernehmen
                    2'b10: begin                   // Register beschreiben
                               wert      <= pa;
                               schreiben <= 1'b1;
                           end
                    default: ;
                endcase
            end
        end
    end

    ay8910 u_ay (
        .clk(clk), .rst_n(rst_n & res_n), .ce(ce),
        .addr(nummer), .we(schreiben), .din(wert),
        .dout(dout), .ton(ton)
    );

endmodule
`default_nettype wire
