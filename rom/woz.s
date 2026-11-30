; ---------------------------------------------------------------------------
; woz.s - WOZ-Abbilder von der SD-Karte lesen
;
; Zwei Monitorbefehle kommen dazu:
;
;   nr O        WOZ-Datei Nummer nr oeffnen
;   spur T      Spur laden, nach $4000
;
; WARUM WOZ UND NICHT DSK
;
; Ein DSK-Abbild enthaelt entschluesselte Sektoren - also das, was das
; Betriebssystem sieht, nicht das, was auf der Scheibe steht. Damit laesst
; sich ein Laufwerk nicht nachbilden: Der Kopierschutz vieler Spiele
; beruht gerade darauf, dass die Scheibe anders aussieht als erwartet.
;
; WOZ speichert stattdessen den Bitstrom, den der Lesekopf liefern wuerde.
; Damit ist alles erhalten - halbe Spuren, ungewoehnliche Luecken,
; absichtlich fehlerhafte Stellen.
;
; DER AUFBAU
;
;   Byte  0..11  Kopf: "WOZ2", dann vier Kennbytes und eine Pruefsumme
;        12..79  INFO: Version, Laufwerkstyp, Name des Erzeugers
;        88..247 TMAP: zu jeder Viertelspur die Nummer im Spurverzeichnis
;                      $FF bedeutet: diese Spur ist leer
;       256..    TRKS: je Spur acht Bytes
;                      0..1  erster Block in der Datei
;                      2..3  Anzahl der Bloecke
;                      4..7  Anzahl der Bits
;
; Ab Block 3 folgen die Spurdaten. Die Bloecke sind 512 Byte gross und
; zaehlen vom Dateianfang - deshalb der wahlfreie Zugriff.
;
; VIERTELSPUREN
;
; Das Laufwerk kann den Kopf in Vierteln einer Spur bewegen. TMAP hat
; deshalb 160 Eintraege statt 40. Eine ganze Spur N steht an Position
; N*4; die drei dazwischen zeigen meist auf dieselbe Spur oder sind leer.
; ---------------------------------------------------------------------------

        .export WOZOPEN, WOZTRK, WOZINS
        .import FINDENT, WOZSEEK, SDSEC, SDANY, SEEKRESET, SRTRK, SRTAB, SDSRAM
        .import PUTASC, PRBYTE, NEWLINE
        .importzp FSTCLUS, SEEKBLK, CLUS, LBA32, DSTPTR

; -- Nullseite ---------------------------------------------------------------
WANTIDX  = $6B            ; gesuchte Nummer, wie bei FAT32
TMAPI    = $7D            ; Nummer im Spurverzeichnis
T16      = $7E            ; und $7F - Rechenhilfe, sechzehn Bit
TRKBLK   = $80            ; und $81 - erster Block der Spur
TRKCNT   = $82            ; Anzahl der Bloecke
BITCNT   = $83            ; und $84..$86 - Anzahl der Bits
WANTTRK  = $87            ; gewuenschte Spur
WOZOK    = $88            ; eine Datei ist geoeffnet
OFFHI    = $8D            ; obere Haelfte des Blocks beim Spurverzeichnis
CURIDX   = $8E            ; laufende Nummer beim Einlegen
MAXIDX   = $8F            ; hoechste Nummer im Spurverzeichnis
BLKLEFT  = $90            ; Bloecke der Spur, die noch fehlen

; SRAM, Steckplatz 5
SRADR0   = $C0D0
SRADR1   = $C0D1
SRADR2   = $C0D2
SRDATA   = $C0D3

