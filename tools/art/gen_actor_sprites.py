#!/usr/bin/env python3
"""Generate the actor sprite art:

  src/assets/actor_shapes.asm  small actors + the unpowered bolt char (the loader
                               DMAs it to ACTOR_SPR_ADDR, bank 5)
  src/assets/big_sprites.asm   the tornado / monster frames as MEGA65 16-colour
                               sprites + their 15-colour palette (the loader DMAs
                               the frames to BIG_SPR_ADDR and writes the palette)

actor_shapes slots (64 bytes each; ACT_SHAPE_* / BOLT_SHAPE in
src/shared/ui_tile_layout.asm must match):
  0..3   small actors (16x16 mono, C64 sprite layout): truck, plane_r, plane_l, ship
  4..5   the unpowered bolt as one doubled 640-mode char (128 bytes)

Big sprites: each frame is 32x21 pixels drawn by TWO 16-colour sprites side by
side (4 = left half, 5 = right half), X- and Y-expanded: 64x42 on screen. A
16-colour sprite row is 8 bytes (16 pixels, high nibble first); each sprite is
168 bytes, stored on a 192-byte stride (pointers count 64 bytes), so a frame is
384 bytes. Frames (BIG_FRAME_* in ui_tile_layout.asm):
  0..3   tornado
  4..7   monster walking, facing right      8..11  facing left
  12     monster breathing fire, right      13     left
Colour 0 is transparent (the sprite colour register holds 0). Sprite n takes
its colours from entries n*16.. of the sprite palette bank; the loader fills
entries 64..95 (sprites 4 and 5) with BIG_PAL in a bank of its own.

The art is drawn as region masks (ASCII) and shaded by rules (light from the top
left, a dark outline round everything but the flame), so it reads as 16-bit era
pixel art. Usage: python tools/art/gen_actor_sprites.py [preview.png]
"""
import math
import os
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
OUT_SMALL = os.path.join(ROOT, "src", "assets", "actor_shapes.asm")
OUT_BIG = os.path.join(ROOT, "src", "assets", "big_sprites.asm")

W, H = 32, 21

# --- shared 15-colour palette (index 0 = transparent) ---------------------------------
BIG_PAL = [
    (0, 0, 0),          # 0  transparent
    (16, 20, 14),       # 1  K outline
    (26, 66, 30),       # 2  D dark green
    (44, 108, 44),      # 3  M mid green
    (74, 152, 58),      # 4  G green
    (138, 206, 92),     # 5  L light green
    (214, 196, 122),    # 6  B belly
    (62, 64, 74),       # 7  d dark grey
    (116, 118, 130),    # 8  g mid grey
    (178, 180, 192),    # 9  l light grey
    (240, 240, 236),    # 10 W white
    (255, 222, 48),     # 11 Y yellow (eye, flame core)
    (250, 128, 24),     # 12 O orange
    (206, 38, 28),      # 13 R red (mouth, flame tips)
    (122, 82, 44),      # 14 n brown (debris)
    (160, 136, 84),     # 15 b belly shade
]
K, D, M, G, L, B, d, g, l, Wt, Y, O, R, n, b = range(1, 16)

# --- small actors (16x16, the original hand-made shapes) ------------------------------
SMALL = {
    "truck": [0x0000, 0x0000, 0x0000, 0x3FE0, 0x2ABC, 0x3FF6, 0x3FF6, 0x3FFE,
              0x3FFE, 0x1830, 0x1830, 0, 0, 0, 0, 0],
    "plane_r": [0x0000, 0x0300, 0x0380, 0x01C0, 0x81E0, 0xC1F0, 0xFFFE, 0xFFFF,
                0xFFFE, 0xC1F0, 0x81E0, 0x01C0, 0x0380, 0x0300, 0, 0],
    "plane_l": [0x0000, 0x00C0, 0x01C0, 0x0380, 0x0781, 0x0F83, 0x7FFF, 0xFFFF,
                0x7FFF, 0x0F83, 0x0781, 0x0380, 0x01C0, 0x00C0, 0, 0],
    "ship": [0, 0, 0, 0x0300, 0x0300, 0x07C0, 0x0FE0, 0xFFFF, 0x7FFE, 0x3FFC,
             0x1FF8, 0, 0, 0, 0, 0],
}
SMALL_ORDER = ["truck", "plane_r", "plane_l", "ship"]

