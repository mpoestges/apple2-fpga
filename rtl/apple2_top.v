`timescale 1ns/1ps
// ---------------------------------------------------------------------------
// Apple II - M8: die komplette Maschine
//
// Setzt alles aus M1 bis M7 zusammen und haengt einen 6502 daran:
//
//   clockgen   Taktkette, Positionszaehler, Taktphase
//   memmap     Adressdekodierung, RAM, ROM, Arbiter
//   ps2        Tastatur mit Latch bei $C000
//   softswitch Bildschirmschalter bei $C050-$C057
//   video_addr Wozniaks Adressverwuerfelung
//   chargen    Zeichengenerator und Pixelschieber
//   video_sync Sync, Blanking, Composite-Pegel
//
// Der 6502 laeuft im 14,31818-MHz-Taktnetz und wird ueber RDY als
// Freigabesignal auf 1,0227 MHz gebremst - ein Freigabeimpuls pro
// CPU-Zyklus, am Ende der Phase. So gibt es nur eine Taktdomaene.
//
// Zeitablauf innerhalb eines CPU-Zyklus (Phasen 0..13):
//   0..13   AB und WE stehen stabil an
//   2       Video liest sein Byte
//   9       CPU-Zugriff auf das RAM
//   11      Lesedaten gueltig
//   13      Freigabeimpuls: der Kern uebernimmt DI und geht weiter
//
// Der CPU-Kern von Arlet Ottens wird nicht mitgeliefert. Herunterladen:
//   https://github.com/Arlet/verilog-6502   ->  cpu.v und ALU.v nach cpu/
// ---------------------------------------------------------------------------
`default_nettype none

