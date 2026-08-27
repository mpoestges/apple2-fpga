`timescale 1ns/1ps
// ---------------------------------------------------------------------------
// M7 - Speicherplan, RAM, ROM, Adressdekodierung
//
// Statt einer CPU treibt hier eine Testlogik den Bus. Damit laesst sich
// jeder Bereich einzeln pruefen, bevor in M8 ein Prozessor dazukommt und
// Fehler zweideutig werden.
// ---------------------------------------------------------------------------
`default_nettype none

module tb_memmap;

    localparam real MASTER_PERIOD = 69.8413;

    reg clk = 0, rst_n = 0;
    always #(MASTER_PERIOD/2.0) clk = ~clk;

    wire dot_ce, char_ce, phi0;
    wire [3:0] phase;
    wire [6:0] char_x;   wire [2:0] raster_y;
    wire [4:0] char_row; wire [8:0] line_y;
    wire [6:0] cx_n;     wire [2:0] ry_n;
    wire [4:0] cr_n;     wire [8:0] ly_n;
    wire eol, eof;

    clockgen u_clk (
        .clk(clk), .rst_n(rst_n),
        .dot_ce(dot_ce), .char_ce(char_ce), .phi0(phi0), .phase(phase),
        .char_x(char_x), .raster_y(raster_y),
        .char_row(char_row), .line_y(line_y),
        .char_x_next(cx_n), .raster_y_next(ry_n),
        .char_row_next(cr_n), .line_y_next(ly_n),
        .eol(eol), .eof(eof)
    );

    reg  [15:0] v_addr = 16'h0400;
    wire [7:0]  v_data;

    reg  [15:0] c_addr = 0;
    reg  [7:0]  c_din  = 0;
    reg         c_we   = 0;
    wire [7:0]  c_dout;

    wire io_sel, ram_sel, rom_sel, slot_sel;
    reg  [7:0] io_dout = 8'h5A;      // Platzhalter fuer die I/O-Bausteine

    memmap u_mem (
        .clk(clk), .rst_n(rst_n), .phase(phase),
        .v_addr(v_addr), .v_data(v_data),
        .c_addr(c_addr), .c_din(c_din), .c_we(c_we), .c_dout(c_dout),
        .io_sel(io_sel), .io_dout(io_dout),
        .ram_sel(ram_sel), .rom_sel(rom_sel), .slot_sel(slot_sel)
    );

    integer errors = 0;
    task check(input cond, input [511:0] name);
        begin
            if (cond) $display("  PASS  %0s", name);
            else begin $display("  FAIL  %0s", name); errors = errors + 1; end
        end
    endtask

    // -- Buszyklen -----------------------------------------------------------
    task bus_write(input [15:0] a, input [7:0] d);
        begin
            @(negedge clk);
            c_addr = a; c_din = d; c_we = 1'b1;
            wait (phase == 4'd9); @(posedge clk); @(posedge clk);
            @(negedge clk); c_we = 1'b0;
        end
    endtask

    task bus_read(input [15:0] a);
        begin
            @(negedge clk);
            c_addr = a; c_we = 1'b0;
            wait (phase == 4'd9); @(posedge clk);
            @(posedge clk); @(posedge clk);
        end
    endtask

    // Referenz-ROM zum Vergleichen
    reg [7:0] romref [0:12287];
    initial $readmemh("rtl/rom_d000.hex", romref);

    integer i, bad;
    reg [7:0] lo, hi;

    initial begin
        repeat (20) @(posedge clk);
        rst_n = 1;
        repeat (5) @(posedge clk);

        $display("");
        $display("=== M7 Speicherplan ===");
        $display("");

        // -- 1) Adressdekodierung ist ueberschneidungsfrei --------------------
        bad = 0;
        for (i = 0; i < 16'hFFFF; i = i + 137) begin
            c_addr = i[15:0]; #1;
            if ((ram_sel + io_sel + slot_sel + rom_sel) != 1) bad = bad + 1;
        end
        check(bad == 0, "jede Adresse waehlt genau einen Bereich");

        c_addr = 16'h0000; #1; check(ram_sel,  "$0000 ist RAM");
        c_addr = 16'hBFFF; #1; check(ram_sel,  "$BFFF ist RAM");
        c_addr = 16'hC000; #1; check(io_sel,   "$C000 ist I/O");
        c_addr = 16'hC0FF; #1; check(io_sel,   "$C0FF ist I/O");
        c_addr = 16'hC100; #1; check(slot_sel, "$C100 ist Steckplatz");
        c_addr = 16'hCFFF; #1; check(slot_sel, "$CFFF ist Steckplatz");
        c_addr = 16'hD000; #1; check(rom_sel,  "$D000 ist ROM");
        c_addr = 16'hFFFF; #1; check(rom_sel,  "$FFFF ist ROM");

        // -- 2) Reset-Vektor --------------------------------------------------
        bus_read(16'hFFFC); lo = c_dout;
        bus_read(16'hFFFD); hi = c_dout;
        $display("");
        $display("  Reset-Vektor $FFFC/$FFFD : %02h %02h  ->  $%04h", lo, hi, {hi,lo});
        $display("");
        check({hi,lo} == 16'hF800, "Reset-Vektor zeigt auf $F800");

        // -- 3) ROM stimmt mit der Datei ueberein -----------------------------
        bad = 0;
        for (i = 0; i < 12288; i = i + 191) begin
            bus_read(16'hD000 + i[15:0]);
            if (c_dout !== romref[i]) bad = bad + 1;
        end
        check(bad == 0, "ROM liefert den assemblierten Inhalt");

        // -- 4) ROM ist schreibgeschuetzt -------------------------------------
        bus_write(16'hF800, 8'h00);
        bus_read(16'hF800);
        check(c_dout === romref[16'h2800], "Schreibzugriff auf ROM bleibt wirkungslos");

        // -- 5) RAM ueber den gesamten Bereich --------------------------------
        bad = 0;
        for (i = 0; i < 16'hC000; i = i + 1021) begin
            bus_write(i[15:0], i[7:0] ^ 8'h5A);
        end
        for (i = 0; i < 16'hC000; i = i + 1021) begin
            bus_read(i[15:0]);
            if (c_dout !== (i[7:0] ^ 8'h5A)) bad = bad + 1;
        end
        check(bad == 0, "RAM schreibt und liest im gesamten Bereich $0000-$BFFF");

        // -- 6) I/O-Bereich ---------------------------------------------------
        io_dout = 8'hC1;
        bus_read(16'hC000);
        check(c_dout === 8'hC1, "$C000 liefert den Wert der I/O-Bausteine");
        io_dout = 8'h3C;
        bus_read(16'hC010);
        check(c_dout === 8'h3C, "$C010 liefert den Wert der I/O-Bausteine");

        // -- 7) Unbelegter Steckplatzbereich ----------------------------------
        bus_read(16'hC600);
        check(c_dout === 8'hFF, "unbelegter Steckplatz liefert $FF");

        // -- 8) Video liest weiter aus dem RAM --------------------------------
        bus_write(16'h0400, 8'hC1);
        bus_write(16'h0401, 8'hC2);
        v_addr = 16'h0400;
        wait (phase == 4'd2); @(posedge clk);
        repeat (3) @(posedge clk);
        check(v_data === 8'hC1, "Video liest $0400 aus dem RAM");
        v_addr = 16'h0401;
        wait (phase == 4'd2); @(posedge clk);
        repeat (3) @(posedge clk);
        check(v_data === 8'hC2, "Video liest $0401 aus dem RAM");

        $display("");
        if (errors == 0) $display("  M7 BESTANDEN");
        else             $display("  M7 FEHLGESCHLAGEN: %0d Fehler", errors);
        $display("");
        $finish;
    end

    initial begin
        #500_000_000;
        $display("  FAIL  Timeout");
        $finish;
    end

endmodule

`default_nettype wire
