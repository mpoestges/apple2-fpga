; ---------------------------------------------------------------------------
; save.s - geaenderte Diskette auf die SD-Karte zurueckschreiben
;
; Das Menue ruft SAVEDISK bei jedem Start auf. Hat der Controller seit dem
; Einlegen geschrieben, landet die Aenderung jetzt in der Datei - und zwar
; nur die Spuren, die tatsaechlich beschrieben wurden.
;
; WAS DAS MENUE SICH BEIM EINLEGEN MERKT
;
; Im SRAM, der ueber jeden Reset erhalten bleibt:
;
;   + $3E200  "SV"              Kennung: die Angaben gelten
;   + $3E202  Format            1 WOZ, 2 DSK, 3 PO
;   + $3E203  erster Cluster    vier Byte
;   + $3E207  hoechste Spurnummer
;   + $3E208  Name der Datei    elf Zeichen, fuer die Anzeige
;   + $3E300  je Spur vier Byte erster Block, Anzahl Bloecke (nur WOZ)
;
; Und zwar je Haelfte des SRAM, also je Laufwerk - DRIVE waehlt.
;
; Geschrieben wird nur in Bloecke dieser Datei. Verzeichnis und FAT bleiben
; unberuehrt - die Groesse der Datei aendert sich ja nicht.
;
; WOZ
;
; Die Spur liegt im SRAM genau so, wie sie in der Datei steht. Sie wird
; Block fuer Block zurueckkopiert. Danach wird die Pruefsumme im Kopf der
; Datei auf null gesetzt - so kennzeichnet das Format eine Datei ohne
; gueltige Pruefsumme.
;
; DSK UND PO
;
; Hier steht in der Datei nur der Inhalt der Sektoren. Die Spur im SRAM muss
; deshalb gelesen werden wie von einem Laufwerk: Bit fuer Bit durch ein
; Schieberegister, Adressfeld suchen, Datenfeld entschluesseln. Bit fuer Bit
; deshalb, weil DOS beim Schreiben ein Datenfeld nie genau an der alten
; Stelle beginnt - es liegt um ein paar Bits verschoben, nicht mehr auf
; einer Bytegrenze.
;
; Vorher wird die Spur aus der Datei geholt. Ein Sektor, der sich nicht
; einwandfrei lesen laesst, behaelt so seinen alten Inhalt, statt mit
; Unsinn ueberschrieben zu werden.
; ---------------------------------------------------------------------------

        .export SAVEDISK, SAVEMETA, KEEPWP, SETDRV, NAMEBUF, INITEMPTY
        .import FATINIT, WOZSEEK, SDSEC, SEEKRESET, SDWAIT
        .import PUTASC, NEWLINE
        .import TABLE62, PHYS2LOG, PHYS2PO, SRTRK, SRTAB
        .importzp FSTCLUS, SEEKBLK, LBA32, PORDER, DRIVE

; -- Register -----------------------------------------------------------------
SRADR0   = $C0D0
SRADR1   = $C0D1
SRADR2   = $C0D2
SRDATA   = $C0D3
DKCTL    = $C0D4          ; Bit 7 Schreibschutz, Bit 0 geaendert
DKTSEL   = $C0D5          ; Gruppe von acht Spuren
DKTMASK  = $C0D6          ; welche davon geaendert
SDCMD    = $C0F1
SDLBA    = $C0F2          ; bis $C0F5
SDDATA   = $C0F6
SDPTR    = $C0F7

SECBUF   = $BC00
TRKDAT   = $2000          ; eine Spur der Datei, 16 Sektoren
NBUF2    = $0A00          ; 86 Hilfswerte
SECTMP   = $0C00          ; Sektor beim Entschluesseln
RTABM    = $0E00          ; Diskbyte -> Wert 0..63

TRKBYTES = 6348           ; so lang baut dsk.s jede Spur

