`timescale 1ns/1ps
`default_nettype none
// ---------------------------------------------------------------------------
// Joystick ueber den eingebauten Analog-Digital-Wandler
//
// Der Artix-7 hat einen Wandler an Bord, den XADC. Am Cmod sind die beiden
// Analogeingaenge DIP-Pin 15 und 16 fest mit seinen Kanaelen vaux4 und
// vaux12 verbunden; das Board teilt die 0 bis 3,3 Volt selbst auf die 0 bis
// 1 Volt herunter, die der Wandler erwartet. Voller Ausschlag des Knueppels
// ergibt also vollen Messbereich.
//
// Der Wandler laeuft selbsttaetig im Dauerlauf ueber beide Kanaele; dieser
// Baustein holt die Ergebnisse nur noch ab und gibt die oberen acht Bit
// weiter - mehr braucht ein Apple-Paddle nicht.
//
// ERKENNUNG: Ohne Joystick liegt der Eingang ueber den Teiler des Boards an
// Masse und misst nahe null. Sobald eine Achse deutlich darueber liegt,
// steckt einer, und das wird gemerkt. So bleiben die Pfeiltasten brauchbar,
// solange nichts angeschlossen ist.
// ---------------------------------------------------------------------------

module xadc_paddle #(
    // Nur die senkrechte Achse laeuft andersherum als beim Apple ueblich.
    // An der Maschine gemessen: links 0, rechts 236 - das passt schon;
    // oben 237, unten 0 - das muss gedreht werden.
    parameter UMDREHEN_X = 0,
    parameter UMDREHEN_Y = 1,

    // -- Die Mitte liegt nicht in der Mitte -----------------------------------
    //
    // Der Analogeingang des Boards hat rund 3,3 kOhm gegen Masse, das
    // Potentiometer im Knueppel 10 kOhm. In Mittelstellung hat das
    // Potentiometer seinen hoechsten Innenwiderstand, der Eingang zieht die
    // Spannung dort am staerksten herunter - an den Anschlaegen dagegen
    // kaum. Gemessen liegt die Mitte deshalb bei 65 von 236 statt bei 118.
    //
    // Gleichmaessiges Dehnen wuerde die Mitte verfehlen. Deshalb wird in
    // ZWEI Abschnitten gerechnet: vom Anschlag bis zur Mitte auf 0 bis 128,
    // von der Mitte bis zum anderen Anschlag auf 128 bis 255. Die Mitte
    // trifft damit genau, und die Kennlinie bleibt stetig.
    //
    // Die Zahlen stammen aus einer Messung mit PDL(0) und PDL(1); bei einem
    // anderen Knueppel koennen sie abweichen.
    parameter MITTE_X = 65,  parameter VOLL_X = 236,
    parameter MITTE_Y = 64,  parameter VOLL_Y = 237
) (
    input  wire       clk,
    input  wire       rst_n,

    input  wire       vauxp4,  input wire vauxn4,      // DIP-Pin 15
    input  wire       vauxp12, input wire vauxn12,     // DIP-Pin 16

    output reg  [7:0] js_x,
    output reg  [7:0] js_y,
    output reg        js_da
);

    // Steigung der beiden Abschnitte, um 256 hochgerechnet, damit im
    // FPGA nur multipliziert und geschoben werden muss.
    localparam [15:0] K1_X = (128 * 256) / MITTE_X;
    localparam [15:0] K2_X = (127 * 256) / (VOLL_X - MITTE_X);
    localparam [15:0] K1_Y = (128 * 256) / MITTE_Y;
    localparam [15:0] K2_Y = (127 * 256) / (VOLL_Y - MITTE_Y);

    function [7:0] dehnen;
        input [7:0]  roh;
        input [7:0]  mitte;
        input [15:0] k1;
        input [15:0] k2;
        reg   [23:0] gross;
        begin
            if (roh <= mitte) begin
                gross  = roh * k1;
                dehnen = (gross >> 8) > 24'd128 ? 8'd128 : (gross >> 8);
            end else begin
                gross  = (roh - mitte) * k2;
                dehnen = ((gross >> 8) + 24'd128) > 24'd255
                           ? 8'd255 : ((gross >> 8) + 8'd128);
            end
        end
    endfunction

    reg  [6:0]  daddr;
    reg         den;
    wire        drdy;
    wire [15:0] ddata;
    reg  [1:0]  st;
    reg  [7:0]  warte;
    reg         welcher;      // 0 = waagerecht, 1 = senkrecht

    localparam S_RUHE = 2'd0, S_ANFRAGE = 2'd1, S_WARTEN = 2'd2;

    always @(posedge clk) begin
        if (!rst_n) begin
            st      <= S_RUHE;
            den     <= 1'b0;
            daddr   <= 7'h14;
            welcher <= 1'b0;
            warte   <= 8'd0;
            js_x    <= 8'd128;
            js_y    <= 8'd128;
            js_da   <= 1'b0;
        end else begin
            den <= 1'b0;
            case (st)
                S_RUHE: begin
                    if (warte == 8'd0) begin
                        daddr <= welcher ? 7'h1C : 7'h14;
                        st    <= S_ANFRAGE;
                    end else begin
                        warte <= warte - 8'd1;
                    end
                end
                S_ANFRAGE: begin
                    den <= 1'b1;
                    st  <= S_WARTEN;
                end
                S_WARTEN: begin
                    if (drdy) begin
                        // Der Messwert steht links ausgerichtet in den
                        // oberen zwoelf Bit; acht davon genuegen.
                        // Erst dehnen, dann gegebenenfalls umdrehen
                        if (welcher)
                            js_y <= UMDREHEN_Y
                                ? (8'd255 - dehnen(ddata[15:8], MITTE_Y[7:0], K1_Y, K2_Y))
                                :           dehnen(ddata[15:8], MITTE_Y[7:0], K1_Y, K2_Y);
                        else
                            js_x <= UMDREHEN_X
                                ? (8'd255 - dehnen(ddata[15:8], MITTE_X[7:0], K1_X, K2_X))
                                :           dehnen(ddata[15:8], MITTE_X[7:0], K1_X, K2_X);
                        // Erkannt wird am GEMESSENEN Wert, nicht am
                        // umgedrehten: Umgedreht ergaebe der leere Eingang
                        // 255 und saehe aus wie ein steckender Knueppel.
                        if (ddata[15:8] > 8'd16) js_da <= 1'b1;
                        welcher <= ~welcher;
                        warte   <= 8'd200;
                        st      <= S_RUHE;
                    end
                end
                default: st <= S_RUHE;
            endcase
        end
    end

    // Dauerlauf ueber die beiden Kanaele: INIT_49 waehlt vaux4 und vaux12.
    XADC #(
        .INIT_40(16'h0000),   // keine Mittelung, Kanal aus der Folge
        .INIT_41(16'h2F0F),   // Dauerlauf, Alarme aus
        .INIT_42(16'h0400),   // Wandlertakt geteilt durch vier
        .INIT_48(16'h0000),   // keine festen Kanaele
        .INIT_49(16'h1010),   // vaux4 und vaux12
        .INIT_4A(16'h0000), .INIT_4B(16'h0000),
        .INIT_4C(16'h0000), .INIT_4D(16'h0000),
        .INIT_4E(16'h0000), .INIT_4F(16'h0000),
        .SIM_MONITOR_FILE("design.txt")
    ) u_xadc (
        .DI(16'h0000), .DADDR(daddr), .DEN(den), .DWE(1'b0),
        .DCLK(clk), .RESET(~rst_n), .DO(ddata), .DRDY(drdy),
        // Bit 12 ist vaux12, Bit 4 ist vaux4: 3 + 1 + 7 + 1 + 4 = 16 Bit
        .VAUXP({3'b000, vauxp12, 7'b0000000, vauxp4, 4'b0000}),
        .VAUXN({3'b000, vauxn12, 7'b0000000, vauxn4, 4'b0000}),
        .VP(1'b0), .VN(1'b0),
        .CONVST(1'b0), .CONVSTCLK(1'b0),
        .JTAGLOCKED(), .JTAGMODIFIED(), .JTAGBUSY(),
        .ALM(), .OT(), .MUXADDR(), .CHANNEL(), .EOC(), .EOS(), .BUSY()
    );

endmodule
`default_nettype wire
