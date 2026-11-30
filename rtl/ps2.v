`timescale 1ns/1ps
// ---------------------------------------------------------------------------
// Apple II - M6: PS/2-Tastatur, beide Richtungen
//
//   ps2_io        Bitebene - senden und empfangen, Leitungssteuerung
//   ps2_host      Anmeldung nach dem Einschalten, Wiederholversuche
//   ps2_keyboard  Scancodes -> ASCII, Modifier, Apple-II-Latch bei $C000
//
// WARUM DIE SENDERICHTUNG NOETIG IST
//
// PS/2 ist bidirektional. Nach dem Einschalten schickt die Tastatur ihren
// Selbsttest ($AA) und wartet auf eine Antwort. Aeltere Modelle senden
// danach von sich aus Scancodes; viele neuere - besonders USB-Geraete mit
// PS/2-Umschaltung - bleiben stumm, bis sie ein Kommando bekommen und
// wiederholen stattdessen ihren Selbsttest.
//
// Deshalb schickt dieser Baustein nach dem Selbsttest ein $F4 (Enable).
// Die Tastatur quittiert mit $FA und beginnt dann zu senden.
//
// LEITUNGSFUEHRUNG
//
// Beide Leitungen sind Open-Collector: nie aktiv auf High treiben, sondern
// nur nach Masse ziehen oder loslassen. Nach aussen gibt es deshalb je ein
// Ausgangs- und ein Freigabesignal; der Tristate-Puffer steht im
// Top-Level, weil nur dort die Pins liegen.
//
// SENDEABLAUF (Host zur Tastatur)
//
//   1. Clock mindestens 100 us nach Masse ziehen
//   2. Data nach Masse ziehen (Startbit), Clock loslassen
//   3. Die Tastatur taktet nun; bei jeder fallenden Flanke das naechste
//      Bit anlegen: D0..D7, Paritaet (ungerade), dann Data loslassen
//   4. Die Tastatur zieht Data einmal nach Masse - das ist die Quittung
// ---------------------------------------------------------------------------
`default_nettype none

