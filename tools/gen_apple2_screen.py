#!/usr/bin/env python3
"""Erzeugt ein Apple-II-Textseiten-Abbild (1024 Bytes) fuer M4.

Schreibt den Text an die verwuerfelten Zeilenadressen. Die Hardware liest
mit ihrer eigenen Adressberechnung - stimmt beides ueberein, erscheint der
Text an der richtigen Stelle.

Zeichencodierung des Apple II:
    $00-$3F  invers
    $40-$7F  blinkend
    $80-$FF  normal
Die unteren 6 Bit waehlen das Zeichen, aber in Apples eigener Reihenfolge:
    Code $00-$1F  ->  ASCII $40-$5F  (@ A B ... _)
    Code $20-$3F  ->  ASCII $20-$3F  (Leerzeichen ! " ... ?)
Umrechnung auf einen ASCII-basierten Zeichengenerator: Bit 5 invertieren.
"""

COLS, ROWS = 40, 24


def row_base(row):
    """Wozniaks Zeilenanordnung, relativ zu $0400."""
    return (row % 8) * 0x80 + (row // 8) * 0x28


def ascii_to_screen(ch, mode='normal'):
    """ASCII-Grossbuchstabe -> Apple-II-Bildschirmcode."""
    a = ord(ch.upper())
    if not 0x20 <= a <= 0x5F:
        a = 0x20
    low6 = a & 0x3F                      # $40-$5F -> $00-$1F, $20-$3F bleibt
    return {'inverse': low6,
            'flash':   low6 | 0x40,
            'normal':  low6 | 0x80}[mode]


def main():
    mem = [ascii_to_screen(' ')] * 1024

    def put(row, text, col=0, mode='normal'):
        base = row_base(row)
        for i, ch in enumerate(text):
            if col + i < COLS:
                mem[base + col + i] = ascii_to_screen(ch, mode)

    # Ein plausibler Apple-II-Bildschirm
    put(0, "APPLE ][", 16, mode='inverse')
    put(2, "]10 PRINT \"HELLO WORLD\"")
    put(3, "]20 GOTO 10")
    put(4, "]RUN")
    put(5, "HELLO WORLD")
    put(6, "HELLO WORLD")
    put(7, "HELLO WORLD")
    put(8, "^C")
    put(9, "]")

    # Randtest: erste und letzte Spalte, erste und letzte Zeile
    put(11, "L" + " " * 38 + "R")
    put(12, "*" * COLS)
    put(14, "ZEILENTEST:")
    for r in range(15, 22):
        put(r, f"ZEILE {r}")
    put(22, "-" * COLS)
    put(23, "ZEILE 23 UNTEN" + " " * 25 + "X")

    # Screen Holes mit einem Erkennungswert fuellen. Sie duerfen nie
    # auf dem Bildschirm auftauchen.
    visible = set()
    for r in range(ROWS):
        b = row_base(r)
        for c in range(COLS):
            visible.add(b + c)
    holes = 0
    for i in range(1024):
        if i not in visible:
            mem[i] = 0xDB          # '[' normal - faellt sofort auf
            holes += 1

    with open('rtl/screen_a2.hex', 'w') as f:
        for v in mem:
            f.write(f"{v:02x}\n")

    print(f"rtl/screen_a2.hex geschrieben: 1024 Bytes, {holes} Screen Holes")
    print()
    for r in range(ROWS):
        b = row_base(r)
        line = ''.join(
            chr((mem[b + c] & 0x3F) ^ 0x20 | 0x20) if (mem[b + c] & 0x3F) >= 0x20
            else chr(((mem[b + c] & 0x3F) ^ 0x20) + 0x20)
            for c in range(COLS))
        print(f"{r:2d} ${0x400+b:04X} |{line}|")


if __name__ == '__main__':
    main()
