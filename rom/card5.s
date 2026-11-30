; ---------------------------------------------------------------------------
; card5.s - Festplattenkarte in Steckplatz 5
;
; ProDOS kennt zwei Arten von Laufwerken. Das Diskettenlaufwerk muss es
; Spur fuer Spur selbst ansteuern; ein BLOCKGERAET dagegen bekommt nur eine
; Blocknummer und liefert 512 Byte. Diese Karte ist ein solches Blockgeraet.
;
; Dadurch entfaellt alles, was die Diskettenkarte aufwendig macht: kein
; Bitstrom, keine Spuren, kein Kopf, der erst fahren muss. ProDOS fragt
; nach Block 137, die Karte holt Sektor (Basis + 137) von der SD-Karte.
;
; WO DAS VOLUME LIEGT
;
; In den Registern $C0D8 bis $C0DB steht der erste Sektor der Abbilddatei
; auf der SD-Karte. Das Menue traegt ihn dort ein, sobald eine Datei
; eingelegt wird; die Karte selbst sucht nichts.
;
; Das setzt voraus, dass die Datei auf der SD-Karte am Stueck liegt. Bei
; einer frisch beschriebenen Karte ist das der Normalfall.
;
; DIE KENNUNG
;
; ProDOS erkennt ein Blockgeraet an vier Bytes im Steckplatz-ROM:
; $C501=$20, $C503=$00, $C505=$03, $C507=$00. Bei der Diskettenkarte steht
; an der letzten Stelle $3C - daran unterscheidet ProDOS beide.
;
; $C5FE traegt, was die Karte kann, $C5FF die Lage des Einsprungs.
; ---------------------------------------------------------------------------

SDBASE   = $C0F0          ; SD-Karte
SDSTAT   = SDBASE+0
SDCMD    = SDBASE+1
SDLBA    = SDBASE+2       ; vier Byte Blocknummer
SDDATA   = SDBASE+6
SDRST    = SDBASE+7

HDBASE   = $C0D8          ; erster Sektor des Volumes, vier Byte

CMD      = $42            ; ProDOS: Kommando
UNIT     = $43            ;         Geraet
BUFL     = $44            ;         Ziel
BUFH     = $45
BLKL     = $46            ;         Blocknummer
BLKH     = $47

        .segment "SLOT5"

; Die ersten acht Byte bilden die Kennung und sind zugleich Befehle.
S5:     LDX #$20
        LDY #$00
        LDX #$03
        STX $3C                 ; $C507 = $3C

; WARUM $3C UND NICHT $00
;
; $00 an dieser Stelle heisst nicht "Blockgeraet", sondern "SmartPort".
; Das ist ein anderes, reicheres Verfahren: Auftrag und Angaben stehen
; dort HINTER dem Aufruf, und die Routine muss die Ruecksprungadresse um
; drei erhoehen. ProDOS ruft den SmartPort-Einsprung drei Byte hinter dem
; gewoehnlichen auf - und tut das bei einer Karte in Steckplatz 5
; ausdruecklich beim Start.
;
; Mit $00 landete dieser Aufruf mitten in meinem Treiber, der unveraendert
; zurueckkehrte - mitten in die Angaben hinter dem Aufruf. Das erste Byte
; dort war $00, also BRK, und ProDOS stand im Monitor.
;
; Ein gewoehnliches Blockgeraet braucht nur $Cn01=$20, $Cn03=$00,
; $Cn05=$03 und ein $CnFF, das weder $00 noch $FF ist. $3C dazu macht die
; Karte ausserdem fuer das Autostart-ROM startfaehig.

; -- Starten ----------------------------------------------------------------
;
; Block 0 nach $0800 holen und dort weitermachen - so startet ProDOS von
; einer Festplatte.
BOOT:   LDA #0
        STA BLKL
        STA BLKH
        LDA #$00
        STA BUFL
        LDA #$08
        STA BUFH
        LDA #1                  ; lesen
        STA CMD
        LDA #$50                ; Steckplatz 5, Geraet 1
        STA UNIT
        JSR DRIVER
        BCS BOOTERR

        ; DAS X-REGISTER TRAEGT DEN STECKPLATZ
        ;
        ; Der Startcode in Block 0 muss wissen, von welcher Karte er kam -
        ; er ruft deren Treiber ja gleich wieder auf, um weiterzuladen.
        ; Vereinbart ist dafuer das X-Register: Steckplatz mal sechzehn,
        ; hier also $50.
        ;
        ; Ohne das steht dort, was der Treiber zufaellig hinterlassen hat,
        ; und der Startcode sucht seine Karte an einer willkuerlichen
        ; Stelle - meist im Registerbereich, wo er sich festfaehrt.
        LDX #$50
        JMP $0801

BOOTERR:
        JMP $E000               ; nichts zu starten: zurueck ins BASIC

