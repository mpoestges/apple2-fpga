; ---------------------------------------------------------------------------
; fat32.s - FAT32 von der SD-Karte lesen
;
; Zwei Monitorbefehle kommen dazu:
;
;   C           Katalog des Wurzelverzeichnisses anzeigen
;   ziel<nr F   Datei Nummer nr nach ziel laden
;
; Die Nummer stammt aus der Katalogausgabe. Dateinamen einzutippen waere
; im Monitor umstaendlich - er kennt nur Hexzahlen.
;
; WIE FAT32 AUFGEBAUT IST
;
; Ganz vorn auf der Karte steht die Partitionstabelle. Sie sagt, ab
; welchem Sektor die Partition beginnt. Dort liegt der Bootsektor mit den
; Kennwerten:
;
;   $0B  Bytes je Sektor        immer 512
;   $0D  Sektoren je Cluster    eine Zweierpotenz
;   $0E  reservierte Sektoren   davor liegt nichts Nutzbares
;   $10  Anzahl der FAT-Kopien  fast immer zwei
;   $24  Groesse einer FAT      in Sektoren
;   $2C  Cluster des Wurzelverzeichnisses
;
; Daraus ergibt sich, wo was liegt:
;
;   erste FAT   = Partitionsanfang + reservierte Sektoren
;   erste Daten = erste FAT + Anzahl Kopien * Groesse
;   Cluster N   = erste Daten + (N-2) * Sektoren je Cluster
;
; Die Zaehlung der Cluster beginnt bei zwei; die Nummern null und eins
; sind in der FAT fuer Kennzeichnungen belegt.
;
; Eine Datei besteht aus einer Kette von Clustern. In der FAT steht zu
; jedem Cluster, welcher als naechstes kommt - ein Wert ab $0FFFFFF8
; bedeutet Ende.
; ---------------------------------------------------------------------------

; -- Nullseite ---------------------------------------------------------------
LBA32    = $50            ; und $51..$53 - Blocknummer fuer den Zugriff
PSTART   = $54            ; und $55..$57 - erster Sektor der Partition
FSTART   = $58            ; und $59..$5B - erster Sektor der FAT
DSTART   = $5C            ; und $5D..$5F - erster Sektor der Daten
CLUS     = $60            ; und $61..$63 - laufender Cluster
TMP32    = $64            ; und $65..$67 - Rechenhilfe
SPC      = $68            ; Sektoren je Cluster
SPCLOG   = $69            ; dessen Zweierlogarithmus
DIRIDX   = $6A            ; laufende Nummer im Verzeichnis
WANTIDX  = $6B            ; gesuchte Nummer
DSTPTR   = $6C            ; und $6D - Ziel im Speicher
SECCNT   = $6E            ; Sektor innerhalb des Clusters
FATOK    = $6F            ; Kennwerte bereits gelesen?
ENTOFF   = $70            ; Nummer des Eintrags im Sektor, 0..15
NAMEI    = $72            ; Zeichenzaehler beim Ausgeben des Namens
SAVPTR   = $73            ; und $74 - Zielzeiger ueber NEXTCLUS retten
FSTCLUS  = $75            ; und $76..$78 - erster Cluster der offenen Datei
SEEKBLK  = $79            ; und $7A - gesuchter Block innerhalb der Datei
SEEKN    = $7B            ; und $7C - Rest beim Durchlaufen der Kette
ROOTCLUS = $89            ; und $8A..$8C - Cluster des Wurzelverzeichnisses
CACHECLUS = $91           ; und $92..$94 - zuletzt erreichter Cluster der Datei
CACHEBLK = $95            ; und $96 - Block, an dem dieser Cluster beginnt
CATWOZ   = $9B            ; ungleich null: Katalog zeigt nur WOZ, DSK und PO
CATLIST  = $9D            ; ungleich null: Eintraege in eine Liste schreiben,
                          ; statt sie auszugeben
LISTP    = $9E            ; und $9F - Schreibzeiger in diese Liste

        .exportzp FSTCLUS, SEEKBLK, CLUS, LBA32, DSTPTR, SPC, CATWOZ, FATOK
        .exportzp CATLIST, LISTP
DIRSEC   = $71            ; Sektorzaehler im Verzeichnis

