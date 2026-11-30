; ---------------------------------------------------------------------------
; menu.s - Auswahlmenue der SD-Karte, Steckplatz 7
;
; Laeuft im Arbeitsspeicher ab $6000. Die Karte in Steckplatz 7 kopiert es
; beim Start dorthin (siehe card7.s) und springt hinein.
;
;   FPGA DISK II - DISKETTE WAEHLEN
;
;   03 BOOTTEST.WOZ
;   07 DOS33   .WOZ
;   08 ZORK1   .DSK
;
; WOZ-Dateien werden Spur fuer Spur kopiert. DSK-Dateien enthalten nur den
; Inhalt der Sektoren; aus ihnen baut dsk.s beim Einlegen die Spuren auf.
;
;   NUMMER: 07
;
; Nach der Eingabe wird die Diskette in den SRAM kopiert, dann bootet das
; Menue ueber Steckplatz 6. Eingabe ohne Nummer bootet die Diskette, die
; schon im SRAM liegt. Escape fuehrt nach Applesoft BASIC.
;
; BILDSCHIRM UND TASTATUR
;
; Unser eigener Monitor ist entfallen. Ausgabe und Eingabe uebernehmen die
; Routinen des Apple-ROMs - COUT, CROUT, PRBYTE, RDKEY. FAT32 und das
; Einlegen rufen weiterhin PUTASC, PRBYTE und NEWLINE; die gibt es hier als
; duenne Huellen darum.
;
; NULLSEITE
;
; Der Apple-Monitor belegt $20-$4F, FAT32 und WOZ liegen ab $50. Das Menue
; selbst nimmt $97-$9F. Applesoft laeuft waehrenddessen nicht - danach
; bootet eine Diskette oder BASIC startet kalt.
; ---------------------------------------------------------------------------

        .export PUTASC, PRBYTE, NEWLINE, SDWAIT
        .exportzp A4
        .import FATCAT, WOZINS, DSKINS, FINDENT, SRTAB
        .importzp DSTPTR, PORDER, FATOK, CATLIST, LISTP
        .import SAVEDISK, SAVEMETA, KEEPWP, SETDRV, NAMEBUF, INITEMPTY
        .importzp DRIVE
        .import SPLASH           ; Startbild, der Apfel in LoRes
        .import HDMOUNT          ; Festplatte einlegen
        .importzp CATWOZ

; -- Apple-ROM ----------------------------------------------------------------
COUT     = $FDED          ; Zeichen ausgeben, Bit 7 gesetzt = normal
CROUT    = $FD8E          ; neue Zeile
PRBYTEA  = $FDDA          ; Byte als zwei Hexziffern
RDKEY    = $FD0C          ; auf Taste warten, Bit 7 gesetzt
HOME     = $FC58          ; Bildschirm loeschen
SETVID   = $FE93          ; Ausgabe wieder auf den Bildschirm
SETKBD   = $FE89          ; Eingabe wieder von der Tastatur
SETNORM  = $FE84          ; normale statt inverser Schrift
INIT     = $FB2F          ; Textmodus, volles Fenster
BASIC    = $E000          ; Applesoft, Kaltstart

; -- SRAM ---------------------------------------------------------------------
SRDATA   = $C0D3          ; Daten, die Adresse rueckt von selbst weiter
DKCTL    = $C0D4          ; Bit 6 externe CPU, Bit 5 Kern musste einspringen

; -- Karten -------------------------------------------------------------------
BOOT6    = $C600          ; Diskettenkarte in Steckplatz 6
SDSTAT   = $C0F0

; -- Nullseite ----------------------------------------------------------------
A4      := $1A            ; FATLOAD erwartet das Ziel hier - im Menue unbenutzt
WANTIDX  = $6B            ; gesuchte Nummer, wie bei FAT32 und WOZ
SAVA     = $97
SAVX     = $98
SAVY     = $99
NUM      = $9A            ; eingegebene Nummer
NDIG     = $9C            ; Anzahl eingegebener Ziffern
CUR      = $D0            ; gewaehlter Eintrag
TOP      = $D1            ; oberster angezeigter Eintrag
NENT     = $D2            ; Anzahl Eintraege
ROW      = $D3            ; Zeile beim Zeichnen
PGCNT    = $DA            ; Eintraege je Seite - mit Rueckfallmeldung zwei
                          ; weniger, sonst rollt die Titelzeile weg
