`timescale 1ns/1ps
// ---------------------------------------------------------------------------
// Apple II - M5: Speicherzugriff im Halbtaktverfahren
//
// Wozniaks Kerntrick: CPU und Video teilen sich denselben Speicher, jeweils
// in einer Haelfte des 1-MHz-Zyklus. Das Video holt sein Byte, waehrend die
// CPU noch nicht zugreift - und umgekehrt. Deshalb kam der Apple II ohne
// separaten Bildspeicher und ohne Wartezyklen aus.
//
//   phase 0..6   Phi0 high   -> Video greift zu
//   phase 7..13  Phi0 low    -> CPU greift zu
//
// Damit ist das RAM einfach-portig, genau wie im Original. Ein Dual-Port-
// BRAM waere im FPGA einfacher, wuerde aber das Verhalten nicht abbilden -
// und spaeter bei den Farbartefakten und beim Disk-II-Timing fehlen.
//
// Die Zugriffszeitpunkte liegen bewusst nicht am Rand der Halbzyklen,
// sondern in deren Mitte: so bleibt Luft fuer Adressaufbau und die
// registrierte RAM-Ausgabe.
// ---------------------------------------------------------------------------
`default_nettype none

module mem_arb #(
    parameter VIDEO_SLOT = 4'd2,    // Zugriffszeitpunkt Video   (Phi0 high)
    parameter CPU_SLOT   = 4'd9     // Zugriffszeitpunkt CPU     (Phi0 low)
) (
    input  wire        clk,
    input  wire        rst_n,
    input  wire [3:0]  phase,

    // Videoseite - nur lesend
    input  wire [15:0] v_addr,
    output reg  [7:0]  v_data,

    // CPU-Seite
    input  wire [15:0] c_addr,
    input  wire [7:0]  c_din,
    input  wire        c_we,
    output reg  [7:0]  c_data,

    // gemeinsames einfach-portiges RAM
    output wire [15:0] ram_addr,
    output wire [7:0]  ram_din,
    output wire        ram_we,
    input  wire [7:0]  ram_dout
);

    wire video_turn = (phase <  4'd7);
    wire v_access   = (phase == VIDEO_SLOT);
    wire c_access   = (phase == CPU_SLOT);

    // Adressmultiplexer: waehrend der Videohaelfte liegt die Videoadresse an,
    // sonst die der CPU. Der Schreibimpuls nur im CPU-Zeitschlitz.
    assign ram_addr = video_turn ? v_addr : c_addr;
    assign ram_din  = c_din;
    assign ram_we   = c_we & c_access;

    // Die RAM-Ausgabe ist registriert, also einen Takt nach dem Zugriff gueltig.
    reg v_pending, c_pending;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            v_pending <= 1'b0;
            c_pending <= 1'b0;
            v_data    <= 8'd0;
            c_data    <= 8'd0;
        end else begin
            v_pending <= v_access;
            c_pending <= c_access;
            if (v_pending) v_data <= ram_dout;
            if (c_pending) c_data <= ram_dout;
        end
    end

endmodule


// ---------------------------------------------------------------------------
// Soft Switches $C050-$C057
//
// Jeder Zugriff - lesend oder schreibend - schaltet um. Die geraden
// Adressen loeschen, die ungeraden setzen.
//
//   $C050 / $C051   Grafik    / Text
//   $C052 / $C053   Vollbild  / gemischt (4 Textzeilen unten)
//   $C054 / $C055   Seite 1   / Seite 2
//   $C056 / $C057   LoRes     / HiRes
// ---------------------------------------------------------------------------
module softswitch (
    input  wire        clk,
    input  wire        rst_n,
    input  wire [15:0] addr,
    input  wire        access,      // ein Takt breit, bei jedem Buszugriff

    output reg         text_mode,
    output reg         mixed_mode,
    output reg         page2,
    output reg         hires_mode
);

    wire sel = access && (addr[15:4] == 12'hC05);

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            // Der Apple II startet im Textmodus, Seite 1, LoRes.
            text_mode  <= 1'b1;
            mixed_mode <= 1'b0;
            page2      <= 1'b0;
            hires_mode <= 1'b0;
        end else if (sel) begin
            case (addr[3:0])
                4'h0: text_mode  <= 1'b0;
                4'h1: text_mode  <= 1'b1;
                4'h2: mixed_mode <= 1'b0;
                4'h3: mixed_mode <= 1'b1;
                4'h4: page2      <= 1'b0;
                4'h5: page2      <= 1'b1;
                4'h6: hires_mode <= 1'b0;
                4'h7: hires_mode <= 1'b1;
                default: ;
            endcase
        end
    end

endmodule

`default_nettype wire
