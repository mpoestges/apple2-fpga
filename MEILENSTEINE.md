# Apple IIe — Meilensteine

Jeder Zwischenstand kommt als eigener Ordner `apple2e_mNN_kurzname`.
Nichts umbenennen, nichts überschreiben — die Nummer wächst, der alte
Stand bleibt liegen.

| Nr. | Kurzname | Inhalt | Bitstream nötig |
|---|---|---|---|
| **M01** | `start_und_speicher` | 65C02, Speicherwerk mit beiden Bänken und allen Umschaltern, originale ROMs, Textbild 40 Zeichen, Tastatur, VGA. Ohne Karten → Applesoft | ja |
| **M01b** | `start_und_speicher` | Vivado-Fehler behoben: Deklarationen im Kern nach vorn gezogen, toter Zweig entfernt, offene Anschlüsse verbunden. Dazu: Reset schreibt nicht mehr auf den Stapel, wie beim echten Chip | ja |
| **M01c** | `start_und_speicher` | Bild war invers. Das Zeichen-ROM des IIe legt die normalen Zeichen invertiert ab — die Hardware dreht das Signal grundsätzlich um | ja |
| **M01d** | `start_und_speicher` | Zeichen waren gespiegelt. Der Apple schiebt Bit 0 voran, es ist der linke Punkt. Die Testbench prüft jetzt die Buchstabenform selbst | ja |
| **M02** | `laufwerke` | Disk II mit originalem Boot-ROM, Menükarte, SD-Karte, SRAM, HiRes und LoRes, BTN1 tauscht Disketten | ja |
| **M02b** | `laufwerke` | Blockspeicher reichte nicht (105 von 100). Bildspeicher auf vier Bit je Punkt, kleine Tabellen in Logik | ja |
| **M03** | `achtzig_zeichen` | 80 Zeichen mit MouseText-Zeichensatz; im Bildspeicher liegen dort vier Punkte je Eintrag | ja |
| **M03b** | `achtzig_zeichen` | Ausgabe war bunt: Der Betriebsartmerker für die VGA-Seite wechselte im Punkttakt statt ruhig zu stehen | ja |
| **M03c** | `achtzig_zeichen` | Zeichensatz liegt vollständig in der unteren ROM-Hälfte, ALTCHARSET schaltet nur das Blinken; rechte Zellhälfte hielt das falsche Zeichen | ja |
| **M04** | `tastatur_iie` | Kleinbuchstaben und Feststelltaste | ja |
| **M05** | `double_hires` | 560 Punkte mit sechzehn Farben, ohne zusätzlichen Blockspeicher | ja |
| **M05b** | `double_hires` | Farbgruppen saßen einen Punkt zu spät — aus Blau wurde Violett | ja |
| **M05c** | `double_hires` | Am rechten Rand fehlte eine Farbgruppe: 139 statt 140 je Zeile | ja |
| **M05d** | `farbphase_probe` | Messmittel: BTN1 schaltet die Farbphase durch | Ergebnis: Stellung 2 |
| **M05e** | `double_hires` | Farbe entsteht beim Auslesen aus dem gleitenden Fenster — scharfe Kanten statt Vierertakt | ja |
| **M05f** | `double_hires` | Weiß und Schwarz haben Vorrang — keine Regenbogensäume mehr an Kanten | ja |
| **M05g** | `double_hires` | Rechter Rand fehlte: letzte Spalte wurde nicht erzeugt, Lesen ging über die Zeile hinaus | ja |
| **M06** | `game_port` | Paddles und Apfeltasten; ohne Joystick steuern die Pfeiltasten | ja |
| **M07** | `zweiter_vga` | zweiter gleichwertiger VGA-Ausgang auf eigenen Pins | ja |
| **M07b** | `zweiter_vga` | Pfeiltasten lieferten seit dem Game Port kein Zeichen mehr — Menü war nicht mehr bedienbar | ja |
| **M08** | `externe_cpu` | W65C02S an der Fassung, Wachhund und Rückfall auf den Kern | ja |
| **M08b** | `externe_cpu` | BTN0 landete in BASIC statt im Menü: Warmstart-Kennung bei $03F4 blieb stehen | ja |
| **M08c** | `externe_cpu` | Blockspeicher 129 von 100: Der Kaltstart-Kniff erzwang einen dritten Zugang zum Speicher | ja |
| **M08d** | `externe_cpu` | Menü zeigte immer „FPGA-KERN": Im Statusregister $C0D4 fehlten die Bits für CPU, Rückfall und Diskettentausch | ja |
| **M09** | `joystick` | KY-023 über den eingebauten Wandler; Pfeiltasten bleiben als Ersatz | ja |
| **M09b** | `joystick` | Beide Achsen liefen verkehrt herum | nein, zu viel gedreht |
| **M09c** | `joystick` | Gemessen: nur die senkrechte Achse dreht; die Mitte liegt bei 27 statt 50 Prozent, weil der Eingang am Potentiometer mitzieht | ja |
| **M10** | `lautsprecher` | Der Piepser an $C030, Ausgang auf Pmod 3 | ja |
| **M11a** | `festplatte` | Karte in Steckplatz 5 mit ProDOS-Blockgerät; Einlegen fehlt noch | ja |
| **M11b** | `festplatte` | Menü legt HARDDISK.PO beim Start ein, prüft die Datei auf Zusammenhang | ja |
| **M11c** | `festplatte` | $C5FE meldete zwei Volumes und ein Wechselmedium statt einer festen Platte | ja |
| **M11d** | `festplatte` | Ohne eingelegtes Volume las die Karte ab Sektor 0 statt „kein Gerät" zu melden | ja |
| **M11e** | `bildruecklauf` | $C019 meldete fest null; Speicherwerk mit 22 Prüfungen abgesichert | ja |
| **M11f** | `festplatte` | $C507=$00 hieß SmartPort, nicht Blockgerät — ProDOS rief ein Verfahren auf, das die Karte nicht kennt | ja |
| **M11g** | `festplatte` | Vivado-Warnung: Kartenfirmware wurde vor der Deklaration ihres Speicherfeldes geladen | ja |
| **M11h** | `festplatte` | Treiber wiederholt einen misslungenen Zugriff dreimal, statt sofort aufzugeben | ja |
| **M11i** | `festplatte` | Wartezeit nach dem Schreiben war in Bytes gezählt: 137 ms statt der zulässigen 250 | ja |
| **M12a** | `klangerzeuger` | AY-3-8910 als eigener Baustein, geprüft, noch nicht angeschlossen | ja |
| **M12b** | `mockingboard` | Zwei Klangerzeuger an zwei 6522 in Steckplatz 4, Pulsweite auf Pmod 3 | ja |
| **M12c** | `unterbrechung` | SYNC wird zur Unterbrechungsleitung; der Wachhund erkennt den Chip am Adressbus | ja, Draht umstecken |
| **M13** | `festplatte_befund` | Register unterscheiden jetzt „nicht gefunden" von „liegt in Stücken" | ja |
| **M13b** | `probe` | Soundkarte über einen Parameter abschaltbar, zum Eingrenzen | ja |
| **M14** | `spurenschreiber` | Zeichnet die letzten 256 Buszyklen auf, hält beim BRK-Vektor an | ja |
| **M14b** | `spurenschreiber` | Haltepunkt frei einstellbar — nicht jeder Absturz geht über BRK | ja |
| **M14c** | `spurenschreiber` | Fassungskennung in $C0DF, damit erkennbar ist, welcher Bitstream läuft | ja |
| **M14d** | `spurenschreiber` | Haltepunkte fest eingebaut: $FFFE, $FFFC, $E000 — nichts mehr einzustellen | ja |
| **M15** | `startcode` | X-Register trägt beim Start die Steckplatznummer — ohne das sucht der Startcode seine Karte im Nirgendwo | ja |
| **M16** | `zeitgrenze` | Warteschleife im Treiber gibt nach einer halben Sekunde auf, statt die Maschine stillstehen zu lassen | ja |
| **M17** | `languagecard` | Schreiben in die Language Card verlangte, dass sie auch zum Lesen auf RAM steht — das Kopieren des ROMs ging ins Leere | ja — **diesen nehmen** |

## Geplant

| Nr. | Kurzname | Inhalt |
|---|---|---|
| M13 | `laufwerk_original` | Zustandsautomat für kopiergeschützte Disketten |
| M14 | `maus` | Mauskarte, zurückgestellt |
| M15 | `video` | HDMI direkt aus dem FPGA |

## Der Apple II+

Läuft getrennt weiter. Sein letzter Stand ist `apple2_fpga_stand.zip`.
