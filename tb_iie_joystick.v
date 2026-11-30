`timescale 1ns/1ps
// Joystick am Wandler. Der XADC selbst laesst sich hier nicht nachbilden,
// deshalb steht unten ein Modell, das wie er antwortet: auf eine Anfrage
// mit der Kanaladresse liefert es nach ein paar Takten den Messwert.
module tb_iie_joystick;
    reg clk = 0;
    always #34.92 clk = ~clk;
    reg rst_n = 0;

    wire [7:0] js_x, js_y;
    wire       js_da;

    xadc_paddle u (
        .clk(clk), .rst_n(rst_n),
        .vauxp4(1'b0), .vauxn4(1'b0), .vauxp12(1'b0), .vauxn12(1'b0),
        .js_x(js_x), .js_y(js_y), .js_da(js_da)
    );

    integer errors = 0;
    task pruef(input cond, input [400:0] name);
        begin if (cond) $display("  PASS  %0s", name);
              else begin $display("  FAIL  %0s", name); errors = errors + 1; end end
    endtask

    initial begin
        repeat (10) @(posedge clk); rst_n = 1;
        $display("");
        $display("=== Joystick am Wandler ===");

        // Nichts angeschlossen: der Eingang liegt ueber den Teiler an Masse
        u.u_xadc.wert4 = 16'h0000;
        u.u_xadc.wert12 = 16'h0000;
        #2_000_000;
        pruef(js_da == 1'b0, "ohne Knueppel bleibt es bei den Pfeiltasten");
        // Die senkrechte Achse wird gedreht: Ihr leerer Eingang ergibt
        // damit 255 und saehe aus wie ein Knueppel am Anschlag. Genau
        // deshalb wird an den GEMESSENEN Werten erkannt, nicht an den
        // aufbereiteten.
        pruef(js_y == 8'd255, "leerer Eingang ergibt gedreht 255, taeuscht aber keinen Knueppel vor");

        // Die an der Maschine gemessenen Rohwerte einspeisen.
        // Erwartet wird, was der Apple braucht: PDL(0) waechst nach rechts,
        // PDL(1) waechst nach unten, Mitte bei etwa 128.
        u.u_xadc.wert4 = 16'h4100; u.u_xadc.wert12 = 16'h4000;   // Mitte
        #2_000_000;
        $display("  Mitte:  waagerecht %0d, senkrecht %0d", js_x, js_y);
        pruef(js_da == 1'b1, "steckender Knueppel wird erkannt");
        pruef(js_x > 8'd120 && js_x < 8'd136, "Mitte liegt waagerecht bei etwa 128");
        pruef(js_y > 8'd120 && js_y < 8'd136, "und senkrecht ebenso");

        u.u_xadc.wert4 = 16'h0000;                                // ganz links
        #2_000_000;
        $display("  links:  waagerecht %0d", js_x);
        pruef(js_x < 8'd8, "links ist nahe null");

        u.u_xadc.wert4 = 16'hEC00;                                // ganz rechts
        #2_000_000;
        $display("  rechts: waagerecht %0d", js_x);
        pruef(js_x > 8'd248, "rechts ist nahe 255");

        u.u_xadc.wert12 = 16'hED00;                               // ganz oben
        #2_000_000;
        $display("  oben:   senkrecht %0d", js_y);
        pruef(js_y < 8'd8, "oben ist nahe null");

        u.u_xadc.wert12 = 16'h0000;                               // ganz unten
        #2_000_000;
        $display("  unten:  senkrecht %0d", js_y);
        pruef(js_y > 8'd248, "unten ist nahe 255");

        pruef(js_da == 1'b1, "am Anschlag kein Rueckfall auf die Tasten");

        $display("");
        if (errors == 0) $display("  BESTANDEN");
        else             $display("  FEHLGESCHLAGEN: %0d", errors);
        $finish;
    end
endmodule

// Modell des Wandlers: antwortet auf eine Anfrage nach fuenf Takten
module XADC (
    input  wire [15:0] DI,   input wire [6:0] DADDR, input wire DEN,
    input  wire DWE, input wire DCLK, input wire RESET,
    output reg  [15:0] DO,   output reg DRDY,
    input  wire [15:0] VAUXP, input wire [15:0] VAUXN,
    input  wire VP, input wire VN, input wire CONVST, input wire CONVSTCLK,
    output wire JTAGLOCKED, output wire JTAGMODIFIED, output wire JTAGBUSY,
    output wire [7:0] ALM, output wire OT, output wire [4:0] MUXADDR,
    output wire [4:0] CHANNEL, output wire EOC, output wire EOS, output wire BUSY
);
    parameter INIT_40 = 0, INIT_41 = 0, INIT_42 = 0, INIT_48 = 0, INIT_49 = 0,
              INIT_4A = 0, INIT_4B = 0, INIT_4C = 0, INIT_4D = 0, INIT_4E = 0,
              INIT_4F = 0;
    parameter SIM_MONITOR_FILE = "";
    reg [15:0] wert4 = 16'h0000, wert12 = 16'h0000;
    reg [2:0]  zaehl = 3'd0;
    reg [6:0]  adr = 7'd0;
    always @(posedge DCLK) begin
        DRDY <= 1'b0;
        if (DEN) begin
            adr   <= DADDR;
            zaehl <= 3'd5;
        end else if (zaehl != 3'd0) begin
            zaehl <= zaehl - 3'd1;
            if (zaehl == 3'd1) begin
                DO   <= (adr == 7'h1C) ? wert12 : wert4;
                DRDY <= 1'b1;
            end
        end
    end
endmodule