SECBUF   = $BC00          ; Sektorpuffer, ausserhalb des Arbeitsbereichs

        .export FATCAT, FATLOAD, FINDENT, WOZSEEK, SDSEC, SDANY
        .export CLUS2LBA, NEXTCLUS, INCLBA, SEEKRESET, FATINIT, SDSRAM
        .import PUTASC, PRBYTE, NEWLINE, SDWAIT
        .importzp A4

; -- SD-Karte ----------------------------------------------------------------
SDSTAT   = $C0F0
SDCMD    = $C0F1
SDLBA    = $C0F2
SDDATA   = $C0F6
SDPTR    = $C0F7
SRDATA   = $C0D3          ; SRAM: Daten, Adresse rueckt von selbst weiter

        .segment "FAT"

; ---------------------------------------------------------------------------
; Kennwerte einlesen
;
; Wird von beiden Befehlen aufgerufen und merkt sich, dass es erledigt
; ist - so kostet der zweite Aufruf nichts.
;   Carry gesetzt = Fehler
; ---------------------------------------------------------------------------
FATINIT:
        LDA FATOK
        BEQ FI_GO
        CLC                     ; schon erledigt
        RTS
FI_GO:

        ; -- Partitionstabelle --------------------------------------------
        LDA #0
        STA LBA32
        STA LBA32+1
        STA LBA32+2
        STA LBA32+3
        JSR SDSEC
        BCS FI_ERR

        LDX #0
FI_P:   LDA SECBUF+$1C6,X       ; erster Eintrag, Startsektor
        STA PSTART,X
        INX
        CPX #4
        BNE FI_P

        ; -- Bootsektor ----------------------------------------------------
        LDX #0
FI_B:   LDA PSTART,X
        STA LBA32,X
        INX
        CPX #4
        BNE FI_B
        JSR SDSEC
        BCS FI_ERR

        ; Sektoren je Cluster und deren Zweierlogarithmus
        LDA SECBUF+$0D
        STA SPC
        LDX #0
FI_L:   LSR A
        BEQ FI_L2
        INX
        BNE FI_L
FI_L2:  STX SPCLOG

        ; erste FAT = Partitionsanfang + reservierte Sektoren
        LDX #0
FI_F:   LDA PSTART,X
        STA FSTART,X
        INX
        CPX #4
        BNE FI_F
        LDA SECBUF+$0E
        STA TMP32
        LDA SECBUF+$0F
        STA TMP32+1
        LDA #0
        STA TMP32+2
        STA TMP32+3
        JSR ADDF

        ; erste Daten = erste FAT + Kopien * Groesse
        LDX #0
FI_D:   LDA FSTART,X
        STA DSTART,X
        INX
        CPX #4
        BNE FI_D
        LDX #0
FI_S:   LDA SECBUF+$24,X
        STA TMP32,X
        INX
        CPX #4
        BNE FI_S
        LDX SECBUF+$10          ; so oft addieren, wie es Kopien gibt
FI_A:   JSR ADDD
        DEX
        BNE FI_A

        ; Wurzelcluster merken - in einer eigenen Stelle, nicht in CLUS.
        ; CLUS ist die Laufvariable beim Durchlaufen von Ketten und steht
        ; nach jedem Dateizugriff woanders. Wer von dort aus das
        ; Verzeichnis sucht, landet mitten in den Daten.
        LDX #0
FI_R:   LDA SECBUF+$2C,X
        STA ROOTCLUS,X
        INX
        CPX #4
        BNE FI_R

        LDA #1
        STA FATOK
FI_DONE:
        CLC
        RTS
FI_ERR:
        SEC
        RTS

; ---------------------------------------------------------------------------
; Laufvariable auf das Wurzelverzeichnis stellen
; ---------------------------------------------------------------------------
ROOTSET:
        LDX #0
RS_L:   LDA ROOTCLUS,X
        STA CLUS,X
        INX
        CPX #4
        BNE RS_L
        RTS

