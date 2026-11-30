# Apple II auf einem Artix-7

Nachbau eines Apple II+ und eines Apple IIe enhanced in Verilog, lauffähig
auf einem Digilent Cmod A7-35T. Kein Emulator, sondern die Maschine als
Logik: Taktkette, Speicherwerk, Videoerzeugung und Peripherie sind einzeln
nachgebildet und arbeiten mit den Zeitverhältnissen des Originals.

Wahlweise rechnet der 6502-Kern im FPGA oder ein **echter W65C02S** in einer
Fassung neben dem Board — umschaltbar per Taster im laufenden Betrieb, mit
Rückfall auf den internen Kern, falls der Chip sich nicht meldet.

## Stand

| | |
|---|---|
| Apple II+ | läuft vollständig: DOS 3.3, ProDOS, Zork, Lode Runner |
| Apple IIe enhanced | läuft: 80 Zeichen, Double-HiRes, Mockingboard, Festplatte |

Die siebzehn Entwicklungsschritte mit dem, was jeweils geändert wurde und
warum, stehen in [MEILENSTEINE.md](MEILENSTEINE.md).

Dieser Zweig enthält den **Apple IIe enhanced**. Der ältere, ebenfalls
vollständig laufende Apple II+ steht im Zweig
[`apple2plus`](../../tree/apple2plus).

## Was nachgebildet ist

| Baugruppe | Datei |
|---|---|
| Taktkette, 14,31818 MHz bis 1,0227 MHz | `rtl/clockgen.v` |
| Speicherwerk mit Language Card, Zusatzbank | `rtl/memmap_iie.v` |
| Halbtaktverfahren CPU/Video | im Speicherwerk |
| Textbild, HiRes, Double-HiRes | `rtl/hires.v`, `rtl/apple_to_vga.v` |
| Disk-II-Steuerkarte, WOZ und DSK | `rtl/disk2.v` |
| SD-Karte als ProDOS-Blockgerät | `rtl/sd.v`, `rom/card5.s` |
| Mockingboard: 2× AY-3-8910 an 2× 6522 | `rtl/mockingboard.v` |
| PS/2-Tastatur, Joystick über XADC | `rtl/ps2.v`, `rtl/xadc_paddle.v` |
| Anschluss der externen CPU mit Wachhund | `hw/top_apple2e_hw.v` |

Dazu eine Menükarte in Steckplatz 7, in 6502-Assembler geschrieben: Sie
liest die SD-Karte im FAT32-Format, zeigt die gefundenen Diskettenabbilder
an und legt sie in die Laufwerke ein.

## Prüfung

Jede Baugruppe hat eine Testbench für Icarus Verilog. Das Speicherwerk
allein hat 28 Prüfungen — darunter die, die am längsten gefehlt hat: Beim
Kopieren des ROMs in die Language Card wird aus dem ROM gelesen **und** ins
RAM geschrieben. Die früheren Prüfungen deckten nur die Stellungen ab, bei
denen beides aus dem RAM kam. Der Fehler fiel deshalb erst an der Hardware
auf, und zwar als Absturz jedes Systems, das sich dorthin verlagert.

    iverilog -g2012 -o /tmp/lc.vvp -s tb_iie_langcard tb_iie_langcard.v rtl/memmap_iie.v
    vvp /tmp/lc.vvp

## Übersetzen

Vivado 2026.1, Ziel `xc7a35tcpg236-1`. Quellen aus `rtl/`, `cpu/` und `hw/`
hinzufügen, Constraints `hw/cmod_a7_apple2e.xdc`.

Die ROM-Abbilder sind **nicht enthalten** — siehe `THIRD-PARTY.md`.

## Aufbau

    rtl/    Verilog, die Maschine selbst
    cpu/    6502-Kern (fremd, siehe THIRD-PARTY.md)
    hw/     Oberste Ebene und Constraints für das Cmod A7
    rom/    6502-Assembler: Menükarte, Festplatten- und Laufwerkstreiber
    tb/     Testbenches für Icarus Verilog
    tools/  Hilfsprogramme in Python: ROM-Umwandlung, Zeichensätze

## Was noch kommt

Eine eigene Trägerplatine statt des Steckbrettaufbaus, derzeit in KiCad in
Arbeit. Dazu ein originalgetreues Laufwerk für kopiergeschützte Disketten
und ein Mausanschluss.

## Lizenz

Eigener Code unter MIT, siehe `LICENSE`. Fremde Bestandteile und die Frage
der ROMs stehen in `THIRD-PARTY.md`.