; -- Nullseite ----------------------------------------------------------------
SFMT     = $B4            ; Format der eingelegten Datei
STRK     = $B5            ; laufende Spur
SMAX     = $B6            ; hoechste Spur
SBLK     = $B7            ; und $B8 - Block in der Datei
SCNT     = $B9            ; Bloecke dieser Spur
SPTR     = $BA            ; und $BB - Zeiger in den Speicher
NACC     = $BC            ; Schieberegister beim Lesen
NCUR     = $BD            ; aktuelles Byte der Spur
NBITS    = $BE            ; davon uebrig
NCNT     = $BF            ; und $C0 - Bytes bis zum Ende der Spur
BUDGET   = $C1            ; und $C2 - wie viele Bytes noch gelesen werden
FOUND    = $C3            ; und $C4 - welche Sektoren schon gefunden
STMP     = $C5
SSEC     = $C6            ; physischer Sektor
SCHK     = $C7            ; XOR-Kette
SIDX     = $C8

        .segment "SAVE"

; ---------------------------------------------------------------------------
; Merken, was eingelegt wurde, und den Schreibschutz aufheben.
; A = Format: 1 WOZ, 2 DSK, 3 PO.  Bei WOZ: X = hoechste Spurnummer, und
; das Spurverzeichnis steht noch bei $B600 (dort hat WOZINS es abgelegt).
; ---------------------------------------------------------------------------
SAVEMETA:
        PHA
        LDA #$00
        LDY #$E2
        JSR SRTAB
        LDA #'S'
        STA SRDATA
        LDA #'V'
        STA SRDATA
        PLA
        STA SRDATA              ; $7FE02 Format
        LDA FSTCLUS+0
        STA SRDATA
        LDA FSTCLUS+1
        STA SRDATA
        LDA FSTCLUS+2
        STA SRDATA
        LDA FSTCLUS+3
        STA SRDATA
        TXA
        STA SRDATA              ; hoechste Spur
        LDY #0                  ; Name der Datei, elf Zeichen
SM_NM:  LDA NAMEBUF,Y
        STA SRDATA
        INY
        CPY #11
        BNE SM_NM

        ; Bei WOZ die Lage jeder Spur in der Datei, aus dem Spurverzeichnis
        ; bei $B600 - acht Byte je Eintrag. Harmlos bei DSK.
        LDA #$00
        LDY #$E3
        JSR SRTAB
        LDA #<$B600
        STA SPTR
        LDA #>$B600
        STA SPTR+1
        LDX #64
SM_L:   LDY #0
        LDA (SPTR),Y            ; erster Block, niedrig
        STA SRDATA
        INY
        LDA (SPTR),Y            ; hoch
        STA SRDATA
        INY
        LDA (SPTR),Y            ; Anzahl Bloecke
        STA SRDATA
        LDA #0
        STA SRDATA
        CLC
        LDA SPTR
        ADC #8
        STA SPTR
        BCC SM_N
        INC SPTR+1
SM_N:   DEX
        BNE SM_L

; Schreibschutz aus, Merker loeschen - gilt ab jetzt fuer diese Diskette.
KEEPWP: LDA DRVSEL              ; Merker und Schutz gelten je Haelfte
        STA DKTSEL
        LDA #$01
        STA DKCTL
        RTS

; Bit 3 fuer die Registerwahl aus DRIVE
DRVSEL: .byte 0                 ; wird von SETDRV gesetzt

SETDRV: STA DRIVE
        ASL A
        ASL A
        ASL A
        STA DRVSEL
        RTS

; ---------------------------------------------------------------------------
; Zurueckspeichern, falls noetig.  Carry gesetzt = Fehler.
; ---------------------------------------------------------------------------
SAVEDISK:
        LDA #0                  ; beide Haelften nacheinander
        JSR SETDRV
        JSR SAVEONE
        BCS SV_E
        LDA #1
        JSR SETDRV
        JSR SAVEONE
SV_E:   RTS

SAVEONE:
        LDA DRVSEL
        STA DKTSEL
        LDA DKCTL
        AND #$01
        BNE SD_DIRTY
        CLC
        RTS
SD_NOMJ: JMP SD_NOMETA           ; Umweg fuer kurze Spruenge
SD_DIRTY:
        ; Angaben aus dem SRAM holen
        LDA #$00
        LDY #$E2
        JSR SRTAB
        LDA SRDATA
        CMP #'S'
        BNE SD_NOMJ
        LDA SRDATA
        CMP #'V'
        BNE SD_NOMJ
        LDA SRDATA
        STA SFMT
        LDA SRDATA
        STA FSTCLUS+0
        LDA SRDATA
        STA FSTCLUS+1
        LDA SRDATA
        STA FSTCLUS+2
        LDA SRDATA
        STA FSTCLUS+3
        LDA SRDATA
        STA SMAX
        LDA SFMT
        CMP #1
        BEQ SD_OK1
        LDA #34                 ; DSK und PO: immer 35 Spuren
        STA SMAX