; ---------------------------------------------------------------------------
; Vierbyte-Addition
;
; Ohne Schleife, weil CPX das Uebertragsbit veraendert und die Kette
; damit reissen wuerde.
; ---------------------------------------------------------------------------
ADDF:   CLC
        LDA FSTART+0
        ADC TMP32+0
        STA FSTART+0
        LDA FSTART+1
        ADC TMP32+1
        STA FSTART+1
        LDA FSTART+2
        ADC TMP32+2
        STA FSTART+2
        LDA FSTART+3
        ADC TMP32+3
        STA FSTART+3
        RTS

ADDD:   CLC
        LDA DSTART+0
        ADC TMP32+0
        STA DSTART+0
        LDA DSTART+1
        ADC TMP32+1
        STA DSTART+1
        LDA DSTART+2
        ADC TMP32+2
        STA DSTART+2
        LDA DSTART+3
        ADC TMP32+3
        STA DSTART+3
        RTS

; ---------------------------------------------------------------------------
; LBA32 auf den ersten Sektor des Clusters in CLUS setzen
;
;   LBA32 = DSTART + (CLUS - 2) * SPC
;
; Die Vervielfachung geschieht durch Schieben, weil die Zahl der Sektoren
; je Cluster immer eine Zweierpotenz ist.
; ---------------------------------------------------------------------------
CLUS2LBA:
        SEC                     ; TMP32 = CLUS - 2
        LDA CLUS+0
        SBC #2
        STA TMP32+0
        LDA CLUS+1
        SBC #0
        STA TMP32+1
        LDA CLUS+2
        SBC #0
        STA TMP32+2
        LDA CLUS+3
        SBC #0
        STA TMP32+3

        LDX SPCLOG              ; mit der Clustergroesse vervielfachen
        BEQ C2L_ADD
C2L_SH: ASL TMP32+0
        ROL TMP32+1
        ROL TMP32+2
        ROL TMP32+3
        DEX
        BNE C2L_SH

C2L_ADD:
        CLC
        LDA DSTART+0
        ADC TMP32+0
        STA LBA32+0
        LDA DSTART+1
        ADC TMP32+1
        STA LBA32+1
        LDA DSTART+2
        ADC TMP32+2
        STA LBA32+2
        LDA DSTART+3
        ADC TMP32+3
        STA LBA32+3
        RTS

; ---------------------------------------------------------------------------
; LBA32 um eins erhoehen
; ---------------------------------------------------------------------------
INCLBA:
        INC LBA32+0
        BNE IL_E
        INC LBA32+1
        BNE IL_E
        INC LBA32+2
        BNE IL_E
        INC LBA32+3
IL_E:   RTS

; ---------------------------------------------------------------------------
; Naechsten Cluster der Kette holen
;
; In der FAT belegt jeder Cluster vier Bytes. Der gesuchte Eintrag liegt
; also im Sektor  erste FAT + Cluster/128  an der Stelle
; (Cluster mod 128) * 4.
;
;   Carry gesetzt = Kette zu Ende
; ---------------------------------------------------------------------------
NEXTCLUS:
        ; TMP32 = CLUS / 128, also siebenmal schieben
        LDA CLUS+0
        STA TMP32+0
        LDA CLUS+1
        STA TMP32+1
        LDA CLUS+2
        STA TMP32+2
        LDA CLUS+3
        STA TMP32+3
        LDX #7
NC_SH:  LSR TMP32+3
        ROR TMP32+2
        ROR TMP32+1
        ROR TMP32+0
        DEX
        BNE NC_SH

        CLC                     ; LBA32 = FSTART + das
        LDA FSTART+0
        ADC TMP32+0
        STA LBA32+0
        LDA FSTART+1
        ADC TMP32+1
        STA LBA32+1
        LDA FSTART+2
        ADC TMP32+2
        STA LBA32+2
        LDA FSTART+3
        ADC TMP32+3
        STA LBA32+3

        JSR SDSEC
        BCS NC_END

        ; Stelle im Sektor: (Cluster mod 128) * 4
        LDA CLUS+0
        AND #$7F
        ASL A                   ; mal zwei
        STA TMP32+0
        LDA #0
        ROL A
        STA TMP32+1
        ASL TMP32+0             ; noch einmal, macht vier
        ROL TMP32+1

        ; Zeiger in den Puffer aufbauen
        CLC
        LDA TMP32+0
        ADC #<SECBUF
        STA DSTPTR
        LDA TMP32+1
        ADC #>SECBUF
        STA DSTPTR+1

        LDY #0
        LDA (DSTPTR),Y
        STA CLUS+0
        INY
        LDA (DSTPTR),Y
        STA CLUS+1
        INY
        LDA (DSTPTR),Y
        STA CLUS+2
        INY
        LDA (DSTPTR),Y
        AND #$0F                ; die oberen vier Bit gehoeren nicht dazu
        STA CLUS+3

        ; Ende der Kette? Alles ab $0FFFFFF8 zaehlt als Schluss.
        LDA CLUS+3
        CMP #$0F
        BNE NC_OK
        LDA CLUS+2
        CMP #$FF
        BNE NC_OK
        LDA CLUS+1
        CMP #$FF
        BNE NC_OK
        LDA CLUS+0
        CMP #$F8
        BCC NC_OK
