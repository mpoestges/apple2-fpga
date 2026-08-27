#!/usr/bin/env python3
"""Wandelt eine Binaerdatei in das Hex-Format fuer $readmemh.

    python3 tools/bin2hex.py rom/bringup.bin rtl/rom_d000.hex
"""
import sys

def main():
    if len(sys.argv) != 3:
        print(__doc__)
        return 1
    data = open(sys.argv[1], 'rb').read()
    with open(sys.argv[2], 'w') as f:
        for b in data:
            f.write(f"{b:02x}\n")
    print(f"{sys.argv[2]}: {len(data)} Bytes")
    if len(data) >= 0x3000:
        vec = data[0x2FFC] | (data[0x2FFD] << 8)
        print(f"Reset-Vektor: ${vec:04X}")
    return 0

if __name__ == '__main__':
    sys.exit(main())
