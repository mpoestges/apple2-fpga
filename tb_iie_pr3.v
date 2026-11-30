`timescale 1ns/1ps
// Die Firmware selbst auf achtzig Zeichen schalten lassen: Escape ins
// BASIC, dann PR#3 tippen. Danach ansehen, was die Anzeige daraus macht.
module tb_iie_pr3;
    reg clk = 0;
    always #34.92 clk = ~clk;
    reg rst_n = 0;

    // Tastatur: ein Zeichen liegt an, bis $C010 gelesen wird
    reg [7:0] tasten [0:15];
    integer   tp = 0, tn = 0;
    reg [7:0] kbd = 8'h00;
    wire      kbd_clear;
    always @(posedge clk)
        if (kbd_clear && kbd[7]) begin
            kbd <= 8'h00;
            tp  <= tp + 1;
        end else if (!kbd[7] && tp < tn)
            kbd <= {1'b1, tasten[tp][6:0]};

    wire [7:0] mem_do;
    apple2e_core #(.S6_FILE("rom_leer6.hex"), .S7_FILE("rom_leer7.hex")) u (
        .clk(clk), .rst_n(rst_n), .cpu_reset(1'b0),
        .kbd_data(kbd), .kbd_akd(kbd[7]), .kbd_clear(kbd_clear),
        .io_sel(), .bus_a(), .bus_we(), .bus_do(), .io_dout(kbd), .io_access(),
        .sd_sck(), .sd_mosi(), .sd_miso(1'b1), .sd_cs_n(),
        .mem_a(), .mem_di(8'h00), .mem_do(mem_do), .mem_oe_d(),
        .mem_ce_n(), .mem_oe_n(), .mem_we_n(),
        .disk_swap(1'b0), .swapped(),
        .pixel(), .hsync_n(), .vsync_n(), .blank(), .dot_ce(), .phase(),
        .vid_char_ce(), .vid_char_x(), .vid_raster_y(), .vid_char_row(),
        .vid_visible(), .vid_pixel(), .vid_palette(), .vid_hires(),
        .vid_lores(), .vid_lorescol(), .vid_80col(), .vid_dot80()
    );

    // Punkte der Zeile 1 mitschreiben, Rasterzeile 3
    reg bild [0:255];
    integer n = 0;
    always @(posedge clk)
        if (u.vid_dot80 && u.char_row == 5'd1 && u.raster_y == 3'd3 &&
            u.char_x < 7'd8 && n < 256) begin
            bild[n] = u.vid_pixel;
            n = n + 1;
        end

    integer i, j;
    reg [7:0] z;
    function [15:0] zeilenadr(input integer r);
        zeilenadr = 16'h0400 + ((r % 8) * 128) + ((r / 8) * 40);
    endfunction

    task zeige(input integer zeile);
        begin
            $write("   Zeile %0d  Haupt: ", zeile);
            for (j = 0; j < 20; j = j + 1) begin
                z = u.u_mem.ram_main[zeilenadr(zeile) + j] & 8'h7F;
                $write("%c", (z < 8'h20) ? (z + 8'h40) : z);
            end
            $write("   Zusatz: ");
            for (j = 0; j < 20; j = j + 1) begin
                z = u.u_mem.ram_aux[zeilenadr(zeile) + j] & 8'h7F;
                $write("%c", (z < 8'h20) ? (z + 8'h40) : z);
            end
            $display("");
        end
    endtask

    initial begin
        // Erstes Escape beendet das Startbild, zweites fuehrt aus dem
        // Menue nach BASIC. Erst dann nimmt Applesoft Eingaben an.
        tasten[0]="P"; tasten[1]="R"; tasten[2]="#"; tasten[3]="3";
        tasten[4]=8'h0D; tasten[5]="X"; tasten[6]=8'h0D;
        repeat (10) @(posedge clk); rst_n = 1;
        $display("");
        $display("=== PR#3 aus der Firmware ===");
        #150_000_000;              // Start abwarten
        tn = 7;                    // ohne Karten gleich in BASIC: PR#3 tippen
        #150_000_000;
        $display("  Schalter: 80COL=%0d ALTCHARSET=%0d 80STORE=%0d TEXT=%0d",
                 u.u_mem.sw_80col, u.u_mem.sw_altchar, u.u_mem.sw_80store,
                 u.u_mem.sw_text);
        for (i = 0; i < 4; i = i + 1) zeige(i);
        n = 0;
        #20_000_000;
        $display("  Punkte der Zeile 1, Rasterzeile 3, erste vier Zeichen:");
        $write("   ");
        for (i = 0; i < 28; i = i + 1) $write("%s", bild[i] ? "#" : ".");
        $display("");
        $finish;
    end
endmodule
