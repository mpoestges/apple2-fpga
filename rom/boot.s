; ---------------------------------------------------------------------------
; boot.s - von der Diskette starten
;
;   C600G       im Monitor: die Maschine bootet von der eingelegten Diskette
;
; Vorher muss eine Diskette eingelegt sein (Befehl I).
;
; ABLAUF
;
;   1. Kopf an den Anschlag, also auf Spur 0
;   2. Sektor 0 von Spur 0 nach $0800 lesen und entschluesseln
;   3. nach $0801 springen - ab da uebernimmt der Code auf der Diskette
;
; DIE SCHNITTSTELLE ZU DOS
;
; Der Bootsektor von DOS 3.3 laedt weitere Sektoren, indem er in dieses ROM
; zurueckspringt - an die feste Adresse $C65C. Vorher legt er ab:
;
;   $26/$27   Pufferadresse fuer den naechsten Sektor
;   $2B       Steckplatz mal 16, also $60
;   $3D       gewuenschter Sektor
;
; Nach dem Lesen wird $27 um eins erhoeht - der Puffer rueckt eine Seite
; weiter -, ebenso $3D. Das Byte bei $0800 sagt, wie viele Sektoren am
; Stueck zu laden sind, bevor nach $0801 gesprungen wird. Bei DOS ist es 1.
;
; Die Belegung der Nullseite ist deshalb nicht frei gewaehlt, sondern die
; des Originals. Der Code ist eigener; nur die Schnittstelle stimmt ueberein.
; ---------------------------------------------------------------------------

; DIE KARTE IST SELBSTSTAENDIG
;
; Aller Code liegt auf der Karte selbst: 256 Byte bei $C600 und 2 KB
; Erweiterungs-ROM bei $C800-$CFFF. Das Erweiterungs-ROM wird sichtbar,
; sobald die CPU irgendeine Adresse $C6xx anspricht, und verschwindet beim
; Zugriff auf $CFFF - so teilen sich alle Steckplaetze diesen Bereich.
;
; Ein frueherer Stand sprang fuer den Boot-Code in den grossen ROM-Bereich
; bei $D000. Das ging nur, solange dort unser Monitor lag - mit dem
; Apple-ROM stand an derselben Stelle Applesoft.

; -- Nullseite, wie im Original ----------------------------------------------
BUF      = $26            ; und $27 - Puffer
SLOT16   = $2B            ; Steckplatz mal 16
WANTSEC  = $3D            ; gewuenschter Sektor
FOUNDTRK = $40            ; gefundene Spur
BRY      = $3C            ; Hilfsregister beim Lesen

DK_HT    = $97            ; mitgezaehlte Halbspur, geteilt mit disk.s

; -- Speicher ----------------------------------------------------------------
NBUF2    = $0300          ; 86 Hilfswerte der 6-und-2-Kodierung
RTAB     = $02D6          ; Rueckuebersetzung, indiziert mit dem Diskbyte:
                          ; RTAB + $96 = $036C ... RTAB + $FF = $03D5
;
; Die Lage ist nicht frei gewaehlt. Manche Lader - etwa der von Lode Runner -
; bauen keine eigene Tabelle, sondern benutzen die, die das originale
; Boot-ROM beim Start hinterlassen hat, mit EOR $02D6,Y. Ein frueherer Stand
; legte sie bei $02C0 an; der Lader las dann Unsinn, jede Pruefsumme
; scheiterte, und er versuchte es endlos weiter.

DKMON    = $C0E9
DKREAD   = $C0EE
DKDATA   = $C0EC

        .segment "SLOT6X"

