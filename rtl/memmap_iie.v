`timescale 1ns/1ps
`default_nettype none
// ---------------------------------------------------------------------------
// Speicherplan des Apple IIe
//
// Der IIe hat zwei Baenke zu 64 KB: die Hauptbank und die Zusatzbank. Welche
// gemeint ist, entscheiden Schalter - und zwar fuer Lesen und Schreiben
// getrennt. Das ist der Kern der Sache und der Grund, warum dieser Baustein
// so viel groesser ist als der des II+.
//
// DIE SCHALTER
//
//   RAMRD     $C002 aus / $C003 an    lesen aus der Zusatzbank
//   RAMWRT    $C004 aus / $C005 an    schreiben in die Zusatzbank
//   ALTZP     $C008 aus / $C009 an    Nullseite, Stapel und Language Card
//                                     aus der Zusatzbank
//   80STORE   $C000 aus / $C001 an    Textseite folgt PAGE2 statt RAMRD
//   INTCXROM  $C006 aus / $C007 an    $C100-$CFFF aus dem eigenen ROM
//   SLOTC3ROM $C00A aus / $C00B an    $C300 von der Karte statt aus dem ROM
//   80COL     $C00C aus / $C00D an    achtzig Zeichen
//   ALTCHARSET $C00E aus / $C00F an   zweiter Zeichensatz mit MouseText
//   DHIRES    $C05E an / $C05F aus    doppelte Aufloesung
//
// 80STORE IST DIE AUSNAHME
//
// Ist er an, richtet sich die Textseite $0400-$07FF nicht nach RAMRD und
// RAMWRT, sondern nach PAGE2: aus ist Hauptbank, an ist Zusatzbank. Bei
// eingeschaltetem HIRES gilt dasselbe fuer $2000-$3FFF. So kann ein
// Programm in achtzig Zeichen schreiben, ohne staendig RAMRD und RAMWRT
// umzulegen.
//
// ZURUECKLESEN
//
// Jeder Schalter laesst sich bei $C011-$C01F abfragen; das Ergebnis steht
// in Bit 7. Ohne das koennte Software ihren Zustand nicht feststellen -
// der IIe war die erste Maschine der Reihe, die das konnte.
// ---------------------------------------------------------------------------

