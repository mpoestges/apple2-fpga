`timescale 1ns/1ps
// ---------------------------------------------------------------------------
// Apple II - M7: Speicherplan
//
//   $0000-$BFFF   RAM, 48 KB          - enthaelt auch die Textseiten
//   $C000-$C0FF   I/O                 - Tastatur, Soft Switches, Lautsprecher
//   $C100-$CFFF   Steckplatz-ROM      - vorerst unbelegt, liefert $FF
//   $D000-$FFFF   ROM, 12 KB          - Bring-up-Monitor, spaeter Applesoft
//
// Das RAM ist einfach-portig und wird ueber den Arbiter aus M5 zwischen
// Video und CPU aufgeteilt. ROM und I/O liegen ausserhalb des Arbiters,
// weil das Video dort nie zugreift.
//
// BRAM-Bedarf: 48 KB RAM = 384 Kbit, 12 KB ROM = 96 Kbit.
// Zusammen unter 500 Kbit von 1800 im XC7A35T - kein externes SRAM noetig.
// ---------------------------------------------------------------------------
`default_nettype none

module memmap #(
    parameter ROM_FILE = "rtl/rom_d000.hex"
) (
    input  wire        clk,
    input  wire        rst_n,
    input  wire [3:0]  phase,

    // Videoseite - liest immer aus dem RAM
    input  wire [15:0] v_addr,
    output wire [7:0]  v_data,

    // CPU-Seite
    input  wire [15:0] c_addr,
    input  wire [7:0]  c_din,
    input  wire        c_we,
    output wire [7:0]  c_dout,

    // I/O-Bereich nach aussen
    output wire        io_sel,       // $C000-$C0FF
    input  wire [7:0]  io_dout,

    // Dekodierung nach aussen, fuer Debug und Zusicherungen
    output wire        ram_sel,
    output wire        rom_sel,
    output wire        slot_sel
);

    // -- Adressdekodierung ---------------------------------------------------
    assign ram_sel  = (c_addr < 16'hC000);
    assign io_sel   = (c_addr[15:8] == 8'hC0);
    assign slot_sel = (c_addr >= 16'hC100) && (c_addr < 16'hD000);
    assign rom_sel  = (c_addr >= 16'hD000);

    // -- Arbiter und RAM -----------------------------------------------------
    wire [15:0] ram_addr;
    wire [7:0]  ram_din, ram_dout;
    wire        ram_we;
    wire [7:0]  c_ram_data;

    mem_arb u_arb (
        .clk(clk), .rst_n(rst_n), .phase(phase),
        .v_addr(v_addr), .v_data(v_data),
        .c_addr(c_addr), .c_din(c_din),
        .c_we(c_we & ram_sel),          // nur der RAM-Bereich ist beschreibbar
        .c_data(c_ram_data),
        .ram_addr(ram_addr), .ram_din(ram_din),
        .ram_we(ram_we), .ram_dout(ram_dout)
    );

    reg [7:0] ram [0:49151];            // $0000-$BFFF
    reg [7:0] ram_q;
    integer i;
    initial for (i = 0; i < 49152; i = i + 1) ram[i] = 8'h00;

    always @(posedge clk) begin
        if (ram_we && ram_addr < 16'hC000) ram[ram_addr] <= ram_din;
        ram_q <= (ram_addr < 16'hC000) ? ram[ram_addr] : 8'hFF;
    end
    assign ram_dout = ram_q;

    // -- ROM ------------------------------------------------------------------
    reg [7:0] rom [0:12287];            // $D000-$FFFF
    initial $readmemh(ROM_FILE, rom);

    reg [7:0] rom_q;
    always @(posedge clk)
        rom_q <= rom[c_addr - 16'hD000];

    // -- Lesemultiplexer -------------------------------------------------------
    // Die Auswahl wird mitverzoegert, damit sie zur registrierten
    // Speicherausgabe passt.
    reg rom_sel_d, io_sel_d, slot_sel_d;
    always @(posedge clk) begin
        rom_sel_d  <= rom_sel;
        io_sel_d   <= io_sel;
        slot_sel_d <= slot_sel;
    end

    assign c_dout = rom_sel_d  ? rom_q
                  : io_sel_d   ? io_dout
                  : slot_sel_d ? 8'hFF
                               : c_ram_data;

endmodule

`default_nettype wire
