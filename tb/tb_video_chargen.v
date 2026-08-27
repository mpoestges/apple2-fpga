// ---------------------------------------------------------------------------
// M3 Verifikation - Zeichengenerator im Videopfad
//
// Der Testmustergenerator aus M2 wird durch die echte Kette ersetzt:
//   Bildspeicher (hier noch Test-ROM) -> Zeichengenerator -> Pixelschieber
//
// In M4 wird nur das Test-ROM durch den Schieberegister-Ringspeicher
// getauscht, alles andere bleibt.
//
// Schreibt sim/frame_m3.pgm.
// ---------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module tb_video_chargen;

    localparam real MASTER_PERIOD = 69.8413;
    localparam DOTS_PER_LINE   = 455;
    localparam LINES_PER_FRAME = 262;
    localparam COLS = 40, ROWS = 24;

    reg clk = 0, rst_n = 0;
    always #(MASTER_PERIOD/2.0) clk = ~clk;

    wire dot_ce, char_ce, phi0;
    wire [6:0] char_x;
    wire [2:0] raster_y;
    wire [4:0] char_row;
    wire [8:0] line_y;
    wire eol, eof;
    wire [6:0] cx_n;
    wire [2:0] ry_n;
    wire [4:0] cr_n;
    wire [8:0] ly_n;

    clockgen u_clk (
        .clk(clk), .rst_n(rst_n),
        .dot_ce(dot_ce), .char_ce(char_ce), .phi0(phi0),
        .char_x(char_x), .raster_y(raster_y),
        .char_row(char_row), .line_y(line_y),
        .char_x_next(cx_n), .raster_y_next(ry_n),
        .char_row_next(cr_n), .line_y_next(ly_n),
        .eol(eol), .eof(eof)
    );

    // -- Bildspeicher (in M4 durch den Ringspeicher ersetzt) -----------------
    reg [5:0] screen [0:COLS*ROWS-1];
    initial $readmemh("rtl/testscreen.hex", screen);

    wire [10:0] scr_addr = cr_n * COLS + cx_n;
    wire        in_text  = (cx_n < COLS) && (cr_n < ROWS);
    wire [5:0]  code     = in_text ? screen[scr_addr] : 6'd0;

    // -- Zeichengenerator und Pixelschieber ----------------------------------
    wire [4:0] slice;
    chargen u_cg (
        .clk(clk), .code(code), .raster_y(ry_n), .slice(slice)
    );

    wire pixel;
    pixel_shift u_ps (
        .clk(clk), .rst_n(rst_n),
        .dot_ce(dot_ce), .char_ce(char_ce),
        .slice(slice), .pixel(pixel)
    );

    // -- Videoausgabe --------------------------------------------------------
    wire h_blank, v_blank, visible, sync_n, video;

    video_sync u_vid (
        .clk(clk), .rst_n(rst_n), .dot_ce(dot_ce),
        .char_x(char_x), .raster_y(raster_y), .line_y(line_y),
        .pixel_in(pixel),
        .h_blank(h_blank), .v_blank(v_blank), .visible(visible),
        .sync_n(sync_n), .video(video)
    );

    // -- Framebuffer ---------------------------------------------------------
    reg [7:0] frame [0:LINES_PER_FRAME*DOTS_PER_LINE-1];
    integer px = 0, capturing = 0, fh, i;
    integer errors = 0, white_dots = 0, visible_dots = 0;

    task check(input cond, input [511:0] name);
        begin
            if (cond) $display("  PASS  %0s", name);
            else begin $display("  FAIL  %0s", name); errors = errors + 1; end
        end
    endtask

    always @(posedge clk) begin
        if (rst_n && dot_ce && capturing) begin
            if (px < LINES_PER_FRAME*DOTS_PER_LINE) begin
                if (!sync_n)    frame[px] = 8'd0;
                else if (video) begin frame[px] = 8'd255; white_dots = white_dots + 1; end
                else            frame[px] = 8'd64;
                if (visible) visible_dots = visible_dots + 1;
                px = px + 1;
            end
        end
    end

    // -- Erwartungswert: gesetzte Punkte im Testbildschirm --------------------
    reg [7:0] cg [0:511];
    integer r, c, ry, b;
    integer expected_white = 0;
    reg [5:0] cd;

    initial begin
        $readmemh("rtl/chargen.hex", cg);
        for (r = 0; r < ROWS; r = r + 1)
            for (c = 0; c < COLS; c = c + 1) begin
                cd = screen[r*COLS + c];
                for (ry = 0; ry < 8; ry = ry + 1)
                    for (b = 0; b < 5; b = b + 1)
                        if (cg[cd*8 + ry][b]) expected_white = expected_white + 1;
            end
    end

    initial begin
        repeat (10) @(posedge clk);
        rst_n = 1;

        wait (line_y == 0 && char_x == 0);
        @(posedge clk);
        capturing = 1;

        wait (px == LINES_PER_FRAME*DOTS_PER_LINE);
        capturing = 0;

        fh = $fopen("sim/frame_m3.pgm", "w");
        $fwrite(fh, "P2\n%0d %0d\n255\n", DOTS_PER_LINE, LINES_PER_FRAME);
        for (i = 0; i < LINES_PER_FRAME*DOTS_PER_LINE; i = i + 1) begin
            $fwrite(fh, "%0d ", frame[i]);
            if ((i % DOTS_PER_LINE) == DOTS_PER_LINE-1) $fwrite(fh, "\n");
        end
        $fclose(fh);

        $display("");
        $display("=== M3 Zeichengenerator ===");
        $display("");
        $display("  Bild geschrieben        : sim/frame_m3.pgm");
        $display("  sichtbarer Bereich      : %0d Dots  (erwartet %0d)",
                 visible_dots, COLS*7*ROWS*8);
        $display("  gesetzte Punkte gezaehlt: %0d", white_dots);
        $display("  aus Zeichensatz erwartet: %0d", expected_white);
        $display("");

        check(visible_dots == COLS*7*ROWS*8, "sichtbarer Bereich 40x24 Zeichen");
        check(white_dots == expected_white,
              "jeder Punkt exakt einmal ausgegeben");
        check(white_dots > 0, "Text sichtbar");

        $display("");
        if (errors == 0) $display("  M3 BESTANDEN");
        else             $display("  M3 FEHLGESCHLAGEN: %0d Fehler", errors);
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