SD_OK1:
        LDX #0
SD_M:   LDA MSGSAVE,X
        BEQ SD_M2
        JSR PUTASC
        INX
        BNE SD_M
SD_M2:  JSR NEWLINE

        JSR FATINIT             ; Kennwerte der Karte
        BCC SD_F1
        JMP SD_ERR
SD_F1:  JSR SEEKRESET
        JSR BUILDRT             ; Rueckuebersetzung fuer DSK

        LDA #0
        STA STRK
SD_TRK:
        ; -- Wurde diese Spur beschrieben? ----------------------------------
        LDA STRK
        LSR A
        LSR A
        LSR A
        ORA DRVSEL              ; Bit 3: welche Haelfte
        STA DKTSEL
        LDA STRK
        AND #7
        TAX
        LDA DKTMASK
        AND BITMASK,X
        BEQ SD_NEXT

        LDA SFMT
        CMP #1
        BNE SD_DSK
        JSR SAVEWOZ
        JMP SD_DONE1
SD_DSK: JSR SAVEDSK
SD_DONE1:
        BCC SD_DOT
        JMP SD_ERR
SD_DOT: LDA #'.'
        JSR PUTASC
SD_NEXT:
        INC STRK
        LDA SMAX
        CMP STRK
        BCS SD_TRK

        LDA SFMT                ; bei WOZ die Pruefsumme im Kopf loeschen
        CMP #1
        BNE SD_FIN
        JSR WOZNOCRC
        BCS SD_ERR
SD_FIN: JSR KEEPWP              ; Merker loeschen, weiter beschreibbar
        JSR NEWLINE
        CLC
        RTS

SD_NOMETA:
        JSR KEEPWP              ; nichts bekannt: Merker verwerfen
        CLC
        RTS

SD_ERR: JSR NEWLINE
        LDX #0
SD_E:   LDA MSGSERR,X
        BEQ SD_E2
        JSR PUTASC
        INX
        BNE SD_E
SD_E2:  JSR NEWLINE
        SEC
        RTS

; ---------------------------------------------------------------------------
; Einen Block schreiben: Blocknummer in SBLK, Daten ab (SPTR), 512 Byte
; ---------------------------------------------------------------------------
WRBLOCK:
        LDA SBLK
        STA SEEKBLK
        LDA SBLK+1
        STA SEEKBLK+1
        JSR WOZSEEK             ; zuerst die Lage - das kann die FAT lesen
        BCS WB_ERR              ; und damit den Puffer der Karte benutzen
        LDA SDPTR               ; erst danach den Puffer fuellen
        LDY #0
WB_1:   LDA (SPTR),Y
        STA SDDATA
        INY
        BNE WB_1
        INC SPTR+1
WB_2:   LDA (SPTR),Y
        STA SDDATA
        INY
        BNE WB_2
        INC SPTR+1
        JMP WRLBA

; Den Puffer der Karte schreiben, an die Stelle in LBA32
WRLBA:  LDA LBA32+0
        STA SDLBA+0
        LDA LBA32+1
        STA SDLBA+1
        LDA LBA32+2
        STA SDLBA+2
        LDA LBA32+3
        STA SDLBA+3
        LDA #8                  ; Block schreiben
        STA SDCMD
        JSR SDWAIT
        BCC WL_OK
        LDA #5                  ; wie beim Lesen: langsamer und nochmal
        STA SDCMD
        LDA #8
        STA SDCMD
        JSR SDWAIT
WL_OK:  RTS
WB_ERR: SEC
        RTS

; Einen Block der Datei nach (SPTR) lesen, Blocknummer in SBLK
RDBLOCK:
        LDA SBLK
        STA SEEKBLK
        LDA SBLK+1
        STA SEEKBLK+1
        JSR WOZSEEK
        BCS WB_ERR
        JSR SDSEC
        BCS WB_ERR
        LDY #0
RB_1:   LDA SECBUF,Y
        STA (SPTR),Y
        INY
        BNE RB_1
        INC SPTR+1
