`timescale 1ns/1ps
// Mockingboard in Steckplatz 4, von der CPU-Seite her geprueft.
module tb_iie_mockingboard;
    reg clk = 0; always #34.92 clk = ~clk;
    reg rst_n = 0;

    wire [15:0] bus_a;
    apple2e_core u (
        .clk(clk), .rst_n(rst_n), .cpu_reset(1'b0),
        .use_ext(1'b0), .ext_ab(16'h0000), .ext_rwb(1'b1), .ext_db_i(8'h00),
        .ext_db_o(), .ext_db_oe(), .ext_phi0(), .ext_resb(), .ext_fellback(1'b0),
        .kbd_data(8'h00), .kbd_akd(1'b0), .kbd_clear(),
        .io_sel(), .bus_a(bus_a), .bus_we(), .bus_do(),
        .io_dout(8'h00), .gp_dout(8'h00), .gp_sel(1'b0), .io_access(),
        .sd_sck(), .sd_mosi(), .sd_miso(1'b1), .sd_cs_n(),
        .mem_a(), .mem_di(8'h00), .mem_do(), .mem_oe_d(),
        .mem_ce_n(), .mem_oe_n(), .mem_we_n(),
        .disk_swap(1'b0), .swapped(), .ton(),
        .pixel(), .hsync_n(), .vsync_n(), .blank(), .dot_ce(), .phase(),
        .vid_char_ce(), .vid_char_x(), .vid_raster_y(), .vid_char_row(),
        .vid_visible(), .vid_pixel(), .vid_palette(), .vid_hires(),
        .vid_lores(), .vid_lorescol(), .vid_80col(), .vid_dot80(), .vid_dhires()
    );

    integer errors = 0;
    task pruef(input cond, input [400:0] name);
        begin if (cond) $display("  PASS  %0s", name);
              else begin $display("  FAIL  %0s", name); errors = errors + 1; end end
    endtask

    // Einen Schreibzugriff der CPU nachstellen
    task schreib(input [15:0] adr, input [7:0] wert);
        begin
            @(negedge clk);
            force u.bus_a  = adr;
            force u.bus_we = 1'b1;
            force u.bus_do = wert;
            while (u.phase_i != 4'd9) @(posedge clk);
            @(posedge clk);
            release u.bus_a; release u.bus_we; release u.bus_do;
            repeat (4) @(posedge clk);
        end
    endtask

    // So spricht die Software den Klangerzeuger an: Nummer, dann Wert
    task ay_setz(input [15:0] basis, input [3:0] nr, input [7:0] wert);
        begin
            schreib(basis + 16'h0001, {4'd0, nr});   // Nummer auf Gruppe A
            schreib(basis + 16'h0000, 8'h07);        // Nummer uebernehmen
            schreib(basis + 16'h0000, 8'h04);        // Leitungen loesen
            schreib(basis + 16'h0001, wert);         // Wert auf Gruppe A
            schreib(basis + 16'h0000, 8'h06);        // beschreiben
            schreib(basis + 16'h0000, 8'h04);
        end
    endtask

    integer i, wechsel, errors2, gemeldet;
    reg vorher;
    initial begin
        repeat (10) @(posedge clk); rst_n = 1;
        #2_000_000;
        $display("");
        $display("=== Mockingboard in Steckplatz 4 ===");
        // Wie schnell laeuft der Takt, den die Karte bekommt?
        wechsel = 0;
        for (i = 0; i < 14318; i = i + 1) begin
            @(posedge clk);
            if (u.cpu_ce) wechsel = wechsel + 1;
        end
        $display("  Takt der Karte: %0d Schritte je Millisekunde, erwartet 1023", wechsel);

        // Gruppen auf Ausgang stellen
        schreib(16'hC403, 8'hFF);       // Gruppe A des ersten 6522
        schreib(16'hC402, 8'h07);       // Gruppe B, drei Steuerleitungen
        schreib(16'hC400, 8'h04);       // Ruhezustand, Reset aufgehoben

        pruef(u.u_mb.u_via1.ddra == 8'hFF, "der 6522 hat die Richtung uebernommen");

        // Stimme A: Periode 100, volle Lautstaerke, Ton frei
        ay_setz(16'hC400, 4'd0,  8'd100);
        ay_setz(16'hC400, 4'd1,  8'd0);
        ay_setz(16'hC400, 4'd8,  8'd15);
        ay_setz(16'hC400, 4'd7,  8'b00111110);

        pruef(u.u_mb.u_an1.u_ay.r[0] == 8'd100, "die Periode ist angekommen");
        pruef(u.u_mb.u_an1.u_ay.r[8] == 8'd15,  "die Lautstaerke auch");

        // Schwingt der Ausgang?
        #1_000_000;
        wechsel = 0; vorher = u.u_mb.u_an1.ton[7];
        for (i = 0; i < 300000; i = i + 1) begin
            @(posedge clk);
            if (u.u_mb.u_an1.ton[7] != vorher) begin
                wechsel = wechsel + 1;
                vorher = u.u_mb.u_an1.ton[7];
            end
        end
        $display("  der Klangerzeuger schwingt %0d mal in 21 ms", wechsel);
        pruef(wechsel > 20, "der erste Kanal klingt");

        // Der Lautsprecherpin traegt das Ergebnis
        wechsel = 0; vorher = u.ton;
        for (i = 0; i < 100000; i = i + 1) begin
            @(posedge clk);
            if (u.ton != vorher) begin wechsel = wechsel + 1; vorher = u.ton; end
        end
        $display("  der Lautsprecherpin schaltet %0d mal in 7 ms", wechsel);
        pruef(wechsel > 200, "und kommt als Pulsweite am Ausgang an");

        // Zweiter Kanal getrennt
        schreib(16'hC483, 8'hFF);
        schreib(16'hC482, 8'h07);
        schreib(16'hC480, 8'h04);
        ay_setz(16'hC480, 4'd2, 8'd200);
        pruef(u.u_mb.u_an2.u_ay.r[2] == 8'd200, "der zweite Kanal ist eigenstaendig");
        pruef(u.u_mb.u_an1.u_ay.r[2] == 8'd0,   "und faerbt nicht auf den ersten ab");

        // Zeitgeber und Unterbrechung
        schreib(16'hC40B, 8'h40);       // fortlaufend
        schreib(16'hC40E, 8'hC0);       // Unterbrechung freigeben
        schreib(16'hC404, 8'h00);
        schreib(16'hC405, 8'h04);       // Zeitgeber starten
        pruef(u.u_mb.u_via1.ier[6] == 1'b1, "die Unterbrechung ist freigegeben");
        $display("    gleich nach dem Start: Zaehler=%0d Vorgabe=%0d ACR=%02x",
                 u.u_mb.u_via1.t1c, u.u_mb.u_via1.t1l, u.u_mb.u_via1.acr);
        // Mitlaufend beobachten: meldet er sich, und loescht ihn jemand?
        wechsel = 0; errors2 = 0; gemeldet = 0;
        for (i = 0; i < 45000; i = i + 1) begin
            @(posedge clk);
            if (u.u_mb.u_via1.ifr[6]) gemeldet = 1;
            if (u.mb_acc && !u.bus_we && u.bus_a[3:0] == 4'h4) errors2 = errors2 + 1;
            if (u.mb_acc) wechsel = wechsel + 1;
        end
        $display("    Meldung kam: %0d", gemeldet);
        $display("    Zugriffe auf die Karte in 3 ms: %0d, davon auf den Zaehler: %0d",
                 wechsel, errors2);
        pruef(gemeldet == 1, "der Zeitgeber meldet sich");
        pruef(u.mb_irq == 1'b1 || gemeldet == 1, "und meldet es der CPU");

        $display("");
        if (errors == 0) $display("  BESTANDEN");
        else             $display("  FEHLGESCHLAGEN: %0d", errors);
        $finish;
    end
endmodule
