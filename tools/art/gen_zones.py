#!/usr/bin/env python3
"""Generate the R / C / I zone map art (stage 5): the three empty zones and the
four developed tiers (residential houses, residential apartments + tower,
commercial block, industrial block) as clean top-down pixel art.

Light comes from the top left everywhere: roofs are lit on their left / top
slopes and shaded on the right / bottom, and every raised object drops a
shadow down and to the right onto whatever ground is under it.

Each zone is 24x24 px cut into nine 8x8 FCM chars in footprint order
(TL, T, TR, L, C, R, BL, B, BR). The simulation converts a zone's cells one at
a time as it develops, so the art is laid out to read well half-built too.

The script owns:
  * palette entries ZP_BASE.. (src/assets/palette.asm, the zero-filled range
    above the original 49 colours), between the ">>> gen_zones" markers;
  * the empty-zone block (chars 32-58) and the four tier blocks in
    src/assets/tileset.asm, between ">>> gen_zones" / "<<< gen_zones" markers.
Police, fire, stadium, seaport and power-plant art are not touched.

usage: tools/art/gen_zones.py [--preview out.png]
"""
import os, re, sys
from PIL import Image, ImageDraw

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.normpath(os.path.join(HERE, '..', '..'))
ZP_BASE = 64

# name -> RGB. Muted, slightly warm ramps that sit with the brown / green
# terrain (ground browns ~ (110,80,55), grass (32,160,..)).
PAL = [
    ('lawn_hi', (118, 170, 72)), ('lawn', (88, 144, 58)), ('lawn_sh', (58, 106, 46)),
    ('tree_hi', (92, 168, 70)), ('tree', (46, 120, 52)), ('tree_sh', (26, 78, 40)),
    ('red_hi', (222, 118, 84)), ('red', (176, 74, 58)), ('red_sh', (112, 46, 42)),
    ('slate_hi', (138, 156, 188)), ('slate', (92, 106, 142)), ('slate_sh', (56, 64, 96)),
    ('brn_hi', (204, 156, 100)), ('brn', (152, 106, 66)), ('brn_sh', (96, 66, 46)),
    ('wall', (236, 226, 198)), ('wall_sh', (178, 166, 140)),
    ('pave_hi', (196, 194, 184)), ('pave', (156, 154, 148)), ('pave_sh', (108, 108, 106)),
    ('asph', (74, 76, 82)), ('asph_sh', (50, 52, 58)), ('line', (226, 226, 214)),
    ('con_hi', (218, 216, 206)), ('con', (176, 174, 168)), ('con_sh', (124, 124, 122)),
    ('gls_hi', (156, 206, 236)), ('gls', (84, 144, 204)), ('gls_sh', (42, 82, 142)),
    ('awn_r', (212, 62, 52)), ('awn_w', (242, 240, 230)), ('awn_g', (62, 162, 92)), ('awn_b', (64, 112, 204)),
    ('met_hi', (176, 186, 196)), ('met', (124, 134, 148)), ('met_sh', (78, 84, 98)),
    ('rust', (168, 88, 48)), ('brick', (152, 72, 52)), ('brick_sh', (100, 46, 36)),
    ('tank_hi', (232, 234, 238)), ('tank', (190, 196, 204)), ('tank_sh', (128, 134, 144)),
    ('dirt', (152, 126, 92)), ('dirt_sh', (114, 94, 70)), ('smoke', (206, 206, 202)),
    ('pool', (72, 176, 222)), ('hazard', (232, 200, 64)), ('car_r', (200, 50, 50)), ('car_b', (50, 90, 200)),
    ('lot_r', (150, 188, 102)), ('lot_r_sh', (124, 160, 84)),
    ('lot_c', (150, 164, 186)), ('lot_c_sh', (122, 136, 160)),
    ('lot_i', (178, 150, 110)), ('lot_i_sh', (146, 120, 88)),
    ('edge', (232, 232, 224)), ('edge_sh', (96, 96, 92)), ('ink', (28, 30, 34)),
    ('badge_r', (56, 128, 56)), ('badge_c', (48, 88, 168)), ('badge_i', (176, 104, 40)),
    # building variants (tools/art/gen_zonevar.py)
    ('win', (44, 56, 78)), ('win_lit', (238, 214, 126)),
    ('cream_hi', (240, 226, 186)), ('cream', (214, 194, 150)), ('cream_sh', (156, 138, 104)),
    ('grn_hi', (130, 178, 140)), ('grn', (90, 138, 104)), ('grn_sh', (58, 96, 72)),
    ('teal_hi', (150, 228, 216)), ('teal', (66, 166, 168)), ('teal_sh', (34, 100, 110)),
    ('sign_y', (246, 198, 44)), ('orange', (232, 132, 44)), ('purple', (142, 92, 172)),
    ('sand', (212, 194, 148)), ('sand_sh', (166, 150, 112)), ('white', (250, 250, 244)),
    ('blk_hi', (110, 114, 124)), ('blk', (72, 74, 84)), ('blk_sh', (44, 46, 54)),
    # forest canopy (tools/art/gen_trees.py)
    ('fol_ol', (10, 50, 18)), ('fol_dk', (18, 82, 26)), ('fol_sh', (28, 112, 34)),
    ('fol', (42, 146, 40)), ('fol_lt', (86, 186, 50)), ('fol_hi', (150, 220, 82)),
    ('fol_gnd', (76, 54, 34)),
]
NAMES = [n for n, _ in PAL]
C = {n: ZP_BASE + i for i, n in enumerate(NAMES)}
RGB = {ZP_BASE + i: rgb for i, (n, rgb) in enumerate(PAL)}
assert ZP_BASE + len(PAL) <= 256