BOLT = [
    ".....YY.",
    "....YY..",
    "...YY...",
    "..YYYYY.",
    "....YY..",
    "...YY...",
    "..YY....",
    "..Y.....",
]
BOLT_COL = {".": 0x00, "Y": 0x0A}

# --- monster masks (facing right) ------------------------------------------------------
# '#' body  'h' body in shadow (far leg / arm)  'b' belly  's' dorsal plate
# 'e' eye  'm' mouth  'c' claw / tooth  'f' flame  '.' empty
# Columns 0 / 31 and rows 0 / 20 stay empty for the outline. Rows 0..12 are the
# upper body (shared); rows 13..20 hold legs + tail, one set per walk frame.
MON_UPPER = [
    "................................",
    "..................#######.......",
    "..............ss.##########.....",
    ".............sss##e#########....",
    "..............s#######c#c#c#c##.",
    "............ss.#####mmmmmmmm....",
    "...........sss.######c#c#c#.....",
    "............s######bbb#.........",
    "..........ss.######bbbbh#.......",
    ".........sss######bbbbbhhc......",
    "..........s#######bbbbb..c......",
    "........ss.#######bbbbbb........",
    ".......sss########bbbbbb........",
]
MON_LOWER = [
    [   # 0: near (right) leg forward, far leg back
        "........s#########bbbbbb........",
        "....###########hhh##bbb.........",
        "..#######..hhhhh..#####.........",
        ".#####....hhhh.....#####........",
        ".###.....hhhh.......#####.......",
        ".##.....hhhh.........#####......",
        ".......chhhh.........#####cc....",
        "................................",
    ],
    [   # 1: passing (legs together)
        "........s#########bbbbbb........",
        "..############hhh###bbb.........",
        ".#######.....hhh######..........",
        "####.........hhh#####...........",
        "##...........hhh#####...........",
        "............hhhh#####...........",
        "...........chhhh#####cc.........",
        "................................",
    ],
    [   # 2: far leg forward, near leg back
        "........s#########bbbbbb........",
        "....###############bbbhh........",
        "..#######.....#####...hhhh......",
        ".#####.......#####.....hhhh.....",
        ".###........#####.......hhhh....",
        ".##........#####.........hhhh...",
        "..........#####cc........hhhhc..",
        "................................",
    ],
    [   # 3: passing, tail swung up
        "........s#########bbbbbb........",
        "...#############hhh#bbb.........",
        "..######.....hhh######..........",
        "..####.......hhh#####...........",
        ".####........hhh#####...........",
        ".##.........hhhh#####...........",
        ".##........chhhh#####cc.........",
        "................................",
    ],
]


# The masks above are drawn 32 wide, which read too fat on screen. Slim the
# tail and torso by dropping these columns (the head, jaws and teeth at
# cols 20+ are untouched), then centre the result back in 32 columns.
SLIM_DROP = (3, 6, 9, 12, 15, 18)
SLIM_PAD_L = len(SLIM_DROP) // 2


def slim(rows):
    out = []
    for r in rows:
        keep = [c for x, c in enumerate(r) if x not in SLIM_DROP]
        pad_r = W - SLIM_PAD_L - len(keep)
        out.append(["."] * SLIM_PAD_L + keep + ["."] * pad_r)
    return out


def mon_mask(f, breath=False):
    rows = [list(r) for r in MON_UPPER + MON_LOWER[f]]
    assert len(rows) == H and all(len(r) == W for r in rows), f
    if f in (0, 2):                       # bob: on the contact frames the body sinks 1 px
        rows = [list("." * W)] + [list(r) for r in MON_UPPER[0:12]] + \
            [list(r) for r in MON_LOWER[f]]
    if breath:
        # jaw wide open and a cone of fire roaring out of the mouth
        rows[4] = list("..............s#######c#c#c.....")
        rows[5] = list("............ss.#####mmmmmm......")
        rows[6] = list("...........sss.######c#c#.......")
    rows = slim(rows)
    if breath:
        # slimming shifted the head 3 px left, so the mouth already ends
        # where the flame starts (col 23)
        for x in range(23, W - 1):
            half = 0.6 + (x - 23) * 0.62
            for y in range(1, H - 1):
                if abs(y + 0.5 - 5.5) <= half and rows[y][x] == ".":
                    edge = abs(y + 0.5 - 5.5) > half - 1.0 or x == W - 2
                    if not (edge and (x * 5 + y * 3) % 4 == 0):     # ragged tongues
                        rows[y][x] = "f"
    return rows


