`timescale 1ns/1ps
// ---------------------------------------------------------------------------
// SD-Karte ueber SPI
//
// SD-Karten koennen zwei Betriebsarten: den schnellen SD-Modus mit vier
// Datenleitungen und den einfachen SPI-Modus mit einer in jede Richtung.
// Der SPI-Modus ist langsamer, aber jede Karte beherrscht ihn, und er
// braucht nur vier Leitungen - deshalb wird er hier verwendet.
//
// DIE STARTFOLGE
//
// Eine SD-Karte meldet sich nicht von selbst. Sie muss in einer festen
// Reihenfolge angesprochen werden, und jeder Schritt hat seinen Grund:
//
//   1. Mindestens 74 Takte bei hohem CS. Die Karte braucht sie, um ihre
//      interne Logik hochzufahren. Ohne sie antwortet sie gar nicht.
//   2. CMD0 versetzt sie in den Ruhezustand und schaltet auf SPI um.
//      Erkannt wird das daran, DASS ein Kommando mit gezogenem CS kommt.
//   3. CMD8 fragt nach der Betriebsspannung. Karten nach Version 2
//      antworten mit einer Echo-Folge; aeltere melden einen Fehler, was
//      genauso aussagekraeftig ist.
//   4. ACMD41 startet die Initialisierung. Sie dauert und muss wiederholt
//      werden, bis die Karte nicht mehr "beschaeftigt" meldet.
//   5. CMD58 liest das Betriebsspannungsregister. Darin steht, ob die
//      Karte blockweise oder byteweise adressiert wird - der wichtigste
//      Unterschied zwischen SDHC und den aelteren Karten.
//   6. CMD16 setzt die Blockgroesse auf 512. Nur bei byteweiser
//      Adressierung noetig; SDHC hat sie fest.
//
// Waehrend der Startfolge darf der Takt hoechstens 400 kHz betragen -
// manche Karten verschlucken sich sonst. Danach geht es schneller.
// ---------------------------------------------------------------------------
`default_nettype none