NC_END: SEC
        RTS
NC_OK:  CLC
        RTS

; ---------------------------------------------------------------------------
; Einen Sektor in den Puffer lesen
;   Carry gesetzt = Fehler
; ---------------------------------------------------------------------------
SDSEC:
        LDA #<SECBUF
        STA DSTPTR
        LDA #>SECBUF
        STA DSTPTR+1
        ; faellt durch

; ---------------------------------------------------------------------------
; Einen Sektor nach (DSTPTR) lesen. DSTPTR steht danach zwei Seiten weiter.
; ---------------------------------------------------------------------------
SDANY:
        LDA SDSTAT
        AND #$01
        BNE SDA_GO
        LDA #1                  ; Karte noch nicht angemeldet
        STA SDCMD
        JSR SDWAIT
        BCS SDA_ERR
        ; Die Anmeldung verlangt einen langsamen Takt, danach darf die
        ; Karte schnell. 3,58 statt 0,31 MHz - ein Block braucht dann
        ; gut eine statt dreizehn Millisekunden.
        LDA #4
        STA SDCMD
SDA_GO:
        LDX #0
SDA_L:  LDA LBA32,X
        STA SDLBA,X
        INX
        CPX #4
        BNE SDA_L

        LDA #2
        STA SDCMD
        JSR SDWAIT
        BCC SDA_RD
        ; Fehler beim schnellen Takt: zurueck auf langsam und einmal
        ; wiederholen. Lange Leitungen zur Karte vertragen die hohe
        ; Frequenz nicht immer; dann laeuft alles weiter, nur langsamer.
        LDA #5
        STA SDCMD
        LDA #2
        STA SDCMD
        JSR SDWAIT
        BCS SDA_ERR
SDA_RD:
        LDA SDPTR               ; Zeiger auf den Pufferanfang
        LDY #0
SDA_P1: LDA SDDATA
        STA (DSTPTR),Y
        INY
        BNE SDA_P1
        INC DSTPTR+1
SDA_P2: LDA SDDATA
        STA (DSTPTR),Y
        INY
        BNE SDA_P2
        INC DSTPTR+1
        CLC
        RTS
SDA_ERR:
        SEC
        RTS

; ---------------------------------------------------------------------------
; Einen Sektor unmittelbar in den SRAM lesen
;
; Beim Einlegen wanderte bisher jedes Byte zweimal: von der Karte in den
; Sektorpuffer, dann von dort in den SRAM. Das kostet mehr Zeit als die
; Uebertragung selbst. Hier geht es in einem Zug - die Adresse im SRAM
; rueckt beim Schreiben von allein weiter.
; ---------------------------------------------------------------------------
SDSRAM:
        LDA SDSTAT
        AND #$01
        BNE SDS_GO
        LDA #1
        STA SDCMD
        JSR SDWAIT
        BCS SDA_ERR
        LDA #4                  ; nach der Anmeldung schneller Takt
        STA SDCMD
SDS_GO:
        LDX #0
SDS_L:  LDA LBA32,X
        STA SDLBA,X
        INX
        CPX #4
        BNE SDS_L
        LDA #2
        STA SDCMD
        JSR SDWAIT
        BCC SDS_RD
        LDA #5                  ; langsamer und einmal wiederholen
        STA SDCMD
        LDA #2
        STA SDCMD
        JSR SDWAIT
        BCS SDA_ERR
