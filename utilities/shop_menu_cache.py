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
output = build/'component/shopping/text.bin'
output.parent.mkdir(parents=True, exist_ok=True)
output.write_bytes(records)
