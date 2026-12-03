#!/usr/bin/env python3
"""Generate src/assets/buildings.asm: FCM char bitmaps for the stadium and seaport
map buildings, disaster cells and the evaluation icon (the airport has its own
generator, gen_airport.py) (the toolbar icons for them already exist in
ui_tiles.asm and are NOT touched here).

The art is drawn with simple shapes in this game's palette indices (see
src/assets/palette.asm), cut into 8x8 FCM chars in footprint order
(char = base + dy*cols + dx, the same order structures.asm stamps cells in) and
written as one disk asset ("bldgart") that the boot loader DMAs straight into
char RAM at BLDG_CHAR_BASE.

usage: tools/art/gen_buildings.py [--preview out.png]
"""
import os, re, sys
from PIL import Image, ImageDraw

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.normpath(os.path.join(HERE, '..', '..'))

# Palette indices used below (names from src/assets/palette.asm).
BLACK, GRASS, DKGREEN, ROAD, YELLOW, RESGREEN, BLUE, ORANGE = 0, 2, 3, 5, 6, 7, 8, 9
DKGRAY, LTGRAY, RED, CYAN, WHITE = 11, 12, 13, 14, 15
WATER, WATER_DK, WATER_LT = 24, 25, 26
ASPHALT, LANE, WOOD = 32, 33, 36
LTBLUE, LTGREEN, CORAL, DKRED, MIDGRAY, LTORANGE, BROWN, CREAM, CREAM_SH, LTYELLOW, DKYELLOW, TAN = range(37, 49)


def stadium():
    """4x4 cells (32x32): oval bowl of stands around a pitch."""
    im = Image.new('L', (32, 32), GRASS)
    d = ImageDraw.Draw(im)
    d.ellipse([0, 1, 31, 30], fill=DKGRAY)                 # outer wall
    d.ellipse([1, 2, 30, 29], fill=MIDGRAY)                # concourse
    d.ellipse([3, 4, 28, 27], fill=RED)                    # upper seats
    d.ellipse([5, 6, 26, 25], fill=BLUE)                   # lower seats
    d.ellipse([7, 8, 24, 23], fill=WHITE)                  # pitch wall
    d.rectangle([9, 10, 22, 21], fill=RESGREEN)            # pitch
    d.rectangle([9, 10, 22, 21], outline=WHITE)
    d.line([15, 10, 15, 21], fill=WHITE)                   # halfway line
    d.ellipse([13, 13, 18, 18], outline=WHITE)             # centre circle
    d.rectangle([9, 13, 10, 18], outline=WHITE)            # goal boxes
    d.rectangle([21, 13, 22, 18], outline=WHITE)
    for x, y in ((1, 1), (30, 1), (1, 30), (30, 30)):     # floodlight masts
        d.rectangle([x - 1, y - 1, x, y], fill=LTYELLOW)
    return im, 4, 4


def seaport():
    """4x4 cells (32x32): warehouses, container stacks, a gantry crane and the quay."""
    im = Image.new('L', (32, 32), LTGRAY)
    d = ImageDraw.Draw(im)
    d.rectangle([0, 0, 31, 31], outline=MIDGRAY)
    # Two warehouses along the top (orange roofs with a shaded ridge).
    for x0 in (1, 17):
        d.rectangle([x0, 1, x0 + 13, 10], fill=ORANGE)
        d.rectangle([x0, 6, x0 + 13, 10], fill=BROWN)
        d.line([x0, 5, x0 + 13, 5], fill=LTORANGE)
        d.rectangle([x0 + 5, 8, x0 + 8, 10], fill=DKGRAY)  # loading door
    # Container stacks.
    cols = (RED, BLUE, YELLOW, RESGREEN, ORANGE, CYAN)
    for i in range(6):
        x = 2 + i * 5
        d.rectangle([x, 13, x + 3, 15], fill=cols[i % 6])
        d.rectangle([x, 17, x + 3, 19], fill=cols[(i + 3) % 6])
        d.line([x, 16, x + 3, 16], fill=DKGRAY)
    # Gantry crane straddling the quay.
    d.rectangle([5, 21, 26, 22], fill=YELLOW)
    d.line([6, 21, 6, 27], fill=DKYELLOW)
    d.line([25, 21, 25, 27], fill=DKYELLOW)
    d.rectangle([14, 23, 17, 24], fill=DKGRAY)            # trolley + spreader
    # Quay edge: timber deck and bollards.
    d.rectangle([0, 28, 31, 31], fill=WOOD)
    d.line([0, 28, 31, 28], fill=TAN)
    d.line([0, 31, 31, 31], fill=BROWN)
    for x in range(3, 32, 7):
        d.rectangle([x, 29, x + 1, 30], fill=BLACK)
    return im, 4, 4


