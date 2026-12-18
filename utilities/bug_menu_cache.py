import csv
import re
import sys
from pathlib import Path
from BugTools.bvm.strings import parse_charmap
from BugTools.btmap.passes import read_btmap, serialize_tilemap

build = Path(sys.argv[1])
output = build/'component/mobilemenu/bugs'
output.mkdir(parents=True, exist_ok=True)
with open('script/charmap.txt') as stream:
    encode, _ = parse_charmap(stream)
with open('script/bugvm_strings_system.csv') as stream:
    strings = {row['Label']: row['English'] for row in csv.DictReader(stream)}
font = (build/'component/mainscript/themes/normal/font_vwf.2bpp').read_bytes()
metrics = (build/'component/mainscript/themes/normal/metrics.metrics').read_bytes()
def bitmap(text, tiles, center=False):
    codes = encode(text)
    width = sum(metrics[code] for code in codes)
    if width > tiles*8:
        x = 0
        ink_end = 0
        for code in codes:
            glyph = font[((code+128)&255)*16:((code+128)&255)*16+16]
            for px in range(8):
                if any(((glyph[y*2] >> (7-px)) & 1) + 2*((glyph[y*2+1] >> (7-px)) & 1) != 3 for y in range(8)):
                    ink_end = max(ink_end, x+px+1)
            x += metrics[code]
        if center or ink_end > tiles*8:
            raise ValueError(f'Text exceeds its field: {text}')
    result = bytearray([255])*(tiles*16)
    x = (tiles*8-width)//2 if center else 0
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
for kind, source, start in [('lineup','bug_lineup',0),('party','bug_party',0),('chip','c05',0),('moves','c06',64)]:
    if source.startswith('c0'):
        raw = Path('script/unknown_res/'+source+'.bin').read_bytes()
        w,h = raw[:2]
        grid = [list(raw[2+y*w*2:2+(y+1)*w*2]) for y in range(h)]
        for row in grid:
            for i in range(0,len(row),2):
                row[i] |= 0x100 if row[i+1]&8 else 0
                row[i+1] &= 0xf7
    else:
        with open('component/mobilemenu/'+source+'/tilemap.btmap.csv') as stream:
            grid = read_btmap(stream)
    block = bytearray([255])*1536
    cursor = start
    def clear(x,y,count,palette=7):
        for col in range(x,x+count):
            grid[y][col*2:col*2+2] = [0x120,palette]
    def draw(key,x,y,tiles,palette=7,center=False):
        global cursor
        text = strings['STR_127_'+key]
        if cursor+tiles>96:
            raise ValueError('Bug menu static labels exceed their atlas')
        block[cursor*16:(cursor+tiles)*16] = bitmap(text,tiles,center)
        for i in range(tiles):
            grid[y][(x+i)*2:(x+i)*2+2] = [0x100|((cursor+i+128)&255),palette]
        cursor += tiles
    footer_palette = 3 if kind == 'lineup' else 5
    divider = 6 if kind in ('lineup','party') else 5
    for x in range(20):
        if x != divider:
            clear(x,16,1,footer_palette)
    draw('BugsTitle' if kind in ('lineup','party') else 'ChipTitle' if kind=='chip' else 'MovesTitle',0,16,divider,palette=footer_palette,center=True)
    left,right = (10,16) if kind in ('lineup','party') else (7,18)
    grid[16][left*2:left*2+2] = [0xd8,0]
    grid[16][right*2:right*2+2] = [0xd9,0]
    draw('LineupTitle' if kind=='lineup' else 'PartyTitle' if kind=='party' else 'SwitchBug',left+1,16,right-left-1,palette=footer_palette,center=True)
    if kind=='lineup':
        for y,key in [(12,'BugsSelect'),(13,'BugsSwitch')]:
            clear(2,y,13,0)
            cursor += 2
            draw(key,4,y,11,palette=0)
        grid[12][4:6] = [0x1fe,0]
        grid[13][4:8] = [0x10c,0,0x10b,0]
    elif kind=='chip':
        for y,key in [(8,'BugAttack'),(9,'BugDefense'),(10,'BugSpeed'),(11,'BugSpecial'),(12,'BugFriendship')]:
            clear(1,y,7)
            draw(key,1,y,7)
    elif kind=='moves':
        clear(2,7,17)
        clear(2,8,17)
        draw('MoveMaker',2,7,5)
        draw('MovePower',2,8,5)
    if kind != 'moves':
        keys = ['E19','E21','E28','E2E'] if kind in ('lineup','party') else ['28D6','28DD','28E4']
        for key in keys:
            block[cursor*16:(cursor+4)*16] = bitmap(strings['STR_127_'+key],4)
            cursor += 4
    if kind == 'chip':
        draw('BugHP',1,7,2)
    (output/(kind+'.2bpp')).write_bytes(block)
    (output/(kind+'.tmap.bin')).write_bytes(serialize_tilemap(grid))