SDS_RD:
        LDA SDPTR
        LDY #0
SDS_C1: LDA SDDATA
        STA SRDATA
        INY
        BNE SDS_C1
SDS_C2: LDA SDDATA
        STA SRDATA
        INY
        BNE SDS_C2
        CLC
        RTS

; ---------------------------------------------------------------------------
; Katalog anzeigen
;
; Je Eintrag eine Zeile: laufende Nummer, Name, Groesse. Langnamen-
; Eintraege werden uebersprungen - sie tragen das Attribut $0F und
; enthalten nur Bruchstuecke des langen Namens.
; ---------------------------------------------------------------------------
FATCAT:
        JSR FATINIT
        BCS FC_ERR
        JSR ROOTSET

        LDA #0
        STA DIRIDX

FC_CLUS:
        JSR CLUS2LBA
        LDA SPC
        STA DIRSEC

FC_SEC:
        JSR SDSEC
        BCS FC_ERR
        LDA #0
        STA ENTOFF

FC_ENT:
        JSR ENTPTR
        LDY #0
        LDA (DSTPTR),Y
        BEQ FC_FIN              ; Null: Verzeichnis zu Ende
        CMP #$E5                ; geloescht
        BEQ FC_NEXT
        LDY #$0B
        LDA (DSTPTR),Y
        PHA
        AND #$0F
        CMP #$0F                ; Langnamen-Bruchstueck
        BEQ FC_SKIP
        PLA
        PHA
        AND #$08                ; Datentraegername, keine Datei
        BNE FC_SKIP
        PLA
        JMP FC_TAKE
FC_SKIP:
        PLA
        JMP FC_NEXT
FC_TAKE:

        JSR SHOWENT
        INC DIRIDX

FC_NEXT:
        INC ENTOFF
        LDA ENTOFF
        CMP #16                 ; sechzehn Eintraege je Sektor
        BNE FC_ENT              ; solange noch im Sektor

        JSR INCLBA
        DEC DIRSEC
        BNE FC_SEC

        JSR NEXTCLUS
        BCC FC_CLUS

FC_FIN: CLC
        RTS
FC_ERR: SEC
        RTS

; Zeiger auf den Eintrag: SECBUF + ENTOFF * 32
;
; Ein Sektor fasst sechzehn Eintraege zu je 32 Byte. Der Versatz reicht
; damit bis 480 und braucht zwei Bytes - mit einem allein kaeme man nur
; bis zum achten Eintrag.
ENTPTR:
        LDA ENTOFF
        STA DSTPTR
        LDA #0
        STA DSTPTR+1
        LDX #5
EP_S:   ASL DSTPTR
        ROL DSTPTR+1
        DEX
        BNE EP_S
        CLC
        LDA DSTPTR
        ADC #<SECBUF
        STA DSTPTR
        LDA DSTPTR+1
        ADC #>SECBUF
        STA DSTPTR+1
        RTS

; ---------------------------------------------------------------------------
; Eine Zeile des Katalogs ausgeben
; ---------------------------------------------------------------------------
SHOWENT:
        ; -- Nur WOZ-Dateien, wenn das Menue es verlangt -------------------
        ; Verzeichnisse, fremde Dateien und die Begleitdateien von macOS
        ; ("._NAME", kurz "_NAME~1") werden uebergangen. Gezaehlt werden
        ; sie trotzdem - die Nummern bleiben die, die das Einlegen erwartet.
        LDA CATWOZ
        BEQ SE_ALL
        LDY #$0B
        LDA (DSTPTR),Y
        AND #$10
        BNE SE_SKIP             ; Verzeichnis
        LDY #0
        LDA (DSTPTR),Y
        CMP #'_'
        BEQ SE_SKIP             ; Begleitdatei von macOS
        LDY #8                  ; WOZ?
        LDA (DSTPTR),Y
        CMP #'W'
        BNE SE_DSK
        INY
        LDA (DSTPTR),Y
        CMP #'O'
        BNE SE_SKIP
        INY
        LDA (DSTPTR),Y
        CMP #'Z'
        BEQ SE_ALL
SE_SKIP:
        RTS
