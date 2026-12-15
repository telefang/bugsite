import csv
import sys
from pathlib import Path
from BugTools.bvm.strings import parse_charmap
from BugTools.btmap.passes import read_btmap, serialize_tilemap

catalog, font_file, metrics_file, charmap_file, user_base, options_base, graphics_file, user_map, options_map, list_base, list_map, numbers_file, mono_font_file = map(Path, sys.argv[1:])
with catalog.open() as stream:
    strings = {row['Label']: row['English'] for row in csv.DictReader(stream)}
with charmap_file.open() as stream:
    encode, _ = parse_charmap(stream)
font = font_file.read_bytes()
mono_font = mono_font_file.read_bytes()
metrics = metrics_file.read_bytes()
def bitmap(codes, pixels, start=0):
    output = bytearray([255]) * ((pixels + 7) // 8 * 16)
    x = start
    for code in codes:
        glyph = font[((code + 128) & 255) * 16:((code + 128) & 255) * 16 + 16]
        for py in range(8):
            for px in range(min(8, pixels - x)):
                offset = ((x + px) // 8) * 16 + py * 2
                mask = 1 << (7 - (x + px) % 8)
                for plane in range(2):
                    bit = (glyph[py*2+plane] >> (7-px)) & 1
                    output[offset+plane] = (output[offset+plane] & ~mask) | (mask if bit else 0)
        x += metrics[code]
    return output
graphics = bytearray()
for screen, source, output in [('user', user_base, user_map), ('options', options_base, options_map), ('list', list_base, list_map)]:
    with source.open() as stream:
        grid = read_btmap(stream)
    block = bytearray([255]) * ((41 if screen == 'list' else 97) * 16)
    def draw(key, x, y, base, palette=7, center=None):
        codes = encode(strings['STR_127_' + key])
        width = sum(metrics[code] for code in codes)
        start = x * 8
        if center is not None:
            if width > center:
                raise ValueError(f'{key}: text exceeds its centered field')
            start += (center - width) // 2
        tile_x = start // 8
        pixel_x = start % 8
        tiles = (pixel_x + width + 7) // 8
        if base < 7 or base-7+tiles > len(block)//16 or tile_x+tiles > len(grid[y])//2:
            raise ValueError(f'{key}: text exceeds its allocated tiles')
        block[(base-7)*16:(base-7+tiles)*16] = bitmap(codes, tiles*8, pixel_x)
        for tile in range(tiles):
            grid[y][(tile_x + tile) * 2] = 0x100 | ((base + tile + 128) & 255)
            grid[y][(tile_x + tile) * 2 + 1] = palette
        return tiles
    if screen == 'user':
        cursor = 7
        for x, y, key in [(7,1,'UserName'),(8,2,'UserSlash'),(7,4,'UserCaught'),(8,5,'UserSlash'),(1,8,'UserVersion'),(1,9,'UserExp'),(5,10,'UserNext'),(13,10,'UserTo')]:
            cursor += draw(key, x, y, cursor)
        if cursor > 0x50:
            raise ValueError('User labels exceed their allocated tiles')
        draw('UserUp', 17, 10, 0x60, center=16)
    elif screen == 'options':
        cursor = 7
        for x, y, key in [(3,2,'OptionsAnimation'),(3,5,'OptionsSpeed')]:
            cursor += draw(key, x, y, cursor)
        if cursor > 0x30:
            raise ValueError('Options labels exceed their allocated tiles')
        draw('OptionsTitle', 0, 16, 0x30, palette=3, center=56)
        for i, key in enumerate(['4C20','4C2C','4C4B','4C62','4C79']):
            draw(key, 11, 18+i, 0x40+i*8, center=32)
    else:
        cursor = 7
        for x, y, key, palette in [(11,2,'BugListSeen',7),(11,4,'BugListCaught',7),(2,8,'BugListNumber',3),(5,8,'BugListName',3),(14,8,'BugListCaughtHeader',3)]:
            cursor += draw(key, x, y, cursor, palette)
        draw('BugListTitle', 0, 16, cursor, palette=3, center=56)
        cursor += 7
        if cursor > 0x30:
            raise ValueError('Bug List labels exceed their allocated tiles')
    graphics.extend(block)
    output.parent.mkdir(parents=True, exist_ok=True)
    output.write_bytes(serialize_tilemap(grid))
if len(graphics) > 4096:
    raise ValueError('Mobile static graphics exceed the upload buffer')
graphics_file.write_bytes(graphics)
mark = encode(strings['STR_127_BugListMark'])
if len(mark) != 1:
    raise ValueError('The Bug List caught marker must occupy one mono-width tile')
mark_offset = ((mark[0]+128)&255)*16
mark_tile = mono_font[mark_offset:mark_offset+16]
numbers = bytearray()
for number in range(170):
    codes = encode(str(number))
    width = sum(metrics[code] for code in codes)
    numbers.extend(bitmap(codes, 24, 23-width))
    numbers.extend(mark_tile)
numbers_file.write_bytes(numbers)