def shade_monster(mask):
    def inside(x, y):
        return 0 <= x < W and 0 <= y < H and mask[y][x] not in ".f"
    pix = [[0] * W for _ in range(H)]
    for y in range(H):
        for x in range(W):
            c = mask[y][x]
            if c == ".":
                continue
            up, left = not inside(x, y - 1), not inside(x - 1, y)
            down, right = not inside(x, y + 1), not inside(x + 1, y)
            if c == "#":
                v = G
                if (x * 3 + y * 5) % 11 == 0:
                    v = M                          # scales
                if down or right:
                    v = M
                if down and right:
                    v = D
                if up or left:
                    v = L
            elif c == "h":
                v = M
                if down or right:
                    v = D
                if up or left:
                    v = G
            elif c == "b":
                v = B
                if (y % 2 == 0 and not up) or down or right:
                    v = b                          # belly ridges
            elif c == "s":
                v = l
                if up or left:
                    v = Wt
                if down:
                    v = g
            elif c == "e":
                v = Y
            elif c == "m":
                v = R
            elif c == "c":
                v = Wt
            elif c == "f":
                # flame: white-hot at the mouth, then yellow, orange, red tips
                r = math.hypot(x + 0.5 - 22.5, (y + 0.5 - 5.5) * 1.5)
                flick = ((x * 7 + y * 3) % 5) * 0.25
                v = Y if r + flick < 3.6 else (O if r + flick < 6.4 else R)
                if r < 1.2:
                    v = Wt
            else:
                raise ValueError(c)
            pix[y][x] = v
    # pupil: a dark dot in front of the eye glow
    outline(pix, mask)
    return pix


def outline(pix, mask=None):
    add = []
    for y in range(H):
        for x in range(W):
            if pix[y][x]:
                continue
            for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                xx, yy = x + dx, y + dy
                if 0 <= xx < W and 0 <= yy < H and pix[yy][xx] and \
                        (mask is None or mask[yy][xx] != "f"):
                    add.append((x, y))
                    break
    for x, y in add:
        pix[y][x] = K


# --- tornado ---------------------------------------------------------------------------
def tornado(f):
    pix = [[0] * W for _ in range(H)]
    prof = {}
    for y in range(1, H - 2):
        t = (y - 1) / (H - 4)              # 0 top .. 1 tip
        half = 12.5 * (1 - t) ** 1.5 + 1.0
        if y <= 2:
            half += 1.0                    # the cloud lip
        cx = 15.5 + 3.5 * math.sin(t * 2.8 + f * math.pi / 2) * t
        prof[y] = (cx, half)
        for x in range(1, W - 1):
            u = (x + 0.5 - cx) / half      # -1 .. 1 across the funnel
            if abs(u) > 1:
                continue
            v = g
            if u < -0.45:
                v = l
            if u < -0.8:
                v = Wt
            if u > 0.45:
                v = d
            # swirl bands: slanted stripes drifting with the frame
            band = (y * 1.0 + u * 3.0 - f * 1.5) % 4.0
            if band < 1.0 and y < H - 5:
                v = {Wt: l, l: g, g: d, d: K}[v]
            pix[y][x] = v
    # dust skirt at the tip and debris orbiting the lower funnel
    tipx, _ = prof[H - 3]
    for dx in range(-4, 5):
        x = int(tipx) + dx
        if 1 <= x < W - 1:
            pix[H - 2][x] = n if abs(dx) < 3 else N_DARK
    for k in range(4):
        a = f * math.pi / 2 + k * math.pi / 2
        x = int(round(15.5 + 12 * math.cos(a)))
        y = int(round(12 + 4 * math.sin(a)))
        if 1 <= x < W - 2 and 1 <= y < H - 2 and not pix[y][x]:
            for dx, dy in ((0, 0), (1, 0), (0, 1), (1, 1)):
                if y + dy < H - 1:
                    pix[y + dy][x + dx] = n if (dx + dy + k) % 2 else N_DARK
    outline(pix)
    return pix


N_DARK = 7          # dark grey doubles as the dark debris colour