// ---------------------------------------------------------------------------
// SPI-Sender: ein Byte hin, ein Byte zurueck
//
// Betriebsart 0: Ruhepegel des Takts ist Low, uebernommen wird an der
// steigenden Flanke, gewechselt an der fallenden. Hoechstwertiges Bit
// zuerst. SPI schiebt immer in beide Richtungen gleichzeitig - wer nur
// lesen will, sendet $FF.
// ---------------------------------------------------------------------------
module spi_byte (
    input  wire       clk,
    input  wire       rst_n,

    input  wire [7:0] div,        // halbe Taktperiode in Systemtakten
    input  wire [7:0] tx,
    input  wire       go,
    output reg  [7:0] rx,
    output reg        busy,

    output reg        sck,
    output reg        mosi,
    input  wire       miso
);
    reg [7:0] shift;
    reg [3:0] bits;
    reg [7:0] cnt;
    reg       phase;              // 0 = vor der steigenden Flanke

    always @(posedge clk) begin
        if (!rst_n) begin
            busy  <= 1'b0;
            sck   <= 1'b0;
            mosi  <= 1'b1;
            bits  <= 4'd0;
            phase <= 1'b0;
        end else if (!busy) begin
            sck <= 1'b0;
            if (go) begin
                shift <= tx;
                mosi  <= tx[7];
                bits  <= 4'd8;
                cnt   <= div;
                phase <= 1'b0;
                busy  <= 1'b1;
            end
        end else if (cnt != 0) begin
            cnt <= cnt - 8'd1;
        end else begin
            cnt <= div;
            if (!phase) begin
                sck   <= 1'b1;              // steigende Flanke
                shift <= {shift[6:0], miso}; // Karte gibt aus, wir nehmen auf
                phase <= 1'b1;
            end else begin
                sck   <= 1'b0;              // fallende Flanke
                phase <= 1'b0;
                bits  <= bits - 4'd1;
                if (bits == 4'd1) begin
                    rx   <= shift;
                    busy <= 1'b0;
                end else begin
                    // Nach dem Schieben steht das naechste Bit ganz oben -
                    // shift[6] waere eines zu weit.
                    mosi <= shift[7];
                end
            end
        end
    end
endmodule


// ---------------------------------------------------------------------------
// SD-Ablaufsteuerung mit Registern fuer den 6502
//
// Registerbelegung ab der Basisadresse:
//
//   +0  lesen   Zustand
//                 Bit 7  beschaeftigt
//                 Bit 0  bereit
//                 Bit 1  Fehler
//                 Bit 2  blockweise adressiert (SDHC)
//   +1  schreiben  Kommando: 1 = starten, 2 = Block lesen
//                            3 = Dauertakt zum Messen, 0 = anhalten
//                            4 = schneller Takt, 5 = langsamer Takt
//                            6 = Puffer mit Zaehlmuster fuellen
//                            7 = Block lesen und dabei ALLES mitschreiben
//
// Kommando 7 legt nicht den Blockinhalt im Puffer ab, sondern den
// gesamten Verkehr ab dem Kommando: die Leerbytes, die Antwort, das
// Startzeichen und was danach kommt. So laesst sich sehen, ob die
// Datenphase an der richtigen Stelle beginnt.
//
// Das Zaehlmuster dient der Fehlersuche: Es schreibt in jede der 512
// Stellen ihre eigene Nummer. Liest man den Puffer danach aus, muss
// $00 $01 $02 ... $FF $00 $01 ... erscheinen. Kommt in der zweiten
// Haelfte nichts, liegt es am Auslesen und nicht an der Karte.
//
// ZUM TAKT
//
// Die Startfolge muss langsam laufen - hoechstens 400 kHz, sonst
// verschlucken sich manche Karten. Danach ginge es schneller, und genau
// das war bisher voreingestellt. Auf einem Steckbrett mit langen Leitungen
// ist das aber eine Fehlerquelle: Die Startfolge gelingt, das Lesen
// scheitert, und die Ursache sieht aus wie ein Programmfehler.
//
// Deshalb bleibt es jetzt auch nach der Startfolge langsam. Wer es
// schneller will, schaltet mit Kommando 4 um.
//       lesen      Schritt, an dem die Startfolge steht oder stehenblieb
//                    1 CMD0   2 CMD8   3 CMD55   4 ACMD41
//                    5 CMD58  6 CMD16  8 CMD17
//   +2  lesen      letztes Antwortbyte der Karte
//   +4  lesen      Startzeichen, das beim letzten Blocklesen kam
//                  $FE ist richtig; alles andere ist eine Fehlermeldung
//                  der Karte, $FF heisst, es kam ueberhaupt keines
//   +5  lesen      wie viele Datenbytes abgelegt wurden, geteilt durch
//                  zwei - bei einem vollstaendigen Block also $00, weil
//                  512/2 = 256 ueberlaeuft. $FF bedeutet: gar keine.
//   +3  lesen      Leitungszustand zur Fehlersuche
//                    Bit 0  MISO gerade
//                    Bit 1  MISO war seit dem Start einmal Low
//                  Bleibt Bit 1 geloescht, kommt von der Karte ueberhaupt
//                  nichts - dann liegt es an der Verdrahtung, nicht am
//                  Ablauf.
//   +2  schreiben  Blocknummer, niedrigstes Byte
//   +3  schreiben  Blocknummer
//   +4  schreiben  Blocknummer
//   +5  schreiben  Blocknummer, hoechstes Byte
//   +6  lesen      naechstes Byte aus dem Puffer, Zeiger ruecht vor
//   +7  lesen      Zeiger auf den Pufferanfang zuruecksetzen
//
// Der Puffer fasst einen Block zu 512 Byte.
// ---------------------------------------------------------------------------
module sd_spi #(
    parameter CLK_HZ   = 14_318_180,
    parameter SLOW_HZ  = 300_000,     // waehrend der Startfolge
    parameter FAST_HZ  = 3_500_000    // danach
) (
    input  wire        clk,
    input  wire        rst_n,

    // Anbindung an den 6502
    input  wire [2:0]  reg_a,
    input  wire        reg_sel,
    input  wire        reg_we,
    input  wire [7:0]  reg_di,
    output reg  [7:0]  reg_do,

    // Karte
    output wire        sd_sck,
    output wire        sd_mosi,
    input  wire        sd_miso,
    output reg         sd_cs_n
);
    localparam integer DIV_SLOW = (CLK_HZ / (2*SLOW_HZ)) - 1;
    localparam integer DIV_FAST = (CLK_HZ / (2*FAST_HZ)) - 1;

    reg  [7:0] div;
    reg  [7:0] tx;
    reg        go;
    wire [7:0] rx;
    wire       busy;

    spi_byte u_spi (
        .clk(clk), .rst_n(rst_n), .div(div), .tx(tx), .go(go),
        .rx(rx), .busy(busy),
        .sck(sd_sck), .mosi(sd_mosi), .miso(sd_miso)
    );

    // -- Puffer ---------------------------------------------------------------
    (* ram_style = "block" *)
    reg [7:0] buf_mem [0:511];
    reg [8:0] buf_wa, buf_ra;
    reg       buf_we;
    reg [7:0] buf_q;

    // Beim Zaehlmuster wird die Stelle selbst hineingeschrieben, sonst
    // das empfangene Byte.
    reg fill_mode;
    wire [7:0] buf_din = fill_mode ? buf_wa[7:0] : rx;

    // Die CPU fuellt den Puffer vor dem Schreiben ueber dasselbe Register,
    // aus dem sie beim Lesen die Bytes holt - $C0F6, als Schreibzugriff.
    // Das geschieht nur, waehrend die Karte ruht; dann nutzt der Puffer
    // seinen einzigen Schreibweg nicht selbst.
    wire       cpu_bw = reg_sel && reg_we && (reg_a == 3'd6);
    wire [8:0] bw_a   = cpu_bw ? buf_ra : buf_wa;
    wire [7:0] bw_d   = cpu_bw ? reg_di : buf_din;

    always @(posedge clk) begin
        if (buf_we || cpu_bw) buf_mem[bw_a] <= bw_d;
        buf_q <= buf_mem[buf_ra];
    end

    // -- Zustand --------------------------------------------------------------
    reg        ready, error, ccs;
    reg        miso_low;         // MISO war einmal Low
    reg        log_on;           // Antworten mitschreiben
    reg [7:0]  dbg_tok;          // Startzeichen des letzten Blocks
    reg [9:0]  dbg_cnt;          // abgelegte Datenbytes
    reg        busy_d;
    reg [3:0]  adv_cnt;          // Takte bis zum Weiterruecken
    reg [31:0] lba;
    reg [3:0]  seq;          // Schritt in der Startfolge
    reg [2:0]  cbyte;        // Byte innerhalb eines Kommandos
    reg [7:0]  r1;
    // Zaehler fuer Zeitgrenzen. 24 Bit, weil das Warten nach dem Schreiben
    // in BYTES zaehlt, nicht in Zeit: Beim schnellen Takt dauert ein Byte
    // gut eine Mikrosekunde, 60000 Byte also nur 67 Millisekunden. Die
    // SD-Spezifikation raeumt einer Karte fuer einen Block aber bis zu 250
    // Millisekunden ein, und an den Grenzen ihrer internen Loeschbloecke
    // braucht sie die auch - immer an denselben Stellen, weshalb der Fehler
    // reproduzierbar beim selben Block auftrat.
    reg [23:0] tries;
    reg [9:0]  dcount;

    localparam [4:0]
        S_IDLE    = 5'd0,  S_PWRUP   = 5'd1,  S_CMD     = 5'd2,
        S_CMDW    = 5'd3,  S_R1      = 5'd4,  S_R1W     = 5'd5,
        S_EXTRA   = 5'd6,  S_EXTRAW  = 5'd7,  S_NEXT    = 5'd8,
        S_TOKEN   = 5'd9,  S_TOKENW  = 5'd10, S_DATA    = 5'd11,
        S_DATAW   = 5'd12, S_CRC     = 5'd13, S_CRCW    = 5'd14,
        S_DONE    = 5'd15, S_FAIL    = 5'd16, S_CLKTEST = 5'd17,
        S_GAP     = 5'd18, S_FILL    = 5'd19,
        S_WGAP    = 5'd20, S_WGAPW   = 5'd21, S_WDATA   = 5'd22,
        S_WDATAW  = 5'd23, S_WRESP   = 5'd24, S_WRESPW  = 5'd25,
        S_WBUSY   = 5'd26, S_WBUSYW  = 5'd27;

    reg [4:0] st;

    // -- Kommandos ------------------------------------------------------------
    //
    // Jedes SD-Kommando besteht aus sechs Bytes: Startbit und Nummer,
    // vier Argumentbytes, dann eine Pruefsumme. Im SPI-Modus wird die
    // Pruefsumme nur bei CMD0 und CMD8 geprueft - deshalb stehen dort
    // feste Werte, sonst $FF.
    reg [5:0]  cmd_num;
    reg [31:0] cmd_arg;
    reg [7:0]  cmd_crc;
    reg [2:0]  cmd_extra;    // zusaetzliche Antwortbytes nach R1

    always @(*) begin
        case (seq)
            4'd1: begin cmd_num=6'd0;  cmd_arg=32'h0000_0000; cmd_crc=8'h95; cmd_extra=3'd0; end
            4'd2: begin cmd_num=6'd8;  cmd_arg=32'h0000_01AA; cmd_crc=8'h87; cmd_extra=3'd4; end
            4'd3: begin cmd_num=6'd55; cmd_arg=32'h0000_0000; cmd_crc=8'hFF; cmd_extra=3'd0; end
            4'd4: begin cmd_num=6'd41; cmd_arg=32'h4000_0000; cmd_crc=8'hFF; cmd_extra=3'd0; end
            4'd5: begin cmd_num=6'd58; cmd_arg=32'h0000_0000; cmd_crc=8'hFF; cmd_extra=3'd4; end
            4'd6: begin cmd_num=6'd16; cmd_arg=32'h0000_0200; cmd_crc=8'hFF; cmd_extra=3'd0; end
            4'd8: begin cmd_num=6'd17;
                        // SDHC zaehlt in Bloecken, aeltere Karten in Bytes.
                        cmd_arg = ccs ? lba : {lba[22:0], 9'b0};
                        cmd_crc=8'hFF; cmd_extra=3'd0; end
            4'd9: begin cmd_num=6'd24;           // Block schreiben
                        cmd_arg = ccs ? lba : {lba[22:0], 9'b0};
                        cmd_crc=8'hFF; cmd_extra=3'd0; end
            default: begin cmd_num=6'd0; cmd_arg=32'd0; cmd_crc=8'hFF; cmd_extra=3'd0; end
        endcase
    end

    wire [7:0] cmd_byte = (cbyte == 3'd0) ? {2'b01, cmd_num}
                        : (cbyte == 3'd1) ? cmd_arg[31:24]
                        : (cbyte == 3'd2) ? cmd_arg[23:16]
                        : (cbyte == 3'd3) ? cmd_arg[15:8]
                        : (cbyte == 3'd4) ? cmd_arg[7:0]
                        :                   cmd_crc;

    reg [2:0] ecount;
    reg [31:0] ocr;

    always @(posedge clk) begin
        if (!rst_n) begin
            st      <= S_IDLE;
            sd_cs_n <= 1'b1;
            go      <= 1'b0;
            ready   <= 1'b0;
            error   <= 1'b0;
            ccs      <= 1'b0;
            div      <= DIV_SLOW[7:0];
            buf_we    <= 1'b0;
            fill_mode <= 1'b0;
            adv_cnt   <= 4'd0;
            seq       <= 4'd0;
            miso_low <= 1'b0;
        end else begin
            go     <= 1'b0;
            buf_we <= 1'b0;
            busy_d <= busy;

            // Jedes fertig uebertragene Byte mitschreiben, solange die
            // Aufzeichnung laeuft. Der Puffer fasst 512 - mehr braucht die
            // Startfolge nicht.
            if (log_on && busy_d && !busy && buf_wa != 9'd511) buf_we <= 1'b1;

            // Sobald die Karte irgendetwas sendet, zieht sie MISO
            // mindestens einmal auf Low. Bleibt der Merker leer, ist die
            // Leitung stumm.
            if (!sd_miso) miso_low <= 1'b1;

            case (st)
            // -- Ruhe -------------------------------------------------------
            S_IDLE: ;

            // -- Anlaufakte bei hohem CS ------------------------------------
            S_PWRUP: begin
                if (!busy && !go) begin
                    if (tries == 0) begin
                        sd_cs_n <= 1'b0;
                        seq     <= 4'd1;
                        cbyte   <= 3'd0;
                        st      <= S_GAP;
                    end else begin
                        tries <= tries - 24'd1;
                        tx    <= 8'hFF;
                        go    <= 1'b1;
                    end
                end
            end

            // -- Pause vor dem Kommando -------------------------------------
            //
            // Die Karte braucht zwischen zwei Kommandos mindestens acht
            // Taktzyklen, um ihre Bitzaehlung neu auszurichten. Schickt man
            // sie ohne Pause hintereinander, verrutscht die Byte-Grenze:
            // aus einer Antwort $01 wird dann $E0 $3F - dieselben Bits, nur
            // drei Stellen versetzt. Ein Leerbyte $FF genuegt.
            S_GAP: if (!busy && !go) begin
                tx <= 8'hFF;
                go <= 1'b1;
                st <= S_CMD;
            end

            // -- Kommando senden --------------------------------------------
            S_CMD: if (!busy && !go) begin
                tx <= cmd_byte;
                go <= 1'b1;
                st <= S_CMDW;
            end
            S_CMDW: if (!busy && !go) begin
                if (cbyte == 3'd5) begin
                    // WIE LANGE AUF DIE ANTWORT WARTEN
                    //
                    // Die Norm nennt hoechstens acht Leerbytes, bis die
                    // Antwort kommt. In der Praxis brauchen Karten nach dem
                    // Einschalten deutlich laenger - gemessen wurden ueber
                    // zwanzig. Wer zu frueh aufgibt, haelt eine einwandfrei
                    // arbeitende Karte fuer defekt.
                    //
                    // Tausend Versuche dauern bei 311 kHz rund 200 ms. Das
                    // faellt beim Start nicht ins Gewicht und laesst jeder
                    // Karte reichlich Zeit.
                    tries <= 24'd1000;
                    st    <= S_R1;
                end else begin
                    cbyte <= cbyte + 3'd1;
                    st    <= S_CMD;
                end
            end

            // -- Antwortbyte holen, bis Bit 7 geloescht ist -----------------
            S_R1: if (!busy && !go) begin
                tx <= 8'hFF;
                go <= 1'b1;
                st <= S_R1W;
            end
            S_R1W: if (!busy && !go) begin
                if (!rx[7]) begin
                    r1 <= rx;
                    if (cmd_extra != 0) begin
                        ecount <= cmd_extra;
                        st     <= S_EXTRA;
                    end else begin
                        st <= S_NEXT;
                    end
                end else if (tries == 0) begin
                    r1 <= rx;           // festhalten, was zuletzt kam
                    st <= S_FAIL;
                end else begin
                    tries <= tries - 24'd1;
                    st    <= S_R1;
                end
            end

            // -- Zusaetzliche Antwortbytes ----------------------------------
            S_EXTRA: if (!busy && !go) begin
                tx <= 8'hFF;
                go <= 1'b1;
                st <= S_EXTRAW;
            end
            S_EXTRAW: if (!busy && !go) begin
                ocr    <= {ocr[23:0], rx};
                ecount <= ecount - 3'd1;
                st     <= (ecount == 3'd1) ? S_NEXT : S_EXTRA;
            end

            // -- Naechster Schritt der Folge --------------------------------
            S_NEXT: begin
                case (seq)
                4'd1: begin                       // nach CMD0
                    if (r1 != 8'h01) st <= S_FAIL;
                    else begin seq <= 4'd2; cbyte <= 3'd0; st <= S_GAP; end
                end
                4'd2: begin                       // nach CMD8
                    // Die Karte spiegelt das Pruefmuster zurueck. Stimmt es
                    // nicht, ist entweder die Spannung falsch oder es ist
                    // keine Karte nach Version 2.
                    seq   <= 4'd3;
                    cbyte <= 3'd0;
                    st    <= S_GAP;
                end
                4'd3: begin seq <= 4'd4; cbyte <= 3'd0; st <= S_GAP; end
                4'd4: begin                       // nach ACMD41
                    if (r1 == 8'h00) begin
                        seq <= 4'd5; cbyte <= 3'd0; st <= S_GAP;
                    end else begin
                        // noch beschaeftigt: CMD55 und CMD41 wiederholen
                        seq <= 4'd3; cbyte <= 3'd0; st <= S_GAP;
                    end
                end
                4'd5: begin                       // nach CMD58
                    ccs <= ocr[30];               // blockweise adressiert?
                    if (ocr[30]) begin
                        st  <= S_DONE;
                    end else begin
                        seq <= 4'd6; cbyte <= 3'd0; st <= S_GAP;
                    end
                end
                4'd6: st <= S_DONE;               // nach CMD16
                4'd8: begin                       // nach CMD17
                    if (r1 != 8'h00) st <= S_FAIL;
                    // Die Spezifikation raeumt der Karte fuer das Lesen
                    // bis zu 100 ms ein, bevor die Datenmarke kommt.
                    // 2000 Byte waren nur 4,6 ms.
                    else begin tries <= 24'd100_000; st <= S_TOKEN; end
                end
                4'd9: begin                       // nach CMD24
                    if (r1 != 8'h00) st <= S_FAIL;
                    else st <= S_WGAP;
                end
                default: st <= S_DONE;
                endcase
            end

            // -- Auf das Startzeichen des Blocks warten ---------------------
            //
            // Die Karte schickt $FF, solange sie sucht, und dann $FE als
            // Zeichen, dass die 512 Datenbytes folgen. Jeder andere Wert
            // ist eine Fehlermeldung.
            S_TOKEN: if (!busy && !go) begin
                tx <= 8'hFF;
                go <= 1'b1;
                st <= S_TOKENW;
            end
            S_TOKENW: if (!busy && !go) begin
                dbg_tok <= rx;
                if (rx == 8'hFE) begin
                    dcount  <= 10'd512;
                    buf_wa  <= 9'd0;
                    dbg_cnt <= 10'd0;
                    st      <= S_DATA;
                end else if (rx != 8'hFF || tries == 0) begin
                    st <= S_FAIL;
                end else begin
                    tries <= tries - 24'd1;
                    st    <= S_TOKEN;
                end
            end

            // -- Datenbytes -------------------------------------------------
            S_DATA: if (!busy && !go) begin
                tx <= 8'hFF;
                go <= 1'b1;
                st <= S_DATAW;
            end
            S_DATAW: if (!busy && !go) begin
                if (!log_on) buf_we <= 1'b1;   // beim Mitschnitt schreibt der Logger
                dbg_cnt <= dbg_cnt + 10'd1;
                dcount <= dcount - 10'd1;
                if (dcount == 10'd1) begin
                    ecount <= 3'd2;               // zwei Pruefsummenbytes
                    st     <= S_CRC;
                end else begin
                    st <= S_DATA;
                end
            end

            S_CRC: if (!busy && !go) begin
                tx <= 8'hFF;
                go <= 1'b1;
                st <= S_CRCW;
            end
            S_CRCW: if (!busy && !go) begin
                ecount <= ecount - 3'd1;
                st     <= (ecount == 3'd1) ? S_DONE : S_CRC;
            end

            // -- Block schreiben ---------------------------------------------
            //
            //   ein Leerbyte, dann die Datenmarke FE
            //   512 Bytes aus dem Puffer, zwei Pruefsummenbytes
            //   Antwort der Karte: xxx00101 heisst angenommen
            //   warten, solange die Karte die Datenleitung auf null haelt -
            //   so lange schreibt sie intern
            //
            // Die Pruefsumme ist im SPI-Betrieb abgeschaltet; die Karte
            // erwartet die zwei Bytes, wertet sie aber nicht aus.
            S_WGAP: if (!busy && !go) begin
                tx     <= 8'hFF;
                go     <= 1'b1;
                ecount <= 3'd1;                  // danach die Datenmarke
                st     <= S_WGAPW;
            end
            S_WGAPW: if (!busy && !go) begin
                if (ecount == 3'd1) begin
                    tx     <= 8'hFE;             // Datenmarke
                    go     <= 1'b1;
                    ecount <= 3'd0;
                end else begin
                    dcount <= 10'd512;
                    buf_ra <= 9'd0;
                    st     <= S_WDATA;
                end
            end
            S_WDATA: if (!busy && !go) begin
                // buf_q liegt einen Takt nach dem Weiterstellen an - bis
                // das vorige Byte hinaus ist, vergehen viele Takte.
                tx     <= buf_q;
                go     <= 1'b1;
                buf_ra <= buf_ra + 9'd1;
                st     <= S_WDATAW;
            end
            S_WDATAW: if (!busy && !go) begin
                dcount <= dcount - 10'd1;
                if (dcount == 10'd1) begin
                    ecount <= 3'd2;              // zwei Pruefsummenbytes
                    st     <= S_WRESP;
                end else begin
                    st <= S_WDATA;
                end
            end
            S_WRESP: if (!busy && !go) begin
                tx <= 8'hFF;
                go <= 1'b1;
                st <= S_WRESPW;
            end
            S_WRESPW: if (!busy && !go) begin
                if (ecount != 3'd0) begin
                    ecount <= ecount - 3'd1;     // Pruefsumme gesendet
                    tries <= 24'd100;
                    st     <= S_WRESP;
                end else if (rx[4:0] == 5'b00101) begin
                    tries <= 24'd2_000_000;      // angenommen: warten,
                                                 // reichlich zwei Sekunden
                    st    <= S_WBUSY;
                end else if (rx == 8'hFF && tries != 0) begin
                    tries <= tries - 24'd1;
                    st    <= S_WRESP;
                end else begin
                    r1 <= rx;                    // abgelehnt: festhalten
                    st <= S_FAIL;
                end
            end
            S_WBUSY: if (!busy && !go) begin
                tx <= 8'hFF;
                go <= 1'b1;
                st <= S_WBUSYW;
            end
            S_WBUSYW: if (!busy && !go) begin
                if (rx != 8'h00)     st <= S_DONE;   // Karte fertig
                else if (tries == 0) st <= S_FAIL;
                else begin
                    tries <= tries - 24'd1;
                    st    <= S_WBUSY;
                end
            end

            // -- Fertig -----------------------------------------------------
            S_DONE: begin
                ready <= 1'b1;
                error <= 1'b0;
                st    <= S_IDLE;
            end

            // -- Dauertakt ---------------------------------------------------
            //
            // Sendet ohne Ende $FF. Damit laesst sich am Breakout messen,
            // ob Takt und Daten ueberhaupt ankommen - im normalen Ablauf
            // dauert alles nur Millisekunden und ist mit dem Multimeter
            // nicht zu fassen. CS bleibt gezogen, damit auch die Karte
            // etwas zu tun hat.
            S_CLKTEST: if (!busy && !go) begin
                // Wechselndes Muster statt $FF: so laesst sich auch die
                // Datenleitung messen. Bei $FF laege sie dauerhaft hoch
                // und waere von einem unterbrochenen Draht nicht zu
                // unterscheiden.
                tx <= 8'hAA;
                go <= 1'b1;
            end

            // -- Puffer mit Zaehlmuster fuellen ------------------------------
            S_FILL: begin
                buf_we <= 1'b1;
                if (buf_wa == 9'd511) begin
                    fill_mode <= 1'b0;
                    st        <= S_IDLE;
                end
            end

            S_FAIL: begin
                error   <= 1'b1;
                sd_cs_n <= 1'b1;
                st      <= S_IDLE;
            end

            default: st <= S_IDLE;
            endcase

            if (buf_we) buf_wa <= buf_wa + 9'd1;

            // -- Registerzugriffe vom 6502 -----------------------------------
            if (reg_sel && reg_we) begin
                case (reg_a)
                3'd1: case (reg_di)
                      8'd1: begin                 // Karte starten
                                ready   <= 1'b0;
                                error   <= 1'b0;
                                ccs      <= 1'b0;
                                miso_low <= 1'b0;
                                div      <= DIV_SLOW[7:0];
                                sd_cs_n  <= 1'b1;
                                tries <= 24'd12;   // 96 Takte, mehr als noetig
                                seq     <= 4'd0;
                                log_on  <= 1'b1;
                                buf_wa  <= 9'd0;
                                buf_ra  <= 9'd0;
                                st      <= S_PWRUP;
                            end
                      8'd2: begin                 // Block lesen
                                log_on  <= 1'b0;   // Puffer gehoert den Daten
                                dbg_tok <= 8'hFF;
                                dbg_cnt <= 10'd0;
                                error   <= 1'b0;
                                sd_cs_n <= 1'b0;
                                seq     <= 4'd8;
                                cbyte   <= 3'd0;
                                st      <= S_GAP;
                            end
                      8'd8: begin               // Block schreiben
                                log_on  <= 1'b0;
                                error   <= 1'b0;
                                sd_cs_n <= 1'b0;
                                seq     <= 4'd9;
                                cbyte   <= 3'd0;
                                st      <= S_GAP;
                            end
                      8'd3: begin               // Dauertakt
                                error    <= 1'b0;
                                miso_low <= 1'b0;
                                div      <= DIV_SLOW[7:0];
                                sd_cs_n  <= 1'b0;
                                st       <= S_CLKTEST;
                            end
                      8'd7: begin               // Block lesen, alles mitschreiben
                                error   <= 1'b0;
                                log_on  <= 1'b1;
                                buf_wa  <= 9'd0;
                                buf_ra  <= 9'd0;
                                dbg_tok <= 8'hFF;
                                dbg_cnt <= 10'd0;
                                sd_cs_n <= 1'b0;
                                seq     <= 4'd8;
                                cbyte   <= 3'd0;
                                st      <= S_GAP;
                            end
                      8'd6: begin               // Zaehlmuster
                                fill_mode <= 1'b1;
                                buf_wa    <= 9'd0;
                                buf_ra    <= 9'd0;
                                log_on    <= 1'b0;
                                st        <= S_FILL;
                            end
                      8'd4: div <= DIV_FAST[7:0];   // schneller Takt
                      8'd5: div <= DIV_SLOW[7:0];   // langsamer Takt
                      8'd0: begin               // anhalten
                                sd_cs_n <= 1'b1;
                                st      <= S_IDLE;
                            end
                      default: ;
                      endcase
                3'd2: lba[7:0]   <= reg_di;
                3'd3: lba[15:8]  <= reg_di;
                3'd4: lba[23:16] <= reg_di;
                3'd5: lba[31:24] <= reg_di;
                3'd6: buf_ra     <= buf_ra + 9'd1;   // Puffer fuellen
                3'd7: buf_ra     <= 9'd0;
                default: ;
                endcase
            end

            // WANN DER ZEIGER WEITERRUECKEN DARF
            //
            // Die beiden CPUs holen den Lesewert zu verschiedenen Zeiten ab:
            //
            //   Soft-Core      noch im Takt des Zugriffs
            //   externer 6502  an der fallenden Phi2-Flanke, fuenf Takte
            //                  spaeter
            //
            // Zwei fruehere Staende sind daran gescheitert. Der erste rueckte
            // einen Takt nach dem Zugriff weiter - beim externen Chip war das
            // zu frueh. Der zweite hielt das Byte beim Zugriff fest - beim
            // Soft-Core war das zu spaet, er bekam das vorige.
            //
            // Deshalb liegt das aktuelle Byte an, und der Zeiger rueckt erst
            // acht Takte nach dem Zugriff weiter. Bis dahin haben beide CPUs
            // abgeholt; der naechste Zugriff kommt fruehestens nach einem
            // ganzen CPU-Takt, also nach vierzehn.
            if (reg_sel && !reg_we && reg_a == 3'd6) adv_cnt <= 4'd8;
            else if (adv_cnt != 4'd0) begin
                adv_cnt <= adv_cnt - 4'd1;
                if (adv_cnt == 4'd1) buf_ra <= buf_ra + 9'd1;
            end

            if (reg_sel && !reg_we && reg_a == 3'd7) buf_ra <= 9'd0;
        end
    end

    // -- Lesewert -------------------------------------------------------------
    wire sd_busy = (st != S_IDLE);

    always @(*) begin
        case (reg_a)
            3'd0:    reg_do = {sd_busy, 4'b0, ccs, error, ready};
            // Zur Fehlersuche: bei welchem Kommando es haengenblieb und
            // was die Karte zuletzt geantwortet hat. $FF bedeutet, dass
            // ueberhaupt nichts kam - dann liegt es an der Verdrahtung
            // oder die Karte bekommt keinen Strom.
            3'd1:    reg_do = {4'b0, seq};
            3'd2:    reg_do = r1;
            3'd3:    reg_do = {6'b0, miso_low, sd_miso};
            3'd4:    reg_do = dbg_tok;
            3'd5:    reg_do = dbg_cnt[9:2];
            3'd6:    reg_do = buf_q;
            default: reg_do = 8'h00;
        endcase
    end

endmodule

`default_nettype wire
