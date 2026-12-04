#!/usr/bin/env python3
"""Generate the 16x16-cell airport (stage 6): src/assets/airport.asm (disk asset
"airport") and src/shared/airport_art.asm (constants for the game).

The picture is 128x128 pixels: a long main runway tilted 12 degrees and a
shorter crosswind runway crossing it 35 degrees off, near its west end (edge
lines, centre dashes, threshold stripes, edge lights); parallel taxiways and
exits; an apron with a terminal, jet bridges and planes at the gates; a
control tower; hangars and a fuel farm on the north side; a radar; and a
parking lot with cars on the south side, open to the road below.

Only 12 map values are free for the airport, so the map holds just a class per
cell (243 = origin, 244 grass, 245 tarmac, 246 building; the minimap colours
them) and the per-cell char comes from an Attic side plane (ATTIC_BLDG, the building layer) that
placement fills from the layout table below. Unique 8x8 chars are sorted by
class: [0, T1) grass, [T1, T2) tarmac, [T2, N) building; char 0 is plain grass.

Asset layout (loaded raw to bank 5 at AIRPORT_ASSET_ADDR = $58000):
  +$000  512 B  build cursor: 64x64 one-bit sprite (8 bytes x 64 rows), a
                16x16-cell outline once X/Y-expanded
  +$200  256 B  layout: footprint cell (dy*16+dx) -> unique char index
  +$300  N*64   FCM chars

usage: tools/art/gen_airport.py [--preview out.png]
"""
import os, sys
from PIL import Image, ImageDraw

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.normpath(os.path.join(HERE, '..', '..'))
sys.path.insert(0, HERE)
from gen_buildings import (BLACK, GRASS, DKGREEN, ROAD, YELLOW, RESGREEN, BLUE, ORANGE, DKGRAY, LTGRAY,
                           RED, CYAN, WHITE, ASPHALT, LTBLUE, LTGREEN, CORAL, DKRED, MIDGRAY, LTORANGE,
                           BROWN, CREAM, CREAM_SH, LTYELLOW, DKYELLOW, TAN, chars_of, load_palette)

N = 16
S = N * 8
import math

# Main runway: tilted 12 degrees (rising to the east), most of the site long.
MAIN = ((5, 60), (123, 35))
# Crosswind runway: 35 degrees off the main one, crossing it near the west end.
CROSS_AT = 0.22                 # fraction along the main runway
CROSS_REL = 35                  # degrees between the runways
CROSS_LEN = (-20, 46)           # extent before / after the crossing (pixels)
RW_HW = 4.6                     # runway half-width
TW_HW = 2.6                     # taxiway half-width


def _frame(p0, p1):
    (x0, y0), (x1, y1) = p0, p1
    L = math.hypot(x1 - x0, y1 - y0)
    ux, uy = (x1 - x0) / L, (y1 - y0) / L
    return x0, y0, ux, uy, L


def _uv(fr, x, y):
    x0, y0, ux, uy, L = fr
    dx, dy = x + 0.5 - x0, y + 0.5 - y0
    return dx * ux + dy * uy, -dx * uy + dy * ux


def strip(px, p0, p1, hw, fill, ends=0.0):
    fr = _frame(p0, p1)
    for y in range(S):
        for x in range(S):
            u, v = _uv(fr, x, y)
            if -ends <= u <= fr[4] + ends and abs(v) <= hw:
                px[x, y] = fill
    return fr


def runway(px, p0, p1, lights=True):
    fr = strip(px, p0, p1, RW_HW + 0.6, ASPHALT)
    L = fr[4]
    for y in range(S):
        for x in range(S):
            u, v = _uv(fr, x, y)
            if not (-0.5 <= u <= L + 0.5):
                continue
            av = abs(v)
            if RW_HW - 0.4 <= av <= RW_HW + 0.6:
                px[x, y] = WHITE                                  # edge lines
            elif av <= 0.55 and 9 < u < L - 9 and (u % 14) < 7:
                px[x, y] = WHITE                                  # centre dashes
            elif (u < 5 or u > L - 5) and av < RW_HW - 1 and int(av + 0.5) % 2 == 1:
                px[x, y] = WHITE                                  # threshold stripes
    if lights:
        for y in range(S):
            for x in range(S):
                u, v = _uv(fr, x, y)
                if -1 <= u <= L + 1 and RW_HW + 2.2 <= abs(v) <= RW_HW + 3.2 and (u % 8) < 1.0 \
                        and px[x, y] == GRASS:
                    px[x, y] = LTYELLOW                           # edge lights
    return fr