module ps2_io #(
    parameter CLK_HZ = 14_318_180,
    parameter FILTER = 8            // Takte, die ein Pegel stabil sein muss
) (
    input  wire       clk,
    input  wire       rst_n,

    // Leitungen, Open-Collector
    input  wire       ps2_clk_i,
    output wire       ps2_clk_oe,   // 1 = nach Masse ziehen
    input  wire       ps2_dat_i,
    output wire       ps2_dat_oe,

    // Empfangen
    output reg  [7:0] rx_data,
    output reg        rx_valid,
    output reg        rx_error,

    // Senden
    input  wire [7:0] tx_data,
    input  wire       tx_start,
    output reg        tx_busy,
    output reg        tx_done,
    output reg        tx_fail
);

    localparam integer HOLD_TICKS = (CLK_HZ / 10_000) + 1;   // 100 us
    localparam integer TIMEOUT    = CLK_HZ / 40;             // 25 ms

    // -- Synchronisierung und Entprellung -------------------------------------
    reg [2:0] clk_sync, dat_sync;
    always @(posedge clk) begin
        if (!rst_n) begin
            clk_sync <= 3'b111;
            dat_sync <= 3'b111;
        end else begin
            clk_sync <= {clk_sync[1:0], ps2_clk_i};
            dat_sync <= {dat_sync[1:0], ps2_dat_i};
        end
    end

    reg [$clog2(FILTER+1)-1:0] fcnt;
    reg clk_st, clk_st_d;
    always @(posedge clk) begin
        if (!rst_n) begin
            fcnt   <= 0;
            clk_st <= 1'b1;
        end else if (clk_sync[2] == clk_st) begin
            fcnt <= 0;
        end else if (fcnt == FILTER-1) begin
            fcnt   <= 0;
            clk_st <= clk_sync[2];
        end else begin
            fcnt <= fcnt + 1'b1;
        end
    end

    always @(posedge clk)
        if (!rst_n) clk_st_d <= 1'b1;
        else        clk_st_d <= clk_st;

    wire clk_fall = clk_st_d & ~clk_st;
    wire dat_lvl  = dat_sync[2];

    // -- Zustandsautomat -------------------------------------------------------
    localparam [3:0] S_IDLE     = 4'd0,
                     S_RX       = 4'd1,
                     S_TX_HOLD  = 4'd2,
                     S_TX_START = 4'd3,
                     S_TX_BITS  = 4'd4,
                     S_TX_PAR   = 4'd5,
                     S_TX_STOP  = 4'd6,
                     S_TX_ACK   = 4'd7;

    reg [3:0] state;
    reg [3:0] bitcnt;
    reg [7:0] shifter;
    reg       par_bit;
    reg [7:0] tx_reg;
    reg       tx_par;
    reg [$clog2(TIMEOUT+1)-1:0] tmr;

    reg clk_drive, dat_drive;

    assign ps2_clk_oe = clk_drive;
    assign ps2_dat_oe = dat_drive;

    always @(posedge clk) begin
        if (!rst_n) begin
            state     <= S_IDLE;
            bitcnt    <= 4'd0;
            shifter   <= 8'd0;
            par_bit   <= 1'b0;
            rx_data   <= 8'd0;
            rx_valid  <= 1'b0;
            rx_error  <= 1'b0;
            tx_busy   <= 1'b0;
            tx_done   <= 1'b0;
            tx_fail   <= 1'b0;
            clk_drive <= 1'b0;
            dat_drive <= 1'b0;
            tmr       <= 0;
        end else begin
            rx_valid <= 1'b0;
            rx_error <= 1'b0;
            tx_done  <= 1'b0;
            tx_fail  <= 1'b0;

            case (state)

            // ---- Ruhe: empfangen, oder Sendeauftrag annehmen ----------------
            S_IDLE: begin
                tx_busy <= 1'b0;
                if (tx_start) begin
                    tx_reg    <= tx_data;
                    tx_par    <= ~^tx_data;      // ungerade Paritaet
                    tx_busy   <= 1'b1;
                    clk_drive <= 1'b1;
                    tmr       <= HOLD_TICKS;
                    state     <= S_TX_HOLD;
                end else if (clk_fall && dat_lvl == 1'b0) begin
                    bitcnt <= 4'd0;              // Startbit erkannt
                    state  <= S_RX;
                end
            end

            // ---- Empfangen: D0..D7, Paritaet, Stopp -------------------------
            S_RX: if (clk_fall) begin
                if (bitcnt == 4'd9) begin
                    if (dat_lvl != 1'b1)
                        rx_error <= 1'b1;                       // Stoppbit fehlt
                    else if (^{shifter, par_bit} != 1'b1)
                        rx_error <= 1'b1;                       // Paritaet falsch
                    else begin
                        rx_data  <= shifter;
                        rx_valid <= 1'b1;
                    end
                    state <= S_IDLE;
                end else if (bitcnt == 4'd8) begin
                    par_bit <= dat_lvl;
                    bitcnt  <= bitcnt + 4'd1;
                end else begin
                    shifter <= {dat_lvl, shifter[7:1]};         // LSB zuerst
                    bitcnt  <= bitcnt + 4'd1;
                end
            end

            // ---- Senden: Clock 100 us nach Masse ----------------------------
            S_TX_HOLD: begin
                if (tmr != 0) tmr <= tmr - 1;
                else begin
                    dat_drive <= 1'b1;           // Startbit
                    clk_drive <= 1'b0;           // Clock loslassen
                    bitcnt    <= 4'd0;
                    tmr       <= TIMEOUT;
                    state     <= S_TX_START;
                end
            end

            // ---- Auf die erste Taktflanke der Tastatur warten ---------------
            S_TX_START: begin
                if (clk_fall) begin
                    dat_drive <= ~tx_reg[0];
                    tx_reg    <= {1'b0, tx_reg[7:1]};
                    bitcnt    <= 4'd1;
                    tmr       <= TIMEOUT;
                    state     <= S_TX_BITS;
                end else if (tmr != 0) begin
                    tmr <= tmr - 1;
                end else begin
                    dat_drive <= 1'b0;
                    tx_fail   <= 1'b1;
                    state     <= S_IDLE;
                end
            end

            // ---- Datenbits ---------------------------------------------------
            S_TX_BITS: begin
                if (clk_fall) begin
                    tmr <= TIMEOUT;
                    if (bitcnt == 4'd8) begin
                        dat_drive <= ~tx_par;
                        state     <= S_TX_PAR;
                    end else begin
                        dat_drive <= ~tx_reg[0];
                        tx_reg    <= {1'b0, tx_reg[7:1]};
                        bitcnt    <= bitcnt + 4'd1;
                    end
                end else if (tmr != 0) begin
                    tmr <= tmr - 1;
                end else begin
                    dat_drive <= 1'b0;
                    tx_fail   <= 1'b1;
                    state     <= S_IDLE;
                end
            end

            // ---- Nach der Paritaet die Leitung loslassen ---------------------
            S_TX_PAR: begin
                if (clk_fall) begin
                    dat_drive <= 1'b0;           // Stoppbit
                    tmr       <= TIMEOUT;
                    state     <= S_TX_STOP;
                end else if (tmr != 0) begin
                    tmr <= tmr - 1;
                end else begin
                    dat_drive <= 1'b0;
                    tx_fail   <= 1'b1;
                    state     <= S_IDLE;
                end
            end

            // ---- Quittung: die Tastatur zieht Data nach Masse ----------------
            S_TX_STOP: begin
                if (clk_fall) begin
                    tmr   <= TIMEOUT;
                    state <= S_TX_ACK;
                end else if (tmr != 0) begin
                    tmr <= tmr - 1;
                end else begin
                    tx_fail <= 1'b1;
                    state   <= S_IDLE;
                end
            end

            S_TX_ACK: begin
                if (clk_st && dat_lvl) begin     // beide Leitungen ruhen wieder
                    tx_done <= 1'b1;
                    state   <= S_IDLE;
                end else if (tmr != 0) begin
                    tmr <= tmr - 1;
                end else begin
                    tx_fail <= 1'b1;
                    state   <= S_IDLE;
                end
            end

            default: state <= S_IDLE;

            endcase
        end
    end

endmodule


// ---------------------------------------------------------------------------
// Anmeldung nach dem Einschalten
//
// Wartet auf den Selbsttest ($AA) und schickt dann $F4 (Enable). Die
// Tastatur quittiert mit $FA und beginnt zu senden.
//
// Falls kein Selbsttest kommt - etwa weil die Tastatur schon lief, als das
// FPGA konfiguriert wurde - wird nach einer halben Sekunde trotzdem
// gesendet. Bleibt die Quittung aus, wird es wiederholt.
//
// Antwortcodes gehoeren zum Protokoll und werden nicht durchgereicht:
// $AA (Selbsttest), $FA (Quittung), $FE (nochmal senden).
// ---------------------------------------------------------------------------
module ps2_host #(
    parameter CLK_HZ = 14_318_180
) (
    input  wire       clk,
    input  wire       rst_n,

    input  wire [7:0] rx_data,
    input  wire       rx_valid,

    output reg  [7:0] tx_data,
    output reg        tx_start,
    input  wire       tx_busy,
    input  wire       tx_done,
    input  wire       tx_fail,

    output reg  [7:0] scancode,
    output reg        sc_valid,
    output wire       ready
);

    localparam [7:0] BAT_OK = 8'hAA;
    localparam [7:0] ACK    = 8'hFA;
    localparam [7:0] RESEND = 8'hFE;
    localparam [7:0] ENABLE = 8'hF4;

    localparam integer WAIT_TICKS = CLK_HZ / 2;    // 500 ms

    localparam [1:0] S_WAIT = 2'd0, S_SEND = 2'd1, S_ACKW = 2'd2, S_RUN = 2'd3;

    reg [1:0] state;
    reg [$clog2(WAIT_TICKS+1)-1:0] tmr;

    assign ready = (state == S_RUN);

    always @(posedge clk) begin
        if (!rst_n) begin
            state    <= S_WAIT;
            tmr      <= WAIT_TICKS;
            tx_data  <= 8'd0;
            tx_start <= 1'b0;
            scancode <= 8'd0;
            sc_valid <= 1'b0;
        end else begin
            tx_start <= 1'b0;
            sc_valid <= 1'b0;

            case (state)

            S_WAIT: begin
                if (tmr != 0) tmr <= tmr - 1;
                if (rx_valid && rx_data == BAT_OK) state <= S_SEND;
                else if (tmr == 0)                 state <= S_SEND;
            end

            S_SEND: if (!tx_busy) begin
                tx_data  <= ENABLE;
                tx_start <= 1'b1;
                tmr      <= WAIT_TICKS;
                state    <= S_ACKW;
            end

            S_ACKW: begin
                if (tx_fail) begin
                    tmr   <= WAIT_TICKS;
                    state <= S_WAIT;
                end else if (rx_valid) begin
                    if      (rx_data == ACK)    state <= S_RUN;
                    else if (rx_data == RESEND) state <= S_SEND;
                end else if (tmr != 0) begin
                    tmr <= tmr - 1;
                end else begin
                    state <= S_WAIT;
                    tmr   <= WAIT_TICKS;
                end
            end

            S_RUN: if (rx_valid) begin
                if (rx_data == BAT_OK) begin
                    state <= S_SEND;             // neu eingesteckt
                end else if (rx_data != ACK && rx_data != RESEND) begin
                    scancode <= rx_data;
                    sc_valid <= 1'b1;
                end
            end

            endcase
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
    parameter NORMAL_FILE = "ps2_normal.hex",
    parameter SHIFT_FILE  = "ps2_shift.hex",
    parameter CLK_HZ      = 14_318_180
) (
    input  wire        clk,
    input  wire        rst_n,
    input  wire [7:0]  scancode,
    input  wire        sc_valid,
    input  wire [15:0] addr,
    input  wire        access,
    output wire [7:0]  data_out,
    output reg         reset_req,

    // gehaltene Tasten fuer den Game Port
    output wire        key_left,
    output wire        key_right,
    output wire        key_up,
    output wire        key_down,
    output wire        key_alt_l,
    output wire        key_alt_r,

    // -- Diagnose ------------------------------------------------------------
    // Zeigt, warum aus einem Scancode kein Zeichen im Latch wird.
    output wire        dbg_set,      // set_strobe hat ausgeloest
    output wire        dbg_mapped,   // die Tabelle liefert ein Zeichen
    output wire        dbg_break     // break_next war gesetzt
);
    (* rom_style = "distributed" *)
    reg [7:0] tab_normal [0:255];
    (* rom_style = "distributed" *)
    reg [7:0] tab_shift  [0:255];
    initial begin
        $readmemh(NORMAL_FILE, tab_normal);
        $readmemh(SHIFT_FILE,  tab_shift);
    end

    localparam [7:0] SC_BREAK  = 8'hF0;
    localparam [7:0] SC_EXTEND = 8'hE0;
    localparam [7:0] SC_LSHIFT = 8'h12;
    localparam [7:0] SC_RSHIFT = 8'h59;
    localparam [7:0] SC_CTRL   = 8'h14;
    localparam [7:0] SC_ESC    = 8'h76;

    reg break_next, extend_next;
    reg lshift, rshift, ctrl;

    // -- Gehaltene Tasten fuer den Game Port ----------------------------------
    //
    // Fuer Paddles genuegt kein Zeichen beim Anschlag: Der Knueppel steht,
    // solange die Taste gehalten wird. Diese sechs Tasten werden deshalb
    // mit Loslassen verfolgt.
    reg k_left, k_right, k_up, k_down, k_alt_l, k_alt_r;

    // -- Feststelltaste -------------------------------------------------------
    //
    // Der Apple II+ kannte keine Kleinbuchstaben; der IIe schon. Ohne
    // Umschalt- und ohne Feststelltaste kommen deshalb kleine Buchstaben,
    // mit einer von beiden grosse. Bei den uebrigen Tasten aendert die
    // Feststelltaste nichts - wie auf der Schreibmaschine und wie beim
    // Original, wo sie mechanisch nur die Buchstabenreihen erfasste.
    reg capslock;
    reg [6:0] key_ascii;
    reg       strobe;

    wire shifted = lshift | rshift;
    wire [7:0] mapped = shifted ? tab_shift[scancode] : tab_normal[scancode];

    // -- Erweiterte Tasten ($E0 davor) ------------------------------------------
    //
    // Pfeiltasten und Ziffernblock teilen sich ihre Scancodes; nur das
    // vorangestellte $E0 unterscheidet sie. Ohne eigene Zuordnung liefert
    // die Pfeiltaste nach oben deshalb eine 8.
    //
    // Die Werte sind die des Apple IIe: hoch $0B, runter $0A, links $08,
    // rechts $15. Der II+ kannte nur links und rechts, aber die Codes sind
    // frei - unser Menue wertet alle vier aus.
    reg [7:0] ext_map;
    always @(*) begin
        case (scancode)
            8'h75:   ext_map = 8'h0B;      // hoch
            8'h72:   ext_map = 8'h0A;      // runter
            8'h6B:   ext_map = 8'h08;      // links
            8'h74:   ext_map = 8'h15;      // rechts
            8'h5A:   ext_map = 8'h0D;      // Eingabe im Ziffernblock
            default: ext_map = 8'h00;      // alles andere: uebergehen
        endcase
    end
    wire [7:0] keycode = extend_next ? ext_map : mapped;
    wire buchstabe = (keycode >= 8'h41) && (keycode <= 8'h5A);
    wire kbd_clear = access && (addr == 16'hC010);

    // SETZEN HAT VORRANG VOR LOESCHEN
    //
    // Die CPU pollt die Tastatur in einer engen Schleife und spricht dabei
    // staendig $C010 an. Faellt ein ankommendes Zeichen mit so einem Zugriff
    // in denselben Takt, darf es nicht verlorengehen.
    //
    // Frueher stand "if (kbd_clear) strobe <= 1'b0;" am Ende des Blocks und
    // ueberschrieb damit jedes Setzen. Mit dem Soft-Core fiel der
    // Zugriffsimpuls auf Phase 13, mit dem externen 6502 auf Phase 9 - und
    // dort traf er das Setzen offenbar so oft, dass kein Zeichen mehr
    // durchkam. Ein Fehler, der nur bei einer von zwei Phasenlagen auffaellt.
    wire set_strobe = sc_valid && !break_next && (mapped != 8'h00)
                      && (scancode != SC_BREAK) && (scancode != SC_EXTEND)
                      && (scancode != SC_LSHIFT) && (scancode != SC_RSHIFT)
                      && (scancode != SC_CTRL)
                      && !(ctrl && scancode == SC_ESC);

    assign data_out = {strobe, key_ascii};

    // -- Zeitueberwachung ------------------------------------------------------
    //
    // break_next merkt sich, dass ein $F0 kam und der naechste Scancode ein
    // Loslassen ist. Geht dieser naechste Scancode verloren - durch einen
    // Stoerimpuls, ein abgezogenes Kabel oder einen verworfenen Rahmen -,
    // bleibt der Merker stehen und frisst von da an JEDES Zeichen. Die
    // Tastatur wirkt dann tot, obwohl Scancodes ankommen.
    //
    // Deshalb: kommt 50 ms lang kein Scancode, werden alle Zustandsmerker
    // zurueckgesetzt. Beim Tippen laufen Scancodes im Millisekundenabstand,
    // die Ueberwachung greift also nie im normalen Betrieb - nur nach einer
    // Stoerung. Das ist bei PS/2 ohnehin uebliche Praxis.
    localparam integer IDLE_TICKS = CLK_HZ / 20;      // 50 ms

    reg [$clog2(IDLE_TICKS+1)-1:0] idle_cnt;
    wire idle_timeout = (idle_cnt == 0);

    always @(posedge clk) begin
        if (!rst_n)         idle_cnt <= IDLE_TICKS;
        else if (sc_valid)  idle_cnt <= IDLE_TICKS;
        else if (idle_cnt != 0) idle_cnt <= idle_cnt - 1;
    end

    // Haftende Merker, damit ein einzelner Takt sichtbar wird
    reg d_set, d_mapped, d_break;
    always @(posedge clk) begin
        if (!rst_n) begin
            d_set <= 1'b0; d_mapped <= 1'b0; d_break <= 1'b0;
        end else if (sc_valid) begin
            if (set_strobe)       d_set    <= 1'b1;
            if (mapped != 8'h00)  d_mapped <= 1'b1;
            if (break_next)       d_break  <= 1'b1;
        end
    end
    assign dbg_set    = d_set;
    assign dbg_mapped = d_mapped;
    assign dbg_break  = d_break;

    always @(posedge clk) begin
        if (!rst_n) begin
            break_next <= 1'b0; extend_next <= 1'b0;
            lshift <= 1'b0; rshift <= 1'b0; ctrl <= 1'b0;
            capslock <= 1'b0;
            k_left <= 1'b0; k_right <= 1'b0; k_up <= 1'b0; k_down <= 1'b0;
            k_alt_l <= 1'b0; k_alt_r <= 1'b0;
            key_ascii <= 7'd0; strobe <= 1'b0; reset_req <= 1'b0;
        end else begin
            reset_req <= 1'b0;

            // -- Gehaltene Pfeiltasten fuer den Game Port ------------------
            //
            // NEBEN der Zeichenzuordnung, nicht statt ihrer: Die Pfeile
            // muessen weiterhin ihr Zeichen liefern, sonst laesst sich im
            // Menue nichts mehr auswaehlen.
            if (sc_valid && extend_next && scancode != SC_BREAK
                         && scancode != SC_EXTEND) begin
                case (scancode)
                    8'h6B: k_left  <= ~break_next;
                    8'h74: k_right <= ~break_next;
                    8'h75: k_up    <= ~break_next;
                    8'h72: k_down  <= ~break_next;
                    default: ;
                endcase
            end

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
                            8'h58:     if (!break_next) capslock <= ~capslock;
                            8'h11:     if (extend_next) k_alt_r <= ~break_next;
                                       else             k_alt_l <= ~break_next;
                            default:
                                if (!break_next) begin
                                    if (ctrl && scancode == SC_ESC)
                                        reset_req <= 1'b1;
                                    else if (keycode != 8'h00) begin
                                        if (ctrl && keycode >= 8'h40 && keycode <= 8'h5F)
                                            key_ascii <= keycode[6:0] - 7'h40;
                                        else if (buchstabe && !(shifted | capslock))
                                            key_ascii <= keycode[6:0] + 7'h20;
                                        else
                                            key_ascii <= keycode[6:0];
                                    end
                                end
                        endcase
                    end
                endcase
            end
            // Nach langer Ruhe die Folgemerker aufraeumen: break_next und
            // extend_next gehoeren zu einer Scancode-FOLGE, die innerhalb
            // von Millisekunden abgeschlossen sein muss. Bleibt einer davon
            // haengen, weil ein Code verlorenging, frisst er jedes weitere
            // Zeichen.
            //
            // Die Umschalttasten dagegen sind gehaltener Zustand. Wer Shift
            // drueckt und dann nachdenkt, haelt es leicht laenger als 50 ms -
            // ein Ruecksetzen wuerde Grossbuchstaben unmoeglich machen.
            // Sie bleiben deshalb stehen, bis ihr Loslassen gemeldet wird.
            //
            // Die Bedingung schliesst sc_valid aus: idle_timeout bleibt
            // stehen, solange nichts kommt, und dieser Block steht HINTER
            // der Auswertung. Ohne die Sperre wuerde er das gerade
            // gesetzte break_next im selben Takt wieder loeschen - das
            // Loslassen einer Taste gaelte dann als erneutes Druecken.
            if (idle_timeout && !sc_valid) begin
                break_next  <= 1'b0;
                extend_next <= 1'b0;
            end

            // Setzen gewinnt, wenn beides im selben Takt zusammenfaellt.
            if      (set_strobe) strobe <= 1'b1;
            else if (kbd_clear)  strobe <= 1'b0;
        end
    end
    assign key_left  = k_left;
    assign key_right = k_right;
    assign key_up    = k_up;
    assign key_down  = k_down;
    assign key_alt_l = k_alt_l;
    assign key_alt_r = k_alt_r;

endmodule

`default_nettype wire
