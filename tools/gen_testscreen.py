#!/usr/bin/env python3
"""Erzeugt den Testbildschirm fuer M3: 40x24 Zeichencodes.

Ersetzt in M4 der Schieberegister-Ringspeicher. Format bleibt gleich.
Zeichencode = ASCII - $20, also 6 Bit.
"""

COLS, ROWS = 40, 24


def main():
    scr = [' ' * COLS for _ in range(ROWS)]

    def put(row, text, col=0):
        line = list(scr[row])
        for i, ch in enumerate(text.upper()):
            if col + i < COLS:
                line[col + i] = ch
        scr[row] = ''.join(line)

    put(0, "APPLE 1  M3 ZEICHENGENERATOR")
    put(1, "-" * COLS)

    # Vollstaendiger Zeichensatz, 64 Zeichen ueber zwei Zeilen
    charset = ''.join(chr(0x20 + i) for i in range(64))
    put(3, "ZEICHENSATZ $20..$5F:")
    put(4, charset[:40])
    put(5, charset[40:])

    put(7, "ABCDEFGHIJKLMNOPQRSTUVWXYZ")
    put(8, "0123456789")
    put(9, "!\"#$%&'()*+,-./:;<=>?@[\\]^_")

    # Randtest: erste und letzte Spalte muessen sichtbar sein
    put(11, "L" + " " * 38 + "R")
    put(12, "#" * COLS)

    put(14, "PROMPT-TEST:")
    put(15, "\\")
    put(16, "@")

    # Letzte Zeile: unterster Rand muss vollstaendig sichtbar sein
    put(22, "-" * COLS)
    put(23, "ZEILE 23  UNTERSTER RAND")

    codes = []
    for r in range(ROWS):
        for c in range(COLS):
            ch = scr[r][c]
            v = ord(ch) - 0x20
            if not 0 <= v < 64:
                v = 0
            codes.append(v)

    assert len(codes) == COLS * ROWS

    with open('rtl/testscreen.hex', 'w') as f:
        for v in codes:
            f.write(f"{v:02x}\n")

    print(f"rtl/testscreen.hex geschrieben: {len(codes)} Zeichen ({COLS}x{ROWS})")
    print()
    for r, line in enumerate(scr):
        print(f"{r:2d}|{line}|")


if __name__ == '__main__':
    main()
