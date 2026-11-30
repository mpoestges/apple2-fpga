`timescale 1ns/1ps
// ---------------------------------------------------------------------------
// M11 - Apple-II-Bild auf VGA
//
// Zwei Taktdomaenen treffen aufeinander:
//   Apple  14,31818 MHz, 280 x 192 Punkte, 60,05 Hz
//   VGA    25,17857 MHz, 640 x 480 Punkte, 59,95 Hz
//
// Die Bildraten sind aehnlich, aber nicht gleich. Eine reine
// Zeilenpufferloesung muesste die beiden Seiten deshalb dauernd
// nachfuehren. Einfacher und in Hardware billiger ist ein vollstaendiger
// Bildspeicher: die Apple-Seite schreibt hinein, die VGA-Seite liest
// unabhaengig davon heraus.
//
//   280 x 192 Punkte, 1 Bit je Punkt = 53760 Bit
//   Adressierung y*280+x. Die Multiplikation mit einer Konstanten loest
//   Vivado in Schiebungen und Additionen auf, das kostet fast nichts.
//
//   Eine Adressierung ueber {y, x} waere einen Takt schneller, wuerde aber
//   131072 Zellen belegen - und damit Vivados Schleifengrenze von 65536
//   beim Initialisieren ueberschreiten (Synth 8-6896).
//
// Skalierung: Faktor 2 in beide Richtungen, also 560 x 384, mittig im
// 640 x 480-Fenster. Links und rechts bleiben 40 Punkte Rand, oben und
// unten 48.
//
// Weil beide Seiten ungekoppelt laufen, kann die VGA-Seite ein Bild
// erwischen, das gerade halb neu geschrieben ist. Sichtbar ist das nur
// bei schnellen Bildwechseln als waagerechte Kante. Wer das ausschliessen
// will, legt zwei Bildspeicher an und wechselt zum Bildende - das kostet
// nochmal 128 Kbit und eine Zeile Logik.
// ---------------------------------------------------------------------------
`default_nettype none

