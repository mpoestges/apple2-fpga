# Apple II auf Artix-7 — Simulationsgerüst

M1 bis M4 laufen und bestehen. Alles ohne Hardware, Icarus Verilog statt Vivado, nativ auf dem Mac.

## Einrichten

```bash
# macOS
brew install icarus-verilog gtkwave
pip3 install pillow

# Debian/Ubuntu
sudo apt install iverilog gtkwave python3-pil
```

Vivado brauchst du erst ab M9 (Hardware), und das läuft nur auf Windows oder x86-Linux — nicht auf macOS. Die Testbenches hier sind reines Verilog-2001 und laufen unverändert auch unter Vivados Simulator.

## Benutzen

```bash
make all       # M1 bis M4
make m1        # Taktkette
make m2        # Sync-Generator
make m3        # Zeichengenerator
make m4        # Apple-II-Textseite
make gen       # ROM- und Speicherabbilder neu erzeugen
make wave      # GTKWave auf den VCD-Dump
```

Jede Testbench prüft sich selbst und endet mit BESTANDEN oder FEHLGESCHLAGEN. Das ist das Verifikationskriterium aus dem Meilensteindokument, in ausführbarer Form.

Nach `make m3` und `make m4` liegen `sim/frame_m3.png` und `sim/frame_m4.png` zum Ansehen bereit.

## Aktueller Stand

```
=== M1 Taktkette ===
  65 Zeichenzeiten pro Zeile, 262 Zeilen pro Bild
  17030 Zeichentakte pro Bild, Phi0 = 1.022717 MHz

=== M2 Sync-Generator ===
  455x262 Frame-Dump, sichtbarer Bereich 53760 Dots

=== M3 Zeichengenerator ===
  3912 Punkte ausgegeben, 3912 unabhängig berechnet

=== M4a Adressverwürfelung ===
  24 Zeilenbasisadressen korrekt, 960 Positionen, 64 Screen Holes

=== M4b Textseite im Videopfad ===
  3021 Punkte ausgegeben, 3021 unabhängig berechnet
```

Die 455 Dots pro Zeile sind dieselbe Zahl wie beim Pong-Horizontalzähler — beide Maschinen leiten ihr Zeilentiming aus 14,31818 MHz ab.

## Dateien

```
rtl/clockgen.v          M1  Taktkette, Positionszähler, Vorausschau
rtl/video_sync.v        M2  Sync-Erzeugung, Blanking, Composite-Pegel
rtl/chargen.v           M3  Zeichengenerator und Pixelschieber
rtl/video_addr.v        M4  Apple-II-Adressverwürfelung, Textseiten-RAM

rtl/chargen.hex             Zeichensatz, 64 Zeichen à 5x7
rtl/testscreen.hex          Testbildschirm für M3
rtl/screen_a2.hex           Apple-II-Textseite für M4

tb/tb_clockgen.v        M1
tb/tb_video_frame.v     M2  Frame-Dumper
tb/tb_video_chargen.v   M3
tb/tb_video_addr.v      M4a Adressverwürfelung isoliert
tb/tb_video_a2.v        M4b vollständiger Videopfad

tools/gen_chargen.py        Zeichensatz erzeugen
tools/gen_testscreen.py     Testbildschirm erzeugen
tools/gen_apple2_screen.py  Apple-II-Textseite erzeugen
tools/pgm2png.py            PGM -> PNG, mit ASCII-Fallback
```

## Der Frame-Dumper

Der Kern des Ganzen: Die Testbench sammelt bei jedem `dot_ce` einen Bildpunkt und schreibt am Bildende ein PGM. Sync wird als Schwarz codiert, Schwarzpegel als Grau, Weiß als Weiß — dadurch sieht man im Bild sofort die Sync-Balken und kann die Geometrie beurteilen.

Damit ist die komplette Videokette visuell prüfbar, bevor je ein Monitor angeschlossen wird. Von M2 zu M4 wurde nur die Pixelquelle getauscht:

