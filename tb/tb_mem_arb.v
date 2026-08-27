// ---------------------------------------------------------------------------
// M5a - Speicher-Arbiter und Soft Switches isoliert
//
// Der harte Test: die CPU schreibt in jedem Zyklus, waehrend das Video in
// jedem Zyklus liest. Beides muss korrekt durchkommen, ohne dass sich die
// Zugriffe gegenseitig stoeren.
// ---------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module tb_mem_arb;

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

    // -- Arbiter und RAM -----------------------------------------------------
    reg  [15:0] v_addr = 0, c_addr = 0;
    reg  [7:0]  c_din  = 0;
    reg         c_we   = 0;
    wire [7:0]  v_data, c_data;

    wire [15:0] ram_addr;
    wire [7:0]  ram_din, ram_dout;
    wire        ram_we;

    mem_arb u_arb (
        .clk(clk), .rst_n(rst_n), .phase(phase),
        .v_addr(v_addr), .v_data(v_data),
        .c_addr(c_addr), .c_din(c_din), .c_we(c_we), .c_data(c_data),
        .ram_addr(ram_addr), .ram_din(ram_din),
        .ram_we(ram_we), .ram_dout(ram_dout)
    );

    // Einfach-portiges RAM, 1 KB, registrierte Ausgabe
    reg [7:0] mem [0:1023];
    reg [7:0] ram_dout_r;
    always @(posedge clk) begin
        if (ram_we) mem[ram_addr[9:0]] <= ram_din;
        ram_dout_r <= mem[ram_addr[9:0]];
    end
    assign ram_dout = ram_dout_r;

    // -- Soft Switches -------------------------------------------------------
    reg  [15:0] sw_addr = 0;
    reg         sw_acc  = 0;
    wire        text_mode, mixed_mode, page2, hires_mode;

    softswitch u_sw (
        .clk(clk), .rst_n(rst_n),
        .addr(sw_addr), .access(sw_acc),
        .text_mode(text_mode), .mixed_mode(mixed_mode),
        .page2(page2), .hires_mode(hires_mode)
    );

    integer errors = 0;
    task check(input cond, input [511:0] name);
        begin
            if (cond) $display("  PASS  %0s", name);
            else begin $display("  FAIL  %0s", name); errors = errors + 1; end
        end
    endtask

    task sw_touch(input [15:0] a);
        begin
            @(negedge clk); sw_addr = a; sw_acc = 1;
            @(negedge clk); sw_acc = 0;
            @(negedge clk);
        end
    endtask

    integer i;
    integer read_errors = 0;
    integer reads_done  = 0;
    reg [7:0] expect_v;

    // Referenzabbild des RAM-Inhalts
    reg [7:0] shadow [0:1023];

    initial begin
        for (i = 0; i < 1024; i = i + 1) begin
            mem[i]    = i[7:0] ^ 8'h5A;
            shadow[i] = i[7:0] ^ 8'h5A;
        end
    end

    // -- Ablauf --------------------------------------------------------------
    integer cyc;
    initial begin
        repeat (10) @(posedge clk);
        rst_n = 1;
        repeat (5) @(posedge clk);

        $display("");
        $display("=== M5a Arbiter und Soft Switches ===");
        $display("");

        // 1) Nur lesen, ohne CPU-Aktivitaet
        for (cyc = 0; cyc < 64; cyc = cyc + 1) begin
            @(negedge clk);
            v_addr = cyc;
            // auf den naechsten Video-Zugriff plus Latenz warten
            wait (phase == 4'd2); @(posedge clk);
            @(posedge clk); @(posedge clk);
            if (v_data !== shadow[cyc]) read_errors = read_errors + 1;
            reads_done = reads_done + 1;
        end
        check(read_errors == 0, "Video liest korrekt, CPU untaetig");

        // 2) CPU schreibt, waehrend das Video liest - beides jeden Zyklus
        read_errors = 0;
        for (cyc = 0; cyc < 128; cyc = cyc + 1) begin
            @(negedge clk);
            v_addr = cyc[9:0];
            c_addr = 16'd512 + cyc[8:0];
            c_din  = cyc[7:0] ^ 8'h33;
            c_we   = 1'b1;

            wait (phase == 4'd2); @(posedge clk);
            @(posedge clk); @(posedge clk);
            if (v_data !== shadow[cyc]) begin
                if (read_errors < 3)
                    $display("    Zyklus %0d: v_data %02h, erwartet %02h",
                             cyc, v_data, shadow[cyc]);
                read_errors = read_errors + 1;
            end

            // Schreibvorgang abwarten und im Referenzabbild nachziehen
            wait (phase == 4'd9); @(posedge clk); @(posedge clk);
            shadow[512 + cyc[8:0]] = cyc[7:0] ^ 8'h33;
        end
        c_we = 0;
        check(read_errors == 0,
              "Video liest korrekt, waehrend die CPU gleichzeitig schreibt");

        // 3) Geschriebene Daten zuruecklesen
        read_errors = 0;
        for (cyc = 0; cyc < 128; cyc = cyc + 1) begin
            @(negedge clk);
            v_addr = 16'd512 + cyc[8:0];
            wait (phase == 4'd2); @(posedge clk);
            @(posedge clk); @(posedge clk);
            if (v_data !== (cyc[7:0] ^ 8'h33)) read_errors = read_errors + 1;
        end
        check(read_errors == 0, "CPU-Schreibvorgaenge sind im RAM angekommen");

        // 4) Soft Switches
        check(text_mode && !mixed_mode && !page2 && !hires_mode,
              "Startzustand: Text, Vollbild, Seite 1, LoRes");

        sw_touch(16'hC050); check(!text_mode,  "$C050 schaltet auf Grafik");
        sw_touch(16'hC051); check( text_mode,  "$C051 schaltet auf Text");
        sw_touch(16'hC053); check( mixed_mode, "$C053 schaltet gemischt ein");
        sw_touch(16'hC052); check(!mixed_mode, "$C052 schaltet gemischt aus");
        sw_touch(16'hC055); check( page2,      "$C055 waehlt Seite 2");
        sw_touch(16'hC054); check(!page2,      "$C054 waehlt Seite 1");
        sw_touch(16'hC057); check( hires_mode, "$C057 waehlt HiRes");
        sw_touch(16'hC056); check(!hires_mode, "$C056 waehlt LoRes");

        // benachbarte Adressen duerfen nichts ausloesen
        sw_touch(16'hC051);
        sw_touch(16'hC060);
        check(text_mode, "$C060 laesst die Schalter unveraendert");
        sw_touch(16'hC04F);
        check(text_mode, "$C04F laesst die Schalter unveraendert");

        $display("");
        if (errors == 0) $display("  M5a BESTANDEN");
        else             $display("  M5a FEHLGESCHLAGEN: %0d Fehler", errors);
        $display("");
        $finish;
    end

    initial begin
        #20_000_000;
        $display("  FAIL  Timeout");
        $finish;
    end

endmodule

`default_nettype wire
