`timescale 1ns/1ps
// ---------------------------------------------------------------------------
// Disk-II-Controller
//
// Bildet ein Laufwerk nach, das eine Diskette aus dem SRAM abspielt. Die
// Spuren liegen dort schon bereit - der Monitorbefehl "I" hat sie von der
// SD-Karte kopiert. Waehrend DOS laeuft, braucht es keine Hilfe der CPU.
//
// REGISTER, $C0E0-$C0EF (Steckplatz 6, wie im Original)
//
//   $C0E0-$C0E7  Schrittmotor: Magnet 0..3 aus (gerade) oder an (ungerade)
//   $C0E8/$C0E9  Motor aus / an
//   $C0EA/$C0EB  Laufwerk 1 / 2 - hier gibt es nur eines
//   $C0EC        Datenregister lesen
//   $C0ED        Q6 hoch: Schreibschutz abfragen
//   $C0EE/$C0EF  Q7 tief / hoch: Lese- oder Schreibmodus
//
// Jeder Zugriff schaltet, ob gelesen oder geschrieben - genau wie im
// Original, wo die Adressleitungen direkt auf die Schalter gingen.
//
// DER SCHRITTMOTOR
//
// Vier Magnete um den Anker. Schaltet man den naechsten in einer Richtung
// ein, dreht der Anker eine Stellung weiter, und der Kopf wandert eine
// halbe Spur. Das Laufwerk weiss nicht, wo es steht - es zaehlt nur mit.
// Beim Start faehrt DOS deshalb mit vielen Schritten nach aussen gegen den
// Anschlag, um sicher auf Spur 0 zu stehen.
//
// Die Position wird in Viertelspuren gefuehrt, weil das Spurverzeichnis
// der WOZ-Datei so aufgeteilt ist.
//
// DAS DATENREGISTER
//
// Vom Kopf kommt ein Bitstrom, 3,91 us je Bit - 56 Systemtakte, der Takt
// des Originals. Daraus werden Bytes: Fuehrende Nullen werden verworfen,
// ab der ersten Eins wird gesammelt, und sobald Bit 7 gesetzt ist, ist
// das Byte vollstaendig. Jedes Byte der Diskette beginnt deshalb mit einer
// Eins.
//
// EINE VEREINFACHUNG
//
// Im Original formt ein kleiner Zustandsautomat aus dem Bitstrom die
// Bytes, und wie lange ein fertiges Byte im Register steht, haengt von
// seinem Zeitverhalten ab. Hier wird stattdessen jedes fertige Byte genau
// einmal mit gesetztem Bit 7 geliefert: Nach dem Lesen von $C0EC loescht
// sich Bit 7, bis das naechste Byte fertig ist.
//
// Damit sieht die CPU kein Byte doppelt und verpasst keines, solange sie
// innerhalb von rund 30 us liest. Fuer DOS und ProDOS genuegt das.
// Kopierschutzverfahren, die den Zeitpunkt einzelner Bits messen, koennten
// daran scheitern - dafuer braeuchte es den Zustandsautomaten selbst.
// ---------------------------------------------------------------------------
`default_nettype none