def taxiway(px, p0, p1):
    fr = strip(px, p0, p1, TW_HW, ASPHALT, ends=TW_HW)
    for y in range(S):
        for x in range(S):
            u, v = _uv(fr, x, y)
            if 0 <= u <= fr[4] and abs(v) <= 0.5 and (u % 4) < 2:
                px[x, y] = YELLOW
    return fr


def along(fr, u, v=0.0):
    x0, y0, ux, uy, L = fr
    return (x0 + ux * u - uy * v, y0 + uy * u + ux * v)


def plane(d, cx, top):
    """Airliner ~15 long, 15 span, nose pointing down (towards the terminal)."""
    d.line([cx + 2, top + 2, cx + 2, top + 15], fill=DKGRAY)
    d.line([cx - 5, top + 8, cx + 9, top + 8], fill=DKGRAY)
    d.rectangle([cx - 1, top, cx + 1, top + 13], fill=WHITE)
    d.point([(cx, top + 14)], fill=WHITE)
    d.point([(cx - 1, top + 12), (cx, top + 13), (cx + 1, top + 12)], fill=LTBLUE)
    d.polygon([(cx - 7, top + 7), (cx + 7, top + 7), (cx + 1, top + 4), (cx - 1, top + 4)], fill=LTGRAY)
    d.line([cx - 7, top + 7, cx + 7, top + 7], fill=WHITE)
    d.line([cx - 3, top, cx + 3, top], fill=LTGRAY)
    d.point([(cx, top)], fill=RED)
    d.point([(cx - 4, top + 8), (cx + 4, top + 8)], fill=MIDGRAY)


def tree(d, tx, ty):
    d.ellipse([tx - 2, ty - 1, tx + 3, ty + 3], fill=DKGREEN)
    d.ellipse([tx - 3, ty - 3, tx + 2, ty + 2], fill=RESGREEN)


