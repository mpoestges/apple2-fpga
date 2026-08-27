// ---------------------------------------------------------------------------
// M1 Verifikation - selbstpruefend
//
// Kriterien aus dem Meilensteindokument:
//   - pro Zeile exakt 65 Zeichenzeiten
//   - pro Bild exakt 262 Zeilen
//   - ein Bild = 262 * 65 = 17030 Zeichentakte
//   - Phi0 = Master / 14
//   - char_ce ist exakt 1 Master-Takt breit
// ---------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module tb_clockgen;

    // 14,31818 MHz -> Periode 69,8413 ns
    localparam real MASTER_PERIOD = 69.8413;

    reg clk = 0, rst_n = 0;
    always #(MASTER_PERIOD/2.0) clk = ~clk;

    wire        dot_ce, char_ce, phi0;
    wire [6:0]  char_x;
    wire [2:0]  raster_y;
    wire [4:0]  char_row;
    wire [8:0]  line_y;
    wire        eol, eof;

    clockgen dut (
        .clk(clk), .rst_n(rst_n),
        .dot_ce(dot_ce), .char_ce(char_ce), .phi0(phi0),
        .char_x(char_x), .raster_y(raster_y),
        .char_row(char_row), .line_y(line_y),
        .char_x_next(), .raster_y_next(),
        .char_row_next(), .line_y_next(),
        .eol(eol), .eof(eof)
    );

    integer errors = 0;
    task check(input cond, input [511:0] name);
        begin
            if (cond) $display("  PASS  %0s", name);
            else begin $display("  FAIL  %0s", name); errors = errors + 1; end
        end
    endtask

    // -- Messgroessen --------------------------------------------------------
    integer chars_this_line = 0;
    integer lines_this_frame = 0;
    integer chars_this_frame = 0;
    integer master_ticks = 0;
    integer char_ce_width = 0;

    integer line_char_min = 9999, line_char_max = 0;
    integer frame_line_count = 0;
    integer frame_char_count = 0;
    integer frames_done = 0;
    integer measuring = 0;
    integer lines_measured = 0;

    // Phi0-Periodenmessung
    real phi0_t0 = 0, phi0_period = 0;
    integer phi0_edges = 0;

    always @(posedge clk) begin
        if (rst_n) begin
            master_ticks = master_ticks + 1;
            if (char_ce) char_ce_width = char_ce_width + 1;
            else         char_ce_width = 0;
            if (char_ce_width > 1) begin
                $display("  FAIL  char_ce laenger als 1 Master-Takt");
                errors = errors + 1;
            end
        end
    end

    always @(posedge clk) begin
        if (rst_n && char_ce && measuring) begin
            chars_this_line  = chars_this_line + 1;
            chars_this_frame = chars_this_frame + 1;

            if (eol) begin
                // erste Zeile nach Messbeginn kann angeschnitten sein
                if (lines_measured > 0) begin
                    if (chars_this_line < line_char_min) line_char_min = chars_this_line;
                    if (chars_this_line > line_char_max) line_char_max = chars_this_line;
                end
                lines_measured   = lines_measured + 1;
                chars_this_line  = 0;
                lines_this_frame = lines_this_frame + 1;

                if (eof) begin
                    frame_line_count = lines_this_frame;
                    frame_char_count = chars_this_frame;
                    lines_this_frame = 0;
                    chars_this_frame = 0;
                    frames_done      = frames_done + 1;
                end
            end
        end
    end

    always @(posedge phi0) begin
        if (rst_n) begin
            phi0_edges = phi0_edges + 1;
            if (phi0_edges == 10) phi0_t0 = $realtime;
            if (phi0_edges == 110) phi0_period = ($realtime - phi0_t0) / 100.0;
        end
    end

    // -- Ablauf --------------------------------------------------------------
    initial begin
        $dumpfile("sim/tb_clockgen.vcd");
        $dumpvars(0, tb_clockgen);

        repeat (10) @(posedge clk);
        rst_n = 1;

        // auf Bildanfang synchronisieren, dann messen
        @(posedge clk);
        wait (eof && char_ce);
        @(posedge clk);
        measuring = 1;

        wait (frames_done == 2);
        @(posedge clk);
        measuring = 0;

        $display("");
        $display("=== M1 Taktkette ===");
        $display("");
        $display("  Zeichenzeiten pro Zeile : min %0d / max %0d  (erwartet 65)",
                 line_char_min, line_char_max);
        $display("  Zeilen pro Bild         : %0d  (erwartet 262)", frame_line_count);
        $display("  Zeichentakte pro Bild   : %0d  (erwartet 17030)", frame_char_count);
        $display("  Phi0-Periode            : %.4f ns  (erwartet %.4f)",
                 phi0_period, MASTER_PERIOD*14.0);
        $display("  Phi0-Frequenz           : %.6f MHz  (erwartet 1.022727)",
                 1000.0/phi0_period);
        $display("");

        check(line_char_min == 65 && line_char_max == 65, "65 Zeichenzeiten pro Zeile");
        check(frame_line_count == 262,                    "262 Zeilen pro Bild");
        check(frame_char_count == 262*65,                 "17030 Zeichentakte pro Bild");
        check(phi0_period > MASTER_PERIOD*14.0 - 0.01 &&
              phi0_period < MASTER_PERIOD*14.0 + 0.01,    "Phi0 = Master / 14");
        check((1000.0/phi0_period) > 1.0217 &&
              (1000.0/phi0_period) < 1.0237,              "Phi0 = 1,0227 MHz +/- 0,1%");

        $display("");
        if (errors == 0) $display("  M1 BESTANDEN");
        else             $display("  M1 FEHLGESCHLAGEN: %0d Fehler", errors);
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