; ---------------------------------------------------------------------------
; Einrichten und den ersten Sektor holen
; ---------------------------------------------------------------------------
BOOTINIT:
        ; -- Sauberer Anfang ------------------------------------------------
        ; Das Boot-ROM verlaesst sich nicht darauf, von wo es gerufen wird.
        ; Ohne gesetzten Stapelzeiger fuehrt schon das erste RTS ins Leere,
        ; und ein gesetztes Dezimal-Flag verfaelscht jede Addition. Zurueck
        ; geht es ohnehin nicht - der Code auf der Diskette uebernimmt.
        SEI
        CLD
        LDX #$FF
        TXS

        ; -- Rueckuebersetzung aufbauen -------------------------------------
        ; Aus jedem der 64 gueltigen Diskbytes wird sein Wert 0..63.
        LDX #0
BI_T:   LDA TABLE62,X
        TAY
        TXA
        STA RTAB,Y
        INX
        CPX #64
        BNE BI_T

        LDA #$60                ; Steckplatz 6
        STA SLOT16

        LDA DKMON               ; Motor an
        LDA DKREAD              ; Lesemodus

        ; -- An den Anschlag, das ist Spur 0 --------------------------------
        LDA #80
        STA DK_HT
BI_RC:  JSR B_STEPOUT
        LDA DK_HT
        BNE BI_RC
        JSR B_PHOFF

        LDA #0
        STA BUF
        STA WANTSEC             ; Sektor 0
        LDA #$08
        STA BUF+1               ; nach $0800

        ; faellt durch

; ---------------------------------------------------------------------------
; Einen Sektor lesen - Einsprung ueber $C65C
;
; Liest den Sektor WANTSEC der aktuellen Spur nach (BUF) und springt dann
; nach $0801, oder liest weiter, wenn $0800 mehr verlangt.
; ---------------------------------------------------------------------------
BOOTREAD:
        ; -- Adressfeld mit dem gesuchten Sektor ----------------------------
BR_ADDR:
        JSR RDNIB
BR_A1:  CMP #$D5
        BNE BR_ADDR
        JSR RDNIB
        CMP #$AA
        BNE BR_A1
        JSR RDNIB
        CMP #$96
        BNE BR_A1

        JSR RD44                ; Volume, wird nicht gebraucht
        JSR RD44
        STA FOUNDTRK            ; Spur
        JSR RD44                ; Sektor
        CMP WANTSEC
        BNE BR_ADDR             ; nicht der gesuchte, weitersuchen

        ; -- Datenfeld: D5 AA AD -------------------------------------------
BR_D:   JSR RDNIB
BR_D1:  CMP #$D5
        BNE BR_D
        JSR RDNIB
        CMP #$AA
        BNE BR_D1
        JSR RDNIB
        CMP #$AD
        BNE BR_D1

        ; -- 86 Hilfswerte, von Index 85 abwaerts ---------------------------
        ; Im Akku laeuft die XOR-Kette mit. Y dient kurz als Index in die
        ; Rueckuebersetzung und wird danach aus BRY zurueckgeholt.
        LDA #0
        LDY #$56
BR_AUX: STY BRY
BR_AW:  LDY DKDATA
        BPL BR_AW
        EOR RTAB,Y
        LDY BRY
        DEY
        STA NBUF2,Y
        BNE BR_AUX

        ; -- 256 Sechsbitwerte direkt in den Puffer -------------------------
        LDY #0
        STY BRY
BR_PW:  LDY DKDATA
        BPL BR_PW
        EOR RTAB,Y
        LDY BRY
        STA (BUF),Y
        INY
        STY BRY
        BNE BR_PW

        ; -- Pruefsumme: die Kette muss null ergeben ------------------------
BR_CW:  LDY DKDATA
        BPL BR_CW
        EOR RTAB,Y
        BEQ BR_OK
        JMP BR_ADDR             ; verlesen, denselben Sektor nochmal

        ; -- Sechs und zwei Bit zusammensetzen ------------------------------
        ; Je Byte zwei Bit aus dem Hilfswert. Die Hilfswerte laufen von 85
        ; abwaerts und beginnen nach 86 Bytes von vorn - so hat DOS sie beim
        ; Schreiben gepackt.