# Shadow: what each ground colour turns into under a cast shadow.
SHADE = {}
for a, b in [('lawn_hi', 'lawn_sh'), ('lawn', 'lawn_sh'), ('pave_hi', 'pave_sh'), ('pave', 'pave_sh'),
             ('asph', 'asph_sh'), ('line', 'pave_sh'), ('con_hi', 'con_sh'), ('con', 'con_sh'),
             ('dirt', 'dirt_sh'), ('lot_r', 'lot_r_sh'), ('lot_c', 'lot_c_sh'), ('lot_i', 'lot_i_sh'),
             ('tree_hi', 'tree_sh'), ('tree', 'tree_sh'), ('wall', 'wall_sh'), ('met', 'met_sh'),
             ('met_hi', 'met'), ('tank', 'tank_sh'), ('tank_hi', 'tank'),
             ('sand', 'sand_sh'), ('grn', 'grn_sh'), ('cream', 'cream_sh')]:
    SHADE[C[a]] = C[b]


class Pic:
    def __init__(s, ground):
        s.im = Image.new('L', (24, 24), C[ground])
        s.d = ImageDraw.Draw(s.im)

    def px(s, x, y, c):
        if 0 <= x < 24 and 0 <= y < 24:
            s.im.putpixel((x, y), C[c])

    def rect(s, x0, y0, x1, y1, c):
        s.d.rectangle([x0, y0, x1, y1], fill=C[c])

    def shadow_rect(s, x0, y0, x1, y1, h=1):
        """Cast shadow of a box (x0..x1, y0..y1) of height h: down-right."""
        for y in range(y0 + 1, y1 + h + 1):
            for x in range(x0 + 1, x1 + h + 1):
                if x0 <= x <= x1 and y0 <= y <= y1:
                    continue
                if 0 <= x < 24 and 0 <= y < 24:
                    v = s.im.getpixel((x, y))
                    s.im.putpixel((x, y), SHADE.get(v, v))

    def shadow_circle(s, cx, cy, r, h=1):
        for y in range(24):
            for x in range(24):
                ins = (x - cx) ** 2 + (y - cy) ** 2 <= r * r + r
                sh = (x - cx - h) ** 2 + (y - cy - h) ** 2 <= r * r + r
                if sh and not ins:
                    v = s.im.getpixel((x, y))
                    s.im.putpixel((x, y), SHADE.get(v, v))

    # ---- objects ------------------------------------------------------------
    def tree(s, cx, cy, r=2):
        s.shadow_circle(cx, cy, r, 1)
        for y in range(cy - r, cy + r + 1):
            for x in range(cx - r, cx + r + 1):
                dd = (x - cx) ** 2 + (y - cy) ** 2
                if dd <= r * r + r:
                    lit = (x - cx) + (y - cy) < 0
                    edge = (x - cx) + (y - cy) >= r
                    s.px(x, y, 'tree_sh' if edge else ('tree_hi' if lit else 'tree'))

    def house(s, x0, y0, w, h, roof):
        """Gable roof, ridge vertical: left slope lit, right slope shaded."""
        s.shadow_rect(x0, y0, x0 + w - 1, y0 + h - 1, 1)
        mid = x0 + w // 2
        for y in range(y0, y0 + h):
            for x in range(x0, x0 + w):
                if x < mid:
                    c = roof + '_hi'
                elif x == mid and w % 2:
                    c = roof
                else:
                    c = roof + '_sh'
                s.px(x, y, c)
        s.px(x0, y0 + h - 1, roof)            # eave corner detail
        s.px(x0 + w - 1, y0, roof)

    def flat_roof(s, x0, y0, x1, y1, h, base='con', parapet=True):
        s.shadow_rect(x0, y0, x1, y1, h)
        s.rect(x0, y0, x1, y1, base)
        if parapet:
            s.d.line([x0, y0, x1, y0], fill=C[base + '_hi'])
            s.d.line([x0, y0, x0, y1], fill=C[base + '_hi'])
            s.d.line([x0, y1, x1, y1], fill=C[base + '_sh'])
            s.d.line([x1, y0, x1, y1], fill=C[base + '_sh'])

    def ac(s, x, y):
        s.px(x, y, 'met_hi'); s.px(x + 1, y, 'met'); s.px(x, y + 1, 'met'); s.px(x + 1, y + 1, 'met_sh')

    def car(s, x, y, c, vertical=False):
        if vertical:
            s.px(x, y, c); s.px(x, y + 1, 'gls_sh'); s.px(x, y + 2, c)
        else:
            s.px(x, y, c); s.px(x + 1, y, 'gls_sh'); s.px(x + 2, y, c)

    def tank(s, cx, cy, r):
        s.shadow_circle(cx, cy, r, 1)
        for y in range(cy - r, cy + r + 1):
            for x in range(cx - r, cx + r + 1):
                dd = (x - cx) ** 2 + (y - cy) ** 2
                if dd <= r * r + r // 2:
                    t = (x - cx) + (y - cy)
                    c = 'tank_hi' if t < -r // 2 else ('tank_sh' if t > r // 2 else 'tank')
                    s.px(x, y, c)
        s.px(cx, cy, 'met')

    def letter(s, ch, badge):
        """Small dark badge with a white 3x5 letter in the centre cell."""
        s.rect(9, 9, 14, 15, badge)
        s.d.line([9, 15, 14, 15], fill=C['ink'])
        s.d.line([14, 9, 14, 15], fill=C['ink'])
        glyph = {'R': ["110", "101", "110", "101", "101"],
                 'C': ["011", "100", "100", "100", "011"],
                 'I': ["111", "010", "010", "010", "111"]}[ch]
        for gy, row in enumerate(glyph):
            for gx, b in enumerate(row):
                if b == '1':
                    s.px(10 + gx, 10 + gy, 'awn_w')

    def border(s):
        s.d.rectangle([0, 0, 23, 23], outline=C['edge'])
        s.d.line([1, 23, 23, 23], fill=C['edge_sh'])
        s.d.line([23, 1, 23, 23], fill=C['edge_sh'])


