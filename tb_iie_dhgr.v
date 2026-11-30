`timescale 1ns/1ps
// Double-HiRes: je vier Punkte eine Farbe, sechzehn Farben.
module tb_iie_dhgr;
    reg clk = 0;
    always #34.92 clk = ~clk;
    reg rst_n = 0;

    apple2e_core #(.S6_FILE("rom_leer6.hex"), .S7_FILE("rom_leer7.hex")) u (
        .clk(clk), .rst_n(rst_n), .cpu_reset(1'b0),
        .kbd_data(8'h00), .kbd_akd(1'b0), .kbd_clear(),
        .io_sel(), .bus_a(), .bus_we(), .bus_do(), .io_dout(8'h00), .io_access(),
        .sd_sck(), .sd_mosi(), .sd_miso(1'b1), .sd_cs_n(),
        .mem_a(), .mem_di(8'h00), .mem_do(), .mem_oe_d(),
        .mem_ce_n(), .mem_oe_n(), .mem_we_n(),
        .disk_swap(1'b0), .swapped(),
        .pixel(), .hsync_n(), .vsync_n(), .blank(), .dot_ce(), .phase(),
        .vid_char_ce(), .vid_char_x(), .vid_raster_y(), .vid_char_row(),
        .vid_visible(), .vid_pixel(), .vid_palette(), .vid_hires(),
        .vid_lores(), .vid_lorescol(), .vid_80col(), .vid_dot80(), .vid_dhires()
    );

    reg punkt [0:255];
    integer n = 0;
    always @(posedge clk)
        if (u.vid_dot80 && u.char_row == 5'd0 && u.raster_y == 3'd0 &&
            u.char_x < 7'd4 && n < 256) begin
            punkt[n] = u.vid_pixel;
            n = n + 1;
        end

    integer i, f, errors = 0;
    initial begin
        repeat (10) @(posedge clk); rst_n = 1;
        #2_000_000;
        force u.u_mem.sw_text   = 1'b0;
        force u.u_mem.sw_hires  = 1'b1;
        force u.u_mem.sw_dhires = 1'b1;
        force u.u_mem.sw_80col  = 1'b1;
        force u.u_mem.sw_mixed  = 1'b0;
        force u.u_mem.sw_page2  = 1'b0;
        // HiRes-Zeile 0 liegt bei $2000
        // Bytes so gewaehlt, dass die Vierergruppen die Farben 1 bis 8 ergeben
        u.u_mem.ram_aux [16'h2000] = 8'h08;
        u.u_mem.ram_main[16'h2000] = 8'h32;
        u.u_mem.ram_aux [16'h2001] = 8'h28;
        u.u_mem.ram_main[16'h2001] = 8'h19;
        n = 0;
        #20_000_000;
        $display("");
        $display("=== Double-HiRes ===");
        $write("   Punkte: ");
        for (i = 0; i < 32; i = i + 1) $write("%0d", punkt[i]);
        $display("");
        $write("   Farben: ");
        // Gruppe g umfasst die Punkte 4g-1 bis 4g+2
        for (i = 1; i <= 6; i = i + 1) begin
            f = punkt[4*i-1] + 2*punkt[4*i] + 4*punkt[4*i+1] + 8*punkt[4*i+2];
            $write("%0d ", f);
            if (f != i) errors = errors + 1;
        end
        $display("");
        $display("   erwartet: 1 2 3 4 5 6");
        if (errors == 0) $display("  BESTANDEN");
        else             $display("  FEHLGESCHLAGEN: %0d Farben falsch", errors);
        $finish;
    end
endmodule
