// ---------------------------------------------------------------------------
// M6 - PS/2-Tastatur
//
// Die Testbench spielt die Tastatur: sie erzeugt Takt und Daten auf der
// PS/2-Leitung, so wie es ein echtes Geraet tut. Damit wird die gesamte
// Kette geprueft - Synchronisierung, Entprellung, Rahmenerkennung,
// Scancode-Uebersetzung, Modifier und der Latch bei $C000.
// ---------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module tb_ps2;

    localparam real MASTER_PERIOD = 69.8413;      // 14,31818 MHz
    localparam real PS2_HALF      = 40_000.0;     // ~12,5 kHz PS/2-Takt

    reg clk = 0, rst_n = 0;
    always #(MASTER_PERIOD/2.0) clk = ~clk;

    reg ps2_clk = 1, ps2_dat = 1;

    wire [7:0] scancode;
    wire       sc_valid, parity_err, frame_err;

    ps2_rx u_rx (
        .clk(clk), .rst_n(rst_n),
        .ps2_clk(ps2_clk), .ps2_dat(ps2_dat),
        .scancode(scancode), .valid(sc_valid),
        .parity_err(parity_err), .frame_err(frame_err)
    );

    reg  [15:0] addr   = 0;
    reg         access = 0;
    wire [7:0]  data_out;
    wire        reset_req;

    ps2_keyboard u_kbd (
        .clk(clk), .rst_n(rst_n),
        .scancode(scancode), .sc_valid(sc_valid),
        .addr(addr), .access(access), .data_out(data_out),
        .reset_req(reset_req)
    );

    integer errors = 0;

    // Beobachter fuer Fehlerzaehler und Reset - muss vor der ersten
    // Verwendung deklariert sein, sonst meckert Icarus beim Elaborieren.
    integer err_count = 0;
    reg     reset_seen = 0;
    always @(posedge clk) begin
        if (rst_n && (parity_err || frame_err)) err_count = err_count + 1;
        if (rst_n && reset_req) reset_seen = 1;
    end

    task check(input cond, input [511:0] name);
        begin
            if (cond) $display("  PASS  %0s", name);
            else begin $display("  FAIL  %0s", name); errors = errors + 1; end
        end
    endtask

    // -- Die Testbench spielt Tastatur ---------------------------------------
    task ps2_send(input [7:0] b);
        integer i;
        reg par;
        begin
            par = ~^b;                       // ungerade Paritaet
            // Startbit
            ps2_dat = 1'b0;  #PS2_HALF;
            ps2_clk = 1'b0;  #PS2_HALF;  ps2_clk = 1'b1;
            // Datenbits, LSB zuerst
            for (i = 0; i < 8; i = i + 1) begin
                ps2_dat = b[i];  #PS2_HALF;
                ps2_clk = 1'b0;  #PS2_HALF;  ps2_clk = 1'b1;
            end
            // Paritaet
            ps2_dat = par;   #PS2_HALF;
            ps2_clk = 1'b0;  #PS2_HALF;  ps2_clk = 1'b1;
            // Stoppbit
            ps2_dat = 1'b1;  #PS2_HALF;
            ps2_clk = 1'b0;  #PS2_HALF;  ps2_clk = 1'b1;
            #PS2_HALF;
        end
    endtask

    // Ein vollstaendiger Tastendruck: Make, dann Break
    task press(input [7:0] sc);
        begin
            ps2_send(sc);
            ps2_send(8'hF0);
            ps2_send(sc);
        end
    endtask

    task bus(input [15:0] a);
        begin
            @(negedge clk); addr = a; access = 1'b1;
            @(negedge clk); access = 1'b0;
            @(negedge clk);
        end
    endtask

    // -- Ablauf --------------------------------------------------------------
    localparam SC_A = 8'h1C, SC_B = 8'h32, SC_1 = 8'h16, SC_C = 8'h21;
    localparam SC_ENTER = 8'h5A, SC_SPACE = 8'h29, SC_ESC = 8'h76;
    localparam SC_LSHIFT = 8'h12, SC_CTRL = 8'h14;

    integer i;
    reg [7:0] got;

    initial begin
        repeat (20) @(posedge clk);
        rst_n = 1;
        repeat (10) @(posedge clk);

        $display("");
        $display("=== M6 PS/2-Tastatur ===");
        $display("");

        // 1) Strobe ist nach Reset geloescht
        bus(16'hC000);
        check(data_out[7] == 1'b0, "nach Reset kein Zeichen im Latch");

        // 2) Einfacher Tastendruck
        press(SC_A);
        bus(16'hC000);
        got = data_out;
        check(got == 8'hC1, "Taste A liefert $C1 (Strobe + 'A')");

        // 3) Strobe bleibt stehen, bis $C010 gelesen wird
        bus(16'hC000);
        check(data_out[7] == 1'b1, "Strobe bleibt bis zum Loeschen gesetzt");
        bus(16'hC010);
        bus(16'hC000);
        check(data_out[7] == 1'b0, "$C010 loescht das Strobe");
        check(data_out[6:0] == 7'h41, "ASCII bleibt nach dem Loeschen erhalten");

        // 4) Break-Codes duerfen kein Zeichen erzeugen
        bus(16'hC010);
        ps2_send(8'hF0);
        ps2_send(SC_B);
        bus(16'hC000);
        check(data_out[7] == 1'b0, "Break-Code erzeugt kein Zeichen");

        // 5) Buchstaben sind immer Grossbuchstaben
        press(SC_B);
        bus(16'hC000);
        check(data_out == 8'hC2, "Taste B liefert $C2 ('B', kein Kleinbuchstabe)");

        // 6) Shift wirkt auf Ziffern
        bus(16'hC010);
        ps2_send(SC_LSHIFT);          // Shift gedrueckt halten
        press(SC_1);
        bus(16'hC000);
        check(data_out == 8'hA1, "Shift+1 liefert '!' ($A1)");
        ps2_send(8'hF0); ps2_send(SC_LSHIFT);   // Shift loslassen

        bus(16'hC010);
        press(SC_1);
        bus(16'hC000);
        check(data_out == 8'hB1, "ohne Shift liefert 1 wieder '1' ($B1)");

        // 7) Ctrl erzeugt Steuercodes
        bus(16'hC010);
        ps2_send(SC_CTRL);
        press(SC_C);
        bus(16'hC000);
        check(data_out == 8'h83, "Ctrl+C liefert $03");
        ps2_send(8'hF0); ps2_send(SC_CTRL);

        // 8) Enter liefert CR, Leertaste Leerzeichen
        bus(16'hC010);
        press(SC_ENTER);
        bus(16'hC000);
        check(data_out == 8'h8D, "Enter liefert CR ($0D)");

        bus(16'hC010);
        press(SC_SPACE);
        bus(16'hC000);
        check(data_out == 8'hA0, "Leertaste liefert $A0");

        // 9) Schnelle Folge - jedes Zeichen muss ankommen
        bus(16'hC010);
        press(SC_A); bus(16'hC000);
        check(data_out == 8'hC1, "erstes Zeichen einer Folge");
        bus(16'hC010);
        press(SC_B); bus(16'hC000);
        check(data_out == 8'hC2, "zweites Zeichen einer Folge");
        bus(16'hC010);
        press(SC_C); bus(16'hC000);
        check(data_out == 8'hC3, "drittes Zeichen einer Folge");

        // 10) Keine Rahmen- oder Paritaetsfehler im gesamten Durchlauf
        check(err_count == 0, "keine Rahmen- oder Paritaetsfehler");

        // 11) Ctrl+Escape als Reset
        ps2_send(SC_CTRL);
        ps2_send(SC_ESC);
        repeat (5) @(posedge clk);
        check(reset_seen, "Ctrl+Escape loest Reset aus");

        $display("");
        if (errors == 0) $display("  M6 BESTANDEN");
        else             $display("  M6 FEHLGESCHLAGEN: %0d Fehler", errors);
        $display("");
        $finish;
    end

    initial begin
        #200_000_000;
        $display("  FAIL  Timeout");
        $finish;
    end

endmodule

`default_nettype wire