; -- Aufteilung des SRAM ------------------------------------------------------
;
; Je Haelfte eine Diskette, Adressen ueber SRTRK und SRTAB aus dsk.s:
;
;   + Nummer * 6656   Bitstrom der Spur
;   + $3E000          TMAP, 160 Byte - Viertelspur zu Nummer
;   + $3E100          Bitzahl je Spur, sechzehn Bit
;
; Der Controller geht so vor: aus der Kopfposition in Viertelspuren
; ueber TMAP die Nummer, daraus Anfang und Laenge des Bitstroms. Die
; Viertelspuren bleiben dabei erhalten - manche Kopierschutzverfahren
; legen Daten gezielt zwischen zwei Spuren.
MAXTRK   = 37             ; 38 Spuren zu 6656 Byte je Haelfte des SRAM

; Kopie des Spurverzeichnisses im Speicher, nur waehrend des Einlegens.
; 160 Eintraege zu acht Byte. DOS ueberschreibt den Bereich spaeter - bis
; dahin wird die Kopie nicht mehr gebraucht.
TRKTAB   = $B600

SECBUF   = $BC00          ; Sektorpuffer, geteilt mit FAT32
TRKBUF   = $4000          ; Spurpuffer, acht Kilobyte

        .segment "WOZ"

; ---------------------------------------------------------------------------
; Datei oeffnen
;
; Erwartet die laufende Nummer in WANTIDX. Prueft den Kopf und meldet
; Version und Laufwerkstyp.
;   Carry gesetzt = Fehler
; ---------------------------------------------------------------------------
WOZOPEN:
        LDA #0
        STA WOZOK

        JSR FINDENT
        BCC WO_F1
WO_FAIL:
        SEC                     ; kurze Sprungmarke fuer die Pruefungen
        RTS
WO_F1:
        LDY #$0B                ; Verzeichnisse gehen nicht
        LDA (DSTPTR),Y
        AND #$10
        BNE WO_FAIL

        ; ersten Cluster merken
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

        LDA FSTCLUS+0
        ORA FSTCLUS+1
        ORA FSTCLUS+2
        ORA FSTCLUS+3
        BEQ WO_FAIL             ; leerer Eintrag

        JSR SEEKRESET           ; neue Datei, Gemerktes gilt nicht mehr

        ; Block 0 holen und den Kopf pruefen
        LDA #0
        STA SEEKBLK
        STA SEEKBLK+1
        JSR WOZSEEK
        BCS WO_FAIL
        JSR SDSEC
        BCS WO_FAIL

        LDA SECBUF+0
        CMP #'W'
        BNE WO_BAD
        LDA SECBUF+1
        CMP #'O'
        BNE WO_BAD
        LDA SECBUF+2
        CMP #'Z'
        BNE WO_BAD
        LDA SECBUF+3
        CMP #'2'                ; Fassung 1 hat einen anderen Aufbau
        BNE WO_BAD

        ; melden, was gefunden wurde
        JSR NEWLINE
        LDX #0
WO_M:   LDA MSGWOZ,X
        BEQ WO_M2
        JSR PUTASC
        INX
        BNE WO_M
WO_M2:
        LDA SECBUF+21           ; Laufwerkstyp im INFO-Abschnitt
        CMP #1
        BNE WO_35
        LDX #0
WO_525: LDA MSG525,X
        BEQ WO_OK
        JSR PUTASC
        INX
        BNE WO_525
WO_35:  LDX #0
WO_3L:  LDA MSG35,X
        BEQ WO_OK
        JSR PUTASC
        INX
        BNE WO_3L

WO_OK:  LDA #1
        STA WOZOK
        CLC
        RTS

; Beim falschen Kopf die ersten vier Bytes zeigen. Ein WOZ2-Abbild
; beginnt mit 57 4F 5A 32, also "WOZ2". Steht dort etwas anderes, sieht
; man sofort, ob es eine aeltere Fassung ist oder gar keine WOZ-Datei.
WO_BAD:
        JSR NEWLINE
        LDX #0
WO_B:   LDA MSGBAD,X
        BEQ WO_B2
        JSR PUTASC
        INX
        BNE WO_B
WO_B2:
        LDX #0
