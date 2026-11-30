`timescale 1ns/1ps
// Achtzig Zeichen: links das Zeichen aus der Zusatzbank, rechts das aus
// der Hauptbank, je sieben Punkte.
module tb_iie_80col;
    reg clk = 0;
    always #34.92 clk = ~clk;
    reg rst_n = 0;

    wire [18:0] mem_a;
    wire [7:0]  mem_do;
    reg  [7:0]  mem_di = 8'h00;

    apple2e_core u (
        .clk(clk), .rst_n(rst_n), .cpu_reset(1'b0),
        .kbd_data(8'h00), .kbd_akd(1'b0), .kbd_clear(),
        .io_sel(), .bus_a(), .bus_we(), .bus_do(), .io_dout(8'h00), .io_access(),
        .sd_sck(), .sd_mosi(), .sd_miso(1'b1), .sd_cs_n(),
        .mem_a(mem_a), .mem_di(mem_di), .mem_do(mem_do), .mem_oe_d(),
        .mem_ce_n(), .mem_oe_n(), .mem_we_n(),
        .disk_swap(1'b0), .swapped(),
        .pixel(), .hsync_n(), .vsync_n(), .blank(), .dot_ce(), .phase(),
        .vid_char_ce(), .vid_char_x(), .vid_raster_y(), .vid_char_row(),
        .vid_visible(), .vid_pixel(), .vid_palette(), .vid_hires(),
        .vid_lores(), .vid_lorescol(), .vid_80col(), .vid_dot80()
    );

    // Punkte der obersten Bildzeile mitschreiben
    reg  bild [0:1023];
    integer n = 0;
    always @(posedge clk)
        if (u.vid_dot80 && u.char_row == 5'd0 && u.raster_y == 3'd2 &&
            u.char_x < 7'd12 && n < 1024) begin
            bild[n] = u.vid_pixel;
            n = n + 1;
        end

    integer i, k;
    initial begin
        repeat (10) @(posedge clk); rst_n = 1;
        #1_000_000;
        // Betriebsart erzwingen und Zeichen setzen
        force u.u_mem.sw_text  = 1'b1;
        force u.u_mem.sw_80col = 1'b1;
        force u.u_mem.sw_hires = 1'b0;
        force u.u_mem.sw_mixed = 1'b0;
        force u.u_mem.sw_altchar = 1'b0;
        for (i = 0; i < 40; i = i + 1) begin
            u.u_mem.ram_main[16'h0400 + i] = 8'hC2;   // B
            u.u_mem.ram_aux [16'h0400 + i] = 8'hC6;   // F
        end
        n = 0;
        #20_000_000;
        $display("");
        $display("=== Achtzig Zeichen ===");
        $display("  Rasterzeile 2 der obersten Zeile, erste vier Zeichen:");
        $write("   ");
        for (i = 0; i < 28; i = i + 1) $write("%s", bild[i] ? "#" : ".");
        $display("");
        $display("  erwartet: F und B abwechselnd, je sieben Punkte");
        $finish;
    end
endmodule
