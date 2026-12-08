#!/usr/bin/env python3
"""Generate the developed-zone building VARIANTS (display only).

The simulation still writes one map value per developed cell (houses,
apartments, commercial, industrial: platform.asm RES_HOUSE / APT / COM_HEAVY /
IND_HEAVY ranges). render.asm cell_to_char picks a LOOK for each developed zone
from a hash of the zone's origin and the land value of its block (see
"zone variants" in render.asm), so a city shows gas stations, strip malls,
shopping malls, offices and skyscrapers, walk-ups, condos and towers, and
warehouses, factories and tank farms instead of one picture per tier.

Same drawing style as gen_zones.py (its Pic helpers, palette and light): light
from the top left, roofs lit left / top and shaded right / bottom, buildings
show a front (south) wall with windows -- one pixel row per storey or two -- and
cast a shadow down-right whose length follows their height.

Output (all generated, do not edit by hand):
  * src/assets/tileset.asm  the four tier blocks (chars RES_HOUSE_CHAR_BASE..
                            +35) hold four of the pictures (slots 0..3);
  * src/assets/zonevar.asm  disk asset "zonevar": the other pictures and the
                            16 single-cell house lots, as 8x8 FCM chars;
  * src/shared/zonevar_art.asm  the slot -> char-id table, the land-value band
                            tables and the region list the loader doubles the
                            asset into (see MEMORY.md "Zone variants").

usage: tools/art/gen_zonevar.py [--preview out.png]
"""
import os, sys
from PIL import Image
import gen_zones as gz
from gen_zones import C, RGB, Pic

ROOT = gz.ROOT

SHADE2 = dict(gz.SHADE)
for a, b in [('lawn_sh', 'tree_sh'), ('pave_sh', 'asph_sh'), ('awn_w', 'pave'), ('con_sh', 'blk'),
             ('dirt_sh', 'brn_sh'), ('hazard', 'brn'), ('pool', 'teal_sh'), ('line', 'pave_sh'),
             ('sand_sh', 'dirt_sh'), ('grn_sh', 'tree_sh'), ('asph_sh', 'blk_sh'), ('car_r', 'red_sh'),
             ('car_b', 'slate_sh'), ('gls_sh', 'slate_sh'), ('lot_c', 'lot_c_sh'), ('blk', 'blk_sh'),
             ('brn', 'brn_sh'), ('red', 'red_sh'), ('slate', 'slate_sh'), ('cream_hi', 'cream'),
             ('white', 'con'), ('tank_sh', 'met_sh'), ('rust', 'brick_sh'), ('awn_r', 'red_sh'),
             ('awn_b', 'slate_sh'), ('awn_g', 'grn_sh'), ('sign_y', 'hazard'), ('orange', 'rust')]:
    SHADE2[C[a]] = C[b]


