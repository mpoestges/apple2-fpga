`timescale 1ns/1ps
// Spurenschreiber: Haelt er beim BRK-Vektor an, und steht die Vorgeschichte
// danach noch im Ring?
module tb_tracer;
    reg clk = 0; always #34.92 clk = ~clk;
    reg rst_n = 0, ce = 0;
    reg [15:0] a = 0; reg [7:0] d = 0; reg we = 0;
    reg [7:0] ra = 0; reg rsel = 0, rwe = 0; reg [7:0] rdi = 0;
    wire [7:0] rdo;

    tracer u (.clk(clk), .rst_n(rst_n), .ce(ce),
              .bus_a(a), .bus_d(d), .bus_we(we),
              .reg_a(ra), .reg_sel(rsel), .reg_we(rwe), .reg_di(rdi),
              .reg_do(rdo));

    integer errors = 0;
    task pruef(input cond, input [400:0] name);
        begin if (cond) $display("  PASS  %0s", name);
              else begin $display("  FAIL  %0s", name); errors = errors + 1; end end
    endtask
    task zyklus(input [15:0] adr, input [7:0] wert, input schreiben);
        begin @(negedge clk); a = adr; d = wert; we = schreiben; ce = 1;
              @(negedge clk); ce = 0; end
    endtask
    task lies(input [7:0] nr, output [15:0] adr, output [7:0] wert, output flag);
        begin
            @(negedge clk); ra = 8'hDC; rdi = nr; rsel = 1; rwe = 1;
            @(negedge clk); rsel = 0; rwe = 0;
            @(negedge clk); ra = 8'hDC; #1 adr[7:0] = rdo;
            @(negedge clk); ra = 8'hDD; #1 adr[15:8] = rdo;
            @(negedge clk); ra = 8'hDE; #1 wert = rdo;
            @(negedge clk); ra = 8'hDF; #1 flag = rdo[7];
        end
    endtask

    integer i;
    reg [15:0] adr; reg [7:0] wert; reg flag;
    initial begin
        repeat (5) @(posedge clk); rst_n = 1;
        $display("");
        $display("=== Spurenschreiber ===");

        // Ein Programm laeuft: 300 Zyklen, damit der Ring einmal umlaeuft
        for (i = 0; i < 300; i = i + 1) zyklus(16'h0300 + i[7:0], 8'hEA, 1'b0);

        // Dann der Absturz: Sprung nach $C015, dort Nullen, dann der Vektor
        zyklus(16'h1234, 8'h4C, 1'b0);     // JMP
        zyklus(16'hC015, 8'h00, 1'b0);     // dort steht null = BRK
        zyklus(16'hFFFE, 8'h00, 1'b0);     // der Vektor - hier muss er halten

        // Noch mehr Verkehr: er darf nichts mehr aufzeichnen
        for (i = 0; i < 50; i = i + 1) zyklus(16'hFD00 + i[7:0], 8'h55, 1'b0);

        lies(8'd255, adr, wert, flag);
        $display("  juengster Eintrag: $%04X", adr);
        pruef(adr == 16'hFFFE, "er haelt beim Vektor an");

        lies(8'd254, adr, wert, flag);
        $display("  davor: $%04X", adr);
        pruef(adr == 16'hC015, "davor steht die Absturzstelle");

        lies(8'd253, adr, wert, flag);
        $display("  und davor: $%04X mit $%02X", adr, wert);
        pruef(adr == 16'h1234 && wert == 8'h4C, "und davor der Sprung dorthin");

        lies(8'd200, adr, wert, flag);
        $display("  weiter zurueck, Eintrag 200: $%04X", adr);
        pruef(adr >= 16'h0300 && adr < 16'h0400, "die Vorgeschichte steht noch da");

        // Schreibzugriffe kennzeichnen
        rsel = 0;
        @(negedge clk); ra = 8'hDD; rdi = 8'h00; rsel = 1; rwe = 1;
        @(negedge clk); rsel = 0; rwe = 0;          // wieder laufen lassen
        zyklus(16'h4000, 8'h99, 1'b1);
        zyklus(16'hFFFE, 8'h00, 1'b0);
        lies(8'd254, adr, wert, flag);
        pruef(flag == 1'b1 && adr == 16'h4000, "ein Schreibzugriff ist als solcher erkennbar");

        // Haltepunkt verlegen: nicht jeder Absturz geht ueber BRK
        @(negedge clk); ra = 8'hDE; rdi = 8'h00; rsel = 1; rwe = 1;
        @(negedge clk); ra = 8'hDF; rdi = 8'hE0; 
        @(negedge clk); rsel = 0; rwe = 0;
        for (i = 0; i < 20; i = i + 1) zyklus(16'h0800 + i[7:0], 8'hA9, 1'b0);
        zyklus(16'h6000, 8'h4C, 1'b0);
        zyklus(16'hE000, 8'h4C, 1'b0);      // Sprung ins BASIC
        for (i = 0; i < 30; i = i + 1) zyklus(16'hE100 + i[7:0], 8'hEA, 1'b0);
        lies(8'd255, adr, wert, flag);
        $display("  mit verlegtem Haltepunkt: juengster Eintrag $%04X", adr);
        pruef(adr == 16'hE000, "er haelt auch an einer selbst gesetzten Stelle");
        lies(8'd254, adr, wert, flag);
        pruef(adr == 16'h6000, "und die Vorgeschichte stimmt");

        $display("");
        if (errors == 0) $display("  BESTANDEN");
        else             $display("  FEHLGESCHLAGEN: %0d", errors);
        $finish;
    end
endmodule