SE_DSK: CMP #'P'                ; oder PO?
        BEQ SE_PO
        CMP #'D'                ; oder DSK?
        BNE SE_SKIP
        INY
        LDA (DSTPTR),Y
        CMP #'S'
        BNE SE_SKIP
        INY
        LDA (DSTPTR),Y
        CMP #'K'
        BNE SE_SKIP
        JMP SE_ALL
SE_PO:  INY
        LDA (DSTPTR),Y
        CMP #'O'
        BNE SE_SKIP2
        INY
        LDA (DSTPTR),Y
        CMP #' '
        BEQ SE_ALL
SE_SKIP2:
        RTS

SE_ALL:
        ; -- In die Liste statt auf den Bildschirm? -------------------------
        ; Je Eintrag zwoelf Byte: elf Zeichen Name, dann seine Nummer. Das
        ; Menue blaettert darin und legt daraufhin ein.
        LDA CATLIST
        BEQ SE_PRINT
        LDA LISTP+1
        CMP #$18                ; die Liste endet bei $1800
        BCS SE_FULL
        LDY #0
SE_L1:  LDA (DSTPTR),Y
        STA (LISTP),Y
        INY
        CPY #11
        BNE SE_L1
        LDA DIRIDX
        STA (LISTP),Y           ; Y ist 11
        CLC
        LDA LISTP
        ADC #12
        STA LISTP
        BCC SE_FULL
        INC LISTP+1
SE_FULL:
        RTS

SE_PRINT:
        JSR NEWLINE
        LDA DIRIDX
        JSR PRBYTE
        ; Verzeichnisse mit D kennzeichnen - sie lassen sich nicht laden.
        LDY #$0B
        LDA (DSTPTR),Y
        AND #$10
        BEQ SE_FILE
        LDA #'D'
        BNE SE_MARK
SE_FILE:
        LDA #' '
SE_MARK:
        JSR PUTASC

        ; Der Zaehler steht in der Nullseite: PUTASC braucht das
        ; Y-Register selbst und wuerde es bei jedem Zeichen ueberschreiben.
        LDA #0
        STA NAMEI
SE_N:   LDY NAMEI
        LDA (DSTPTR),Y
        JSR PUTASC
        INC NAMEI
        LDA NAMEI
        CMP #8
        BNE SE_N
        LDA #'.'
        JSR PUTASC
SE_X:   LDY NAMEI
        LDA (DSTPTR),Y
        JSR PUTASC
        INC NAMEI
        LDA NAMEI
        CMP #11
        BNE SE_X

        LDA CATWOZ              ; im Menue ohne Groesse
        BEQ SE_SZ
        RTS
SE_SZ:  LDA #' '
        JSR PUTASC
        LDY #$1F                ; Groesse, hoechstwertiges Byte zuerst
        LDA (DSTPTR),Y
        JSR PRBYTE
        LDY #$1E
        LDA (DSTPTR),Y
        JSR PRBYTE
        LDY #$1D
        LDA (DSTPTR),Y
        JSR PRBYTE
        LDY #$1C
        LDA (DSTPTR),Y
        JMP PRBYTE

; ---------------------------------------------------------------------------
; Datei laden
;
; Erwartet die laufende Nummer in WANTIDX und das Ziel in DSTPTR.
; Geladen wird die ganze Kette, aufgerundet auf volle Sektoren.
; ---------------------------------------------------------------------------
; ---------------------------------------------------------------------------
; Eintrag mit der Nummer in WANTIDX suchen
;
; Danach zeigt DSTPTR auf den Eintrag im Sektorpuffer.
;   Carry gesetzt = nicht gefunden
;
; Katalog und Laden benutzen dieselbe Routine. Zwei getrennte Schleifen
; mit gleicher Auswahl gingen schon einmal auseinander - dann zeigte der
; Katalog etwas anderes an, als geladen wurde.
; ---------------------------------------------------------------------------
FINDENT:
        JSR FATINIT
        BCS FL_ERR
        JSR ROOTSET

        LDA #0
        STA DIRIDX

FL_CLUS:
        JSR CLUS2LBA
        LDA SPC
        STA DIRSEC
FL_SEC:
        JSR SDSEC
        BCS FL_ERR
        LDA #0
        STA ENTOFF
