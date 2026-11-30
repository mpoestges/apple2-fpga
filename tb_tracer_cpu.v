`timescale 1ns/1ps
// Der Spurenschreiber, bedient wie auf der Maschine: ueber Zugriffe der CPU
// auf $C0DC bis $C0DF, nicht von Hand am Baustein.
module tb_tracer_cpu;
    reg clk = 0; always #34.92 clk = ~clk;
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

    task schreib(input [15:0] adr, input [7:0] wert);
        begin
            @(negedge clk);
            force u.bus_a = adr; force u.bus_we = 1'b1; force u.bus_do = wert;
            while (u.phase_i != 4'd9) @(posedge clk);
            @(posedge clk);
            release u.bus_a; release u.bus_we; release u.bus_do;
            repeat (3) @(posedge clk);
        end
    endtask
    task lies(input [15:0] adr, output [7:0] d);
        begin
            @(negedge clk);
            force u.bus_a = adr; force u.bus_we = 1'b0;
            while (u.phase_i != 4'd9) @(posedge clk);
            @(posedge clk); #1 d = u.io_alles;
            release u.bus_a; release u.bus_we;
            repeat (3) @(posedge clk);
        end
    endtask

    reg [7:0] d;
    initial begin
        repeat (10) @(posedge clk); rst_n = 1;
        #2_000_000;
        $display("");
        $display("=== Spurenschreiber von der CPU aus ===");

        // Haltepunkt auf $0300 setzen, so wie im Monitor getippt
        schreib(16'hC0DE, 8'h00);
        schreib(16'hC0DF, 8'h03);
        $display("  Haltepunkt im Baustein: $%04X", u.u_tr.haltepunkt);
        pruef(u.u_tr.haltepunkt == 16'h0300, "der Haltepunkt ist angekommen");
        pruef(u.u_tr.steht == 1'b0, "und er laeuft");

        // Jetzt einen Zugriff auf $0300 nachstellen
        lies(16'h0300, d);
        repeat (50) @(posedge clk);
        pruef(u.u_tr.steht == 1'b1, "ein Zugriff auf $0300 haelt ihn an");

        // Auslesen, ebenfalls ueber die CPU
        schreib(16'hC0DC, 8'hFF);
        lies(16'hC0DC, d); $display("  Eintrag 255, Adresse unten: $%02X", d);
        pruef(d == 8'h00, "unteres Byte stimmt");
        lies(16'hC0DD, d); $display("  Adresse oben: $%02X", d);
        pruef(d == 8'h03, "oberes Byte stimmt");
        lies(16'hC0DF, d);
        pruef(d[0] == 1'b1, "das Kennzeichen meldet: angehalten");

        $display("");
        if (errors == 0) $display("  BESTANDEN");
        else             $display("  FEHLGESCHLAGEN: %0d", errors);
        $finish;
    end
endmodule