# --- fire truck: a 16-colour sprite 7 (16x16 of 16x21, 1:1), four facings --------------
# Top-down, light from the top left, a drop shadow to the bottom right so it sits
# above the map. Its own palette: sprite 7's entries 7*16+1.. of the sprite bank.
# Colours 14 / 15 are the light bar's two halves: actors.asm swaps their palette
# entries a few times a second (red / blue flashing), so the frames never change.
TRUCK_PAL = [
    (0, 0, 0),          # 0  transparent
    (24, 14, 14),       # 1  outline
    (118, 14, 12),      # 2  red shade
    (204, 32, 24),      # 3  red
    (250, 96, 72),      # 4  red highlight
    (28, 44, 72),       # 5  glass dark
    (128, 176, 216),    # 6  glass light
    (226, 226, 230),    # 7  chrome / ladder rail
    (150, 150, 162),    # 8  ladder rung
    (78, 78, 90),       # 9  shadow under the ladder
    (22, 22, 24),       # 10 tyre
    (246, 204, 40),     # 11 yellow stripe
    (255, 255, 255),    # 12 white roof number
    (40, 34, 30),       # 13 drop shadow
    (255, 40, 40),      # 14 light bar left  (palette-flashed)
    (40, 60, 255),      # 15 light bar right (palette-flashed)
]
# Facing north (front at the top), 12 wide: tyres stick out at the sides.
# hex digits = colours above, '.' = transparent.
TRUCK_N = [
    "..11111111..",
    ".1777777771.",
    "A1433333321A",
    "A1566666651A",
    ".1556666551.",
    ".1EEEEFFFF1.",
    ".14CCCCCC21.",
    ".1BBBBBBBB1.",
    ".1478888721.",
    ".1479999721.",
    "A1478888721A",
    "A1479999721A",
    "A1478888721A",
    ".1479999721.",
    ".1433333321.",
    "..11111111..",
]


def truck_frames():
    base = [[0 if c == "." else int(c, 16) for c in row] for row in TRUCK_N]
    h, w = len(base), len(base[0])
    rot_cw = lambda p: [[p[len(p) - 1 - x][y] for x in range(len(p))] for y in range(len(p[0]))]
    north = base
    east = rot_cw(north)
    south = rot_cw(east)
    west = rot_cw(south)
    out = []
    for name, art in (("east", east), ("west", west), ("north", north), ("south", south)):
        pix = [[0] * 16 for _ in range(H)]
        ah, aw = len(art), len(art[0])
        oy, ox = (16 - ah) // 2, (16 - aw) // 2
        for y in range(ah):
            for x in range(aw):
                pix[oy + y][ox + x] = art[y][x]
        # light from the top left, whichever way it faces: red next to the
        # outline above / left -> highlight, below / right -> shade
        for y in range(1, H - 1):
            for x in range(1, 15):
                if pix[y][x] in (2, 3, 4):
                    if pix[y - 1][x] == 1 or pix[y][x - 1] == 1:
                        pix[y][x] = 4
                    elif pix[y + 1][x] == 1 or pix[y][x + 1] == 1:
                        pix[y][x] = 2
                    else:
                        pix[y][x] = 3
        for y in range(H - 1, 0, -1):    # drop shadow: 1 px down-right of the body
            for x in range(15, 0, -1):
                if pix[y][x] == 0 and pix[y - 1][x - 1] not in (0, 13):
                    pix[y][x] = 13
        out.append(("truck " + name, pix))
    return out


# --- riot: a 16-colour sprite 4 (16x16 of 16x21, 1:1), four frames ----------------------
# Three rioters seen from above at an angle, in BIG_PAL (sprite 4's colours).
# The one on the left winds up and throws a burning bottle that arcs to the
# right over the frames; the other two shake their fists in turn. A dark
# outline and a drop shadow, like the truck, so it reads over the map.
def person(pix, x, y, shirt, arm, skin=B):
    """A 4x7 figure with its top-left at x, y. arm: None, 'up', 'back'."""
    rows = [
        ".hh.",
        ".ss.",
        "cccc",
        "cccc",
        ".cc.",
        ".dd.",
        ".dd.",
    ]
    for dy, r in enumerate(rows):
        for dx, ch in enumerate(r):
            v = {"h": d, "s": skin, "c": shirt, "d": n}.get(ch)
            if v:
                pix[y + dy][x + dx] = v
    if arm == "up":                 # fist raised above the right shoulder
        pix[y + 2][x + 4] = shirt
        pix[y + 1][x + 4] = skin
        pix[y][x + 4] = skin
    elif arm == "back":             # winding up: hand behind the head
        pix[y][x + 3] = skin
        pix[y - 1][x + 3] = skin