FL_ENT:
        JSR ENTPTR
        LDY #0
        LDA (DSTPTR),Y
        BEQ FL_NF               ; Verzeichnis zu Ende, nicht gefunden
        CMP #$E5
        BEQ FL_NEXT

        ; Dieselbe Auswahl wie im Katalog.
        LDY #$0B
        LDA (DSTPTR),Y
        PHA
        AND #$0F
        CMP #$0F                ; Langnamen-Bruchstueck
        BEQ FL_SKIP
        PLA
        PHA
        AND #$08                ; Datentraegername, keine Datei
        BNE FL_SKIP
        PLA
        JMP FL_TAKE
FL_SKIP:
        PLA
        JMP FL_NEXT
FL_TAKE:
        LDA DIRIDX
        CMP WANTIDX
        BEQ FL_HIT
        INC DIRIDX

FL_NEXT:
        INC ENTOFF
        LDA ENTOFF
        CMP #16                 ; sechzehn Eintraege je Sektor
        BNE FL_ENT

        JSR INCLBA
        DEC DIRSEC
        BNE FL_SEC

        JSR NEXTCLUS
        BCC FL_CLUS
FL_NF:  SEC
        RTS
FL_FULL:
FL_ERR2:
FL_ERR: SEC
        RTS
FL_HIT: CLC
        RTS

; ---------------------------------------------------------------------------
; Ersten Cluster des gefundenen Eintrags holen
;
; Die Nummer steht geteilt im Eintrag: die oberen zwei Bytes bei $14, die
; unteren bei $1A. Das stammt noch aus der Zeit, als FAT16 dort andere
; Angaben hatte.
; ---------------------------------------------------------------------------
ENTCLUS:
        LDY #$1A
        LDA (DSTPTR),Y
        STA CLUS+0
        INY
        LDA (DSTPTR),Y
        STA CLUS+1
        LDY #$14
        LDA (DSTPTR),Y
        STA CLUS+2
        INY
        LDA (DSTPTR),Y
        STA CLUS+3
        RTS

; ---------------------------------------------------------------------------
; Datei laden
; ---------------------------------------------------------------------------
FATLOAD:
        JSR FINDENT
        BCS FL_ERR

        LDY #$0B                ; Verzeichnisse lassen sich nicht laden
        LDA (DSTPTR),Y
        AND #$10
        BNE FL_ERR2

        JSR ENTCLUS

        ; Cluster null gibt es nicht - ein solcher Eintrag ist leer.
        ; Ohne diese Pruefung wuerde die Rechnung mit minus zwei einen
        ; wilden Sektor ansteuern.
        LDA CLUS+0
        ORA CLUS+1
        ORA CLUS+2
        ORA CLUS+3
        BEQ FL_ERR2

        ; Ziel wiederherstellen - ENTPTR hat DSTPTR benutzt
        LDA A4
        STA DSTPTR
        LDA A4+1
        STA DSTPTR+1

FL_LOAD:
        JSR CLUS2LBA
        LDA SPC
        STA SECCNT
FL_LSEC:
        ; Vor jedem Sektor pruefen, ob noch Platz ist. Eine Kette, die
        ; nicht endet, wuerde sonst den ganzen Speicher ueberschreiben -
        ; erst den Bildschirm, dann die Soft Switches und zuletzt die
        ; Register der SD-Karte selbst.
        LDA DSTPTR+1
        CMP #>SECBUF
        BCS FL_FULL

        JSR SDANY               ; liest nach (DSTPTR) und ruecket weiter
        BCS FL_ERR
        JSR INCLBA
        DEC SECCNT
        BNE FL_LSEC

        ; NEXTCLUS liest einen FAT-Sektor und setzt dabei DSTPTR auf den
        ; Sektorpuffer. Der Zielzeiger muss deshalb ueber den Aufruf
        ; gerettet werden - sonst schreibt der naechste Cluster in den
        ; Puffer statt in den Speicher.
        LDA DSTPTR
        STA SAVPTR
        LDA DSTPTR+1
        STA SAVPTR+1
        JSR NEXTCLUS
        PHP                     ; das Uebertragsbit traegt das Ergebnis
        LDA SAVPTR
        STA DSTPTR
        LDA SAVPTR+1
        STA DSTPTR+1
        PLP
        BCC FL_LOAD
        CLC
        RTS