WO_B3:  LDA SECBUF,X
        JSR PRBYTE
        LDA #' '
        JSR PUTASC
        INX
        CPX #4
        BNE WO_B3
WO_ERR: SEC
        RTS

MSGWOZ: .byte "WOZ2 ", 0
MSG525: .byte "5.25 ZOLL", 0
MSG35:  .byte "3.5 ZOLL", 0
MSGBAD: .byte "KEIN WOZ2 ", 0

; ---------------------------------------------------------------------------
; Eine Spur laden
;
; Erwartet die Spurnummer in WANTTRK, legt den Bitstrom nach $4000 und
; meldet die Anzahl der Bits.
;   Carry gesetzt = Fehler oder leere Spur
; ---------------------------------------------------------------------------
WOZTRK:
        LDA WOZOK
        BNE WT_GO
        JMP WT_ERR              ; keine Datei geoeffnet

WT_GO:
        ; Block 0 holen: dort stehen TMAP und der Anfang von TRKS
        LDA #0
        STA SEEKBLK
        STA SEEKBLK+1
        JSR WOZSEEK
        BCC WT_G1
        JMP WT_ERR
WT_G1:  JSR SDSEC
        BCC WT_G2
        JMP WT_ERR
WT_G2:
        ; TMAP nachschlagen. Ganze Spuren stehen an jeder vierten Stelle.
        LDA WANTTRK
        ASL A
        ASL A
        TAX
        LDA SECBUF+88,X
        CMP #$FF
        BNE WT_HAS              ; $FF: diese Spur ist nicht aufgezeichnet
        JMP WT_EMPTY
WT_HAS: STA TMAPI

        JSR GETTRK
        BCC WT_GT
        JMP WT_ERR
WT_GT:
        LDA TRKCNT
        BNE WT_HAVE
        JMP WT_EMPTY
WT_HAVE:

        ; Bloecke der Reihe nach in den Spurpuffer holen
        LDA #<TRKBUF
        STA DSTPTR
        LDA #>TRKBUF
        STA DSTPTR+1

        LDA TRKBLK
        STA SEEKBLK
        LDA TRKBLK+1
        STA SEEKBLK+1

WT_LOOP:
        ; WOZSEEK und das Lesen setzen DSTPTR - er muss gerettet werden
        LDA DSTPTR
        PHA
        LDA DSTPTR+1
        PHA
        JSR WOZSEEK
        PLA
        STA DSTPTR+1
        PLA
        STA DSTPTR
        BCS WT_ERR

        JSR SDANY               ; liest nach (DSTPTR) und ruecket weiter
        BCS WT_ERR

        INC SEEKBLK
        BNE WT_NOC
        INC SEEKBLK+1
WT_NOC:
        DEC TRKCNT
        BNE WT_LOOP

        ; Anzahl der Bits melden
        JSR NEWLINE
        LDX #0
WT_M:   LDA MSGBITS,X
        BEQ WT_M2
        JSR PUTASC
        INX
        BNE WT_M
WT_M2:
        LDA BITCNT+3
        JSR PRBYTE
        LDA BITCNT+2
        JSR PRBYTE
        LDA BITCNT+1
        JSR PRBYTE
        LDA BITCNT+0
        JSR PRBYTE
        CLC
        RTS

; Beide Ausgaenge melden sich selbst. Der Monitor gibt danach nichts mehr
; aus - sonst stuende bei einer leeren Spur SPUR LEER und darunter noch
; FEHLER, obwohl nur eines passiert ist.
; NEWLINE veraendert das X-Register - deshalb erst die Zeile wechseln,
; dann den Textanfang setzen.
WT_EMPTY:
        JSR NEWLINE
        LDX #0
        BEQ WT_E
WT_ERR: JSR NEWLINE
        LDX #MSGERR-MSGLEER
WT_E:   LDA MSGLEER,X
        BEQ WT_END
        JSR PUTASC
        INX
        BNE WT_E