# The airport (16x16 cells since stage 6) has its own generator and disk asset:
# tools/art/gen_airport.py -> src/assets/airport.asm ("airport").


def disasters():
    """6x1 cells: fire (two flicker frames), flood water, tornado funnel, monster,
    radiation. Order = FIRE_CELL_A, FIRE_CELL_B, FLOOD_CELL, TORNADO_CELL,
    MONSTER_CELL, RADIATION_CELL (platform.asm)."""
    GROUND = 16
    im = Image.new('L', (48, 8), DKGRAY)
    d = ImageDraw.Draw(im)
    for f, x0 in ((0, 0), (1, 8)):
        d.rectangle([x0, 6, x0 + 7, 7], fill=BLACK)                       # charred base
        tips = ((1, 2), (3, 0), (5, 1), (6, 3)) if f == 0 else ((1, 1), (2, 3), (4, 0), (6, 2))
        for tx, ty in tips:                                            # flame tongues
            d.polygon([(x0 + tx - 1, 6), (x0 + tx, ty), (x0 + tx + 1, 6)], fill=RED)
        d.polygon([(x0 + 2, 6), (x0 + 3 + f, 2), (x0 + 5, 6)], fill=ORANGE)
        d.line([x0 + 3, 5, x0 + 4, 4], fill=LTYELLOW)
    d.rectangle([16, 0, 23, 7], fill=WATER)                               # flood
    for y in (1, 4, 6):
        d.line([17 + (y & 1), y, 19 + (y & 1), y], fill=WATER_LT)
        d.line([20, y + 1 if y < 7 else y, 22, y + 1 if y < 7 else y], fill=WATER_DK)
    d.point((18, 3), fill=BROWN)                                       # floating debris
    d.point((21, 5), fill=BROWN)
    d.rectangle([24, 0, 31, 7], fill=GROUND)                              # tornado
    d.polygon([(24, 0), (31, 0), (28, 7), (27, 7)], fill=MIDGRAY)
    d.line([25, 1, 30, 1], fill=LTGRAY)
    d.line([26, 3, 29, 3], fill=LTGRAY)
    d.line([27, 5, 28, 5], fill=DKGRAY)
    d.rectangle([32, 0, 39, 7], fill=GROUND)                              # monster
    d.rectangle([34, 2, 38, 6], fill=RESGREEN)                            # body
    d.rectangle([36, 0, 38, 2], fill=RESGREEN)                            # head
    d.point([(37, 1)], fill=RED)                                       # eye
    d.line([32, 6, 34, 4], fill=RESGREEN)                              # tail
    d.point([(34, 7), (37, 7)], fill=DKGREEN)                          # feet
    d.point([(39, 3), (35, 3)], fill=DKGREEN)                          # claws / spines
    d.rectangle([40, 0, 47, 7], fill=LTYELLOW)                            # radiation
    d.rectangle([40, 0, 47, 7], outline=DKYELLOW)
    d.point([(43, 3), (44, 3), (43, 4), (44, 4)], fill=BLACK)          # trefoil hub
    d.polygon([(42, 1), (45, 1), (44, 2), (43, 2)], fill=BLACK)
    d.polygon([(41, 5), (42, 6), (43, 5), (42, 4)], fill=BLACK)
    d.polygon([(46, 5), (45, 6), (44, 5), (45, 4)], fill=BLACK)
    return im, 6, 1


