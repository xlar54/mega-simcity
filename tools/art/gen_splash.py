#!/usr/bin/env python3
"""Generate the boot splash picture: src/assets/splash.iff.

A road runs straight at the viewer and converges on a dense city skyline on the
horizon, under a dusk sky (night blue at the top through purple and magenta to
orange), with a striped sun sinking behind the towers, lit windows, street
lights along the road and the title "MEGACITY" plus a small "Loading..." line.

The output is a standard Amiga IFF ILBM: 640x200, 4 bitplanes (16 colours),
CAMG hi-res, ByteRun1-compressed BODY. Any paint program that writes such a
file (Deluxe Paint, Personal Paint, GrafX2, ...) can replace it; the build turns
it into the loader's disk asset with tools/iff2m65.py.

640x200 on a 4:3 screen means every pixel is twice as tall as it is wide. The
picture is designed in a "virtual" 640x400 space of square pixels and drawn at
y/2, so circles and lettering keep their shape on the MEGA65.

usage: tools/art/gen_splash.py [--preview out.png] [--out path.iff]
       (--preview writes a 640x400 PNG with every row doubled, as displayed)
"""
import os, sys, math, random, struct
from PIL import Image, ImageDraw, ImageFont

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.normpath(os.path.join(HERE, '..', '..'))
sys.path.insert(0, os.path.join(ROOT, 'tools'))
sys.dont_write_bytecode = True                       # no tools/__pycache__
from iff2m65 import write_ilbm                       # noqa: E402

W, H = 640, 200                     # output (hi-res, tall pixels)
VH = 400                            # virtual height (square pixels)

# ---- palette (16 colours, 8 bits per channel) --------------------------------
NIGHT, NAVY, INDIGO, PURPLE, MAGENTA, CORAL, ORANGE, YELLOW, \
    WHITE, TOWER, TEDGE, CYAN, ASPHALT, LTGRAY, LTBLUE, VIOLET = range(16)
PALETTE = [
    (6, 5, 22),         # NIGHT    darkest sky / ground
    (18, 18, 62),       # NAVY     upper sky
    (44, 28, 100),      # INDIGO
    (98, 38, 132),      # PURPLE
    (182, 52, 136),     # MAGENTA
    (244, 92, 108),     # CORAL
    (255, 156, 70),     # ORANGE
    (255, 226, 122),    # YELLOW   sun top, lit windows, lamps
    (255, 255, 255),    # WHITE
    (14, 13, 38),       # TOWER    near-skyline silhouettes
    (40, 40, 88),       # TEDGE    tower edges, far-tower windows
    (72, 214, 255),     # CYAN     neon accents, title
    (30, 28, 50),       # ASPHALT
    (172, 172, 198),    # LTGRAY   road edge lines
    (186, 208, 255),    # LTBLUE   title chrome, stars
    (66, 36, 112),      # VIOLET   far skyline
]

HORIZON = 250                       # virtual y of the horizon
VPX = 320                           # vanishing point x

BAYER4 = [[0, 8, 2, 10], [12, 4, 14, 6], [3, 11, 1, 9], [15, 7, 13, 5]]


def dith(x, y, t):
    """True when a pixel at fraction t (0..1) between two colours takes the second."""
    return t * 16 > BAYER4[y & 3][x & 3] + 0.5


class Canvas:
    def __init__(self):
        self.img = Image.new('P', (W, H), NIGHT)
        self.px = self.img.load()
        self.d = ImageDraw.Draw(self.img)

    # every drawing call takes virtual (square-pixel) coordinates
    def poly(self, pts, c):
        self.d.polygon([(x, y / 2) for x, y in pts], fill=c)

    def rect(self, x0, y0, x1, y1, c):
        """Filled rectangle, x1/y1 exclusive, virtual coords."""
        oy0, oy1 = int(round(y0 / 2)), int(round(y1 / 2))
        if oy1 <= oy0:
            oy1 = oy0 + 1
        for y in range(max(0, oy0), min(H, oy1)):
            for x in range(max(0, int(x0)), min(W, int(x1))):
                self.px[x, y] = c

    def put(self, x, oy, c):
        if 0 <= x < W and 0 <= oy < H:
            self.px[x, oy] = c


