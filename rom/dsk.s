; ---------------------------------------------------------------------------
; dsk.s - DSK-Abbild einlegen
;
; Eine DSK-Datei enthaelt nur den Inhalt der Sektoren: 35 Spuren zu je 16
; Sektoren zu 256 Byte, 143360 Byte. Der Controller braucht aber einen
; Bitstrom, wie er auf der Scheibe steht. Deshalb baut diese Routine beim
; Einlegen jede Spur so auf, wie DOS 3.3 sie geschrieben haette:
;
;   Luecke        Synchronisationsbytes
;   je Sektor:    D5 AA 96  Volume Spur Sektor Pruefsumme  DE AA EB
;                 Luecke
;                 D5 AA AD  343 Diskbytes 6 und 2          DE AA EB
;                 Luecke
;
; SYNCHRONISATIONSBYTES AUF BYTEGRENZE
;
; Ein Synchronisationsbyte ist FF mit zwei angehaengten Nullbits, zehn Bit
; lang. Vier davon sind genau 40 Bit, also fuenf ganze Bytes:
;
;   FF 3F CF F3 FC
;
; Jede Luecke ist hier ein Vielfaches von vier Synchronisationsbytes. Dann
; bleiben alle anderen Diskbytes auf Bytegrenzen und lassen sich als ganze
; Bytes in den SRAM schreiben - einige Sekunden fuer die ganze Diskette,
; statt einer Minute Bit fuer Bit.
;
; REIHENFOLGE DER SEKTOREN
;
; DSK-Dateien speichern die Sektoren in der Reihenfolge, in der DOS sie
; anfordert. Auf der Scheibe liegen sie anders, und DOS rechnet beim Lesen
; um. Der physische Sektor p enthaelt deshalb den Sektor PHYS2LOG[p] der
; Datei.
;
; ProDOS-Abbilder (.PO) sind nach Bloecken zu 512 Byte geordnet, und jeder
; Block liegt auf zwei physischen Sektoren. Fuer sie gilt PHYS2PO. Welche
; Tabelle, sagt PORDER - das Menue setzt es nach der Dateiendung.
;
; AUFTEILUNG DES SRAM
;
; Jede Haelfte nimmt eine Diskette auf - Laufwerk 1 liest die erste,
; Laufwerk 2 die zweite:
;
;   + Nummer * 6656   Spuren, bis zu 38
;   + $3E000          Viertelspurverzeichnis, 160 Byte
;   + $3E100          Bitzahlen
;   + $3E200          was eingelegt ist
;   + $3E300          Lage der Spuren in der Datei (nur WOZ)
;
; SPEICHER
;
;   $2000-$2FFF   eine Spur der Datei, 16 Sektoren
;   $0A00-$0A55   86 Hilfswerte der 6-und-2-Kodierung
;   $0B00-$0BFF   256 Sechsbitwerte
;
; Alles davon ueberschreibt die gebootete Diskette spaeter ohnehin.
; ---------------------------------------------------------------------------

        .export DSKINS, TABLE62, PHYS2LOG, PHYS2PO, SRTRK, SRTAB
        .exportzp DRIVE
        .exportzp PORDER
        .import FINDENT, WOZSEEK, SDSEC, SDANY, SEEKRESET
        .import PUTASC, NEWLINE
        .importzp FSTCLUS, SEEKBLK, DSTPTR

; -- SRAM ---------------------------------------------------------------------
SRADR0   = $C0D0
SRADR1   = $C0D1
SRADR2   = $C0D2
SRDATA   = $C0D3

SECBUF   = $BC00
TRKDAT   = $2000
NBUF2    = $0A00
NBUF1    = $0B00

; Bits je Spur. 60 Byte Anfangsluecke, je Sektor 393 Byte:
;   14 Adressfeld, 10 Luecke, 349 Datenfeld, 20 Luecke.
; 60 + 16 * 393 = 6348 Byte = 50784 Bit, knapp 200 ms je Umdrehung.
TRKBITS  = 50784
NTRK     = 35
VOLUME   = $FE

