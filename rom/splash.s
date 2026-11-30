; ---------------------------------------------------------------------------
; splash.s - Startbild: der Apfel in LoRes
;
; Wird einmal beim Start gezeigt, dann schaltet die Maschine auf Text.
;
; Aufruf aus der Reset-Routine, VOR dem Loeschen des Textbildschirms:
;
;       JSR SPLASH
;
; Danach steht der Textmodus wieder, Seite 1.
;
; WARUM LORES UND NICHT HIRES
;
; HiRes kennt nur sechs Farben, und die entstehen als Artefakte aus dem
; Punktmuster - Gelb und Rot sind nicht darunter. LoRes dagegen hat
; sechzehn echte Farbwerte, weil der Apple II dort je Zelle direkt eine
; Phase auf den Farbtraeger legte. Nur dadurch ist der Regenbogen von
; Gruen ueber Gelb, Orange und Rot bis Lila und Blau ueberhaupt moeglich.
;
; Der Preis ist die Aufloesung: 40 x 48 Bloecke statt 140 x 192 Punkte.
; Dafuer braucht das Bild auch nur 960 statt 4760 Byte.
;
; WIE LORES AUFGEBAUT IST
;
; LoRes ist Text mit anderer Deutung - dieselbe Seite $0400, dieselben
; 40 x 24 Zellen, derselbe Adressrechner. Nur enthaelt jedes Byte keine
; Zeichennummer, sondern zwei Farbnibbles:
;
;   Bit 3..0   obere Haelfte der Zelle
;   Bit 7..4   untere Haelfte
;
; SPEICHERBEDARF
;   Bilddaten     24 Zeilen x 40 Byte = 960 Byte
;   Zeilentabelle          2 x 24     =  48 Byte
;   Code                               ~  70 Byte
; ---------------------------------------------------------------------------

; -- Soft Switches -----------------------------------------------------------
TXTCLR  = $C050         ; Grafik
TXTSET  = $C051         ; Text
MIXCLR  = $C052         ; Vollbild
LOWSCR  = $C054         ; Seite 1
LORES   = $C056         ; LoRes statt HiRes
KBD     = $C000
KBDSTRB = $C010

; -- Nullseite ---------------------------------------------------------------
SRC     = $EB           ; Zeiger in die Bilddaten
DST     = $ED           ; Zeiger in die Bildseite

        .export SPLASH

; ---------------------------------------------------------------------------
; EIGENES SEGMENT
;
; Code und Bilddaten sind gut 1 KB. Ob das neben dem Monitor ab $F800
; Platz hat, haengt von dessen Groesse ab - deshalb ein eigenes Segment
; am unteren Ende des ROM. In apple2.cfg zu ergaenzen:
;
;   SEGMENTS {
;       SPLASH: load = ROM, type = ro, start = $D000;
;       CODE:   load = ROM, type = ro, start = $F800;
;       ...
;   }
; ---------------------------------------------------------------------------
        .segment "SPLASH"

SPLASH:
        BIT     TXTCLR          ; Grafik
        BIT     LORES           ; LoRes
        BIT     LOWSCR          ; Seite 1
        BIT     MIXCLR          ; Vollbild, keine Textzeilen

        JSR     LDRAW
        JSR     LWAIT

        BIT     TXTSET          ; zurueck auf Text
        RTS

; -- Bild zeichnen -----------------------------------------------------------
; Vierundzwanzig Zeilen zu vierzig Bytes. Das Bild fuellt den ganzen
; Schirm, ein vorheriges Loeschen eruebrigt sich also.
LDRAW:
        LDA     #<LOGODAT
        STA     SRC
        LDA     #>LOGODAT
        STA     SRC+1

        LDX     #$00            ; X = Zeichenzeile
@line:  LDA     ROWLO,X
        STA     DST
        LDA     ROWHI,X
        STA     DST+1

        LDY     #$00
@col:   LDA     (SRC),Y
        STA     (DST),Y
        INY
        CPY     #40
        BNE     @col

        CLC                     ; Quellzeiger eine Zeile weiter
        LDA     SRC
        ADC     #40
        STA     SRC
        LDA     SRC+1
        ADC     #$00
        STA     SRC+1

        INX
        CPX     #24
        BNE     @line
        RTS

; -- Warten ------------------------------------------------------------------
;
; Drei ineinandergeschachtelte Zaehler. Die innere Schleife braucht
; 13 Taktzyklen und laeuft 256-mal, die mittlere ebenfalls 256-mal.
; Ein Durchgang der aeusseren Schleife kostet also 256 * 256 * 13 =
; 851.968 Zyklen, bei 1,0227 MHz rund 0,83 Sekunden.
;
;   DELAY = $02   ~1,7 s
;   DELAY = $03   ~2,5 s
;   DELAY = $06   ~5 s
;
; Ein Tastendruck kuerzt in jedem Fall ab.
DELAY   = $03

LWAIT:
        LDX     #DELAY
@o:     LDY     #$00
@m:     LDA     #$00
@i:     BIT     KBD
        BMI     @done
        CLC
        ADC     #$01
        BNE     @i
        DEY
        BNE     @m
        DEX
        BNE     @o
@done:  BIT     KBDSTRB
        RTS

