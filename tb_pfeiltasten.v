`timescale 1ns/1ps
// Die Pfeiltasten muessen beides tun: ein Zeichen liefern UND ihren
// gehaltenen Zustand melden.
module tb_pfeil;
    reg clk = 0; always #34.92 clk = ~clk;
    reg rst_n = 0, sc_valid = 0;
    reg [7:0] scancode = 0;
    wire [7:0] data_out;
    wire kl, kr, ku, kd, al, ar;
    ps2_keyboard #(.NORMAL_FILE("ps2_normal.hex"), .SHIFT_FILE("ps2_shift.hex")) u (
        .clk(clk), .rst_n(rst_n), .scancode(scancode), .sc_valid(sc_valid),
        .addr(16'hC000), .access(1'b0), .data_out(data_out), .reset_req(),
        .key_left(kl), .key_right(kr), .key_up(ku), .key_down(kd),
        .key_alt_l(al), .key_alt_r(ar), .dbg_set(), .dbg_mapped(), .dbg_break()
    );
    integer errors = 0;
    task send(input [7:0] sc);
        begin @(negedge clk); scancode=sc; sc_valid=1; @(negedge clk); sc_valid=0;
              repeat (20) @(negedge clk); end
    endtask
    task pruef(input cond, input [300:0] name);
        begin if (cond) $display("  PASS  %0s", name);
              else begin $display("  FAIL  %0s", name); errors=errors+1; end end
    endtask
    initial begin
        repeat (5) @(posedge clk); rst_n = 1; repeat (10) @(posedge clk);
        $display("");
        $display("=== Pfeiltasten: Zeichen und gehaltener Zustand ===");
        send(8'hE0); send(8'h75);
        pruef(data_out[6:0] == 7'h0B, "Pfeil hoch liefert weiterhin sein Zeichen");
        pruef(ku == 1'b1, "und meldet gedrueckt");
        send(8'hE0); send(8'hF0); send(8'h75);
        pruef(ku == 1'b0, "nach dem Loslassen wieder frei");
        send(8'hE0); send(8'h6B);
        pruef(data_out[6:0] == 7'h08, "Pfeil links liefert sein Zeichen");
        pruef(kl == 1'b1, "und meldet gedrueckt");
        send(8'h1C);
        pruef(data_out[6:0] == 7'h61, "Buchstabe weiterhin klein");
        send(8'h75);
        pruef(data_out[6:0] == 7'h38, "Ziffernblock 8 unveraendert");
        pruef(ku == 1'b0, "und bewegt das Paddle nicht");
        $display("");
        if (errors == 0) $display("  BESTANDEN"); else $display("  FEHLGESCHLAGEN: %0d", errors);
        $finish;
    end
endmodule