def gradient_index(stops, t):
    """stops: [(t, colour)...] ascending. Returns (colour_a, colour_b, frac)."""
    for (t0, c0), (t1, c1) in zip(stops, stops[1:]):
        if t <= t1:
            return c0, c1, (t - t0) / (t1 - t0) if t1 > t0 else 0
    return stops[-1][1], stops[-1][1], 0


def draw_sky(cv):
    stops = [(0.00, NIGHT), (0.16, NAVY), (0.38, INDIGO), (0.60, PURPLE),
             (0.78, MAGENTA), (0.92, CORAL), (1.00, ORANGE)]
    hy = HORIZON // 2
    for oy in range(hy):
        t = oy / (hy - 1)
        a, b, f = gradient_index(stops, t)
        for x in range(W):
            cv.px[x, oy] = b if dith(x, oy, f) else a
    rnd = random.Random(65)
    for _ in range(170):
        x = rnd.randrange(W)
        oy = rnd.randrange(int(hy * 0.55))
        cv.px[x, oy] = WHITE if rnd.random() < 0.35 else LTBLUE
    # a few brighter "plus" stars
    for _ in range(9):
        x = rnd.randrange(8, W - 8)
        oy = rnd.randrange(3, int(hy * 0.42))
        for dx in (-1, 0, 1):
            cv.put(x + dx, oy, WHITE)
        cv.put(x, oy - 1, LTBLUE)
        cv.put(x, oy + 1, LTBLUE)


def draw_sun(cv):
    cx, cy, r = VPX, HORIZON - 40, 118
    top = cy - r
    for vy in range(top, HORIZON + 1, 2):
        dy = vy - cy
        if abs(dy) > r:
            continue
        half = math.sqrt(r * r - dy * dy)
        t = (vy - top) / (2 * r)
        # synthwave cut-outs: gaps that widen towards the bottom
        k = (vy - (cy - 64))
        if k > 0:
            period = 20
            gap = 2 + k // 18
            if (k % period) < gap:
                continue
        stops = [(0.0, YELLOW), (0.38, ORANGE), (0.70, CORAL), (1.0, MAGENTA)]
        a, b, f = gradient_index(stops, min(1.0, t * 1.05))
        oy = vy // 2
        for x in range(int(cx - half), int(cx + half) + 1):
            cv.put(x, oy, b if dith(x, oy, f) else a)