for kind, source in [('stats_hp','c01'),('stats_parameters','c02'),('stats_moves','c03'),('stats_resistances','c04')]:
    raw = Path('script/unknown_res/'+source+'.bin').read_bytes()
    w,h = raw[:2]
    grid = [list(raw[2+y*w*2:2+(y+1)*w*2]) for y in range(h)]
    for row in grid:
        for i in range(0,len(row),2):
            row[i] |= 0x100 if row[i+1]&8 else 0
            row[i+1] &= 0xf7
    block = bytearray([255])*1536
    cursor = 0
    for y,key in [(5,'StatsMaker'),(6,'StatsChip')]:
        clear(7,y,5)
        draw(key,7,y,5)
    for x in range(20):
        if x != 6:
            clear(x,16,1,3)
    draw('StatsTitle',0,16,6,palette=3,center=True)
    grid[16][16:18] = [0xd8,0]
    grid[16][36:38] = [0xd9,0]
    draw({'stats_hp':'StatsHPExp','stats_parameters':'StatsParameters','stats_moves':'StatsKnownMoves','stats_resistances':'StatsResistances'}[kind],9,16,9,palette=3,center=True)
    if kind == 'stats_hp':
        clear(1,13,7)
        clear(5,14,3)
        clear(13,14,2)
        clear(17,14,2)
        draw('StatsExperience',1,13,7)
        draw('StatsLeft',5,14,3)
        draw('StatsTo',13,14,2)
        draw('StatsUp',17,14,2,center=True)
    elif kind == 'stats_parameters':
        for y,key in [(9,'BugAttack'),(10,'BugDefense'),(11,'BugSpeed'),(12,'BugSpecial'),(13,'BugFriendship')]:
            clear(1,y,7)
            draw(key,1,y,7)
    elif kind == 'stats_moves':
        clear(2,8,9)
        draw('StatsKnownMoves',2,8,9,center=True)
    else:
        clear(3,8,8)
        draw('StatsResistances',3,8,8)
        for x,y,key in [(1,10,'StatsSlashing'),(1,11,'StatsStriking'),(1,12,'BugSpecial'),(1,13,'StatsFire'),(10,10,'StatsWaterIce'),(10,11,'StatsWind'),(10,12,'StatsElectric'),(10,13,'StatsGround')]:
            clear(x,y,6)
            draw(key,x,y,6)
        for y in range(10,14):
            for x in [7,16]:
                grid[y][x*2:x*2+2] = [0x12f,7]
    if kind in ('stats_moves','stats_resistances'):
        unique = []
        offsets = {}
        remap = {}
        for index in range(cursor):
            tile = bytes(block[index*16:(index+1)*16])
            if tile not in offsets:
                offsets[tile] = len(unique)
                unique.append(tile)
            remap[index] = offsets[tile]
        budget = 32 if kind == 'stats_moves' else 56
        if len(unique) > budget:
            raise ValueError(f'{kind} exceeds its one-frame graphics upload budget')
        for row in grid:
            for x in range(0,len(row),2):
                index = (row[x]+128)&255
                if row[x]&0x100 and index in remap:
                    row[x] = 0x100|((remap[index]+128)&255)
        block = bytearray().join(unique)
        block.extend(bytes([255])*(budget*16-len(block)))
    (output/(kind+'.2bpp')).write_bytes(block)
    (output/(kind+'.tmap.bin')).write_bytes(serialize_tilemap(grid))
formation = bytearray()
for kind, source, title, category in [('formation','c0c','FormationTitle',None),('formation_swap','c0d','FormationSwapTitle','LineupTitle'),('formation_reserve','c0e','FormationSwapTitle','PartyTitle')]:
    raw = Path('script/unknown_res/'+source+'.bin').read_bytes()
    w,h = raw[:2]
    grid = [list(raw[2+y*w*2:2+(y+1)*w*2]) for y in range(h)]
    for row in grid:
        for i in range(0,len(row),2):
            row[i] |= 0x100 if row[i+1]&8 else 0
            row[i+1] &= 0xf7
    block = bytearray([255])*1536
    cursor = 0
    grid[15][10:12] = [0xcf,0]
    grid[15][14:16] = [0xd1,0]
    for y in [16,17]:
        clear(0,y,20,5)
        grid[y][14:16] = [0xe0,0]
    draw(title,0,16,7,palette=5,center=True)
    if category:
        grid[16][18:20] = [0xd8,0]
        grid[16][36:38] = [0xd9,0]
        draw(category,10,16,8,palette=5,center=True)
    if kind == 'formation':
        for key in ['3CD5','3CDC','3CE3','3CEA','3CF2']:
            block[cursor*16:(cursor+6)*16] = bitmap(strings['STR_127_'+key],6)
            cursor += 6
        for key in ['4063','406B','4073']:
            block[cursor*16:(cursor+5)*16] = bitmap(strings['STR_127_'+key],5)
            cursor += 5
    elif kind == 'formation_swap':
        draw('4203',1,13,18)
    formation.extend(block[:cursor*16])
    (output/(kind+'.tmap.bin')).write_bytes(serialize_tilemap(grid))
if len(formation)>4096:
    raise ValueError('Formation text exceeds its cache resource')
(output/'formation.2bpp').write_bytes(formation)
script = Path('script/unknown_bvm/de.bvm').read_text()
blocks = dict(re.findall(r'(?m)^(\.[^\s;]+)\s*\n(.*?)(?=^\.[^\s;]+\s*\n|\Z)',script,re.S))
dispatch = re.findall(r'INDIR W_MainScript_PortraitID\s+IMMED \$([0-9A-Fa-f]+)\s+CMP_NEQ\s+JMPT [^\n]+\s+JAL ([^\s;]+)',script)
descriptions = {int(index,16): ''.join(strings[key] for key in re.findall(r'DB (STR_[^\s;]+)',blocks[label])) for index,label in dispatch}
records = bytearray()
for index in range(234):
    record = bytearray([255])*1024
    lines = descriptions.get(index,'').split('\\')
    if len(lines)>3:
        raise ValueError(f'Move {index} has more than three description lines')
    for line,text in enumerate(lines):
        record[line*288:(line+1)*288] = bitmap(text,18)
    records.extend(record)
for bank in range(4):
    (output/f'descriptions_{bank}.bin').write_bytes(records[bank*65536:(bank+1)*65536])
