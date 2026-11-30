; ---------------------------------------------------------------------------
; hd.s - Festplatte einlegen
;
; Beim Original war nichts einzulegen: Eine ProFile war festgeschraubt, und
; die Karte wusste beim Einschalten, wo ihr Volume liegt. Genauso hier - das
; Menue sucht beim Start eine Datei mit festem Namen und traegt ihren ersten
; Sektor in die Register der Karte ein. Danach ist die Platte einfach da.
;
; ZUSAMMENHAENGEND MUSS SIE SEIN
;
; Die Karte rechnet Basis plus Blocknummer. Liegt die Datei auf der
; SD-Karte in Stuecken, zeigt diese Rechnung mitten hinein in fremde Daten -
; und beim Schreiben wuerde sie diese ueberschreiben. Deshalb wird die
; Kette einmal ganz durchgegangen; bricht sie, wird NICHTS eingetragen.
;
; Das dauert einen Augenblick, einmal beim Start. Bei einer frisch
; beschriebenen Karte liegt die Datei am Stueck.
; ---------------------------------------------------------------------------

HDBASE   = $C0D8          ; erster Sektor des Volumes, vier Byte

        .segment "HD"

        .export HDMOUNT
        .import FINDENT, CLUS2LBA, NEXTCLUS
        .importzp DSTPTR, CLUS, LBA32

; Dieselben Platze wie im Menue - feste Adressen, keine Ausfuhr noetig
LISTBUF  = $1000
NENT     = $D2
WANTIDX  = $6B

; Zeiger in der Nullseite - indirekt adressieren kann der 6502 nur dort.
; EPTR gehoert dem Menue und ist beim Aufbau der Liste frei.
EPTR     = $D4            ; Zeiger des Menues, beim Listenaufbau frei
HDPTR    = EPTR

HDMOUNT:
        LDA HDDONE              ; nur einmal je Einschalten
        BEQ HDM_GO
        RTS

; Ein Bedingungssprung des 6502 reicht nur 127 Byte weit - deshalb diese
; Zwischenstation statt eines weiten Sprungs aus der Suche heraus.
HDM_OUT:
        RTS

HDM_GO: LDA #1
        STA HDDONE

        LDA #<LISTBUF
        STA HDPTR
        LDA #>LISTBUF
        STA HDPTR+1
        LDX #0

HDM_E:  CPX NENT
        BEQ HDM_OUT             ; nicht dabei: keine Platte
        LDY #0
HDM_C:  LDA (HDPTR),Y
        CMP HDNAME,Y
        BNE HDM_NX
        INY
        CPY #11
        BNE HDM_C

        LDY #11                 ; gefunden: Nummer des Eintrags
        LDA (HDPTR),Y
        STA WANTIDX
        JMP HDM_HIT

HDM_NX: CLC                     ; zwoelf Byte je Eintrag
        LDA HDPTR
        ADC #12
        STA HDPTR
        LDA HDPTR+1
        ADC #0
        STA HDPTR+1
        INX
        JMP HDM_E

HDM_HIT:
        JSR FINDENT
        BCC HDM_HAVE
        RTS
HDM_HAVE:

        ; Erster Cluster: die Nummer steht geteilt im Eintrag, die oberen
        ; zwei Byte bei $14, die unteren bei $1A.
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

        JSR CLUS2LBA            ; erster Sektor der Datei

        LDX #0                  ; vorlaeufig eintragen
HDM_S:  LDA LBA32,X
        STA HDBASE,X
        INX
        CPX #4
        BNE HDM_S

; -- Kette pruefen ----------------------------------------------------------
HDM_CH: CLC                     ; erwartet wird der folgende Cluster
        LDA CLUS+0
        ADC #1
        STA HDEXP+0
        LDA CLUS+1
        ADC #0
        STA HDEXP+1
        LDA CLUS+2
        ADC #0
        STA HDEXP+2
        LDA CLUS+3
        ADC #0
        STA HDEXP+3

        JSR NEXTCLUS
        BCC HDM_V0              ; Kette geht weiter: pruefen
        RTS                     ; Kette zu Ende: alles am Stueck
HDM_V0:

        LDX #0
HDM_V:  LDA CLUS,X
        CMP HDEXP,X
        BNE HDM_BAD
        INX
        CPX #4
        BNE HDM_V
        JMP HDM_CH

; Zerstueckelt: nichts eintragen, lieber keine Platte als eine falsche.
;
; Statt null wird $FF eingetragen - die Karte erkennt das genauso als
; "kein Volume", aber beim Nachsehen in den Registern laesst sich dann
; unterscheiden, woran es lag:
;
;   00 00 00 00   Datei nicht gefunden - Name pruefen
;   00 00 00 FF   Datei gefunden, liegt aber in Stuecken
;   sonst         eingelegt, das ist der erste Sektor
HDM_BAD:
        LDA #0
        STA HDBASE+0
        STA HDBASE+1
        STA HDBASE+2
        LDA #$FF                ; oberstes Bit gesetzt = kein Volume
        STA HDBASE+3
        RTS

HDNAME: .byte "HARDDISKPO "     ; FAT-Schreibweise: acht plus drei, ohne Punkt
HDDONE: .byte 0
HDEXP:  .res 4