module apple2_top #(
    parameter ROM_FILE = "rtl/rom_d000.hex"
) (
    input  wire clk,          // 14,31818 MHz
    input  wire rst_n,

    input  wire ps2_clk,
    input  wire ps2_dat,

    output wire sync_n,       // Composite: Sync-Bit
    output wire video,        // Composite: Video-Bit

    // nach aussen gefuehrt fuer Debug und Testbench
    output wire [15:0] cpu_ab,
    output wire [7:0]  cpu_di,
    output wire [7:0]  cpu_do,
    output wire        cpu_we,
    output wire        cpu_ce,
    output wire        text_mode,
    output wire        page2
);

    // -- Taktkette -----------------------------------------------------------
    wire dot_ce, char_ce, phi0;
    wire [3:0] phase;
    wire [6:0] char_x;   wire [2:0] raster_y;
    wire [4:0] char_row; wire [8:0] line_y;
    wire [6:0] cx_n;     wire [2:0] ry_n;
    wire [4:0] cr_n;     wire [8:0] ly_n;
    wire eol, eof;

    clockgen u_clk (
        .clk(clk), .rst_n(rst_n),
        .dot_ce(dot_ce), .char_ce(char_ce), .phi0(phi0), .phase(phase),
        .char_x(char_x), .raster_y(raster_y),
        .char_row(char_row), .line_y(line_y),
        .char_x_next(cx_n), .raster_y_next(ry_n),
        .char_row_next(cr_n), .line_y_next(ly_n),
        .eol(eol), .eof(eof)
    );

    // Ein Freigabeimpuls pro CPU-Zyklus, nachdem die Lesedaten stehen
    assign cpu_ce = (phase == 4'd13);

    // -- CPU -----------------------------------------------------------------
    wire [15:0] AB;
    wire [7:0]  DO;
    wire        WE;
    wire [7:0]  mem_dout;
    wire [7:0]  DI;


    // Arlets AB ist KOMBINATORISCH und haengt unter anderem an DIMUX, das
    // beim Steigen von RDY von DIHOLD auf DI umschaltet. Die Adresse wechselt
    // dadurch am Zyklusende - fuer einen Speicher mit registriertem Ausgang
    // ist das zu spaet und fuehrt zu Zugriffen auf die falsche Adresse.
    //
    // Deshalb werden Adresse, Schreibsignal und Schreibdaten eingerastet -
    // und zwar genau im Freigabetakt, wo RDY=1 gilt und DIMUX auf DI
    // umgeschaltet hat. Nur dort ist AB gueltig; in den uebrigen 13 Takten
    // rechnet der Kern mit DIHOLD und liefert eine veraltete Adresse.
    // Danach liegt die Adresse die ganzen 14 Takte stabil an - naeher am
    // Original, wo der 6502 den Bus ueber den gesamten Zyklus haelt.
    reg [15:0] ab_q;
    reg [7:0]  do_q;
    reg        we_q;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            ab_q <= 16'hFFFC;
            do_q <= 8'h00;
            we_q <= 1'b0;
        end else if (cpu_ce) begin
            ab_q <= AB;
            do_q <= DO;
            we_q <= WE;
        end
    end

    // Die geforderte Verzoegerung "Daten im Zyklus nach der Adresse" ergibt
    // sich damit von selbst: die im Freigabetakt von Zyklus k gebildete
    // Adresse wird waehrend Zyklus k+1 gelesen, und die Daten stehen zum
    // Freigabetakt von k+1 bereit. Ein zusaetzliches Register waere eine
    // Verzoegerung zu viel.
    assign DI = mem_dout;

    wire reset_req;
    reg  [3:0]  rst_cnt;
    reg         cpu_reset;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            rst_cnt   <= 4'd0;
            cpu_reset <= 1'b1;
        end else if (reset_req) begin
            rst_cnt   <= 4'd0;
            cpu_reset <= 1'b1;
        end else if (cpu_ce) begin
            if (rst_cnt == 4'd8) cpu_reset <= 1'b0;
            else                 rst_cnt   <= rst_cnt + 4'd1;
        end
    end

    cpu u_cpu (
        .clk   (clk),
        .reset (cpu_reset),
        .AB    (AB),
        .DI    (DI),
        .DO    (DO),
        .WE    (WE),
        .IRQ   (1'b0),
        .NMI   (1'b0),
        .RDY   (cpu_ce)
    );

    assign cpu_ab = ab_q;
    assign cpu_di = DI;
    assign cpu_do = do_q;
    assign cpu_we = we_q;

    // -- Videoadresse --------------------------------------------------------
    wire sw_text, sw_mixed, sw_page2, sw_hires;
    assign text_mode = sw_text;
    assign page2     = sw_page2;

    wire [15:0] v_addr;
    video_addr u_va (
        .char_row(cr_n), .char_x(cx_n), .page2(sw_page2), .addr(v_addr)
    );
    wire in_text = (cx_n < 7'd40) && (cr_n < 5'd24);

    // -- Speicher ------------------------------------------------------------
    wire [7:0] v_data;
    wire       io_sel, ram_sel, rom_sel, slot_sel;
    wire [7:0] io_dout;

    memmap #(.ROM_FILE(ROM_FILE)) u_mem (
        .clk(clk), .rst_n(rst_n), .phase(phase),
        .v_addr(v_addr), .v_data(v_data),
        .c_addr(ab_q), .c_din(do_q), .c_we(we_q), .c_dout(mem_dout),
        .io_sel(io_sel), .io_dout(io_dout),
        .ram_sel(ram_sel), .rom_sel(rom_sel), .slot_sel(slot_sel)
    );

    // -- I/O: Tastatur und Soft Switches -------------------------------------
    // Ein Zugriffsimpuls je CPU-Zyklus, damit ein Soft Switch nicht
    // vierzehnmal hintereinander umgeschaltet wird.
    wire io_access = io_sel & cpu_ce;

    wire [7:0] sc;
    wire       sc_valid;

    ps2_rx u_ps2rx (
        .clk(clk), .rst_n(rst_n),
        .ps2_clk(ps2_clk), .ps2_dat(ps2_dat),
        .scancode(sc), .valid(sc_valid),
        .parity_err(), .frame_err()
    );

    wire [7:0] kbd_dout;
    ps2_keyboard u_kbd (
        .clk(clk), .rst_n(rst_n),
        .scancode(sc), .sc_valid(sc_valid),
        .addr(ab_q), .access(io_access), .data_out(kbd_dout),
        .reset_req(reset_req)
    );

    softswitch u_sw (
        .clk(clk), .rst_n(rst_n),
        .addr(ab_q), .access(io_access),
        .text_mode(sw_text), .mixed_mode(sw_mixed),
        .page2(sw_page2), .hires_mode(sw_hires)
    );

    // Lesemultiplexer fuer den I/O-Bereich. Alles Unbelegte liefert $00.
    assign io_dout = (ab_q[7:0] == 8'h00) ? kbd_dout
                   : (ab_q[7:0] == 8'h10) ? {1'b0, kbd_dout[6:0]}
                                        : 8'h00;

    // -- Zeichengenerator und Ausgabe ----------------------------------------
    wire [5:0] cg_index = v_data[5:0] ^ 6'b100000;
    wire       inverse  = (v_data[7:6] == 2'b00);

    wire [4:0] slice;
    chargen u_cg (
        .clk(clk), .code(in_text ? cg_index : 6'd0),
        .raster_y(ry_n), .slice(slice)
    );

    reg inv_d, inv_q;
    always @(posedge clk) inv_d <= inverse & in_text;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n)       inv_q <= 1'b0;
        else if (char_ce) inv_q <= inv_d;
    end

    wire pixel_raw;
    pixel_shift u_ps (
        .clk(clk), .rst_n(rst_n),
        .dot_ce(dot_ce), .char_ce(char_ce),
        .slice(slice), .pixel(pixel_raw)
    );
    wire pixel = pixel_raw ^ inv_q;

    video_sync u_vid (
        .clk(clk), .rst_n(rst_n), .dot_ce(dot_ce),
        .char_x(char_x), .raster_y(raster_y), .line_y(line_y),
        .pixel_in(pixel),
        .h_blank(), .v_blank(), .visible(),
        .sync_n(sync_n), .video(video)
    );

endmodule

`default_nettype wire
