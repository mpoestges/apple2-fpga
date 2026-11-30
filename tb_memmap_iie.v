`timescale 1ns/1ps
// Speicherplan des IIe: Baenke, Schalter, ROM-Einblendung
module tb_memmap_iie;
    reg clk = 0;
    always #34.92 clk = ~clk;
    reg rst_n = 0;
    reg [15:0] a = 0;
    reg        we = 0;
    reg [7:0]  din = 0;
    wire [7:0] dout;
    reg        acc = 0;

    memmap_iie u (
        .clk(clk), .rst_n(rst_n),
        .c_addr(a), .c_we(we), .c_din(din), .c_dout(dout),
        .c_access(acc), .phase(4'd0),
        .v_addr(16'h0400), .v_main(), .v_aux(),
        .io_sel(), .io_dout(8'hAA), .s6_reg(), .s7_reg(),
        .sw_80col(), .sw_altchar(), .sw_80store(), .sw_dhires(),
        .sw_page2(), .sw_text(), .sw_mixed(), .sw_hires(),
        .kbd_data(8'h00), .kbd_akd(1'b0)
    );

    integer errors = 0;
    task check(input cond, input [500:0] name);
        begin
            if (cond) $display("  PASS  %0s", name);
            else begin $display("  FAIL  %0s", name); errors = errors + 1; end
        end
    endtask

    task schreib(input [15:0] adr, input [7:0] wert);
        begin
            @(negedge clk); a = adr; din = wert; we = 1; acc = 1;
            @(negedge clk); we = 0; acc = 0;
        end
    endtask

    reg [7:0] gelesen;
    task lies(input [15:0] adr);
        begin
            @(negedge clk); a = adr; we = 0; acc = 1;
            @(negedge clk); acc = 0;
            @(negedge clk); gelesen = dout;
        end
    endtask

    initial begin
        repeat (5) @(posedge clk); rst_n = 1; repeat (5) @(posedge clk);
        $display("");
        $display("=== Speicherplan des Apple IIe ===");
        $display("");

        // -- Hauptbank und Zusatzbank -------------------------------------
        schreib(16'h1000, 8'h11);          // in die Hauptbank
        schreib(16'hC005, 8'h00);          // RAMWRT an
        schreib(16'h1000, 8'h22);          // jetzt in die Zusatzbank
        schreib(16'hC004, 8'h00);          // RAMWRT aus
        lies(16'h1000);
        check(gelesen == 8'h11, "ohne RAMRD kommt die Hauptbank");
        schreib(16'hC003, 8'h00);          // RAMRD an
        lies(16'h1000);
        check(gelesen == 8'h22, "mit RAMRD kommt die Zusatzbank");
        schreib(16'hC002, 8'h00);          // RAMRD aus

        // -- Nullseite folgt ALTZP, nicht RAMRD ---------------------------
        schreib(16'h0050, 8'h33);
        schreib(16'hC009, 8'h00);          // ALTZP an
        schreib(16'h0050, 8'h44);
        lies(16'h0050);
        check(gelesen == 8'h44, "ALTZP legt die Nullseite um");
        schreib(16'hC008, 8'h00);          // ALTZP aus
        lies(16'h0050);
        check(gelesen == 8'h33, "ohne ALTZP wieder die Hauptbank");

        // -- 80STORE: Textseite folgt PAGE2 -------------------------------
        schreib(16'h0400, 8'h55);          // Hauptbank
        schreib(16'hC001, 8'h00);          // 80STORE an
        schreib(16'hC055, 8'h00);          // PAGE2 an
        schreib(16'h0400, 8'h66);          // jetzt Zusatzbank
        lies(16'h0400);
        check(gelesen == 8'h66, "80STORE mit PAGE2 schreibt in die Zusatzbank");
        schreib(16'hC054, 8'h00);          // PAGE2 aus
        lies(16'h0400);
        check(gelesen == 8'h55, "ohne PAGE2 wieder die Hauptbank");
        lies(16'h1000);
        check(gelesen == 8'h11, "80STORE gilt nur fuer die Textseite");
        schreib(16'hC000, 8'h00);          // 80STORE aus

        // -- Festwertspeicher ---------------------------------------------
        lies(16'hFFFC);
        check(gelesen == 8'h62, "Reset-Vektor aus dem EF-ROM");
        lies(16'hFBB3);
        check(gelesen == 8'h06, "Kennung IIe bei $FBB3");
        lies(16'hFBC0);
        check(gelesen == 8'hE0, "Kennung enhanced bei $FBC0");

        // -- Karten und eigenes ROM ---------------------------------------
        lies(16'hC600);
        check(gelesen == 8'hA2, "ohne INTCXROM meldet sich die Disk-II-Karte");
        schreib(16'hC007, 8'h00);          // INTCXROM an
        lies(16'hC600);
        check(gelesen != 8'hA2, "mit INTCXROM kommt das eigene ROM");
        schreib(16'hC006, 8'h00);          // INTCXROM aus

        // -- Zurueckgelesene Schalter -------------------------------------
        schreib(16'hC003, 8'h00);          // RAMRD an
        lies(16'hC013);
        check(gelesen[7] == 1'b1, "$C013 meldet RAMRD an");
        schreib(16'hC002, 8'h00);
        lies(16'hC013);
        check(gelesen[7] == 1'b0, "$C013 meldet RAMRD aus");
        schreib(16'hC00D, 8'h00);          // 80COL an
        lies(16'hC01F);
        check(gelesen[7] == 1'b1, "$C01F meldet achtzig Zeichen");

        // -- Language Card -------------------------------------------------
        lies(16'hC083); lies(16'hC083);    // zweimal lesen gibt Schreibrecht
        schreib(16'hD000, 8'h77);
        lies(16'hD000);
        check(gelesen == 8'h77, "Language Card: geschrieben und zurueckgelesen");
        lies(16'hC082);                    // wieder ROM
        lies(16'hD000);
        check(gelesen != 8'h77, "nach $C082 kommt wieder das ROM");

        $display("");
        if (errors == 0) $display("  BESTANDEN");
        else             $display("  FEHLGESCHLAGEN: %0d Fehler", errors);
        $finish;
    end
endmodule