EPTR     = $D4            ; und $D5 - Zeiger auf einen Eintrag
NCNTL    = $D6            ; und $D7 - Hilfszahl
NCNTH    = $D7
DREST    = $D8            ; Rest beim Zerlegen einer Dezimalzahl
DFORCE   = $D9            ; Null muss mitgeschrieben werden

; Liste der Dateien: je zwoelf Byte, elf Zeichen Name und die Nummer
LISTBUF  = $1000
PAGE     = 16             ; Eintraege je Bildschirmseite

        .segment "MENU"

; ---------------------------------------------------------------------------
MENU:
        CLD
        ; -- Ein- und Ausgabe zurueckstellen ------------------------------
        ;
        ; Mit PR#7 biegt BASIC die Ausgabe auf diese Karte um. Das Menue
        ; wuerde sonst sein erstes Zeichen ueber COUT ausgeben, COUT riefe
        ; wieder die Karte, die das Menue neu kopiert - eine Endlosschleife
        ; mit dem Startbild. Beim Einschalten zeigen beide Zeiger schon auf
        ; Bildschirm und Tastatur, dort schadet das Zuruecksetzen nicht.
        JSR SETVID
        JSR SETKBD
        JSR SETNORM
        JSR SPLASH              ; Startbild, zurueck mit Tastendruck
        JSR INIT                ; Fenster und Textmodus, falls BASIC sie
        JSR HOME                ; veraendert hat

        ; -- Kennwerte der SD-Karte immer neu lesen ------------------------
        ; Nach PR#7 aus BASIC stehen in der Nullseite, wo FAT32 seine
        ; Kennwerte haelt, Werte von Applesoft. Der Merker "schon gelesen"
        ; kann dann zufaellig gesetzt sein - beim Lesen gaebe das einen
        ; wirren Katalog, beim Zurueckspeichern FALSCHE BLOECKE.
        LDA #0
        STA FATOK

        ; -- Geaenderte Disketten zurueckspeichern -------------------------
        JSR SAVEDISK

        ; Haelften ohne gueltige Angaben als leeres Laufwerk kennzeichnen
        LDA #0
        JSR SETDRV
        JSR INITEMPTY
        LDA #1
        JSR SETDRV
        JSR INITEMPTY
        LDA #1                  ; nur WOZ-, DSK- und PO-Dateien zeigen
        STA CATWOZ
        JMP MN_LIST

; ---------------------------------------------------------------------------
; Auswahl: blaettern mit den Pfeiltasten, Buchstabe springt zum Anfangsbuchstaben
; ---------------------------------------------------------------------------
MN_LIST:
        LDA #<LISTBUF           ; Liste aufbauen statt ausgeben
        STA LISTP
        LDA #>LISTBUF
        STA LISTP+1
        LDA #1
        STA CATLIST
        JSR FATCAT
        PHP
        LDA #0
        STA CATLIST
        PLP
        BCC MN_L1
        JSR NEWLINE
        LDX #MSGNOSD-MSGS       ; keine Karte: leere Liste, Hinweis
        JSR PMSG
MN_L1:
        ; Anzahl = (Zeiger - Anfang) / 12
        SEC
        LDA LISTP
        SBC #<LISTBUF
        STA NCNTL
        LDA LISTP+1
        SBC #>LISTBUF
        STA NCNTH
        JSR DIV12
        STA NENT

        ; Festplatte einlegen, einmal je Einschalten. Steht keine
        ; Abbilddatei auf der Karte, geschieht nichts.
        JSR HDMOUNT

        LDA #0
        STA CUR
        STA TOP