module memmap_iie #(
    parameter CD_FILE  = "rom_cd.hex",     // $C100-$CFFF, 8 KB
    parameter EF_FILE  = "rom_ef.hex",     // $D000-$FFFF, 8 KB
    parameter MB_DA    = 1,                // Mockingboard in Steckplatz 4
    parameter S5_FILE  = "rom_c500.hex",   // Festplatte, 256 Byte
    parameter S6_FILE  = "rom_c600.hex",   // Disk II, 256 Byte + Erweiterung
    parameter S7_FILE  = "rom_c700.hex"    // Menuekarte
) (
    input  wire        clk,
    input  wire        rst_n,

    // -- Prozessor ----------------------------------------------------------
    input  wire [15:0] c_addr,
    input  wire        c_we,
    input  wire [7:0]  c_din,
    output wire [7:0]  c_dout,
    input  wire        c_access,          // ein Buszyklus laeuft
    input  wire [3:0]  phase,

    // -- Anzeige: liest selbst, zwei Bytes je Zeichenstelle ------------------
    input  wire [15:0] v_addr,
    output wire [7:0]  v_main,            // Hauptbank
    output wire [7:0]  v_aux,             // Zusatzbank

    // -- Ein- und Ausgabe ---------------------------------------------------
    output wire        io_sel,            // $C000-$C0FF
    input  wire [7:0]  io_dout,
    input  wire        v_blank,           // Bildruecklauf laeuft gerade
    input  wire [7:0]  mb_dout,           // Mockingboard in Steckplatz 4
    output wire        s6_reg,            // $C0E0-$C0EF
    output wire        s7_reg,            // $C0F0-$C0FF

    // -- Zustand fuer die Anzeige -------------------------------------------
    output reg         sw_80col,
    output reg         sw_altchar,
    output reg         sw_80store,
    output reg         sw_dhires,
    output reg         sw_page2,
    output reg         sw_text,
    output reg         sw_mixed,
    output reg         sw_hires,

    // -- Tastatur -----------------------------------------------------------
    input  wire [7:0]  kbd_data,          // Bit 7 = Taste liegt an
    input  wire        kbd_akd            // irgendeine Taste gedrueckt
);

    // -- Schalter -----------------------------------------------------------
    reg sw_ramrd, sw_ramwrt, sw_altzp, sw_intcxrom, sw_slotc3rom;

    // Language Card wie beim II+, aber die Bank kann in der Zusatzbank liegen
    reg       lc_read;        // $D000-$FFFF liest RAM statt ROM
    reg       lc_wren;        // Schreiben freigegeben
    reg [1:0] lc_pre;         // zwei Lesezugriffe hintereinander
    reg       lc_bank1;       // erste oder zweite Bank bei $D000

    wire in_io   = (c_addr[15:8] == 8'hC0);
    wire io_acc  = c_access & in_io;

    assign io_sel = in_io;
    assign s6_reg = io_acc & (c_addr[7:4] == 4'hE);
    assign s7_reg = io_acc & (c_addr[7:4] == 4'hF);

    // -- Schalter setzen ----------------------------------------------------
    always @(posedge clk) begin
        if (!rst_n) begin
            sw_80store <= 1'b0; sw_ramrd  <= 1'b0; sw_ramwrt <= 1'b0;
            sw_intcxrom<= 1'b0; sw_altzp  <= 1'b0; sw_slotc3rom <= 1'b0;
            sw_80col   <= 1'b0; sw_altchar<= 1'b0; sw_dhires <= 1'b0;
            sw_text    <= 1'b1; sw_mixed  <= 1'b0; sw_page2  <= 1'b0;
            sw_hires   <= 1'b0;
        end else if (io_acc) begin
            // $C000-$C00F: nur beim Schreiben. Beim Lesen liegt dort die
            // Tastatur - ein Lesezugriff darf die Schalter nicht umlegen.
            if (c_addr[7:4] == 4'h0 && c_we)
                case (c_addr[3:1])
                    3'd0: sw_80store   <= c_addr[0];
                    3'd1: sw_ramrd     <= c_addr[0];
                    3'd2: sw_ramwrt    <= c_addr[0];
                    3'd3: sw_intcxrom  <= c_addr[0];
                    3'd4: sw_altzp     <= c_addr[0];
                    3'd5: sw_slotc3rom <= c_addr[0];
                    3'd6: sw_80col     <= c_addr[0];
                    3'd7: sw_altchar   <= c_addr[0];
                endcase

            // $C050-$C05F: Bildschirmschalter, bei Lesen wie bei Schreiben
            if (c_addr[7:4] == 4'h5)
                case (c_addr[3:0])
                    4'h0: sw_text  <= 1'b0;   4'h1: sw_text  <= 1'b1;
                    4'h2: sw_mixed <= 1'b0;   4'h3: sw_mixed <= 1'b1;
                    4'h4: sw_page2 <= 1'b0;   4'h5: sw_page2 <= 1'b1;
                    4'h6: sw_hires <= 1'b0;   4'h7: sw_hires <= 1'b1;
                    4'hE: sw_dhires<= 1'b1;   4'hF: sw_dhires<= 1'b0;
                    default: ;
                endcase
        end
    end

    // -- Language Card ------------------------------------------------------
    // Unveraendert vom II+: Schreiben erst nach zwei aufeinanderfolgenden
    // Lesezugriffen, beim Reset immer ROM.
    wire lc_sel = io_acc & (c_addr[7:4] == 4'h8);

    always @(posedge clk) begin
        if (!rst_n) begin
            lc_read <= 1'b0; lc_wren <= 1'b0; lc_pre <= 2'd0; lc_bank1 <= 1'b0;
        end else if (lc_sel) begin
            lc_bank1 <= ~c_addr[3];
            lc_read  <= (c_addr[1:0] == 2'b11) | (c_addr[1:0] == 2'b00);
            if (c_we) begin
                lc_pre  <= 2'd0;
                lc_wren <= 1'b0;
            end else if (c_addr[0]) begin
                if (lc_pre == 2'd1) lc_wren <= 1'b1;
                else                lc_pre  <= 2'd1;
            end else begin
                lc_pre  <= 2'd0;
                lc_wren <= 1'b0;
            end
        end
    end

    // -- Welche Bank? -------------------------------------------------------
    //
    // Erst die Ausnahme 80STORE, dann die allgemeine Regel.
    wire txt_page  = (c_addr[15:10] == 6'b0000_01);              // $0400-$07FF
    wire hgr_page  = (c_addr[15:13] == 3'b001);                  // $2000-$3FFF
    wire store_txt = sw_80store & txt_page;
    wire store_hgr = sw_80store & sw_hires & hgr_page;
    wire zp_stack  = (c_addr[15:9] == 7'b0000_000);              // $0000-$01FF
    wire lc_area   = (c_addr[15:12] >= 4'hD);                    // $D000-$FFFF

    wire aux_rd = zp_stack            ? sw_altzp   :
                  (store_txt|store_hgr) ? sw_page2 :
                  lc_area             ? sw_altzp   : sw_ramrd;

    wire aux_wr = zp_stack            ? sw_altzp   :
                  (store_txt|store_hgr) ? sw_page2 :
                  lc_area             ? sw_altzp   : sw_ramwrt;

    // -- Was liegt bei dieser Adresse? --------------------------------------
    wire in_c1c7 = (c_addr[15:12] == 4'hC) & (c_addr[11:8] >= 4'h1)
                                           & (c_addr[11:8] <= 4'h7);
    wire in_c3   = (c_addr[15:8] == 8'hC3);
    wire in_c8   = (c_addr[15:11] == 5'b1100_1);                 // $C800-$CFFF

    // Karte oder eigenes ROM? INTCXROM zieht alles nach innen; ohne ihn
    // melden sich die Karten, ausser bei $C300 - dort entscheidet SLOTC3ROM.
    wire int_c3  = in_c3 & ~sw_slotc3rom;
    wire int_cx  = in_c1c7 & (sw_intcxrom | int_c3);
    wire slot_cx = in_c1c7 & ~int_cx;
    // Steckplatz 4: die Mockingboard. Sie hat kein ROM - dort liegen ihre
    // beiden 6522 unmittelbar.
    wire slot4   = slot_cx & (c_addr[11:8] == 4'h4);
    wire slot5   = slot_cx & (c_addr[11:8] == 4'h5);
    wire slot6   = slot_cx & (c_addr[11:8] == 4'h6);
    wire slot7   = slot_cx & (c_addr[11:8] == 4'h7);

    // Erweiterungs-ROM: wer sich zuletzt gemeldet hat, bleibt eingeblendet
    reg [1:0] exp;
    reg       cfff_d;
    wire      at_cfff = (c_addr == 16'hCFFF);
    always @(posedge clk) begin
        if (!rst_n) begin
            exp <= 2'd0; cfff_d <= 1'b0;
        end else if (c_access) begin
            cfff_d <= at_cfff;
            // Auch das eigene ROM meldet sich an: Die 80-Zeichen-Karte des
            // IIe liegt bei $C300, ihr Programm aber im Erweiterungsbereich
            // $C800. Ohne diese Zeile faende sie dort nichts.
            if (int_cx)                      exp <= 2'd3;
            else if (slot6)                  exp <= 2'd1;
            else if (slot7)                  exp <= 2'd2;
            else if (cfff_d && !at_cfff)     exp <= 2'd0;
        end
    end

    // Die Festplattenkarte kommt mit ihren 256 Byte aus und meldet sich
    // deshalb gar nicht erst fuer den Erweiterungsbereich an. So bleibt
    // dieser frei fuer Menue und Diskettenkarte.
    wire s4_area = slot4 & MB_DA;
    wire s5_area = slot5;
    wire s6_area = slot6 | (in_c8 & (exp == 2'd1));
    wire s7_area = slot7 | (in_c8 & (exp == 2'd2));
    wire int_area = int_cx | (in_c8 & (exp == 2'd3));

    wire rom_area = lc_area & ~lc_read;      // Festwertspeicher statt Language Card
    wire d_area   = (c_addr[15:12] == 4'hD); // kommt aus dem CD-ROM
    wire ram_area = ~in_io & ~in_c1c7 & ~in_c8 & (~lc_area | lc_read);

    // -- Die beiden Baenke --------------------------------------------------
    //
    // Je 64 KB. Der Bereich $D000-$FFFF liegt darin doppelt: die zweite Bank
    // der Language Card wird nach $C000-$CFFF gespiegelt, der dort im RAM
    // ohnehin nicht erreichbar ist.
    wire [15:0] ram_a = (lc_area & lc_bank1 & (c_addr[15:12] == 4'hD))
                        ? {4'hC, c_addr[11:0]}       // zweite Bank bei $D000
                        : c_addr;

    // -- SCHREIBEN UND LESEN SIND GETRENNT ZU ENTSCHEIDEN --------------------
    //
    // Frueher hing das Schreiben an ram_area, und das verlangt im Bereich
    // der Language Card, dass sie auch zum LESEN auf RAM steht. Genau das
    // ist beim Kopieren des ROMs dorthin aber nicht der Fall: $C081 heisst
    // "aus dem ROM lesen, ins RAM schreiben". Solche Schreibzugriffe gingen
    // bei uns ins Leere.
    //
    // Danach lief das Programm in eine leere Language Card - lauter Nullen,
    // und ein Nullbyte ist BRK. Das hat ProDOS 2.4 und Total Replay zu
    // Fall gebracht.
    //
    // Geschrieben wird jetzt ueberall dort, wo kein Register und kein
    // Steckplatz liegt; im Bereich der Language Card zusaetzlich nur,
    // wenn das Schreiben freigegeben ist.
    wire ram_wr_area = ~in_io & ~in_c1c7 & ~in_c8;
    wire ram_we  = c_access & c_we & ram_wr_area & (~lc_area | lc_wren);

    reg [7:0] ram_main [0:65535];
    reg [7:0] ram_aux  [0:65535];
    integer i;
    // Festplattenkarte, 256 Byte. Die Deklaration MUSS vor dem Laden
    // stehen - Vivado nimmt die umgekehrte Reihenfolge zwar hin, legt dabei
    // aber stillschweigend etwas anderes an.
    reg [7:0] s5rom [0:255];

    initial begin
        for (i = 0; i < 65536; i = i + 1) begin
            ram_main[i] = 8'h00;
            ram_aux[i]  = 8'h00;
        end
    end

    reg [7:0] main_q, aux_q;
    reg [7:0] vmain_q, vaux_q;

    // Zwei Tore je Bank: eines fuer den Prozessor, eines fuer die Anzeige.
    // -- Kaltstart erzwingen --------------------------------------------------
    //
    // Das Autostart-ROM unterscheidet Kalt- und Warmstart an $03F4: Stimmt
    // es mit $03F3 XOR $A5 ueberein, war die Maschine schon an, und es
    // springt ueber den Reset-Vektor - beim IIe fuehrt der ins BASIC. Sonst
    // sucht das ROM nach einer startfaehigen Karte und findet unser Menue.
    //
    // Beim Hardware-Reset, also nach BTN0 oder beim Wechsel der CPU, wird
    // $03F4 deshalb geloescht. Ctrl+Reset bleibt dagegen der Warmstart, wie
    // beim Original. Ein einziger Takt mit gezogenem Reset genuegt.
    //
    // Geschrieben wird in die Hauptbank: Beim Kaltstart steht ALTZP auf
    // null, das ROM liest also dort.
    wire        kalt   = ~rst_n;
    wire        m_we   = kalt | (ram_we && !aux_wr);
    wire [15:0] m_addr = kalt ? 16'h03F4 : ram_a;
    wire [7:0]  m_data = kalt ? 8'h00    : c_din;

    always @(posedge clk) begin
        if (m_we) ram_main[m_addr] <= m_data;
        // GELESEN WIRD AN DERSELBEN ADRESSE, AN DER GESCHRIEBEN WIRD
        //
        // Sonst braeuchte der Block drei Zugaenge - schreiben bei m_addr,
        // lesen bei ram_a, lesen fuers Bild bei v_addr - und Vivado legt
        // ihn doppelt an. Das sprengte den Blockspeicher (129 von 100).
        //
        // Im Betrieb sind m_addr und ram_a ohnehin dieselbe Adresse; sie
        // unterscheiden sich nur in dem einen Takt, in dem der Reset die
        // Warmstart-Kennung loescht. Was dabei gelesen wird, sieht niemand,
        // weil die CPU in diesem Takt still steht.
        main_q  <= ram_main[m_addr];
        vmain_q <= ram_main[v_addr];
    end
    always @(posedge clk) begin
        if (ram_we && aux_wr) ram_aux[ram_a] <= c_din;
        aux_q  <= ram_aux[ram_a];
        vaux_q <= ram_aux[v_addr];
    end

    assign v_main = vmain_q;
    assign v_aux  = vaux_q;

    // -- Festwertspeicher ---------------------------------------------------
    reg [7:0] rom_ef [0:8191];
    reg [7:0] rom_cd [0:8191];
    (* rom_style = "distributed" *)
    reg [7:0] card6  [0:2303];
    reg [7:0] card7  [0:8447];
    initial begin
        $readmemh(EF_FILE, rom_ef);
        $readmemh(CD_FILE, rom_cd);
        $readmemh(S5_FILE, s5rom);
        $readmemh(S6_FILE, card6);
        $readmemh(S7_FILE, card7);
    end

    // Die beiden ROMs teilen sich den Bereich nach ihrer Beschriftung:
    //   CD-ROM  $C000-$DFFF   Steckplatzbereich, eigene Karten, Applesoft
    //   EF-ROM  $E000-$FFFF   Applesoft und Monitor
    // Bit 12 der Adresse trennt $Cxxx von $Dxxx und ist zugleich das
    // oberste Adressbit im CD-ROM.
    reg [7:0] ef_q, cd_q, c5_q, c6_q, c7_q;
    always @(posedge clk) ef_q <= rom_ef[c_addr[12:0]];
    always @(posedge clk) cd_q <= rom_cd[c_addr[12:0]];

    wire [11:0] c6_a = slot6 ? {4'd0, c_addr[7:0]}
                             : (12'd256 + {1'b0, c_addr[10:0]});
    always @(posedge clk) c6_q <= card6[c6_a];

    reg [1:0] c7_bank;
    always @(posedge clk)
        if (!rst_n)                                            c7_bank <= 2'd0;
        else if (io_acc && c_we && c_addr[7:0] == 8'hF8)        c7_bank <= c_din[1:0];
    wire [13:0] c7_a = slot7 ? {6'd0, c_addr[7:0]}
                             : (14'd256 + {1'b0, c7_bank, c_addr[10:0]});
    always @(posedge clk) c7_q <= card7[c7_a];

    // -- Zurueckgelesene Schalter -------------------------------------------
    //
    // Bit 7 traegt die Antwort. Die uebrigen Bits liefert im echten Geraet
    // der Bus; null ist dafuer gut genug.
    reg [7:0] rd_sw;
    always @* begin
        case (c_addr[3:0])
            4'h1: rd_sw = {lc_bank1,     7'd0};   // $C011 Bank der Language Card
            4'h2: rd_sw = {lc_read,      7'd0};   // $C012 liest sie RAM?
            4'h3: rd_sw = {sw_ramrd,     7'd0};
            4'h4: rd_sw = {sw_ramwrt,    7'd0};
            4'h5: rd_sw = {sw_intcxrom,  7'd0};
            4'h6: rd_sw = {sw_altzp,     7'd0};
            4'h7: rd_sw = {sw_slotc3rom, 7'd0};
            4'h8: rd_sw = {sw_80store,   7'd0};
            // $C019 meldet den Bildruecklauf UMGEKEHRT: Bit 7 ist gesetzt,
            // solange Bild geschrieben wird, und faellt waehrend des
            // Ruecklaufs. Programme warten auf diesen Wechsel, um ohne
            // Flimmern zu zeichnen. Vorher stand hier fest null - fuer die
            // Software sah es aus wie ein Ruecklauf ohne Ende.
            4'h9: rd_sw = {~v_blank,     7'd0};
            4'hA: rd_sw = {sw_text,      7'd0};
            4'hB: rd_sw = {sw_mixed,     7'd0};
            4'hC: rd_sw = {sw_page2,     7'd0};
            4'hD: rd_sw = {sw_hires,     7'd0};
            4'hE: rd_sw = {sw_altchar,   7'd0};
            4'hF: rd_sw = {sw_80col,     7'd0};
            default: rd_sw = {kbd_akd, kbd_data[6:0]};   // $C010
        endcase
    end

    // -- Was der Prozessor zurueckbekommt -----------------------------------
    reg rom_d, ram_d, io_d, s4_d, s5_d, s6_d, s7_d, int_d, aux_d, sw_d, dcd_d;
    always @(posedge clk) begin
        rom_d <= rom_area;
        dcd_d <= d_area;
        ram_d <= ram_area;
        io_d  <= in_io & (c_addr[7:4] != 4'h1);
        sw_d  <= in_io & (c_addr[7:4] == 4'h1);
        s4_d  <= s4_area;
        s5_d  <= s5_area;
        c5_q  <= s5rom[c_addr[7:0]];
        s6_d  <= s6_area;
        s7_d  <= s7_area;
        int_d <= int_area;
        aux_d <= aux_rd;
    end
    reg [7:0] rd_sw_d;
    always @(posedge clk) rd_sw_d <= rd_sw;

    assign c_dout = rom_d ? (dcd_d ? cd_q : ef_q)
                  : sw_d  ? rd_sw_d
                  : io_d  ? io_dout
                  : s4_d  ? mb_dout
                  : s5_d  ? c5_q
                  : s6_d  ? c6_q
                  : s7_d  ? c7_q
                  : int_d ? cd_q
                  : ram_d ? (aux_d ? aux_q : main_q)
                  : 8'hFF;

endmodule
`default_nettype wire
