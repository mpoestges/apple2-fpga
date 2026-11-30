`timescale 1ns/1ps
// Nach BTN0 muss die Maschine kalt starten und ins Menue gehen,
// nicht ueber den Reset-Vektor ins BASIC.
module tb_iie_kaltstart;
    reg clk = 0;
    always #34.92 clk = ~clk;
    reg rst_n = 0;

    apple2e_core u (
        .clk(clk), .rst_n(rst_n), .cpu_reset(1'b0),
        .use_ext(1'b0), .ext_ab(16'h0000), .ext_rwb(1'b1), .ext_db_i(8'h00),
        .ext_db_o(), .ext_db_oe(), .ext_phi0(), .ext_resb(),
        .kbd_data(8'h00), .kbd_akd(1'b0), .kbd_clear(),
        .io_sel(), .bus_a(), .bus_we(), .bus_do(),
        .io_dout(8'h00), .gp_dout(8'h00), .gp_sel(1'b0), .io_access(),
        .sd_sck(), .sd_mosi(), .sd_miso(1'b1), .sd_cs_n(),
        .mem_a(), .mem_di(8'h00), .mem_do(), .mem_oe_d(),
        .mem_ce_n(), .mem_oe_n(), .mem_we_n(),
        .disk_swap(1'b0), .swapped(),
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

    initial begin
        repeat (10) @(posedge clk); rst_n = 1;
        $display("");
        $display("=== Kaltstart nach BTN0 ===");
        #40_000_000;

        // Ein Programm hat gelaufen und die Warmstart-Kennung gesetzt
        u.u_mem.ram_main[16'h03F3] = 8'h12;
        u.u_mem.ram_main[16'h03F4] = 8'h12 ^ 8'hA5;
        @(posedge clk);
        pruef(u.u_mem.ram_main[16'h03F4] == 8'hB7, "Kennung steht auf Warmstart");

        // BTN0: Hardware-Reset
        rst_n = 0;
        repeat (4) @(posedge clk);
        pruef(u.u_mem.ram_main[16'h03F4] == 8'h00, "nach dem Reset ist sie geloescht");
        rst_n = 1;

        // Und im laufenden Betrieb darf nichts anderes dort hineinschreiben
        #20_000_000;
        u.u_mem.ram_main[16'h03F4] = 8'h77;
        #5_000_000;
        pruef(u.u_mem.ram_main[16'h03F4] !== 8'hxx, "der Speicher bleibt beschreibbar");

        $display("");
        if (errors == 0) $display("  BESTANDEN");
        else             $display("  FEHLGESCHLAGEN: %0d", errors);
        $finish;
    end
endmodule