RB_2:   LDA SECBUF+256,Y
        STA (SPTR),Y
        INY
        BNE RB_2
        INC SPTR+1
        CLC
        RTS

; ---------------------------------------------------------------------------
; WOZ: Spur STRK Block fuer Block aus dem SRAM in die Datei
; ---------------------------------------------------------------------------
SAVEWOZ:
        LDA STRK                ; Lage der Spur: + $3E300 + Spur * 4
        ASL A
        ASL A
        LDY #$E3
        JSR SRTAB
        LDA SRDATA
        STA SBLK
        LDA SRDATA
        STA SBLK+1
        LDA SRDATA
        STA SCNT
        BEQ SW_OK               ; leere Spur

        LDA STRK                ; SRAM-Adresse der Spur
        JSR SRTRK

SW_BLK: ; 512 Byte ueber den Spurpuffer, NICHT ueber SECBUF: WRBLOCK sucht
        ; erst die Lage des Blocks, und dabei kann WOZSEEK die FAT lesen -
        ; nach SECBUF. Der Block waere dann ueberschrieben, bevor er auf
        ; die Karte geht.
        LDA #<TRKDAT
        STA SPTR
        LDA #>TRKDAT
        STA SPTR+1
        LDY #0
SW_C1:  LDA SRDATA
        STA TRKDAT,Y
        INY
        BNE SW_C1
SW_C2:  LDA SRDATA
        STA TRKDAT+256,Y
        INY
        BNE SW_C2
        JSR WRBLOCK
        BCS SW_ERR
        INC SBLK
        BNE SW_B2
        INC SBLK+1
SW_B2:  DEC SCNT
        BNE SW_BLK
SW_OK:  CLC
        RTS
SW_ERR: SEC
        RTS

; WOZ: Pruefsumme im Kopf auf null - die Datei ist geaendert
WOZNOCRC:
        LDA #0
        STA SBLK
        STA SBLK+1
        LDA #<TRKDAT
        STA SPTR
        LDA #>TRKDAT
        STA SPTR+1
        JSR RDBLOCK
        BCS SW_ERR
        LDA #0
        STA TRKDAT+8
        STA TRKDAT+9
        STA TRKDAT+10
        STA TRKDAT+11
        LDA #<TRKDAT
        STA SPTR
        LDA #>TRKDAT
        STA SPTR+1
        JMP WRBLOCK

; ---------------------------------------------------------------------------
; DSK und PO: Spur STRK aus dem SRAM lesen und die Sektoren in die Datei
; ---------------------------------------------------------------------------
SAVEDSK:
        ; -- Spur aus der Datei holen: Bloecke Spur*8 .. Spur*8+7 ---------
        JSR TRKBLK0
        LDA #<TRKDAT
        STA SPTR
        LDA #>TRKDAT
        STA SPTR+1
        LDA #8
        STA SCNT
SK_R:   JSR RDBLOCK
        BCC SK_R2
        RTS                     ; Carry gesetzt
SK_R2:  INC SBLK
        DEC SCNT
        BNE SK_R

        ; -- Spur im SRAM lesen wie ein Laufwerk --------------------------
        JSR TRKSTART
        LDA #<(TRKBYTES*2+800)  ; gut zwei Umdrehungen, dann aufgeben
        STA BUDGET
        LDA #>(TRKBYTES*2+800)
        STA BUDGET+1
        LDA #0
        STA FOUND
        STA FOUND+1
        JMP SK_FIND
SK_WJ:  JMP SK_WRITE            ; Umweg fuer kurze Spruenge

SK_FIND:
        LDA FOUND               ; alle 16 gefunden?
        AND FOUND+1
        CMP #$FF
        BEQ SK_WJ
        JSR NEXTNIB
        BCS SK_WJ            ; Budget aufgebraucht
SK_F1:  CMP #$D5
        BNE SK_FIND
        JSR NEXTNIB
        BCS SK_WJ
        CMP #$AA
        BNE SK_F1
        JSR NEXTNIB
        BCS SK_WJ
        CMP #$96
        BNE SK_F1

        ; Adressfeld: Volume, Spur, Sektor, Pruefsumme
        JSR NIB44               ; Volume
        BCS SK_WJ
        STA SCHK
        JSR NIB44               ; Spur
        BCS SK_WJ
        CMP STRK
        BNE SK_FIND             ; fremde Spur: uebergehen
        EOR SCHK
        STA SCHK
        JSR NIB44               ; Sektor
        BCS SK_WRITE
        CMP #16
        BCS SK_FIND
        STA SSEC
        EOR SCHK
        STA SCHK
        JSR NIB44               ; Pruefsumme
        BCS SK_WRITE
        CMP SCHK
        BNE SK_FIND

        ; Datenfeld: D5 AA AD, hoechstens 40 Bytes spaeter
        LDA #40
        STA SIDX