```verilog
// M2 - Testmuster
wire pixel = (char_x[0] ^ char_row[0]) | (raster_y == 0);

// M3 - Zeichengenerator mit festem Test-ROM
wire [5:0] code = testrom[cr_n*40 + cx_n];

// M4 - Apple-II-Textseite mit Adressverwürfelung
video_addr u_va (.char_row(cr_n), .char_x(cx_n), .page2(1'b0), .addr(vaddr));
wire [5:0] code = vdata[5:0] ^ 6'b100000;
```

Der Rest der Kette blieb jedes Mal unverändert.

## Zwei Eigenheiten, die man kennen muss

**Die Vorausschau.** Der Zeichencode muss eine Position im Voraus geholt werden, weil `char_ce` gleichzeitig den Positionszähler weiterstellt und der Zeichengenerator einen Takt Latenz hat. Deshalb gibt `clockgen` die Signale `char_x_next`, `raster_y_next` und `char_row_next` aus. Die Logik steht im RTL und nicht in der Testbench, damit es nur eine Quelle der Wahrheit gibt.

**Apples Zeichenreihenfolge.** Der Apple II ordnet seine 64 Zeichen anders als ASCII:

```
Bildschirmcode $00-$1F  ->  ASCII $40-$5F  (@ A B ... _)
Bildschirmcode $20-$3F  ->  ASCII $20-$3F  (Leerzeichen ! " ... ?)
```

Auf einen ASCII-basierten Zeichengenerator umgerechnet ist das ein einziges invertiertes Bit: `cg_index = a2_code ^ 6'b100000`.

Dazu die Darstellungsart in den oberen zwei Bits: `$00-$3F` invers, `$40-$7F` blinkend, `$80-$FF` normal.

## Was in Simulation geht und was nicht

| Meilenstein | Simulierbar | Anmerkung |
|---|---|---|
| M1 Taktkette | vollständig | Zählerwerte exakt abzählbar |
| M2 Sync | Struktur ja, Pegel nein | Analogpegel erst am Oszilloskop |
| M3 Zeichengenerator | vollständig | Frame-Dump zeigt den Zeichensatz |
| M4 Textseite | vollständig | Adressverwürfelung gegen Referenztabelle |
| M5 Halbtaktverfahren | vollständig | CPU und Video im selben Speicher |
| M6 PS/2-Tastatur | vollständig | Bitstrom in der Testbench stimulieren |
| M7 RAM, ROMs, Dekodierung | vollständig | Bustreiber-Testlogik statt CPU |
| M8 Soft-6502 | vollständig | bis zum Applesoft-Prompt |
| M9+ Hardware | nein | braucht Cmod, Oszilloskop, Display |

## Gefundene Fehler beim Aufbau

Vier Punkte, die die Testbenches aufgedeckt haben und die beim Bau leicht passieren:

1. **Phi0 per Toggle auf `char_ce` ergibt /28, nicht /14.** Der Zeichentakt ist bereits Master/14 — ein Toggle darauf halbiert nochmal. Lösung: eigener /14-Zähler auf dem Master, 7 Takte high, 7 low.

2. **Messfenster am Bildanfang.** Die erste erfasste Zeile ist angeschnitten und verfälscht Minimalwerte. In der Testbench die erste Zeile aus der Statistik ausnehmen.

3. **Zeichenzeilen-Zähler am falschen Punkt zurückgesetzt.** Er muss am Anfang des *sichtbaren* Bereichs neu aufsetzen, nicht am Bildanfang. Sonst beginnt der Text mitten in einer Zeichenzeile und Zeile 0 landet unten.

4. **Inversdarstellung füllt die volle 7-Punkt-Zelle**, nicht nur die 5 Musterpunkte. Die beiden Lückenpunkte werden mitinvertiert — deshalb stehen inverse Blöcke auf dem Apple II nahtlos nebeneinander. Hier war das RTL richtig und die Erwartungsrechnung falsch.

## Offene Punkte

- `chargen.hex` ist eine Nachzeichnung, kein Dump des echten 2513. Format und Adressierung stimmen; für originalgetreues Aussehen später gegen das ROM-Abbild aus der Replica-Szene tauschen.
- Beim Apple II ist eine der 65 Zeichenzeiten pro Zeile verlängert, um die NTSC-Farbträgerphase zu halten. Für Text irrelevant, für die Farbartefakte in M14 nicht. Quelle: Sather, *Understanding the Apple II*.
