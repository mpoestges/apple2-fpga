# Fremde Bestandteile

## Der 6502-Kern

`cpu/cpu.v` und `cpu/ALU.v` stammen von Arlet Ottens:

    https://github.com/Arlet/verilog-6502

Sie sind **nicht** in diesem Archiv enthalten. Zum Übersetzen herunterladen
und nach `cpu/` legen.

## ROM-Abbilder

Die Maschine braucht die originalen ROMs von Apple:

| Datei | Woher |
|---|---|
| `rtl/rom_cd.hex` | Apple IIe enhanced, $C000–$DFFF |
| `rtl/rom_ef.hex` | Apple IIe enhanced, $E000–$FFFF |
| `rtl/chargen_iie.hex` | Zeichensatz-ROM 342-0265-A |
| `rtl/rom_c600.hex` | Disk-II-Steuerkarte P5, 341-0027 |

**Diese Dateien sind urheberrechtlich geschützt und liegen dem Archiv nicht
bei.** Sie werden auch nicht eingecheckt; die `.gitignore` schließt sie aus.

Apple hat die ROMs nie freigegeben. Wer die Maschine übersetzen will,
braucht eigene Abbilder — etwa aus einem Gerät, das er besitzt. Mit
`tools/bin2hex.py` werden sie ins benötigte Format gebracht:

    python3 tools/bin2hex.py rom.bin rtl/rom_ef.hex

Dasselbe gilt für Diskettenabbilder und Festplatten-Volumes: Keine davon
liegt bei.

## Eigenes

Alles Übrige ist selbst geschrieben: das Speicherwerk, die Videokette, die
Disk-II-Nachbildung, der SD-Zugriff, die Mockingboard, die Menükarte in
6502-Assembler, die Testbenches und die Trägerplatine.
