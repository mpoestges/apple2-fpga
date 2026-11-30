`timescale 1ns/1ps
// AY-3-8910: Tonhoehe, Mischer, Lautstaerke, Rauschen
module tb_ay;
    reg clk = 0; always #34.92 clk = ~clk;      // 14,318 MHz
    reg rst_n = 0;

    // Chiptakt 1,0227 MHz: jeder vierzehnte Systemtakt
    reg [3:0] t = 0;
    wire ce = (t == 4'd13);
    always @(posedge clk) t <= (t == 4'd13) ? 4'd0 : t + 4'd1;

    reg [3:0] a = 0; reg we = 0; reg [7:0] d = 0;
    wire [9:0] ton;
    ay8910 u (.clk(clk), .rst_n(rst_n), .ce(ce), .addr(a), .we(we),
              .din(d), .dout(), .ton(ton));

    integer errors = 0;
    task pruef(input cond, input [400:0] name);
        begin if (cond) $display("  PASS  %0s", name);
              else begin $display("  FAIL  %0s", name); errors = errors + 1; end end
    endtask
    task setz(input [3:0] reg_nr, input [7:0] wert);
        begin @(negedge clk); a = reg_nr; d = wert; we = 1;
              @(negedge clk); we = 0; @(negedge clk); end
    endtask

    // Flanken des Ausgangs zaehlen, daraus die Frequenz
    integer flanken; reg vorher;
    task messen(input integer dauer_us, output integer hz);
        begin
            flanken = 0; vorher = (ton != 10'd0);
            repeat (dauer_us * 1000 / 70) begin
                @(posedge clk);
                if ((ton != 10'd0) != vorher) begin
                    flanken = flanken + 1;
                    vorher = (ton != 10'd0);
                end
            end
            hz = flanken * 1000000 / (2 * dauer_us);
        end
    endtask

    integer hz, i, summe;
    initial begin
        repeat (10) @(posedge clk); rst_n = 1;
        $display("");
        $display("=== AY-3-8910 ===");

        // Stimme A, Periode 100: erwartet 1022700 / (16*100) = 639 Hz
        setz(4'd0, 8'd100); setz(4'd1, 8'd0);
        setz(4'd8, 8'd15);                 // volle Lautstaerke
        setz(4'd7, 8'b00111110);           // nur Ton A frei
        // Lange genug messen: bei 20 ms passen nur dreizehn Schwingungen
        // hinein, und eine halbe Flanke mehr oder weniger verschiebt das
        // Ergebnis schon um zwei Prozent.
        messen(100000, hz);
        $display("  Periode 100 ergibt %0d Hz, erwartet 639", hz);
        pruef(hz > 630 && hz < 648, "die Tonhoehe stimmt auf ein Prozent");

        // Doppelte Periode, halbe Frequenz
        setz(4'd0, 8'd200);
        messen(100000, hz);
        $display("  Periode 200 ergibt %0d Hz, erwartet 320", hz);
        pruef(hz > 315 && hz < 325, "doppelte Periode, halbe Tonhoehe");

        // Mischer: sind Ton UND Rauschen gesperrt, steht der Ausgang fest.
        // Das ist beim echten Chip so - ein ruhender Pegel, kein Klang.
        setz(4'd7, 8'b00111111);
        #2_000_000;
        @(posedge clk); summe = ton;
        flanken = 0;
        for (i = 0; i < 20000; i = i + 1) begin
            @(posedge clk);
            if (ton != summe) flanken = flanken + 1;
        end
        pruef(flanken == 0, "gesperrte Stimme steht still, sie schwingt nicht");

        // Lautstaerke null heisst still, auch bei freier Stimme
        setz(4'd7, 8'b00111110); setz(4'd8, 8'd0);
        #2_000_000;
        summe = 0;
        for (i = 0; i < 1000; i = i + 1) begin @(posedge clk); summe = summe + ton; end
        pruef(summe == 0, "Lautstaerke null bleibt still");

        // Die Stufen folgen dem Gehoer, nicht dem Rechenschieber
        setz(4'd8, 8'd8);
        #100_000;
        pruef(ton == 10'd0 || ton == 10'd23, "Stufe 8 gibt 23 von 255, nicht 128");

        // Rauschen allein
        setz(4'd7, 8'b00110111);           // nur Rauschen auf A
        setz(4'd6, 8'd5); setz(4'd8, 8'd15);
        messen(20000, hz);
        $display("  Rauschen: %0d Wechsel je Sekunde", hz);
        pruef(hz > 500, "das Rauschen wechselt unregelmaessig");

        // Drei Stimmen zusammen sind lauter als eine
        setz(4'd7, 8'b00111000);
        setz(4'd0, 8'd100); setz(4'd2, 8'd150); setz(4'd4, 8'd200);
        setz(4'd8, 8'd15); setz(4'd9, 8'd15); setz(4'd10, 8'd15);
        #500_000;
        summe = 0;
        for (i = 0; i < 400000; i = i + 1) begin @(posedge clk); if (ton > summe) summe = ton; end
        $display("  drei Stimmen erreichen hoechstens %0d", summe);
        pruef(summe > 255, "drei Stimmen summieren sich");

        $display("");
        if (errors == 0) $display("  BESTANDEN");
        else             $display("  FEHLGESCHLAGEN: %0d", errors);
        $finish;
    end
endmodule
