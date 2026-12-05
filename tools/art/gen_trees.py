#!/usr/bin/env python3
"""Tree / forest autotiles: 16 FCM chars (8x8, one palette index per pixel),
one per 4-neighbour mask (bit 0 = N, 1 = S, 2 = E, 3 = W), written into
src/assets/tileset.asm between "fcm_tree_tiles:" and "tileset_trees_end:".

The look is 16-bit-era foliage: a canopy of round leaf clumps, each lit from
the top-left (highlight -> mid -> shade), dark crevices between clumps, a
ragged silhouette with a lit top rim and a dark underside, and a soft shadow
cast on the speckled ground.

Seams: the clump texture is periodic in 8 px, so a texel on one side of a tile
border always continues on the other. A border with a tree neighbour is fully
covered; a border without one is always left as ground, so unconnected tiles
never meet. Ground pixels copy the game's own TILE_GROUND dither.

The foliage colours are the fol_* entries of gen_zones.PAL (palette 145+).

usage: tools/art/gen_trees.py [--preview out.png]
"""
import math, os, re, sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import gen_zones                                    # noqa: E402
ROOT = gen_zones.ROOT
C = gen_zones.C

OUTLINE, DARK, SHADE, MID, LIGHT, HI = (C['fol_ol'], C['fol_dk'], C['fol_sh'],
                                         C['fol'], C['fol_lt'], C['fol_hi'])
GSHADOW = C['fol_gnd']                              # ground under the canopy's shadow
N, S, E, W = 1, 2, 4, 8


def h(x, y, k=0):
    """Small deterministic hash -> 0..255."""
    v = (x * 374761393 + y * 668265263 + k * 2246822519) & 0xFFFFFFFF
    v = ((v ^ (v >> 13)) * 1274126177) & 0xFFFFFFFF
    return (v ^ (v >> 16)) & 0xFF


# Leaf clumps on an 8x8 torus (cx, cy, radius). Roughly hex-packed, ~4 px apart.
CLUMPS = [(2.0, 1.6, 2.9), (6.2, 2.4, 2.7), (0.4, 5.6, 2.8), (4.4, 6.0, 3.0)]


def texel(x, y):
    """Canopy colour for an interior pixel at tile-local (x, y) (period 8)."""
    best = []
    for cx, cy, r in CLUMPS:
        dx = (x + 0.5 - cx + 4) % 8 - 4
        dy = (y + 0.5 - cy + 4) % 8 - 4
        d = math.hypot(dx, dy) / r
        best.append((d, dx / r, dy / r))
    best.sort()
    d, dx, dy = best[0]
    d2 = best[1][0]
    if d2 - d < 0.08 and d > 0.75:               # crevice between two clumps
        return DARK
    lit = -(dx + dy) * 0.75 - d * 0.55            # light from the top-left
    lit += (h(x, y, 7) - 128) / 380               # leaf noise
    if h(x, y, 11) < 18 and lit > -0.3:           # a stray bright leaf
        return HI
    if lit > 0.48:
        return HI
    if lit > 0.12:
        return LIGHT
    if lit > -0.38:
        return MID
    if lit > -0.78:
        return SHADE
    return DARK


def ground_chars():
    """The four TILE_GROUND chars from tileset.asm (TL, TR, BL, BR)."""
    t = open(os.path.join(ROOT, 'src/assets/tileset.asm')).read()
    i = t.index('; TILE_GROUND')
    rows = re.findall(r'\.byte ((?:\$[0-9A-Fa-f]{2},?){8})', t[i:])[:32]
    rows = [[int(v[1:], 16) for v in r.split(',')] for r in rows]
    return [rows[k * 8:(k + 1) * 8] for k in range(4)]


GROUND = ground_chars()[0]


# Scallop depth (px in from the border) along an open side, per position 0..7.
# Each side has its own so a lone bush is not symmetric.
SCALLOP = {
    N: [1, 0, 0, 1, 2, 2, 1, 0],
    S: [0, 1, 2, 2, 1, 0, 0, 1],
    W: [0, 0, 1, 2, 2, 1, 0, 0],
    E: [1, 2, 1, 0, 0, 1, 2, 1],
}


def coverage(mask):
    """8x8 bool canopy mask for one neighbour mask: every open side is a
    wavy edge 0-2 px in from the border, open corners are rounded, and
    connected sides run solid to the border."""
    n, s, e, w = mask & N, mask & S, mask & E, mask & W
    # lone trees and one-cell strands keep shallow edges so they stay chunky
    cap = 1 if bin(mask).count('1') <= 1 or mask in (N | S, E | W) else 2
    dep = {k: [min(d, cap) for d in v] for k, v in SCALLOP.items()}
    cov = [[True] * 8 for _ in range(8)]
    for y in range(8):
        for x in range(8):
            if not n and y < dep[N][x]: cov[y][x] = False
            if not s and 7 - y < dep[S][x]: cov[y][x] = False
            if not w and x < dep[W][y]: cov[y][x] = False
            if not e and 7 - x < dep[E][y]: cov[y][x] = False
            # round the corners where both sides are open
            if not n and not w and x + y < 3: cov[y][x] = False
            if not n and not e and (7 - x) + y < 3: cov[y][x] = False
            if not s and not w and x + (7 - y) < 3: cov[y][x] = False
            if not s and not e and (7 - x) + (7 - y) < 3: cov[y][x] = False
    return cov


