`timescale 1ns/1ps
`default_nettype none
// ---------------------------------------------------------------------------
// Game Port
//
// Der Apple II misst die Stellung eines Paddles nicht als Zahl, sondern als
// ZEIT: Ein Zugriff auf $C070 startet die Zeitglieder, und solange eines
// laeuft, meldet sein Register eine gesetzte Sieben. Das Programm zaehlt in
// einer Schleife mit, wie lange das dauert - daraus wird der Wert 0 bis 255.
// Ein Schritt dauert im Original etwa elf Mikrosekunden.
//
//   $C070   Zeitglieder starten (lesen oder schreiben)
//   $C064   Bit 7 gesetzt, solange das waagerechte Zeitglied laeuft
//   $C065   dasselbe senkrecht
//   $C061   offener Apfel / Knopf 0
//   $C062   geschlossener Apfel / Knopf 1
//
// OHNE JOYSTICK
//
// Die Stellung kommt von den Pfeiltasten: Eine gehaltene Taste bewegt den
// Wert stetig, wie ein gedrehtes Paddle. Die beiden Alt-Tasten sind die
// Knoepfe. Ist spaeter ein Joystick angeschlossen, treten seine Werte an
// die Stelle - die Register bleiben dieselben.
// ---------------------------------------------------------------------------

module gameport #(
    parameter SCHRITT    = 157,        // elf Mikrosekunden bei 14,3 MHz
    parameter TASTENTAKT = 57_000      // alle 4 ms ein Schritt
) (
    input  wire        clk,
    input  wire        rst_n,
    input  wire [15:0] addr,
    input  wire        access,
    output wire [7:0]  data_out,
    output wire        sel,

    input  wire        key_left,
    input  wire        key_right,
    input  wire        key_up,
    input  wire        key_down,
    input  wire        key_alt_l,
    input  wire        key_alt_r,

    // Vom Knueppel, sobald einer steckt
    input  wire [7:0]  js_x,
    input  wire [7:0]  js_y,
    input  wire        js_da,
    input  wire        js_btn      // gedrueckt = eins
);

    // -- Stellung aus den Pfeiltasten -----------------------------------------
    reg [7:0]  pdl0 = 8'd128;
    reg [7:0]  pdl1 = 8'd128;
    reg [16:0] tcnt = 17'd0;

    // Steckt ein Knueppel, zaehlen seine Werte; sonst die Tasten.
    wire [7:0] pdl0_eff = js_da ? js_x : pdl0;
    wire [7:0] pdl1_eff = js_da ? js_y : pdl1;

    always @(posedge clk) begin
        if (!rst_n) begin
            pdl0 <= 8'd128;
            pdl1 <= 8'd128;
            tcnt <= 17'd0;
        end else if (tcnt >= TASTENTAKT - 1) begin
            tcnt <= 17'd0;
            if (key_left  && pdl0 != 8'd0)   pdl0 <= pdl0 - 8'd1;
            if (key_right && pdl0 != 8'd255) pdl0 <= pdl0 + 8'd1;
            if (key_up    && pdl1 != 8'd0)   pdl1 <= pdl1 - 8'd1;
            if (key_down  && pdl1 != 8'd255) pdl1 <= pdl1 + 8'd1;
        end else begin
            tcnt <= tcnt + 17'd1;
        end
    end

    // -- Zeitglieder ----------------------------------------------------------
    wire trigger = access & (addr[15:8] == 8'hC0) & (addr[7:4] == 4'h7);

    reg [17:0] t0, t1;
    always @(posedge clk) begin
        if (!rst_n) begin
            t0 <= 18'd0;
            t1 <= 18'd0;
        end else if (trigger) begin
            t0 <= pdl0_eff * SCHRITT + SCHRITT;
            t1 <= pdl1_eff * SCHRITT + SCHRITT;
        end else begin
            if (t0 != 18'd0) t0 <= t0 - 18'd1;
            if (t1 != 18'd0) t1 <= t1 - 18'd1;
        end
    end

    // -- Was die CPU liest ----------------------------------------------------
    assign sel = (addr[15:8] == 8'hC0) &
                 ((addr[7:0] == 8'h61) | (addr[7:0] == 8'h62) |
                  (addr[7:4] == 4'h6)  | (addr[7:4] == 4'h7));

    reg [7:0] do_r;
    always @(*)
        case (addr[7:0])
            // Der Knopf am Knueppel wirkt wie der offene Apfel
            8'h61:   do_r = {key_alt_l | js_btn, 7'd0};
            8'h62:   do_r = {key_alt_r, 7'd0};
            8'h64:   do_r = {t0 != 18'd0, 7'd0};
            8'h65:   do_r = {t1 != 18'd0, 7'd0};
            default: do_r = 8'h00;
        endcase

    assign data_out = do_r;

endmodule
`default_nettype wire