def airport_image():
    im = Image.new('L', (S, S), GRASS)
    d = ImageDraw.Draw(im)
    px = im.load()
    main = _frame(*MAIN)
    ang = math.atan2(main[3], main[2]) - math.radians(CROSS_REL)
    cp = along(main, main[4] * CROSS_AT)
    c0 = (cp[0] + math.cos(ang) * CROSS_LEN[0], cp[1] + math.sin(ang) * CROSS_LEN[0])
    c1 = (cp[0] + math.cos(ang) * CROSS_LEN[1], cp[1] + math.sin(ang) * CROSS_LEN[1])
    L = main[4]
    # --- taxiways: parallel ones south and north of the main runway, stubs ---
    s0, s1 = along(main, 2, 14), along(main, L - 2, 14)          # south parallel
    taxiway(px, s0, s1)
    n0, n1 = along(main, L * 0.42, -14), along(main, L - 2, -14) # north parallel (east part)
    taxiway(px, n0, n1)
    for u in (3, L * 0.55, L - 3):                               # runway exits (south)
        taxiway(px, along(main, u, 0), along(main, u, 14))
    for u in (L * 0.45, L - 3):                                  # north exits
        taxiway(px, along(main, u, 0), along(main, u, -14))
    # --- apron and links down to it ---
    d.rectangle([24, 76, 104, 95], fill=LTGRAY)
    for xl in (34, 94):
        u = (xl - main[0]) / main[2]
        p = along(main, u, 14)
        taxiway(px, (xl, p[1]), (xl, 78))
    # --- runways (crosswind first, main on top) ---
    runway(px, c0, c1)
    runway(px, *MAIN)
    # --- terminal (south) with jet bridges and planes ---
    d.rectangle([26, 99, 103, 109], fill=DKGREEN)
    d.rectangle([24, 97, 101, 107], fill=CREAM)
    d.line([24, 97, 101, 97], fill=WHITE)
    d.line([24, 97, 24, 107], fill=WHITE)
    d.line([101, 98, 101, 107], fill=CREAM_SH)
    d.line([25, 107, 101, 107], fill=CREAM_SH)
    d.rectangle([28, 100, 97, 103], fill=MIDGRAY)
    for x in range(30, 97, 6):
        d.rectangle([x, 101, x + 2, 102], fill=LTGRAY)
    d.rectangle([56, 104, 69, 106], fill=LTBLUE)
    d.line([56, 104, 69, 104], fill=WHITE)
    for gx in (40, 63, 86):
        d.rectangle([gx - 1, 92, gx + 1, 96], fill=MIDGRAY)
        d.point([(gx + 2, 93), (gx + 2, 94), (gx + 2, 95)], fill=DKGRAY)
        plane(d, gx, 77)
    # --- control tower (east of the terminal) ---
    d.rectangle([113, 92, 121, 108], fill=DKGREEN)
    d.rectangle([111, 90, 117, 106], fill=CREAM)
    d.line([111, 90, 111, 106], fill=WHITE)
    d.line([117, 90, 117, 106], fill=CREAM_SH)
    d.rectangle([109, 85, 119, 90], fill=CYAN)
    d.line([109, 85, 119, 85], fill=DKGRAY)
    d.line([109, 90, 119, 90], fill=DKGRAY)
    d.point([(114, 84)], fill=RED)
    # --- hangars (north-east, on the north taxiway) ---
    for (x0, y0, x1, y1) in ((72, 4, 92, 16), (98, 4, 118, 14)):
        d.rectangle([x0 + 2, y0 + 2, x1 + 2, y1 + 2], fill=DKGREEN)
        d.rectangle([x0, y0, x1, y1], fill=LTGRAY)
        d.line([x0, y0, x1, y0], fill=WHITE)
        d.line([x0, y0, x0, y1], fill=WHITE)
        d.line([x1, y0, x1, y1], fill=MIDGRAY)
        for x in range(x0 + 3, x1, 3):
            d.line([x, y0 + 1, x, y1 - 1], fill=MIDGRAY)           # roof ribs
        d.rectangle([x0 + 3, y1 + 1, x1 - 3, y1 + 2], fill=DKGRAY)   # doors to the taxiway
        top = int(along(main, (x0 + x1) / 2 - main[0], -14)[1]) - 3
        d.rectangle([(x0 + x1) // 2 - 2, y1 + 3, (x0 + x1) // 2 + 2, top], fill=ASPHALT)
    # --- fuel farm (south-west, beside the apron) ---
    for (cx, cy) in ((8, 82), (19, 82), (13, 92)):
        d.ellipse([cx - 4, cy - 3, cx + 6, cy + 7], fill=DKGREEN)
        d.ellipse([cx - 5, cy - 5, cx + 4, cy + 4], fill=LTGRAY)
        d.ellipse([cx - 3, cy - 3, cx + 1, cy + 1], fill=WHITE)
    # --- radar (north-west corner) ---
    d.ellipse([8, 8, 18, 18], fill=DKGREEN)
    d.ellipse([6, 6, 15, 15], fill=WHITE)
    d.line([10, 10, 14, 8], fill=DKGRAY)
    d.point([(11, 11)], fill=RED)
    # --- kerb road, access road and parking lot (south, road-facing) ---
    d.rectangle([18, 111, 109, 114], fill=ROAD)
    d.line([18, 112, 109, 112], fill=WHITE)
    d.rectangle([58, 115, 69, 127], fill=ROAD)
    for y in range(115, 128, 4):
        d.line([63, y, 63, y + 1], fill=WHITE)
        d.line([64, y, 64, y + 1], fill=WHITE)
    cars = (RED, BLUE, WHITE, YELLOW, LTGREEN, CORAL, MIDGRAY, CYAN, DKRED, LTORANGE)
    ci = 0
    for (x0, x1) in ((18, 55), (72, 109)):
        d.rectangle([x0, 117, x1, 127], fill=ASPHALT)
        for row, (y0, y1) in enumerate(((117, 121), (123, 127))):
            for x in range(x0 + 1, x1, 4):
                d.line([x, y0, x, y1], fill=WHITE)
                if (x * 7 + row * 5 + x0) % 5 != 0:
                    d.rectangle([x + 1, y0 + 1, x + 2, y1 - 1], fill=cars[ci % len(cars)])
                    ci += 1
        d.line([x0, 122, x1, 122], fill=DKGRAY)
    for (tx, ty) in ((10, 116), (120, 118), (9, 124), (118, 125), (14, 104), (120, 74), (40, 12), (52, 8)):
        tree(d, tx, ty)
    return im


def classify(c):
    g = sum(1 for b in c if b in (GRASS, DKGREEN, RESGREEN, LTYELLOW))
    t = sum(1 for b in c if b in (ASPHALT, WHITE, YELLOW, LTGRAY, ROAD, MIDGRAY))
    if g >= 40:
        return 0
    if t >= 32:
        return 1
    return 2


def build():
    im = airport_image()
    cells = chars_of(im, N, N)
    plain = bytes([GRASS]) * 64
    uniq = {plain: 0}
    order = [plain]
    for c in cells:
        if c not in uniq:
            uniq[c] = len(order)
            order.append(c)
    cls = [classify(c) for c in order]
    cls[0] = 0
    idx = sorted(range(len(order)), key=lambda i: (cls[i], i != 0, i))
    remap = {old: new for new, old in enumerate(idx)}
    chars = [order[i] for i in idx]
    ccls = [cls[i] for i in idx]
    t1 = ccls.index(1) if 1 in ccls else len(chars)
    t2 = ccls.index(2) if 2 in ccls else len(chars)
    layout = [remap[uniq[c]] for c in cells]
    return im, chars, layout, t1, t2


def cursor():
    rows = []
    for y in range(64):
        if y in (0, 63):
            rows.append([0xFF] * 8)
        else:
            rows.append([0x80, 0, 0, 0, 0, 0, 0, 0x01])
    return rows


def main():
    im, chars, layout, t1, t2 = build()
    assert len(chars) <= 480, len(chars)
    L = [';' + '=' * 87,
         '; 16x16-cell airport art (disk asset "airport"), loaded raw into bank 5 at',
         '; AIRPORT_ASSET_ADDR. GENERATED by tools/art/gen_airport.py -- edit the script.',
         ';  +$000 cursor sprite (64x64 1-bit), +$200 layout (256 B), +$300 FCM chars',
         ';' + '=' * 87, '',
         '        .cpu "45gs02"', '        * = $0000', '']
    L.append('airport_cursor:')
    for r in cursor():
        L.append('        .byte ' + ','.join(f'${b:02X}' for b in r))
    L.append('airport_layout:')
    for y in range(N):
        L.append('        .byte ' + ','.join(f'{v}' for v in layout[y * N:y * N + N]))
    L.append('airport_chars:')
    for k, c in enumerate(chars):
        L.append(f'        ; char {k}')
        for y in range(8):
            L.append('        .byte ' + ','.join(f'${b:02X}' for b in c[y * 8:y * 8 + 8]))
    open(os.path.join(ROOT, 'src/assets/airport.asm'), 'w', newline='\n').write('\n'.join(L) + '\n')
    C = ['; GENERATED by tools/art/gen_airport.py -- airport art constants.',
         f'AIRPORT_ART_CHARS       = {len(chars)}     ; unique 8x8 chars in the airport asset',
         f'AIRPORT_ART_T1          = {t1}      ; chars [0, T1) are grass, [T1, T2) tarmac, [T2, N) buildings',
         f'AIRPORT_ART_T2          = {t2}', '']
    open(os.path.join(ROOT, 'src/shared/airport_art.asm'), 'w', newline='\n').write('\n'.join(C))
    print(f'airport: {len(chars)} unique chars, T1={t1} T2={t2}')
    if '--preview' in sys.argv:
        pal = load_palette()
        rgb = Image.new('RGB', im.size)
        rgb.putdata([pal[v] for v in im.tobytes()])
        rgb.resize((S * 5, S * 5), Image.NEAREST).save(sys.argv[sys.argv.index('--preview') + 1])


if __name__ == '__main__':
    main()
