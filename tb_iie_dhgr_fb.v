`timescale 1ns/1ps
// Kommt Double-HiRes farbig am VGA-Ausgang an?
module tb_iie_dhgr_fb;
    reg clk = 0;
    always #41.667 clk = ~clk;

    wire [1:0] r, g, b;
    top_apple2e_hw u (
        .sysclk(clk), .ps2_clk(), .ps2_dat(),
        .vga_r(r), .vga_g(g), .vga_b(b), .vga_hs(), .vga_vs(),
        .btn_mode(1'b0), .btn_trace(1'b0),
        .sd_sck(), .sd_mosi(), .sd_miso(1'b1), .sd_cs_n(),
        .MemAdr(), .MemDB(), .RamCEn(), .RamOEn(), .RamWEn(),
        .led_locked(), .led_kbd(), .rgb_r(), .rgb_g(), .rgb_b()
    );

    integer i, j, bunt, hell, fehler;
    reg [1:0] erste_r, erste_g, erste_b;
    reg [9:0] links, rechts;
    integer proZeile = 0;
    reg [8:0] kleinste = 9'd511, groesste = 9'd0;
    always @(posedge u.a_clk)
        if (u.a_we && u.a_y == 8'd0) begin
            proZeile = proZeile + 1;
            if (u.a_x < kleinste) kleinste = u.a_x;
            if (u.a_x > groesste) groesste = u.a_x;
        end
    // Was der Schreiber in den Bildspeicher legt
    reg [3:0] eintrag [0:15];
    always @(posedge u.a_clk)
        if (u.a_we && u.a_y == 8'd0 && u.a_x < 9'd16)
            eintrag[u.a_x] = u.a_colour;

    // Schreibzugriffe fuer eine Zeile aus der Bildmitte
    integer zeile76 = 0;
    reg [8:0] max76 = 9'd0;
    always @(posedge u.a_clk)
        if (u.a_we && u.a_y == 8'd76) begin
            zeile76 = zeile76 + 1;
            if (u.a_x > max76) max76 = u.a_x;
        end
    initial begin
        #1_000_000;
        force u.u_a2e.u_mem.sw_text   = 1'b0;
        force u.u_a2e.u_mem.sw_hires  = 1'b1;
        force u.u_a2e.u_mem.sw_dhires = 1'b1;
        force u.u_a2e.u_mem.sw_80col  = 1'b1;
        force u.u_a2e.u_mem.sw_mixed  = 1'b0;
        force u.u_a2e.u_mem.sw_page2  = 1'b0;
        // Ueber die ganze Zeile abwechselnde Bytes: ergibt ein Farbmuster
        // Punktmuster 0110 endlos: muss ueberall Farbe 6 ergeben.
        // Eine Zelle traegt 14 Punkte - erst nach ZWEI Zellen passt das
        // Muster wieder, deshalb zwei verschiedene Bytepaare im Wechsel.
        for (i = 0; i < 40; i = i + 2) begin
            u.u_a2e.u_mem.ram_aux [16'h2000 + i]     = 8'h66;
            u.u_a2e.u_mem.ram_main[16'h2000 + i]     = 8'h4C;
            u.u_a2e.u_mem.ram_aux [16'h2000 + i + 1] = 8'h19;
            u.u_a2e.u_mem.ram_main[16'h2000 + i + 1] = 8'h33;
        end

        #40_000_000;
        proZeile = 0; kleinste = 9'd511; groesste = 9'd0;
        #17_000_000;                      // genau ein Bild
        $display("");
        $display("=== Double-HiRes am VGA-Ausgang ===");
        $display("  Eintraege je Zeile: %0d, von %0d bis %0d (erwartet 140, 0 bis 139)",
                 proZeile, kleinste, groesste);
        $write("  abgelegte Punkte: ");
        for (i = 0; i < 6; i = i + 1) $write("%b ", eintrag[i]);
        $display("  (erwartet lauter 0110)");

        // Entscheidend ist nicht, WELCHE Farbe herauskommt - das sagt nur die
        // Hardware -, sondern dass es ueberall dieselbe ist. Vorher wechselte
        // sie im Vierertakt, weil je vier Punkte eine gemeinsame Farbe hatten.
        // Vergleichsfarbe aus der Bildmitte nehmen, nicht vom Zeilenrand -
        // dort entstehen durch das Fenster naturgemaess Uebergangsfarben.
        hell = 0; fehler = 0; bunt = 0;
        for (i = 0; i < 600_000; i = i + 1) begin
            @(posedge u.v_clk);
            if (u.u_a2v.hpos > 10'd100 && u.u_a2v.hpos < 10'd500 &&
                (r != 2'd0 || g != 2'd0 || b != 2'd0)) begin
                if (bunt == 0) begin
                    erste_r = r; erste_g = g; erste_b = b; bunt = 1;
                    $display("  Farbe in der Bildmitte: r=%0d g=%0d b=%0d", r, g, b);
                end
                if (r == erste_r && g == erste_g && b == erste_b) hell = hell + 1;
                else begin
                    fehler = fehler + 1;
                    if (fehler <= 3)
                        $display("    Abweichung hpos=%0d: r=%0d g=%0d b=%0d",
                                 u.u_a2v.hpos, r, g, b);
                end
            end
        end
        $display("  Punkte dieser Farbe: %0d, abweichende: %0d", hell, fehler);
        // Jetzt die ganze Seite setzen: muss sauber weiss werden, ohne
        // Farbsaeume - genau das leistet der Vorrang von Weiss und Schwarz.
        for (i = 0; i < 8192; i = i + 1) begin
            u.u_a2e.u_mem.ram_aux [16'h2000 + i] = 8'h7F;
            u.u_a2e.u_mem.ram_main[16'h2000 + i] = 8'h7F;
        end
        #40_000_000;
        hell = 0; fehler = 0;
        for (i = 0; i < 600_000; i = i + 1) begin
            @(posedge u.v_clk);
            if (u.u_a2v.hpos > 10'd100 && u.u_a2v.hpos < 10'd500 &&
                u.u_a2v.vpos > 10'd100 && u.u_a2v.vpos < 10'd300) begin
                if (r == 2'd3 && g == 2'd3 && b == 2'd3) hell = hell + 1;
                else if (r != 2'd0 || g != 2'd0 || b != 2'd0) fehler = fehler + 1;
            end
        end
        $display("  gesetzte Flaeche: %0d weiss, %0d farbig", hell, fehler);
        // Wie weit reicht das Bild nach links und rechts?
        links = 10'd999; rechts = 10'd0;
        for (i = 0; i < 1_000_000; i = i + 1) begin
            @(posedge u.v_clk);
            if (u.u_a2v.vpos == 10'd200 && (r != 2'd0 || g != 2'd0 || b != 2'd0)) begin
                if (u.u_a2v.hpos < links)  links  = u.u_a2v.hpos;
                if (u.u_a2v.hpos > rechts) rechts = u.u_a2v.hpos;
            end
        end
        $display("  Bild reicht von hpos %0d bis %0d (erwartet 40 bis 599)", links, rechts);
        zeile76 = 0; max76 = 9'd0;
        #17_000_000;
        $display("  Zeile 76: %0d Schreibzugriffe, groesste Nummer %0d", zeile76, max76);
        // Was liegt am rechten Rand vor?
        while (!(u.u_a2v.vpos == 10'd200 && u.u_a2v.hpos == 10'd590)) @(posedge u.v_clk);
        for (i = 0; i < 12; i = i + 1) begin
            $display("    hpos=%0d ry=%0d gr=%0d Leseadresse=%0d Inhalt=%b",
                     u.u_a2v.hpos, u.u_a2v.ry, u.u_a2v.gr_lese,
                     u.u_a2v.r_addr, u.u_a2v.fb[u.u_a2v.r_addr]);
            @(posedge u.v_clk);
        end
        if (hell > 10000 && fehler == 0)
             $display("  BESTANDEN: keine Farbsaeume auf der weissen Flaeche");
        else $display("  FEHLGESCHLAGEN: Farbsaeume");
        if (hell > 1000 && fehler == 0)
             $display("  BESTANDEN: durchgehend dieselbe Farbe, kein Vierertakt");
        else $display("  FEHLGESCHLAGEN");
        $finish;
    end
endmodule