module disk2 #(
    parameter integer BIT_CLKS  = 56,         // Systemtakte je Bit
    parameter integer SPIN_CLKS = 14_318_180  // Nachlauf des Motors, 1 s
) (
    input  wire        clk,
    input  wire        rst_n,

    // CPU
    input  wire [3:0]  reg_a,           // Adresse innerhalb $C0E0-$C0EF
    input  wire        reg_sel,         // ein Takt je Zugriff
    input  wire        reg_we,          // der Zugriff ist ein Schreibzugriff
    input  wire [7:0]  reg_di,          // Datenbus beim Schreiben
    output reg  [7:0]  reg_do,

    // SRAM
    output reg         dsk_req,
    output reg         dsk_we,
    output reg  [7:0]  dsk_wdata,
    output reg  [18:0] dsk_addr,
    input  wire [7:0]  dsk_data,
    input  wire        dsk_ack,

    // Zustand, zur Anzeige und Fehlersuche
    // Je Haelfte des SRAM, also je Diskette:
    input  wire [1:0]  wprot,           // schreibgeschuetzt
    output reg  [1:0]  dirty = 2'b00,   // seit dem Einlegen beschrieben
    output reg  [63:0] tdirty0 = 64'd0, // welche Spuren, erste Haelfte
    output reg  [63:0] tdirty1 = 64'd0, //               zweite Haelfte
    input  wire [1:0]  dirty_clr,
    input  wire        swap_req,        // Disketten tauschen, ein Takt
    output reg         swapped,         // Laufwerk 1 liest die zweite Haelfte
    output wire        motor_on,
    output wire [7:0]  qtrack
);

    // -- Schalter -------------------------------------------------------------
    reg        motor;           // Schalter: $C0E9 an, $C0E8 aus
    reg [23:0] spin;            // Nachlauf nach dem Ausschalten
    reg        q6, q7;

    // -- Nachlauf des Motors ------------------------------------------------
    //
    // Beim echten Disk II dreht die Scheibe nach dem Ausschalten noch etwa
    // eine Sekunde weiter - ein Zeitgeber auf der Karte haelt den Motor so
    // lange an. DOS schaltet am Ende jedes Zugriffs aus und beim naechsten
    // wieder ein; kommt der schnell, hat die Scheibe nie angehalten.
    //
    // Schnelle Lader verlassen sich darauf: Lode Runner schaltet aus und
    // liest einfach weiter. Ein frueherer Stand hielt die Scheibe sofort an,
    // und der Lader wartete ewig auf das naechste Byte.
    wire running = motor || (spin != 24'd0);
    reg [7:0]  qt;              // Kopfposition in Viertelspuren

    // -- Zwei Laufwerke ---------------------------------------------------------
    //
    // $C0EA waehlt Laufwerk 1, $C0EB Laufwerk 2. Jedes hat seinen eigenen
    // Kopf: Beim Wechsel wird Stellung und Drehwinkel des einen abgelegt und
    // die des anderen geholt. Die Magnete wirken nur auf das gewaehlte.
    //
    // Laufwerk 1 liest die erste Haelfte des SRAM, Laufwerk 2 die zweite.
    // Ein Tausch vertauscht die Zuordnung - wie das Umstecken zweier
    // Disketten, ohne dass die CPU etwas davon merkt. So verlangt ein Spiel
    // "Diskette 2 einlegen", und ein Tastendruck erledigt es.
    reg [5:0]  tidx;            // Nummer der Spur im SRAM
    reg        drv;             // 0 = Laufwerk 1, 1 = Laufwerk 2
    reg [7:0]  qt_o;            // Kopf des nicht gewaehlten Laufwerks
    reg [15:0] bpos_o;
    wire       half  = drv ^ swapped;
    wire [18:0] rbase = half ? 19'h40000 : 19'h00000;
    wire       wp    = wprot[half];

    // Lage einer Spur in ihrer Haelfte: Nummer * 6656 = Nummer * (4096+2048+512)
    wire [18:0] trk_off = {1'b0, tidx, 12'd0} + {2'b0, tidx, 11'd0} + {4'b0, tidx, 9'd0};

    assign motor_on = running;
    assign qtrack   = qt;

    // -- Spur -----------------------------------------------------------------
    // tidx ist oben bei den Laufwerken deklariert
    reg        tempty;          // an dieser Stelle ist nichts aufgezeichnet
    reg [15:0] bcount;          // Bits der Spur
    reg [15:0] bpos;            // aktuelle Stelle im Bitstrom
    reg        reload;          // Kopf hat sich bewegt, Spur neu holen

    // -- Datenregister --------------------------------------------------------
    reg [7:0]  acc;             // Byte im Aufbau
    reg [7:0]  latch;           // zuletzt fertiges Byte
    reg        consumed;        // schon gelesen
    reg [3:0]  cons_cnt;        // Takte bis zum Loeschen von Bit 7
    reg [7:0]  pend;            // waehrend eines Lesezugriffs fertiges Byte
    reg        pend_v;
    reg [5:0]  btick;           // Takte bis zum naechsten Bit

    // -- Ablauf ---------------------------------------------------------------
    localparam [3:0] D_IDLE = 4'd0, D_TMAP = 4'd1, D_BC0 = 4'd2,
                     D_BC1  = 4'd3, D_RUN  = 4'd4, D_BIT = 4'd5,
                     D_BC2  = 4'd6, D_BC3  = 4'd7, D_WR0 = 4'd8,
                     D_WR1  = 4'd9;
    reg [3:0] st;

    // -- Schreiben ------------------------------------------------------------
    //
    // So schreibt DOS: Es laedt ein Byte ins Datenregister - ein
    // Schreibzugriff auf $C0ED oder $C0EF, waehrend Q6 und Q7 hoch sind -
    // und die Karte schiebt es Bit fuer Bit hinaus, hoechstes zuerst, eines je
    // Bittakt. Nachgeschoben werden Nullen. Das naechste Byte kommt nach
    // genau 32 CPU-Takten, also nach acht Bits.
    //
    // Fuer ein Synchronisationsbyte laedt DOS $FF und wartet 40 Takte: Dann
    // schiebt das leere Register zwei Nullen hinterher, und es entstehen die
    // zehn Bit. Das ergibt sich hier von selbst.
    //
    // Jedes Bit landet an der aktuellen Stelle der Spur im SRAM: Byte
    // lesen, das eine Bit ersetzen, Byte zurueckschreiben.
    reg [7:0] wreg;

    wire [1:0] cur_ph = qt[2:1];            // Magnet der aktuellen Halbspur

    // In diesem Takt wird das Datenregister gelesen
    wire rd_now = reg_sel && (reg_a == 4'hC);

    always @(posedge clk) begin
        if (!rst_n) begin
            motor    <= 1'b0;
            spin     <= 24'd0;
            q6       <= 1'b0;
            q7       <= 1'b0;
            qt       <= 8'd0;
            qt_o     <= 8'd0;
            bpos_o   <= 16'd0;
            drv      <= 1'b0;
            swapped  <= 1'b0;
            reload   <= 1'b1;
            tempty   <= 1'b1;
            bcount   <= 16'd0;
            bpos     <= 16'd0;
            acc      <= 8'd0;
            latch    <= 8'd0;
            consumed <= 1'b1;
            cons_cnt <= 4'd0;
            pend_v   <= 1'b0;
            btick    <= 6'd0;
            dsk_req  <= 1'b0;
            dsk_we   <= 1'b0;
            wreg     <= 8'd0;
            // dirty und tdirty bleiben stehen: BTN0 fuehrt ueber einen Reset
            // ins Menue, und das Menue braucht genau diese Merker, um die
            // Diskette zurueckzuspeichern. Geloescht werden sie nur beim
            // Laden des Bitstreams (Anfangswert unten) und vom Menue selbst.
            st       <= D_IDLE;
        end else begin

            // -- Bit 7 nach dem Lesen loeschen ------------------------------
            //
            // Nicht sofort: Der Soft-Core holt den Wert im Takt des Zugriffs
            // ab, der externe 6502 fuenf Takte spaeter. Beide muessen das
            // Byte noch mit gesetztem Bit 7 sehen. Dieselbe Lehre wie bei
            // der SD-Karte und dem SRAM.
            if (cons_cnt != 4'd0) begin
                cons_cnt <= cons_cnt - 4'd1;
                if (cons_cnt == 4'd1) consumed <= 1'b1;
            end

            // Ein Byte, das waehrend eines Lesezugriffs fertig wurde, erst
            // jetzt uebernehmen - siehe unten beim Fertigwerden.
            if (cons_cnt == 4'd0 && pend_v) begin
                latch    <= pend;
                consumed <= 1'b0;
                pend_v   <= 1'b0;
            end

            // -- Schalter bei jedem Zugriff ---------------------------------
            if (reg_sel) begin
                if (!reg_a[3]) begin
                    // Magnet einschalten zieht den Anker eine Stellung
                    // weiter, wenn es der benachbarte ist. Der gegenueber-
                    // liegende bewegt nichts.
                    if (reg_a[0]) begin
                        if (reg_a[2:1] == cur_ph + 2'd1 && qt < 8'd158) begin
                            qt     <= qt + 8'd2;        // eine Halbspur nach innen
                            reload <= 1'b1;
                        end else if (reg_a[2:1] == cur_ph - 2'd1 && qt >= 8'd2) begin
                            qt     <= qt - 8'd2;        // eine Halbspur nach aussen
                            reload <= 1'b1;
                        end
                    end
                end else begin
                    case (reg_a)
                    4'h8: if (motor) begin
                              motor <= 1'b0;
                              spin  <= SPIN_CLKS[23:0];  // Nachlauf beginnt
                          end
                    4'h9: motor <= 1'b1;
                    4'hC: begin
                              q6       <= 1'b0;
                              cons_cnt <= 4'd8;        // Datenregister gelesen
                          end
                    4'hD: q6 <= 1'b1;
                    4'hE: q7 <= 1'b0;
                    4'hF: q7 <= 1'b1;
                    4'hA, 4'hB: if (drv != reg_a[0]) begin
                        // Kopf des bisherigen Laufwerks ablegen, den des
                        // anderen holen. Faellt das mit dem Weiterruecken
                        // eines Bits zusammen, gewinnt jenes - dann steht der
                        // Drehwinkel um ein Bit anders, was keine Rolle spielt.
                        qt_o   <= qt;
                        bpos_o <= bpos;
                        qt     <= qt_o;
                        bpos   <= bpos_o;
                        drv    <= reg_a[0];
                        reload <= 1'b1;
                    end
                    default: ;
                    endcase
                end
            end

            if (!motor && spin != 24'd0 && !(reg_sel && reg_a == 4'h8))
                spin <= spin - 24'd1;

            // -- Disketten tauschen -----------------------------------------
            // Der Kopf bleibt, wo er ist; unter ihm liegt nun die andere.
            if (swap_req) begin
                swapped <= ~swapped;
                reload  <= 1'b1;
            end

            // -- Spur und Bitstrom ------------------------------------------
            case (st)
            D_IDLE: begin
                if (reload) begin
                    // TMAP bei $7F000 + Viertelspur
                    reload   <= 1'b0;
                    dsk_addr <= rbase + 19'h3E000 + {11'd0, qt};
                    dsk_req  <= 1'b1;
                    st       <= D_TMAP;
                end else begin
                    st <= D_RUN;
                end
            end

            D_TMAP: if (dsk_ack) begin
                dsk_req <= 1'b0;
                if (dsk_data == 8'hFF) begin
                    tempty <= 1'b1;                    // nichts aufgezeichnet
                    st     <= D_RUN;
                end else begin
                    tidx     <= dsk_data[5:0];
                    dsk_addr <= rbase + 19'h3E100 + {12'd0, dsk_data[5:0], 1'b0};
                    st       <= D_BC0;
                end
            end
            D_BC0: if (!dsk_req && !dsk_ack) begin
                dsk_req <= 1'b1;                       // Bitzahl, unteres Byte
                st      <= D_BC1;
            end
            D_BC1: if (dsk_ack) begin
                bcount[7:0] <= dsk_data;
                dsk_req     <= 1'b0;
                dsk_addr    <= dsk_addr + 19'd1;
                st          <= D_BC2;                  // oberes Byte
            end
            D_BC2: if (!dsk_req && !dsk_ack) begin
                dsk_req <= 1'b1;
                st      <= D_BC3;
            end
            D_BC3: if (dsk_ack) begin
                dsk_req      <= 1'b0;
                bcount[15:8] <= dsk_data;
                tempty       <= 1'b0;
                // Die Scheibe dreht sich weiter, waehrend der Kopf wandert.
                // Liegt die Stelle hinter dem Ende der neuen Spur, beginnt
                // sie von vorn.
                if (bpos >= {dsk_data, bcount[7:0]}) bpos <= 16'd0;
                st <= D_RUN;
            end

            D_RUN: begin
                if (reload) begin
                    st <= D_IDLE;
                end else if (running && !tempty && bcount != 16'd0) begin
                    if (btick == BIT_CLKS[5:0] - 6'd1) begin
                        btick    <= 6'd0;
                        // Das Byte holen, in dem das naechste Bit steckt.
                        dsk_addr <= rbase + trk_off + {6'd0, bpos[15:3]};
                        dsk_req  <= 1'b1;
                        st       <= D_BIT;
                    end else begin
                        btick <= btick + 6'd1;
                    end
                end
            end

            D_BIT: begin
                if (btick != BIT_CLKS[5:0] - 6'd1) btick <= btick + 6'd1;
                if (dsk_ack && q7) begin : put_bit
                    // Schreibmodus: das oberste Bit des Registers an diese
                    // Stelle der Spur, dann das Register weiterschieben.
                    reg [7:0] nb;
                    dsk_req   <= 1'b0;
                    nb        = dsk_data;
                    nb[~bpos[2:0]] = wreg[7];
                    dsk_wdata <= nb;
                    wreg      <= {wreg[6:0], 1'b0};
                    if (wp) begin
                        // Schreibschutz: der Kopf schreibt nicht, die
                        // Scheibe dreht trotzdem weiter.
                        if (bpos == bcount - 16'd1) bpos <= 16'd0;
                        else                        bpos <= bpos + 16'd1;
                        st <= D_RUN;
                    end else begin
                        dirty[half]  <= 1'b1;
                        if (half) tdirty1[tidx] <= 1'b1;
                        else      tdirty0[tidx] <= 1'b1;
                        st           <= D_WR0;
                    end
                end else if (dsk_ack) begin : take_bit
                    reg       bit_v;
                    reg [7:0] nacc;
                    dsk_req <= 1'b0;
                    // Hoechstwertiges Bit zuerst, so ist WOZ gepackt.
                    bit_v = dsk_data[~bpos[2:0]];

                    if (acc == 8'd0 && !bit_v) begin
                        // fuehrende Null: verwerfen
                    end else begin
                        nacc = {acc[6:0], bit_v};
                        if (nacc[7]) begin
                            // Byte fertig.
                            //
                            // Laeuft gerade ein Lesezugriff, darf sich das
                            // Register nicht aendern. Der externe 6502 holt
                            // erst fuenf Takte nach dem Zugriff ab - wird
                            // das neue Byte in diesem Fenster sichtbar,
                            // bekaeme er es, und das anschliessende Loeschen
                            // traefe das alte. Beim naechsten Abfragen kaeme
                            // dasselbe Byte dann ein zweites Mal.
                            //
                            // Deshalb wartet es, bis das Fenster zu ist.
                            //
                            // Das Fenster beginnt schon AN der Flanke des
                            // Zugriffs, nicht erst danach. Der Soft-Core
                            // liest kurz vor dieser Flanke, der externe Chip
                            // fuenf Takte danach. Wuerde das Register an der
                            // Flanke selbst wechseln, saehen beide ein
                            // anderes Byte - und das Loeschen traefe beim
                            // Soft-Core ein Byte, das er nie gesehen hat.
                            if (cons_cnt != 4'd0 || rd_now) begin
                                pend   <= nacc;
                                pend_v <= 1'b1;
                            end else begin
                                latch    <= nacc;
                                consumed <= 1'b0;
                            end
                            acc <= 8'd0;
                        end else begin
                            acc <= nacc;
                        end
                    end

                    if (bpos == bcount - 16'd1) bpos <= 16'd0;
                    else                        bpos <= bpos + 16'd1;
                    st <= D_RUN;
                end
            end

            // Das geaenderte Byte zurueckschreiben. Erst einen Takt warten:
            // der SRAM macht nach jedem Zugriff eine Pause, und die Quittung
            // des Lesens soll nicht fuer die des Schreibens gehalten werden.
            D_WR0: begin
                if (btick != BIT_CLKS[5:0] - 6'd1) btick <= btick + 6'd1;
                if (!dsk_req && !dsk_ack) begin
                    dsk_req <= 1'b1;
                    dsk_we  <= 1'b1;
                    st      <= D_WR1;
                end
            end
            D_WR1: begin
                if (btick != BIT_CLKS[5:0] - 6'd1) btick <= btick + 6'd1;
                if (dsk_ack) begin
                    dsk_req <= 1'b0;
                    dsk_we  <= 1'b0;
                    if (bpos == bcount - 16'd1) bpos <= 16'd0;
                    else                        bpos <= bpos + 16'd1;
                    st <= D_RUN;
                end
            end

            default: st <= D_IDLE;
            endcase

            // -- Byte ins Datenregister laden --------------------------------
            // Schreibzugriff, nach dem Q6 und Q7 beide hoch sind. Steht nach
            // der Bitverarbeitung, damit das Laden gewinnt, falls beides in
            // denselben Takt faellt.
            if (reg_sel && reg_we) begin : load
                reg nq6, nq7;
                nq6 = (reg_a == 4'hC) ? 1'b0 : (reg_a == 4'hD) ? 1'b1 : q6;
                nq7 = (reg_a == 4'hE) ? 1'b0 : (reg_a == 4'hF) ? 1'b1 : q7;
                if (nq6 && nq7) wreg <= reg_di;
            end
            if (dirty_clr[0]) begin dirty[0] <= 1'b0; tdirty0 <= 64'd0; end
            if (dirty_clr[1]) begin dirty[1] <= 1'b0; tdirty1 <= 64'd0; end
        end
    end

    // -- Lesewert --------------------------------------------------------------
    always @(*) begin
        if (q6 && !q7)
            reg_do = {wp, 7'd0};                // Bit 7: schreibgeschuetzt
        else
            reg_do = {latch[7] & ~consumed, latch[6:0]};
    end

endmodule

`default_nettype wire