SK_D:   DEC SIDX
        BEQ SK_FIND
        JSR NEXTNIB
        BCS SK_WRITE
SK_D1:  CMP #$D5
        BNE SK_D
        JSR NEXTNIB
        BCS SK_WRITE
        CMP #$AA
        BNE SK_D1
        JSR NEXTNIB
        BCS SK_WRITE
        CMP #$AD
        BNE SK_D1

        JSR RDDATA              ; nach SECTMP, Carry gesetzt = verlesen
        BCS SK_FIND

        ; Sektor an seine Stelle in der Spur der Datei
        LDX SSEC
        LDA PORDER
        BNE SK_PO
        LDA PHYS2LOG,X
        JMP SK_PG
SK_PO:  LDA PHYS2PO,X
SK_PG:  CLC
        ADC #>TRKDAT
        STA SPTR+1
        LDA #0
        STA SPTR
        LDY #0
SK_CP:  LDA SECTMP,Y
        STA (SPTR),Y
        INY
        BNE SK_CP
        LDX SSEC                ; als gefunden vermerken
        CPX #8
        BCS SK_HI
        LDA BITMASK,X
        ORA FOUND
        STA FOUND
        JMP SK_FIND
SK_HI:  LDA BITMASK-8,X
        ORA FOUND+1
        STA FOUND+1
        JMP SK_FIND

        ; -- Spur zurueck in die Datei -------------------------------------
SK_WRITE:
        JSR TRKBLK0
        LDA #<TRKDAT
        STA SPTR
        LDA #>TRKDAT
        STA SPTR+1
        LDA #8
        STA SCNT
SK_W:   JSR WRBLOCK
        BCC SK_W2
        RTS
SK_W2:  INC SBLK
        DEC SCNT
        BNE SK_W
        CLC
        RTS

; Erster Block der Spur in der Datei: Spur * 8
TRKBLK0:
        LDA STRK
        ASL A
        ASL A
        ASL A
        STA SBLK
        LDA #0
        ROL A
        STA SBLK+1
        RTS

; SRAM auf den Anfang der Spur, Zaehler fuer den Umlauf
TRKSTART:
        LDA STRK
        JSR SRTRK
        LDA #<TRKBYTES
        STA NCNT
        LDA #>TRKBYTES
        STA NCNT+1
        LDA #0
        STA NACC
        STA NBITS
        RTS

; ---------------------------------------------------------------------------
; Naechstes Diskbyte aus der Spur - wie das Schieberegister des Controllers:
; fuehrende Nullen verwerfen, ab der ersten Eins sammeln, fertig bei Bit 7.
;   A = Diskbyte.  Carry gesetzt = Budget aufgebraucht.
; ---------------------------------------------------------------------------
NEXTNIB:
NN_BIT: DEC NBITS
        BPL NN_HAVE
        ; naechstes Byte der Spur, am Ende wieder von vorn
        LDA BUDGET
        BNE NN_B1
        LDA BUDGET+1
        BEQ NN_OUT
        DEC BUDGET+1
NN_B1:  DEC BUDGET
        LDA NCNT
        BNE NN_C1
        LDA NCNT+1
        BNE NN_C0
        JSR TRKWRAP
        JMP NN_C2
NN_C0:  DEC NCNT+1
NN_C1:  DEC NCNT
NN_C2:  LDA SRDATA
        STA NCUR
        LDA #7
        STA NBITS
NN_HAVE:
        ASL NCUR                ; naechstes Bit ins Carry
        LDA NACC
        BNE NN_SH
        BCC NN_BIT              ; fuehrende Null
NN_SH:  ROL A
        STA NACC
        BPL NN_BIT
        LDX #0                  ; fertig
        STX NACC
        CLC
        RTS
NN_OUT: SEC
        RTS

