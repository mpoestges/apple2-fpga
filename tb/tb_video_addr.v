// ---------------------------------------------------------------------------
// M4a - Adressverwuerfelung isoliert pruefen
//
// Die Zeilenbasisadressen sind hier als Referenztabelle hinterlegt, damit
// die Berechnung gegen bekannte Werte geprueft wird und nicht gegen eine
// zweite Implementierung derselben Formel.
//
// Zusaetzlich wird geprueft, dass alle 960 sichtbaren Adressen verschieden
// sind und dass genau 64 Adressen im Bereich unbenutzt bleiben - die
// Screen Holes.
// ---------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module tb_video_addr;

    reg  [4:0]  char_row;
    reg  [6:0]  char_x;
    reg         page2;
    wire [15:0] addr;

    video_addr dut (
        .char_row(char_row), .char_x(char_x),
        .page2(page2), .addr(addr)
    );

    integer errors = 0;
    task check(input cond, input [511:0] name);
        begin
            if (cond) $display("  PASS  %0s", name);
            else begin $display("  FAIL  %0s", name); errors = errors + 1; end
        end
    endtask

    // Referenztabelle der Zeilenbasisadressen, Textseite 1.
    reg [15:0] ref_base [0:23];
    initial begin
        ref_base[ 0] = 16'h0400; ref_base[ 1] = 16'h0480;
        ref_base[ 2] = 16'h0500; ref_base[ 3] = 16'h0580;
        ref_base[ 4] = 16'h0600; ref_base[ 5] = 16'h0680;
        ref_base[ 6] = 16'h0700; ref_base[ 7] = 16'h0780;
        ref_base[ 8] = 16'h0428; ref_base[ 9] = 16'h04A8;
        ref_base[10] = 16'h0528; ref_base[11] = 16'h05A8;
        ref_base[12] = 16'h0628; ref_base[13] = 16'h06A8;
        ref_base[14] = 16'h0728; ref_base[15] = 16'h07A8;
        ref_base[16] = 16'h0450; ref_base[17] = 16'h04D0;
        ref_base[18] = 16'h0550; ref_base[19] = 16'h05D0;
        ref_base[20] = 16'h0650; ref_base[21] = 16'h06D0;
        ref_base[22] = 16'h0750; ref_base[23] = 16'h07D0;
    end

    integer r, c;
    integer base_ok = 1, span_ok = 1, uniq_ok = 1;
    reg [1023:0] used;             // 1024 Bit, ein Bit je Adresse
    integer used_count = 0;
    integer holes = 0;
    integer i;

    initial begin
        page2 = 0;
        used  = 0;

        // -- Zeilenbasisadressen gegen die Referenztabelle -------------------
        for (r = 0; r < 24; r = r + 1) begin
            char_row = r[4:0];
            char_x   = 0;
            #1;
            if (addr !== ref_base[r]) begin
                $display("  Zeile %0d: %04h erwartet, %04h berechnet",
                         r, ref_base[r], addr);
                base_ok = 0;
            end
        end

        // -- Alle 960 sichtbaren Adressen -----------------------------------
        for (r = 0; r < 24; r = r + 1)
            for (c = 0; c < 40; c = c + 1) begin
                char_row = r[4:0];
                char_x   = c[6:0];
                #1;
                if (addr < 16'h0400 || addr > 16'h07FF) span_ok = 0;
                if (used[addr - 16'h0400]) uniq_ok = 0;
                used[addr - 16'h0400] = 1'b1;
            end

        for (i = 0; i < 1024; i = i + 1)
            if (used[i]) used_count = used_count + 1;
            else         holes      = holes + 1;

        // -- Textseite 2 ------------------------------------------------------
        page2 = 1; char_row = 0; char_x = 0; #1;
        check(addr === 16'h0800, "Seite 2 beginnt bei $0800");
        page2 = 1; char_row = 23; char_x = 39; #1;
        check(addr === 16'h0BF7, "Seite 2 letzte Position $0BF7");

        $display("");
        $display("=== M4a Adressverwuerfelung ===");
        $display("");
        $display("  sichtbare Adressen  : %0d  (erwartet 960)", used_count);
        $display("  Screen Holes        : %0d  (erwartet 64)", holes);
        $display("");

        check(base_ok,            "alle 24 Zeilenbasisadressen korrekt");
        check(span_ok,            "alle Adressen innerhalb $0400-$07FF");
        check(uniq_ok,            "keine Adresse doppelt belegt");
        check(used_count == 960,  "960 sichtbare Positionen");
        check(holes == 64,        "64 Screen Holes frei");

        $display("");
        if (errors == 0) $display("  M4a BESTANDEN");
        else             $display("  M4a FEHLGESCHLAGEN: %0d Fehler", errors);
        $display("");
        $finish;
    end

endmodule

`default_nettype wire