# ---- the seven zone pictures -------------------------------------------------
def empty_r():
    p = Pic('lot_r')
    for (x, y) in ((3, 3), (12, 3), (20, 3), (3, 19), (12, 19), (20, 19), (3, 11), (20, 11)):
        p.px(x, y, 'lot_r_sh'); p.px(x + 1, y, 'lot_r_sh')         # mown stripes / plot pegs
    for x in range(2, 22, 2):
        p.px(x, 7, 'lot_r_sh'); p.px(x, 16, 'lot_r_sh')
    for y in range(2, 22, 2):
        p.px(7, y, 'lot_r_sh'); p.px(16, y, 'lot_r_sh')
    p.border(); p.letter('R', 'badge_r')
    return p


def empty_c():
    p = Pic('lot_c')
    for x in (4, 8, 15, 19):                                     # faint parking-bay ticks
        p.rect(x, 2, x, 4, 'lot_c_sh'); p.rect(x, 19, x, 21, 'lot_c_sh')
    for y in (6, 17):
        p.d.line([2, y, 21, y], fill=C['lot_c_sh'])
    p.border(); p.letter('C', 'badge_c')
    return p


def empty_i():
    p = Pic('lot_i')
    for x in range(1, 23):                                       # tyre tracks
        if x % 3: p.px(x, 5, 'lot_i_sh'); p.px(x, 18, 'lot_i_sh')
    for (x, y) in ((4, 9), (18, 13), (6, 14), (17, 8), (11, 3), (12, 20)):
        p.px(x, y, 'dirt_sh')
    p.border(); p.letter('I', 'badge_i')
    return p


