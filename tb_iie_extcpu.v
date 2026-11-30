`timescale 1ns/1ps
// Chip an der Fassung: Antwortet keiner, muss der Kern im FPGA uebernehmen.
module tb_iie_extcpu;
    reg clk = 0;
    always #41.667 clk = ~clk;

    // Mit +chip laeuft der Durchlauf, als steckte ein Chip in der Fassung
    reg        chip_da = 0;
    wire       phi0, resb;
    wire [7:0] db;
    reg [15:0] ab = 16'hFFFC;
    reg        rwb = 1;
    wire       irq_zum_chip;

    // Ganz einfacher Chip: laesst bei jedem Takt die Adresse wandern.
    // Daran - und nicht mehr an SYNC - erkennt die Maschine, dass er da ist.
    always @(posedge phi0) if (chip_da) ab <= ab + 16'd1;

    top_apple2e_hw #(.WD_LIMIT(23'd20000)) u (
        .sysclk(clk), .ps2_clk(), .ps2_dat(),
        .vga_r(), .vga_g(), .vga_b(), .vga_hs(), .vga_vs(),
        .vga2_r(), .vga2_g(), .vga2_b(), .vga2_hs(), .vga2_vs(),
        .btn_mode(1'b0), .btn_trace(1'b0),
        .cpu_ab_ext(chip_da ? ab : 16'h0000), .cpu_rwb_ext(rwb),
        .cpu_irq_ext(irq_zum_chip),
        .cpu_db_ext(db), .cpu_phi0_ext(phi0), .cpu_resb_ext(resb),
        .sd_sck(), .sd_mosi(), .sd_miso(1'b1), .sd_cs_n(),
        .MemAdr(), .MemDB(), .RamCEn(), .RamOEn(), .RamWEn(),
        .led_locked(), .led_kbd(), .rgb_r(), .rgb_g(), .rgb_b()
    );

    integer errors = 0;
    task pruef(input cond, input [400:0] name);
        begin if (cond) $display("  PASS  %0s", name);
              else begin $display("  FAIL  %0s", name); errors = errors + 1; end end
    endtask

    initial begin
        chip_da = $test$plusargs("chip") ? 1'b1 : 1'b0;
        $display("");
        $display(chip_da ? "=== Chip steckt ===" : "=== Fassung leer ===");
        #500_000;
        pruef(u.use_ext == 1'b1, "beim Einschalten ist der Chip vorgesehen");
        #6_000_000;                    // Wachhund ablaufen lassen
        if (chip_da) begin
            pruef(u.use_ext  == 1'b1, "der antwortende Chip behaelt die Arbeit");
            pruef(u.fellback == 1'b0, "kein Rueckfall");
            pruef(u.rgb_g    == 1'b0, "die LED leuchtet gruen");
            pruef(u.u_a2e.ext_resb === 1'b1, "sein Reset ist aufgehoben");
            pruef(irq_zum_chip === 1'b1,
                  "die Unterbrechungsleitung ruht - sie ist low-aktiv");
        end else begin
            pruef(u.use_ext  == 1'b0, "ohne Chip uebernimmt der Kern im FPGA");
            pruef(u.fellback == 1'b1, "und meldet das als Rueckfall");
            pruef(u.rgb_b    == 1'b0, "die LED leuchtet violett");
            pruef(u.rgb_r    == 1'b0, "und rot dazu");
        end
        $display("");
        if (errors == 0) $display("  BESTANDEN");
        else             $display("  FEHLGESCHLAGEN: %0d", errors);
        $finish;
    end
endmodule