; ---------------------------------------------------------------------------
; Zeilenadressen der Bildseite
;
; Wozniaks Anordnung: die 24 Zeilen liegen in drei Gruppen zu acht,
; ineinander verschachtelt.
;
;   Adresse = $0400 + (Zeile mod 8) * $80 + (Zeile div 8) * $28
; ---------------------------------------------------------------------------
ROWLO:
        .byte $00,$80,$00,$80,$00,$80,$00,$80,$28,$A8,$28,$A8
        .byte $28,$A8,$28,$A8,$50,$D0,$50,$D0,$50,$D0,$50,$D0

ROWHI:
        .byte $04,$04,$05,$05,$06,$06,$07,$07,$04,$04,$05,$05
        .byte $06,$06,$07,$07,$04,$04,$05,$05,$06,$06,$07,$07

; ---------------------------------------------------------------------------
; Bilddaten: 24 Zeilen zu 40 Bytes
;
; Je Byte zwei uebereinanderliegende Farbbloecke - unteres Nibble oben,
; oberes Nibble unten. Die Farbwerte sind die des Originals:
;
;   0 Schwarz    4 Dunkelgruen   8 Braun       12 Hellgruen
;   1 Magenta    5 Grau          9 Orange      13 Gelb
;   2 Dunkelblau 6 Mittelblau   10 Grau        14 Aquamarin
;   3 Violett    7 Hellblau     11 Rosa        15 Weiss
; ---------------------------------------------------------------------------
LOGODAT:
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$C0,$C0,$C0
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .byte $CC,$CC,$CC,$CC,$00,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$CC,$CC,$CC,$CC,$0C,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$C0,$CC,$CC,$CC,$CC,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$0C,$CC
        .byte $0C,$0C,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$C0
        .byte $00,$00,$00,$00,$00,$00,$00,$C0,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .byte $C0,$CC,$CC,$CC,$CC,$C0,$C0,$C0,$C0,$C0,$CC,$CC
        .byte $CC,$CC,$C0,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$C0,$CC,$CC,$CC,$CC,$CC,$CC,$CC,$CC,$CC
        .byte $CC,$CC,$CC,$CC,$CC,$CC,$CC,$CC,$C0,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$C0,$CC,$CC,$CC,$CC,$CC,$CC
        .byte $CC,$CC,$CC,$CC,$CC,$CC,$CC,$CC,$CC,$CC,$CC,$CC
        .byte $CC,$C0,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$DD,$DD,$DD,$DD
        .byte $DD,$DD,$DD,$DD,$DD,$DD,$DD,$DD,$DD,$DD,$DD,$DD
        .byte $DD,$DD,$DD,$DD,$DD,$DD,$DD,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$D0
        .byte $DD,$DD,$DD,$DD,$DD,$DD,$DD,$DD,$DD,$DD,$DD,$DD
        .byte $DD,$DD,$DD,$DD,$DD,$DD,$DD,$DD,$DD,$DD,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$DD,$DD,$DD,$DD,$DD,$DD,$DD,$DD,$DD
        .byte $DD,$DD,$DD,$DD,$DD,$DD,$DD,$DD,$DD,$DD,$DD,$DD
        .byte $DD,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$99,$99,$99,$99,$99,$99
        .byte $99,$99,$99,$99,$99,$99,$99,$99,$99,$99,$99,$99
        .byte $99,$99,$99,$99,$99,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$99,$99
        .byte $99,$99,$99,$99,$99,$99,$99,$99,$99,$99,$99,$99
        .byte $99,$99,$99,$99,$99,$99,$99,$99,$99,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$99,$99,$99,$99,$99,$99,$99,$99,$99,$99
        .byte $99,$99,$99,$99,$99,$99,$99,$99,$99,$99,$99,$99
        .byte $99,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$11,$11,$11,$11,$11,$11
        .byte $11,$11,$11,$11,$11,$11,$11,$11,$11,$11,$11,$11
        .byte $11,$11,$11,$11,$11,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$11,$11
        .byte $11,$11,$11,$11,$11,$11,$11,$11,$11,$11,$11,$11
        .byte $11,$11,$11,$11,$11,$11,$11,$11,$11,$10,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$01,$11,$11,$11,$11,$11,$11,$11,$11,$11
        .byte $11,$11,$11,$11,$11,$11,$11,$11,$11,$11,$11,$11
        .byte $11,$11,$10,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$33,$33,$33,$33,$33
        .byte $33,$33,$33,$33,$33,$33,$33,$33,$33,$33,$33,$33
        .byte $33,$33,$33,$33,$33,$33,$33,$33,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .byte $33,$33,$33,$33,$33,$33,$33,$33,$33,$33,$33,$33
        .byte $33,$33,$33,$33,$33,$33,$33,$33,$33,$33,$33,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$03,$33,$33,$33,$33,$33,$33,$33
        .byte $33,$33,$33,$33,$33,$33,$33,$33,$33,$33,$33,$33
        .byte $33,$33,$03,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$66,$66
        .byte $66,$66,$66,$66,$66,$66,$66,$66,$66,$66,$66,$66
        .byte $66,$66,$66,$66,$66,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$06,$66,$66,$66,$66,$66,$66,$66,$66
        .byte $66,$66,$66,$66,$66,$66,$66,$06,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$06,$06,$66
        .byte $66,$66,$06,$06,$06,$66,$66,$66,$06,$06,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