MN_DRAW:
        LDA #PAGE               ; wie viele Eintraege auf die Seite passen
        STA PGCNT
        LDA DKCTL
        AND #$20
        BEQ MN_PG
        LDA #PAGE-2             ; die Meldung braucht zwei Zeilen
        STA PGCNT
MN_PG:  JSR HOME
        LDX #0                  ; Titel - steht vor MSGS, eigene Schleife
MN_TT:  LDA MSGTTL,X
        BEQ MN_TT2
        JSR PUTASC
        INX
        BNE MN_TT
MN_TT2: LDA NENT
        JSR PRDEC
        LDX #MSGDISK-MSGS
        JSR PMSG

        ; -- Welche CPU rechnet gerade? ------------------------------------
        LDA #' '
        JSR PUTASC
        JSR PUTASC
        LDA DKCTL
        AND #$40
        BEQ MN_CPUI
        LDX #MSGCPUE-MSGS       ; der Chip an der Fassung
        BNE MN_CPUP
MN_CPUI:
        LDX #MSGCPUK-MSGS       ; der Kern im FPGA
MN_CPUP:
        JSR PMSG
        JSR NEWLINE

        ; Musste der Kern einspringen, weil der Chip nicht antwortete?
        ; Das soll nicht stillschweigend geschehen - sonst wundert man
        ; sich spaeter, warum ProDOS klemmt.
        LDA DKCTL
        AND #$20
        BEQ MN_NOFB
        JSR NEWLINE
        LDX #MSGFB-MSGS
        JSR PMSG
        JSR NEWLINE
MN_NOFB:

        LDA #0                  ; Zeile in der Liste
        STA ROW
MN_ROW: LDA ROW
        CLC
        ADC TOP
        CMP NENT
        BCS MN_ROWE             ; keine Eintraege mehr
        JSR ENTPTR              ; Zeiger auf den Eintrag
        JSR NEWLINE
        LDA ROW
        CLC
        ADC TOP
        CMP CUR
        BNE MN_R1
        LDA #'>'                ; Auswahlzeichen
        BNE MN_R2
MN_R1:  LDA #' '
MN_R2:  JSR PUTASC
        LDA #' '
        JSR PUTASC
        LDY #0
MN_R3:  LDA (EPTR),Y            ; acht Zeichen Name
        JSR PUTASC
        INY
        CPY #8
        BNE MN_R3
        LDA #'.'
        JSR PUTASC
MN_R4:  LDA (EPTR),Y            ; drei Zeichen Endung
        JSR PUTASC
        INY
        CPY #11
        BNE MN_R4
        INC ROW
        LDA ROW
        CMP PGCNT
        BNE MN_ROW
MN_ROWE:
        JSR NEWLINE
        LDA #0
        JSR SHOWDRV
        LDA #1
        JSR SHOWDRV
        JSR NEWLINE
        JSR NEWLINE
        LDX #MSGHLP-MSGS
        JSR PMSG

MN_KEY: JSR RDKEY
        AND #$7F
        CMP #$0B                ; Pfeil hoch
        BNE MN_K1
        LDA CUR
        BEQ MN_KEY
        DEC CUR
        LDA CUR
        CMP TOP
        BCS MN_DR
        DEC TOP
MN_DR:  JMP MN_DRAW
MN_K1:  CMP #$0A                ; Pfeil runter
        BNE MN_K2
        LDA CUR
        CLC
        ADC #1
        CMP NENT
        BCS MN_KEY
        STA CUR
        SEC
        SBC TOP
        CMP PGCNT
        BCC MN_DR
        INC TOP
        JMP MN_DRAW
MN_K2:  CMP #$0D                ; Eingabe: in Laufwerk 1 und starten
        BNE MN_K3
        LDA #0
        JMP MN_TAKE
MN_K3:  CMP #'2'                ; in Laufwerk 2
        BNE MN_K4
        LDA #1
        JMP MN_TAKE
MN_K4:  CMP #$15                ; Pfeil rechts: starten, was im Speicher liegt
        BNE MN_K5               ; - kein Buchstabe, damit alle frei bleiben
        JSR KEEPWP
        JMP MN_BOOT