def riot_frames():
    out = []
    # the bottle's path (x, y of its body) per frame; None = in the hand
    bottle = [None, (6, 1), (10, 0), (13, 2)]
    for f in range(4):
        pix = [[0] * 16 for _ in range(H)]
        person(pix, 6, 5, R, "up" if f in (1, 3) else None)          # back middle
        person(pix, 11, 8, Wt, "up" if f in (0, 2) else None, skin=b)  # right
        person(pix, 1, 8, G, "back" if f == 0 else "up")              # the thrower
        if bottle[f] is None:
            bx, by = 4, 5                    # held behind the head
        else:
            bx, by = bottle[f]
        pix[by + 1][bx] = M                  # the bottle
        pix[by][bx] = Y                      # its burning rag
        if by > 0:
            pix[by - 1][bx] = O
        if bx - 1 >= 0 and f:
            pix[by][bx - 1] = O              # a flicker trailing behind
        # dark outline round everything but the flame
        flame = (Y, O)
        add = []
        for y in range(H):
            for x in range(16):
                if pix[y][x]:
                    continue
                for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                    xx, yy = x + dx, y + dy
                    if 0 <= xx < 16 and 0 <= yy < H and pix[yy][xx] not in (0,) + flame:
                        add.append((x, y))
                        break
        for x, y in add:
            pix[y][x] = K
        for y in range(H - 1, 0, -1):        # drop shadow: 1 px down-right
            for x in range(15, 0, -1):
                if pix[y][x] == 0 and pix[y - 1][x - 1] == K and y > 5:
                    pix[y][x] = N_DARK
        out.append(("riot %d" % f, pix))
    return out


def mirror(pix):
    return [list(reversed(r)) for r in pix]


# --- encoders ---------------------------------------------------------------------------
def spr16_bytes(pix, x0):
    out = []
    for y in range(H):
        for x in range(x0, x0 + 16, 2):
            out.append((pix[y][x] << 4) | pix[y][x + 1])
    out += [0] * (192 - len(out))
    return out


def small_bytes(rows16):
    data = []
    for y in range(21):
        v = rows16[y] if y < len(rows16) else 0
        data += [(v >> 8) & 0xFF, v & 0xFF, 0]
    data.append(0)
    return data


def bolt_bytes():
    out = [0] * 128
    for y in range(8):
        for x in range(8):
            c = BOLT_COL[BOLT[y][x]]
            off = (64 if x >= 4 else 0) + y * 8 + (x & 3) * 2
            out[off] = c
            out[off + 1] = c
    return out


def emit(lines, label, data):
    lines.append("        ; %s" % label)
    for i in range(0, len(data), 16):
        lines.append("        .byte " + ",".join("$%02X" % v for v in data[i:i + 16]))


def frames():
    fr = [("tornado %d" % f, tornado(f)) for f in range(4)]
    mon = [shade_monster(mon_mask(f)) for f in range(4)]
    fr += [("monster right %d" % f, p) for f, p in enumerate(mon)]
    fr += [("monster left %d" % f, mirror(p)) for f, p in enumerate(mon)]
    br = shade_monster(mon_mask(1, breath=True))
    fr += [("monster fire right", br), ("monster fire left", mirror(br))]
    return fr


