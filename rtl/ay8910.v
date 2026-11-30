`timescale 1ns/1ps
`default_nettype none
// ---------------------------------------------------------------------------
// AY-3-8910 - der Klangerzeuger der Mockingboard
//
// Drei Stimmen, dazu ein Rauschgenerator und eine Huellkurve. Jede Stimme
// ist ein Rechteck: Ein Zaehler laeuft von der eingestellten Periode auf
// null, kippt den Ausgang und faengt von vorn an. Je kleiner die Periode,
// desto hoeher der Ton.
//
// DIE TEILER
//
// Der Chip laeuft mit dem Takt des Apple, 1,0227 MHz. Daraus entstehen:
// Alle Zaehler laufen mit Takt durch ACHT. Dass der Ausgang bei jedem
// Ablauf kippt, halbiert die Frequenz noch einmal - daher die Formel aus
// dem Datenblatt:
//
//   Tonhoehe   = Takt / (16 * Periode)
//   Huellkurve = Takt / (256 * Periode), denn sie hat 32 Schritte
//
// DIE LAUTSTAERKE IST NICHT LINEAR
//
// Die sechzehn Stufen folgen dem Gehoer, nicht dem Rechenschieber: Jede
// Stufe ist etwa anderthalb Mal so laut wie die darunter. Eine lineare
// Tabelle klaenge, als waeren die oberen Stufen alle gleich.
//
// DAS RAUSCHEN
//
// Ein rueckgekoppeltes Schieberegister mit siebzehn Stellen. Es wiederholt
// sich erst nach 131071 Schritten - lang genug, dass das Ohr kein Muster
// hoert.
// ---------------------------------------------------------------------------

