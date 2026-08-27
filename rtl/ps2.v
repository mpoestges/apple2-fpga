// ---------------------------------------------------------------------------
// Apple II - M6: PS/2-Tastatur
//
// Zwei Stufen:
//   ps2_rx        Bitebene - Synchronisierung, Entprellung, 11-Bit-Rahmen
//   ps2_keyboard  Scancodes -> ASCII, Modifier, Apple-II-Latch bei $C000
//
// Die Tastatur ist Taktherr, nicht das FPGA. Beide Leitungen sind
// Open-Collector: die Tastatur zieht nach Masse und laesst sonst los.
// Deshalb Pull-ups nach 3,3 V - dann bleiben die Pegel FPGA-tauglich,
// obwohl die Tastatur selbst mit 5 V versorgt wird.
//
// Rahmenformat, LSB zuerst:
//   Start (0), D0..D7, Paritaet (ungerade), Stopp (1)
// ---------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module ps2_rx #(
    parameter FILTER = 8            // Takte, die ein Pegel stabil sein muss
) (
    input  wire       clk,
    input  wire       rst_n,
    input  wire       ps2_clk,      // vom Stecker
    input  wire       ps2_dat,

    output reg  [7:0] scancode,
    output reg        valid,        // ein Takt breit
    output reg        parity_err,
    output reg        frame_err
);

    // -- Synchronisierung ins Taktnetz ---------------------------------------
    reg [2:0] clk_sync, dat_sync;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            clk_sync <= 3'b111;
            dat_sync <= 3'b111;
        end else begin
            clk_sync <= {clk_sync[1:0], ps2_clk};
            dat_sync <= {dat_sync[1:0], ps2_dat};
        end
    end

    // -- Entprellung: der Pegel muss FILTER Takte stabil anliegen -------------
    reg [$clog2(FILTER+1)-1:0] fcnt;
    reg clk_stable, clk_stable_d;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            fcnt       <= 0;
            clk_stable <= 1'b1;
        end else if (clk_sync[2] == clk_stable) begin
            fcnt <= 0;
        end else if (fcnt == FILTER-1) begin
            fcnt       <= 0;
            clk_stable <= clk_sync[2];
        end else begin
            fcnt <= fcnt + 1'b1;
        end
    end

    always @(posedge clk or negedge rst_n)
        if (!rst_n) clk_stable_d <= 1'b1;
        else        clk_stable_d <= clk_stable;

    wire clk_falling = clk_stable_d & ~clk_stable;

    // -- Rahmen einsammeln ----------------------------------------------------
    reg [3:0]  bitcnt;
    reg [10:0] shifter;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            bitcnt     <= 0;
            shifter    <= 0;
            scancode   <= 0;
            valid      <= 1'b0;
            parity_err <= 1'b0;
            frame_err  <= 1'b0;
        end else begin
            valid      <= 1'b0;
            parity_err <= 1'b0;
            frame_err  <= 1'b0;

            if (clk_falling) begin
                shifter <= {dat_sync[2], shifter[10:1]};
                if (bitcnt == 4'd10) begin
                    bitcnt <= 0;
                    // Achtung: die Schiebeoperation oben ist nichtblockierend
                    // und hier noch nicht wirksam. shifter enthaelt den Stand
                    // nach 10 Bits, das 11. (Stopp) liegt noch auf der Leitung:
                    //   [1] Start, [9:2] Daten, [10] Paritaet, dat_sync[2] Stopp
                    if (shifter[1] != 1'b0 || dat_sync[2] != 1'b1) begin
                        frame_err <= 1'b1;
                    end else if (^{shifter[9:2], shifter[10]} != 1'b1) begin
                        parity_err <= 1'b1;
                    end else begin
                        scancode <= shifter[9:2];
                        valid    <= 1'b1;
                    end
                end else begin
                    bitcnt <= bitcnt + 1'b1;
                end
            end
        end
    end

endmodule


// ---------------------------------------------------------------------------
// Scancodes -> ASCII, Modifier, Apple-II-Latch
//
// Der Apple II liest die Tastatur bei $C000:
//   Bit 7    gesetzt, solange ein Zeichen bereitsteht
//   Bit 6..0 ASCII
// Ein Zugriff auf $C010 loescht das Strobe-Bit.
//
// Break-Codes ($F0-Praefix) muessen erkannt und verworfen werden, sonst
// loest jedes Loslassen ein weiteres Zeichen aus.
// ---------------------------------------------------------------------------
module ps2_keyboard #(
    parameter NORMAL_FILE = "rtl/ps2_normal.hex",
    parameter SHIFT_FILE  = "rtl/ps2_shift.hex"
) (
    input  wire        clk,
    input  wire        rst_n,

    input  wire [7:0]  scancode,
    input  wire        sc_valid,

    input  wire [15:0] addr,
    input  wire        access,       // ein Takt breit, bei jedem Buszugriff
    output wire [7:0]  data_out,     // Antwort auf $C000

    output reg         reset_req     // Ctrl + Escape als Reset-Ersatz
);

    reg [7:0] tab_normal [0:255];
    reg [7:0] tab_shift  [0:255];
    initial begin
        $readmemh(NORMAL_FILE, tab_normal);
        $readmemh(SHIFT_FILE,  tab_shift);
    end

    localparam [7:0] SC_BREAK    = 8'hF0;
    localparam [7:0] SC_EXTEND   = 8'hE0;
    localparam [7:0] SC_LSHIFT   = 8'h12;
    localparam [7:0] SC_RSHIFT   = 8'h59;
    localparam [7:0] SC_CTRL     = 8'h14;
    localparam [7:0] SC_ESC      = 8'h76;

    reg break_next, extend_next;
    reg lshift, rshift, ctrl;
    reg [6:0] key_ascii;
    reg       strobe;

    wire shifted = lshift | rshift;
    wire [7:0] mapped = shifted ? tab_shift[scancode] : tab_normal[scancode];

    wire kbd_read   = access && (addr == 16'hC000);
    wire kbd_clear  = access && (addr == 16'hC010);

    assign data_out = {strobe, key_ascii};

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            break_next  <= 1'b0;
            extend_next <= 1'b0;
            lshift      <= 1'b0;
            rshift      <= 1'b0;
            ctrl        <= 1'b0;
            key_ascii   <= 7'd0;
            strobe      <= 1'b0;
            reset_req   <= 1'b0;
        end else begin
            reset_req <= 1'b0;

            if (sc_valid) begin
                case (scancode)
                    SC_BREAK:  break_next  <= 1'b1;
                    SC_EXTEND: extend_next <= 1'b1;
                    default: begin
                        break_next  <= 1'b0;
                        extend_next <= 1'b0;

                        case (scancode)
                            SC_LSHIFT: lshift <= ~break_next;
                            SC_RSHIFT: rshift <= ~break_next;
                            SC_CTRL:   ctrl   <= ~break_next;
                            default:
                                if (!break_next) begin
                                    if (ctrl && scancode == SC_ESC) begin
                                        reset_req <= 1'b1;
                                    end else if (mapped != 8'h00) begin
                                        // Ctrl macht aus einem Buchstaben den
                                        // zugehoerigen Steuercode: A -> $01
                                        if (ctrl && mapped >= 8'h40 && mapped <= 8'h5F)
                                            key_ascii <= mapped[6:0] - 7'h40;
                                        else
                                            key_ascii <= mapped[6:0];
                                        strobe <= 1'b1;
                                    end
                                end
                        endcase
                    end
                endcase
            end

            if (kbd_clear) strobe <= 1'b0;
        end
    end

endmodule

`default_nettype wire
