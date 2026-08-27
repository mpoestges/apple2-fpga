# Fremder Code und Schutzrechte

Dieses Projekt enthaelt Code, der nicht von mir stammt, und beruht auf
Hardware, an der Schutzrechte Dritter bestehen. Beides ist hier aufgefuehrt.

## 6502-Kern — Arlet Ottens

**Verzeichnis:** `cpu/`
**Quelle:** https://github.com/Arlet/verilog-6502
**Urheber:** Arlet Ottens, arlet@c-scape.nl

Die Lizenz steht im Dateikopf von `cpu/cpu.v` und `cpu/ALU.v` und erlaubt die
Verwendung in beliebigen Projekten, kommerziell oder nicht, solange
Lizenztext und Urhebervermerk erhalten bleiben.

**Diese Kopfzeilen duerfen nicht entfernt werden.** Der Kern steht nicht
unter der MIT-Lizenz dieses Projekts.

Der Kern ist bewusst nicht mit eingecheckt. Holen mit:

```bash
mkdir -p cpu
curl -L -o cpu/cpu.v https://raw.githubusercontent.com/Arlet/verilog-6502/master/cpu.v
curl -L -o cpu/ALU.v https://raw.githubusercontent.com/Arlet/verilog-6502/master/ALU.v
```

## Apple-ROMs — nicht enthalten

Applesoft BASIC und der Apple-II-Monitor sind urheberrechtlich geschuetzt.
Sie sind in diesem Projekt **nicht enthalten** und werden auch nicht
verlinkt.

Stattdessen liegt in `rom/bringup.s` ein eigener Bring-up-Monitor: eigener
Code, unter der MIT-Lizenz dieses Projekts. Er reicht aus, um die Maschine
in Betrieb zu nehmen — Bildschirm, Tastatur, Textausgabe und Scrollen.

Wer Applesoft nutzen moechte, muss die ROM-Abbilder selbst beschaffen und
die rechtliche Lage selbst beurteilen.

## Zeichensatz

`tools/gen_chargen.py` erzeugt einen nachgezeichneten 5x7-Zeichensatz.
Das ist **kein** Abzug des originalen Signetics 2513, sondern eigene Arbeit
nach dem dokumentierten Format. Damit steht er unter der MIT-Lizenz dieses
Projekts.

## Marken und Nachbau

"Apple", "Apple II" und zugehoerige Bezeichnungen sind Marken von Apple Inc.
Dieses Projekt steht in keiner Verbindung zu Apple Inc. Es ist ein privater
Nachbau historischer Hardware zu Lern- und Dokumentationszwecken.

Die nachgebildete Hardware selbst ist von 1977; die Patente darauf sind
laengst abgelaufen. Was fortbesteht, ist das Urheberrecht an der Software
im ROM und das Markenrecht.

## Referenzdesigns

Beim spaeteren Board-Entwurf dienen als Vorlage:

- **CPArti FPGA Development Board** — https://github.com/AAWO/CPArti-FPGA-Development-Board
- **Digilent Cmod A7 / Arty A7** — Schaltplaene von Digilent, frei verfuegbar

Uebernommene Schaltungsteile werden dort vermerkt, wo sie verwendet werden.
