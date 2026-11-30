`timescale 1ns/1ps
// Kommen die achtzig Zeichen auch durch den Bildspeicher, wo je vier
// Punkte in einem Eintrag liegen?
module tb_iie_80fb;
    reg clk = 0;
    always #41.667 clk = ~clk;          // 12 MHz vom Board

    wire [1:0] r, g, b;
    top_apple2e_hw u (
        .sysclk(clk), .ps2_clk(), .ps2_dat(),
        .vga_r(r), .vga_g(g), .vga_b(b), .vga_hs(), .vga_vs(),
        .btn_mode(1'b0), .btn_trace(1'b0),
        .sd_sck(), .sd_mosi(), .sd_miso(1'b1), .sd_cs_n(),
        .MemAdr(), .MemDB(), .RamCEn(), .RamOEn(), .RamWEn(),
        .led_locked(), .led_kbd(), .rgb_r(), .rgb_g(), .rgb_b()
    );

    // Was in den Bildspeicher geschrieben wird, wieder auspacken
    reg bild [0:1023];
    integer i, bunt, hell;
    initial for (i = 0; i < 1024; i = i + 1) bild[i] = 0;
    always @(posedge u.a_clk)
        if (u.a_we && u.a_y == 8'd2 && u.a_x < 9'd64) begin
            bild[u.a_x*4 + 0] = u.a_colour[0];
            bild[u.a_x*4 + 1] = u.a_colour[1];
            bild[u.a_x*4 + 2] = u.a_colour[2];
            bild[u.a_x*4 + 3] = u.a_colour[3];
        end

    initial begin
        #1_000_000;
        force u.u_a2e.u_mem.sw_text    = 1'b1;
        force u.u_a2e.u_mem.sw_80col   = 1'b1;
        force u.u_a2e.u_mem.sw_hires   = 1'b0;
        force u.u_a2e.u_mem.sw_mixed   = 1'b0;
        force u.u_a2e.u_mem.sw_altchar = 1'b0;
        for (i = 0; i < 40; i = i + 1) begin
            u.u_a2e.u_mem.ram_main[16'h0400 + i] = 8'hC2;   // B
            u.u_a2e.u_mem.ram_aux [16'h0400 + i] = 8'hC6;   // F
        end
        #40_000_000;
        $display("");
        $display("=== Achtzig Zeichen durch den Bildspeicher ===");
        $write("   ");
        for (i = 0; i < 28; i = i + 1) $write("%s", bild[i] ? "#" : ".");
        $display("");
        $display("  erwartet dasselbe Muster wie im Punktstrom");
        // Und was am VGA-Ausgang herauskommt: bei achtzig Zeichen darf es
        // nur schwarz oder weiss sein, keine Farben.
        bunt = 0; hell = 0;
        for (i = 0; i < 2_000_000; i = i + 1) begin
            @(posedge u.v_clk);
            if (r != g || g != b) bunt = bunt + 1;
            if (r != 2'd0 || g != 2'd0 || b != 2'd0) hell = hell + 1;
        end
        $display("  VGA-Ausgang: %0d helle Punkte, davon %0d farbig", hell, bunt);
        $finish;
    end
endmodule