; -- Der Treiber ------------------------------------------------------------
;
; ProDOS ruft hier mit dem Kommando in $42 an. Zurueck geht es mit
; geloeschtem Carry und A=0, wenn alles gut ging.
DRIVER:
        ; -- Steckt ueberhaupt ein Volume? ----------------------------------
        ;
        ; Steht in den Registern nichts, hat das Menue keine Abbilddatei
        ; gefunden. Ohne diese Pruefung wuerde die Karte ab Sektor 0 lesen -
        ; also die Partitionstabelle der SD-Karte - und ProDOS bekaeme
        ; Wirres als Verzeichnis.
        ; Das oberste Bit des vierten Bytes bedeutet "kein Volume" - ein
        ; wirklicher Sektor dort laege jenseits von zwei Terabyte. Das
        ; Menue traegt es ein, wenn es die Datei zwar gefunden hat, sie
        ; aber in Stuecken liegt.
        LDA HDBASE+3
        BMI DRV_NIX
        ORA HDBASE+0
        ORA HDBASE+1
        ORA HDBASE+2
        BNE DRV_OK
DRV_NIX:
        LDA #$28                ; kein Geraet angeschlossen
        SEC
        RTS
DRV_OK:
        LDA CMD
        BEQ DSTAT               ; 0 = Zustand
        CMP #1
        BEQ DREAD               ; 1 = lesen
        CMP #2
        BEQ DWRITE              ; 2 = schreiben
        LDA #$01                ; alles andere kennt die Karte nicht
        SEC
        RTS

; Zustand: Groesse des Volumes in X und Y, 65535 Bloecke = 32 MB
DSTAT:  LDX #$FF
        LDY #$FF
        LDA #0
        CLC
        RTS

; -- Blocknummer in die SD-Register ----------------------------------------
;
; Gerechnet wird Basis + Block, vier Byte breit. Der Uebertrag muss durch
; alle vier laufen - ein Volume von 32 MB reicht weit ueber zwei Byte
; hinaus.
SETLBA: CLC
        LDA HDBASE+0
        ADC BLKL
        STA SDLBA+0
        LDA HDBASE+1
        ADC BLKH
        STA SDLBA+1
        LDA HDBASE+2
        ADC #0
        STA SDLBA+2
        LDA HDBASE+3
        ADC #0
        STA SDLBA+3
        RTS

; -- Lesen ------------------------------------------------------------------
;
; Die dreifache Wiederholung von frueher ist wieder heraus: Sie war die
; Antwort auf eine falsche Vermutung. Der Fehler lag in Wirklichkeit an
; den Zeitgrenzen der SD-Karte selbst, und der Platz wird hier fuer die
; Zeitgrenze der Warteschleife gebraucht.
DREAD:  JSR SETLBA
        LDA #2                  ; Block lesen
        STA SDCMD
        JSR SDWAIT
        BCS DERR
        LDA SDRST               ; Zeiger auf den Pufferanfang
        LDY #0
DR_L1:  LDA SDDATA
        STA (BUFL),Y
        INY
        BNE DR_L1
        INC BUFH                ; zweite Haelfte
        LDY #0
DR_L2:  LDA SDDATA
        STA (BUFL),Y
        INY
        BNE DR_L2
        DEC BUFH
        LDA #0
        CLC
        RTS

; -- Schreiben --------------------------------------------------------------
DWRITE: JSR SETLBA
        LDA SDRST
        LDY #0
DW_L1:  LDA (BUFL),Y
        STA SDDATA
        INY
        BNE DW_L1
        INC BUFH
        LDY #0
DW_L2:  LDA (BUFL),Y
        STA SDDATA
        INY
        BNE DW_L2
        DEC BUFH
        LDA #8                  ; Block schreiben
        STA SDCMD
        JSR SDWAIT
        BCS DERR
        LDA #0
        CLC
        RTS

DERR:   LDA #$27                ; Ein-/Ausgabefehler
        SEC
        RTS

; Warten, bis die Karte fertig ist - ABER NICHT EWIG
;
; Vorher stand hier eine Schleife ohne Ausweg: Meldete sich die Karte nie
; mehr, stand die Maschine still, und kein Tastendruck half noch. Ein
; haengender Rechner sagt einem gar nichts; eine Fehlermeldung sagt, wo es
; klemmt.
;
; 65536 Durchlaeufe sind gut eine halbe Sekunde - weit mehr, als die Karte
; je braucht, und kurz genug, dass niemand es fuer einen Haenger haelt.
SDWAIT: LDY #0
        LDX #0
SDW_L:  LDA SDSTAT
        BPL SDW_D               ; nicht mehr beschaeftigt
        DEX
        BNE SDW_L
        DEY
        BNE SDW_L
        SEC                     ; Zeit abgelaufen
        RTS
SDW_D:  AND #$02                ; Bit 1: Fehler
        BNE SDW_E
        CLC
        RTS
SDW_E:  SEC
        RTS

; -- Kennung am Ende --------------------------------------------------------
        .res $C5FE - (* - S5 + $C500), $00
        ; Was die Karte kann, Bit fuer Bit:
        ;   7 Wechselmedium      0 - sie ist fest
        ;   6 unterbrechbar      0
        ;   5-4 Anzahl Volumes   0 = eines
        ;   3 formatierbar       1
        ;   2 beschreibbar       1
        ;   1 lesbar             1
        ;   0 Zustand meldbar    1
        ;
        ; Vorher stand hier $D7. Das meldete ZWEI Volumes und ein
        ; Wechselmedium - ProDOS suchte daraufhin ein zweites Volume,
        ; das es nicht gibt.
        .byte $0F
        .byte <(DRIVER - S5)    ; wo der Treiber beginnt
