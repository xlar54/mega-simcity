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
    lines.append("big_sprites_end:")
    lines.append("        .cerror big_sprites_end - big_sprites != BIG_FRAME_COUNT * 384, \"big sprite block size\"")

    def nsw(v):
        return ((v & 0x0F) << 4) | (v >> 4)
    lines.append("big_sprite_pal:")
    for ch in range(3):
        lines.append("        .byte " + ",".join("$%02X" % nsw(c[ch]) for c in BIG_PAL[1:]))
    lines.append("")
    with open(OUT_BIG, "w", newline="\n") as fh:
        fh.write("\n".join(lines))
    print("wrote %d big frames (%d bytes)" % (len(fr), len(fr) * 384))
    if len(sys.argv) > 1:
        preview(sys.argv[1], fr)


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
