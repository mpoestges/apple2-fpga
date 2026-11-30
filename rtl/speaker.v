`timescale 1ns/1ps
`default_nettype none
// ---------------------------------------------------------------------------
// Lautsprecher
//
// Beim Apple II gibt es weder Tonhoehe noch Lautstaerke: Jeder Zugriff auf
// $C030 kippt die Membran in die andere Lage, und zwar beim Lesen wie beim
// Schreiben. Die Tonhoehe erzeugt das Programm, indem es unterschiedlich
// schnell auf die Adresse zugreift.
//
// Genau das macht den Klang der Maschine aus - und erklaert, warum manche
// Programme damit sogar Sprache ausgeben: Sie steuern die Membran so
// schnell an, dass sich aus den Kippvorgaengen eine Schwingung formt.
//
// Angesprochen wird $C030 bis $C03F; das Original wertet die unteren vier
// Bit nicht aus.
// ---------------------------------------------------------------------------

module speaker (
    input  wire        clk,
    input  wire        rst_n,
    input  wire [15:0] addr,
    input  wire        access,
    output reg         ton
);

    wire getroffen = access & (addr[15:8] == 8'hC0) & (addr[7:4] == 4'h3);

    always @(posedge clk) begin
        if (!rst_n)        ton <= 1'b0;
        else if (getroffen) ton <= ~ton;
    end

endmodule
`default_nettype wire
