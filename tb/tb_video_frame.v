// ---------------------------------------------------------------------------
// M2/M3/M4 Verifikation - Frame-Dumper
//
// Sammelt ein komplettes Bild und schreibt es als PGM (Graustufen) raus.
// Damit ist die Videoausgabe ohne Monitor und ohne Hardware sichtbar.
//
//   Sync    -> 0    (schwarz im PGM)
//   Schwarz -> 64
//   Weiss   -> 255
//
// Bildgroesse: 65 Zeichen * 7 Dots = 455 Dots pro Zeile, 262 Zeilen.
// Zusaetzlich selbstpruefende Kriterien fuer die Sync-Struktur.
// ---------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module tb_video_frame;

    localparam real MASTER_PERIOD = 69.8413;
    localparam DOTS_PER_LINE  = 455;   // 65 * 7
    localparam LINES_PER_FRAME = 262;

    reg clk = 0, rst_n = 0;
    always #(MASTER_PERIOD/2.0) clk = ~clk;

    wire dot_ce, char_ce, phi0;
    wire [6:0] char_x;
    wire [2:0] raster_y;
    wire [4:0] char_row;
    wire [8:0] line_y;
    wire eol, eof;

    clockgen u_clk (
        .clk(clk), .rst_n(rst_n),
        .dot_ce(dot_ce), .char_ce(char_ce), .phi0(phi0),
        .char_x(char_x), .raster_y(raster_y),
        .char_row(char_row), .line_y(line_y),
        .char_x_next(), .raster_y_next(),
        .char_row_next(), .line_y_next(),
        .eol(eol), .eof(eof)
    );

    // Testmuster: Schachbrett aus Zeichenzellen, plus Rahmen.
    // Ersetzt spaeter der Zeichengenerator (M3) bzw. der Ringspeicher (M4).
    reg [2:0] dot_x;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n)        dot_x <= 0;
        else if (dot_ce)   dot_x <= char_ce ? 3'd0 : dot_x + 3'd1;
    end

    wire pattern = (char_x[0] ^ char_row[0]) | (raster_y == 0);

    wire h_blank, v_blank, visible, sync_n, video;

    video_sync u_vid (
        .clk(clk), .rst_n(rst_n), .dot_ce(dot_ce),
        .char_x(char_x), .raster_y(raster_y), .line_y(line_y),
        .pixel_in(pattern),
        .h_blank(h_blank), .v_blank(v_blank), .visible(visible),
        .sync_n(sync_n), .video(video)
    );

    // -- Framebuffer ---------------------------------------------------------
    reg [7:0] frame [0:LINES_PER_FRAME*DOTS_PER_LINE-1];
    integer   px = 0;
    integer   capturing = 0;
    integer   fh, i;

    integer errors = 0;
    integer sync_dots_total = 0;
    integer visible_dots    = 0;
    integer white_dots      = 0;

    task check(input cond, input [511:0] name);
        begin
            if (cond) $display("  PASS  %0s", name);
            else begin $display("  FAIL  %0s", name); errors = errors + 1; end
        end
    endtask

    always @(posedge clk) begin
        if (rst_n && dot_ce && capturing) begin
            if (px < LINES_PER_FRAME*DOTS_PER_LINE) begin
                if (!sync_n)      begin frame[px] = 8'd0;   sync_dots_total = sync_dots_total + 1; end
                else if (video)   begin frame[px] = 8'd255; white_dots      = white_dots + 1;      end
                else                    frame[px] = 8'd64;
                if (visible) visible_dots = visible_dots + 1;
                px = px + 1;
            end
        end
    end

    initial begin
        repeat (10) @(posedge clk);
        rst_n = 1;

        // auf Bildanfang warten
        wait (line_y == 0 && char_x == 0);
        @(posedge clk);
        capturing = 1;

        wait (px == LINES_PER_FRAME*DOTS_PER_LINE);
        capturing = 0;

        // -- PGM schreiben ---------------------------------------------------
        fh = $fopen("sim/frame.pgm", "w");
        $fwrite(fh, "P2\n%0d %0d\n255\n", DOTS_PER_LINE, LINES_PER_FRAME);
        for (i = 0; i < LINES_PER_FRAME*DOTS_PER_LINE; i = i + 1) begin
            $fwrite(fh, "%0d ", frame[i]);
            if ((i % DOTS_PER_LINE) == DOTS_PER_LINE-1) $fwrite(fh, "\n");
        end
        $fclose(fh);

        $display("");
        $display("=== M2 Sync-Generator ===");
        $display("");
        $display("  Bild geschrieben        : sim/frame.pgm  (%0dx%0d)",
                 DOTS_PER_LINE, LINES_PER_FRAME);
        $display("  Dots gesamt             : %0d", px);
        $display("  davon Sync              : %0d", sync_dots_total);
        $display("  davon sichtbarer Bereich: %0d  (erwartet %0d)",
                 visible_dots, 40*7*24*8);
        $display("  davon weiss             : %0d", white_dots);
        $display("");

        check(px == LINES_PER_FRAME*DOTS_PER_LINE, "vollstaendiges Bild erfasst");
        check(visible_dots == 40*7*24*8,           "sichtbarer Bereich 40x24 Zeichen");
        check(sync_dots_total > 0,                 "Sync-Pulse vorhanden");
        check(white_dots > 0,                      "Testmuster sichtbar");

        $display("");
        if (errors == 0) $display("  M2 BESTANDEN");
        else             $display("  M2 FEHLGESCHLAGEN: %0d Fehler", errors);
        $display("");
        $finish;
    end

    initial begin
        #50_000_000;
        $display("  FAIL  Timeout");
        $finish;
    end

endmodule

`default_nettype wire
