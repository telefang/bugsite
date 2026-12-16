import csv
import re
import sys
from pathlib import Path
from BugTools.bvm.strings import parse_charmap
from BugTools.btmap.passes import read_btmap, serialize_tilemap

catalog, font_file, metrics_file, charmap_file, key_file, chip_file, chip_script, item_script, vaccine_map, chip_map, key_map, output = map(Path, sys.argv[1:])
with catalog.open() as stream:
    strings = {row['Label']: row['English'] for row in csv.DictReader(stream)}
with charmap_file.open() as stream:
    encode, _ = parse_charmap(stream)
font = font_file.read_bytes()
metrics = metrics_file.read_bytes()
def bitmap(text, tiles, shift=0):
    codes = encode(text)
    width = sum(metrics[code] for code in codes)
    if shift < 0 or shift + width > tiles*8:
        raise ValueError(f'Text exceeds its allocated tiles: {text}')
    result = bytearray([255]) * (tiles*16)
    x = shift
    for code in codes:
        glyph = font[((code+128)&255)*16:((code+128)&255)*16+16]
        for y in range(8):
            for px in range(min(8, tiles*8-x)):
                offset = ((x+px)//8)*16+y*2
                mask = 1 << (7-(x+px)%8)
                for plane in range(2):
                    bit = (glyph[y*2+plane] >> (7-px)) & 1
                    result[offset+plane] = (result[offset+plane] & ~mask) | (mask if bit else 0)
        x += metrics[code]
    return result

def descriptions(source):
    script = source.read_text()
    blocks = dict(re.findall(r'(?m)^(\.[^\s;]+)\s*\n(.*?)(?=^\.[^\s;]+\s*\n|\Z)', script, re.S))
    dispatch = re.findall(r'INDIR W_MainScript_PortraitID\s+IMMED \$([0-9A-Fa-f]+)\s+CMP_NEQ\s+JMPT [^\n]+\s+JAL ([^\s;]+)', script)
    return {int(index,16): ''.join(strings[key] for key in re.findall(r'DB (STR_[^\s;]+)',blocks[label])) for index,label in dispatch}

def names(source, base):
    with source.open() as stream:
        return {(int(row['Label'].split('_')[-1],16)-base)//64:row['English'] for row in csv.DictReader(stream)}

output.mkdir(parents=True, exist_ok=True)
key_names = names(key_file, 0x2030)
chip_names = names(chip_file, 0x30)
key_descriptions = descriptions(item_script)
chip_descriptions = descriptions(chip_script)
footer = bytearray()
footer_maps = bytearray()
for kind, ids, name_map, desc_map, base_map, left, right, category in [
    ('vaccine',range(50),key_names,key_descriptions,vaccine_map,8,17,'ItemTools'),
    ('chips',range(41),chip_names,chip_descriptions,chip_map,10,15,'ItemChips'),
    ('keys',range(51,68),key_names,key_descriptions,key_map,8,16,'ItemPasswords')]:
    records = bytearray()
    for index in ids:
        record = bytearray([255])*1024
        if index:
            record[:208] = bitmap(name_map[index],13)
            lines = desc_map[index].split('\\')
            if len(lines)>2:
                raise ValueError(f'Item {index} description exceeds two lines')
            for line,text in enumerate(lines):
                start = 256+line*288
                record[start:start+288] = bitmap(text,18)
        records.extend(record)
    (output/(kind+'.bin')).write_bytes(records)
    with base_map.open() as stream:
        grid = read_btmap(stream)
    for y in [1,7]:
        grid[y][18*2:18*2+2]=[0xd6,4]
    for x in range(20):
        grid[16][x*2:x*2+2]=[0x120,3]
    grid[16][5*2:5*2+2]=[0xe0,0]
    grid[16][left*2:left*2+2]=[0xd8,0]
    grid[16][right*2:right*2+2]=[0xd9,0]
    tiles = bytearray([255])*256
    for label,x,width,base in [('ItemTitle',1,32,0x70),(category,left+1,(right-left-1)*8,0x76)]:
        text = strings['STR_127_'+label]
        text_width = sum(metrics[code] for code in encode(text))
        if text_width > width:
            raise ValueError(f'{label} does not fit between the arrows')
        pixel = x*8
        shift = (width-text_width)//2
        count = width//8
        if base+count>0x7e:
            raise ValueError('Item footer overlaps the native prompt tiles')
        tiles[(base-0x70)*16:(base-0x70+count)*16] = bitmap(text,count,shift)
        for tile in range(count):
            column = pixel//8+tile
            grid[16][column*2:column*2+2]=[0x100|((base+tile+128)&255),3]
    footer.extend(tiles)
    footer_rows = bytearray(serialize_tilemap(grid)[2:])
    for index in range(1,len(footer_rows),2):
        footer_rows[index] ^= 8
    footer_maps.extend(footer_rows)
    (output/(kind+'.tmap.bin')).write_bytes(serialize_tilemap(grid[:1]))
(output/'footer.2bpp').write_bytes(footer+footer_maps)