; ---------------------------------------------------------------------------
; Auf einen Block innerhalb der offenen Datei springen
;
; Eine WOZ-Datei ist mehrere hundert Kilobyte gross und passt nicht in den
; Speicher der Maschine. Sie wird deshalb nicht geladen, sondern
; blockweise gelesen - und dafuer braucht es wahlfreien Zugriff.
;
; Die Kette wird jedes Mal von vorn durchlaufen. Das ist langsam, faellt
; aber nicht ins Gewicht: eine Spur wird einmal geholt und dann benutzt.
;
; Erwartet: FSTCLUS = erster Cluster, SEEKBLK = Blocknummer in der Datei
; Liefert:  LBA32 = Blocknummer auf der Karte
;   Carry gesetzt = ueber das Dateiende hinaus
; ---------------------------------------------------------------------------
WOZSEEK:
        ; -- Kann vom zuletzt erreichten Cluster aus weitergezaehlt werden?
        ;
        ; Die Kette von vorn zu durchlaufen kostet je Cluster einen Zugriff
        ; auf die FAT. Beim Laden einer ganzen Diskette - rund 450 Bloecke
        ; der Reihe nach - wuerde das eine halbe Minute dauern. Deshalb
        ; wird der zuletzt erreichte Cluster gemerkt, und wer weiter hinten
        ; will, zaehlt von dort aus weiter.
        LDA SEEKBLK+1
        CMP CACHEBLK+1
        BCC WS_START            ; gesucht liegt vor dem gemerkten Cluster
        BNE WS_CACHE
        LDA SEEKBLK
        CMP CACHEBLK
        BCC WS_START

WS_CACHE:
        LDX #0
WS_CC:  LDA CACHECLUS,X
        STA CLUS,X
        INX
        CPX #4
        BNE WS_CC
        SEC
        LDA SEEKBLK
        SBC CACHEBLK
        STA SEEKN
        LDA SEEKBLK+1
        SBC CACHEBLK+1
        STA SEEKN+1
        JMP WS_LOOP

WS_START:
        LDX #0
WS_C:   LDA FSTCLUS,X
        STA CLUS,X
        INX
        CPX #4
        BNE WS_C
        LDA #0
        STA CACHEBLK
        STA CACHEBLK+1
        LDA SEEKBLK
        STA SEEKN
        LDA SEEKBLK+1
        STA SEEKN+1

WS_LOOP:
        LDA SEEKN+1             ; ab 256 liegt es sicher weiter hinten
        BNE WS_SUB
        LDA SEEKN
        CMP SPC
        BCC WS_DONE

WS_SUB: SEC
        LDA SEEKN
        SBC SPC
        STA SEEKN
        LDA SEEKN+1
        SBC #0
        STA SEEKN+1
        CLC                     ; der naechste Cluster beginnt SPC weiter
        LDA CACHEBLK
        ADC SPC
        STA CACHEBLK
        LDA CACHEBLK+1
        ADC #0
        STA CACHEBLK+1
        JSR NEXTCLUS
        BCS WS_ERR
        JMP WS_LOOP

WS_DONE:
        LDX #0                  ; erreichten Cluster merken
WS_SV:  LDA CLUS,X
        STA CACHECLUS,X
        INX
        CPX #4
        BNE WS_SV

        JSR CLUS2LBA
        CLC                     ; der Rest ist der Sektor im Cluster
        LDA LBA32
        ADC SEEKN
        STA LBA32
        LDA LBA32+1
        ADC #0
        STA LBA32+1
        LDA LBA32+2
        ADC #0
        STA LBA32+2
        LDA LBA32+3
        ADC #0
        STA LBA32+3
        CLC
        RTS
WS_ERR: SEC
        RTS

; ---------------------------------------------------------------------------
; Das Gemerkte verwerfen
;
; Beim Oeffnen einer neuen Datei aufzurufen. Der Wert $FFFF liegt hinter
; jedem moeglichen Block, also beginnt der naechste Zugriff von vorn.
; ---------------------------------------------------------------------------
SEEKRESET:
        LDA #$FF
        STA CACHEBLK
        STA CACHEBLK+1
        RTS
