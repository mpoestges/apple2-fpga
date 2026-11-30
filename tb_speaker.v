`timescale 1ns/1ps
// Lautsprecher: jeder Zugriff auf $C030 kippt die Membran, sonst nichts.
module tb_speaker;
    reg clk = 0; always #34.92 clk = ~clk;
    reg rst_n = 0, access = 0;
    reg [15:0] addr = 16'h0000;
    wire ton;
    speaker u (.clk(clk), .rst_n(rst_n), .addr(addr), .access(access), .ton(ton));

    integer errors = 0, kippte = 0;
    reg vorher;
    task pruef(input cond, input [400:0] name);
        begin if (cond) $display("  PASS  %0s", name);
              else begin $display("  FAIL  %0s", name); errors = errors + 1; end end
    endtask
    task zugriff(input [15:0] a);
        begin @(negedge clk); addr = a; access = 1;
              @(negedge clk); access = 0; @(negedge clk); end
    endtask

    integer i;
    initial begin
        repeat (5) @(posedge clk); rst_n = 1; repeat (5) @(posedge clk);
        $display("");
        $display("=== Lautsprecher ===");
        pruef(ton == 1'b0, "nach dem Einschalten ruht die Membran");

        vorher = ton; zugriff(16'hC030);
        pruef(ton != vorher, "ein Zugriff auf $C030 kippt sie");

        vorher = ton; zugriff(16'hC030);
        pruef(ton != vorher, "der naechste kippt sie zurueck");

        vorher = ton; zugriff(16'hC03F);
        pruef(ton != vorher, "auch $C03F trifft - die unteren Bit zaehlen nicht");

        vorher = ton; zugriff(16'hC020);
        pruef(ton == vorher, "$C020 laesst sie in Ruhe");
        vorher = ton; zugriff(16'hC040);
        pruef(ton == vorher, "$C040 ebenso");
        vorher = ton; zugriff(16'h0030);
        pruef(ton == vorher, "und $0030 im Speicher erst recht");

        // Ein Ton entsteht durch wiederholte Zugriffe
        kippte = 0; vorher = ton;
        for (i = 0; i < 20; i = i + 1) begin
            zugriff(16'hC030);
            if (ton != vorher) kippte = kippte + 1;
            vorher = ton;
        end
        $display("  zwanzig Zugriffe ergaben %0d Kippvorgaenge", kippte);
        pruef(kippte == 20, "jeder einzelne Zugriff wirkt");

        $display("");
        if (errors == 0) $display("  BESTANDEN");
        else             $display("  FEHLGESCHLAGEN: %0d", errors);
        $finish;
    end
endmodule