; -- Nullseite ----------------------------------------------------------------
TRKN     = $A0            ; laufende Spur
PSEC     = $A1            ; physischer Sektor
PREV     = $A2            ; XOR-Kette
SRC      = $A3            ; und $A4 - Sektordaten
BLKI     = $A5            ; Block innerhalb der Spur
TMPV     = $A6
PORDER   = $A7            ; ungleich null: ProDOS-Reihenfolge (.PO)
DRIVE    = $A8            ; 0 = erste Haelfte des SRAM, 1 = zweite

        .segment "DSK"

; ---------------------------------------------------------------------------
; SRAM-Adresse auf den Anfang einer Spur: A = Nummer der Spur
;
; Eine Spur belegt 6656 Byte, also Nummer * 26 Seiten. Die Tabelle spart das
; Multiplizieren. Bit 2 des obersten Adressbytes waehlt die Haelfte.
; ---------------------------------------------------------------------------
SRTRK:  TAX
        LDA #0
        STA SRADR0
        LDA TRKLO,X
        STA SRADR1
        LDA DRIVE
        ASL A
        ASL A
        ORA TRKHI,X
        STA SRADR2
        RTS

; SRAM-Adresse auf eine der Tabellen: A = unteres Byte, Y = mittleres
; ($E0 Viertelspuren, $E1 Bitzahlen, $E2 Angaben, $E3 Lage der Spuren)
SRTAB:  STA SRADR0
        TYA
        STA SRADR1
        LDA DRIVE
        ASL A
        ASL A
        ORA #3
        STA SRADR2
        RTS

; ---------------------------------------------------------------------------
; DSK-Datei mit der Nummer in $6B einlegen.  Carry gesetzt = Fehler.
; ---------------------------------------------------------------------------
DSKINS:
        JSR FINDENT
        BCC DI_F1
DI_ERR: SEC
        RTS
DI_F1:
        ; Groesse pruefen: 143360 = $00023000
        LDY #$1C
        LDA (DSTPTR),Y
        BNE DI_ERR
        INY
        LDA (DSTPTR),Y
        CMP #$30
        BNE DI_ERR
        INY
        LDA (DSTPTR),Y
        CMP #$02
        BNE DI_ERR
        INY
        LDA (DSTPTR),Y
        BNE DI_ERR

        ; ersten Cluster merken, wie beim WOZ
        LDY #$1A
        LDA (DSTPTR),Y
        STA FSTCLUS+0
        INY
        LDA (DSTPTR),Y
        STA FSTCLUS+1
        LDY #$14
        LDA (DSTPTR),Y
        STA FSTCLUS+2
        INY
        LDA (DSTPTR),Y
        STA FSTCLUS+3
        JSR SEEKRESET

        ; -- Reihenfolge der Sektoren erkennen -------------------------------
        ;
        ; Die Endung sagt darueber nichts Verlaessliches: Viele
        ; ProDOS-Abbilder heissen .DSK, sind innen aber nach ProDOS geordnet.
        ;
        ; Eine ProDOS-Diskette hat ihr Inhaltsverzeichnis in Block 2. Dessen
        ; Kopf ist eindeutig: kein Vorgaenger (zwei Nullbytes), Nachfolger
        ; Block 3, und danach ein Eintrag der Art $F - der Datentraegername.
        ; Steht das in der Datei an Block 2, ist sie nach ProDOS geordnet.
        LDA #2
        STA SEEKBLK
        LDA #0
        STA SEEKBLK+1
        JSR WOZSEEK
        BCC DI_O1
        JMP DI_ERR
DI_O1:  JSR SDSEC
        BCC DI_O2
        JMP DI_ERR
DI_O2:  LDA SECBUF+0
        ORA SECBUF+1
        ORA SECBUF+3
        BNE DI_NOPO
        LDA SECBUF+2
        CMP #3
        BNE DI_NOPO
        LDA SECBUF+4
        AND #$F0
        CMP #$F0
        BNE DI_NOPO
        LDA #1
        STA PORDER              ; nach ProDOS geordnet
DI_NOPO:

        ; -- Spurverzeichnis: Viertelspur zu Spur, wie im WOZ ---------------
        ; 4t und 4t+1 gehoeren zu Spur t, 4t-1 ebenfalls, 4t+2 ist leer.
        LDA #$00
        LDY #$E0
        JSR SRTAB
        LDX #0
