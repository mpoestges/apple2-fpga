`timescale 1ns/1ps
// Findet der IIe die Menuekarte in Steckplatz 7 und startet sie?
module tb_iie_menu;
    reg clk = 0;
    always #34.92 clk = ~clk;
    reg rst_n = 0;

    wire [18:0] mem_a;
    wire [7:0]  mem_do;
    wire mem_oe_d, mem_ce_n, mem_oe_n, mem_we_n;
    reg  [7:0]  mem_di = 8'h00;

    apple2e_core u (
        .clk(clk), .rst_n(rst_n), .cpu_reset(1'b0),
        .use_ext(1'b0), .ext_ab(16'h0000), .ext_rwb(1'b1), .ext_db_i(8'h00),
        .ext_db_o(), .ext_db_oe(), .ext_phi0(), .ext_resb(),
        .kbd_data(8'h00), .kbd_akd(1'b0), .kbd_clear(),
        .io_sel(), .bus_a(), .bus_we(), .bus_do(), .io_dout(8'h00), .gp_dout(8'h00), .gp_sel(1'b0), .io_access(),
        .sd_sck(), .sd_mosi(), .sd_miso(1'b1), .sd_cs_n(),
        .mem_a(mem_a), .mem_di(mem_di), .mem_do(mem_do), .mem_oe_d(mem_oe_d),
        .mem_ce_n(mem_ce_n), .mem_oe_n(mem_oe_n), .mem_we_n(mem_we_n),
        .disk_swap(1'b0), .swapped(),
        .pixel(), .hsync_n(), .vsync_n(), .blank(), .dot_ce(), .phase(),
        .vid_char_ce(), .vid_char_x(), .vid_raster_y(), .vid_char_row(),
        .vid_visible(), .vid_pixel(),
        .vid_palette(), .vid_hires(), .vid_lores(), .vid_lorescol()
    );

    integer hell = 0;
    always @(posedge clk) if (u.vid_visible && u.dot_ce && u.vid_pixel) hell = hell + 1;

    integer errors = 0;
    task check(input cond, input [511:0] n);
        begin if (cond) $display("  PASS  %0s", n);
              else begin $display("  FAIL  %0s", n); errors = errors + 1; end end
    endtask

    // Mitschreiben: Steckplatz 7 angesprochen, Baenke geschaltet, Menue erreicht
    reg seen7 = 0, at6000 = 0;
    reg [3:0] banks = 4'd0;
    always @(posedge clk) begin
        if (u.cpu_ce && u.ab_q[15:8] == 8'hC7)                       seen7 <= 1;
        if (u.io_access && u.we_q && u.ab_q == 16'hC0F8)             banks[u.do_q[1:0]] <= 1;
        if (u.cpu_ce && u.ab_q >= 16'h6000 && u.ab_q < 16'h8000)     at6000 <= 1;
    end

    integer i, j;
    reg [7:0] z;
    function [15:0] zeilenadr(input integer r);
        zeilenadr = 16'h0400 + ((r % 8) * 128) + ((r / 8) * 40);
    endfunction

    initial begin
        repeat (10) @(posedge clk); rst_n = 1;
        $display("");
        $display("=== Apple IIe mit Menuekarte ===");
        #400_000_000;
        $display("  Betriebsart: Text=%0d gemischt=%0d HiRes=%0d Seite2=%0d",
                 u.sw_text, u.sw_mixed, u.sw_hires, u.sw_page2);
        $display("  LoRes aktiv: %0d, HiRes aktiv: %0d", u.lores_on, u.hires_on);
        $display("  helle Punkte im Bildstrom: %0d", hell);
        check(seen7,  "Autostart hat Steckplatz 7 aufgerufen");
        check(banks == 4'b1111, "alle vier Baenke der Karte geschaltet");
        check(at6000, "CPU erreicht das Menue bei $6000");
        for (i = 0; i < 8; i = i + 1) begin
            $write("   |");
            for (j = 0; j < 40; j = j + 1) begin
                z = u.u_mem.ram_main[zeilenadr(i) + j] & 8'h7F;
                $write("%c", (z < 8'h20) ? (z + 8'h40) : z);
            end
            $display("");
        end
        $display("");
        if (errors == 0) $display("  BESTANDEN");
        else             $display("  FEHLGESCHLAGEN: %0d Fehler", errors);
        $finish;
    end
endmodule
