`timescale 1ns/1ps
// Kleinbuchstaben: ohne Umschalt- und ohne Feststelltaste klein, sonst gross.
module tb_klein;
    reg clk = 0; always #34.92 clk = ~clk;
    reg rst_n = 0, sc_valid = 0;
    reg [7:0] scancode = 0;
    wire [7:0] data_out;
    ps2_keyboard #(.NORMAL_FILE("ps2_normal.hex"), .SHIFT_FILE("ps2_shift.hex")) u (
        .clk(clk), .rst_n(rst_n), .scancode(scancode), .sc_valid(sc_valid),
        .addr(16'hC000), .access(1'b0), .data_out(data_out), .reset_req(),
        .dbg_set(), .dbg_mapped(), .dbg_break()
    );
    integer errors = 0;
    task send(input [7:0] sc);
        begin @(negedge clk); scancode=sc; sc_valid=1; @(negedge clk); sc_valid=0;
              repeat (20) @(negedge clk); end
    endtask
    task pruef(input [7:0] soll, input [300:0] name);
        begin
            if (data_out[6:0] == soll[6:0]) $display("  PASS  %0s = %02X", name, soll);
            else begin $display("  FAIL  %0s: %02X statt %02X", name, data_out[6:0], soll);
                       errors = errors + 1; end
        end
    endtask
    initial begin
        repeat (5) @(posedge clk); rst_n = 1; repeat (10) @(posedge clk);
        $display("");
        $display("=== Kleinbuchstaben ===");
        send(8'h1C);                      pruef(8'h61, "A ohne alles");
        send(8'h12); send(8'h1C);         pruef(8'h41, "A mit Umschalt");
        send(8'hF0); send(8'h12);
        send(8'h58); send(8'h1C);         pruef(8'h41, "A mit Feststelltaste");
        send(8'h12); send(8'h1C);         pruef(8'h41, "A mit beidem");
        send(8'hF0); send(8'h12);
        send(8'h58); send(8'h1C);         pruef(8'h61, "Feststelltaste wieder aus");
        send(8'h16);                      pruef(8'h31, "Ziffer 1 bleibt Ziffer");
        send(8'h58); send(8'h16);         pruef(8'h31, "Ziffer mit Feststelltaste");
        send(8'h58);
        send(8'h14); send(8'h1C);         pruef(8'h01, "Ctrl+A bleibt Steuerzeichen");
        $display("");
        if (errors == 0) $display("  BESTANDEN"); else $display("  FEHLGESCHLAGEN: %0d", errors);
        $finish;
    end
endmodule