def draw_tower(cv, rnd, x0, w, top, body, edge, win_cols, lit_p, win_c=YELLOW, roof=None):
    """A tower from virtual y=top down to the horizon."""
    x1 = x0 + w
    cv.rect(x0, top, x1, HORIZON, body)
    if edge is not None:
        cv.rect(x1 - 2, top, x1, HORIZON, edge)        # sun-side rim light
    if roof == 'spire':
        cv.poly([(x0 + w * 0.3, top), (x0 + w / 2, top - w * 0.9), (x0 + w * 0.7, top)], body)
        cv.rect(x0 + w / 2 - 1, top - w * 0.9 - 26, x0 + w / 2 + 1, top - w * 0.9, body)
        cv.put(int(x0 + w / 2), int((top - w * 0.9 - 28) / 2), CORAL)
    elif roof == 'antenna':
        cv.rect(x0 + w * 0.5 - 1, top - 34, x0 + w * 0.5 + 1, top, body)
        cv.put(int(x0 + w * 0.5), int((top - 36) / 2), CORAL)
    elif roof == 'step':
        cv.rect(x0 + w * 0.18, top - 14, x1 - w * 0.18, top, body)
        cv.rect(x0 + w * 0.34, top - 26, x1 - w * 0.34, top - 14, body)
    elif roof == 'slant':
        cv.poly([(x0, top), (x1, top - w * 0.55), (x1, top)], body)
    # window grid: 2-pixel-wide windows on a 5-pixel pitch, rows every 8 virtual px
    if win_cols:
        pitch = 5
        n = max(1, (w - 4) // pitch)
        mx = x0 + (w - n * pitch) // 2 + 1
        vy = top + 8
        while vy < HORIZON - 6:
            oy = vy // 2
            row_on = rnd.random() < 0.85
            for i in range(n):
                if row_on and rnd.random() < lit_p:
                    c = win_c if rnd.random() < 0.88 else CYAN
                    cv.put(mx + i * pitch, oy, c)
                    cv.put(mx + i * pitch + 1, oy, c)
            vy += 8


def draw_skyline(cv):
    rnd = random.Random(1991)
    # far layer: violet silhouettes right across, few dim windows
    x = -10
    while x < W:
        w = rnd.randrange(18, 42)
        dist = abs(x + w / 2 - VPX) / VPX              # 0 centre .. 1 edges
        h = int(rnd.randrange(30, 70) * (1.25 - 0.7 * dist))
        draw_tower(cv, rnd, x, w, HORIZON - h, VIOLET, None, True, 0.18, win_c=CORAL,
                   roof=rnd.choice([None, None, 'step', 'slant']))
        x += w + rnd.randrange(-6, 2)
    # mid layer: indigo-dark towers concentrated round the centre
    x = 40
    while x < W - 40:
        w = rnd.randrange(22, 46)
        dist = abs(x + w / 2 - VPX) / VPX
        h = int(rnd.randrange(60, 120) * (1.35 - 0.9 * dist))
        if abs(x + w / 2 - VPX) < 120:
            h = min(h, 64)                              # keep the sun clear
        draw_tower(cv, rnd, x, w, HORIZON - h, TEDGE, None, True, 0.30, win_c=ORANGE,
                   roof=rnd.choice([None, 'step', 'antenna', None]))
        x += w + rnd.randrange(4, 30)
    # near layer: the downtown core, tall and dense, with rim light and lit windows
    core = [
        # (x, w, height, roof) -- a gap at VPX for the road; the sun shows above
        # the lower towers either side of it
        (70, 30, 70, 'slant'), (98, 26, 92, None), (124, 34, 84, 'step'),
        (160, 28, 118, 'antenna'), (190, 36, 100, None), (228, 30, 138, 'spire'),
        (262, 40, 72, 'step'), (304, 8, 34, None),
        (334, 10, 30, None), (346, 30, 150, 'spire'), (382, 30, 84, None),
        (414, 38, 128, 'antenna'), (454, 28, 92, 'step'), (484, 34, 110, None),
        (520, 26, 78, 'slant'), (548, 32, 66, None),
    ]
    for x, w, h, roof in core:
        draw_tower(cv, rnd, x, w, HORIZON - h, TOWER, TEDGE, True, 0.42, roof=roof)
    # the road vanishes into a gap between the two tallest towers (x 322..348)
    # horizon haze line
    for x in range(W):
        cv.put(x, HORIZON // 2, CORAL if (x // 3) % 5 else MAGENTA)


def road_x(vy, side):
    """x of the road edge at virtual y (side -1 left, +1 right)."""
    t = (vy - HORIZON) / (VH - HORIZON)              # 0 at horizon .. 1 at bottom
    half = 6 + t * 250
    return VPX + side * half


DEPTH_K = 160                       # vy = HORIZON + DEPTH_K / z (z = 1 just below the screen)


def depth_y(z):
    return HORIZON + DEPTH_K / z


def draw_ground(cv):
    hy = HORIZON // 2 + 1
    # fields: dark, with a dithered warm-indigo haze along the horizon
    for oy in range(hy, H):
        t = (oy - hy) / (H - hy)
        for x in range(W):
            c = INDIGO if t < 0.12 and dith(x, oy, 1 - t / 0.12) else NIGHT
            cv.px[x, oy] = c
    # synthwave grid: lines that run to the vanishing point ...
    for i in range(-9, 10):
        if i == 0:
            continue
        xb = VPX + i * 120 + (30 if i > 0 else -30)
        cv.d.line([(VPX + i * 2, hy), (xb, H)], fill=INDIGO)
    # ... and cross lines equally spaced in depth (brighter close up)
    z = 1.15
    while z < 14:
        oy = int(depth_y(z) / 2)
        if oy <= hy + 1:
            break
        c = PURPLE if z < 3 else INDIGO
        for x in range(W):
            if cv.px[x, oy] == NIGHT:
                cv.px[x, oy] = c
        z *= 1.32


def draw_road(cv):
    hy = HORIZON // 2 + 1
    for oy in range(hy, H):
        vy = oy * 2 + 1
        xl, xr = road_x(vy, -1), road_x(vy, 1)
        t = (vy - HORIZON) / (VH - HORIZON)
        edge_w = max(1, int(1 + t * 5))
        for x in range(int(xl), int(xr) + 1):
            cv.px[x, oy] = ASPHALT
        for k in range(edge_w):
            cv.put(int(xl) + k + int(t * 6), oy, LTGRAY)
            cv.put(int(xr) - k - int(t * 6), oy, LTGRAY)
        # shoulder glow: a thin magenta kerb outside the edge line
        cv.put(int(xl) - 1, oy, MAGENTA)
        cv.put(int(xr) + 1, oy, MAGENTA)
    # centre dashes, equally spaced in depth
    for n in range(1, 60):
        z0 = n * 1.0
        z1 = z0 + 0.5
        vy0 = HORIZON + 160 / z1 * 1.0
        vy1 = HORIZON + 160 / z0 * 1.0
        if vy0 >= VH:
            continue
        if vy1 - vy0 < 2:
            break
        for vy in range(int(vy0), min(VH, int(vy1)), 2):
            t = (vy - HORIZON) / (VH - HORIZON)
            hw = max(1, int(t * 7))
            for x in range(VPX - hw, VPX + hw + 1):
                cv.put(x, vy // 2, YELLOW)


def draw_lamps(cv):
    """Street lights on both kerbs, receding to the horizon, and a few cars."""
    for n in range(14):
        z = 1.25 + n * 0.9
        vy = depth_y(z)
        t = (vy - HORIZON) / (VH - HORIZON)
        pole = 4 + t * 120                              # pole height (virtual)
        for side in (-1, 1):
            x = road_x(vy, side) + side * (3 + t * 22)
            pw = max(1, int(round(t * 3)))
            cv.rect(x - pw // 2, vy - pole, x - pw // 2 + pw, vy, VIOLET)
            arm = 2 + t * 46                            # arm reaches over the road
            ax = x - side * arm
            ah = max(2, t * 4)
            cv.rect(min(x, ax), vy - pole, max(x, ax) + 1, vy - pole + ah, VIOLET)
            lw = max(1, int(t * 6))
            lh = max(2, t * 6)
            cv.rect(ax - lw, vy - pole + ah, ax + lw + 1, vy - pole + ah + lh, YELLOW)
    # traffic: tail lights heading into town (right lane), headlights coming out (left)
    for z, lane, col in ((2.6, 0.5, CORAL), (5.5, 0.45, CORAL), (11.0, 0.5, CORAL),
                         (3.8, -0.5, WHITE), (8.0, -0.5, YELLOW)):
        vy = depth_y(z)
        t = (vy - HORIZON) / (VH - HORIZON)
        half = road_x(vy, 1) - VPX
        cx = VPX + lane * half
        sep = max(2, t * 30)
        lw = max(1, int(t * 4))
        for sx in (-1, 1):
            x = int(cx + sx * sep / 2)
            cv.rect(x - lw // 2, vy - max(2, t * 10), x - lw // 2 + lw, vy - max(0, t * 6), col)


def text_mask(text, font, size, scale=4):
    """Render text at 'scale' x virtual resolution; returns an 'L' image."""
    f = ImageFont.truetype(font, size * scale)
    box = f.getbbox(text)
    w, h = box[2] - box[0], box[3] - box[1]
    m = Image.new('L', (w + 8 * scale, h + 8 * scale), 0)
    ImageDraw.Draw(m).text((4 * scale - box[0], 4 * scale - box[1]), text, font=f, fill=255)
    return m


def stamp_text(cv, mask, scale, vx, vy, fill_fn, outline=None, outline_px=0, shadow=None, shadow_off=(0, 0)):
    """Place a text mask (scale x virtual) with its top-left at virtual (vx, vy).

    The mask is reduced to output resolution (x/scale, y/(2*scale)); pixels with
    coverage >= 50% are text. Outline and shadow are computed on that grid.
    """
    mw, mh = mask.size
    ow, oh = mw // scale, mh // (2 * scale)
    small = mask.resize((ow, oh), Image.BOX)
    sp = small.load()
    on = [[sp[x, y] >= 128 for x in range(ow)] for y in range(oh)]
    ox0, oy0 = int(vx), int(vy / 2)

    def inside(x, y):
        return 0 <= x < ow and 0 <= y < oh and on[y][x]

    if shadow is not None:
        sx, sy = shadow_off
        for y in range(oh):
            for x in range(ow):
                if on[y][x]:
                    cv.put(ox0 + x + sx, oy0 + y + sy, shadow)
    if outline is not None:
        for y in range(-2, oh + 2):
            for x in range(-outline_px - 1, ow + outline_px + 1):
                if inside(x, y):
                    continue
                near = False
                for dy in (-1, 0, 1):
                    for dx in range(-outline_px, outline_px + 1):
                        if inside(x + dx, y + dy):
                            near = True
                            break
                    if near:
                        break
                if near:
                    cv.put(ox0 + x, oy0 + y, outline)
    for y in range(oh):
        for x in range(ow):
            if on[y][x]:
                cv.put(ox0 + x, oy0 + y, fill_fn(x, y, ow, oh, ox0 + x, oy0 + y))
    return ow, oh


def draw_title(cv):
    font = 'C:/Windows/Fonts/impact.ttf' if os.path.exists('C:/Windows/Fonts/impact.ttf') else None
    if font is None:
        raise SystemExit('gen_splash: needs impact.ttf (C:/Windows/Fonts)')
    scale = 4
    m = text_mask('MEGACITY', font, 104, scale)
    # stretch wider: the title should span most of the screen
    target_w = 548
    vw = m.size[0] / scale
    m = m.resize((int(target_w * scale), m.size[1]), Image.LANCZOS)
    vx = (W - target_w) / 2
    vy = 22

    def chrome(x, y, w, h, X, Y):
        t = y / max(1, h - 1)
        if t < 0.46:
            a, b, f = WHITE, LTBLUE, t / 0.46
        elif t < 0.54:
            return TEDGE if t < 0.50 else NAVY                  # horizon line of the chrome
        else:
            a, b, f = CYAN, LTBLUE, (t - 0.54) / 0.46
        return b if dith(X, Y, f) else a

    stamp_text(cv, m, scale, vx, vy, chrome, outline=NIGHT, outline_px=2,
               shadow=MAGENTA, shadow_off=(6, 3))


def draw_loading(cv):
    font = 'C:/Windows/Fonts/arialbd.ttf'
    scale = 4
    m = text_mask('Loading...', font, 15, scale)
    w = m.size[0] // scale
    vx = (W - w) / 2
    vy = 368
    stamp_text(cv, m, scale, vx, vy, lambda *a: WHITE, outline=NIGHT, outline_px=1)


def build():
    cv = Canvas()
    draw_sky(cv)
    draw_sun(cv)
    draw_skyline(cv)
    draw_ground(cv)
    draw_road(cv)
    draw_lamps(cv)
    draw_title(cv)
    draw_loading(cv)
    return cv.img


def main(argv):
    out = os.path.join(ROOT, 'src', 'assets', 'splash.iff')
    preview = None
    i = 0
    while i < len(argv):
        if argv[i] == '--preview':
            preview = argv[i + 1]; i += 2
        elif argv[i] == '--out':
            out = argv[i + 1]; i += 2
        else:
            raise SystemExit(__doc__)
    img = build()
    pix = list(img.getdata())
    write_ilbm(out, W, H, [pix[y * W:(y + 1) * W] for y in range(H)], PALETTE)
    print('wrote', out)
    if preview:
        rgb = Image.new('RGB', (W, H))
        flat = [c for rgb3 in PALETTE for c in rgb3]
        p = img.copy()
        p.putpalette(flat + [0] * (768 - len(flat)))
        p.convert('RGB').resize((W, H * 2), Image.NEAREST).save(preview)
        print('wrote', preview)


if __name__ == '__main__':
    main(sys.argv[1:])
