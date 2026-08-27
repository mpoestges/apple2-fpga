#!/usr/bin/env python3
"""Wandelt den Frame-Dump der Testbench in ein ansehbares PNG.

    python3 tools/pgm2png.py sim/frame.pgm sim/frame.png [scale]

Ohne Pillow faellt das Skript auf eine reine ASCII-Vorschau im Terminal
zurueck - das reicht oft schon, um Sync-Struktur und Layout zu beurteilen.
"""
import sys


def read_pgm(path):
    with open(path) as f:
        tokens = []
        for line in f:
            line = line.split('#')[0]
            tokens.extend(line.split())
    assert tokens[0] == 'P2', 'nur ASCII-PGM (P2)'
    w, h = int(tokens[1]), int(tokens[2])
    data = [int(t) for t in tokens[4:4 + w * h]]
    return w, h, data


def ascii_preview(w, h, data, cols=100, rows=45):
    ramp = ' .:-=+*#%@'
    print(f'{w}x{h} -> ASCII-Vorschau {cols}x{rows}')
    for r in range(rows):
        y = r * h // rows
        line = []
        for c in range(cols):
            x = c * w // cols
            v = data[y * w + x]
            line.append(ramp[min(v * (len(ramp) - 1) // 255, len(ramp) - 1)])
        print(''.join(line))


def main():
    if len(sys.argv) < 2:
        print(__doc__)
        return 1
    src = sys.argv[1]
    dst = sys.argv[2] if len(sys.argv) > 2 else None
    scale = int(sys.argv[3]) if len(sys.argv) > 3 else 2

    w, h, data = read_pgm(src)

    try:
        from PIL import Image
    except ImportError:
        ascii_preview(w, h, data)
        print('\n(Pillow nicht installiert: pip install pillow)')
        return 0

    im = Image.new('L', (w, h))
    im.putdata(data)
    if scale != 1:
        im = im.resize((w * scale, h * scale), Image.NEAREST)
    if dst:
        im.save(dst)
        print(f'geschrieben: {dst}  ({im.width}x{im.height})')
    else:
        im.show()
    return 0


if __name__ == '__main__':
    sys.exit(main())
