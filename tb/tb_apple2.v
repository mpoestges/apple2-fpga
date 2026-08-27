`timescale 1ns/1ps
// ---------------------------------------------------------------------------
// M8 - Die komplette Maschine
//
// Der 6502 startet aus dem Reset, holt den Vektor bei $FFFC, springt in das
// Bring-up-ROM und arbeitet es ab. Die Testbench spielt dabei Tastatur und
// schreibt zwei Bilder heraus:
//
//   sim/frame_m8_boot.pgm     nach dem Start - Banner und Prompt
//   sim/frame_m8_typed.pgm    nachdem getippt wurde
//
// Ausserdem wird der Bildschirmspeicher als Text ausgegeben. Das ist beim
// Debuggen schneller als ein Blick ins Bild und zeigt die Verwuerfelung
// gleich mit auf.
// ---------------------------------------------------------------------------
`default_nettype none

module tb_apple2;

    localparam real MASTER_PERIOD = 69.8413;
    localparam real PS2_HALF      = 40_000.0;
    localparam DOTS_PER_LINE   = 455;
    localparam LINES_PER_FRAME = 262;

    reg clk = 0, rst_n = 0;
    always #(MASTER_PERIOD/2.0) clk = ~clk;

    reg ps2_clk = 1, ps2_dat = 1;

    wire sync_n, video;
    wire [15:0] cpu_ab;
    wire [7:0]  cpu_di, cpu_do;
    wire        cpu_we, cpu_ce, text_mode, page2;

    apple2_top dut (
        .clk(clk), .rst_n(rst_n),
        .ps2_clk(ps2_clk), .ps2_dat(ps2_dat),
        .sync_n(sync_n), .video(video),
        .cpu_ab(cpu_ab), .cpu_di(cpu_di), .cpu_do(cpu_do),
        .cpu_we(cpu_we), .cpu_ce(cpu_ce),
        .text_mode(text_mode), .page2(page2)
    );

    integer errors = 0;
    task check(input cond, input [511:0] name);
        begin
            if (cond) $display("  PASS  %0s", name);
            else begin $display("  FAIL  %0s", name); errors = errors + 1; end
        end
    endtask

    // -- Die Testbench spielt Tastatur ---------------------------------------
    task ps2_send(input [7:0] b);
        integer i;
        reg par;
        begin
            par = ~^b;
            ps2_dat = 1'b0;  #PS2_HALF;
            ps2_clk = 1'b0;  #PS2_HALF;  ps2_clk = 1'b1;
            for (i = 0; i < 8; i = i + 1) begin
                ps2_dat = b[i];  #PS2_HALF;
                ps2_clk = 1'b0;  #PS2_HALF;  ps2_clk = 1'b1;
            end
            ps2_dat = par;   #PS2_HALF;
            ps2_clk = 1'b0;  #PS2_HALF;  ps2_clk = 1'b1;
            ps2_dat = 1'b1;  #PS2_HALF;
            ps2_clk = 1'b0;  #PS2_HALF;  ps2_clk = 1'b1;
            #PS2_HALF;
        end
    endtask

    task press(input [7:0] sc);
        begin
            ps2_send(sc);
            ps2_send(8'hF0);
            ps2_send(sc);
        end
    endtask

    // -- Beobachter: Reset-Vektor und ROM-Einsprung --------------------------
    reg saw_fffc = 0, saw_fffd = 0, saw_f800 = 0;
    integer writes_0400 = 0;
    always @(posedge clk) begin
        if (rst_n && cpu_ce) begin
            if (cpu_ab == 16'hFFFC) saw_fffc <= 1;
            if (cpu_ab == 16'hFFFD) saw_fffd <= 1;
            if (cpu_ab == 16'hF800) saw_f800 <= 1;
            if (cpu_we && cpu_ab >= 16'h0400 && cpu_ab <= 16'h07FF)
                writes_0400 = writes_0400 + 1;
        end
    end

    // -- Bildaufzeichnung -----------------------------------------------------
    reg [7:0] frame [0:LINES_PER_FRAME*DOTS_PER_LINE-1];
    integer px = 0, capturing = 0;
    integer white_dots = 0;

    always @(posedge clk) begin
        if (rst_n && capturing) begin
            if (dut.dot_ce && px < LINES_PER_FRAME*DOTS_PER_LINE) begin
                if (!sync_n)    frame[px] = 8'd0;
                else if (video) begin frame[px] = 8'd255; white_dots = white_dots + 1; end
                else            frame[px] = 8'd64;
                px = px + 1;
            end
        end
    end

    integer fh, i;
    task grab_frame(input [1023:0] fname);
        begin
            px = 0; white_dots = 0;
            wait (dut.line_y == 0 && dut.char_x == 0);
            @(posedge clk);
            capturing = 1;
            wait (px == LINES_PER_FRAME*DOTS_PER_LINE);
            capturing = 0;
            fh = $fopen(fname, "w");
            $fwrite(fh, "P2\n%0d %0d\n255\n", DOTS_PER_LINE, LINES_PER_FRAME);
            for (i = 0; i < LINES_PER_FRAME*DOTS_PER_LINE; i = i + 1) begin
                $fwrite(fh, "%0d ", frame[i]);
                if ((i % DOTS_PER_LINE) == DOTS_PER_LINE-1) $fwrite(fh, "\n");
            end
            $fclose(fh);
        end
    endtask

    // -- Bildschirmspeicher als Text ausgeben --------------------------------
    integer r, c;
    reg [15:0] a;
    reg [7:0]  b;
    reg [7:0]  ch;
    task dump_screen;
        begin
            for (r = 0; r < 24; r = r + 1) begin
                $write("  %2d |", r);
                for (c = 0; c < 40; c = c + 1) begin
                    a  = (r % 8) * 16'h80 + (r / 8) * 16'h28 + c;
                    b  = dut.u_mem.ram[16'h0400 + a];
                    ch = (b[5:0] ^ 6'b100000) + 8'h20;
                    if (ch < 8'h20 || ch > 8'h7E) ch = 8'h3F;
                    $write("%0s", ch);
                end
                $write("|\n");
            end
        end
    endtask

    // -- Zeichen im Bildschirmspeicher suchen --------------------------------
    function integer find_char(input [7:0] want);
        integer rr, cc, n;
        reg [15:0] aa;
        begin
            n = 0;
            for (rr = 0; rr < 24; rr = rr + 1)
                for (cc = 0; cc < 40; cc = cc + 1) begin
                    aa = (rr % 8) * 16'h80 + (rr / 8) * 16'h28 + cc;
                    if (dut.u_mem.ram[16'h0400 + aa] == want) n = n + 1;
                end
            find_char = n;
        end
    endfunction

    localparam SC_H = 8'h33, SC_E = 8'h24, SC_L = 8'h4B, SC_O = 8'h44;
    localparam SC_ENTER = 8'h5A;

    integer prompts_before, prompts_after;

    initial begin
        repeat (20) @(posedge clk);
        rst_n = 1;

        $display("");
        $display("=== M8 Die komplette Maschine ===");
        $display("");

        // Dem ROM Zeit geben: Bildschirm loeschen und Banner schreiben
        repeat (400_000) @(posedge clk);

        check(saw_fffc && saw_fffd, "CPU holt den Reset-Vektor bei $FFFC/$FFFD");
        check(saw_f800,             "CPU springt nach $F800 ins ROM");
        check(writes_0400 > 900,    "ROM beschreibt die Textseite");

        $display("");
        $display("  Bildschirm nach dem Start:");
        dump_screen();

        grab_frame("sim/frame_m8_boot.pgm");
        $display("");
        $display("  sim/frame_m8_boot.pgm geschrieben, %0d gesetzte Punkte", white_dots);

        prompts_before = find_char(8'hDD);
        check(prompts_before >= 1,  "Prompt ']' steht auf dem Bildschirm");
        check(find_char(8'hC1) >= 1, "Banner enthaelt 'A'");
        check(text_mode,            "ROM hat den Textmodus eingeschaltet");
        check(!page2,               "ROM hat Seite 1 gewaehlt");

        // -- Tippen ----------------------------------------------------------
        press(SC_H);
        press(SC_E);
        press(SC_L);
        press(SC_L);
        press(SC_O);
        press(SC_ENTER);
        repeat (200_000) @(posedge clk);

        $display("");
        $display("  Bildschirm nach der Eingabe:");
        dump_screen();

        grab_frame("sim/frame_m8_typed.pgm");
        $display("");
        $display("  sim/frame_m8_typed.pgm geschrieben, %0d gesetzte Punkte", white_dots);
        $display("");

        check(find_char(8'hC8) >= 1, "getipptes 'H' erscheint auf dem Bildschirm");
        check(find_char(8'hC5) >= 1, "getipptes 'E' erscheint auf dem Bildschirm");
        check(find_char(8'hCF) >= 1, "getipptes 'O' erscheint auf dem Bildschirm");
        prompts_after = find_char(8'hDD);
        check(prompts_after > prompts_before,
              "Return erzeugt eine neue Zeile mit neuem Prompt");

        $display("");
        if (errors == 0) $display("  M8 BESTANDEN - die Maschine laeuft");
        else             $display("  M8 FEHLGESCHLAGEN: %0d Fehler", errors);
        $display("");
        $finish;
    end

    initial begin
        #400_000_000;
        $display("  FAIL  Timeout");
        $finish;
    end

endmodule

`default_nettype wire