DI_TM:  TXA
        AND #3
        CMP #2
        BEQ DI_TE               ; zwischen zwei Spuren: leer
        TXA
        CLC
        ADC #1                  ; 4t-1 rundet auf t, 4t und 4t+1 ab
        LSR A
        LSR A
        CMP #NTRK
        BCS DI_TE
        BCC DI_TW
DI_TE:  LDA #$FF
DI_TW:  STA SRDATA
        INX
        CPX #160
        BNE DI_TM

        ; -- Bitzahlen, fuer alle Spuren gleich ------------------------------
        LDA #$00
        LDY #$E1
        JSR SRTAB
        LDX #NTRK
DI_BC:  LDA #<TRKBITS
        STA SRDATA
        LDA #>TRKBITS
        STA SRDATA
        DEX
        BNE DI_BC

        JSR NEWLINE
        LDA #0
        STA TRKN

; -- Je Spur ------------------------------------------------------------------
DI_TRK:
        ; Die 16 Sektoren der Spur holen: 4 KB, acht Bloecke
        LDA TRKN                ; Block = Spur * 8
        ASL A
        ASL A
        ASL A
        STA SEEKBLK
        LDA #0
        ROL A                   ; Uebertrag aus dem dritten ASL
        STA SEEKBLK+1
        LDA #0
        STA BLKI
DI_BL:  JSR WOZSEEK
        BCC DI_B1
        JMP DI_ERR
DI_B1:  LDA BLKI                ; Ziel: $2000 + Block * 512
        ASL A
        CLC
        ADC #>TRKDAT
        STA DSTPTR+1
        LDA #0
        STA DSTPTR
        JSR SDANY               ; liest unmittelbar dorthin
        BCC DI_B2
        JMP DI_ERR
DI_B2:  INC SEEKBLK
        BNE DI_B3
        INC SEEKBLK+1
DI_B3:  INC BLKI
        LDA BLKI
        CMP #8
        BNE DI_BL

        LDA TRKN                ; SRAM-Adresse der Spur
        JSR SRTRK

        LDX #12                 ; Anfangsluecke: 48 Synchronisationsbytes
        JSR SYNC

        LDA #0
        STA PSEC
DI_SEC:
        ; -- Adressfeld --------------------------------------------------
        LDA #$D5
        STA SRDATA
        LDA #$AA
        STA SRDATA
        LDA #$96
        STA SRDATA
        LDA #VOLUME
        JSR EMIT44
        LDA TRKN
        JSR EMIT44
        LDA PSEC
        JSR EMIT44
        LDA #VOLUME
        EOR TRKN
        EOR PSEC
        JSR EMIT44
        JSR EPILOG

        LDX #2                  ; 8 Synchronisationsbytes
        JSR SYNC

        ; -- Datenfeld ---------------------------------------------------
        LDA #$D5
        STA SRDATA
        LDA #$AA
        STA SRDATA
        LDA #$AD
        STA SRDATA

        LDX PSEC                ; welcher Sektor der Datei liegt hier?
        LDA PORDER
        BNE DI_PO
        LDA PHYS2LOG,X
        JMP DI_PG
DI_PO:  LDA PHYS2PO,X
DI_PG:
        CLC
        ADC #>TRKDAT
        STA SRC+1
        LDA #0
        STA SRC
        JSR PRENIB
        JSR EMITDATA
        JSR EPILOG

        LDX #4                  ; 16 Synchronisationsbytes
        JSR SYNC

        INC PSEC
        LDA PSEC
        CMP #16
        BNE DI_SEC

        LDA #'.'                ; ein Punkt je Spur
        JSR PUTASC
        INC TRKN
        LDA TRKN
        CMP #NTRK
        BEQ DI_OK
        JMP DI_TRK
DI_OK:  CLC
        RTS

; ---------------------------------------------------------------------------
; X mal vier Synchronisationsbytes: je fuenf Bytes, 40 Bit
; ---------------------------------------------------------------------------
SYNC:   LDY #0
SY_L:   LDA SYNCPAT,Y
        STA SRDATA
        INY
        CPY #5
        BNE SY_L
        DEX
        BNE SYNC
        RTS

; Schlussmarke DE AA EB
EPILOG: LDA #$DE
        STA SRDATA
        LDA #$AA
        STA SRDATA
        LDA #$EB
        STA SRDATA
        RTS

