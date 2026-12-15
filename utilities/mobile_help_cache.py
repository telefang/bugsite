import csv
import sys
from pathlib import Path
from BugTools.bvm.strings import parse_charmap

catalog, font_file, metrics_file, charmap_file, graphics_file, tilemap_file = map(Path, sys.argv[1:])
with catalog.open() as stream:
    strings = {row['Label']: row['English'] for row in csv.DictReader(stream)}
with charmap_file.open() as stream:
    encode, _ = parse_charmap(stream)
font = font_file.read_bytes()
metrics = metrics_file.read_bytes()
fields = [
    ('3A1', 0x000, 24), ('3CE', 0x018, 24), ('3F8', 0x030, 24),
    ('425', 0x048, 32), ('45F', 0x068, 24), ('4A9', 0x0E8, 24),
    ('4EE', 0x1B0, 24), ('51E', 0x0C0, 16), ('4C6', 0x1E0, 24),
    ('480', 0x0D0, 24),
]
graphics = bytearray()
rows = []
for key, base, allocation in fields:
    row = [(0x20, 7)] * 32
    used = 0
    lines = strings['STR_127_' + key].split('\\')
    if len(lines) > 2:
        raise ValueError(f'{key}: Mobile help supports two lines')
    for line_index, line in enumerate(lines):
        codes = encode(line.rstrip())
        width = sum(metrics[code] for code in codes)
        if width > 112:
            raise ValueError(f'{key}: Mobile help line exceeds 14 tiles')
        count = (width + 7) // 8
        pixels = bytearray([255]) * (count * 16)
        x = 0
        for code in codes:
            glyph = font[((code + 128) & 255) * 16:((code + 128) & 255) * 16 + 16]
            for y in range(8):
                for px in range(min(8, count * 8 - x)):
                    offset = ((x + px) // 8) * 16 + y * 2
                    mask = 1 << (7 - (x + px) % 8)
                    for plane in range(2):
                        bit = (glyph[y * 2 + plane] >> (7 - px)) & 1
                        pixels[offset + plane] = (pixels[offset + plane] & ~mask) | (mask if bit else 0)
            x += metrics[code]
        for tile in range(count):
            row[1 + line_index * 16 + tile] = ((base + used + tile + 128) & 255, 7 | ((base >> 8) << 3))
        graphics.extend(pixels)
        used += count
    if used > allocation:
        raise ValueError(f'{key}: Mobile help exceeds its tile allocation')
    graphics.extend(bytes([255]) * ((allocation - used) * 16))
    rows.append(row)
graphics_file.write_bytes(graphics)
tilemap_file.write_bytes(bytes([32, len(rows)]) + bytes(value for row in rows for tile, attrs in row for value in (tile, attrs ^ 8)))