def eval_icon():
    """2x2 top-strip button (16x16): a report card with a rising bar chart, on
    the same raised chrome as the other top-strip buttons."""
    im = Image.new('L', (16, 16), LTGRAY)
    d = ImageDraw.Draw(im)
    d.line([0, 0, 15, 0], fill=WHITE)
    d.line([0, 0, 0, 15], fill=WHITE)
    d.line([15, 1, 15, 15], fill=BLACK)
    d.line([0, 15, 15, 15], fill=BLACK)
    d.rectangle([3, 2, 12, 13], fill=WHITE, outline=BLACK)
    d.rectangle([6, 1, 9, 2], fill=DKGRAY)                 # clip
    d.rectangle([5, 9, 6, 11], fill=RED)
    d.rectangle([7, 7, 8, 11], fill=YELLOW)
    d.rectangle([9, 4, 10, 11], fill=RESGREEN)
    d.line([4, 12, 11, 12], fill=BLACK)
    return im, 2, 2


BUILDINGS = (('stadium', stadium), ('seaport', seaport), ('disaster', disasters),
             ('evalicon', eval_icon))


def chars_of(im, cols, rows):
    out = []
    px = im.load()
    for dy in range(rows):
        for dx in range(cols):
            out.append(bytes(px[dx * 8 + x, dy * 8 + y] for y in range(8) for x in range(8)))
    return out


def load_palette():
    vals = [int(m.group(1)) for m in re.finditer(r'#PB\s+(\d+)', open(os.path.join(ROOT, 'src/assets/palette.asm')).read())]
    n = len(vals) // 3
    return [(vals[i], vals[n + i], vals[2 * n + i]) for i in range(n)] + [(0, 0, 0)] * (256 - n)


def main():
    lines = [
        ';=======================================================================================',
        '; Stadium / seaport / airport map-building art + disaster cells (disk asset "bldgart").',
        ';',
        '; GENERATED by tools/art/gen_buildings.py -- edit the script, not this file.',
        '; FCM chars (64 bytes, one palette index per pixel), in footprint order per',
        '; building (char = base + dy*cols + dx). The boot loader DMAs the body to',
        '; CHAR_DATA + BLDG_CHAR_BASE*64 (see ui_tile_layout.asm / assets.asm).',
        ';=======================================================================================',
        '',
        '        .cpu "45gs02"',
        '        * = $0000',
        '',
    ]
    total = 0
    for name, fn in BUILDINGS:
        r = fn()
        if isinstance(r, list):
            ch, cols, rows = r, len(r), 1
            lines.append(f'; {name}: {len(ch)} unique tiles (layout table in structures.asm)')
        else:
            im, cols, rows = r
            ch = chars_of(im, cols, rows)
            lines.append(f'; {name}: {cols}x{rows} cells = {len(ch)} chars')
        lines.append(f'bldg_{name}:')
        for k, c in enumerate(ch):
            lines.append(f'        ; {name} cell {k} (dx={k % cols}, dy={k // cols})')
            for y in range(8):
                lines.append('        .byte ' + ','.join(f'${b:02X}' for b in c[y * 8:y * 8 + 8]))
        total += len(ch)
    lines.append('')
    lines.append(f'BLDG_ART_CHARS = {total}')
    open(os.path.join(ROOT, 'src/assets/buildings.asm'), 'w', newline='\n').write('\n'.join(lines) + '\n')
    if '--preview' in sys.argv:
        pal = load_palette()
        out = Image.new('RGB', (32 * 2 + 48 + 16 + 32, 32), (40, 40, 40))
        x = 0
        for name, fn in BUILDINGS:
            im, cols, rows = fn()
            rgb = Image.new('RGB', im.size)
            rgb.putdata([pal[v] for v in im.tobytes()])
            out.paste(rgb, (x, 0))
            x += cols * 8 + 8
        out.resize((out.width * 6, out.height * 6), Image.NEAREST).save(sys.argv[sys.argv.index('--preview') + 1])


if __name__ == '__main__':
    main()
