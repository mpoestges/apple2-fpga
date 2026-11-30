`timescale 1ns/1ps
// Festplattenkarte in Steckplatz 5: ProDOS erkennt ein Blockgeraet an vier
// Bytes im Steckplatz-ROM. Stimmt eines nicht, sucht es die Karte gar nicht
// erst an.
module tb_iie_festplatte;
    reg clk = 0;
    always #34.92 clk = ~clk;
    reg rst_n = 0;

    apple2e_core u (
        .clk(clk), .rst_n(rst_n), .cpu_reset(1'b0),
        .use_ext(1'b0), .ext_ab(16'h0000), .ext_rwb(1'b1), .ext_db_i(8'h00),
        .ext_db_o(), .ext_db_oe(), .ext_phi0(), .ext_resb(), .ext_fellback(1'b0),
        .kbd_data(8'h00), .kbd_akd(1'b0), .kbd_clear(),
        .io_sel(), .bus_a(), .bus_we(), .bus_do(),
        .io_dout(8'h00), .gp_dout(8'h00), .gp_sel(1'b0), .io_access(),
        .sd_sck(), .sd_mosi(), .sd_miso(1'b1), .sd_cs_n(),
        .mem_a(), .mem_di(8'h00), .mem_do(), .mem_oe_d(),
        .mem_ce_n(), .mem_oe_n(), .mem_we_n(),
        .disk_swap(1'b0), .swapped(), .ton(),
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

    // Ein Byte aus dem Sicht der CPU lesen
    task lese(input [15:0] a, output [7:0] d);
        begin
            force u.bus_a = a;
            repeat (3) @(posedge clk);
            #1 d = u.u_mem.c_dout;
            release u.bus_a;
        end
    endtask

    reg [7:0] d;
    initial begin
        repeat (10) @(posedge clk); rst_n = 1;
        #3_000_000;
        $display("");
        $display("=== Festplattenkarte in Steckplatz 5 ===");
        $display("  INTCXROM=%0d SLOTC3ROM=%0d", u.u_mem.sw_intcxrom, u.u_mem.sw_slotc3rom);

        $display("  s5rom[1]=%02x  s5rom[7]=%02x", u.u_mem.s5rom[1], u.u_mem.s5rom[7]);
        force u.bus_a = 16'hC501;
        repeat (3) @(posedge clk);
        $display("  beim Lesen: slot5=%0d s5_area=%0d s5_d=%0d c5_q=%02x c_dout=%02x",
                 u.u_mem.slot5, u.u_mem.s5_area, u.u_mem.s5_d, u.u_mem.c5_q, u.u_mem.c_dout);
        release u.bus_a;
        lese(16'hC501, d); pruef(d == 8'h20, "Kennung bei $C501 ist $20");
        lese(16'hC503, d); pruef(d == 8'h00, "Kennung bei $C503 ist $00");
        lese(16'hC505, d); pruef(d == 8'h03, "Kennung bei $C505 ist $03");
        // $00 hiesse SmartPort - ein anderes Verfahren, dessen Einsprung
        // drei Byte hinter dem gewoehnlichen liegt. ProDOS ruft ihn bei
        // einer Karte in Steckplatz 5 ausdruecklich auf.
        lese(16'hC507, d); pruef(d == 8'h3C, "Kennung bei $C507 ist $3C - KEIN SmartPort");
        lese(16'hC5FE, d); pruef(d == 8'h0F, "ein Volume, fest, les- und beschreibbar");
        pruef((d & 8'h30) == 8'h00, "und ausdruecklich nur EINES");
        lese(16'hC5FF, d); pruef(d != 8'h00 && d != 8'hFF,
              "Lage des Treibers: weder $00 noch $FF, sonst waere es eine Diskette");

        // Zum Vergleich: die Diskettenkarte traegt dort $3C
        lese(16'hC607, d); pruef(d == 8'h3C, "Steckplatz 6 bleibt eine Diskettenkarte");

        // Register fuer die Lage des Volumes
        pruef(u.hd_base[0] == 8'h00 && u.hd_base[3] == 8'h00,
              "beim Einschalten steht kein Volume eingetragen");
        u.hd_base[0] = 8'h34; u.hd_base[1] = 8'h12;
        u.hd_base[2] = 8'h00; u.hd_base[3] = 8'h00;
        lese(16'hC0D8, d); pruef(d == 8'h34, "die Lage ist zurueckzulesen");
        lese(16'hC0D9, d); pruef(d == 8'h12, "auch das zweite Byte");

        $display("");
        if (errors == 0) $display("  BESTANDEN");
        else             $display("  FEHLGESCHLAGEN: %0d", errors);
        $finish;
    end
endmodule