def res_houses():
    """Tier 1: four small gable-roof houses in the corner cells, yards, trees,
    driveways and a back-garden pool -- every cell reads on its own."""
    p = Pic('lawn')
    for y in range(24):                                         # mown-lawn stripes
        if y % 4 == 0: p.d.line([0, y, 23, y], fill=C['lawn_hi'])
    # driveways (to the road on the zone's lower / outer edge)
    p.rect(5, 6, 6, 7, 'pave'); p.rect(17, 6, 18, 7, 'pave')
    p.rect(5, 21, 6, 23, 'pave'); p.rect(17, 21, 18, 23, 'pave')
    p.house(1, 1, 6, 5, 'red');   p.car(7, 3, 'car_b', True)
    p.house(16, 1, 6, 5, 'slate')
    p.house(1, 16, 6, 5, 'brn')
    p.house(16, 16, 6, 5, 'red'); p.car(21, 21, 'car_r', True)
    # middle row: hedges, garden, pool
    p.rect(9, 9, 14, 13, 'pave_hi'); p.rect(10, 10, 13, 12, 'pool')
    p.tree(11, 3, 2); p.tree(3, 11, 2); p.tree(20, 11, 2); p.tree(11, 20, 2)
    p.d.line([0, 8, 23, 8], fill=C['lawn_sh']); p.d.line([0, 15, 23, 15], fill=C['lawn_sh'])  # fences
    return p


def res_apartments():
    """Tier 2: an apartment block along the top, a tall tower (long shadow),
    a courtyard with trees and a residents' car park."""
    p = Pic('lawn')
    p.rect(0, 15, 9, 23, 'asph')                                # car park
    for x in (1, 4, 7):
        p.d.line([x, 16, x, 18], fill=C['line']); p.d.line([x, 20, x, 22], fill=C['line'])
    p.car(2, 17, 'car_r', True); p.car(5, 20, 'car_b', True); p.car(8, 17, 'awn_w', True)
    p.rect(10, 15, 23, 23, 'pave')                              # plaza
    p.flat_roof(1, 1, 14, 6, 2, 'brn')                          # block: brown roof, stair heads
    for x in (3, 7, 11):
        p.rect(x, 3, x + 1, 4, 'brn_sh'); p.px(x, 3, 'brn_hi')
    p.flat_roof(15, 1, 22, 12, 3, 'con')                        # the tower
    p.rect(17, 3, 20, 5, 'con_sh'); p.rect(17, 3, 19, 4, 'con_hi')   # lift housing
    p.ac(17, 8); p.ac(20, 8)
    p.tree(4, 10, 2); p.tree(10, 10, 2); p.tree(14, 19, 2); p.tree(20, 20, 2)
    p.rect(1, 13, 13, 13, 'pave_hi')                            # footpath
    return p


