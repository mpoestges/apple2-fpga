; ---------------------------------------------------------------------------
; card7.s - Karte in Steckplatz 7: SD-Karte und Auswahlmenue
;
; Beim Einschalten sucht das Autostart-ROM von Steckplatz 7 abwaerts nach
; einer startfaehigen Karte. Diese Karte traegt dieselbe Kennung wie die
; Diskettenkarte und wird deshalb zuerst gefunden.
;
; SPEICHER DER KARTE
;
;   $C700-$C7FF   dieser Startcode, 256 Byte
;   $C800-$CFFF   Erweiterungs-ROM, vier Baenke zu 2 KB = 8 KB
;   $C0F8         Bank waehlen, 0..3 (schreiben)
;   $C0F0-$C0F7   SD-Karte, wie bisher
;
; Das Erweiterungs-ROM wird sichtbar, sobald die CPU eine Adresse $C7xx
; anspricht - also auch beim Holen dieser Befehle. Die Karte in
; Steckplatz 6 hat ihr eigenes; es blendet sich beim Zugriff auf $C6xx ein
; und dieses aus.
;
; ABLAUF
;
; Alle vier Baenke werden nach $6000-$7FFF kopiert, dann geht es dort
; weiter. So hat das Menue beliebig Platz, obwohl eine Karte nur 2 KB
; Erweiterungs-ROM sehen laesst.
; ---------------------------------------------------------------------------

BANK7    = $C0F8
DSTL     = $06            ; Ziel, Nullseite - vom Apple-Monitor unbenutzt
SRCL     = $08            ; Quelle

MENURAM  = $6000

        .segment "SLOT7"

; Die ersten acht Byte sind Befehle, deren Operanden zugleich die Kennung
; bilden: $Cn01=$20, $Cn03=$00, $Cn05=$03, $Cn07=$3C. Harmlos.
S7:     LDX #$20
        LDY #$00
        LDX #$03
        STX $3C

        CLD
        LDA #<MENURAM
        STA DSTL
        LDA #>MENURAM
        STA DSTL+1

        LDX #0                  ; Bank
C7_BK:  STX BANK7
        LDA #$00
        STA SRCL
        LDA #$C8
        STA SRCL+1
        LDY #0
C7_CP:  LDA (SRCL),Y
        STA (DSTL),Y
        INY
        BNE C7_CP
        INC DSTL+1
        INC SRCL+1
        LDA SRCL+1
        CMP #$D0                ; Ende des Erweiterungs-ROMs
        BNE C7_CP
        INX
        CPX #4
        BNE C7_BK

        JMP MENURAM

        .res $100 - (* - S7), $00
