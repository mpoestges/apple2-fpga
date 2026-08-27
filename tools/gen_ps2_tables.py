#!/usr/bin/env python3
"""Erzeugt die Scancode-Tabellen fuer M6.

PS/2 Scancode Set 2, umgesetzt auf ASCII. Der Apple II kannte nur
Grossbuchstaben, deshalb liefern Buchstaben immer Uppercase - unabhaengig
von Shift. Shift wirkt nur auf Ziffern und Satzzeichen.

Zwei Tabellen zu je 256 Bytes:
    ps2_normal.hex   ohne Shift
    ps2_shift.hex    mit Shift

Wert $00 bedeutet: kein druckbares Zeichen (Modifier, Funktionstaste).
"""

# Scancode Set 2, Basiscodes
NORMAL = {
    0x1C: 'A', 0x32: 'B', 0x21: 'C', 0x23: 'D', 0x24: 'E', 0x2B: 'F',
    0x34: 'G', 0x33: 'H', 0x43: 'I', 0x3B: 'J', 0x42: 'K', 0x4B: 'L',
    0x3A: 'M', 0x31: 'N', 0x44: 'O', 0x4D: 'P', 0x15: 'Q', 0x2D: 'R',
    0x1B: 'S', 0x2C: 'T', 0x3C: 'U', 0x2A: 'V', 0x1D: 'W', 0x22: 'X',
    0x35: 'Y', 0x1A: 'Z',

    0x45: '0', 0x16: '1', 0x1E: '2', 0x26: '3', 0x25: '4',
    0x2E: '5', 0x36: '6', 0x3D: '7', 0x3E: '8', 0x46: '9',

    0x0E: '`',  0x4E: '-',  0x55: '=',  0x5D: '\\',
    0x54: '[',  0x5B: ']',  0x4C: ';',  0x52: "'",
    0x41: ',',  0x49: '.',  0x4A: '/',

    0x29: ' ',
    0x5A: '\r',    # Enter -> CR, wie der Apple II es erwartet
    0x66: '\b',    # Backspace
    0x76: '\x1b',  # Escape
    0x0D: '\t',
}

SHIFT = dict(NORMAL)
SHIFT.update({
    0x45: ')', 0x16: '!', 0x1E: '@', 0x26: '#', 0x25: '$',
    0x2E: '%', 0x36: '^', 0x3D: '&', 0x3E: '*', 0x46: '(',

    0x0E: '~', 0x4E: '_', 0x55: '+', 0x5D: '|',
    0x54: '{', 0x5B: '}', 0x4C: ':', 0x52: '"',
    0x41: '<', 0x49: '>', 0x4A: '?',
})


def write_table(name, table):
    rows = [0] * 256
    for code, ch in table.items():
        v = ord(ch)
        # Kleinbuchstaben gibt es beim Apple II nicht
        if 0x61 <= v <= 0x7A:
            v -= 0x20
        rows[code] = v
    with open(f'rtl/{name}', 'w') as f:
        for v in rows:
            f.write(f"{v:02x}\n")
    used = sum(1 for v in rows if v)
    print(f"rtl/{name}: {used} belegte Eintraege")


def main():
    write_table('ps2_normal.hex', NORMAL)
    write_table('ps2_shift.hex', SHIFT)

    # Kontrollausgabe der Sondertasten
    print()
    print("Sondertasten:")
    for code, ch in sorted(NORMAL.items()):
        if ord(ch) < 0x20:
            names = {0x0D: 'CR', 0x08: 'BS', 0x1B: 'ESC', 0x09: 'TAB'}
            print(f"  ${code:02X} -> ${ord(ch):02X}  {names.get(ord(ch), '?')}")


if __name__ == '__main__':
    main()
