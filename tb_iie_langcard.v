`timescale 1ns/1ps
// Language Card des IIe
//
// ProDOS verlagert sich selbst nach $D000 bis $FFFF und laeuft dann dort.
// Dafuer muss die Language Card genau arbeiten: zwei Lesezugriffe schalten
// das Schreiben frei, $D000 gibt es doppelt, und ALTZP waehlt dabei die
// Bank. Stimmt eines davon nicht, laeuft der Start durch und bricht erst
// zusammen, wenn ProDOS in den verlagerten Code springt.
module tb_iie_langcard;
    reg clk = 0;
    always #34.92 clk = ~clk;
    reg rst_n = 0;

    reg [15:0] a = 16'h0000;
    reg        we = 0, acc = 0;
    reg [7:0]  din = 8'h00;
    reg        vbl = 0;
    wire [7:0] dout;

    memmap_iie u (
        .clk(clk), .rst_n(rst_n),
        .c_addr(a), .c_we(we), .c_din(din), .c_dout(dout), .c_access(acc),
        .phase(4'd9), .v_addr(16'h0400), .v_main(), .v_aux(),
        .io_sel(), .io_dout(8'hFF), .v_blank(vbl), .s6_reg(), .s7_reg(),
        .sw_80col(), .sw_altchar(), .sw_80store(), .sw_dhires(), .sw_page2(),
        .sw_text(), .sw_mixed(), .sw_hires(),
        .kbd_data(8'h00), .kbd_akd(1'b0)
    );

    integer errors = 0;
    task pruef(input cond, input [400:0] name);
        begin if (cond) $display("  PASS  %0s", name);
              else begin $display("  FAIL  %0s", name); errors = errors + 1; end end
    endtask

    task schreib(input [15:0] adr, input [7:0] d);
        begin @(negedge clk); a = adr; din = d; we = 1; acc = 1;
              @(negedge clk); we = 0; acc = 0; @(negedge clk); end
    endtask
    task lies(input [15:0] adr, output [7:0] d);
        begin @(negedge clk); a = adr; we = 0; acc = 1;
              @(negedge clk); acc = 0; @(negedge clk); #1 d = dout; end
    endtask
    task schalter(input [15:0] adr);
        begin @(negedge clk); a = adr; we = 0; acc = 1;
              @(negedge clk); acc = 0; @(negedge clk); end
    endtask

    reg [7:0] d, r1, r2;
    initial begin
        repeat (5) @(posedge clk); rst_n = 1; repeat (5) @(posedge clk);
        $display("");
        $display("=== Language Card ===");

        // Nach dem Einschalten liegt dort das ROM
        lies(16'hD000, d);
        pruef(d != 8'hAA, "nach dem Einschalten antwortet das ROM");

        // $C08B zweimal lesen: RAM lesen UND schreiben, Bank 2
        schalter(16'hC08B);
        schalter(16'hC08B);
        schreib(16'hD000, 8'hAA);
        lies(16'hD000, d);
        pruef(d == 8'hAA, "nach zwei Lesezugriffen auf $C08B steht das Byte");

        // Ein einziger Lesezugriff darf das Schreiben NICHT freigeben
        schalter(16'hC08B);          // zuruecksetzen ueber einen Zwischenschritt
        schalter(16'hC088);
        schalter(16'hC08B);          // nur EINMAL
        schreib(16'hD000, 8'h55);
        lies(16'hD000, d);
        pruef(d == 8'hAA, "ein einzelner Lesezugriff gibt das Schreiben nicht frei");

        // Zweite Bank bei $D000
        schalter(16'hC083);
        schalter(16'hC083);
        schreib(16'hD000, 8'h11);
        lies(16'hD000, d);
        pruef(d == 8'h11, "die andere Bank laesst sich beschreiben");
        schalter(16'hC08B);
        schalter(16'hC08B);
        lies(16'hD000, d);
        pruef(d == 8'hAA, "und die erste hat ihren Wert behalten");

        // $E000 gibt es nur einmal - keine Bankumschaltung
        schreib(16'hE000, 8'h77);
        lies(16'hE000, d);
        pruef(d == 8'h77, "ab $E000 laesst sich schreiben");
        schalter(16'hC083);
        schalter(16'hC083);
        lies(16'hE000, d);
        pruef(d == 8'h77, "und $E000 ist in beiden Baenken dasselbe");

        // ALTZP: die Zusatzbank hat ihre eigene Language Card
        // $C000 bis $C00F schalten beim IIe NUR auf Schreibzugriff.
        // Ein Lesezugriff dorthin liefert die Tastatur und schaltet nichts.
        schreib(16'hC009, 8'h00);    // ALTZP ein
        schalter(16'hC08B);
        schalter(16'hC08B);
        schreib(16'hD000, 8'h99);
        lies(16'hD000, d);
        pruef(d == 8'h99, "in der Zusatzbank laesst sich schreiben");
        schreib(16'hC008, 8'h00);    // ALTZP aus
        lies(16'hD000, d);
        $display("    Hauptbank zeigt $%02X, erwartet $AA", d);
        pruef(d == 8'hAA, "die Hauptbank ist davon unberuehrt");

        // Und zurueck zum ROM
        schalter(16'hC082);
        lies(16'hD000, d);
        pruef(d != 8'hAA, "$C082 blendet das ROM wieder ein");

        // -- AUS DEM ROM LESEN, INS RAM SCHREIBEN ---------------------------
        //
        // So kopiert jedes System das ROM in die Language Card: $C081
        // schaltet das Lesen auf ROM und gibt zugleich das Schreiben frei.
        // Wer nur mit $C083 und $C08B prueft, bemerkt nie, wenn dabei
        // nichts ankommt - beide lesen RAM.
        $display("");
        $display("=== Kopieren des ROMs in die Language Card ===");

        schalter(16'hC081);
        schalter(16'hC081);
        lies(16'hD000, d);
        pruef(d != 8'h5A, "$C081 liest das ROM");
        schreib(16'hD000, 8'h5A);          // dabei ins RAM schreiben
        schalter(16'hC083);
        schalter(16'hC083);
        lies(16'hD000, d);
        $display("    nach dem Umschalten steht dort $%02X", d);
        pruef(d == 8'h5A, "und das Geschriebene ist im RAM angekommen");

        // Dasselbe im Bereich ab $E000
        schalter(16'hC081);
        schalter(16'hC081);
        schreib(16'hE123, 8'h3C);
        schalter(16'hC083);
        schalter(16'hC083);
        lies(16'hE123, d);
        pruef(d == 8'h3C, "auch oberhalb von $E000");

        // -- Haupt- und Zusatzbank im normalen Speicher ----------------------
        //
        // ProDOS legt auf einem IIe mit 128 KB eine RAM-Diskette in der
        // Zusatzbank an und schiebt dafuer staendig Daten hin und her.
        // RAMRD und RAMWRT muessen dabei GETRENNT wirken: Lesen aus der
        // einen Bank, Schreiben in die andere, ist der uebliche Fall.
        $display("");
        $display("=== Haupt- und Zusatzbank ===");

        schreib(16'hC004, 8'h00);    // RAMWRT aus
        schreib(16'hC002, 8'h00);    // RAMRD aus
        schreib(16'h4000, 8'h11);    // in die Hauptbank

        schreib(16'hC005, 8'h00);    // RAMWRT ein
        schreib(16'h4000, 8'h22);    // in die Zusatzbank
        lies(16'h4000, d);
        pruef(d == 8'h11, "beim Lesen kommt weiter die Hauptbank");

        schreib(16'hC003, 8'h00);    // RAMRD ein
        lies(16'h4000, d);
        pruef(d == 8'h22, "mit RAMRD die Zusatzbank");

        schreib(16'hC002, 8'h00);    // RAMRD aus
        schreib(16'hC004, 8'h00);    // RAMWRT aus
        lies(16'h4000, d);
        pruef(d == 8'h11, "und die Hauptbank hat ihren Wert behalten");

        // -- Nullseite und Stapel folgen ALTZP, nicht RAMRD ------------------
        //
        // Die Nullseite reicht bis $00FF, der Stapel bis $01FF. Alles
        // darueber ist gewoehnlicher Speicher und folgt RAMRD.
        schreib(16'h0050, 8'h33);
        schreib(16'hC003, 8'h00);    // RAMRD ein
        lies(16'h0050, d);
        pruef(d == 8'h33, "die Nullseite folgt RAMRD NICHT");
        schreib(16'hC002, 8'h00);

        schreib(16'hC009, 8'h00);    // ALTZP ein
        schreib(16'h0050, 8'h44);
        schreib(16'hC008, 8'h00);    // ALTZP aus
        lies(16'h0050, d);
        pruef(d == 8'h33, "wohl aber ALTZP");
        schreib(16'hC009, 8'h00);
        lies(16'h0050, d);
        pruef(d == 8'h44, "die Zusatz-Nullseite haelt ihren eigenen Wert");
        schreib(16'hC008, 8'h00);
        // Der Stapel ebenso
        schreib(16'h01F0, 8'h77);
        schreib(16'hC009, 8'h00);
        schreib(16'h01F0, 8'h88);
        schreib(16'hC008, 8'h00);
        lies(16'h01F0, d);
        pruef(d == 8'h77, "und der Stapel folgt ALTZP genauso");

        // -- 80STORE: der Textbereich folgt dann PAGE2 ----------------------
        schreib(16'hC000, 8'h00);    // 80STORE aus
        schreib(16'hC054, 8'h00);    // PAGE2 aus
        schreib(16'h0400, 8'h55);

        schreib(16'hC001, 8'h00);    // 80STORE ein
        schreib(16'hC055, 8'h00);    // PAGE2 ein - jetzt zaehlt die Zusatzbank
        schreib(16'h0400, 8'h66);
        schreib(16'hC054, 8'h00);    // PAGE2 aus
        lies(16'h0400, d);
        pruef(d == 8'h55, "mit 80STORE waehlt PAGE2 die Bank des Textbereichs");
        schreib(16'hC055, 8'h00);
        lies(16'h0400, d);
        pruef(d == 8'h66, "und die Zusatzbank haelt ihren eigenen Wert");
        schreib(16'hC054, 8'h00);
        schreib(16'hC000, 8'h00);

        // -- Was die Maschine auf Nachfrage meldet --------------------------
        //
        // Diese Rueckmeldungen gibt es auf dem II+ nicht. ProDOS fragt sie
        // auf einem IIe ab, bevor es sich in die Language Card verlagert -
        // meldet eine falsch, verlagert es sich an die falsche Stelle.
        $display("");
        $display("=== Rueckmeldungen bei $C011 bis $C01F ===");

        schreib(16'hC003, 8'h00);              // RAMRD ein
        lies(16'hC013, d); pruef(d[7] == 1'b1, "$C013 meldet RAMRD");
        schreib(16'hC002, 8'h00);
        lies(16'hC013, d); pruef(d[7] == 1'b0, "und wieder aus");

        schreib(16'hC005, 8'h00);              // RAMWRT ein
        lies(16'hC014, d); pruef(d[7] == 1'b1, "$C014 meldet RAMWRT");
        schreib(16'hC004, 8'h00);

        schreib(16'hC009, 8'h00);              // ALTZP ein
        lies(16'hC016, d); pruef(d[7] == 1'b1, "$C016 meldet ALTZP");
        schreib(16'hC008, 8'h00);

        schreib(16'hC001, 8'h00);              // 80STORE ein
        lies(16'hC018, d); pruef(d[7] == 1'b1, "$C018 meldet 80STORE");
        schreib(16'hC000, 8'h00);

        schalter(16'hC083);                    // zweite Bank
        schalter(16'hC083);
        lies(16'hC011, d); pruef(d[7] == 1'b1, "$C011 meldet die zweite Bank");
        lies(16'hC012, d); pruef(d[7] == 1'b1, "$C012 meldet: liest RAM");
        schalter(16'hC08B);                    // erste Bank
        schalter(16'hC08B);
        lies(16'hC011, d); pruef(d[7] == 1'b0, "und die erste Bank ebenso");
        schalter(16'hC082);                    // ROM
        lies(16'hC012, d); pruef(d[7] == 1'b0, "$C012 meldet: liest ROM");

        // Bildruecklauf - umgekehrt gemeldet
        vbl = 0;
        lies(16'hC019, d); pruef(d[7] == 1'b1, "$C019 ist gesetzt, solange Bild laeuft");
        vbl = 1;
        lies(16'hC019, d); pruef(d[7] == 1'b0, "und faellt im Ruecklauf");

        // -- Das interne $C3-ROM und sein Erweiterungsbereich ---------------
        //
        // Beim IIe liegt die 80-Zeichen-Firmware bei $C300. Ihr eigentlicher
        // Code steht aber bei $C800 bis $CFFF - und der wird erst
        // eingeblendet, wenn jemand $C3xx anspricht. Genau darueber
        // verschieben ProDOS und viele Spiele Daten in die Zusatzbank.
        //
        // Stimmt das nicht, springt die Firmware ins Leere.
        $display("");
        $display("=== Internes $C3-ROM und $C800 ===");

        schreib(16'hC00A, 8'h00);              // INTCXROM aus
        schreib(16'hC00C, 8'h00);              // 80STORE aus, Ruhe
        schalter(16'hCFFF);                    // Erweiterungsbereich loesen
        lies(16'hC800, d);
        pruef(d == 8'hFF, "nach $CFFF ist der Erweiterungsbereich leer");

        lies(16'hC300, d);                     // die Firmware anfassen
        lies(16'hC800, d);
        $display("    $C800 zeigt $%02X", d);
        pruef(d != 8'hFF, "ein Zugriff auf $C3xx blendet $C800 ein");

        // Und es muss das INTERNE ROM sein, nicht das einer Karte
        lies(16'hC800, d); r1 = d;
        lies(16'hC801, d); r2 = d;
        $display("    $C800/$C801 = $%02X $%02X", r1, r2);
        pruef(r1 == u.rom_cd[13'h0800] && r2 == u.rom_cd[13'h0801],
              "und zwar das interne, aus dem CD-ROM");

        // $CFFF schaltet ihn wieder ab
        schalter(16'hCFFF);
        lies(16'hC800, d);
        pruef(d == 8'hFF, "$CFFF loest ihn wieder");

        $display("");
        if (errors == 0) $display("  BESTANDEN");
        else             $display("  FEHLGESCHLAGEN: %0d", errors);
        $finish;
    end
endmodule