module ay8910 (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        ce,              // ein Takt des Chips, 1,0227 MHz

    input  wire [3:0]  addr,            // Registernummer
    input  wire        we,
    input  wire [7:0]  din,
    output wire [7:0]  dout,

    output wire [9:0]  ton              // Summe der drei Stimmen
);

    // -- Register -------------------------------------------------------------
    reg [7:0] r [0:15];
    integer i;
    always @(posedge clk) begin
        if (!rst_n) begin
            for (i = 0; i < 16; i = i + 1) r[i] <= 8'h00;
        end else if (we) begin
            r[addr] <= din;
        end
    end
    assign dout = r[addr];

    wire [11:0] per_a = {r[1][3:0], r[0]};
    wire [11:0] per_b = {r[3][3:0], r[2]};
    wire [11:0] per_c = {r[5][3:0], r[4]};
    wire [4:0]  per_n = r[6][4:0];
    wire [7:0]  mix   = r[7];
    wire [15:0] per_e = {r[12], r[11]};
    wire [3:0]  shape = r[13][3:0];

    // -- Teiler ---------------------------------------------------------------
    reg [2:0] vor8;
    wire ce8 = ce && (vor8 == 3'd7);
    always @(posedge clk) begin
        if (!rst_n)     vor8 <= 3'd0;
        else if (ce)    vor8 <= vor8 + 3'd1;
    end

    // -- Die drei Stimmen -----------------------------------------------------
    //
    // Periode null wird wie eins behandelt - so macht es der echte Chip auch,
    // sonst stuende der Zaehler still.
    //
    // Gezaehlt wird von null bis Periode MINUS EINS, also genau so viele
    // Schritte wie die Periode angibt. Zaehlte man bis zur Periode selbst,
    // waere es ein Schritt zu viel und der Ton zwei Prozent zu tief - ein
    // Drittel Halbton, beim Musikhoeren deutlich zu bemerken.
    function [11:0] grenze;
        input [11:0] p;
        begin grenze = (p <= 12'd1) ? 12'd0 : (p - 12'd1); end
    endfunction
    reg [11:0] za, zb, zc;
    reg        qa, qb, qc;
    always @(posedge clk) begin
        if (!rst_n) begin
            za <= 12'd0; zb <= 12'd0; zc <= 12'd0;
            qa <= 1'b0;  qb <= 1'b0;  qc <= 1'b0;
        end else if (ce8) begin
            if (za >= grenze(per_a)) begin
                za <= 12'd0; qa <= ~qa;
            end else za <= za + 12'd1;

            if (zb >= grenze(per_b)) begin
                zb <= 12'd0; qb <= ~qb;
            end else zb <= zb + 12'd1;

            if (zc >= grenze(per_c)) begin
                zc <= 12'd0; qc <= ~qc;
            end else zc <= zc + 12'd1;
        end
    end

    // -- Rauschen -------------------------------------------------------------
    reg [4:0]  zn;
    reg [16:0] lfsr;
    reg        nhalb;       // der Chip schiebt nur jedes zweite Mal
    always @(posedge clk) begin
        if (!rst_n) begin
            zn    <= 5'd0;
            lfsr  <= 17'h1FFFF;
            nhalb <= 1'b0;
        end else if (ce8) begin
            if (zn >= (per_n <= 5'd1 ? 5'd0 : per_n - 5'd1)) begin
                zn    <= 5'd0;
                nhalb <= ~nhalb;
                if (nhalb) lfsr <= {lfsr[0] ^ lfsr[3], lfsr[16:1]};
            end else zn <= zn + 5'd1;
        end
    end
    wire rausch = lfsr[0];

    // -- Huellkurve -----------------------------------------------------------
    //
    // Vier Bits beschreiben ihren Verlauf: steigend oder fallend, einmalig
    // oder fortlaufend, am Ende haltend oder springend. Damit lassen sich
    // Anschlag und Ausklang nachbilden, ohne dass das Programm staendig die
    // Lautstaerke nachstellen muss.
    reg [15:0] ze;
    reg [4:0]  estep;          // 0..31, die obere Haelfte zaehlt rueckwaerts
    reg        efertig;
    always @(posedge clk) begin
        if (!rst_n) begin
            ze <= 16'd0; estep <= 5'd0; efertig <= 1'b0;
        end else if (we && addr == 4'd13) begin
            ze <= 16'd0; estep <= 5'd0; efertig <= 1'b0;   // neu beginnen
        end else if (ce8) begin
            if (ze >= (per_e <= 16'd1 ? 16'd0 : per_e - 16'd1)) begin
                ze <= 16'd0;
                if (!efertig) begin
                    if (estep == 5'd31) begin
                        if (shape[3] && !shape[0]) estep <= 5'd0;   // fortlaufend
                        else                       efertig <= 1'b1;
                    end else estep <= estep + 5'd1;
                end
            end else ze <= ze + 16'd1;
        end
    end

    // Aus der Schrittnummer die Lautstaerke der Huellkurve bilden
    reg [3:0] epegel;
    always @(*) begin
        if (!shape[2]) begin                 // fallend
            epegel = estep[4] ? (shape[3] && shape[0] ? 4'd15 :
                                (shape[3] ? 4'd0 : 4'd0))
                              : (4'd15 - estep[3:0]);
            if (!shape[3] && efertig) epegel = 4'd0;
        end else begin                       // steigend
            epegel = estep[4] ? (shape[3] && shape[0] ? 4'd15 :
                                (shape[3] ? 4'd15 : 4'd0))
                              : estep[3:0];
            if (!shape[3] && efertig) epegel = 4'd0;
        end
        if (shape[3] && !shape[0] && estep[4]) epegel = shape[2] ? (4'd15 - estep[3:0])
                                                                 : estep[3:0];
    end

    // -- Mischen --------------------------------------------------------------
    //
    // Register 7 schaltet je Stimme Ton und Rauschen getrennt frei, und
    // zwar UMGEKEHRT: ein gesetztes Bit sperrt.
    wire sa = (qa | mix[0]) & (rausch | mix[3]);
    wire sb = (qb | mix[1]) & (rausch | mix[4]);
    wire sc = (qc | mix[2]) & (rausch | mix[5]);

    // Lautstaerke je Stimme: entweder fest aus dem Register oder die
    // Huellkurve, wenn Bit 4 gesetzt ist.
    wire [3:0] la = r[8][4]  ? epegel : r[8][3:0];
    wire [3:0] lb = r[9][4]  ? epegel : r[9][3:0];
    wire [3:0] lc = r[10][4] ? epegel : r[10][3:0];

    // Die sechzehn Stufen folgen dem Gehoer: jede etwa anderthalbmal so
    // laut wie die darunter.
    function [7:0] pegel;
        input [3:0] stufe;
        begin
            case (stufe)
                4'd0:  pegel = 8'd0;    4'd1:  pegel = 8'd1;
                4'd2:  pegel = 8'd2;    4'd3:  pegel = 8'd3;
                4'd4:  pegel = 8'd5;    4'd5:  pegel = 8'd7;
                4'd6:  pegel = 8'd11;   4'd7:  pegel = 8'd16;
                4'd8:  pegel = 8'd23;   4'd9:  pegel = 8'd33;
                4'd10: pegel = 8'd47;   4'd11: pegel = 8'd68;
                4'd12: pegel = 8'd98;   4'd13: pegel = 8'd141;
                4'd14: pegel = 8'd202;  4'd15: pegel = 8'd255;
            endcase
        end
    endfunction

    assign ton = (sa ? {2'd0, pegel(la)} : 10'd0)
               + (sb ? {2'd0, pegel(lb)} : 10'd0)
               + (sc ? {2'd0, pegel(lc)} : 10'd0);

endmodule
`default_nettype wire
