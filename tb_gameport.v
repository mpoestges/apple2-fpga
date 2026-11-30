`timescale 1ns/1ps
// Game Port: Der Apple misst die Paddle-Stellung als Zeit.
module tb_gameport;
    reg clk = 0;
    always #34.92 clk = ~clk;          // 14,318 MHz
    reg rst_n = 0;
    reg [15:0] addr = 16'h0000;
    reg access = 0;
    reg kl = 0, kr = 0, ku = 0, kd = 0, al = 0, ar = 0;
    reg [7:0] jx = 8'd0, jy = 8'd0;
    reg jda = 0, jbtn = 0;
    wire [7:0] dout;
    wire sel;

    gameport u (
        .clk(clk), .rst_n(rst_n), .addr(addr), .access(access),
        .data_out(dout), .sel(sel),
        .key_left(kl), .key_right(kr), .key_up(ku), .key_down(kd),
        .key_alt_l(al), .key_alt_r(ar),
        .js_x(jx), .js_y(jy), .js_da(jda), .js_btn(jbtn)
    );

    integer errors = 0;
    task check(input cond, input [400:0] name);
        begin if (cond) $display("  PASS  %0s", name);
              else begin $display("  FAIL  %0s", name); errors = errors + 1; end end
    endtask

    // Zeitglied starten und auszaehlen, wie es das Apple-ROM tut
    integer schritte;
    task messen(output integer wert);
        begin
            @(negedge clk); addr = 16'hC070; access = 1;
            @(negedge clk); access = 0;
            schritte = 0;
            addr = 16'hC064;
            @(negedge clk);              // Ausgang erst danach ablesen
            while (dout[7] && schritte < 100000) begin
                @(negedge clk);
                schritte = schritte + 1;
            end
            wert = schritte / 157;          // ein Schritt sind elf Mikrosekunden
        end
    endtask

    integer w1, w2, w3;
    initial begin
        repeat (5) @(posedge clk); rst_n = 1; repeat (10) @(posedge clk);
        $display("");
        $display("=== Game Port ===");
        messen(w1);
        $display("  Mittelstellung: gemessener Wert %0d", w1);
        check(w1 > 120 && w1 < 136, "Mittelstellung liegt bei etwa 128");

        kl = 1; #20_000_000; kl = 0;        // Pfeil links, 20 ms halten
        messen(w2);
        $display("  nach 20 ms Pfeil links: %0d", w2);
        check(w2 < w1 - 2, "Wert wandert nach unten");

        kr = 1; #60_000_000; kr = 0;        // Pfeil rechts, 60 ms
        messen(w3);
        $display("  nach 60 ms Pfeil rechts: %0d", w3);
        check(w3 > w2 + 5, "und wieder nach oben");

        addr = 16'hC061; al = 1; @(negedge clk); @(negedge clk); #1;
        check(dout[7] == 1'b1, "offener Apfel meldet gedrueckt");
        al = 0; @(negedge clk); @(negedge clk); #1;
        check(dout[7] == 1'b0, "und losgelassen");
        addr = 16'hC062; ar = 1; @(negedge clk); @(negedge clk); #1;
        check(dout[7] == 1'b1, "geschlossener Apfel meldet gedrueckt");

        // Mit Knueppel zaehlen seine Werte, nicht mehr die Tasten
        jda = 1; jx = 8'd200; jy = 8'd50;
        messen(w1);
        $display("  Knueppel auf 200: gemessen %0d", w1);
        check(w1 > 192 && w1 < 208, "der Knueppel gibt die Stellung vor");

        addr = 16'hC061; al = 0; jbtn = 1; @(negedge clk); @(negedge clk); #1;
        check(dout[7] == 1'b1, "sein Knopf wirkt wie der offene Apfel");

        $display("");
        if (errors == 0) $display("  BESTANDEN");
        else             $display("  FEHLGESCHLAGEN: %0d Fehler", errors);
        $finish;
    end
endmodule
