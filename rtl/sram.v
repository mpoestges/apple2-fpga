`timescale 1ns/1ps
// ---------------------------------------------------------------------------
// SRAM-Anbindung
//
// Das Cmod A7 traegt einen statischen RAM mit 512 KB, acht Bit breit,
// 10 ns Zugriffszeit. Bisher lag er brach. Hier nimmt er das
// Diskettenabbild auf: alle 35 Spuren zusammen sind rund 280 KB und passen
// nicht in den Block-RAM des FPGA.
//
// WARUM NICHT EINFACH SPUR FUER SPUR NACHLADEN
//
// Sobald DOS bootet, bewegt DOS selbst den Kopf. Der Monitor, der bisher
// eine Spur von der SD-Karte holte, laeuft dann nicht mehr. Der Controller
// muss also jede Spur ohne Hilfe der CPU erreichen - und das geht nur,
// wenn alle schon vorher im Speicher liegen.
//
// REGISTER FUER DIE CPU, ab $C0D0 (Steckplatz 5)
//
//   +0  Adresse, Bits 7..0
//   +1  Adresse, Bits 15..8
//   +2  Adresse, Bits 18..16
//   +3  Daten. Lesen und Schreiben ruecken die Adresse um eins weiter.
//
// Damit laesst sich der SRAM vom Monitor aus pruefen:
//
//   C0D0:00 00 00        Adresse null
//   C0D3:11              schreibt $11, Adresse jetzt 1
//   C0D3:22              schreibt $22, Adresse jetzt 2
//   C0D0:00 00 00        zurueck
//   C0D3                 liest $11
//   C0D3                 liest $22
//
// ZEITVERHALTEN
//
// Ein asynchroner SRAM schreibt, solange WE tief liegt. Wechselt die
// Adresse, waehrend WE noch tief ist, landet das Byte kurz an der falschen
// Stelle. Deshalb dauert ein Schreibzugriff drei Takte: Adresse anlegen,
// WE ziehen, WE loslassen - und erst danach darf sich die Adresse aendern.
//
// Beim Lesen wird vorausgeholt: Sobald die Adresse steht, liegt das Byte
// schon im Register, wenn die CPU es abholt. Bei 70 ns je Takt und 10 ns
// Zugriffszeit ist dafuer reichlich Zeit.
// ---------------------------------------------------------------------------
`default_nettype none