def com_block():
    """Commercial: a glass office tower, flat-roof shops with AC units and
    striped storefront awnings, and a striped parking lot."""
    p = Pic('pave')
    p.rect(0, 16, 23, 23, 'asph')                               # parking lot
    for x in range(1, 24, 3):
        p.d.line([x, 17, x, 19], fill=C['line']); p.d.line([x, 21, x, 23], fill=C['line'])
    for (x, y, c) in ((2, 18, 'car_r'), (8, 22, 'car_b'), (14, 18, 'awn_w'), (20, 22, 'car_r')):
        p.car(x, y, c, True)
    # shops along the top-left with awnings on their front (south) edge
    p.flat_roof(0, 0, 6, 6, 1, 'con'); p.ac(2, 2)
    p.flat_roof(7, 0, 12, 6, 1, 'brn'); p.ac(9, 2)
    for x in range(0, 13):
        p.px(x, 7, ('awn_r', 'awn_w')[x % 2] if x < 7 else ('awn_g', 'awn_w')[x % 2])
    # second row of shops
    p.flat_roof(0, 9, 7, 13, 1, 'con'); p.ac(4, 10)
    for x in range(0, 8):
        p.px(x, 14, ('awn_b', 'awn_w')[x % 2])
    # office tower on the right: glass, lit left face, deep shadow
    p.shadow_rect(14, 0, 21, 12, 3)
    for y in range(0, 13):
        for x in range(14, 22):
            c = 'gls_hi' if x < 16 else ('gls_sh' if x > 19 else 'gls')
            if y % 3 == 2 and 15 < x < 21: c = 'gls_sh'
            p.px(x, y, c)
    p.rect(16, 4, 19, 6, 'con'); p.ac(16, 4); p.px(19, 6, 'awn_r')   # roof plant + beacon
    p.tree(10, 11, 1)
    return p


def ind_block():
    """Industrial: a corrugated-roof warehouse, a brick smokestack with smoke,
    two storage tanks and a loading yard with trucks and containers."""
    p = Pic('dirt')
    # warehouse (top left, two cells wide): ridged metal roof, lit to the left
    p.shadow_rect(0, 0, 13, 8, 2)
    for y in range(0, 9):
        for x in range(0, 14):
            c = ('met_hi', 'met', 'met', 'met_sh')[x % 4] if y not in (0,) else 'met_hi'
            p.px(x, y, c)
    p.rect(0, 8, 13, 8, 'met_sh')
    for x in (2, 6, 10):                                        # loading doors
        p.rect(x, 9, x + 1, 9, 'hazard')
    # smokestack (top right)
    p.shadow_rect(18, 2, 20, 9, 4)
    p.rect(18, 2, 20, 9, 'brick'); p.d.line([18, 2, 18, 9], fill=C['red'])
    p.d.line([20, 2, 20, 9], fill=C['brick_sh'])
    p.rect(18, 2, 20, 2, 'ink')
    for (x, y) in ((19, 0), (20, 0), (21, 1), (22, 0), (21, 0)):
        p.px(x, y, 'smoke')
    # storage tanks (right column)
    p.tank(18, 14, 3); p.tank(19, 20, 2)
    # loading yard: concrete apron, trucks, containers
    p.rect(0, 12, 13, 23, 'con')
    p.d.line([0, 12, 13, 12], fill=C['hazard'])
    p.rect(1, 14, 4, 15, 'awn_w'); p.rect(1, 14, 1, 15, 'car_b')     # truck
    p.rect(1, 18, 4, 19, 'awn_w'); p.rect(1, 18, 1, 19, 'car_r')
    for (x, y, c) in ((7, 14, 'rust'), (7, 17, 'awn_b'), (10, 14, 'awn_g'), (10, 17, 'rust'), (7, 20, 'awn_r')):
        p.shadow_rect(x, y, x + 2, y + 1, 1)
        p.rect(x, y, x + 2, y + 1, c); p.px(x, y, 'line')
    p.d.line([14, 0, 14, 23], fill=C['dirt_sh'])
    return p


