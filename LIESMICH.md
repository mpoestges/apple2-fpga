# Apple IIe — M17: Der eigentliche Fehler

Baut auf M16 auf. Nur `rtl/memmap_iie.v` ist geändert — **eine Zeile**.

## Was falsch war

    ram_we   = ... & ram_area & ...
    ram_area = ... & (~lc_area | lc_read)

Ein Schreibzugriff in die Language Card gelang nur, wenn sie auch zum
**Lesen** auf RAM stand.

Das Kopieren des ROMs dorthin macht aber genau das Gegenteil. `$C081`
heißt: aus dem ROM lesen, ins RAM schreiben — anders ließe sich das ROM ja
gar nicht lesen, während man es hinüberschreibt.

**Diese Schreibzugriffe gingen bei uns ins Leere.** Danach sprang das
Programm in eine leere Language Card, fand lauter Nullen, und ein Nullbyte
ist `BRK`.

Das ist die Ursache, hinter der wir seit Tagen her waren: ProDOS 2.4,
Total Replay, und vermutlich jedes Programm, das sich in die Language Card
verlagert.

## Warum es so lange unentdeckt blieb

Meine 26 Prüfungen des Speicherwerks haben die Language Card gründlich
untersucht — aber **immer mit `$C083` oder `$C08B`**. Beide lesen RAM, und
beide funktionieren. Die eine Stellung, die ein System tatsächlich zum
Kopieren benutzt, kam darin nicht vor.

Eine Prüfung, die nur das abdeckt, was man beim Schreiben im Kopf hatte,
bestätigt die eigene Annahme statt sie anzugreifen.

## Jetzt geprüft

| | |
|---|---|
| `$C081` liest das ROM | und gibt zugleich das Schreiben frei |
| Geschriebenes landet im RAM | sichtbar nach dem Umschalten auf `$C083` |
| dasselbe oberhalb von `$E000` | wo das System seinen Code hinlegt |

Dazu die 26 bisherigen Prüfungen unverändert.

## Was das heißen müsste

ProDOS 2.4 und Total Replay sollten laufen. Beide scheiterten an derselben
Stelle.