MN_K5:  CMP #$1B                ; Escape: BASIC
        BNE MN_K6
        JMP BASIC
MN_K6:  ; Buchstabe oder Ziffer: zum ersten Eintrag damit springen
        CMP #'0'
        BCC MN_KEY
        CMP #'Z'+1
        BCS MN_KEY
        STA SAVA
        LDA #0
        STA ROW
MN_S1:  LDA ROW
        CMP NENT
        BCS MN_KEY              ; nichts gefunden
        JSR ENTPTR2
        LDY #0
        LDA (EPTR),Y
        CMP SAVA
        BEQ MN_S2
        INC ROW
        BNE MN_S1
MN_S2:  LDA ROW                 ; gefunden: dorthin springen
        STA CUR
        CMP TOP
        BCC MN_S3
        SEC
        SBC TOP
        CMP PGCNT
        BCC MN_DR
MN_S3:  LDA CUR                 ; ausserhalb der Seite: Seite neu setzen
        STA TOP
        JMP MN_DRAW

; Gewaehlten Eintrag einlegen.  A = Laufwerk.
MN_TAKE:
        JSR SETDRV
        LDA CUR
        STA ROW
        JSR ENTPTR2
        LDY #11                 ; Nummer des Eintrags
        LDA (EPTR),Y
        STA WANTIDX
        LDY #0                  ; Name fuer die Anzeige
MN_TN:  LDA (EPTR),Y
        STA NAMEBUF,Y
        INY
        CPY #11
        BNE MN_TN

        LDA #0
        STA PORDER
        LDY #8                  ; Endung ansehen
        LDA (EPTR),Y
        CMP #'W'
        BEQ MN_TW
        CMP #'P'
        BNE MN_TD
        INC PORDER
MN_TD:  JSR DSKINS
        BCS MN_FAIL
        LDA PORDER
        CLC
        ADC #2                  ; 2 = DSK, 3 = PO
        LDX #34
        JSR SAVEMETA
        JMP MN_AFTER
MN_TW:  JSR WOZINS
        BCS MN_FAIL
        LDX $8F
        LDA #1
        JSR SAVEMETA
MN_AFTER:
        LDA DRIVE
        BEQ MN_BOOT             ; aus Laufwerk 1 wird gestartet
        JMP MN_LIST             ; Laufwerk 2: zurueck zur Auswahl
MN_FAIL:
        LDX #MSGERR-MSGS
        JSR PMSG
        JSR RDKEY
        JMP MN_LIST

MN_BOOT:
        JMP BOOT6

; Zeiger auf den Eintrag ROW+TOP bzw. ROW
ENTPTR: LDA ROW
        CLC
        ADC TOP
        JMP EP1
ENTPTR2:
        LDA ROW
EP1:    STA SAVX                ; Nummer * 12 = *8 + *4
        ASL A
        ASL A
        STA EPTR
        LDA #0
        STA EPTR+1
        ASL EPTR
        ROL EPTR+1              ; jetzt *8
        CLC
        LDA SAVX
        ASL A
        ASL A                   ; *4
        ADC EPTR
        STA EPTR
        LDA EPTR+1
        ADC #0
        CLC
        ADC #>LISTBUF
        STA EPTR+1
        RTS

; NCNTL/NCNTH durch zwoelf, Ergebnis in A (hoechstens 255)
DIV12:  LDA #0
        STA SAVA
DV_L:   LDA NCNTL
        CMP #12
        LDA NCNTH
        SBC #0
        BCC DV_E
        SEC
        LDA NCNTL
        SBC #12
        STA NCNTL
        LDA NCNTH
        SBC #0
        STA NCNTH
        INC SAVA
        BNE DV_L
DV_E:   LDA SAVA
        RTS