BR_OK:  LDY #0
BR_PN1: LDX #$56
BR_PN2: DEX
        BMI BR_PN1
        LDA (BUF),Y
        LSR NBUF2,X
        ROL A
        LSR NBUF2,X
        ROL A
        STA (BUF),Y
        INY
        BNE BR_PN2

        ; -- Weiter ---------------------------------------------------------
        INC BUF+1               ; naechste Seite
        INC WANTSEC             ; naechster Sektor
        LDA WANTSEC
        CMP $0800               ; so viele will der Bootsektor am Stueck
        LDX SLOT16
        BCS BR_GO
        JMP BOOTREAD
BR_GO:  JMP $0801

; ---------------------------------------------------------------------------
; Schrittmotor - eigene Kopie, die Karte kommt ohne fremdes ROM aus
; ---------------------------------------------------------------------------
B_STEPOUT:
        LDA DK_HT
        SEC
        SBC #1
        PHA
        AND #3                  ; naechster Magnet an
        ASL A
        TAX
        LDA $C0E1,X
        LDY #0                  ; kurz warten
B_W:    DEY
        BNE B_W
        LDA DK_HT               ; voriger Magnet aus
        AND #3
        ASL A
        TAX
        LDA $C0E0,X
        PLA
        STA DK_HT
        RTS

B_PHOFF:
        LDA $C0E0
        LDA $C0E2
        LDA $C0E4
        LDA $C0E6
        RTS

; ---------------------------------------------------------------------------
; Ein Diskbyte holen
; ---------------------------------------------------------------------------
RDNIB:  LDA DKDATA
        BPL RDNIB
        RTS

; Zwei Diskbytes zu einer Zahl: (erstes << 1 | 1) AND zweites
RD44:   JSR RDNIB
        SEC
        ROL A
        STA BRY
        JSR RDNIB
        AND BRY
        RTS

; ---------------------------------------------------------------------------
; Die 64 gueltigen Diskbytes der 6-und-2-Kodierung, nach Wert geordnet.
; Gueltig heisst: Bit 7 gesetzt, nie mehr als ein Paar Nullbits
; nebeneinander. D5 und AA sind fuer die Kopfmarken reserviert.
; ---------------------------------------------------------------------------
TABLE62:
        .byte $96,$97,$9A,$9B,$9D,$9E,$9F,$A6,$A7,$AB,$AC,$AD,$AE,$AF
        .byte $B2,$B3,$B4,$B5,$B6,$B7,$B9,$BA,$BB,$BC,$BD,$BE,$BF,$CB
        .byte $CD,$CE,$CF,$D3,$D6,$D7,$D9,$DA,$DB,$DC,$DD,$DE,$DF,$E5
        .byte $E6,$E7,$E9,$EA,$EB,$EC,$ED,$EE,$EF,$F2,$F3,$F4,$F5,$F6
        .byte $F7,$F9,$FA,$FB,$FC,$FD,$FE,$FF

; ===========================================================================
; Das Slot-ROM bei $C600
;
; Nur 256 Byte. Es enthaelt die beiden Einspruenge und springt ins
; Erweiterungs-ROM bei $C800, wo Platz ist. Der Sprung klappt, weil schon
; das Holen des Befehls bei $C6xx das Erweiterungs-ROM einblendet.
;
; Die ersten acht Byte sind Befehle, deren Operanden zugleich die Kennung
; eines Disk-II-Controllers bilden: $C601=$20, $C603=$00, $C605=$03,
; $C607=$3C. Das Autostart-ROM eines echten Apple II sucht danach, um zu
; wissen, von welchem Steckplatz es booten soll. Die Befehle selbst sind
; harmlos - BOOTINIT setzt alles neu.
; ===========================================================================
        .segment "SLOT6"

S6:     LDX #$20
        LDY #$00
        LDX #$03
        STX $3C
        JMP BOOTINIT

        .res $5C - (* - S6), $00  ; auffuellen bis zum Einsprung von DOS

        JMP BOOTREAD            ; $C65C

        .res $100 - (* - S6), $00
