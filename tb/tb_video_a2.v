// ---------------------------------------------------------------------------
// M4b - Videopfad aus der Apple-II-Textseite
//
// Kette: Textseiten-RAM -> Adressverwuerfelung -> Zeichengenerator ->
//        Pixelschieber -> Sync/Ausgabe
//
// Gegenueber M3 ersetzt der echte Bildschirmspeicher das Test-ROM. Der
// Zeichengenerator und der Rest der Kette bleiben unveraendert.
//
// Zusaetzlich: Inversdarstellung nach Apple-II-Konvention.
//   $00-$3F  invers     $40-$7F  blinkend     $80-$FF  normal
//
// Schreibt sim/frame_m4.pgm.
// ---------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module tb_video_a2;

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
    wire [6:0] cx_n;
    wire [2:0] ry_n;
    wire [4:0] cr_n;
    wire [8:0] ly_n;
    wire eol, eof;

    clockgen u_clk (
        .clk(clk), .rst_n(rst_n),
        .dot_ce(dot_ce), .char_ce(char_ce), .phi0(phi0),
        .char_x(char_x), .raster_y(raster_y),
        .char_row(char_row), .line_y(line_y),
        .char_x_next(cx_n), .raster_y_next(ry_n),
        .char_row_next(cr_n), .line_y_next(ly_n),
        .eol(eol), .eof(eof)
    );

    // -- Adresse der naechsten Zeichenposition -------------------------------
    wire [15:0] vaddr;
    video_addr u_va (
        .char_row(cr_n), .char_x(cx_n), .page2(1'b0), .addr(vaddr)
    );

    wire in_text = (cx_n < COLS) && (cr_n < ROWS);

    // -- Bildschirmspeicher --------------------------------------------------
    wire [7:0] vdata;
    textram #(.INIT_FILE("rtl/screen_a2.hex")) u_ram (
        .clk(clk),
        .a_addr(vaddr[9:0]), .a_dout(vdata),
        .b_addr(10'd0), .b_din(8'd0), .b_we(1'b0), .b_dout()
    );

    // -- Zeichencode und Darstellungsart -------------------------------------
    // Apple ordnet die 64 Zeichen anders als ASCII:
    //   Code $00-$1F -> ASCII $40-$5F,  Code $20-$3F -> ASCII $20-$3F
    // Der Zeichengenerator ist ASCII-basiert (Index = ASCII - $20),
    // also Bit 5 invertieren.
    wire [5:0] a2_code  = vdata[5:0];
    wire [5:0] cg_index = a2_code ^ 6'b100000;
    wire       inverse  = (vdata[7:6] == 2'b00);
    wire       flashing = (vdata[7:6] == 2'b01);

    wire [4:0] slice;
    chargen u_cg (
        .clk(clk), .code(in_text ? cg_index : 6'd0),
        .raster_y(ry_n), .slice(slice)
    );

    // Invers-Kennzeichen synchron zum Slice halten
    reg inv_d;
    always @(posedge clk) inv_d <= inverse & in_text;

    reg inv_q;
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

    // -- Erwartungswert unabhaengig berechnen --------------------------------
    reg [7:0] cg  [0:511];
    reg [7:0] scr [0:1023];
    integer r, c, ry, b;
    integer expected_white = 0;
    integer hole_bytes_seen = 0;
    reg [15:0] a;
    reg [5:0]  idx;
    reg [7:0]  byte_v;

    initial begin
        $readmemh("rtl/chargen.hex", cg);
        $readmemh("rtl/screen_a2.hex", scr);
        for (r = 0; r < ROWS; r = r + 1)
            for (c = 0; c < COLS; c = c + 1) begin
                a      = (r % 8) * 16'h80 + (r / 8) * 16'h28 + c;
                byte_v = scr[a];
                idx    = byte_v[5:0] ^ 6'b100000;
                if (byte_v[7:6] == 2'b00) begin
                    // Invers: die Zelle ist 7 Punkte breit, nicht 5. Die
                    // beiden Luecken-Dots werden mit invertiert, deshalb
                    // stehen inverse Bloecke auf dem Apple II nahtlos
                    // nebeneinander.
                    for (ry = 0; ry < 8; ry = ry + 1) begin
                        expected_white = expected_white + 2;   // Luecke
                        for (b = 0; b < 5; b = b + 1)
                            if (!cg[idx*8 + ry][b]) expected_white = expected_white + 1;
                    end
                end else begin
                    for (ry = 0; ry < 8; ry = ry + 1)
                        for (b = 0; b < 5; b = b + 1)
                            if (cg[idx*8 + ry][b]) expected_white = expected_white + 1;
                end
                if (byte_v == 8'hDB) hole_bytes_seen = hole_bytes_seen + 1;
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

        fh = $fopen("sim/frame_m4.pgm", "w");
        $fwrite(fh, "P2\n%0d %0d\n255\n", DOTS_PER_LINE, LINES_PER_FRAME);
        for (i = 0; i < LINES_PER_FRAME*DOTS_PER_LINE; i = i + 1) begin
            $fwrite(fh, "%0d ", frame[i]);
            if ((i % DOTS_PER_LINE) == DOTS_PER_LINE-1) $fwrite(fh, "\n");
        end
        $fclose(fh);

        $display("");
        $display("=== M4b Textseite im Videopfad ===");
        $display("");
        $display("  Bild geschrieben        : sim/frame_m4.pgm");
        $display("  sichtbarer Bereich      : %0d Dots  (erwartet %0d)",
                 visible_dots, COLS*7*ROWS*8);
        $display("  gesetzte Punkte gezaehlt: %0d", white_dots);
        $display("  unabhaengig berechnet   : %0d", expected_white);
        $display("  Screen-Hole-Bytes sichtbar: %0d  (erwartet 0)", hole_bytes_seen);
        $display("");

        check(visible_dots == COLS*7*ROWS*8, "sichtbarer Bereich 40x24");
        check(white_dots == expected_white,
              "jeder Punkt an der richtigen Adresse gelesen");
        check(hole_bytes_seen == 0, "keine Screen Holes im Bild");

        $display("");
        if (errors == 0) $display("  M4b BESTANDEN");
        else             $display("  M4b FEHLGESCHLAGEN: %0d Fehler", errors);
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
