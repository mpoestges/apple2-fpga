// ---------------------------------------------------------------------------
// M5b - Videopfad durch den Arbiter
//
// Gegenueber M4 liegt jetzt der Speicher-Arbiter zwischen Bildschirmspeicher
// und Zeichengenerator, und das RAM ist einfach-portig wie im Original.
//
// Der eigentliche Test: die CPU schreibt waehrend des gesamten Bildaufbaus
// in jedem Zyklus nach Seite 2 ($0800), waehrend das Video Seite 1 anzeigt.
// Das Bild muss danach exakt so aussehen wie in M4b - Punkt fuer Punkt -
// und die Schreibvorgaenge muessen vollstaendig angekommen sein.
//
// Schreibt sim/frame_m5.pgm.
// ---------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module tb_video_m5;

    localparam real MASTER_PERIOD = 69.8413;
    localparam DOTS_PER_LINE   = 455;
    localparam LINES_PER_FRAME = 262;
    localparam COLS = 40, ROWS = 24;

    reg clk = 0, rst_n = 0;
    always #(MASTER_PERIOD/2.0) clk = ~clk;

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

    // -- Videoadresse --------------------------------------------------------
    wire [15:0] v_addr;
    video_addr u_va (
        .char_row(cr_n), .char_x(cx_n), .page2(1'b0), .addr(v_addr)
    );
    wire in_text = (cx_n < COLS) && (cr_n < ROWS);

    // -- CPU-Seite: schreibt dauernd nach Seite 2 ----------------------------
    reg  [15:0] c_addr = 16'h0800;
    reg  [7:0]  c_din  = 8'h00;
    reg         c_we   = 1'b0;
    wire [7:0]  c_data;

    // -- Arbiter und einfach-portiges RAM ------------------------------------
    wire [7:0]  v_data;
    wire [15:0] ram_addr;
    wire [7:0]  ram_din, ram_dout;
    wire        ram_we;

    mem_arb u_arb (
        .clk(clk), .rst_n(rst_n), .phase(phase),
        .v_addr(v_addr), .v_data(v_data),
        .c_addr(c_addr), .c_din(c_din), .c_we(c_we), .c_data(c_data),
        .ram_addr(ram_addr), .ram_din(ram_din),
        .ram_we(ram_we), .ram_dout(ram_dout)
    );

    reg [7:0] mem [0:4095];        // $0000-$0FFF
    reg [7:0] ram_dout_r;
    integer k;
    initial begin
        for (k = 0; k < 4096; k = k + 1) mem[k] = 8'hA0;
        $readmemh("rtl/screen_a2.hex", mem, 12'h400, 12'h7FF);
    end
    always @(posedge clk) begin
        if (ram_we) mem[ram_addr[11:0]] <= ram_din;
        ram_dout_r <= mem[ram_addr[11:0]];
    end
    assign ram_dout = ram_dout_r;

    // -- Zeichengenerator und Pixelschieber ----------------------------------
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

    wire h_blank, v_blank, visible, sync_n, video;
    video_sync u_vid (
        .clk(clk), .rst_n(rst_n), .dot_ce(dot_ce),
        .char_x(char_x), .raster_y(raster_y), .line_y(line_y),
        .pixel_in(pixel),
        .h_blank(h_blank), .v_blank(v_blank), .visible(visible),
        .sync_n(sync_n), .video(video)
    );

    // -- CPU-Aktivitaet: jeden Zyklus ein Schreibvorgang ---------------------
    integer writes = 0;
    reg [10:0] wcnt = 0;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            wcnt   <= 0;
            c_we   <= 1'b0;
        end else if (phase == 4'd8) begin
            // Adresse und Daten vor dem CPU-Zeitschlitz bereitstellen
            c_addr <= 16'h0800 + {5'b0, wcnt};
            c_din  <= wcnt[7:0] ^ 8'h5A;
            c_we   <= 1'b1;
        end else if (phase == 4'd10) begin
            c_we   <= 1'b0;
            wcnt   <= (wcnt == 11'd1023) ? 11'd0 : wcnt + 11'd1;
        end
    end

    always @(posedge clk)
        if (rst_n && ram_we) writes = writes + 1;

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
                    for (ry = 0; ry < 8; ry = ry + 1) begin
                        expected_white = expected_white + 2;
                        for (b = 0; b < 5; b = b + 1)
                            if (!cg[idx*8 + ry][b]) expected_white = expected_white + 1;
                    end
                end else begin
                    for (ry = 0; ry < 8; ry = ry + 1)
                        for (b = 0; b < 5; b = b + 1)
                            if (cg[idx*8 + ry][b]) expected_white = expected_white + 1;
                end
            end
    end

    // -- Phasenlage von char_ce dokumentieren --------------------------------
    reg [3:0] char_ce_phase = 4'hF;
    reg       phase_stable  = 1'b1;
    always @(posedge clk) begin
        if (rst_n && char_ce) begin
            if (char_ce_phase == 4'hF) char_ce_phase <= phase;
            else if (char_ce_phase != phase) phase_stable <= 1'b0;
        end
    end

    integer page2_errors = 0;

    // Abstand vom Video-Zugriff (Phase 2) bis zum naechsten char_ce.
    // Die Kette braucht 4 Takte: Adresse -> RAM -> v_data -> slice.
    integer cg_gap;

    initial begin
        repeat (10) @(posedge clk);
        rst_n = 1;

        wait (line_y == 0 && char_x == 0);
        @(posedge clk);
        capturing = 1;

        wait (px == LINES_PER_FRAME*DOTS_PER_LINE);
        capturing = 0;

        // Seite 2 pruefen: alles, was geschrieben wurde, muss dort stehen
        for (i = 0; i < 1024; i = i + 1)
            if (mem[12'h800 + i] !== ((i[7:0]) ^ 8'h5A)) page2_errors = page2_errors + 1;

        fh = $fopen("sim/frame_m5.pgm", "w");
        $fwrite(fh, "P2\n%0d %0d\n255\n", DOTS_PER_LINE, LINES_PER_FRAME);
        for (i = 0; i < LINES_PER_FRAME*DOTS_PER_LINE; i = i + 1) begin
            $fwrite(fh, "%0d ", frame[i]);
            if ((i % DOTS_PER_LINE) == DOTS_PER_LINE-1) $fwrite(fh, "\n");
        end
        $fclose(fh);

        $display("");
        $display("=== M5b Videopfad durch den Arbiter ===");
        $display("");
        cg_gap = (char_ce_phase - 2 + 14) % 14;
        $display("  char_ce liegt auf Phase : %0d  (Video-Zugriff bei 2)", char_ce_phase);
        $display("  Takte Video-Zugriff -> char_ce : %0d  (mindestens 4 noetig)", cg_gap);
        $display("  sichtbarer Bereich      : %0d Dots", visible_dots);
        $display("  gesetzte Punkte gezaehlt: %0d", white_dots);
        $display("  unabhaengig berechnet   : %0d", expected_white);
        $display("  CPU-Schreibvorgaenge    : %0d", writes);
        $display("  Fehler auf Seite 2      : %0d", page2_errors);
        $display("");

        check(phase_stable,                  "char_ce liegt phasenstarr zum CPU-Zyklus");
        check(cg_gap >= 4,                   "genug Takte vom Video-Zugriff bis char_ce");
        check(char_ce_phase < 4'd7,          "Video-Zugriff faellt in die Videohaelfte");
        check(visible_dots == COLS*7*ROWS*8, "sichtbarer Bereich 40x24");
        check(white_dots == expected_white,
              "Bild unveraendert trotz gleichzeitiger CPU-Zugriffe");
        check(writes > 15000,                "CPU hat in jedem Zyklus geschrieben");
        check(page2_errors == 0,             "alle CPU-Schreibvorgaenge angekommen");

        $display("");
        if (errors == 0) $display("  M5b BESTANDEN");
        else             $display("  M5b FEHLGESCHLAGEN: %0d Fehler", errors);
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