; Umlauf: zurueck an den Anfang der Spur. Die Spuren von dsk.s sind genau
; TRKBYTES lang, ein Vielfaches von acht Bit - der Faden reisst nicht.
TRKWRAP:
        LDA NACC                ; Schieberegister behalten
        PHA
        LDA NBITS
        PHA
        JSR TRKSTART
        PLA
        STA NBITS
        PLA
        STA NACC
        DEC NCNT                ; das gleich gelesene Byte zaehlt schon
        RTS

; Zwei Diskbytes im 4-und-4-Code. A = Wert, Carry gesetzt = Budget weg.
NIB44:  JSR NEXTNIB
        BCS N4_E
        SEC
        ROL A
        STA STMP
        JSR NEXTNIB
        BCS N4_E
        AND STMP
        CLC
N4_E:   RTS

; ---------------------------------------------------------------------------
; Datenfeld: 343 Diskbytes nach SECTMP entschluesseln
;   Carry gesetzt = Pruefsumme falsch oder Budget weg
;
; Genau wie das Boot-ROM: 86 Hilfswerte von Index 85 abwaerts, 256
; Sechsbitwerte, das letzte Byte muss die XOR-Kette auf null bringen,
; dann sechs und zwei Bit zusammensetzen.
; ---------------------------------------------------------------------------
RDDATA:
        LDA #0
        STA SCHK
        LDA #$55
        STA SIDX
RD_2:   JSR NEXTNIB
        BCS RD_E
        TAX
        LDA RTABM,X
        EOR SCHK
        STA SCHK
        LDX SIDX
        STA NBUF2,X
        DEC SIDX
        BPL RD_2
        LDA #0
        STA SIDX
RD_1:   JSR NEXTNIB
        BCS RD_E
        TAX
        LDA RTABM,X
        EOR SCHK
        STA SCHK
        LDX SIDX
        STA SECTMP,X
        INC SIDX
        BNE RD_1
        JSR NEXTNIB             ; Pruefsumme
        BCS RD_E
        TAX
        LDA RTABM,X
        EOR SCHK
        BNE RD_E                ; muss null ergeben

        LDY #0                  ; zusammensetzen
RD_P1:  LDX #$56
RD_P2:  DEX
        BMI RD_P1
        LDA SECTMP,Y
        LSR NBUF2,X
        ROL A
        LSR NBUF2,X
        ROL A
        STA SECTMP,Y
        INY
        BNE RD_P2
        CLC
        RTS
RD_E:   SEC
        RTS

; Rueckuebersetzung aufbauen: fuer jedes gueltige Diskbyte sein Wert.
; Ungueltige Diskbytes bekommen $FF - die Pruefsumme verwirft den Sektor.
BUILDRT:
        LDX #0
        LDA #$FF
BR_F:   STA RTABM,X
        INX
        BNE BR_F
BR_T:   LDA TABLE62,X
        TAY
        TXA
        STA RTABM,Y
        INX
        CPX #64
        BNE BR_T
        RTS

; ---------------------------------------------------------------------------
; Eine Haelfte ohne gueltige Angaben als leeres Laufwerk kennzeichnen:
; alle Viertelspuren auf "nichts aufgezeichnet". Sonst laese das Laufwerk
; nach dem Einschalten zufaelligen Inhalt des SRAM als Diskette.
; ---------------------------------------------------------------------------
INITEMPTY:
        LDA #$00
        LDY #$E2
        JSR SRTAB
        LDA SRDATA
        CMP #'S'
        BNE IE_CLR
        LDA SRDATA
        CMP #'V'
        BEQ IE_OK
IE_CLR: LDA #$00
        LDY #$E0
        JSR SRTAB
        LDX #160
        LDA #$FF
IE_L:   STA SRDATA
        DEX
        BNE IE_L
        LDA #$00                ; und die Angaben ungueltig lassen
        LDY #$E2
        JSR SRTAB
        LDA #0
        STA SRDATA
IE_OK:  RTS

NAMEBUF: .res 11, $20          ; Name der eingelegten Datei, fuer die Anzeige

BITMASK: .byte $01,$02,$04,$08,$10,$20,$40,$80

MSGSAVE: .byte "DISKETTE WIRD GESPEICHERT", 0
MSGSERR: .byte "SPEICHERN FEHLGESCHLAGEN", 0
