`timescale 1ns/1ps
`default_nettype none
// ---------------------------------------------------------------------------
// Apple IIe auf dem Cmod A7 - Zwischenstand
//
// Was drin ist: Prozessor, Speicherwerk mit beiden Baenken, Textbild in
// vierzig Zeichen mit dem originalen Zeichensatz, PS/2-Tastatur, VGA.
//
// Was noch fehlt: Laufwerke, SD-Karte, achtzig Zeichen, Double-HiRes und
// der Chip an der Fassung. Ohne startfaehige Karte landet die Maschine in
// Applesoft - genau wie ein IIe ohne Diskettenlaufwerk.
//
// BEIDE TAKTE AUS EINER MMCM
//
// 12 MHz vom Board, VCO 630 MHz, daraus 14,31818 MHz fuer die Apple-Seite
// und 25,2 MHz fuer VGA. Dazwischen liegt der Bildspeicher, der beide
// Seiten entkoppelt.
// ---------------------------------------------------------------------------

module top_apple2e_hw #(
    // Wie lange auf ein Lebenszeichen des Chips gewartet wird - eine halbe
    // Sekunde bei 14,3 MHz. Die Testbench setzt es kurz.
    parameter [22:0] WD_LIMIT = 23'h7FFFFF,
    // Auf null gesetzt bleibt Steckplatz 4 leer: zum Eingrenzen, ob ein
    // Programm ueber die Soundkarte stolpert.
    parameter        MOCKINGBOARD = 1
) (
    input  wire       sysclk,        // 12 MHz vom Board
    inout  wire       ps2_clk,       // Tastatur, Open-Collector
    inout  wire       ps2_dat,
    output wire [1:0] vga_r,
    output wire [1:0] vga_g,
    output wire [1:0] vga_b,
    output wire       vga_hs,
    output wire       vga_vs,

    // Zweiter, gleichwertiger VGA-Ausgang auf eigenen Pins. Dasselbe Bild,
    // damit LCD und ein Wandler zum Fernseher gleichzeitig haengen koennen,
    // ohne umzustecken.
    output wire [1:0] vga2_r,
    output wire [1:0] vga2_g,
    output wire [1:0] vga2_b,
    output wire       vga2_hs,
    output wire       vga2_vs,
    input  wire       btn_mode,      // BTN0: CPU wechseln und kalt starten

    // -- Joystick -------------------------------------------------------------
    input  wire       vauxp4,  input wire vauxn4,     // DIP-Pin 15, waagerecht
    input  wire       vauxp12, input wire vauxn12,    // DIP-Pin 16, senkrecht
    input  wire       js_sw,                          // Pmod 4, Knopf, low aktiv
    output wire       spk_out,                        // Pmod 3, Lautsprecher

    // -- Chip an der Fassung --------------------------------------------------
    input  wire [15:0] cpu_ab_ext,
    input  wire        cpu_rwb_ext,
    output wire        cpu_irq_ext,    // war SYNC, jetzt die Unterbrechung
    inout  wire [7:0]  cpu_db_ext,
    output wire        cpu_phi0_ext,
    output wire        cpu_resb_ext,
    input  wire       btn_trace,     // BTN1: Disketten tauschen
    output wire       sd_sck,
    output wire       sd_mosi,
    input  wire       sd_miso,
    output wire       sd_cs_n,
    output wire [18:0] MemAdr,
    inout  wire [7:0]  MemDB,
    output wire       RamCEn,
    output wire       RamOEn,
    output wire       RamWEn,
    output wire       led_locked,
    output wire       led_kbd,
    output wire       rgb_r,
    output wire       rgb_g,
    output wire       rgb_b
);

    // -- Takterzeugung -------------------------------------------------------
    wire clk_fb, a_raw, v_raw, a_clk, v_clk, locked;

    MMCME2_BASE #(
        .BANDWIDTH         ("OPTIMIZED"),
        .CLKIN1_PERIOD     (83.333),      // 12 MHz
        .DIVCLK_DIVIDE     (1),
        .CLKFBOUT_MULT_F   (52.500),      // VCO = 630 MHz
        .CLKOUT0_DIVIDE_F  (44.000),      // 14,318181 MHz  Apple
        .CLKOUT1_DIVIDE    (25),          // 25,200000 MHz  VGA
        .CLKOUT0_DUTY_CYCLE(0.500),
        .CLKOUT1_DUTY_CYCLE(0.500),
        .STARTUP_WAIT      ("FALSE")
    ) u_mmcm (
        .CLKIN1(sysclk), .CLKFBIN(clk_fb), .CLKFBOUT(clk_fb),
        .CLKOUT0(a_raw), .CLKOUT1(v_raw),
        .LOCKED(locked), .RST(1'b0), .PWRDWN(1'b0),
        .CLKOUT0B(), .CLKOUT1B(), .CLKOUT2(), .CLKOUT2B(),
        .CLKOUT3(), .CLKOUT3B(), .CLKOUT4(), .CLKOUT5(), .CLKOUT6(),
        .CLKFBOUTB()
    );

    BUFG u_bufg_a (.I(a_raw), .O(a_clk));
    BUFG u_bufg_v (.I(v_raw), .O(v_clk));

    assign led_locked = locked;

    // -- Reset ---------------------------------------------------------------
    reg [7:0] a_cnt = 8'd0;
    reg       a_rst_n = 1'b0;
    always @(posedge a_clk) begin
        if (!locked)             begin a_cnt <= 8'd0; a_rst_n <= 1'b0; end
        else if (a_cnt != 8'hFF)       a_cnt <= a_cnt + 8'd1;
        else                           a_rst_n <= 1'b1;
    end

    reg [7:0] v_cnt = 8'd0;
    reg       v_rst_n = 1'b0;
    always @(posedge v_clk) begin
        if (!locked)             begin v_cnt <= 8'd0; v_rst_n <= 1'b0; end
        else if (v_cnt != 8'hFF)       v_cnt <= v_cnt + 8'd1;
        else                           v_rst_n <= 1'b1;
    end

    // -- BTN0: Kaltstart -----------------------------------------------------
    reg [19:0] btn_cnt = 20'd0;
    reg        btn_st  = 1'b0, btn_st_d = 1'b0;
    always @(posedge a_clk) begin
        if (!a_rst_n)                  btn_cnt <= 20'd0;
        else if (btn_mode == btn_st)   btn_cnt <= 20'd0;
        else if (btn_cnt == 20'hFFFFF) begin
            btn_cnt <= 20'd0;
            btn_st  <= btn_mode;
        end else                       btn_cnt <= btn_cnt + 20'd1;
        btn_st_d <= btn_st;
    end
    wire btn_press = btn_st & ~btn_st_d;

    // -- Welche CPU? -----------------------------------------------------------
    //
    // Beim Einschalten der Chip an der Fassung. Ruehrt er sich eine halbe
    // Sekunde lang nicht, uebernimmt der Kern im FPGA und die Maschine
    // startet neu - sonst bliebe sie stumm, wenn der Chip fehlt oder ein
    // Anschluss klemmt.
    //
    // ERKANNT WIRD AM ADRESSBUS, NICHT MEHR AN SYNC
    //
    // Frueher meldete die SYNC-Leitung jeden Befehlsabruf. Dieselbe Auskunft
    // steht aber im Adressbus: Laeuft der Chip, wechseln die Adressen; ist
    // die Fassung leer, halten die Pull-downs alles auf null. Damit wird
    // die SYNC-Leitung frei - und traegt jetzt die Unterbrechung, ohne die
    // die Mockingboard mit dem Chip stumm bliebe.
    reg        use_ext  = 1'b1;
    reg [22:0] wd_cnt   = 23'd0;
    reg        wd_done  = 1'b0;
    reg        fellback = 1'b0;
    reg [15:0] ab_vorher = 16'h0000;
    wire       regt_sich = (cpu_ab_ext != ab_vorher);

    always @(posedge a_clk) begin
        ab_vorher <= cpu_ab_ext;
        if (btn_press) begin
            use_ext  <= ~use_ext;
            wd_cnt   <= 23'd0;
            wd_done  <= 1'b0;
            fellback <= 1'b0;
        end else if (!a_rst_n) begin
            wd_cnt  <= 23'd0;
            wd_done <= 1'b0;
        end else if (!wd_done) begin
            if (regt_sich) begin
                wd_done <= 1'b1;
            end else if (wd_cnt == WD_LIMIT) begin
                wd_done <= 1'b1;
                if (use_ext) begin
                    use_ext  <= 1'b0;
                    fellback <= 1'b1;
                end
            end else begin
                wd_cnt <= wd_cnt + 23'd1;
            end
        end
    end

    // Beim Wechsel die Maschine neu starten
    reg mode_d = 1'b1;
    always @(posedge a_clk) mode_d <= use_ext;
    wire mode_changed = (use_ext != mode_d);

    // Datenbus zum Chip, bidirektional
    wire [7:0] ext_db_o, ext_db_i;
    wire       ext_db_oe;
    genvar gd;
    generate
        for (gd = 0; gd < 8; gd = gd + 1) begin : g_extdb
            IOBUF u_iob (.I(ext_db_o[gd]), .O(ext_db_i[gd]),
                         .T(~ext_db_oe), .IO(cpu_db_ext[gd]));
        end
    endgenerate

    // -- BTN1: Disketten in den Laufwerken tauschen --------------------------
    reg [19:0] sw_cnt = 20'd0;
    reg        sw_st  = 1'b0, sw_st_d = 1'b0;
    always @(posedge a_clk) begin
        if (!a_rst_n)                  sw_cnt <= 20'd0;
        else if (btn_trace == sw_st)   sw_cnt <= 20'd0;
        else if (sw_cnt == 20'hFFFFF) begin
            sw_cnt <= 20'd0;
            sw_st  <= btn_trace;
        end else                       sw_cnt <= sw_cnt + 20'd1;
        sw_st_d <= sw_st;
    end
    // -- BTN1 schaltet vorlaeufig die Farbphase von Double-HiRes ------------
    //
    // Nur zum Ausprobieren: Jeder Druck rueckt die Farbgruppen um einen
    // Punkt weiter. Die vier Stellungen sind an der RGB-LED ablesbar.
    // Der Diskettentausch ruht solange.
    // Aus der an der Hardware gemessenen Stellung 2 des alten Verfahrens
    // folgt fuer das gleitende Fenster die Stellung 1. BTN1 bleibt
    // vorerst als Probe, falls die Rechnung danebenliegt.
    reg [1:0] dh_phase = 2'd1;
    always @(posedge a_clk)
        if (sw_st & ~sw_st_d) dh_phase <= dh_phase + 2'd1;

    wire disk_swap = 1'b0;

    // -- SRAM: Datenleitungen sind bidirektional -----------------------------
    wire [7:0] mem_di, mem_do;
    wire       mem_oe_d;
    genvar gm;
    generate
        for (gm = 0; gm < 8; gm = gm + 1) begin : g_mem
            IOBUF u_iob (.I(mem_do[gm]), .O(mem_di[gm]),
                         .T(~mem_oe_d), .IO(MemDB[gm]));
        end
    endgenerate

    // -- Tastatur ------------------------------------------------------------
    //
    // Drei Stufen wie beim II+: die Leitungen selbst, das Protokoll samt
    // Freigabebefehl an die Tastatur, und die Zuordnung der Scancodes.
    wire ps2_clk_i, ps2_clk_oe, ps2_dat_i, ps2_dat_oe;
    IOBUF u_iob_clk (.IO(ps2_clk), .I(1'b0), .T(~ps2_clk_oe), .O(ps2_clk_i));
    IOBUF u_iob_dat (.IO(ps2_dat), .I(1'b0), .T(~ps2_dat_oe), .O(ps2_dat_i));

    wire [7:0] ps2_rx_data, ps2_tx_data;
    wire       ps2_rx_valid, ps2_tx_start, ps2_tx_busy, ps2_tx_done, ps2_tx_fail;
    ps2_io #(.CLK_HZ(14_318_180)) u_ps2io (
        .clk(a_clk), .rst_n(a_rst_n),
        .ps2_clk_i(ps2_clk_i), .ps2_clk_oe(ps2_clk_oe),
        .ps2_dat_i(ps2_dat_i), .ps2_dat_oe(ps2_dat_oe),
        .rx_data(ps2_rx_data), .rx_valid(ps2_rx_valid), .rx_error(),
        .tx_data(ps2_tx_data), .tx_start(ps2_tx_start),
        .tx_busy(ps2_tx_busy), .tx_done(ps2_tx_done), .tx_fail(ps2_tx_fail)
    );

    wire [7:0] scancode;
    wire       sc_valid;
    ps2_host #(.CLK_HZ(14_318_180)) u_ps2host (
        .clk(a_clk), .rst_n(a_rst_n),
        .rx_data(ps2_rx_data), .rx_valid(ps2_rx_valid),
        .tx_data(ps2_tx_data), .tx_start(ps2_tx_start),
        .tx_busy(ps2_tx_busy), .tx_done(ps2_tx_done), .tx_fail(ps2_tx_fail),
        .scancode(scancode), .sc_valid(sc_valid), .ready()
    );

    wire [15:0] bus_a;
    wire        io_access;
    wire [7:0]  kbd_out;
    wire        kbd_reset, kbd_clear;
    wire k_left, k_right, k_up, k_down, k_alt_l, k_alt_r;
    ps2_keyboard u_kbd (
        .clk(a_clk), .rst_n(a_rst_n),
        .scancode(scancode), .sc_valid(sc_valid),
        .addr(bus_a), .access(io_access),
        .data_out(kbd_out), .reset_req(kbd_reset),
        .key_left(k_left), .key_right(k_right),
        .key_up(k_up), .key_down(k_down),
        .key_alt_l(k_alt_l), .key_alt_r(k_alt_r),
        .dbg_set(), .dbg_mapped(), .dbg_break()
    );

    // -- Game Port ------------------------------------------------------------
    //
    // Ohne Joystick steuern die Pfeiltasten die Paddles, die Alt-Tasten sind
    // die beiden Apfeltasten. Spiele wie Airheart lassen sich damit spielen.
    wire [7:0] gp_out;
    wire       gp_sel;

    wire [7:0] js_x, js_y;
    wire       js_da;
    xadc_paddle u_xadc (
        .clk(a_clk), .rst_n(a_rst_n),
        .vauxp4(vauxp4),   .vauxn4(vauxn4),
        .vauxp12(vauxp12), .vauxn12(vauxn12),
        .js_x(js_x), .js_y(js_y), .js_da(js_da)
    );

    // Der Knopf zieht nach Masse; der Hochziehwiderstand sitzt im FPGA.
    reg [1:0] sw_sy = 2'b11;
    always @(posedge a_clk) sw_sy <= {sw_sy[0], js_sw};
    gameport u_gp (
        .clk(a_clk), .rst_n(a_rst_n),
        .addr(bus_a), .access(io_access),
        .data_out(gp_out), .sel(gp_sel),
        .key_left(k_left), .key_right(k_right),
        .key_up(k_up), .key_down(k_down),
        .key_alt_l(k_alt_l), .key_alt_r(k_alt_r),
        .js_x(js_x), .js_y(js_y), .js_da(js_da), .js_btn(~sw_sy[1])
    );

    assign led_kbd = sc_valid;
    // -- LED zeigt, welche CPU rechnet ----------------------------------------
    //
    // gruen   der Chip an der Fassung
    // rot     der Kern im FPGA, von Hand gewaehlt
    // violett der Kern im FPGA, weil der Chip nicht geantwortet hat
    //
    // Gemeinsame Anode: eine Null schaltet ein.
    assign rgb_g = ~use_ext;
    assign rgb_r = ~(~use_ext);
    assign rgb_b = ~(~use_ext & fellback);

    // -- Die Maschine --------------------------------------------------------
    wire       vid_char_ce, vid_visible, vid_pixel, dot_ce;
    wire       vid_palette, vid_hires, vid_lores, vid_80col, vid_dot80, vid_dhires;
    wire [4:0] vid_lorescol;
    wire [6:0] vid_char_x;
    wire [2:0] vid_raster_y;
    wire [4:0] vid_char_row;

    // Mit Karten: Disk II in Steckplatz 6, Menuekarte in Steckplatz 7.
    apple2e_core #(.MOCKINGBOARD(MOCKINGBOARD)) u_a2e (
        .clk(a_clk), .rst_n(a_rst_n & ~mode_changed),
        .cpu_reset(btn_press | kbd_reset),
        .use_ext(use_ext),
        .ext_ab(cpu_ab_ext), .ext_rwb(cpu_rwb_ext),
        .ext_db_i(ext_db_i), .ext_db_o(ext_db_o), .ext_db_oe(ext_db_oe),
        .ext_phi0(cpu_phi0_ext), .ext_resb(cpu_resb_ext),
        .ext_fellback(fellback), .ext_irq(cpu_irq_ext),
        .kbd_data(kbd_out), .kbd_akd(kbd_out[7]), .kbd_clear(kbd_clear),
        .io_sel(), .bus_a(bus_a), .bus_we(), .bus_do(),
        .io_dout(kbd_out),          // $C000-$C00F: die Tastatur
        .gp_dout(gp_out), .gp_sel(gp_sel),
        .io_access(io_access),
        .sd_sck(sd_sck), .sd_mosi(sd_mosi), .sd_miso(sd_miso), .sd_cs_n(sd_cs_n),
        .mem_a(MemAdr), .mem_di(mem_di), .mem_do(mem_do), .mem_oe_d(mem_oe_d),
        .mem_ce_n(RamCEn), .mem_oe_n(RamOEn), .mem_we_n(RamWEn),
        .disk_swap(disk_swap), .swapped(), .ton(spk_out),
        .pixel(), .hsync_n(), .vsync_n(), .blank(), .dot_ce(dot_ce), .phase(),
        .vid_char_ce(vid_char_ce), .vid_char_x(vid_char_x),
        .vid_raster_y(vid_raster_y), .vid_char_row(vid_char_row),
        .vid_visible(vid_visible), .vid_pixel(vid_pixel),
        .vid_palette(vid_palette), .vid_hires(vid_hires),
        .vid_lores(vid_lores), .vid_lorescol(vid_lorescol),
        .vid_80col(vid_80col), .vid_dot80(vid_dot80), .vid_dhires(vid_dhires)
    );

    // -- Punktstrom in den Bildspeicher --------------------------------------
    wire [8:0] a_x;
    wire [7:0] a_y;
    wire [3:0] a_colour;
    wire       a_we;

    apple_fb_writer u_fbw (
        .clk(a_clk), .rst_n(a_rst_n),
        .dot_ce(dot_ce), .char_ce(vid_char_ce),
        .char_x(vid_char_x), .raster_y(vid_raster_y),
        .char_row(vid_char_row), .visible(vid_visible),
        .pixel(vid_pixel), .palette(vid_palette), .hires(vid_hires),
        .lores(vid_lores), .lorescol(vid_lorescol),
        .mode80(vid_80col), .dot80(vid_dot80), .dh(vid_dhires),
        .a_x(a_x), .a_y(a_y), .a_colour(a_colour), .a_we(a_we)
    );

    apple_to_vga u_a2v (
        .a_clk(a_clk), .a_x(a_x), .a_y(a_y),
        .a_colour(a_colour), .a_we(a_we), .m80_a(vid_80col), .dh_a(vid_dhires),
        .dh_phase(dh_phase),
        .v_clk(v_clk), .v_rst_n(v_rst_n),
        .v_r(vga_r), .v_g(vga_g), .v_b(vga_b),
        .v_hs(vga_hs), .v_vs(vga_vs),
        .v_hpos(), .v_vpos(), .v_visible()
    );

    assign vga2_r  = vga_r;
    assign vga2_g  = vga_g;
    assign vga2_b  = vga_b;
    assign vga2_hs = vga_hs;
    assign vga2_vs = vga_vs;

endmodule
`default_nettype wire
