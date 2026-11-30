`timescale 1ns/1ps
// Startet der IIe? Ohne Karten muss er im BASIC landen und sich melden.
module tb_iie_boot;
    reg clk = 0;
    always #34.92 clk = ~clk;
    reg rst_n = 0;

    wire [15:0] bus_a;
    wire [7:0]  bus_do;
    wire        bus_we, io_sel, io_access, kbd_clear;

    apple2e_core #(.S6_FILE("rom_leer6.hex"), .S7_FILE("rom_leer7.hex")) u (
        .clk(clk), .rst_n(rst_n), .cpu_reset(1'b0),
        .kbd_data(8'h00), .kbd_akd(1'b0), .kbd_clear(kbd_clear),
        .io_sel(io_sel), .bus_a(bus_a), .bus_we(bus_we), .bus_do(bus_do),
        .io_dout(8'h00), .io_access(io_access),
        .pixel(), .hsync_n(), .vsync_n(), .blank(), .dot_ce(), .phase()
    );

    integer i, j, zeichen;
    reg [7:0] z;
    // Der Bildschirmspeicher liegt verstreut; diese Tabelle gibt den Anfang
    // jeder der 24 Zeilen auf Seite 1.
    function [15:0] zeilenadr(input integer r);
        zeilenadr = 16'h0400 + ((r % 8) * 128) + ((r / 8) * 40);
    endfunction

    task zeige;
        begin
            for (i = 0; i < 24; i = i + 1) begin
                zeichen = 0;
                for (j = 0; j < 40; j = j + 1) begin
                    z = u.u_mem.ram_main[zeilenadr(i) + j];
                    if ((z & 8'h7F) != 8'h20 && (z & 8'h7F) != 8'h00) zeichen = 1;
                end
                if (zeichen) begin
                    $write("   |");
                    for (j = 0; j < 40; j = j + 1) begin
                        z = u.u_mem.ram_main[zeilenadr(i) + j] & 8'h7F;
                        $write("%c", (z < 8'h20) ? (z + 8'h40) : z);
                    end
                    $display("");
                end
            end
        end
    endtask

    initial begin
        repeat (10) @(posedge clk); rst_n = 1;
        $display("");
        $display("=== Apple IIe startet ===");
        #200_000_000;                    // 200 ms
        $display("  nach 200 ms:");
        zeige;
        #300_000_000;                    // weitere 300 ms
        $display("  nach 500 ms:");
        zeige;
        $display("  Programmzaehler: $%04x", u.u_cpu.PC);
        $finish;
    end
endmodule