WT_END: SEC
        RTS

MSGBITS: .byte "BITS ", 0

; ---------------------------------------------------------------------------
; Eintrag im Spurverzeichnis lesen
;
; Erwartet die Nummer in TMAPI und liefert TRKBLK, TRKCNT und BITCNT.
;   Carry gesetzt = Fehler beim Lesen
;
; Der Eintrag liegt bei 256 + Nummer * 8. Das reicht bis 1528 und liegt
; damit in Block 0, 1 oder 2 der Datei.
; ---------------------------------------------------------------------------
GETTRK:
        LDA TMAPI
        STA T16
        LDA #0
        STA T16+1
        ASL T16
        ROL T16+1
        ASL T16
        ROL T16+1
        ASL T16
        ROL T16+1
        INC T16+1               ; plus 256

        LDA T16+1               ; Block = Versatz / 512
        LSR A
        STA SEEKBLK
        LDA #0
        STA SEEKBLK+1

        LDA T16+1               ; Rest: obere Haelfte des Blocks?
        AND #1
        STA OFFHI

        JSR WOZSEEK
        BCS GT_ERR
        JSR SDSEC
        BCS GT_ERR

        CLC                     ; Zeiger auf den Eintrag
        LDA T16
        ADC #<SECBUF
        STA DSTPTR
        LDA OFFHI
        ADC #>SECBUF
        STA DSTPTR+1

GT_EXTRACT:
        LDY #0
        LDA (DSTPTR),Y
        STA TRKBLK
        INY
        LDA (DSTPTR),Y
        STA TRKBLK+1
        INY
        LDA (DSTPTR),Y
        STA TRKCNT              ; mehr als 255 Bloecke gibt es nicht
        LDY #4
        LDA (DSTPTR),Y
        STA BITCNT+0
        INY
        LDA (DSTPTR),Y
        STA BITCNT+1
        INY
        LDA (DSTPTR),Y
        STA BITCNT+2
        INY
        LDA (DSTPTR),Y
        STA BITCNT+3
        CLC
        RTS
GT_ERR: SEC
        RTS

; ---------------------------------------------------------------------------
; Eintrag aus der Kopie im Speicher lesen
;
; Wie GETTRK, aber ohne Kartenzugriff. Beim Einlegen wird das Verzeichnis
; einmal kopiert und dann hier nachgeschlagen - sonst muesste fuer jede
; Spur an den Dateianfang zurueckgesprungen werden, und die Cluster-Kette
; begaenne jedes Mal von vorn.
; ---------------------------------------------------------------------------
GTRAM:
        LDA TMAPI
        STA T16
        LDA #0
        STA T16+1
        ASL T16
        ROL T16+1
        ASL T16
        ROL T16+1
        ASL T16
        ROL T16+1
        CLC
        LDA T16
        ADC #<TRKTAB
        STA DSTPTR
        LDA T16+1
        ADC #>TRKTAB
        STA DSTPTR+1
        JMP GT_EXTRACT

; ---------------------------------------------------------------------------
; Diskette einlegen
;
;   nr I
;
; Oeffnet die WOZ-Datei und kopiert alle Spuren in den SRAM, dazu das
; Viertelspurverzeichnis und die Bitzahlen. Je Spur erscheint ein Punkt.
;
; Danach braucht der Controller die SD-Karte nicht mehr: Sobald DOS bootet,
; bewegt DOS den Kopf selbst, und dieser Monitor laeuft dann nicht mehr,
; um Spuren nachzuladen.
; ---------------------------------------------------------------------------
WOZINS:
        JSR WOZOPEN
        BCC WI_OPEN
        JMP WI_ERR
WI_OPEN:
        ; WOZOPEN hat Block 0 im Puffer liegen lassen. Die TMAP steht
        ; dort ab Byte 88.

        ; -- TMAP nach $7F000 -------------------------------------------
        LDA #$00
        LDY #$E0
        JSR SRTAB
        LDX #0