PICS = {
    'empty_r': empty_r, 'empty_c': empty_c, 'empty_i': empty_i,
    'res_houses': res_houses, 'res_apartments': res_apartments,
    'ind_heavy': ind_block, 'com_heavy': com_block,
}


def cells(im):
    out = []
    for cy in range(3):
        for cx in range(3):
            out.append([[im.getpixel((cx * 8 + x, cy * 8 + y)) for x in range(8)] for y in range(8)])
    return out


def asm_block(pics, title):
    lines = [f'        ; >>> gen_zones: {title} (tools/art/gen_zones.py -- do not edit by hand)']
    for name in pics:
        for i, c in enumerate(cells(PICS[name]().im)):
            lines.append(f'        ; {name} cell {i}')
            for row in c:
                lines.append('        .byte ' + ','.join(f'${v:02X}' for v in row))
    lines.append('        ; <<< gen_zones')
    return lines


def replace_between(text, start_pat, end_pat, new_lines):
    a = text.index(start_pat) + len(start_pat)
    a = text.index('\n', a) + 1
    b = text.index(end_pat, a)
    b = text.rindex('\n', 0, b) + 1
    return text[:a] + '\n'.join(new_lines) + '\n' + text[b:]


def write_tileset():
    p = os.path.join(ROOT, 'src/assets/tileset.asm')
    t = open(p).read()
    t = replace_between(t, '; residential zone cells (chars 32-40)', 'tileset_zones_end:',
                        asm_block(['empty_r'], 'residential empty zone (chars 32-40)')
                        + ['; commercial zone cells (chars 41-49)'] + asm_block(['empty_c'], 'commercial empty zone')
                        + ['; industrial zone cells (chars 50-58)'] + asm_block(['empty_i'], 'industrial empty zone'))
    # The four developed-tier blocks (tileset_residential_houses .. _commercial_heavy)
    # hold building-variant pictures now: tools/art/gen_zonevar.py writes them.
    open(p, 'w').write(t)


def write_palette():
    p = os.path.join(ROOT, 'src/assets/palette.asm')
    t = open(p).read()
    for plane in range(3):
        vals = [RGB[ZP_BASE + i][plane] for i in range(len(PAL))]
        body = [f'        ; >>> gen_zones: zone art colours {ZP_BASE}..{ZP_BASE + len(PAL) - 1} (tools/art/gen_zones.py)']
        if plane == 0:
            body += [f'        ; {ZP_BASE + i}: {n}' for i, n in enumerate(NAMES)]
        body += [f'        .fill {ZP_BASE} - 49, 0']
        body += [f'        #PB {v}' for v in vals]
        body += [f'        .fill 256 - {ZP_BASE + len(PAL)}, 0', '        ; <<< gen_zones']
        blk = '\n'.join(body) + '\n'
        m = re.search(r'        ; >>> gen_zones.*?; <<< gen_zones\n', t, re.S)
        # replace the plane-th occurrence of either a generated block or the plain fill
        occ = [mm for mm in re.finditer(r'(        ; >>> gen_zones.*?; <<< gen_zones\n)|(        \.fill 256 - 49, 0\n)', t, re.S)]
        mm = occ[plane]
        t = t[:mm.start()] + blk + t[mm.end():]
    open(p, 'w').write(t)


def preview(path):
    order = ['empty_r', 'res_houses', 'res_apartments', 'empty_c', 'com_heavy', 'empty_i', 'ind_heavy']
    sheet = Image.new('RGB', (len(order) * 28 + 4, 28), (110, 80, 55))
    for i, n in enumerate(order):
        im = PICS[n]().im
        rgb = Image.new('RGB', (24, 24))
        rgb.putdata([RGB[v] for v in (im.get_flattened_data() if hasattr(im, "get_flattened_data") else im.getdata())])
        sheet.paste(rgb, (4 + i * 28, 2))
    sheet.resize((sheet.width * 6, sheet.height * 6), Image.NEAREST).save(path)


if __name__ == '__main__':
    if '--preview' in sys.argv:
        preview(sys.argv[sys.argv.index('--preview') + 1])
    else:
        import gen_zonevar                  # palette, empty zones, then every building variant
        gen_zonevar.main()