class VPic(Pic):
    def _shade(s, x, y):
        if 0 <= x < 24 and 0 <= y < 24:
            v = s.im.getpixel((x, y))
            s.im.putpixel((x, y), SHADE2.get(v, v))

    def shadow_rect(s, x0, y0, x1, y1, h=1):
        for y in range(y0 + 1, y1 + h + 1):
            for x in range(x0 + 1, x1 + h + 1):
                if x0 <= x <= x1 and y0 <= y <= y1:
                    continue
                s._shade(x, y)

    def shadow_circle(s, cx, cy, r, h=1):
        for y in range(24):
            for x in range(24):
                ins = (x - cx) ** 2 + (y - cy) ** 2 <= r * r + r
                sh = (x - cx - h) ** 2 + (y - cy - h) ** 2 <= r * r + r
                if sh and not ins:
                    s._shade(x, y)

    def hline(s, x0, x1, y, c):
        for x in range(x0, x1 + 1):
            s.px(x, y, c)

    def vline(s, x, y0, y1, c):
        for y in range(y0, y1 + 1):
            s.px(x, y, c)

    def block(s, x0, y0, x1, y1, wall, roof='con', wcol='wall', win='win', every=2, lit=None,
              parapet=True, shadow=None):
        """A box building: roof x0..x1 / y0..y1, then `wall` rows of front
        (south) wall with a window every `every` px, shadow down-right."""
        h = shadow if shadow is not None else max(1, (wall + 1) // 2 + 1)
        s.shadow_rect(x0, y0, x1, y1 + wall, h)
        s.rect(x0, y0, x1, y1, roof)
        if parapet:
            s.hline(x0, x1, y0, roof + '_hi')
            s.vline(x0, y0, y1, roof + '_hi')
            s.hline(x0, x1, y1, roof + '_sh')
            s.vline(x1, y0, y1, roof + '_sh')
        for r in range(wall):
            y = y1 + 1 + r
            for x in range(x0, x1 + 1):
                c = wcol
                if x == x1:
                    c = wcol + '_sh' if wcol + '_sh' in C else wcol
                elif x > x0 and (x - x0) % every == 1 and r % 2 == 0 or (wall == 1 and x > x0 and (x - x0) % every == 1):
                    c = win
                    if lit and (x * 7 + y * 3) % lit == 0:
                        c = 'win_lit'
                s.px(x, y, c)
        if wall:
            s.hline(x0, x1, y1 + wall, (wcol + '_sh') if wcol + '_sh' in C else wcol)

    def gable(s, x0, y0, w, h, roof, wall=1, wcol='wall', door=None):
        """House: gable roof (ridge vertical, left slope lit) + a front wall row."""
        s.shadow_rect(x0, y0, x0 + w - 1, y0 + h - 1 + wall, 1)
        Pic.house(s, x0, y0, w, h, roof)
        for r in range(wall):
            y = y0 + h + r
            for x in range(x0, x0 + w):
                s.px(x, y, 'wall_sh' if x == x0 + w - 1 else wcol)
            if w >= 4:
                s.px(x0 + 1, y, 'win')
                s.px(x0 + w - 2, y, 'win')
        if door is not None:
            s.px(x0 + door, y0 + h + wall - 1, 'brn_sh')

    def hip(s, x0, y0, w, h, roof, wall=1, wcol='wall'):
        """Hip roof: lit top-left triangle faces, shaded bottom-right."""
        s.shadow_rect(x0, y0, x0 + w - 1, y0 + h - 1 + wall, 1)
        for y in range(y0, y0 + h):
            for x in range(x0, x0 + w):
                dx, dy = x - x0, y - y0
                if dy < min(dx + 1, w - dx) and dy < h // 2 + (h % 2):
                    c = roof + '_hi'
                elif dx < w // 2:
                    c = roof
                else:
                    c = roof + '_sh'
                if dy >= h // 2 and dx < (h - dy):
                    c = roof
                s.px(x, y, c)
        for x in range(x0, x0 + w):
            s.px(x, y0 + h, 'wall_sh' if x == x0 + w - 1 else wcol)
        if w >= 5:
            s.px(x0 + 1, y0 + h, 'win'); s.px(x0 + w - 2, y0 + h, 'win')

    def car(s, x, y, c, vertical=False):
        Pic.car(s, x, y, c, vertical)

    def lot(s, x0, y0, x1, y1, vertical=True, cars=(), base='asph'):
        s.rect(x0, y0, x1, y1, base)
        if vertical:
            for x in range(x0 + 1, x1 + 1, 3):
                s.vline(x, y0, y0 + 1, 'line')
                if y1 - y0 >= 4:
                    s.vline(x, y1 - 1, y1, 'line')
        else:
            for y in range(y0 + 1, y1 + 1, 2):
                s.hline(x0, x0 + 1, y, 'line')
        for (x, y, c) in cars:
            s.car(x, y, c, vertical)


CARS = ('car_r', 'car_b', 'awn_w', 'sign_y', 'awn_g')


# ============================================================================
# Commercial
# ============================================================================
def c_gas():
    """Gas station: pump canopy with a lit sign, kiosk, cars at the pumps."""
    p = VPic('pave')
    p.rect(0, 15, 23, 23, 'asph')                                   # forecourt
    p.hline(0, 23, 15, 'line')
    p.block(1, 1, 9, 7, 2, 'con', 'cream', every=2)                 # kiosk / shop
    p.rect(3, 9, 7, 9, 'win_lit')
    p.rect(2, 3, 4, 4, 'met'); p.ac(6, 3)
    p.tree(13, 3, 2); p.tree(21, 3, 2)
    for (x, y) in ((12, 17), (17, 17)):                             # pump islands
        p.rect(x, y, x + 1, y + 3, 'con_hi'); p.px(x, y + 1, 'car_r'); p.px(x + 1, y + 2, 'car_r')
    p.car(14, 17, 'car_b', True); p.car(19, 18, 'awn_w', True); p.car(3, 19, 'car_r')
    p.shadow_rect(9, 11, 22, 14, 3)                                  # canopy
    p.rect(9, 11, 22, 14, 'white'); p.hline(9, 22, 11, 'awn_r'); p.hline(9, 22, 14, 'con')
    p.rect(10, 12, 12, 13, 'sign_y')
    p.vline(23, 0, 9, 'sign_y'); p.rect(21, 0, 23, 1, 'awn_r')      # price pylon
    return p


def c_diner():
    """Diner + motel: chrome diner with a sign, an L of motel rooms, a pool."""
    p = VPic('pave')
    p.lot(0, 17, 11, 23, True, [(1, 19, 'car_r'), (7, 19, 'car_b')])
    p.block(0, 1, 10, 6, 2, 'met', 'teal', every=2, lit=3)           # diner (chrome + teal)
    p.hline(0, 10, 9, 'awn_r')
    p.rect(2, 2, 4, 3, 'sign_y'); p.px(3, 2, 'awn_r')
    p.block(13, 0, 22, 4, 2, 'red', 'cream', every=2)                # motel, top wing
    p.block(19, 8, 22, 20, 2, 'red', 'cream', every=3)               # motel, side wing
    p.rect(13, 10, 17, 14, 'pave_hi'); p.rect(14, 11, 16, 13, 'pool')
    p.tree(15, 19, 2); p.tree(5, 13, 1)
    p.rect(12, 21, 17, 23, 'asph'); p.car(13, 22, 'awn_g'); p.car(16, 22, 'car_r')
    return p


def c_strip():
    """Strip mall with a cinema marquee: a row of shopfronts with coloured
    awnings along the back, a big parking lot in front."""
    p = VPic('asph')
    p.block(0, 0, 23, 6, 2, 'con', 'cream', every=2, lit=4)
    for i, x0 in enumerate(range(0, 24, 4)):                        # roof seams + AC
        p.vline(x0, 1, 5, 'con_sh') if x0 else None
        p.ac(x0 + 1, 2)
    for x in range(0, 24):                                          # awnings
        p.px(x, 9, (('awn_r', 'awn_w'), ('awn_b', 'awn_w'), ('awn_g', 'awn_w'))[(x // 4) % 3][x % 2])
    p.rect(15, 7, 23, 8, 'purple'); p.hline(16, 22, 7, 'win_lit')     # cinema marquee
    p.hline(0, 23, 10, 'pave')
    p.lot(0, 12, 23, 23, True)
    for (x, y, c) in ((1, 13, 'car_r'), (7, 13, 'car_b'), (10, 13, 'awn_w'), (16, 13, 'sign_y'),
                      (4, 20, 'car_b'), (13, 20, 'car_r'), (19, 20, 'awn_w')):
        p.car(x, y, c, True)
    p.hline(0, 23, 17, 'asph_sh')
    return p


# Hand-edited in TILE-EDIT (tile 211): palette indexes, 24 rows of 24 pixels.
LOW_OFFICE_PIXELS = [
    '01 01 01 01 01 01 01 0F 0F 0F 0F 0F 0F 0F 0F 0F 0F 0F 0F 0F 0F 0F 0F 0F',
    '01 02 02 02 02 02 0F 0B 0B 0B 0B 0B 0B 0B 0B 0B 0B 0B 0B 0B 0B 0B 0B 0F',
    '01 02 02 02 02 0F 0F 0B 21 21 21 21 21 21 21 21 21 21 21 21 21 21 0B 0F',
    '01 02 02 02 0F 0F 0F 0B 21 21 21 21 21 21 21 21 21 21 21 0B 21 21 0B 0F',
    '01 02 02 0F 0F 0F 0F 0B 21 21 21 21 21 21 21 21 21 21 21 21 21 21 0B 0F',
    '01 02 02 0F 0F 0F 0F 0B 21 0B 21 21 0B 0F 0F 0F 0F 0F 0F 0F 0F 0F 0F 0F',
    '01 02 02 0F 0F 0F 0F 0B 21 21 21 21 0B 0F 58 58 21 21 21 21 21 21 21 55',
    '01 02 02 0F 0F 0F 0F 0B 21 0B 21 21 0B 0F 20 21 20 21 20 21 20 21 21 55',
    '01 02 02 0F 0F 0F 0F 0B 21 21 21 21 0B 0F 21 20 21 20 21 20 21 21 22 0B',
    '01 02 02 0F 0F 0F 0F 0B 21 21 21 21 0B 0F 20 05 22 23 23 23 23 0B 0B 0B',
    '01 02 02 0F 0F 0F 0F 0B 21 21 21 21 0B 0F 22 22 20 0B 23 0D 22 22 23 55',
    '01 02 02 0F 0F 0F 0F 0B 21 21 21 21 0B 0F 22 22 22 23 0D 23 23 22 23 55',
    '01 02 02 0F 0F 0F 0F 0B 21 21 0B 21 0B 0F 55 55 55 23 55 04 0B 04 0B 55',
    '01 02 02 0F 0F 0F 0F 0B 21 21 21 21 0B 0F 52 52 52 52 0B 0B 0B 0B 04 0B',
    '01 02 02 0F 0F 0F 0F 56 0F 0F 0F 0F 0F 0F 54 54 56 54 54 0B 0B 04 0B 0B',
    '01 02 02 0F 0F 0F 0F 22 21 22 21 22 21 22 21 21 21 54 54 0B 0B 0B 04 04',
    '01 02 02 0F 0F 0F 22 21 22 21 22 21 22 21 0F 0F 0F 0F 0F 0F 54 54 54 54',
    '01 02 02 0F 0F 22 21 22 21 22 21 22 21 22 21 22 21 22 21 21 03 03 03 01',
    '01 02 02 0F 22 21 22 21 22 21 22 21 22 21 22 21 22 21 22 0B 03 03 03 01',
    '01 02 02 54 54 54 54 54 54 54 54 54 54 54 54 54 54 54 54 54 03 03 03 01',
    '01 02 02 54 54 54 54 54 54 54 54 54 54 54 54 54 54 54 0B 54 03 03 03 01',
    '01 02 02 02 54 54 54 22 54 54 22 54 54 54 54 54 05 54 54 54 03 03 03 01',
    '01 02 02 02 02 02 03 03 22 22 22 03 03 03 22 22 22 03 03 03 03 03 03 01',
    '01 01 01 01 01 01 01 01 01 01 01 01 01 01 01 01 01 01 01 01 01 01 01 01',
]


def c_low_office():
    """Low-rise office, hand-drawn in TILE-EDIT (LOW_OFFICE_PIXELS); the tileset calls it
    COM-OFFICE (pack_tileset.py NAMES)."""
    p = VPic('asph')
    for y, row in enumerate(LOW_OFFICE_PIXELS):
        for x, v in enumerate(bytes.fromhex(row)):
            p.im.putpixel((x, y), v)
    return p


def c_plaza():
    """Shopping plaza: shopfronts with striped awnings in an L around a
    parking lot with a planted island."""
    p = VPic('asph')
    p.block(0, 0, 23, 4, 2, 'brn', 'cream', every=2, lit=5)
    p.block(0, 8, 5, 22, 2, 'con', 'cream', every=2, lit=4)
    for x in range(0, 24):
        p.px(x, 7, ('awn_r', 'awn_w')[x % 2] if x < 12 else ('awn_b', 'awn_w')[x % 2])
    for y in range(8, 22):
        p.px(6, y, ('awn_g', 'awn_w')[y % 2])
    p.ac(3, 1); p.ac(12, 1); p.ac(18, 1); p.ac(2, 12); p.ac(2, 17)
    p.lot(8, 9, 23, 23, True)
    p.rect(13, 15, 18, 16, 'lawn'); p.tree(14, 15, 1); p.tree(17, 15, 1)
    for (x, y, c) in ((9, 10, 'car_r'), (15, 10, 'awn_w'), (21, 10, 'car_b'), (10, 19, 'car_b'),
                      (18, 19, 'car_r'), (21, 20, 'sign_y')):
        p.car(x, y, c, True)
    return p


def c_mall():
    """Shopping mall: a big cross-shaped roof with a skylight spine, two
    anchor stores, ringed by a parking lot full of cars."""
    p = VPic('asph')
    for y in (2, 21):                                               # ring-lot bays
        for x in range(1, 24, 2):
            p.px(x, y, 'line')
    for x in (1, 22):
        for y in range(1, 24, 2):
            p.px(x, y, 'line')
    p.block(4, 5, 19, 15, 2, 'con', 'cream', every=3, shadow=3)      # mall body
    for x in range(6, 18):                                          # skylight spine
        p.px(x, 10, 'gls_hi' if x % 2 else 'gls')
    p.vline(11, 6, 14, 'gls'); p.vline(12, 6, 14, 'gls_sh')
    p.block(2, 4, 6, 10, 2, 'brn', 'brick', every=2)                 # anchor store W
    p.block(17, 9, 21, 16, 2, 'slate', 'cream', every=2)             # anchor store E
    p.rect(9, 17, 14, 18, 'gls'); p.hline(9, 14, 17, 'awn_r')       # entrance
    for (x, y, c) in ((3, 0, 'car_r'), (9, 0, 'car_b'), (15, 0, 'awn_w'), (20, 1, 'car_r'),
                      (0, 13, 'car_b'), (23, 5, 'sign_y'), (5, 21, 'awn_w'), (12, 21, 'car_r'),
                      (18, 21, 'car_b'), (0, 19, 'car_r')):
        p.car(x, y, c, True)
    return p


def c_office():
    """Office park: two mid-rise office blocks with window bands, a plaza and
    landscaping."""
    p = VPic('pave')
    p.rect(0, 0, 23, 23, 'pave')
    p.block(1, 1, 10, 8, 5, 'con', 'con', 'win', every=2, lit=5)
    p.block(13, 4, 22, 11, 7, 'slate', 'con', 'gls_sh', every=2, lit=4, shadow=4)
    p.ac(3, 3); p.ac(6, 3); p.rect(15, 6, 18, 8, 'met')
    p.rect(1, 17, 9, 22, 'lawn'); p.tree(3, 19, 2); p.tree(7, 20, 1)
    p.lot(13, 21, 23, 23, True, [(14, 21, 'car_b'), (20, 21, 'car_r')])
    p.rect(11, 15, 12, 16, 'pool')
    return p


def c_sky():
    """Downtown skyscrapers: a glass tower and a stone tower, long walls of
    windows and long shadows."""
    p = VPic('pave')
    p.rect(0, 22, 23, 23, 'asph')
    # tall glass tower (left)
    p.block(1, 0, 10, 6, 12, 'gls', 'gls', 'gls_sh', every=2, lit=3, shadow=6)
    p.rect(3, 1, 7, 4, 'gls_hi'); p.rect(5, 2, 6, 3, 'con'); p.px(6, 1, 'awn_r')
    # stone tower (right), set back
    p.block(14, 2, 22, 8, 9, 'cream', 'cream', 'win', every=2, lit=4, shadow=5)
    p.rect(16, 4, 20, 6, 'cream_sh'); p.ac(17, 4)
    p.car(14, 22, 'car_r'); p.car(4, 23, 'sign_y'); p.car(19, 23, 'car_b')
    return p


def c_hotel():
    """Hotel / department store: a stepped tower on a podium with a rooftop
    pool, an entrance canopy and a taxi rank."""
    p = VPic('pave')
    p.block(0, 6, 23, 14, 3, 'brn', 'cream', 'win', every=2, lit=4)  # podium (dept store)
    p.block(5, 0, 17, 9, 8, 'con', 'wall', 'win', every=2, lit=3, shadow=5)   # tower
    p.rect(7, 2, 10, 4, 'pool'); p.rect(12, 2, 15, 4, 'met'); p.ac(13, 6)
    p.rect(8, 19, 15, 20, 'awn_r'); p.hline(8, 15, 19, 'sign_y')     # canopy
    p.rect(0, 21, 23, 23, 'asph')
    p.car(2, 22, 'sign_y'); p.car(6, 22, 'sign_y'); p.car(17, 22, 'car_b')
    p.tree(1, 19, 1); p.tree(21, 19, 1)
    return p


# ============================================================================
# Residential, apartments tier
# ============================================================================
def r_walkups():
    """Brick walk-ups: three narrow brick rows with stoops, back yards, trees."""
    p = VPic('lawn')
    for i, (x0, roof) in enumerate(((0, 'brn'), (8, 'red'), (16, 'slate'))):
        p.block(x0, 1, x0 + 6, 9, 3, roof, 'brick', 'win', every=2, lit=6)
        p.ac(x0 + 2, 3)
        p.px(x0 + 3, 14, 'pave_hi')
    p.rect(0, 16, 23, 17, 'pave')
    p.tree(3, 20, 2); p.tree(11, 21, 2); p.tree(19, 20, 2)
    p.car(6, 22, 'car_r'); p.car(15, 22, 'car_b')
    return p


def r_garden():
    """Garden apartments: two long cream slabs with gable roofs on lawns."""
    p = VPic('lawn')
    for y0 in (1, 12):
        p.shadow_rect(1, y0, 21, y0 + 6, 2)
        for x in range(1, 22):
            for y in range(y0, y0 + 5):
                p.px(x, y, 'slate_hi' if y < y0 + 2 else ('slate' if y == y0 + 2 else 'slate_sh'))
        for x in range(1, 22):
            p.px(x, y0 + 5, 'win' if x % 3 == 0 else 'cream')
            p.px(x, y0 + 6, 'cream_sh')
    p.tree(22, 10, 1); p.tree(2, 21, 1); p.rect(0, 9, 23, 10, 'pave')
    p.car(10, 22, 'car_r'); p.car(14, 22, 'awn_w'); p.car(18, 22, 'car_b')
    return p


def r_condo():
    """Condos round a courtyard with a pool and trees."""
    p = VPic('lawn')
    p.block(0, 0, 23, 4, 3, 'red', 'cream', 'win', every=2, lit=5)
    p.block(0, 8, 4, 20, 2, 'red', 'cream', 'win', every=2)
    p.block(19, 8, 23, 20, 2, 'red', 'cream', 'win', every=2)
    p.rect(7, 10, 16, 18, 'pave_hi'); p.rect(9, 12, 14, 15, 'pool'); p.hline(9, 14, 12, 'teal_hi')
    p.tree(8, 19, 1); p.tree(16, 19, 1); p.tree(17, 10, 1)
    p.rect(6, 22, 17, 23, 'pave')
    return p


def r_tower():
    """Residential tower: a tall slab with balconies on a landscaped plot."""
    p = VPic('lawn')
    p.rect(0, 19, 11, 23, 'asph')
    p.car(1, 20, 'car_r', True); p.car(4, 20, 'car_b', True); p.car(7, 20, 'awn_w', True)
    p.block(4, 0, 15, 6, 11, 'con', 'wall', 'win', every=2, lit=4, shadow=6)
    p.rect(8, 2, 11, 4, 'con_sh'); p.ac(5, 2)
    for y in range(8, 18, 2):
        p.px(4, y, 'gls')
    p.tree(20, 3, 2); p.tree(20, 15, 2); p.tree(15, 21, 2)
    p.rect(17, 8, 22, 10, 'pave_hi')
    return p


def r_twin():
    """Twin apartment towers with a podium garden between them."""
    p = VPic('lawn')
    p.rect(0, 20, 23, 23, 'pave')
    p.block(1, 0, 8, 5, 9, 'slate', 'con', 'win', every=2, lit=5, shadow=5)
    p.block(13, 4, 20, 9, 9, 'slate', 'con', 'win', every=2, lit=4, shadow=5)
    p.ac(3, 2); p.ac(16, 6)
    p.tree(11, 1, 2); p.tree(2, 19, 1); p.tree(22, 21, 1)
    return p


# ============================================================================
# Industrial
# ============================================================================
def ridge_roof(p, x0, y0, x1, y1, wall, door_c='hazard'):
    p.shadow_rect(x0, y0, x1, y1 + wall, 2)
    for y in range(y0, y1 + 1):
        for x in range(x0, x1 + 1):
            p.px(x, y, ('met_hi', 'met', 'met', 'met_sh')[(x - x0) % 4] if y > y0 else 'met_hi')
    for r in range(wall):
        p.hline(x0, x1, y1 + 1 + r, 'met_sh')
    for x in range(x0 + 2, x1 - 1, 5):
        p.rect(x, y1 + 1, x + 2, y1 + wall, door_c)


def i_warehouse():
    """Warehouses: two ridged metal sheds with loading docks and trucks."""
    p = VPic('con')
    ridge_roof(p, 0, 0, 23, 6, 2)
    ridge_roof(p, 0, 14, 13, 19, 2)
    p.rect(0, 10, 23, 12, 'asph'); p.hline(0, 23, 11, 'hazard')
    for x in (2, 9, 16):                                            # trucks at the dock
        p.rect(x, 10, x + 4, 11, 'awn_w'); p.px(x + 4, 10, 'car_b'); p.px(x + 4, 11, 'car_b')
    p.rect(16, 15, 23, 23, 'asph')
    for (x, y, c) in ((17, 16, 'rust'), (17, 19, 'awn_b'), (20, 16, 'awn_g'), (20, 19, 'rust')):
        p.shadow_rect(x, y, x + 2, y + 1, 1); p.rect(x, y, x + 2, y + 1, c); p.px(x, y, 'line')
    return p


def i_factory():
    """Factory: brick sawtooth sheds, two smokestacks with smoke drifting."""
    p = VPic('dirt')
    p.shadow_rect(0, 6, 15, 21, 2)
    for y in range(6, 20):                                          # sawtooth roof
        for x in range(0, 16):
            c = ('met_hi', 'met', 'met', 'gls_sh')[(y - 6) % 4]
            if x == 15 and c != 'gls_sh':
                c = 'met_sh'
            p.px(x, y, c)
    for x in range(0, 16):                                          # brick front wall
        p.px(x, 20, 'win' if x % 3 == 1 else 'brick')
        p.px(x, 21, 'brick_sh')
    p.rect(6, 20, 8, 21, 'hazard')
    for x0 in (17, 21):                                             # stacks
        p.shadow_rect(x0, 3, x0 + 1, 12, 5)
        p.rect(x0, 3, x0 + 1, 12, 'brick'); p.vline(x0, 3, 12, 'red'); p.rect(x0, 3, x0 + 1, 3, 'ink')
        p.hline(x0, x0 + 1, 6, 'awn_w')
    for (x, y) in ((17, 1), (18, 0), (19, 0), (20, 1), (21, 0), (22, 1), (23, 0), (16, 2)):
        p.px(x, y, 'smoke')
    p.rect(0, 0, 14, 3, 'con'); p.ac(2, 1); p.ac(8, 1)
    p.rect(16, 15, 23, 23, 'con'); p.rect(17, 17, 21, 18, 'awn_w'); p.px(21, 17, 'car_r')
    p.rect(0, 23, 15, 23, 'asph')
    return p


def i_tanks():
    """Tank farm: big white storage tanks in bunds, a pipe rack, a flare."""
    p = VPic('sand')
    p.d.rectangle([0, 0, 23, 23], outline=C['sand_sh'])
    p.tank(5, 5, 4); p.tank(15, 5, 4); p.tank(5, 16, 4)
    p.hline(0, 23, 11, 'met_sh'); p.vline(11, 0, 23, 'met_sh')       # pipe rack
    p.hline(0, 23, 12, 'met'); p.vline(12, 0, 23, 'met')
    p.block(15, 15, 22, 19, 2, 'met', 'con', 'win', every=3)          # control house
    p.vline(21, 21, 23, 'met_sh'); p.px(21, 20, 'orange'); p.px(22, 20, 'sign_y')
    return p


def i_yard():
    """Container / storage yard: stacked boxes, a gantry crane, a truck."""
    p = VPic('con')
    cols = ('rust', 'awn_b', 'awn_g', 'awn_r', 'orange', 'blk')
    k = 0
    for y in (1, 5, 9):
        for x in (1, 6, 11):
            c = cols[k % len(cols)]; k += 1
            p.shadow_rect(x, y, x + 3, y + 2, 1)
            p.rect(x, y, x + 3, y + 2, c); p.hline(x, x + 3, y, 'line' if k % 2 else c)
    p.shadow_rect(16, 0, 17, 14, 3); p.rect(16, 0, 17, 14, 'hazard')  # crane legs + beam
    p.shadow_rect(21, 0, 22, 14, 3); p.rect(21, 0, 22, 14, 'hazard')
    p.rect(16, 6, 22, 7, 'sign_y'); p.rect(18, 8, 20, 9, 'blk')
    p.rect(0, 15, 23, 23, 'asph'); p.hline(0, 23, 15, 'hazard')
    p.rect(2, 18, 9, 19, 'rust'); p.rect(10, 18, 11, 19, 'car_b')     # truck with a box
    p.block(15, 17, 22, 20, 1, 'con', 'cream', 'win', every=2)        # gate office
    return p


def i_workshop():
    """Light industry: a modern flat-roof works with blue cladding, solar
    panels, a staff car park and trees."""
    p = VPic('lawn')
    p.block(0, 0, 16, 9, 2, 'con', 'awn_b', 'gls_sh', every=3)
    for x in range(2, 15, 3):
        p.rect(x, 2, x + 1, 7, 'gls_sh'); p.vline(x, 2, 7, 'gls')
    p.block(18, 2, 23, 9, 2, 'met', 'con', 'win', every=2)
    p.rect(0, 14, 15, 23, 'asph')
    for (x, y, c) in ((1, 15, 'car_r'), (4, 15, 'awn_w'), (10, 15, 'car_b'), (7, 20, 'car_r'), (13, 20, 'sign_y')):
        p.car(x, y, c, True)
    p.hline(0, 15, 18, 'line')
    p.tree(19, 15, 2); p.tree(20, 21, 2)
    return p


# ============================================================================
# Residential low density: single-cell house lots (8x8), cheap -> rich
# ============================================================================
class Cell(VPic):
    """An 8x8 lot drawn in the middle of a 24x24 canvas (so shadows and
    neighbours behave), cut back out to 8x8."""
    def __init__(s, ground):
        VPic.__init__(s, ground)

    def out(s):
        return s.im.crop((8, 8, 16, 16))


def h_shack():
    p = Cell('dirt'); o = 8
    p.rect(o, o, o + 7, o + 7, 'lot_i')
    p.gable(o + 1, o + 1, 4, 3, 'brn', 1, 'cream_sh')
    p.px(o + 6, o + 6, 'tree'); p.px(o + 6, o + 2, 'rust'); p.px(o + 7, o + 2, 'rust')
    return p


def h_cottage():
    p = Cell('lawn'); o = 8
    p.gable(o + 1, o + 1, 5, 4, 'slate', 1)
    p.rect(o + 6, o + 5, o + 7, o + 7, 'pave'); p.tree(o + 6, o + 1, 1)
    return p


def h_trailer():
    p = Cell('lot_i'); o = 8
    p.block(o + 1, o + 1, o + 6, o + 3, 1, 'con', 'awn_w', 'win', every=2)
    p.px(o + 2, o + 6, 'car_r'); p.px(o + 3, o + 6, 'gls_sh'); p.px(o + 4, o + 6, 'car_r')
    p.px(o + 6, o + 6, 'tree')
    return p


def h_small_red():
    p = Cell('lawn'); o = 8
    p.gable(o + 2, o + 1, 5, 4, 'red', 1)
    p.rect(o, o + 5, o + 1, o + 7, 'pave'); p.px(o, o + 1, 'tree')
    return p


def h_sub_red():
    p = Cell('lawn'); o = 8
    p.gable(o, o, 6, 5, 'red', 1)
    p.rect(o + 1, o + 6, o + 2, o + 7, 'pave'); p.tree(o + 6, o + 6, 1)
    return p


def h_sub_slate():
    p = Cell('lawn'); o = 8
    p.hip(o + 1, o, 6, 5, 'slate')
    p.rect(o + 5, o + 6, o + 6, o + 7, 'pave'); p.px(o, o + 6, 'tree_hi'); p.px(o + 1, o + 6, 'tree')
    return p


def h_sub_brown():
    p = Cell('lawn'); o = 8
    p.gable(o, o + 1, 5, 4, 'brn', 1)
    p.block(o + 5, o + 2, o + 7, o + 4, 1, 'con', 'wall', 'wall', every=9)   # garage
    p.rect(o + 5, o + 6, o + 7, o + 7, 'pave')
    return p


def h_duplex():
    p = Cell('lawn'); o = 8
    p.gable(o, o + 1, 4, 4, 'red', 1); p.gable(o + 4, o + 1, 4, 4, 'slate', 1)
    p.px(o + 1, o + 7, 'pave'); p.px(o + 5, o + 7, 'pave')
    return p


def h_big_l():
    p = Cell('lawn'); o = 8
    p.gable(o, o, 5, 4, 'brn', 1)
    p.hip(o + 3, o + 3, 4, 3, 'brn')
    p.tree(o + 6, o, 1); p.rect(o, o + 6, o + 1, o + 7, 'pave')
    return p


def h_garden():
    p = Cell('lawn'); o = 8
    p.hip(o + 1, o + 1, 5, 4, 'red')
    p.tree(o + 7, o + 6, 1); p.tree(o, o + 7, 1); p.px(o + 6, o + 1, 'awn_r'); p.px(o + 7, o + 1, 'sign_y')
    return p


def h_pool():
    p = Cell('lawn'); o = 8
    p.gable(o, o, 5, 4, 'slate', 1)
    p.rect(o + 2, o + 6, o + 5, o + 7, 'pool'); p.tree(o + 7, o + 2, 1)
    return p


def h_town():
    p = Cell('lawn'); o = 8
    p.block(o, o + 1, o + 7, o + 4, 2, 'brn', 'brick', 'win', every=2)
    p.hline(o, o + 7, o + 7, 'pave')
    return p


def h_mansion():
    p = Cell('lawn'); o = 8
    p.hip(o, o, 7, 4, 'slate', wcol='cream_hi')
    p.rect(o + 1, o + 6, o + 4, o + 7, 'pool'); p.px(o + 6, o + 6, 'tree'); p.px(o + 7, o + 7, 'tree_sh')
    return p


def h_villa():
    p = Cell('lawn_hi'); o = 8
    p.hline(o, o + 7, o, 'tree'); p.vline(o, o, o + 7, 'tree')
    p.hip(o + 2, o + 1, 6, 4, 'red', wcol='cream_hi')
    p.rect(o + 3, o + 6, o + 6, o + 7, 'pave_hi')
    return p


def h_modern():
    p = Cell('lawn'); o = 8
    p.block(o, o, o + 4, o + 3, 1, 'con', 'white', 'gls', every=2)
    p.rect(o + 5, o + 1, o + 7, o + 4, 'pool'); p.tree(o + 1, o + 6, 1); p.px(o + 6, o + 6, 'car_b')
    return p


def h_estate():
    p = Cell('lawn'); o = 8
    p.gable(o + 1, o, 6, 4, 'red', 1, 'cream_hi')
    p.tree(o, o + 6, 1); p.tree(o + 3, o + 7, 1); p.rect(o + 5, o + 6, o + 7, o + 7, 'pool')
    return p


# ---- catalogue --------------------------------------------------------------
# Tier order matches the map ranges: 0 houses (cells), 1 apartments,
# 2 industrial, 3 commercial. Pictures are listed cheap -> expensive: a band's
# four choices are a sliding window over the list (BAND_START).
APT = [('walkups', r_walkups), ('garden', r_garden), ('condo', r_condo), ('twin', r_twin), ('tower', r_tower)]
IND = [('factory', i_factory), ('tanks', i_tanks), ('yard', i_yard), ('warehouse', i_warehouse), ('workshop', i_workshop)]
COM = [('gas', c_gas), ('diner', c_diner), ('strip', c_strip), ('low_office', c_low_office),
       ('plaza', c_plaza), ('mall', c_mall), ('hotel', c_hotel), ('office', c_office), ('sky', c_sky)]
HOUSES = [('shack', h_shack), ('trailer', h_trailer), ('cottage', h_cottage), ('small_red', h_small_red),
          ('sub_red', h_sub_red), ('sub_slate', h_sub_slate), ('sub_brown', h_sub_brown), ('duplex', h_duplex),
          ('big_l', h_big_l), ('garden', h_garden), ('pool', h_pool), ('town', h_town),
          ('mansion', h_mansion), ('villa', h_villa), ('modern', h_modern), ('estate', h_estate)]

# Band b of tier t uses its four entries starting at BAND_START[t][b].
BAND_START = {
    'houses': [0, 4, 8, 12],
    'apt': [0, 0, 1, 1],          # walk-ups/garden/condo/twin .. garden/condo/twin/tower
    'ind': [0, 0, 1, 1],          # heavy (factory, tanks) on cheap land, light industry on dear land
    'com': [0, 2, 4, 6],          # gas/diner/strip/market .. strip/market/plaza/mall ..
}                                 # plaza/mall/hotel/office .. hotel/office/sky/sky
# Extra slot-table entries (no extra chars): a tier's list may need a fourth
# entry past its last picture for the top band's window.
DUPS = {'com': ['sky']}



# ---- memory: where the pictures go ---------------------------------------------
# Every picture is 9 chars in footprint order (dy*3+dx) and needs 9 contiguous
# 128-byte doubled chars; a house lot is one char. Regions (see MEMORY.md "Zone
# variants"): (name, asm expression of the first doubled char's address,
# picture slots, house lots). 'G' is the tileset's four tier blocks (chars
# RES_HOUSE_CHAR_BASE.. -- written into tileset.asm, not the asset).
REGIONS = [
    ('G', None, 4, 0),
    ('A', 'DBL_CHAR_ADDR + ZV_A_FIRST_ID * 128', 3, 0),     # ids 965..991 (above the graph chars)
    ('B', 'DBL_CHAR_ADDR + ZV_B_FIRST_ID * 128', 3, 2),     # ids 995..1023 (above the bolt)
    ('C', '$12300', 6, 4),                                 # bank 1, above the airport layout table
    ('D', '$15800', 1, 7),                                 # bank 1, above the PANEL text set
    ('E', '$1D980', 1, 3),                                 # bank 1, after the doubled airport chars
    ('F', '$0F800', 1, 0),                                 # bank 0, above the PAPER text set
]
REGION_END = {'A': 'DBL_CHAR_ADDR + (BOLT_CHAR_ID - 2) * 128', 'B': '$60000', 'C': '$14000',
              'D': 'SCREEN_RAM', 'E': 'BIG_SPR_ADDR', 'F': 'ZV_WAIT_BLACK_ADDR'}


def catalogue():
    """-> pictures [(tier, name, fn)] in slot order, house lots [(name, fn)]."""
    pics = [('apt', n, f) for n, f in APT] + [('ind', n, f) for n, f in IND] + [('com', n, f) for n, f in COM]
    return pics, HOUSES


def layout():
    """Assign pictures and lots to regions. Returns (placement, regions) where
    placement[name] = asm char-id expression and regions = [(region, addr expr,
    [(kind, tier, name, fn)])] for the asset."""
    pics, lots = catalogue()
    pics = list(pics); lots = list(lots)
    assert sum(r[2] for r in REGIONS) == len(pics), (sum(r[2] for r in REGIONS), len(pics))
    assert sum(r[3] for r in REGIONS) == len(lots)
    place = {}
    out = []
    for reg, addr, npic, nlot in REGIONS:
        items = []
        for k in range(npic):
            t, n, f = pics.pop(0)
            items.append(('pic', t, n, f))
        for k in range(nlot):
            n, f = lots.pop(0)
            items.append(('lot', 'houses', n, f))
        off = 0
        for kind, t, n, f in items:
            if reg == 'G':
                place[(t, n)] = f'RES_HOUSE_CHAR_BASE + {off}'
            elif reg in ('A', 'B'):
                place[(t, n)] = f'ZV_{reg}_FIRST_ID + {off}'
            else:
                place[(t, n)] = f'ZV_ID({addr} + {off} * 128)'
            off += 9 if kind == 'pic' else 1
        out.append((reg, addr, items, off))
    return place, out


def slot_table(place):
    """Global slot list: each tier's pictures (+ DUPS), then the house lots.
    Returns (entries, tier_first)."""
    entries, first = [], {}
    for tier, lst in (('apt', APT), ('ind', IND), ('com', COM), ('houses', HOUSES)):
        first[tier] = len(entries)
        names = [n for n, _ in lst] + DUPS.get(tier, [])
        for n in names:
            entries.append((tier, n, place[(tier, n)]))
        for b, s in enumerate(BAND_START[tier]):
            assert s + 4 <= len(names), (tier, b)
    return entries, first


def cells9(im):
    return gz.cells(im)


def asm_chars(name, cells):
    lines = []
    for i, c in enumerate(cells):
        lines.append(f'        ; {name} cell {i}')
        for row in c:
            lines.append('        .byte ' + ','.join(f'${v:02X}' for v in row))
    return lines


def main():
    gz.write_palette()
    gz.write_tileset()
    place, regions = layout()
    entries, first = slot_table(place)
    # ---- tileset tier blocks (region G) ----
    path = os.path.join(ROOT, 'src/assets/tileset.asm')
    t = open(path).read()
    g_items = regions[0][2]
    for lbl, (kind, tier, n, f) in zip(('tileset_residential_houses:', 'tileset_apartments:',
                                        'tileset_industrial_heavy:', 'tileset_commercial_heavy:'), g_items):
        body = [f'        ; >>> gen_zones: {lbl[:-1]} = {tier} picture "{n}" (tools/art/gen_zonevar.py -- do not edit by hand)']
        body += asm_chars(n, cells9(f().im)) + ['        ; <<< gen_zones']
        t = gz.replace_between(t, lbl, lbl[:-1] + '_end:', body)
    open(path, 'w').write(t)
    # ---- the asset ----
    L = [';' + '=' * 87,
         '; Zone building variants (disk asset "zonevar").',
         ';',
         '; GENERATED by tools/art/gen_zonevar.py -- edit the script, not this file.',
         '; 8x8 FCM chars (64 bytes, one palette index per pixel), region by region in',
         '; ZV_REGIONS order (src/shared/zonevar_art.asm); a picture is 9 chars in',
         '; footprint order (dy*3+dx), a house lot one char. The loader stages it in',
         '; Attic (ATTIC_ZONEVAR_PHYS) and doubles each region into place for 640 mode.',
         ';' + '=' * 87, '', '        .cpu "45gs02"', '        * = $0000', '']
    nchars = 0
    for reg, addr, items, n in regions[1:]:
        L.append(f'; ---- region {reg}: {n} chars -> {addr}')
        for kind, tier, name, f in items:
            if kind == 'pic':
                L += asm_chars(f'{tier} {name}', cells9(f().im))
            else:
                L += asm_chars(f'house lot {name}', [[[f().out().getpixel((x, y)) for x in range(8)] for y in range(8)]])
        nchars += n
    open(os.path.join(ROOT, 'src/assets/zonevar.asm'), 'w').write('\n'.join(L) + '\n')
    # ---- tables ----
    T = [';' + '=' * 87,
         '; Zone variant tables (GENERATED by tools/art/gen_zonevar.py -- do not edit).',
         '; See render.asm "zone variants" and MEMORY.md "Zone variants".',
         ';' + '=' * 87, '',
         '; Char id of a doubled char at a 128-byte aligned chip-RAM address outside',
         '; the ids-below-1024 block: set_fcm_char16 takes ids with a high byte >=',
         '; >AIRPORT_CHAR_BASE as code = id*2 + (DBL_AP_CODE - AIRPORT_CHAR_BASE*2)',
         '; (16-bit), so this id (bit 15 set, never a real airport id) lands on addr.',
         'ZV_ID .function addr',
         '.endf ((((addr / 64) - (DBL_AP_CODE - AIRPORT_CHAR_BASE * 2)) & $FFFF) >> 1) | $8000',
         '',
         'ZV_A_FIRST_ID           = GRAPH_SWATCH_BASE + 6     ; 965: first id above the graph chars',
         'ZV_B_FIRST_ID           = BOLT_CHAR_ID + 1          ; 995',
         'ZV_WAIT_BLACK_ADDR      = $0FFC0                    ; the loader\'s wait-screen black char',
         f'ZV_ASSET_CHARS          = {nchars}',
         'ATTIC_ZONEVAR_PHYS      = $8010000                  ; asset library, MB $80 bank 1',
         '',
         '; The asset\'s regions in file order: chars, destination of the first doubled char.']
    T.append('ZV_REGIONS              = [' + ', '.join(f'({n}, {addr})' for reg, addr, items, n in regions[1:]) + ']')
    for reg, addr, items, n in regions[1:]:
        T.append(f'        .cerror ({addr}) + {n} * 128 > ({REGION_END[reg]}), "zone variant region {reg} overflows"')
        T.append(f'        .cerror (({addr}) & 127) != 0, "zone variant region {reg} must be 128-byte aligned"')
    T += ['        .cerror (DBL_AP_CODE - AIRPORT_CHAR_BASE * 2) & 1, "ZV_ID needs an even airport code offset"',
          '        .cerror (>AIRPORT_CHAR_BASE) >= $80, "ZV_ID ids must take set_fcm_char16\'s airport path"', '',
          f'; Zone tiers (map value - RES_HOUSE_CELL_FIRST) / 9: 0 houses (one lot per cell),',
          '; 1 apartments, 2 industrial, 3 commercial. Slot table: char id of each',
          '; picture (first of its 9 chars) / house lot.']
    T.append(f'ZV_SLOT_COUNT           = {len(entries)}')
    T.append('ZV_SLOT_IDS             = [' + ', '.join(e[2] for e in entries) + ']')
    for i, e in enumerate(entries):
        T.append(f'; slot {i:2d}: {e[0]} {e[1]}')
    T += ['', '; zv_band[tier*4 + band] = first of the band\'s 4 slots (choice = hash & 3).']
    band = []
    for tier in ('houses', 'apt', 'ind', 'com'):
        band += [first[tier] + s for s in BAND_START[tier]]
    T.append('ZV_BAND_FIRST           = [' + ', '.join(str(b) for b in band) + ']')
    open(os.path.join(ROOT, 'src/shared/zonevar_art.asm'), 'w').write('\n'.join(T) + '\n')
    print(f'wrote tileset tier blocks, zonevar.asm ({nchars} chars), zonevar_art.asm ({len(entries)} slots)')


def to_rgb(im):
    rgb = Image.new('RGB', im.size)
    data = im.get_flattened_data() if hasattr(im, 'get_flattened_data') else im.getdata()
    rgb.putdata([RGB.get(v, (255, 0, 255)) for v in data])
    return rgb


def preview(path):
    """Existing pictures on the first row, then apartments / industrial /
    commercial, then the house lots (each also shown as a random 3x3 zone)."""
    import random
    rows = [[f() for f in (gz.res_houses, gz.res_apartments, gz.com_block, gz.ind_block)],
            [f() for _, f in APT], [f() for _, f in IND], [f() for _, f in COM]]
    W = max(len(r) for r in rows)
    sheet = Image.new('RGB', (W * 28 + 4, (len(rows) + 2) * 28 + 4), (110, 80, 55))
    for j, r in enumerate(rows):
        for i, p in enumerate(r):
            sheet.paste(to_rgb(p.im), (4 + i * 28, 4 + j * 28))
    cells = [f().out() for _, f in HOUSES]
    y = 4 + len(rows) * 28
    for i, c in enumerate(cells):
        sheet.paste(to_rgb(c), (4 + i * 10, y))
    rnd = random.Random(1)
    for b in range(4):
        z = Image.new('L', (24, 24))
        for k in range(9):
            z.paste(cells[BAND_START['houses'][b] + rnd.randrange(4)], ((k % 3) * 8, (k // 3) * 8))
        sheet.paste(to_rgb(z), (4 + b * 28, y + 12))
    sheet.resize((sheet.width * 4, sheet.height * 4), Image.NEAREST).save(path)


if __name__ == '__main__':
    if '--preview' in sys.argv:
        preview(sys.argv[sys.argv.index('--preview') + 1])
    else:
        main()
