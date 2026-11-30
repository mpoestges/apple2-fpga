`timescale 1ns/1ps
// Das Statusregister $C0D4 sagt der Menuekarte, welche CPU rechnet.
// Steht dort null, zeigt sie immer "FPGA-KERN".
module tb_iie_status;
    reg clk = 0;
    always #34.92 clk = ~clk;
    reg rst_n = 0;
    reg use_ext = 0, fellback = 0;
    wire [7:0] io_dout;
    wire       io_sel, io_access;
    wire [15:0] bus_a;

    apple2e_core u (
        .clk(clk), .rst_n(rst_n), .cpu_reset(1'b0),
        .use_ext(use_ext), .ext_ab(16'h0000), .ext_rwb(1'b1), .ext_db_i(8'h00),
        .ext_db_o(), .ext_db_oe(), .ext_phi0(), .ext_resb(),
        .ext_fellback(fellback),
        .kbd_data(8'h00), .kbd_akd(1'b0), .kbd_clear(),
        .io_sel(io_sel), .bus_a(bus_a), .bus_we(), .bus_do(),
        .io_dout(8'h00), .gp_dout(8'h00), .gp_sel(1'b0), .io_access(io_access),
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
        #2_000_000;
        $display("");
        $display("=== Statusregister $C0D4 ===");

        force u.bus_a = 16'hC0D4;
        #1000;
        pruef(u.io_alles[6] == 1'b0, "Kern im FPGA: Bit 6 ist null");
        pruef(u.io_alles[5] == 1'b0, "kein Rueckfall: Bit 5 ist null");

        use_ext = 1; #1000;
        pruef(u.io_alles[6] == 1'b1, "Chip an der Fassung: Bit 6 gesetzt");

        use_ext = 0; fellback = 1; #1000;
        pruef(u.io_alles[6] == 1'b0, "nach dem Rueckfall rechnet der Kern");
        pruef(u.io_alles[5] == 1'b1, "und Bit 5 meldet den Rueckfall");
        release u.bus_a;

        $display("");
        if (errors == 0) $display("  BESTANDEN");
        else             $display("  FEHLGESCHLAGEN: %0d", errors);
        $finish;
    end
endmodule