def main():
    # small block
    lines = [
        ";" + "=" * 87,
        "; Actor sprite shapes + the unpowered bolt char. GENERATED by",
        "; tools/art/gen_actor_sprites.py -- edit the art there and re-run it.",
        "; The loader DMAs this block to ACTOR_SPR_ADDR (bank 5) at boot. Slot order",
        "; must match ACT_SHAPE_* / BOLT_SHAPE (shared/ui_tile_layout.asm).",
        ";" + "=" * 87,
        "actor_shapes:",
    ]
    for nm in SMALL_ORDER:
        emit(lines, nm, small_bytes(SMALL[nm]))
    emit(lines, "unpowered bolt char (doubled, 128 bytes)", bolt_bytes())
    lines += ["actor_shapes_end:",
              "        .cerror actor_shapes_end - actor_shapes != ACT_SHAPE_COUNT * 64, \"actor shape block size\"",
              ""]
    with open(OUT_SMALL, "w", newline="\n") as fh:
        fh.write("\n".join(lines))

    fr = frames()
    lines = [
        ";" + "=" * 87,
        "; Tornado / monster frames: MEGA65 16-colour sprites. GENERATED by",
        "; tools/art/gen_actor_sprites.py -- edit the art there and re-run it.",
        "; Each frame: left half (sprite 4) then right half (sprite 5), 192 bytes each",
        "; (21 rows x 8 bytes + pad). The loader DMAs big_sprites to BIG_SPR_ADDR and",
        "; writes big_sprite_pal (nibble-swapped R, G, B for colours 1..15) to the",
        "; sprite palette bank, entries 4*16+1.. and 5*16+1...",
        ";" + "=" * 87,
        "big_sprites:",
    ]
    for label, pix in fr:
        emit(lines, label + " (left)", spr16_bytes(pix, 0))
        emit(lines, label + " (right)", spr16_bytes(pix, 16))
    lines.append("        .cerror * - big_sprites != BIG_FRAME_COUNT * 384, \"big sprite block size\"")
    tr = truck_frames()
    lines.append("truck_sprites:                  ; TRUCK_SPR_ADDR: east, west, north, south")
    for label, pix in tr:
        emit(lines, label, spr16_bytes(pix, 0))
    lines.append("big_sprites_end:")
    lines.append("        .cerror big_sprites_end - truck_sprites != TRUCK_FRAMES * 192, \"truck sprite block size\"")
    rf = riot_frames()
    lines.append("riot_sprites:                   ; RIOT_SPR_ADDR (the loader DMAs it there)")
    for label, pix in rf:
        emit(lines, label, spr16_bytes(pix, 0))
    lines.append("riot_sprites_end:")
    lines.append("        .cerror riot_sprites_end - riot_sprites != RIOT_FRAMES * 192, \"riot sprite block size\"")

    def nsw(v):
        return ((v & 0x0F) << 4) | (v >> 4)
    lines.append("big_sprite_pal:")
    for ch in range(3):
        lines.append("        .byte " + ",".join("$%02X" % nsw(c[ch]) for c in BIG_PAL[1:]))
    lines.append("truck_sprite_pal:")
    for ch in range(3):
        lines.append("        .byte " + ",".join("$%02X" % nsw(c[ch]) for c in TRUCK_PAL[1:]))
    lines.append("")
    with open(OUT_BIG, "w", newline="\n") as fh:
        fh.write("\n".join(lines))
    print("wrote %d big frames (%d bytes)" % (len(fr), len(fr) * 384))
    if len(sys.argv) > 1:
        preview(sys.argv[1], fr)
        truck_preview(sys.argv[1].replace(".png", "-truck.png"), tr)
        truck_preview(sys.argv[1].replace(".png", "-riot.png"), rf, BIG_PAL)


def truck_preview(path, tr, pal=TRUCK_PAL):
    from PIL import Image
    S = 8
    img = Image.new("RGB", (len(tr) * (16 * S + 8), 18 * S + 8), (112, 84, 52))
    px = img.load()
    for i, (_, pix) in enumerate(tr):
        for y in range(18):
            for x in range(16):
                if pix[y][x]:
                    for dy in range(S):
                        for dx in range(S):
                            px[i * (16 * S + 8) + 4 + x * S + dx, 4 + y * S + dy] = pal[pix[y][x]]
    img.save(path)
    print("preview", path)


def preview(path, fr):
    from PIL import Image
    S = 3                                   # 32x21 art -> 64x42 screen px -> x3
    cell = (W * 2 * S + 8, H * 2 * S + 8)
    cols = 4
    rows = (len(fr) + cols - 1) // cols
    img = Image.new("RGB", (cols * cell[0], rows * cell[1] + 40), (112, 84, 52))
    px = img.load()
    for i, (_, pix) in enumerate(fr):
        ox, oy = (i % cols) * cell[0] + 4, (i // cols) * cell[1] + 4
        for y in range(H):
            for x in range(W):
                if not pix[y][x]:
                    continue
                c = BIG_PAL[pix[y][x]]
                for dy in range(2 * S):
                    for dx in range(2 * S):
                        px[ox + x * 2 * S + dx, oy + y * 2 * S + dy] = c
    for y in range(8):
        for x in range(8):
            c = (240, 240, 0) if BOLT[y][x] == "Y" else (0, 0, 0)
            for dy in range(4):
                for dx in range(8):
                    px[x * 8 + dx + 4, rows * cell[1] + 4 + y * 4 + dy] = c
    img.save(path)
    print("preview", path)


if __name__ == "__main__":
    main()
