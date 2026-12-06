#!/usr/bin/env python3
"""Generate src/assets/buildings.asm: FCM char bitmaps for the stadium and seaport
(the seaport's unique chars only, plus src/assets/seaport_layout.asm and
src/shared/seaport_art.asm)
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
    """8x8 cells (64x64): a container port, light from the top left (drop
    shadows to the bottom right). Top to bottom: a railway with a locomotive
    and container wagons; two warehouses and a container stack; the container
    yard; the quay with two ship-to-shore cranes; the harbour basin with a
    moored container ship, a pier and a tug. Drawn on the 8 px grid so repeated
    parts are identical chars: main() keeps only the unique ones and writes the
    layout table (cell -> char)."""
    W = 64
    im = Image.new('L', (W, W), LTGRAY)
    d = ImageDraw.Draw(im)
    box = lambda x0, y0, x1, y1, c: d.rectangle([x0, y0, x1, y1], fill=c)
    CONT = ((RED, DKRED, CORAL), (BLUE, WATER_DK, LTBLUE), (RESGREEN, DKGREEN, LTGREEN),
            (ORANGE, BROWN, LTORANGE), (YELLOW, DKYELLOW, LTYELLOW), (WHITE, MIDGRAY, WHITE))

    def container(x, y, w, k):
        """A container seen from above: top face, lit top edge, shaded side,
        corrugation ribs, a shadow to the right / below."""
        c, sh, hi = CONT[k % len(CONT)]
        box(x + 1, y + 1, x + w, y + 3, DKGRAY)            # shadow
        box(x, y, x + w - 1, y + 2, c)
        d.line([x, y, x + w - 1, y], fill=hi)
        d.line([x, y + 2, x + w - 1, y + 2], fill=sh)
        for rx in range(x + 2, x + w - 1, 2):
            d.point((rx, y + 1), fill=sh)

    # --- row 0: railway (gravel bed, sleepers, two rails) -----------------------------
    box(0, 0, W - 1, 7, MIDGRAY)
    for x in range(0, W, 4):
        d.line([x + 1, 1, x + 1, 6], fill=BROWN)
    d.line([0, 2, W - 1, 2], fill=WHITE)
    d.line([0, 5, W - 1, 5], fill=WHITE)
    # locomotive (cells 2-3): yellow / red body, cab, roof vents, shadow
    box(18, 1, 31, 7, DKGRAY)
    box(17, 0, 30, 6, YELLOW)
    d.line([17, 0, 30, 0], fill=LTYELLOW)
    d.line([17, 6, 30, 6], fill=DKYELLOW)
    box(26, 1, 29, 5, RED)                                  # cab
    d.line([26, 1, 29, 1], fill=CORAL)
    box(19, 2, 24, 4, DKYELLOW)                             # engine hood vents
    for x in (20, 22, 24):
        d.point((x, 3), fill=BLACK)
    # flat wagons with containers (cells 4-5, 6-7: identical)
    for x0 in (32, 48):
        box(x0 + 1, 1, x0 + 15, 7, DKGRAY)
        box(x0, 1, x0 + 14, 6, BROWN)
        container(x0 + 1, 1, 6, 1)
        container(x0 + 8, 1, 6, 0)
        container(x0 + 1, 4, 6, 4) if False else None
    # --- rows 1-2: two warehouses (cells 0-2, 3-5) + a container stack (6-7) ------------
    box(0, 8, W - 1, 23, ASPHALT)
    for x0 in (0, 24):
        box(x0 + 3, 11, x0 + 23, 23, BLACK)                 # shadow
        box(x0 + 1, 9, x0 + 21, 15, LTORANGE)               # roof, lit slope
        box(x0 + 1, 16, x0 + 21, 19, ORANGE)                # roof, shaded slope
        d.line([x0 + 1, 15, x0 + 21, 15], fill=CREAM)       # ridge
        for rx in range(x0 + 3, x0 + 21, 3):                # roof seams
            d.line([rx, 10, rx, 18], fill=TAN)
        box(x0 + 1, 20, x0 + 21, 22, BROWN)                 # front wall
        for dx in (4, 10, 16):                              # loading doors
            box(x0 + dx, 20, x0 + dx + 2, 22, DKGRAY)
        d.line([x0 + 1, 9, x0 + 1, 22], fill=CREAM)         # lit west edge
    for y0 in (8, 16):
        for x0 in (48, 56):
            container(x0, y0 + 1, 7, (x0 // 8 + y0 // 8) % 6)
            container(x0, y0 + 4, 7, (x0 // 8 + y0 // 8 + 3) % 6)
    # --- rows 3-4: container yard (4 tile variants) -----------------------------------
    box(0, 24, W - 1, 39, LTGRAY)
    for cy in (3, 4):
        for cx in range(8):
            v = (cx + cy * 2) % 4
            x0, y0 = cx * 8, cy * 8
            container(x0, y0 + 1, 7, v)
            container(x0, y0 + 4, 7, v + 2)
    d.line([0, 39, W - 1, 39], fill=MIDGRAY)
    # --- row 5: the quay: concrete, yellow edge, bollards ------------------------------
    box(0, 40, W - 1, 47, LTGRAY)
    d.line([0, 46, W - 1, 46], fill=YELLOW)
    d.line([0, 47, W - 1, 47], fill=DKGRAY)
    for x in range(3, W, 8):
        d.point((x, 45), fill=BLACK)
    # --- rows 6-7: the basin --------------------------------------------------------
    box(0, 48, W - 1, W - 1, WATER)
    for y in range(48, W, 4):
        for x in range(0, W, 8):
            d.line([x + (y & 4), y + 1, x + (y & 4) + 2, y + 1], fill=WATER_LT)
    # container ship along the quay (cells 0-4): hull, deck, stacks, bridge
    sx0, sx1, sy0, sy1 = 1, 38, 49, 61
    box(sx0 + 2, sy0 + 2, sx1 + 2, sy1 + 2, WATER_DK)       # shadow on the water
    d.polygon([(sx0, sy0 + 2), (sx0 + 3, sy0), (sx1 - 5, sy0), (sx1, (sy0 + sy1) // 2),
               (sx1 - 5, sy1), (sx0 + 3, sy1), (sx0, sy1 - 2)], fill=DKRED)
    d.line([sx0 + 3, sy0, sx1 - 5, sy0], fill=RED)          # lit gunwale
    box(sx0 + 2, sy0 + 2, sx1 - 6, sy1 - 2, DKGRAY)         # deck
    for i, x in enumerate(range(sx0 + 9, sx1 - 8, 5)):      # container bays
        container(x, sy0 + 2, 4, i)
        container(x, sy0 + 6, 4, i + 3)
    box(sx0 + 2, sy0 + 3, sx0 + 6, sy1 - 3, WHITE)          # bridge (stern)
    d.line([sx0 + 2, sy0 + 3, sx0 + 2, sy1 - 3], fill=CREAM)
    d.line([sx0 + 6, sy0 + 3, sx0 + 6, sy1 - 3], fill=MIDGRAY)
    box(sx0 + 3, sy0 + 5, sx0 + 5, sy0 + 7, LTBLUE)         # bridge windows
    box(sx0 + 3, sy1 - 6, sx0 + 4, sy1 - 5, BLACK)          # funnel
    # ship-to-shore cranes (cells 1 and 3 of the quay): legs on the quay, the
    # boom out over the ship, a trolley hanging over a bay
    for cx in (12, 28):
        box(cx + 1, 41, cx + 6, 47, DKGRAY)                 # shadow
        box(cx, 40, cx + 5, 45, ORANGE)                     # gantry frame
        box(cx + 1, 41, cx + 4, 44, LTGRAY)
        d.line([cx, 40, cx + 5, 40], fill=LTORANGE)
        box(cx + 2, 46, cx + 3, 60, ORANGE)                 # boom over the ship
        d.line([cx + 2, 46, cx + 2, 60], fill=LTORANGE)
        d.line([cx + 4, 47, cx + 4, 61], fill=BLACK)        # its shadow
        box(cx + 1, 52, cx + 4, 54, DKGRAY)                 # trolley
    # pier (cell 6, both rows) with a tug alongside (cell 7)
    box(50, 48, 54, W - 1, BLACK)                           # shadow
    box(49, 48, 53, W - 2, WOOD)
    d.line([49, 48, 49, W - 2], fill=TAN)
    for y in range(49, W - 1, 3):
        d.line([49, y, 53, y], fill=BROWN)
    for y in (52, 60):
        d.point((53, y), fill=BLACK)                        # bollards
    tx, ty = 57, 52                                         # the tug
    box(tx, ty + 1, tx + 6, ty + 10, WATER_DK)
    d.polygon([(tx - 1, ty + 2), (tx + 2, ty - 1), (tx + 5, ty + 2), (tx + 5, ty + 9),
               (tx - 1, ty + 9)], fill=RED)
    box(tx, ty + 3, tx + 3, ty + 6, WHITE)                  # wheelhouse
    d.point((tx + 1, ty + 4), fill=LTBLUE)
    d.point((tx + 2, ty + 8), fill=BLACK)                   # funnel
    return im, 8, 8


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
        elif name == 'seaport':
            # Only the unique chars; the layout table (cell -> char) goes to
            # src/assets/seaport_layout.asm (resident, render.asm) and the
            # count to src/shared/seaport_art.asm (ui_tile_layout.asm).
            im, cols, rows = r
            cells = chars_of(im, cols, rows)
            ch, layout = [], []
            for c in cells:
                if c not in ch:
                    ch.append(c)
                layout.append(ch.index(c))
            lines.append(f'; {name}: {cols}x{rows} cells, {len(ch)} unique chars (seaport_layout.asm)')
            NL = chr(10)
            open(os.path.join(ROOT, 'src/shared/seaport_art.asm'), 'w', newline=NL).write(
                '; GENERATED by tools/art/gen_buildings.py -- seaport art constants.' + NL +
                f'SEAPORT_ART_CHARS       = {len(ch)}      ; unique 8x8 chars in bldgart' + NL)
            tab = ['; GENERATED by tools/art/gen_buildings.py -- the seaport layout:',
                   '; footprint position (dy*8 + dx, the building side plane) -> art char',
                   '; (SEAPORT_CHAR_BASE + this). Resident: render.asm cell_to_char.',
                   'seaport_layout:']
            for y in range(rows):
                tab.append('        .byte ' + ','.join(f'{v:2d}' for v in layout[y * cols:(y + 1) * cols]))
            open(os.path.join(ROOT, 'src/assets/seaport_layout.asm'), 'w', newline=NL).write(NL.join(tab) + NL)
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
        out = Image.new('RGB', (32 + 64 + 48 + 16 + 32, 64), (40, 40, 40))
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