; Eine Zahl als zwei Diskbytes im 4-und-4-Code:
;   (b >> 1) | $AA, dann b | $AA
EMIT44: STA TMPV
        LSR A
        ORA #$AA
        STA SRDATA
        LDA TMPV
        ORA #$AA
        STA SRDATA
        RTS

; ---------------------------------------------------------------------------
; 6 und 2, Hinweg - nachgebaut nach PRENIB16 aus DOS 3.3
;
; Aus den 256 Byte bei (SRC) werden 256 Sechsbitwerte in NBUF1 und 86
; Hilfswerte in NBUF2. Jeder Hilfswert sammelt die unteren zwei Bit dreier
; Bytes, vertauscht. Die Hilfswerte werden nicht vorher geloescht: jedes
; bekommt genau sechs neue Bits, die alten rutschen nach oben und werden
; beim Ausgeben mit AND #$3F abgeschnitten.
; ---------------------------------------------------------------------------
PRENIB: LDX #0
        LDY #2
PN_L:   DEY
        LDA (SRC),Y
        LSR A
        ROL NBUF2,X
        LSR A
        ROL NBUF2,X
        STA NBUF1,Y
        INX
        CPX #$56
        BCC PN_L
        LDX #0
        TYA
        BNE PN_L
        RTS

; ---------------------------------------------------------------------------
; Die 342 Werte als Diskbytes, mit XOR-Kette und Pruefsumme
;
; Erst die Hilfswerte von Index 85 abwaerts, dann die Sechsbitwerte. Jeder
; Wert wird mit dem vorigen verknuepft und uebersetzt; das letzte Byte ist
; der letzte Wert selbst, damit die Kette beim Lesen null ergibt.
; ---------------------------------------------------------------------------
EMITDATA:
        LDA #0
        STA PREV
        LDY #$55
ED_2:   LDA NBUF2,Y
        AND #$3F
        TAX
        EOR PREV
        STX PREV
        TAX
        LDA TABLE62,X
        STA SRDATA
        DEY
        BPL ED_2
        LDY #0
ED_1:   LDX NBUF1,Y
        TXA
        EOR PREV
        STX PREV
        TAX
        LDA TABLE62,X
        STA SRDATA
        INY
        BNE ED_1
        LDX PREV
        LDA TABLE62,X
        STA SRDATA
        RTS

; ---------------------------------------------------------------------------
SYNCPAT: .byte $FF, $3F, $CF, $F3, $FC

;   Nummer * 26, verteilt auf zwei Tabellen
TRKLO:
        .repeat 38, I
        .byte <(I*26)
        .endrepeat
TRKHI:
        .repeat 38, I
        .byte >(I*26)
        .endrepeat

; Physischer Sektor -> Sektor in der DSK-Datei, Reihenfolge von DOS 3.3
PHYS2LOG:
        .byte $00,$07,$0E,$06,$0D,$05,$0C,$04
        .byte $0B,$03,$0A,$02,$09,$01,$08,$0F

; Physischer Sektor -> Sektor in der PO-Datei, Reihenfolge von ProDOS.
; Block n einer Spur liegt auf den physischen Sektoren 2n und 2n+1 der
; ProDOS-Zaehlung, verteilt ueber die Scheibe.
PHYS2PO:
        .byte $00,$08,$01,$09,$02,$0A,$03,$0B
        .byte $04,$0C,$05,$0D,$06,$0E,$07,$0F

; Die 64 gueltigen Diskbytes, nach Wert geordnet
TABLE62:
        .byte $96,$97,$9A,$9B,$9D,$9E,$9F,$A6,$A7,$AB,$AC,$AD,$AE,$AF
        .byte $B2,$B3,$B4,$B5,$B6,$B7,$B9,$BA,$BB,$BC,$BD,$BE,$BF,$CB
        .byte $CD,$CE,$CF,$D3,$D6,$D7,$D9,$DA,$DB,$DC,$DD,$DE,$DF,$E5
        .byte $E6,$E7,$E9,$EA,$EB,$EC,$ED,$EE,$EF,$F2,$F3,$F4,$F5,$F6
        .byte $F7,$F9,$FA,$FB,$FC,$FD,$FE,$FF
