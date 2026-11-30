`timescale 1ns/1ps
// Der ganze IIe-Zwischenstand: Taktkette, Kern, Tastatur, VGA.
module tb_iie_hw;
    reg clk = 0;
    always #41.667 clk = ~clk;          // 12 MHz vom Board

    wire [1:0] r, g, b;
    wire hs, vs;

    top_apple2e_hw u (
        .sysclk(clk), .ps2_clk(), .ps2_dat(),
        .vga_r(r), .vga_g(g), .vga_b(b), .vga_hs(hs), .vga_vs(vs),
        .btn_mode(1'b0),
        .led_locked(), .led_kbd(), .rgb_r(), .rgb_g(), .rgb_b()
    );

    // Was tatsaechlich auf dem Schirm landet: Bildpunkte mitschreiben.
    reg bild [0:191][0:279];
    integer bx, by;
    initial for (by=0; by<192; by=by+1) for (bx=0; bx<280; bx=bx+1) bild[by][bx]=0;
    always @(posedge u.a_clk)
        if (u.a_we && u.a_y < 192 && u.a_x < 280)
            bild[u.a_y][u.a_x] <= (u.a_colour != 5'd0);

    integer i, j, zeichen;
    reg [7:0] z;
    function [15:0] zeilenadr(input integer rr);
        zeilenadr = 16'h0400 + ((rr % 8) * 128) + ((rr / 8) * 40);
    endfunction

    initial begin
        $display("");
        $display("=== Apple IIe, vollstaendiges Oberteil ===");
        #300_000_000;                    // 300 ms
        for (i = 0; i < 24; i = i + 1) begin
            zeichen = 0;
            for (j = 0; j < 40; j = j + 1) begin
                z = u.u_a2e.u_mem.ram_main[zeilenadr(i) + j];
                if ((z & 8'h7F) != 8'h20 && (z & 8'h7F) != 8'h00) zeichen = 1;
            end
            if (zeichen) begin
                $write("   |");
                for (j = 0; j < 40; j = j + 1) begin
                    z = u.u_a2e.u_mem.ram_main[zeilenadr(i) + j] & 8'h7F;
                    $write("%c", (z < 8'h20) ? (z + 8'h40) : z);
                end
                $display("");
            end
        end
        // Kommt am VGA-Ausgang auch etwas an?
        zeichen = 0;
        for (i = 0; i < 2_000_000; i = i + 1) begin
            @(posedge u.v_clk);
            if (r != 2'b00 || g != 2'b00 || b != 2'b00) zeichen = zeichen + 1;
        end
        $display("  helle Bildpunkte am VGA-Ausgang: %0d", zeichen);
        $display("  So steht es auf dem Schirm (Zeile 0, Spalten 16 bis 21):");
        for (i = 0; i < 8; i = i + 1) begin
            $write("   ");
            for (j = 16*7; j < 22*7; j = j + 1) $write("%s", bild[i][j] ? "#" : ".");
            $display("");
        end
        $finish;
    end
endmodule
