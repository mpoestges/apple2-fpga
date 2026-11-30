`timescale 1ns/1ps
`default_nettype none
// ---------------------------------------------------------------------------
// Apple IIe - Kern
//
// Prozessor, Speicherwerk, Tastatur und das Textbild. Laufwerke, SD-Karte
// und die Ausgabe auf VGA kommen im Oberteil dazu.
//
// UNTERSCHIEDE ZUM II+, DIE HIER SICHTBAR WERDEN
//
// Der Zeichengenerator ist ein anderer: 512 Zeichen statt 64, sieben Punkte
// breit statt fuenf. Die oberen 256 sind der zweite Satz mit MouseText, den
// ALTCHARSET einblendet.
//
// Blinken und Inversdarstellung entscheidet beim IIe nicht mehr allein der
// Zeichencode: Bei eingeschaltetem ALTCHARSET gibt es kein Blinken mehr,
// dort liegen stattdessen die Kleinbuchstaben und MouseText.
// ---------------------------------------------------------------------------

module apple2e_core #(
    // Zum Eingrenzen: Auf null gesetzt meldet sich in Steckplatz 4 nichts,
    // und es gehen keine Unterbrechungen an die CPU. Damit laesst sich
    // pruefen, ob ein Programm ueber die Soundkarte stolpert.
    parameter MOCKINGBOARD = 1,
    parameter CHAR_FILE = "chargen_iie.hex",
    parameter CD_FILE   = "rom_cd.hex",
    parameter EF_FILE   = "rom_ef.hex",
    parameter S6_FILE   = "rom_c600.hex",
    parameter S7_FILE   = "rom_c700.hex"
) (
    input  wire       clk,            // 14,31818 MHz
    input  wire       rst_n,
    input  wire       cpu_reset,      // Ctrl+Reset

    // -- Chip an der Fassung --------------------------------------------------
    //
    // use_ext = 0: der Kern im FPGA arbeitet.
    // use_ext = 1: der W65C02S im Sockel uebernimmt; das FPGA liefert ihm
    //              Takt, Reset und die Lesedaten.
    input  wire        use_ext,
    input  wire [15:0] ext_ab,
    input  wire        ext_rwb,        // low = schreiben
    input  wire [7:0]  ext_db_i,
    output wire [7:0]  ext_db_o,
    output wire        ext_db_oe,
    output wire        ext_phi0,       // Takt zum Chip
    output wire        ext_resb,       // Reset zum Chip, low aktiv
    input  wire        ext_fellback,   // der Chip hat nicht geantwortet
    output wire        ext_irq,        // Unterbrechung zum Chip, low aktiv

    // -- Tastatur -----------------------------------------------------------
    input  wire [7:0] kbd_data,       // Bit 7: eine Taste liegt an
    input  wire       kbd_akd,
    output wire       kbd_clear,      // $C010 gelesen

    // -- Ein- und Ausgabe der Steckplaetze -----------------------------------
    output wire        io_sel,
    output wire [15:0] bus_a,
    output wire        bus_we,
    output wire [7:0]  bus_do,
    input  wire [7:0]  io_dout,        // Tastatur bei $C000-$C00F
    input  wire [7:0]  gp_dout,        // Game Port
    input  wire        gp_sel,
    output wire        io_access,

    // -- SD-Karte -------------------------------------------------------------
    output wire        sd_sck,
    output wire        sd_mosi,
    input  wire        sd_miso,
    output wire        sd_cs_n,

    // -- SRAM fuer die Spuren -------------------------------------------------
    output wire [18:0] mem_a,
    input  wire [7:0]  mem_di,
    output wire [7:0]  mem_do,
    output wire        mem_oe_d,
    output wire        mem_ce_n,
    output wire        mem_oe_n,
    output wire        mem_we_n,

    // -- Disketten tauschen ---------------------------------------------------
    input  wire        disk_swap,
    output wire        swapped,
    output wire        ton,            // Lautsprecher

    // -- Bild ---------------------------------------------------------------
    output wire       pixel,          // Bildpunkt mit Austastung
    output wire       hsync_n,        // zusammengesetzter Synchronimpuls
    output wire       vsync_n,
    output wire       blank,
    output wire       dot_ce,
    output wire [3:0] phase,

    // -- Abgriff fuer den VGA-Bildspeicher -----------------------------------
    output wire       vid_char_ce,
    output wire [6:0] vid_char_x,
    output wire [2:0] vid_raster_y,
    output wire [4:0] vid_char_row,
    output wire       vid_visible,
    output wire       vid_pixel,
    output wire       vid_palette,
    output wire       vid_hires,
    output wire       vid_lores,
    output wire [4:0] vid_lorescol,
    output wire       vid_80col,        // achtzig Zeichen aktiv
    output wire       vid_dot80,        // dort kommt je Takt ein Punkt
    output wire       vid_dhires        // Double-HiRes aktiv
);

    // -- Takte ---------------------------------------------------------------
    wire char_ce, phi0;
    wire [3:0] phase_i;
    wire [6:0] char_x, cx_n;
    wire [2:0] raster_y, ry_n;
    wire [4:0] char_row, cr_n;
    wire [8:0] line_y, ly_n;
    clockgen u_clk (
        .clk(clk), .rst_n(rst_n),
        .dot_ce(dot_ce), .char_ce(char_ce), .phi0(phi0), .phase(phase_i),
        .char_x(char_x), .raster_y(raster_y),
        .char_row(char_row), .line_y(line_y),
        .char_x_next(cx_n), .raster_y_next(ry_n),
        .char_row_next(cr_n), .line_y_next(ly_n),
        .eol(), .eof()
    );
    assign phase = phase_i;

    // -- Prozessor -----------------------------------------------------------
    wire [15:0] cpu_ab;
    wire [7:0]  cpu_do, cpu_di;
    wire        cpu_we;
    wire        cpu_ce = (phase_i == 4'd9);      // ein Zugriff je Buszyklus

    // Adresse, Daten und Schreibsignal werden im Freigabetakt festgehalten.
    // Der Kern erwartet die Daten einen Zyklus nach der Adresse - mit diesen
    // Registern ergibt sich das von selbst: die in Zyklus k gebildete
    // Adresse wird waehrend k+1 gelesen, die Daten stehen zum Freigabetakt
    // von k+1 bereit.
    reg [15:0] ab_q;
    reg [7:0]  do_q;
    reg        we_q;
    always @(posedge clk) begin
        if (!rst_n) begin
            ab_q <= 16'hFFFC;
            do_q <= 8'h00;
            we_q <= 1'b0;
        end else if (cpu_ce) begin
            ab_q <= cpu_ab;
            do_q <= cpu_do;
            we_q <= cpu_we;
        end
    end

    // Reset wird ueber mehrere Buszyklen gehalten, sonst sieht der Kern ihn
    // nicht: er laeuft nur im Freigabetakt.
    reg [3:0] rst_cnt;
    reg       cpu_rst;
    always @(posedge clk) begin
        if (!rst_n) begin
            rst_cnt <= 4'd0;
            cpu_rst <= 1'b1;
        end else if (cpu_reset) begin
            rst_cnt <= 4'd0;
            cpu_rst <= 1'b1;
        end else if (cpu_ce) begin
            if (rst_cnt == 4'd8) cpu_rst <= 1'b0;
            else                 rst_cnt <= rst_cnt + 4'd1;
        end
    end

    cpu u_cpu (
        .clk(clk), .reset(cpu_rst),
        .AB(cpu_ab), .DI(cpu_di), .DO(cpu_do), .WE(cpu_we),
        // Die Mockingboard taktet ihre Musik ueber Unterbrechungen -
        // ohne diese Leitung bliebe sie stumm.
        .IRQ(mb_irq & (MOCKINGBOARD != 0)), .NMI(1'b0), .RDY(cpu_ce)
    );

    // -- Der Chip an der Fassung ---------------------------------------------
    //
    // Er laeuft mit dem invertierten Phi0 und uebernimmt die Lesedaten an
    // der fallenden Flanke. Adresse und Richtung werden bei Phase 8
    // eingerastet, sobald sie gueltig sind - danach liegen sie den ganzen
    // Zyklus stabil an, so wie beim Kern im FPGA auch.
    // Der Chip erwartet die Unterbrechung UMGEKEHRT: null bedeutet
    // "bitte unterbrechen".
    assign ext_irq  = ~(mb_irq & (MOCKINGBOARD != 0));
    assign ext_phi0 = ~phi0;
    assign ext_resb = ~cpu_rst;

    reg [15:0] ext_ab_q;
    reg        ext_we_q;
    reg [7:0]  ext_do_q;
    always @(posedge clk) begin
        if (!rst_n) begin
            ext_ab_q <= 16'hFFFC;
            ext_we_q <= 1'b0;
            ext_do_q <= 8'h00;
        end else if (phase_i == 4'd8) begin
            ext_ab_q <= ext_ab;
            ext_we_q <= ~ext_rwb;
            ext_do_q <= ext_db_i;
        end
    end

    // Getrieben wird der Datenbus bis Phase 1 hinein - der Chip tastet die
    // Lesedaten an der fallenden Flanke ab, also zu Beginn von Phase 0.
    // Ein Fenster nur bis Phase 13 gaebe den Bus genau im Abtastmoment
    // frei; beim ROM faellt das kaum auf, bei einem Zugriff auf die
    // Register kippt es.
    wire ext_drive_win = (phase_i >= 4'd7) || (phase_i <= 4'd1);
    assign ext_db_o  = cpu_di;
    assign ext_db_oe = use_ext & ext_rwb & ext_drive_win;

    // -- Busquelle waehlen ----------------------------------------------------
    assign bus_a     = use_ext ? ext_ab_q : ab_q;
    assign bus_we    = use_ext ? ext_we_q : we_q;
    assign bus_do    = use_ext ? ext_do_q : do_q;
    assign io_access = io_sel & (use_ext ? (phase_i == 4'd9) : cpu_ce);

    // -- Videoadressen -------------------------------------------------------
    wire sw_page2, sw_text, sw_mixed, sw_hires, sw_80col, sw_altchar,
         sw_80store, sw_dhires;

    wire [15:0] txt_addr, hgr_addr;
    wire [7:0]  hr_line = {cr_n, ry_n};
    video_addr u_va (
        .char_row(cr_n), .char_x(cx_n),
        .page2(sw_page2 & ~sw_80store),   // bei 80STORE zeigt die Anzeige
        .addr(txt_addr)                   // immer Seite 1, die Bank entscheidet
    );
    hires_addr u_hgr (
        .line(hr_line), .col(cx_n),
        .page2(sw_page2 & ~sw_80store), .addr(hgr_addr)
    );

    // -- Modusauswahl ---------------------------------------------------------
    //
    // Wie beim II+: Im gemischten Modus sind die unteren vier Zeichenzeilen
    // immer Text, gleich welche Grafik laeuft. LoRes liest aus derselben
    // Seite wie der Text, nur wird das Byte anders gedeutet.
    wire text_rows = sw_mixed & (cr_n >= 5'd20);
    wire gfx_on    = ~sw_text & ~text_rows;
    wire hires_on  = gfx_on &  sw_hires;
    wire lores_on  = gfx_on & ~sw_hires;   // der Double-Schalter wirkt nur
                                           // zusammen mit HiRes

    // -- Double-HiRes ---------------------------------------------------------
    //
    // Die Neuerung des IIe: 560 Punkte breit, sechzehn Farben. Beide Baenke
    // werden zusammen gelesen - erst sieben Bit aus der Zusatzbank, dann
    // sieben aus der Hauptbank. Je VIER aufeinanderfolgende Punkte bilden
    // eine Farbe, und zwar dieselben sechzehn wie bei LoRes.
    //
    // Die Farbgruppen richten sich nach dem Zeilenanfang, nicht nach den
    // Bytegrenzen - deshalb faellt eine Gruppe oft ueber zwei Bytes.
    wire dhires_on = gfx_on & sw_hires & sw_dhires & sw_80col;
    wire in_text   = (cx_n < 7'd40) && (cr_n < 5'd24) && ~gfx_on;
    wire in_gfx    = (cx_n < 7'd40) && (cr_n < 5'd24);

    // Zeitbasis der Anzeige - die Deklaration muss VOR ihrer Verwendung
    // stehen, sonst legt Vivado stillschweigend ein neues Netz an.
    wire h_blank, v_blank, visible;

    // -- Speicherwerk ---------------------------------------------------------
    wire [7:0] v_main, v_aux;
    memmap_iie #(.MB_DA(MOCKINGBOARD),.CD_FILE(CD_FILE), .EF_FILE(EF_FILE),
                 .S6_FILE(S6_FILE), .S7_FILE(S7_FILE)) u_mem (
        .clk(clk), .rst_n(rst_n),
        .c_addr(bus_a), .c_we(bus_we), .c_din(bus_do), .c_dout(cpu_di),
        .c_access(use_ext ? (phase_i == 4'd9) : cpu_ce), .phase(phase_i),
        .v_addr((hires_on | dhires_on) ? hgr_addr : txt_addr),
        .v_main(v_main), .v_aux(v_aux),
        .io_sel(io_sel), .io_dout(io_alles), .v_blank(v_blank),
        .mb_dout(mb_do), .s6_reg(), .s7_reg(),
        .sw_80col(sw_80col), .sw_altchar(sw_altchar), .sw_80store(sw_80store),
        .sw_dhires(sw_dhires), .sw_page2(sw_page2), .sw_text(sw_text),
        .sw_mixed(sw_mixed), .sw_hires(sw_hires),
        .kbd_data(kbd_data), .kbd_akd(kbd_akd)
    );

    assign kbd_clear = io_access & (bus_a[7:0] == 8'h10);

    // -- Lage des Volumes auf der SD-Karte -----------------------------------
    //
    // Vier Byte bei $C0D8 bis $C0DB: der erste Sektor der Abbilddatei. Das
    // Menue traegt sie ein, die Festplattenkarte in Steckplatz 5 liest sie.
    // Sie ueberstehen einen Neustart der Maschine, damit ProDOS nach einem
    // Reset weiterarbeiten kann, ohne dass neu eingelegt werden muss.
    reg [7:0] hd_base [0:3];
    wire hd_sel = io_access & (bus_a[7:2] == 6'b110110);   // $C0D8..$C0DB
    always @(posedge clk)
        if (!rst_n) begin
            hd_base[0] <= 8'h00; hd_base[1] <= 8'h00;
            hd_base[2] <= 8'h00; hd_base[3] <= 8'h00;
        end else if (hd_sel && bus_we)
            hd_base[bus_a[1:0]] <= bus_do;

    wire piepser;
    speaker u_spk (
        .clk(clk), .rst_n(rst_n),
        .addr(bus_a), .access(io_access), .ton(piepser)
    );

    // -- Mockingboard in Steckplatz 4 ----------------------------------------
    //
    // Sie liegt im Bereich $C400 und nicht bei $C0x0 wie die uebrigen
    // Karten: Ihre beiden 6522 brauchen je sechzehn Adressen, und die
    // passen nicht in die sechzehn Stellen eines Steckplatzes im
    // Registerbereich.
    // -- Spurenschreiber ------------------------------------------------------
    wire [7:0] tr_do;
    wire       tr_sel = io_access & (bus_a[7:2] == 6'b110111);   // $C0DC..$C0DF
    tracer u_tr (
        .clk(clk), .rst_n(rst_n), .ce(cpu_ce),
        .bus_a(bus_a), .bus_d(bus_we ? bus_do : cpu_di), .bus_we(bus_we),
        .reg_a(bus_a[7:0]), .reg_sel(tr_sel), .reg_we(bus_we),
        .reg_di(bus_do), .reg_do(tr_do)
    );

    wire [7:0] mb_do;
    wire       mb_irq;
    wire       mb_sel = (bus_a[15:8] == 8'hC4) & (MOCKINGBOARD != 0);
    wire       mb_acc = mb_sel & (use_ext ? (phase_i == 4'd9) : cpu_ce);

    mockingboard u_mb (
        .clk(clk), .rst_n(rst_n), .ce(cpu_ce),
        .addr(bus_a[7:0]), .we(bus_we), .access(mb_acc), .din(bus_do),
        .dout(mb_do), .piepser(piepser), .ton(ton), .irq(mb_irq)
    );

    // -- SD-Karte, SRAM und Laufwerk ------------------------------------------
    //
    // Unveraendert vom II+ uebernommen: dieselben Register an denselben
    // Adressen, dieselbe Menuekarte in Steckplatz 7.
    //
    //   $C0D0-$C0D3  SRAM: Adresse und Daten
    //   $C0D4        Schreibschutz und Aenderungsmerker
    //   $C0D5/$C0D6  welche Spuren beschrieben wurden
    //   $C0E0-$C0EF  Disk II, Steckplatz 6
    //   $C0F0-$C0F7  SD-Karte, Steckplatz 7
    //   $C0F8        Bank der Menuekarte
    wire [7:0] sd_do, sr_do, dk_do;
    wire sd_sel = io_access & (bus_a[7:3] == 5'b11110);
    wire sr_sel = io_access & (bus_a[7:3] == 5'b11010);
    wire dk_sel = io_access & (bus_a[7:4] == 4'hE);

    sd_spi #(.CLK_HZ(14_318_180)) u_sd (
        .clk(clk), .rst_n(rst_n),
        .reg_a(bus_a[2:0]), .reg_sel(sd_sel), .reg_we(bus_we),
        .reg_di(bus_do), .reg_do(sd_do),
        .sd_sck(sd_sck), .sd_mosi(sd_mosi), .sd_miso(sd_miso), .sd_cs_n(sd_cs_n)
    );

    wire        dk_req, dk_ack, dk_we;
    wire [18:0] dk_addr;
    wire [7:0]  dk_data, dk_wdata;

    sram_ctrl u_sram (
        .clk(clk), .rst_n(rst_n),
        .reg_a(bus_a[2:0]), .reg_sel(sr_sel), .reg_we(bus_we),
        .reg_di(bus_do), .reg_do(sr_do),
        .dsk_req(dk_req), .dsk_we(dk_we), .dsk_wdata(dk_wdata),
        .dsk_addr(dk_addr), .dsk_data(dk_data), .dsk_ack(dk_ack),
        .mem_a(mem_a), .mem_di(mem_di), .mem_do(mem_do), .mem_oe_d(mem_oe_d),
        .mem_ce_n(mem_ce_n), .mem_oe_n(mem_oe_n), .mem_we_n(mem_we_n)
    );

    reg  [1:0] dk_wprot;
    reg  [2:0] dk_tsel;
    reg        dk_hsel;
    wire [1:0] dk_dirty;
    wire [63:0] dk_tdirty0, dk_tdirty1;
    wire dk_ctl   = io_access & (bus_a[7:0] == 8'hD4);
    wire dk_dclr1 = dk_ctl & bus_we & bus_do[0];
    wire [1:0] dk_dclr = {dk_dclr1 & dk_hsel, dk_dclr1 & ~dk_hsel};

    always @(posedge clk)
        if (!rst_n)              dk_wprot <= 2'b11;
        else if (dk_ctl && bus_we) dk_wprot[dk_hsel] <= bus_do[7];

    always @(posedge clk)
        if (!rst_n) begin
            dk_tsel <= 3'd0;
            dk_hsel <= 1'b0;
        end else if (io_access && bus_we && bus_a[7:0] == 8'hD5) begin
            dk_tsel <= bus_do[2:0];
            dk_hsel <= bus_do[3];
        end

    disk2 u_disk (
        .clk(clk), .rst_n(rst_n),
        .reg_a(bus_a[3:0]), .reg_sel(dk_sel), .reg_do(dk_do),
        .reg_we(bus_we), .reg_di(bus_do),
        .wprot(dk_wprot), .dirty(dk_dirty), .dirty_clr(dk_dclr),
        .tdirty0(dk_tdirty0), .tdirty1(dk_tdirty1),
        .swap_req(disk_swap), .swapped(swapped),
        .dsk_req(dk_req), .dsk_we(dk_we), .dsk_wdata(dk_wdata),
        .dsk_addr(dk_addr), .dsk_data(dk_data), .dsk_ack(dk_ack),
        .motor_on(), .qtrack()
    );

    wire [7:0] io_alles =
          // Belegung wie beim II+, damit die Menuekarte unveraendert laeuft:
          // Bit 7 Schreibschutz, Bit 6 Chip an der Fassung rechnet,
          // Bit 5 Rueckfall auf den Kern, Bit 1 Disketten getauscht,
          // Bit 0 es gibt etwas zu speichern.
          (bus_a[7:0] == 8'hD4)    ? {dk_wprot[dk_hsel], use_ext, ext_fellback,
                                      3'd0, swapped, dk_dirty[dk_hsel]}
        : (bus_a[7:2] == 6'b110111) ? tr_do                 // Spurenschreiber
        : (bus_a[7:2] == 6'b110110) ? hd_base[bus_a[1:0]]   // Lage des Volumes
        : (bus_a[7:0] == 8'hD6)    ? (dk_hsel ? dk_tdirty1[{dk_tsel, 3'b000} +: 8]
                                             : dk_tdirty0[{dk_tsel, 3'b000} +: 8])
        : (bus_a[7:4] == 4'hE)     ? dk_do
        : (bus_a[7:3] == 5'b11110) ? sd_do
        : (bus_a[7:3] == 5'b11010) ? sr_do
        : gp_sel                  ? gp_dout    // Knoepfe und Paddles
        :                           io_dout;   // sonst die Tastatur

    // -- Zeichengenerator -----------------------------------------------------
    //
    // 512 Zeichen zu acht Zeilen, sieben Punkte je Zeile, Bit 6 links.
    // Die obere Haelfte ist der zweite Satz; ALTCHARSET waehlt ihn.
    // In Logik statt Blockspeicher: die Tabelle ist klein, und im FPGA ist
    // der Blockspeicher der knappe Posten.
    (* rom_style = "distributed" *)
    reg [7:0] chrom [0:4095];
    initial $readmemh(CHAR_FILE, chrom);

    // Der Zeichensatz steht vollstaendig in den unteren zwei Kilobyte:
    // 256 Zeichen zu acht Zeilen, darunter Kleinbuchstaben und - beim
    // enhanced-ROM - MouseText auf den Plaetzen $40 bis $5F.
    //
    // ALTCHARSET schaltet NICHT auf eine andere Haelfte des ROMs um, wie
    // man vermuten koennte; es schaltet nur das Blinken ab. Genau daran
    // lagen die immer gleichen Zeichen auf dem Schirm: Mit gesetztem
    // ALTCHARSET griff die Anzeige in die obere Haelfte, und dort stehen
    // keine Zeichen.
    // Bei achtzig Zeichen traegt jede Zelle ZWEI Zeichen: links das aus der
    // Zusatzbank, rechts das aus der Hauptbank. Beide werden gleichzeitig
    // gelesen, deshalb genuegt ein zweiter Zugriff auf den Zeichensatz.
    wire [7:0] tchar = in_text ? v_main : 8'h00;
    wire [7:0] achar = in_text ? v_aux  : 8'h00;
    reg [7:0] cg_q, cg_aux;
    always @(posedge clk) cg_q   <= chrom[{1'b0, tchar, ry_n}];
    always @(posedge clk) cg_aux <= chrom[{1'b0, achar, ry_n}];

    // Zaehler innerhalb der Zeichenzelle, 0..13. Bei vierzig Zeichen dauert
    // ein Punkt zwei Takte, bei achtzig einen.
    // Der Speicher liefert waehrend einer Zelle bereits das Zeichen der
    // naechsten - deshalb wird das Zeichen der Hauptbank beim Zellenwechsel
    // festgehalten. Sonst zeigt die rechte Haelfte das uebernaechste
    // Zeichen, und bei Leerzeichen bleibt sie schlicht leer.
    reg [7:0] cg_main_l;
    always @(posedge clk) if (char_ce) cg_main_l <= cg_q;

    // Bei Double-HiRes dasselbe mit den rohen Bytes
    reg [7:0] dh_main_l;
    always @(posedge clk) if (char_ce) dh_main_l <= v_main;

    reg [3:0] cellcnt;
    always @(posedge clk)
        if (!rst_n)       cellcnt <= 4'd0;
        else if (char_ce) cellcnt <= 4'd0;
        else              cellcnt <= cellcnt + 4'd1;

    // Invers und Blinken
    //
    // Das Zeichen-ROM des IIe legt die normalen Zeichen invertiert ab - eine
    // Eins bedeutet dort Hintergrund. Die inversen Zeichen ($00-$3F) liegen
    // dagegen aufrecht. Die Hardware dreht deshalb grundsaetzlich um: aus
    // den normalen werden helle Zeichen auf dunklem Grund, aus den inversen
    // von selbst dunkle auf hellem.
    //
    // Umzuschalten bleibt nur das Blinken: $40-$7F wechseln zwischen beidem,
    // solange ALTCHARSET aus ist. Mit ALTCHARSET blinkt nichts mehr, dort
    // liegen Kleinbuchstaben und MouseText.
    // Der Zaehler laeuft mit dem Bildwechsel, nicht mit dem Takt: einmal je
    // Bild eins weiter, also etwa alle halbe Sekunde ein Wechsel.
    reg [4:0] blink_cnt;
    reg       vs_d;
    always @(posedge clk) begin
        vs_d <= vsync_n;
        if (!rst_n)                blink_cnt <= 5'd0;
        else if (vs_d & ~vsync_n)  blink_cnt <= blink_cnt + 1'b1;   // fallende Flanke
    end
    wire blink_on = blink_cnt[4];

    wire inv_flash = (tchar[7:6] == 2'b01) & ~sw_altchar & blink_on;
    wire inv_flasha= (achar[7:6] == 2'b01) & ~sw_altchar & blink_on;

    reg inv_d, inv_q, inva_d, inva_q;
    always @(posedge clk) begin
        inv_d  <= inv_flash;
        inva_d <= inv_flasha;
    end
    always @(posedge clk)
        if (!rst_n) begin
            inv_q  <= 1'b0;
            inva_q <= 1'b0;
        end else if (char_ce) begin
            inv_q  <= inv_d;
            inva_q <= inva_d;
        end
    // In der ersten Haelfte der Zelle gilt das Zeichen der Zusatzbank
    wire inv_now = sw_80col ? ((cellcnt < 4'd7) ? inva_q : inv_q) : inv_q;

    // -- Schieberegister: sieben Punkte, NIEDERWERTIGSTES zuerst --------------
    //
    // Der Apple schiebt das Byte des Zeichengenerators mit Bit 0 voran aus
    // dem Register: Bit 0 ist der linke Punkt. Andersherum erscheinen alle
    // Zeichen gespiegelt - bei symmetrischen faellt es nicht auf, bei einem
    // F oder J sofort.
    reg [6:0] sr;
    always @(posedge clk) begin
        if (!rst_n) begin
            sr <= 7'd0;
        end else if (dhires_on) begin
            // Wie bei achtzig Zeichen, aber mit den rohen Bytes: keine
            // Zeichentabelle, keine Umkehrung.
            if (char_ce)              sr <= v_aux[6:0];
            else if (cellcnt == 4'd6) sr <= dh_main_l[6:0];
            else                      sr <= {1'b0, sr[6:1]};
        end else if (sw_80col) begin
            // Achtzig Zeichen: sieben Punkte je Zeichen, ein Punkt je Takt.
            // Zur Mitte der Zelle wird auf das Zeichen der Hauptbank
            // umgeschaltet.
            if (char_ce)             sr <= cg_aux[6:0];
            else if (cellcnt == 4'd6) sr <= cg_main_l[6:0];
            else                      sr <= {1'b0, sr[6:1]};
        end else begin
            if (char_ce)      sr <= cg_q[6:0];
            else if (dot_ce)  sr <= {1'b0, sr[6:1]};
        end
    end

    wire pixel_text = (~sr[0] ^ inv_now) & in_text;

    // -- HiRes ----------------------------------------------------------------
    wire hgr_pixel, hgr_palette;
    hires_shift u_hs (
        .clk(clk), .rst_n(rst_n),
        .dot_ce(dot_ce), .char_ce(char_ce),
        .data(v_main), .pixel(hgr_pixel), .palette(hgr_palette)
    );

    // -- LoRes ----------------------------------------------------------------
    wire [4:0] lores_col;
    lores_colour u_lr (
        .data(v_main), .raster_y(ry_n), .colour(lores_col)
    );

    // Nicht mit in_gfx sperren: Der Zaehler zeigt bereits auf die naechste
    // Zelle, dadurch fiele die letzte Spalte weg. Ausgetastet wird ohnehin
    // im Bildspeicher-Schreiber.
    wire pixel_raw = dhires_on ? sr[0]
                   : hires_on  ? hgr_pixel
                               : pixel_text;

    video_sync u_vs (
        .clk(clk), .rst_n(rst_n), .dot_ce(dot_ce),
        .char_x(char_x), .raster_y(raster_y), .line_y(line_y),
        .pixel_in(pixel_raw),
        .h_blank(h_blank), .v_blank(v_blank), .visible(visible),
        .sync_n(hsync_n), .video(pixel)
    );
    assign vsync_n = ~v_blank;
    assign blank   = h_blank | v_blank;

    assign vid_char_ce   = char_ce;
    assign vid_char_x    = char_x;
    assign vid_raster_y  = raster_y;
    assign vid_char_row  = char_row;
    assign vid_visible   = visible;
    assign vid_pixel     = pixel_raw;
    assign vid_palette   = hgr_palette;
    assign vid_hires     = hires_on;
    assign vid_lores     = lores_on;
    assign vid_lorescol  = lores_col;
    // Der Merker muss ruhig stehen: Die VGA-Seite synchronisiert ihn ein
    // und entscheidet damit, ob ein Eintrag im Bildspeicher eine Farbe
    // oder vier schwarzweisse Punkte traegt. Mit "gerade im Textfenster"
    // verknuepft wechselte er im Punkttakt - die Leseseite deutete die
    // gepackten Punkte dann als Farben.
    assign vid_80col     = sw_80col | dhires_on;
    assign vid_dhires    = dhires_on;
    assign vid_dot80     = sw_80col | dhires_on;

endmodule
`default_nettype wire