WI_TM:  LDA SECBUF+88,X
        STA SRDATA
        INX
        CPX #160
        BNE WI_TM

        ; -- Hoechste belegte Nummer suchen ------------------------------
        LDA #0
        STA MAXIDX
        LDX #0
WI_MX:  LDA SECBUF+88,X
        CMP #$FF                ; leere Viertelspur
        BEQ WI_MX2
        CMP MAXIDX
        BCC WI_MX2
        STA MAXIDX
WI_MX2: INX
        CPX #160
        BNE WI_MX

        LDA MAXIDX              ; passt es in den SRAM?
        CMP #MAXTRK+1
        BCC WI_FITS
        JMP WI_ERR
WI_FITS:
        ; -- Spurverzeichnis in den Speicher -----------------------------
        ; Es steht ab Byte 256: die obere Haelfte von Block 0, dann die
        ; Bloecke 1 und 2 ganz.
        LDY #0
WI_K0:  LDA SECBUF+256,Y
        STA TRKTAB,Y
        INY
        BNE WI_K0

        LDA #1
        STA SEEKBLK
        LDA #0
        STA SEEKBLK+1
        JSR WOZSEEK
        BCC WI_K1
        JMP WI_ERR
WI_K1:  JSR SDSEC
        BCC WI_K2
        JMP WI_ERR
WI_K2:  LDY #0
WI_K3:  LDA SECBUF,Y
        STA TRKTAB+256,Y
        LDA SECBUF+256,Y
        STA TRKTAB+512,Y
        INY
        BNE WI_K3

        LDA #2
        STA SEEKBLK
        JSR WOZSEEK
        BCC WI_K4
        JMP WI_ERR
WI_K4:  JSR SDSEC
        BCC WI_K5
        JMP WI_ERR
WI_K5:  LDY #0
WI_K6:  LDA SECBUF,Y
        STA TRKTAB+768,Y
        LDA SECBUF+256,Y
        STA TRKTAB+1024,Y
        INY
        BNE WI_K6

        JSR NEWLINE
        LDA #0
        STA CURIDX

WI_TRK:
        LDA CURIDX
        STA TMAPI
        JSR GTRAM               ; ohne Kartenzugriff
        ; -- Bitzahl nach + $3E100 + Nummer * 2 --------------------------
        LDA CURIDX
        ASL A                   ; hoechstens 74, kein Uebertrag
        LDY #$E1
        JSR SRTAB
        LDA BITCNT+0
        STA SRDATA
        LDA BITCNT+1
        STA SRDATA

        ; -- Bitstrom an den Anfang dieser Spur --------------------------
        LDA CURIDX
        JSR SRTRK

        LDA TRKCNT
        BEQ WI_NEXT             ; leere Spur, nichts zu kopieren
        STA BLKLEFT
        LDA TRKBLK
        STA SEEKBLK
        LDA TRKBLK+1
        STA SEEKBLK+1

WI_BLK:
        JSR WOZSEEK
        BCC WI_B1
        JMP WI_ERR
WI_B1:  JSR SDSRAM              ; unmittelbar von der Karte in den SRAM
        BCC WI_B2
        JMP WI_ERR
WI_B2:

        INC SEEKBLK
        BNE WI_B3
        INC SEEKBLK+1
WI_B3:  DEC BLKLEFT
        BNE WI_BLK

WI_NEXT:
        LDA #'.'                ; ein Punkt je Spur
        JSR PUTASC

        INC CURIDX
        LDA MAXIDX
        CMP CURIDX
        BCC WI_DONE
        JMP WI_TRK

WI_DONE:
        CLC
        RTS
WI_ERR: SEC
        RTS
MSGLEER: .byte "SPUR LEER", 0
MSGERR:  .byte "FEHLER", 0
