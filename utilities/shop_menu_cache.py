import csv
import sys
from pathlib import Path
from BugTools.bvm.strings import parse_charmap

build = Path(sys.argv[1])
with open('script/charmap.txt') as stream:
    encode, _ = parse_charmap(stream)
with open('script/bugvm_strings_system.csv') as stream:
    strings = {row['Label']: row['English'] for row in csv.DictReader(stream)}
font = (build/'component/mainscript/themes/normal/font_vwf.2bpp').read_bytes()
metrics = (build/'component/mainscript/themes/normal/metrics.metrics').read_bytes()
fields = [('302', 12), ('35A', 6), ('35F', 6), ('364', 6), ('510', 6),
          ('561', 12), ('A6F', 12), ('D34', 6), ('E66', 8), ('F77', 12),
          ('10E0', 12), ('1F49', 18), ('1FA1', 18), ('2018', 18),
          ('207A', 18), ('2127', 5), ('219D', 5), ('2213', 6),
          ('225D', 12), ('258E', 8), ('2645', 18), ('ShoppingTotal', 5),
          ('ShoppingEquals', 1), ('ShoppingEmpty', 10)]
auction_fields = [
    ('339', 6), ('343', 11), ('34E', 6), ('12EF', 6),
    ('133B', 5), ('13A4', 8), ('1AB3', 8), ('2B7E', 13),
    ('30D3', 10), ('2F77', 13), ('AuctionMove', 4), ('AuctionUp', 3),
    ('AuctionDown', 4), ('AuctionBid', 3), ('AuctionQuit', 4), ('1569_0', 6),
    ('15BC_0', 9), ('15D7_0', 8), ('15D7_1', 8), ('1637_0', 7),
    ('1637_1', 5), ('1694_0', 3), ('16A4_0', 1), ('16A4_1', 7),
    ('16ED_0', 10), ('16ED_1', 4), ('170B_0', 11), ('1762_0', 3),
    ('176D_0', 1), ('176D_1', 7), ('185A_0', 12), ('185A_1', 6),
    ('1889_0', 10), ('1889_1', 9), ('1991_0', 10), ('1991_1', 11),
    ('27DF_0', 8), ('27DF_1', 1), ('2846_0', 8), ('2846_1', 1),
    ('28C2_0', 8), ('2C97_0', 9), ('2C97_1', 1), ('2CD0_0', 12),
    ('2E30_0', 13), ('AuctionPadding69', 1), ('2E6A_0', 10), ('2E8B_0', 7),
    ('2EB9_0', 8), ('2EB9_1', 1), ('2EFB_0', 9),
    ('15BC_1', 9), ('2E6A_1', 9),
]
strings['STR_F3_AuctionPadding69'] = ''
for label, tiles in auction_fields:
    if '_' in label and label.rsplit('_', 1)[-1].isdigit():
        key, part = label.rsplit('_', 1)
        strings['STR_F3_'+label] = strings['STR_F3_'+key].split('\\')[int(part)]
fields.extend(auction_fields)
for label, tiles in [('1DE1', 15), ('1E01', 5), ('277C', 2), ('278F', 4),
                     ('27A6', 4), ('27BB', 4), ('27CF', 3), ('27E5', 5)]:
    strings['STR_F3_Browser'+label] = strings['STR_F0_'+label]
    fields.append(('Browser'+label, tiles))
strings['STR_F3_BrowserBlank'] = ''
fields.append(('BrowserBlank', 1))
with open('script/bugvm_strings_npc.csv') as stream:
    trading = {row['Label']: row['English'] for row in csv.DictReader(stream)}
for label in ['88A', '8B0', '8D8', '902']:
    lines = []
    for paragraph in trading['STR_89_'+label].split('\\'):
        line = ''
        for word in paragraph.split():
            candidate = (line+' '+word).strip()
            if line and sum(metrics[c] for c in encode(candidate)) > 96:
                lines.append(line)
                line = word
            else:
                line = candidate
        lines.append(line)
    if len(lines) > 2:
        raise ValueError('Trading help exceeds two rows: '+label)
    for row in range(2):
        key = 'Trading'+label+'_'+str(row)
        strings['STR_F3_'+key] = lines[row] if row < len(lines) else ''
        fields.append((key, 18))
for index, suffix in enumerate(['B7', 'DA']):
    text = strings['STR_12A_'+suffix]
    for section, label in [('C5', ['1C5', '1E8'][index]),
                           ('C6', ['1C5', '1E8'][index]),
                           ('C7', ['1C5', '1E8'][index])]:
        if strings['STR_'+section+'_'+label] != text:
            raise ValueError('Link status strings must match: '+section)
    key = 'LinkProgress'+str(index)
    strings['STR_F3_'+key] = text
    fields.append((key, 18))
while len(fields) < 96:
    label = 'AuctionPadding'+str(len(fields))
    strings['STR_F3_'+label] = ''
    fields.append((label, 1))
names = []
for version in ['alpha', 'beta']:
    with open('versions/'+version+'/script/encounters.csv') as stream:
        names.append([row['English'] for row in csv.DictReader(stream) if row['Label'].startswith('NAME_')][:31])
if names[0] != names[1]:
    raise ValueError('Auction bidder names must match between versions')
for index, name in enumerate(names[0]):
    label = 'AuctionBidder'+str(index)
    strings['STR_F3_'+label] = name
    fields.append((label, 10))

records = bytearray()
for label, tiles in fields:
    codes = encode(strings['STR_F3_'+label].rstrip())
    if sum(metrics[code] for code in codes) > tiles*8:
        raise ValueError(f'Shopping text exceeds its field: {label}')
    record = bytearray([255])*512
    record[:16] = bytes([tiles])+bytes(15)
    x = 0
    for code in codes:
        glyph = font[((code+128)&255)*16:((code+128)&255)*16+16]
        for y in range(8):
            for px in range(min(8, tiles*8-x)):
                offset = 16+((x+px)//8)*16+y*2
                mask = 1 << (7-(x+px)%8)
                for plane in range(2):
                    bit = (glyph[y*2+plane] >> (7-px)) & 1
                    record[offset+plane] = (record[offset+plane] & ~mask) | (mask if bit else 0)
        x += metrics[code]
    records.extend(record)
link_a = records[94*512+16:94*512+304]
link_b = records[95*512+16:95*512+304]
for tile in range(18):
    if tile not in [1, 2, 3, 14, 15, 16] and link_a[tile*16:tile*16+16] != link_b[tile*16:tile*16+16]:
        raise ValueError('Link animation changed outside its reserved tile positions')
output = build/'component/shopping/text.bin'
output.parent.mkdir(parents=True, exist_ok=True)
output.write_bytes(records)