; ---------------------------------------------------------------------------
; Zeigen, was in einem Laufwerk liegt.  A = Laufwerk, 0 oder 1.
; ---------------------------------------------------------------------------
SHOWDRV:
        JSR SETDRV
        JSR NEWLINE
        LDA DRIVE
        CLC
        ADC #'1'
        JSR PUTASC
        LDA #':'
        JSR PUTASC
        LDA #' '
        JSR PUTASC
        LDA #$00                ; Angaben der Haelfte lesen
        LDY #$E2
        JSR SRTAB
        LDA SRDATA
        CMP #'S'
        BNE SH_EMPTY
        LDA SRDATA
        CMP #'V'
        BNE SH_EMPTY
        LDX #6                  ; Format, Cluster und Spurzahl ueberlesen
SH_SK:  LDA SRDATA
        DEX
        BNE SH_SK
        LDX #11
SH_NM:  LDA SRDATA
        JSR PUTASC
        DEX
        BNE SH_NM
        RTS
SH_EMPTY:
        LDX #MSGLEER-MSGS
        JMP PMSG

; ---------------------------------------------------------------------------
; Zahl in A dezimal ausgeben, ohne fuehrende Nullen
;
; PRBYTE des Apple-ROMs schreibt hexadezimal - fuer eine Anzahl Disketten
; waere das verwirrend.
; ---------------------------------------------------------------------------
PRDEC:  LDX #0                  ; Hunderter abziehen
PD_H:   CMP #100
        BCC PD_HD
        SBC #100
        INX
        BCS PD_H
PD_HD:  STA DREST
        LDA #0
        STA DFORCE
        CPX #0
        BEQ PD_T
        TXA
        ORA #'0'
        JSR PUTASC
        INC DFORCE              ; ab jetzt auch eine Null schreiben
PD_T:   LDX #0                  ; Zehner abziehen
        LDA DREST
        SEC
PD_TL:  CMP #10
        BCC PD_TD
        SBC #10
        INX
        BCS PD_TL
PD_TD:  STA DREST
        CPX #0
        BNE PD_TP
        LDA DFORCE
        BEQ PD_ONE
PD_TP:  TXA
        ORA #'0'
        JSR PUTASC
PD_ONE: LDA DREST
        ORA #'0'
        JMP PUTASC

; Meldung ab MSGS+X ausgeben
PMSG:   LDA MSGS,X
        BEQ PM_E
        JSR PUTASC
        INX
        BNE PMSG
PM_E:   RTS

; ---------------------------------------------------------------------------
; Huellen fuer FAT32 und WOZ
;
; Alle drei erhalten A, X und Y. Die Routinen des Apple-ROMs tun das nicht
; durchweg, und FAT32 zaehlt mit X durch seine Meldungen.
; ---------------------------------------------------------------------------
PUTASC: STA SAVA
        STX SAVX
        STY SAVY
        ORA #$80                ; normale Darstellung
        JSR COUT
        JMP RESTORE

PRBYTE: STA SAVA
        STX SAVX
        STY SAVY
        JSR PRBYTEA
        JMP RESTORE

NEWLINE:
        STA SAVA
        STX SAVX
        STY SAVY
        JSR CROUT
RESTORE:
        LDA SAVA
        LDX SAVX
        LDY SAVY
        RTS

; Auf die SD-Karte warten. Carry gesetzt = Fehler.
SDWAIT: LDA SDSTAT
        BMI SDWAIT              ; Bit 7: noch beschaeftigt
        AND #$02                ; Bit 1: Fehler
        BNE SW_ERR
        CLC
        RTS
SW_ERR: SEC
        RTS

; ---------------------------------------------------------------------------
MSGTTL: .byte "FPGA DISK II - ", 0
MSGS:
MSGDISK: .byte " DISKETTEN", 0
MSGHLP: .byte "RET=LW1  2=LW2  ->=SPEICHER  ESC=BASIC", 0
MSGCPUE: .byte "65C02", 0
MSGCPUK: .byte "FPGA-KERN", 0
MSGFB:  .byte "KEINE ANTWORT VOM 65C02 - FPGA-KERN", 0
MSGERR: .byte "NICHT EINGELEGT", 0
MSGLEER: .byte "LEER", 0
MSGNOSD: .byte "KEINE SD-KARTE", 0