module sram_ctrl (
    input  wire        clk,
    input  wire        rst_n,

    // CPU ueber Register
    input  wire [2:0]  reg_a,
    input  wire        reg_sel,
    input  wire        reg_we,
    input  wire [7:0]  reg_di,
    output reg  [7:0]  reg_do,

    // Controller: liest den Bitstrom, und im Schreibmodus schreibt er ihn
    input  wire        dsk_req,
    input  wire        dsk_we,         // mit der Anforderung: schreiben
    input  wire [7:0]  dsk_wdata,
    input  wire [18:0] dsk_addr,
    output reg  [7:0]  dsk_data,
    output reg         dsk_ack,

    // Baustein
    output reg  [18:0] mem_a,
    input  wire [7:0]  mem_di,
    output reg  [7:0]  mem_do,
    output reg         mem_oe_d,     // FPGA treibt den Datenbus
    output reg         mem_ce_n,
    output reg         mem_oe_n,
    output reg         mem_we_n
);

    reg [18:0] cpu_addr;
    reg [7:0]  cpu_data;           // vorausgeholtes Byte
    reg [7:0]  wr_data;
    reg        wr_pend;            // Schreibauftrag wartet
    reg        rd_pend;            // Vorausholen steht an
    reg [3:0]  adv_cnt;            // Takte bis zum Weiterruecken

    localparam [3:0] S_IDLE = 4'd0, S_RD = 4'd1, S_WR1 = 4'd2,
                     S_WR2 = 4'd3, S_WR3 = 4'd4, S_DRD = 4'd5,
                     S_DGAP = 4'd6, S_DW1 = 4'd7, S_DW2 = 4'd8, S_DW3 = 4'd9;
    reg [3:0] st;

    always @(posedge clk) begin
        if (!rst_n) begin
            st       <= S_IDLE;
            mem_ce_n <= 1'b1;
            mem_oe_n <= 1'b1;
            mem_we_n <= 1'b1;
            mem_oe_d <= 1'b0;
            wr_pend  <= 1'b0;
            rd_pend  <= 1'b1;
            cpu_addr <= 19'd0;
            adv_cnt  <= 4'd0;
            dsk_ack  <= 1'b0;
        end else begin
            dsk_ack <= 1'b0;

            // -- Registerzugriffe ------------------------------------------
            // Das aktuelle Byte liegt an, die Adresse rueckt erst acht
            // Takte nach dem Zugriff weiter. Der Soft-Core holt im selben
            // Takt ab, der externe 6502 fuenf Takte spaeter - beide sind
            // bis dahin fertig. Die Begruendung steht ausfuehrlich in sd.v.
            if (reg_sel && !reg_we && reg_a == 3'd3) adv_cnt <= 4'd8;
            else if (adv_cnt != 4'd0) begin
                adv_cnt <= adv_cnt - 4'd1;
                if (adv_cnt == 4'd1) begin
                    cpu_addr <= cpu_addr + 19'd1;
                    rd_pend  <= 1'b1;
                end
            end

            if (reg_sel && reg_we) begin
                case (reg_a)
                3'd0: begin cpu_addr[7:0]   <= reg_di;      rd_pend <= 1'b1; end
                3'd1: begin cpu_addr[15:8]  <= reg_di;      rd_pend <= 1'b1; end
                3'd2: begin cpu_addr[18:16] <= reg_di[2:0]; rd_pend <= 1'b1; end
                3'd3: begin wr_data <= reg_di; wr_pend <= 1'b1; end
                default: ;
                endcase
            end

            // -- Ablauf ----------------------------------------------------
            case (st)
            S_IDLE: begin
                mem_oe_d <= 1'b0;
                mem_we_n <= 1'b1;
                if (dsk_req && dsk_we) begin
                    // Schreiben fuer den Controller, in drei Schritten wie
                    // fuer die CPU: die Adresse steht, bevor WE faellt.
                    mem_a    <= dsk_addr;
                    mem_do   <= dsk_wdata;
                    mem_ce_n <= 1'b0;
                    mem_oe_n <= 1'b1;
                    mem_oe_d <= 1'b1;
                    st       <= S_DW1;
                end else if (dsk_req) begin
                    // Der Controller hat Vorrang - er darf nie warten
                    // muessen, sonst stimmt der Bittakt nicht mehr.
                    mem_a    <= dsk_addr;
                    mem_ce_n <= 1'b0;
                    mem_oe_n <= 1'b0;
                    st       <= S_DRD;
                end else if (wr_pend) begin
                    mem_a    <= cpu_addr;
                    mem_do   <= wr_data;
                    mem_ce_n <= 1'b0;
                    mem_oe_n <= 1'b1;
                    mem_oe_d <= 1'b1;
                    st       <= S_WR1;
                end else if (rd_pend) begin
                    mem_a    <= cpu_addr;
                    mem_ce_n <= 1'b0;
                    mem_oe_n <= 1'b0;
                    st       <= S_RD;
                end else begin
                    mem_ce_n <= 1'b1;
                    mem_oe_n <= 1'b1;
                end
            end

            S_RD: begin
                cpu_data <= mem_di;
                rd_pend  <= 1'b0;
                st       <= S_IDLE;
            end

            S_DRD: begin
                dsk_data <= mem_di;
                dsk_ack  <= 1'b1;
                st       <= S_DGAP;
            end

            // Ein Takt Pause nach jedem Controllerzugriff. Der Controller
            // sieht die Quittung erst jetzt und nimmt seine Anforderung erst
            // am Ende dieses Takts zurueck. Ohne die Pause saehe S_IDLE sie
            // noch stehen und laese dasselbe Byte ein zweites Mal - mit
            // einer zweiten Quittung, die der Controller fuer die naechste
            // halten wuerde.
            S_DGAP: st <= S_IDLE;

            S_DW1: begin mem_we_n <= 1'b0; st <= S_DW2; end
            S_DW2: begin mem_we_n <= 1'b1; st <= S_DW3; end
            S_DW3: begin
                mem_oe_d <= 1'b0;
                dsk_ack  <= 1'b1;
                st       <= S_DGAP;
            end

            // Schreiben in drei Schritten, damit sich die Adresse nie
            // aendert, waehrend WE tief liegt.
            S_WR1: begin mem_we_n <= 1'b0; st <= S_WR2; end
            S_WR2: begin mem_we_n <= 1'b1; st <= S_WR3; end
            S_WR3: begin
                mem_oe_d <= 1'b0;
                wr_pend  <= 1'b0;
                cpu_addr <= cpu_addr + 19'd1;   // Schreiben rueckt weiter
                rd_pend  <= 1'b1;
                st       <= S_IDLE;
            end
            default: st <= S_IDLE;
            endcase
        end
    end

    always @(*) begin
        case (reg_a)
            3'd0:    reg_do = cpu_addr[7:0];
            3'd1:    reg_do = cpu_addr[15:8];
            3'd2:    reg_do = {5'd0, cpu_addr[18:16]};
            3'd3:    reg_do = cpu_data;
            default: reg_do = 8'h00;
        endcase
    end

endmodule

`default_nettype wire