module apple_to_vga #(
    parameter A_WIDTH  = 280,     // sichtbare Punkte je Apple-Zeile
    parameter A_HEIGHT = 192,     // sichtbare Apple-Zeilen
    parameter SCALE    = 2,
    // Vordergrundfarbe. 2'b11 je Kanal = weiss.
    // Fuer die Anmutung eines Gruenmonitors: FG_R=0, FG_G=3, FG_B=0
    parameter [1:0] FG_R = 2'b11,
    parameter [1:0] FG_G = 2'b11,
    parameter [1:0] FG_B = 2'b11,
    parameter [1:0] BG_R = 2'b00,
    parameter [1:0] BG_G = 2'b00,
    parameter [1:0] BG_B = 2'b00
) (
    // -- Apple-Seite, 14,31818 MHz ------------------------------------------
    input  wire        a_clk,
    input  wire [8:0]  a_x,          // 0..A_WIDTH-1
    input  wire [7:0]  a_y,          // 0..A_HEIGHT-1
    input  wire [3:0]  a_colour,     // Platz in der Palette, 0..15
    input  wire        m80_a,        // gepackte Ablage (Apple-Takt)
    input  wire        dh_a,         // darin Double-HiRes
    input  wire [1:0]  dh_phase,     // Lage der Farbgruppen
    input  wire        a_we,         // ein Takt je Bildpunkt

    // -- VGA-Seite, 25,17857 MHz --------------------------------------------
    input  wire        v_clk,
    input  wire        v_rst_n,
    output wire [1:0]  v_r,
    output wire [1:0]  v_g,
    output wire [1:0]  v_b,
    output wire        v_hs,
    output wire        v_vs,

    // fuer Testbench und Debug
    output wire [9:0]  v_hpos,
    output wire [9:0]  v_vpos,
    output wire        v_visible
);

    localparam W_OUT  = A_WIDTH  * SCALE;      // 560
    localparam H_OUT  = A_HEIGHT * SCALE;      // 384
    // Mit Breite deklariert, damit sie ohne Umweg in 10-Bit-Rechnungen
    // passen. Ein Teilausdruck auf einem unbreiten localparam waere zwar
    // erlaubt, aber nicht in jedem Werkzeug gleich.
    localparam [9:0] X_OFF = (640 - W_OUT) / 2;     // 40
    localparam [9:0] Y_OFF = (480 - H_OUT) / 2;     // 48

    // -- Bildspeicher ---------------------------------------------------------
    // Zwei Ports: die Apple-Seite schreibt, die VGA-Seite liest.
    localparam FB_SIZE = A_WIDTH * A_HEIGHT;      // 53760

    // Vier Bit je Punkt statt einem: 280 * 192 * 4 = 215 Kbit.
    // Der Apple II hatte keinen Farbspeicher - die Farbe entstand im
    // Fernseher. Hier wird sie beim Schreiben berechnet und abgelegt,
    // weil die VGA-Seite mit einem anderen Takt liest und die
    // Nachbarschaftsbeziehungen dort nicht mehr vorliegen.
    // Fuenf Bit je Punkt: 280 * 192 * 5 = 269 Kbit. Vier Bit reichten fuer
    // die sechs Artefaktfarben, aber LoRes bringt sechzehn weitere.
    (* ram_style = "block" *)
    reg [3:0] fb [0:FB_SIZE-1];

    integer i;
    initial for (i = 0; i < FB_SIZE; i = i + 1) fb[i] = 5'd0;

    // Breiten ausdruecklich angeben: a_y * A_WIDTH ergaebe sonst einen
    // 32-Bit-Ausdruck, der auf 17 Bit gekuerzt wird - Vivado meldet solche
    // stillen Kuerzungen je nach Version als Warnung.
    // Bei achtzig Zeichen traegt ein Eintrag vier Punkte, eine Zeile also
    // 140 statt 280 Eintraege.
    wire [16:0] w_addr = m80_a ? ({9'd0, a_y} * 17'd140 + {8'd0, a_x})
                               : ({9'd0, a_y} * 17'd280 + {8'd0, a_x});

    always @(posedge a_clk)
        if (a_we) fb[w_addr] <= a_colour;

    // -- VGA-Timing -----------------------------------------------------------
    wire [9:0] hpos, vpos;
    wire       visible, hs_raw, vs_raw;

    vga_timing u_vga (
        .clk(v_clk), .rst_n(v_rst_n),
        .hpos(hpos), .vpos(vpos),
        .hsync(hs_raw), .vsync(vs_raw),
        .visible(visible), .frame_start()
    );

    // -- Leseadresse ----------------------------------------------------------
    // Kein Vorausschauen: die Adresse kommt direkt aus hpos und vpos.
    // Stattdessen werden die Sync- und Positionssignale um genau so viele
    // Takte verzoegert, wie der Pixelpfad braucht. Das ist der uebliche Weg
    // und kommt ohne Ueberlaufrechnung an den Zeilen- und Bildgrenzen aus.
    //
    //   Stufe 1   Speicherausgang (pix_q)
    //   Stufe 2   Farbregister    (r_q, g_q, b_q)
    localparam PIPE = 2;

    wire in_window = (hpos >= X_OFF) && (hpos < X_OFF + W_OUT) &&
                     (vpos >= Y_OFF) && (vpos < Y_OFF + H_OUT);

    // Der Betriebsartmerker kommt aus dem Apple-Takt; er aendert sich nur
    // selten, zwei Register genuegen zum Einsynchronisieren.
    reg [1:0] m80_sy, dh_sy;
    always @(posedge v_clk) begin
        m80_sy <= {m80_sy[0], m80_a};
        dh_sy  <= {dh_sy[0],  dh_a};
    end
    wire m80 = m80_sy[1];
    wire dh  = dh_sy[1];

    wire [9:0] rx80 = hpos - X_OFF;          // 0..559, ohne Verdopplung
    wire [9:0] rx10 = (hpos - X_OFF) >> 1;   // SCALE = 2
    wire [9:0] ry10 = (vpos - Y_OFF) >> 1;
    wire [8:0] rx   = rx10[8:0];
    wire [7:0] ry   = ry10[7:0];

    // Ausserhalb des Fensters liefern rx und ry Werte, die ueber den
    // Speicher hinauslaufen. Der Ausgang wird zwar ohnehin durch in_win_q
    // maskiert, aber ein Zugriff ausserhalb des Bereichs soll gar nicht
    // erst entstehen.
    // Bei gepackter Ablage wird eine Gruppe VORAUS gelesen: Fuer die Farbe
    // eines Punktes braucht das Fenster auch seine rechten Nachbarn.
    //
    // Zwei Raender sind dabei eigens zu behandeln:
    //   - Am Zeilenende darf nicht ueber die Zeile hinausgelesen werden,
    //     sonst faellt der Anfang der naechsten Zeile herein und die
    //     letzten Gruppen bleiben dunkel.
    //   - Vor dem Zeilenanfang wird schon der erste Eintrag geholt, damit
    //     die erste Gruppe nicht leer bleibt.
    wire [7:0] gr_cur  = rx80[9:2];
    wire [7:0] gr_next = (gr_cur >= 8'd139) ? 8'd139 : (gr_cur + 8'd1);
    wire [7:0] gr_lese = in_window ? gr_next : 8'd0;
    wire [16:0] r_addr = m80  ? ({9'd0, ry} * 17'd140 + {9'd0, gr_lese})
                       : in_window ? ({9'd0, ry} * 17'd280 + {8'd0, rx})
                                   : 17'd0;

    reg        in_win_q;
    reg [3:0]  col_q;
    reg [1:0]  sel_q;
    reg        m80_q, dh_q;
    always @(posedge v_clk) begin
        col_q    <= fb[r_addr];
        in_win_q <= in_window;
        sel_q    <= rx80[1:0];
        m80_q    <= m80;
        dh_q     <= dh;
    end

    // -- Farbe aus dem gleitenden Fenster -------------------------------------
    //
    // Bei Double-HiRes bekommt JEDER Punkt seine eigene Farbe, gebildet aus
    // ihm und seinen drei linken Nachbarn. Dafuer wird der zuvor gelesene
    // Eintrag mitgefuehrt: Das Fenster faellt fast immer ueber zwei
    // Eintraege.
    //
    // Welches Gewicht ein Punkt in der Farbe hat, haengt von seiner Stelle
    // in der Zeile ab - deshalb wird das Fenster um seine Position gedreht.
    // Am Zeilenanfang gibt es keinen linken Nachbarn - sonst zoege das
    // Fenster den letzten Eintrag der vorherigen Zeile heran, und der erste
    // Punkt jeder Zeile bekaeme eine falsche Farbe. Der Rand ist dunkel.
    // Drei Eintraege gleichzeitig: der linke Nachbar, der laufende und der
    // vorausgelesene. Zusammen tragen sie die zwoelf Punkte, aus denen sich
    // Farbe UND Helligkeit eines Punktes bestimmen lassen.
    //
    // Am Zeilenanfang gibt es keinen linken Nachbarn; der Rand ist dunkel.
    // Geprueft wird dabei der VERZOEGERTE Fenstermerker, weil die gelesenen
    // Daten der Position um einen Takt hinterherhinken.
    reg [3:0] col_prev, col_cur;
    always @(posedge v_clk)
        if (!in_win_q) begin
            col_prev <= 4'd0;
            col_cur  <= col_q;      // vor dem Zeilenanfang: erster Eintrag
        end else if (sel_q == 2'd3) begin
            col_prev <= col_cur;
            col_cur  <= col_q;
        end

    wire [11:0] fenster12 = {col_q, col_cur, col_prev};
    wire [7:0]  fenster8  = fenster12[7:0];
    reg  [3:0] fenster;
    always @(*)
        case (sel_q)
            2'd0: fenster = fenster8[4:1];
            2'd1: fenster = fenster8[5:2];
            2'd2: fenster = fenster8[6:3];
            2'd3: fenster = fenster8[7:4];
        endcase

    wire [1:0] dreh = sel_q + 2'd1 + dh_phase;
    reg  [3:0] dfarbe;
    always @(*)
        case (dreh)
            2'd0: dfarbe = fenster;
            2'd1: dfarbe = {fenster[2:0], fenster[3]};
            2'd2: dfarbe = {fenster[1:0], fenster[3:2]};
            2'd3: dfarbe = {fenster[0],   fenster[3:1]};
        endcase

    // -- Weiss und Schwarz haben Vorrang --------------------------------------
    //
    // Stehen vier gleiche Punkte in Folge, ist die Stelle eindeutig hell oder
    // dunkel - dort soll keine Farbe entstehen. Geprueft werden alle vier
    // Fenster, die den Punkt enthalten. So bleiben Weiss und Schwarz sauber,
    // und nur die kuerzeren Muster werden eingefaerbt. Ohne das saeumt jede
    // Kante zwischen Weiss und Schwarz in Regenbogenfarben.
    wire [3:0] basis  = {2'b00, sel_q} + 4'd1;
    wire [6:0] umfeld = fenster12[basis +: 7];       // Punkte x-3 bis x+3
    reg  weiss, schwarz;
    integer w;
    always @(*) begin
        weiss   = 1'b0;
        schwarz = 1'b0;
        for (w = 0; w < 4; w = w + 1) begin
            if (umfeld[w +: 4] == 4'b1111) weiss   = 1'b1;
            if (umfeld[w +: 4] == 4'b0000) schwarz = 1'b1;
        end
    end

    // Bei achtzig Zeichen: der Punkt selbst aus dem laufenden Eintrag
    reg mono_bit;
    always @(*)
        case (sel_q)
            2'd0: mono_bit = col_cur[0];
            2'd1: mono_bit = col_cur[1];
            2'd2: mono_bit = col_cur[2];
            2'd3: mono_bit = col_cur[3];
        endcase

    wire [3:0] dfarbe_eff = weiss   ? 4'd15
                          : schwarz ? 4'd0
                                    : dfarbe;

    wire [3:0] col_eff = !m80_q ? col_q
                       : dh_q   ? dfarbe_eff
                                : (mono_bit ? 4'd15 : 4'd0);

    wire [1:0] pal_r, pal_g, pal_b;
    hires_palette u_pal (.colour(col_eff), .r(pal_r), .g(pal_g), .b(pal_b));

    // -- Sync und Position um die Pipelinetiefe verzoegern ---------------------
    reg  [PIPE-1:0] hs_d, vs_d, vis_d;
    reg  [9:0]      hpos_d [0:PIPE-1];
    reg  [9:0]      vpos_d [0:PIPE-1];
    integer k;

    // Synchroner Reset, siehe Anmerkung in vga_timing.v
    always @(posedge v_clk) begin
        if (!v_rst_n) begin
            hs_d  <= {PIPE{1'b1}};
            vs_d  <= {PIPE{1'b1}};
            vis_d <= {PIPE{1'b0}};
            for (k = 0; k < PIPE; k = k + 1) begin
                hpos_d[k] <= 10'd0;
                vpos_d[k] <= 10'd0;
            end
        end else begin
            hs_d  <= {hs_d[PIPE-2:0],  hs_raw};
            vs_d  <= {vs_d[PIPE-2:0],  vs_raw};
            vis_d <= {vis_d[PIPE-2:0], visible};
            hpos_d[0] <= hpos;
            vpos_d[0] <= vpos;
            for (k = 1; k < PIPE; k = k + 1) begin
                hpos_d[k] <= hpos_d[k-1];
                vpos_d[k] <= vpos_d[k-1];
            end
        end
    end

    assign v_hs      = hs_d[PIPE-1];
    assign v_vs      = vs_d[PIPE-1];
    assign v_visible = vis_d[PIPE-1];
    assign v_hpos    = hpos_d[PIPE-1];
    assign v_vpos    = vpos_d[PIPE-1];

    // -- Farbausgabe ----------------------------------------------------------
    // Ausserhalb des Apple-Fensters bleibt der Rand schwarz, ausserhalb des
    // sichtbaren VGA-Bereichs muessen alle Kanaele null sein - sonst
    // verwirrt der Pegel im Ruecklauf den Monitor.
    wire vis_stage1 = vis_d[PIPE-2];

    reg [1:0] r_q, g_q, b_q;
    always @(posedge v_clk) begin
        if (!vis_stage1) begin
            r_q <= 2'b00; g_q <= 2'b00; b_q <= 2'b00;
        end else if (in_win_q) begin
            r_q <= pal_r; g_q <= pal_g; b_q <= pal_b;
        end else begin
            r_q <= BG_R;  g_q <= BG_G;  b_q <= BG_B;
        end
    end

    assign v_r = r_q;
    assign v_g = g_q;
    assign v_b = b_q;

endmodule


// ---------------------------------------------------------------------------
// Erzeugt aus den Zaehlern der Apple-Videosektion die Schreibadresse
// fuer den Bildspeicher.
//
//   x = char_x * 7 + dot          0..279
//   y = char_row * 8 + raster_y   0..191
//
// Der Punktzaehler wird bei char_ce zurueckgesetzt und bei dot_ce
// weitergestellt. Wichtig: char_ce faellt nie mit dot_ce zusammen - es
// kommt einen Takt spaeter. Deshalb sieht ein Schreibvorgang bei dot_ce
// noch den alten Zaehlerstand, und die sieben Punkte einer Zeichenzelle
// bekommen die Indizes 0 bis 6.
//
// Geschrieben wird nur im sichtbaren Bereich. Das Signal kommt aus
// video_sync und beruecksichtigt auch die Bildzeile - char_row allein
// waere nicht ausreichend, weil der Zaehler ausserhalb weiterlaeuft.
//
// Damit bleibt die bestehende Videokette unveraendert; dieses Modul haengt
// sich nur an ihre Signale an.
// ---------------------------------------------------------------------------
module apple_fb_writer #(
    parameter PHASE_FLIP = 0        // 1 = Gruen und Violett tauschen
) (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        dot_ce,
    input  wire        char_ce,
    input  wire [6:0]  char_x,     // 0..64, sichtbar sind 0..39
    input  wire [2:0]  raster_y,
    input  wire [4:0]  char_row,   // 0..23
    input  wire        visible,    // aus video_sync
    input  wire        pixel,
    input  wire        palette,    // Bit 7 des laufenden Bytes
    input  wire        hires,      // HiRes-Modus aktiv
    input  wire        lores,      // LoRes-Modus aktiv
    input  wire [4:0]  lorescol,   // LoRes-Farbe der aktuellen Zelle
    input  wire        mode80,     // gepackte Ablage
    input  wire        dot80,      // dort kommt je Takt ein Punkt
    input  wire        dh,         // Double-HiRes

    output wire [8:0]  a_x,
    output wire [7:0]  a_y,
    output wire [3:0]  a_colour,
    output wire        a_we
);

    // Punktzaehler innerhalb einer Zeichenzelle, 0..6.
    // char_ce faellt nie mit dot_ce zusammen - es kommt einen Takt spaeter.
    reg [2:0] dot;
    always @(posedge clk) begin
        if (!rst_n)        dot <= 3'd0;
        else if (char_ce)  dot <= 3'd0;
        else if (dot_ce)   dot <= (dot == 3'd6) ? 3'd6 : dot + 3'd1;
    end

    // -- Dreipunktfenster fuer die Farbe --------------------------------------
    //
    // Der Artefaktdekoder braucht den linken UND den rechten Nachbarn. Der
    // rechte liegt erst einen Punkt spaeter vor, deshalb laeuft der ganze
    // Pfad um einen Punkt verzoegert: geschrieben wird immer die Farbe des
    // MITTLEREN Punkts, und Adresse, Sichtbarkeit und Farbbit werden
    // gemeinsam mit ihm nachgefuehrt. Sonst saesse jeder Punkt eine
    // Position zu weit rechts.
    // Fuenf Punkte breit: der Dekoder braucht zwei Nachbarn auf jeder
    // Seite, um zu erkennen, ob ein gesetzter Punkt allein steht.
    reg       p4, p3, p2, p1;
    // Das Farbbit gilt je Byte. Es wird deshalb Punkt fuer Punkt
    // mitgeschoben, damit beim Uebernehmen der Nachbarfarbe auch das
    // Farbbit des Nachbarn zur Verfuegung steht.
    reg       q4, q3, q2, q1;
    reg       vis_d, hgr_d, lor_d;
    reg [3:0] lrc_d;
    reg [8:0] x_d;
    reg [7:0] y_d;
    reg       par_d;

    wire [8:0] x_now = {2'd0, char_x} * 9'd7 + {6'd0, dot};
    wire [7:0] y_now = {char_row, raster_y};

    // -- Achtzig Zeichen ------------------------------------------------------
    //
    // 560 Punkte je Zeile passen nicht in einen Speicher, der fuer 280
    // ausgelegt ist. Sie sind aber immer einfarbig - deshalb liegen hier
    // VIER schwarzweisse Punkte in denselben vier Bit, die sonst die Farbe
    // eines Punktes tragen. So braucht eine Zeile sogar nur die Haelfte.
    reg [3:0] dot80c;                       // 0..13 in der Zelle
    always @(posedge clk) begin
        if (!rst_n)       dot80c <= 4'd0;
        else if (char_ce) dot80c <= 4'd0;
        else if (dot80)   dot80c <= dot80c + 4'd1;
    end

    wire [9:0] x80 = {3'd0, char_x} * 10'd14 + {6'd0, dot80c};   // 0..559

    // Bei Double-HiRes beginnt die erste Farbgruppe einen Punkt vor der
    // Zeile: Gruppe g umfasst die Punkte 4g-1 bis 4g+2. Ohne diesen
    // Versatz sitzt jede Gruppe eine Stelle daneben, und aus Blau wird
    // Violett. Die erste Gruppe holt sich ihren ersten Punkt aus dem
    // Rand - er ist dunkel, wie beim Original.
    //
    // Abgeschlossen ist eine Gruppe deshalb bei x mod 4 = 2, nicht 3.
    // So passen alle 140 Gruppen in die Zeile; verschoebe man statt dessen
    // die ganze Zaehlung, fiele die letzte am rechten Rand weg.

    reg [3:0] pack;
    always @(posedge clk)
        if (dot80) pack <= {pixel, pack[3:1]};   // erster Punkt landet unten

    // Auch bei Double-HiRes werden die PUNKTE abgelegt, nicht die Farbe:
    // vier Punkte je Eintrag, genau wie bei achtzig Zeichen. Die Farbe
    // entsteht erst beim Auslesen aus dem Fenster der vier Nachbarn.
    //
    // Legte man statt dessen eine Farbe fuer je vier Punkte ab, ginge jede
    // Struktur verloren, die feiner ist - und Kanten rasteten auf die
    // Vierergrenze ein. Genau das machte die Instrumente unscharf.
    wire pack_voll = dot80 & (x80[1:0] == 2'd3);

    // Der Farbpfad laeuft dem Punktstrom um zwei Positionen hinterher,
    // weil der Dekoder zwei Nachbarn rechts braucht. Die Schreibadresse
    // wird entsprechend zurueckgerechnet.
    wire [8:0] x_prev = (x_now >= 9'd2) ? (x_now - 9'd2) : 9'd0;

    always @(posedge clk) begin
        if (!rst_n) begin
            p4 <= 1'b0; p3 <= 1'b0; p2 <= 1'b0; p1 <= 1'b0;
            q4 <= 1'b0; q3 <= 1'b0; q2 <= 1'b0; q1 <= 1'b0;
            vis_d <= 1'b0; hgr_d <= 1'b0; lor_d <= 1'b0; lrc_d <= 4'd0;
            x_d    <= 9'd0; y_d   <= 8'd0; par_d <= 1'b0;
        end else if (dot_ce) begin
            p4 <= p3;  p3 <= p2;  p2 <= p1;  p1 <= pixel;
            q4 <= q3;  q3 <= q2;  q2 <= q1;  q1 <= palette;
            vis_d  <= visible;
            hgr_d  <= hires;
            lor_d  <= lores;
            lrc_d  <= lorescol[3:0];   // die oberen Codes 16..31 sind jetzt 0..15
            x_d    <= x_prev;
            y_d    <= y_now;
            par_d  <= x_prev[0];
        end
    end

    wire [4:0] art_colour;
    hires_color #(.PHASE_FLIP(PHASE_FLIP)) u_art (
        .ll(p4), .l(p3), .c(p2), .r(p1), .rr(pixel),
        .pal_l(q3), .pal_c(q2), .pal_r(q1),
        .odd(par_d), .colour(art_colour)
    );

    // Drei Quellen: HiRes liefert Artefaktfarben, LoRes eine Blockfarbe,
    // Text nur weiss oder schwarz.
    // Die sechs Artefaktfarben von HiRes auf ihre Plaetze in der Palette:
    //   0 Schwarz, 1 Violett, 2 Gruen, 3 Weiss, 4 Blau, 5 Orange
    reg [3:0] art_4;
    always @(*)
        case (art_colour[2:0])
            3'd0:    art_4 = 4'd0;    // Schwarz
            3'd1:    art_4 = 4'd3;    // Violett
            3'd2:    art_4 = 4'd12;   // Hellgruen
            3'd3:    art_4 = 4'd15;   // Weiss
            3'd4:    art_4 = 4'd6;    // Mittelblau
            3'd5:    art_4 = 4'd9;    // Orange
            default: art_4 = 4'd0;
        endcase

    assign a_colour = mode80 ? {pixel, pack[3:1]}
                    : hgr_d  ? art_4
                    : lor_d  ? lrc_d
                             : (p2 ? 4'd15 : 4'd0);
    assign a_x      = mode80 ? {1'd0, x80[9:2]} : x_d;
    assign a_y      = mode80 ? y_now            : y_d;
    assign a_we     = mode80 ? (pack_voll & visible) : (dot_ce & vis_d);

endmodule

`default_nettype wire
