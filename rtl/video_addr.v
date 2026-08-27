`timescale 1ns/1ps
// ---------------------------------------------------------------------------
// Apple II - M4: Adressierung der Textseite
//
// Wozniaks Zeilenanordnung ist nicht fortlaufend. Die 24 Zeilen liegen in
// drei Gruppen zu acht, ineinander verschachtelt:
//
//   Adresse = $0400 + (Zeile mod 8) * $80 + (Zeile div 8) * $28 + Spalte
//
// Zeile  0 -> $0400      Zeile  8 -> $0428      Zeile 16 -> $0450
// Zeile  1 -> $0480      Zeile  9 -> $04A8      Zeile 17 -> $04D0
// ...
// Zeile  7 -> $0780      Zeile 15 -> $07A8      Zeile 23 -> $07D0
//
// Von 1024 Bytes sind 960 sichtbar. Die restlichen 64 sind die "Screen
// Holes", die Steckkarten als Arbeitsspeicher nutzten - je 8 Bytes am Ende
// jedes der acht $80-Bloecke.
//
// Textseite 2 liegt bei $0800, umschaltbar per Soft Switch.
// ---------------------------------------------------------------------------
`default_nettype none

module video_addr (
    input  wire [4:0]  char_row,   // 0..23
    input  wire [6:0]  char_x,     // 0..39 sichtbar
    input  wire        page2,      // 0 = $0400, 1 = $0800
    output wire [15:0] addr
);

    // Zeile mod 8 und Zeile div 8 sind bei 24 Zeilen reine Bitgriffe:
    //   char_row[2:0] = Zeile mod 8
    //   char_row[4:3] = Zeile div 8   (0..2)
    wire [2:0] row_lo = char_row[2:0];
    wire [1:0] row_hi = char_row[4:3];

    // (Zeile mod 8) * $80  ->  row_lo in Bit 9:7
    // (Zeile div 8) * $28  ->  Multiplikation mit 40
    wire [15:0] base   = page2 ? 16'h0800 : 16'h0400;
    wire [15:0] off_lo = {6'b0, row_lo, 7'b0};          // row_lo * 128
    wire [15:0] off_hi = {10'b0, row_hi, 3'b0} +
                         {8'b0,  row_hi, 5'b0};         // row_hi*8 + row_hi*32 = *40

    assign addr = base + off_lo + off_hi + {9'b0, char_x};

endmodule


// ---------------------------------------------------------------------------
// Textseiten-RAM. In M7 geht das im Haupt-RAM auf; hier eigenstaendig,
// damit M4 ohne Bus und ohne CPU pruefbar bleibt.
//
// Dual-Port: Port A fuer Video (lesen), Port B fuer CPU bzw. Testlogik.
// ---------------------------------------------------------------------------
module textram #(
    parameter INIT_FILE = ""
) (
    input  wire        clk,

    input  wire [9:0]  a_addr,     // Video, $0400-relativ
    output reg  [7:0]  a_dout,

    input  wire [9:0]  b_addr,     // CPU / Testlogik
    input  wire [7:0]  b_din,
    input  wire        b_we,
    output reg  [7:0]  b_dout
);

    reg [7:0] mem [0:1023];

    integer i;
    initial begin
        if (INIT_FILE != "") $readmemh(INIT_FILE, mem);
        else for (i = 0; i < 1024; i = i + 1) mem[i] = 8'hA0;  // Leerzeichen
    end

    always @(posedge clk) begin
        a_dout <= mem[a_addr];
        if (b_we) mem[b_addr] <= b_din;
        b_dout <= mem[b_addr];
    end

endmodule

`default_nettype wire
