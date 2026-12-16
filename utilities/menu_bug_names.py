import csv
import sys
from pathlib import Path
from BugTools.bvm.strings import parse_charmap

source, font_path, metrics_path, charmap_path, output = map(Path, sys.argv[1:])
with charmap_path.open() as stream:
    encode, _ = parse_charmap(stream)
font = font_path.read_bytes()
metrics = metrics_path.read_bytes()
result = bytearray([255]) * (170 * 128)
with source.open() as stream:
    for row in csv.DictReader(stream):
        label = row['Label'].split('_')
        if label[0] != 'NAME':
            continue
        species = (int(label[2], 16) - 0x30) // 64
        if not 0 <= species < 170:
            continue
        codes = encode(row['English'])
        if sum(metrics[code] for code in codes) > 64:
            raise ValueError(f"Bug name exceeds eight tiles: {row['English']}")
        x = 0
        for code in codes:
            glyph = font[((code + 128) & 255) * 16:((code + 128) & 255) * 16 + 16]
            for y in range(8):
                for px in range(min(8, 64 - x)):
                    offset = species * 128 + ((x + px) // 8) * 16 + y * 2
                    mask = 1 << (7 - (x + px) % 8)
                    for plane in range(2):
                        bit = (glyph[y * 2 + plane] >> (7 - px)) & 1
                        result[offset + plane] = (result[offset + plane] & ~mask) | (mask if bit else 0)
            x += metrics[code]
output.write_bytes(result)