def tile(mask):
    cov = coverage(mask)
    n, s, e, w = mask & N, mask & S, mask & E, mask & W

    def covered(x, y):
        if 0 <= x < 8 and 0 <= y < 8:
            return cov[y][x]
        # outside the tile: canopy continues only across a connected border
        if y < 0: return bool(n) and 0 <= x < 8
        if y > 7: return bool(s) and 0 <= x < 8
        if x < 0: return bool(w)
        return bool(e)

    out = [[0] * 8 for _ in range(8)]
    for y in range(8):
        for x in range(8):
            if not cov[y][x]:
                g = GROUND[y][x]
                # shadow cast down-right by the canopy onto the ground
                if covered(x, y - 1) or (covered(x - 1, y) and covered(x - 1, y - 1)):
                    g = GSHADOW if h(x, y, 3) < 200 else g
                out[y][x] = g
                continue
            c = texel(x, y)
            up, dn = covered(x, y - 1), covered(x, y + 1)
            lf, rt = covered(x - 1, y), covered(x + 1, y)
            if not dn or not rt:
                c = OUTLINE if not dn else (DARK if c in (HI, LIGHT, MID) else OUTLINE)
            elif not up:
                c = HI if c in (HI, LIGHT) else LIGHT
            elif not lf:
                c = LIGHT if c in (HI, LIGHT, MID) else MID
            out[y][x] = c
    return out


TILES = [tile(m) for m in range(16)]


def write_tileset():
    p = os.path.join(ROOT, 'src/assets/tileset.asm')
    t = open(p).read()
    a = t.index('; Tree autotiles: 16 chars at TREE_CHAR_BASE')
    a = t.rindex('\n', 0, t.rindex(';====', 0, a)) + 1
    b = t.index('tileset_trees_end:')
    lines = [
        ';=======================================================================================',
        '; Tree autotiles: 16 chars at TREE_CHAR_BASE, one per 4-neighbor mask',
        '; (bit 0 = N, 1 = S, 2 = E, 3 = W). Generated by tools/art/gen_trees.py --',
        '; do not edit by hand. Leaf clumps lit from the top-left on the ground dither.',
        ';=======================================================================================',
        'fcm_tree_tiles:',
    ]
    for m, tl in enumerate(TILES):
        nm = ''.join(d for d, bit in (('N', N), ('S', S), ('E', E), ('W', W)) if m & bit) or 'isolated'
        lines.append(f'        ; mask {m:2d} ({nm})')
        for row in tl:
            lines.append('        .byte ' + ','.join(f'${v:02X}' for v in row))
    t = t[:a] + '\n'.join(lines) + '\n' + t[b:]
    open(p, 'w').write(t)


def preview(path):
    """A test forest on ground, 8x scale, beside the 16 tiles."""
    from PIL import Image
    rgb = dict(gen_zones.RGB)
    pal = gen_zones.load_base_palette() if hasattr(gen_zones, 'load_base_palette') else None
    vals = [int(m.group(1)) for m in re.finditer(r'#PB\s+(\d+)',
            open(os.path.join(ROOT, 'src/assets/palette.asm')).read())]
    full = {}
    fills = re.findall(r'(#PB\s+\d+|\.fill\s+[^,\n]+,\s*0)', open(os.path.join(ROOT, 'src/assets/palette.asm')).read())
    seq = []
    for f in fills:
        if f.startswith('#PB'):
            seq.append(int(f.split()[1]))
        else:
            seq += [0] * eval(re.match(r'\.fill\s+([^,]+),', f).group(1))
    for i in range(256):
        full[i] = (seq[i], seq[256 + i], seq[512 + i])
    full.update(rgb)
    shape = [
        "..............",
        "..TT......T...",
        ".TTTT....TTT..",
        ".TTTTTT..TT...",
        "..TTTTTTTTT.T.",
        "...TTTTTTTT...",
        "....TTTTTTTT..",
        ".T..TTT..TTT..",
        "....TT....T...",
        "..............",
    ]
    H, Wd = len(shape), len(shape[0])
    im = Image.new('RGB', (Wd * 8 + 16 + 4 * 10, max(H * 8, 4 * 10)))
    grounds = ground_chars()
    for my in range(H):
        for mx in range(Wd):
            if shape[my][mx] == 'T':
                t = lambda x, y: 0 <= y < H and 0 <= x < Wd and shape[y][x] == 'T'
                m = (N if t(mx, my - 1) else 0) | (S if t(mx, my + 1) else 0) | \
                    (E if t(mx + 1, my) else 0) | (W if t(mx - 1, my) else 0)
                ch = TILES[m]
            else:
                ch = grounds[(my & 1) * 2 + (mx & 1)]
            for y in range(8):
                for x in range(8):
                    im.putpixel((mx * 8 + x, my * 8 + y), full[ch[y][x]])
    for m in range(16):
        ox, oy = Wd * 8 + 16 + (m % 4) * 10, (m // 4) * 10
        for y in range(8):
            for x in range(8):
                im.putpixel((ox + x, oy + y), full[TILES[m][y][x]])
    im.resize((im.width * 6, im.height * 6), Image.NEAREST).save(path)


if __name__ == '__main__':
    if '--preview' in sys.argv:
        preview(sys.argv[sys.argv.index('--preview') + 1])
    else:
        write_tileset()
