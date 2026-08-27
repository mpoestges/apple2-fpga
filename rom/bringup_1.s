; ---------------------------------------------------------------------------
; Bring-up-ROM fuer den Apple-II-Nachbau
;
; Eigener Code, kein Apple-Material. Ersetzt Monitor und Applesoft, bis du
; die Original-ROMs beschaffst - und ist fuer die Inbetriebnahme sogar
; besser geeignet, weil er genau die Dinge tut, die man pruefen will:
;
;   - Bildschirm loeschen (Schreibzugriffe ueber den ganzen Textbereich)
;   - Banner ausgeben (ROM lesen, RAM schreiben)
;   - Tastatur abfragen ($C000 / $C010)
;   - Zeichen an der Cursorposition ablegen
;   - Scrollen (Lesen und Schreiben im selben Bereich)
;
; Wenn das laeuft, funktionieren Bus, Adressdekodierung, RAM, ROM,
; Tastaturlatch und die Videosektion zusammen.
;
; Assemblieren:  make rom
; ---------------------------------------------------------------------------

KBD      = $C000          ; Bit 7 gesetzt = Zeichen bereit
KBDSTRB  = $C010          ; Zugriff loescht das Strobe

TXTSET   = $C051          ; Textmodus
MIXCLR   = $C052          ; Vollbild
TXTPAGE1 = $C054          ; Seite 1

COLS     = 40
ROWS     = 24
BLANK    = $A0            ; Leerzeichen, normal dargestellt

; Zeropage
CURSOR   = $06            ; und $07
CURROW   = $08
CURCOL   = $09
SRC      = $0A            ; und $0B
DST      = $0C            ; und $0D
TMPROW   = $0E

.segment "CODE"

; ---------------------------------------------------------------------------
RESET:
        SEI
        CLD
        LDX #$FF
        TXS

        BIT TXTSET              ; Text, Vollbild, Seite 1
        BIT MIXCLR
        BIT TXTPAGE1

        JSR CLRSCR

        LDA #0
        STA CURROW
        STA CURCOL
        JSR SETCUR

        LDX #0
BANNER_LOOP:
        LDA BANNER,X
        BEQ BANNER_DONE
        JSR PUTCHR
        INX
        BNE BANNER_LOOP
BANNER_DONE:
        JSR NEWLINE
        JSR PROMPT

; ---------------------------------------------------------------------------
; Hauptschleife: Tastatur abfragen und Zeichen ausgeben
; ---------------------------------------------------------------------------
MAIN:
        LDA KBD
        BPL MAIN                ; Bit 7 nicht gesetzt -> nichts anliegend
        BIT KBDSTRB             ; Strobe loeschen, A bleibt erhalten

        CMP #$8D                ; Return
        BEQ DO_CR
        CMP #$88                ; Backspace
        BEQ DO_BS
        JSR PUTCHR
        JMP MAIN

DO_CR:
        JSR NEWLINE
        JSR PROMPT
        JMP MAIN

DO_BS:
        LDA CURCOL
        BEQ MAIN
        DEC CURCOL
        LDY CURCOL
        LDA #BLANK
        STA (CURSOR),Y
        JMP MAIN

PROMPT:
        LDA #$DD                ; ']' normal dargestellt
        JMP PUTCHR

; ---------------------------------------------------------------------------
; Ein Zeichen an der Cursorposition ablegen
; ---------------------------------------------------------------------------
PUTCHR:
        LDY CURCOL
        STA (CURSOR),Y
        INC CURCOL
        LDA CURCOL
        CMP #COLS
        BCC PUTCHR_DONE
        JSR NEWLINE
PUTCHR_DONE:
        RTS

; ---------------------------------------------------------------------------
; Zeilenvorschub, am unteren Rand mit Scrollen
; ---------------------------------------------------------------------------
NEWLINE:
        LDA #0
        STA CURCOL
        LDA CURROW
        CMP #ROWS-1
        BCS NEWLINE_SCROLL
        INC CURROW
        JMP SETCUR
NEWLINE_SCROLL:
        JSR SCROLL
        JMP SETCUR

; ---------------------------------------------------------------------------
; Cursoradresse aus der Zeilentabelle holen
; ---------------------------------------------------------------------------
SETCUR:
        LDX CURROW
        LDA ROWLO,X
        STA CURSOR
        LDA ROWHI,X
        STA CURSOR+1
        RTS

; ---------------------------------------------------------------------------
; Bildschirm loeschen
; ---------------------------------------------------------------------------
CLRSCR:
        LDX #0
CLR_ROW:
        LDA ROWLO,X
        STA DST
        LDA ROWHI,X
        STA DST+1
        LDA #BLANK
        LDY #COLS-1
CLR_COL:
        STA (DST),Y
        DEY
        BPL CLR_COL
        INX
        CPX #ROWS
        BCC CLR_ROW
        RTS

; ---------------------------------------------------------------------------
; Um eine Zeile nach oben schieben, unterste Zeile loeschen
; ---------------------------------------------------------------------------
SCROLL:
        LDA #0
        STA TMPROW
SCROLL_ROW:
        LDX TMPROW
        LDA ROWLO,X
        STA DST
        LDA ROWHI,X
        STA DST+1
        INX
        LDA ROWLO,X
        STA SRC
        LDA ROWHI,X
        STA SRC+1
        LDY #COLS-1
SCROLL_COPY:
        LDA (SRC),Y
        STA (DST),Y
        DEY
        BPL SCROLL_COPY
        INC TMPROW
        LDA TMPROW
        CMP #ROWS-1
        BCC SCROLL_ROW

        LDX #ROWS-1             ; unterste Zeile leeren
        LDA ROWLO,X
        STA DST
        LDA ROWHI,X
        STA DST+1
        LDA #BLANK
        LDY #COLS-1
SCROLL_CLR:
        STA (DST),Y
        DEY
        BPL SCROLL_CLR
        RTS

; ---------------------------------------------------------------------------
; Wozniaks Zeilenanordnung als Tabelle
;   Adresse = $0400 + (Zeile mod 8) * $80 + (Zeile div 8) * $28
; ---------------------------------------------------------------------------
ROWLO:
        .byte $00,$80,$00,$80,$00,$80,$00,$80
        .byte $28,$A8,$28,$A8,$28,$A8,$28,$A8
        .byte $50,$D0,$50,$D0,$50,$D0,$50,$D0
ROWHI:
        .byte $04,$04,$05,$05,$06,$06,$07,$07
        .byte $04,$04,$05,$05,$06,$06,$07,$07
        .byte $04,$04,$05,$05,$06,$06,$07,$07

BANNER:
        .byte $C1,$D0,$D0,$CC,$C5,$A0,$DB,$DD    ; "APPLE ]["
        .byte $A0,$A0
        .byte $C6,$D0,$C7,$C1,$A0,$C2,$D2,$C9    ; "FPGA BRINGUP"
        .byte $CE,$C7,$D5,$D0
        .byte $00

; ---------------------------------------------------------------------------
IRQ_HANDLER:
NMI_HANDLER:
        RTI

.segment "VECTORS"
        .word NMI_HANDLER       ; $FFFA
        .word RESET             ; $FFFC
        .word IRQ_HANDLER       ; $FFFE
