"""Generate the seed of the shipped showcase city "METROPOLIS" (save format 2).

The city is a metro area of five districts (downtown, the port, Westside,
Southside, Northgate) separated by green belts and joined by highways, on a
river that runs into the sea on the east coast. Each district is a grid of
long blocks, 6 cells wide (two 3x3 zones) and 12 tall (four zones), with a
one-cell road between blocks, so every zone fronts a road with as little road
as possible (road upkeep is $12 a cell a year, finance.asm). The zone
registries held at most 128 R, 128 C and 128 I zones when the plan was made
(format 1); format 2 has room for 255 of each (population.asm
ZONE_POP_MAX_COUNT), the plan still uses about 128.

Every map value uses the game's own encodings (src/platform.asm): roads, rails
and power lines are auto-tiled the way src/networks/linear_net.asm /
powerlines.asm would, water shores and trees get their 4-neighbour masks
(water_shore.asm / trees.asm), the seven layered buildings are origin + body,
the airport uses the class of each cell's art (src/assets/airport.asm layout).
Power: a flood from the plants (power.asm is_power_node) checks that every
zone and building is connected; unconnected groups are joined by the shortest
power line, crossing roads / rails on *_POWER tiles and water on power bridges.

This only writes the SEED: the zone registries hold starting populations and
the zone cells are empty plots. tools/bigcity/grow.sh then loads the seed in
the mega65-emu emulator, lets the game's own monthly passes develop the city
for a few years and saves it from the game, so every derived value is the
game's own. The result is src/assets/cities/metropolis.sim.

usage: python tools/gen_bigcity.py OUT.sim [preview.png]   (after build.bat:
       it takes ovr-sim's initial state block from target/ovr-sim)
"""
import math
import os
import random
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
W, H = 240, 200

# ---- cell values (src/platform.asm) -------------------------------------------------
WATER, GROUND = 0, 1
ROAD = dict(h=8, v=9, x4=10, nw=11, ne=12, sw=13, se=14, tn=15, ts=16, te=17, tw=18,
            h_power=19, v_power=20, br_h=21, br_v=22)
RAIL = dict(h=155, v=156, x4=157, nw=158, ne=159, sw=160, se=161, tn=162, ts=163,
            te=164, tw=165, h_power=166, v_power=167, br_h=168, br_v=169,
            h_road=170, v_road=171)
PL_H, PL_V, PL_POLE = 24, 25, 26
PBR_H, PBR_V = 153, 154
STADIUM, SEAPORT, COAL, NUKE, PARK, POLICE, FIRE = 28, 30, 71, 73, 173, 175, 234
TREE0 = 95
SHORE0 = 111
ZONE0 = 126                 # + kind*9 + dy*3 + dx
AIRPORT = 243               # origin; body = 243 + class (1 grass, 2 tarmac, 3 building)
AIRPORT_T1, AIRPORT_T2 = 69, 187
BRIDGES = {ROAD['br_h'], ROAD['br_v'], RAIL['br_h'], RAIL['br_v'], PBR_H, PBR_V}

N, S, E, Wb = 1, 2, 4, 8
NE, NW, SE, SW = 0x10, 0x20, 0x40, 0x80

# Save format 1 (src/overlays/ovr-disk.asm header)
SAVE_VERSION = 2
ZMAX, SMAX, PLANT_MAX = 255, 128, 32     # zone / police+fire registry slots
SCN_STATE_BYTES = 9
HIST_BYTES = 2 + 112 * 6 * 2
SIM_STATE_ADDR, SIM_STATE_LEN, OVR_ADDR = 0xAE40, 0x1C0, 0xA000
COAL_OUT, NUKE_OUT = 40, 120

# ---- city plan -----------------------------------------------------------------------
P = 7                        # column period (6-cell block + road)
# Block letters. R / C / I: eight zones. r / c / i: seven zones + police
# station; f / g / j: seven zones + fire station (R / C / I). P two parks,
# S stadium and a park, E three nuclear plants and a coal plant, T woods,
# . nothing (no roads either).
DISTRICTS = {
    #           grid origin (a road corner), block rows (each 12 cells tall),
    #           the inner cross streets kept (zones only need their side roads)
    'downtown': (140, 53, ["RCCCCPT",
                           "CCSCcTT",
                           "TgCCCTR"], {1}),
    'port':     (140, 99, ["TIIjIIT",
                           "TIiIEII",
                           "TTTIIIT"], {1}),
    'westside': (84, 40, [".TRrT",
                          "TRCRT",
                          "TfRTT"], set()),
    'southside': (84, 99, ["TTRCfT",
                           "RTrTCT",
                           "TIIITT"], {2}),
    'northgate': (133, 8, ["TRCRT",
                           "TrPRT"], set()),
}
ROW_H = 12
ROAD_BLOCKS = 'RCIrcifgjS'   # blocks that want roads round them (zones need them)
RIVER_Y = (93, 98)           # the river through the city (rows); banks are roads
RIVER_X0 = 84                # west of here it meanders to the map edge
COAST_X = 194                # the sea starts here (or further east) beside the city
SEAPORT_AT = ('port', 6, 1)  # the seaport sits east of this block, on the coast
AIRPORT_POS = (25, 118)      # 16x16, west of Southside
RAILS = [('h', 86, 189, 138)]                # freight line: Southside yards to the port
HIGHWAYS = [('h', 119, 140, 66),             # Westside - downtown
            ('h', 126, 140, 112),            # Southside - port
            ('v', 105, 79, 99),              # Westside - Southside bridge
            ('v', 161, 92, 99),              # downtown - port bridge
            ('v', 154, 34, 53)]              # Northgate - downtown
EDGE_HIGHWAYS = [(0, 112, 1, 0),             # west, past the airport
                 (147, 0, 0, 1)]             # north into Northgate
LAKES = [(40, 162, 11, 6), (62, 20, 9, 5)]

START_FUNDS = 60000
START_MONTH, START_YEAR = 1, 1996
TAX_R, TAX_C, TAX_I = 9, 9, 9   # 10% and up: "Taxes are too high" (news.asm)


def main():
    out = sys.argv[1] if len(sys.argv) > 1 else os.path.join(ROOT, 'target', 'seed.sim')
    preview = sys.argv[2] if len(sys.argv) > 2 else None
    rnd = random.Random(1996)
    kind = [['G'] * W for _ in range(H)]        # symbolic plan
    val = [[GROUND] * W for _ in range(H)]

    def inb(x, y):
        return 0 <= x < W and 0 <= y < H

    # ---- districts --------------------------------------------------------------------
    blocks = []                                  # (letter, x0, y0, district, i, j)
    block_at = {}                                # (district, i, j) -> letter

    for name, (gx, gy, rows, cross) in DISTRICTS.items():
        for j, row in enumerate(rows):
            for i, b in enumerate(row):
                block_at[(name, i, j)] = b
                blocks.append((b, gx + P * i + 1, gy + (ROW_H + 1) * j + 1, name, i, j))

    def roadable(name, i, j):
        return block_at.get((name, i, j), '.') in ROAD_BLOCKS

    def in_district(x, y):
        for name, (gx, gy, rows, cross) in DISTRICTS.items():
            if gx <= x <= gx + P * len(rows[0]) and gy <= y <= gy + (ROW_H + 1) * len(rows):
                i, j = (x - gx - 1) // P, (y - gy - 1) // (ROW_H + 1)
                if block_at.get((name, i, j), '.') != '.':
                    return True
        return False

    # ---- terrain: sea, river, lakes ----------------------------------------------------
    for y in range(H):
        far = max(0.0, (abs(y - 92) - 52) / 40.0)
        cx = int(COAST_X + 2 + 2 * math.sin(y / 11.0) + 1.5 * math.sin(y / 4.7)
                 + 30 * min(1.0, far) ** 1.4)
        if 34 <= y <= 150:
            cx = max(COAST_X, cx)
        for x in range(cx, W):
            kind[y][x] = 'W'
    for x in range(W):
        if x < RIVER_X0:
            mid = (RIVER_Y[0] + RIVER_Y[1]) / 2 + 6 * math.sin((x - RIVER_X0) / 13.0) \
                + 2 * math.sin(x / 6.0)
            top, bot = int(mid - 2.5), int(mid + 2.5)
        else:
            top, bot = RIVER_Y
        for y in range(top, bot + 1):
            kind[y][x] = 'W'
    for (lx, ly, rx, ry) in LAKES:
        for y in range(ly - ry, ly + ry + 1):
            for x in range(lx - rx, lx + rx + 1):
                d = ((x - lx) / rx) ** 2 + ((y - ly) / ry) ** 2
                if inb(x, y) and d + 0.15 * math.sin(x * 0.9 + y * 0.7) < 1:
                    kind[y][x] = 'W'

    def noise(x, y):
        return (math.sin(x * 0.11 + 1.3) + math.sin(y * 0.13 + 0.4)
                + math.sin((x + y) * 0.07 + 2.0) + 0.6 * math.sin(x * 0.31 - y * 0.23))

    # ---- lines: rails first (roads drawn across them become level crossings) ----------
    def put_line(x, y, what):
        k = kind[y][x]
        if k == 'W':
            kind[y][x] = what + 'w'              # bridge
        elif k in ('R', 'L') and k != what:
            kind[y][x] = 'X'                     # rail + road crossing
        elif k not in ('Rw', 'Lw', 'X'):
            kind[y][x] = what

    def hline(x0, x1, y, what):
        for x in range(min(x0, x1), max(x0, x1) + 1):
            put_line(x, y, what)

    def vline(x, y0, y1, what):
        for y in range(min(y0, y1), max(y0, y1) + 1):
            put_line(x, y, what)

    for (o, a, b, c) in RAILS:
        if o == 'h':
            hline(a, b, c, 'L')
        else:
            vline(a, b, c, 'L')

    for name, (gx, gy, rows, cross) in DISTRICTS.items():
        cols = len(rows[0])
        for j in range(len(rows) + 1):
            y = gy + (ROW_H + 1) * j
            for i in range(cols):
                if not (roadable(name, i, j - 1) or roadable(name, i, j)):
                    continue
                x0 = gx + P * i
                if 0 < j < len(rows) and j not in cross:
                    for x in range(x0 + 1, x0 + P):
                        kind[y][x] = 'T'         # a hedge instead of a street
                    continue
                if all(kind[y][x] == 'L' for x in range(x0 + 1, x0 + P)):
                    continue                     # the rail runs here
                hline(x0, x0 + P, y, 'R')
        for i in range(cols + 1):
            x = gx + P * i
            for j in range(len(rows)):
                if not (roadable(name, i - 1, j) or roadable(name, i, j)):
                    continue
                y0 = gy + (ROW_H + 1) * j
                if all(kind[y][x] == 'L' for y in range(y0 + 1, y0 + ROW_H + 1)):
                    continue
                vline(x, y0, y0 + ROW_H + 1, 'R')

    for (o, a, b, c) in HIGHWAYS:
        if o == 'h':
            hline(a, b, c, 'R')
        else:
            vline(a, b, c, 'R')

    def highway(x, y, dx, dy):
        while inb(x, y) and kind[y][x] not in ('R', 'X'):
            put_line(x, y, 'R')
            x, y = x + dx, y + dy

    for (x, y, dx, dy) in EDGE_HIGHWAYS:
        highway(x, y, dx, dy)

    # ---- block contents -------------------------------------------------------------
    zones = {'R': [], 'C': [], 'I': []}
    police, fire, plants, structs = [], [], [], []
    KIND_IDX = {'R': 0, 'C': 1, 'I': 2}

    def place_zone(z, x, y):
        zones[z].append((x, y))
        for dy in range(3):
            for dx in range(3):
                kind[y + dy][x + dx] = 'Z'
                val[y + dy][x + dx] = ZONE0 + KIND_IDX[z] * 9 + dy * 3 + dx

    def place_struct(origin, cols, rows, x, y):
        for dy in range(rows):
            for dx in range(cols):
                assert kind[y + dy][x + dx] in 'GT', (x, y)
                kind[y + dy][x + dx] = 'B'
                val[y + dy][x + dx] = origin + (0 if dx == 0 and dy == 0 else 1)

    def fill_trees(x0, y0, w, h):
        for y in range(y0, y0 + h):
            for x in range(x0, x0 + w):
                if inb(x, y) and kind[y][x] == 'G':
                    kind[y][x] = 'T'

    SPECIAL = {'r': ('R', POLICE), 'c': ('C', POLICE), 'i': ('I', POLICE),
               'f': ('R', FIRE), 'g': ('C', FIRE), 'j': ('I', FIRE)}
    for (b, x0, y0, name, i, j) in blocks:
        slots = [(x0 + 3 * a, y0 + 3 * r) for r in range(ROW_H // 3) for a in range(2)]
        if b in 'RCI':
            for (x, y) in slots:
                place_zone(b, x, y)
        elif b in SPECIAL:
            z, s = SPECIAL[b]
            sp = len(slots) - 1 - (i + j) % 2        # a bottom-row slot
            for n, (x, y) in enumerate(slots):
                if n == sp:
                    place_struct(s, 3, 3, x, y)
                    (police if s == POLICE else fire).append((x, y))
                else:
                    place_zone(z, x, y)
        elif b == 'P':
            place_struct(PARK, 4, 4, x0 + 1, y0 + 1)
            place_struct(PARK, 4, 4, x0 + 1, y0 + 7)
        elif b == 'S':
            place_struct(STADIUM, 4, 4, x0 + 1, y0 + 1)
            place_struct(PARK, 4, 4, x0 + 1, y0 + 7)
            structs.append('stadium')
        elif b == 'E':
            place_struct(NUKE, 3, 4, x0, y0)
            place_struct(NUKE, 3, 4, x0 + 3, y0)
            place_struct(NUKE, 3, 4, x0, y0 + 6)
            place_struct(COAL, 3, 4, x0 + 3, y0 + 6)
            plants += [(x0, y0, 1), (x0 + 3, y0, 1), (x0, y0 + 6, 1), (x0 + 3, y0 + 6, 0)]
        if b != '.':
            fill_trees(x0, y0, 6, ROW_H)

    ax, ay = AIRPORT_POS
    lay = airport_layout()
    for dy in range(16):
        for dx in range(16):
            c = lay[dy * 16 + dx]
            cls = 1 if c < AIRPORT_T1 else (2 if c < AIRPORT_T2 else 3)
            assert kind[ay + dy][ax + dx] == 'G'
            kind[ay + dy][ax + dx] = 'B'
            val[ay + dy][ax + dx] = AIRPORT if dx == 0 and dy == 0 else AIRPORT + cls
    fill_trees(ax - 2, ay - 2, 20, 20)
    structs.append('airport')

    # A zone needs a road on its 12-cell perimeter to grow (population.asm
    # compute_road_side_mask); one boxed in by rails becomes woods instead.
    def roadside(x, y):
        per = [(x + d, y - 1) for d in range(3)] + [(x + d, y + 3) for d in range(3)] + \
              [(x - 1, y + d) for d in range(3)] + [(x + 3, y + d) for d in range(3)]
        return any(inb(px, py) and kind[py][px] in ('R', 'Rw', 'X') for (px, py) in per)

    for z in zones:
        for (x, y) in [p for p in zones[z] if not roadside(*p)]:
            zones[z].remove((x, y))
            for dy in range(3):
                for dx in range(3):
                    kind[y + dy][x + dx] = 'G'
                    val[y + dy][x + dx] = GROUND
            fill_trees(x, y, 3, 3)
            print('no road: zone', z, x, y, '-> woods')

    name, i, j = SEAPORT_AT
    gx, gy, _, _ = DISTRICTS[name]
    sx, sy = gx + P * (i + 1) + 1, gy + (ROW_H + 1) * j + 1
    place_struct(SEAPORT, 4, 4, sx, sy)
    structs.append('seaport')
    for yy in range(sy, sy + 4):                 # the port touches the sea
        for xx in range(sx + 4, W):
            if kind[yy][xx] == 'W':
                break
            kind[yy][xx] = 'W'

    # Forest on the countryside, never next to a line; a few trees on the beach.
    def near_line(x, y):
        return any(inb(x + dx, y + dy) and kind[y + dy][x + dx] in ('R', 'L', 'X', 'Rw', 'Lw')
                   for dx in (-1, 0, 1) for dy in (-1, 0, 1))

    for y in range(H):
        for x in range(W):
            if kind[y][x] != 'G' or near_line(x, y) or in_district(x, y):
                continue
            if noise(x, y) + rnd.random() * 0.8 > 1.1:
                kind[y][x] = 'T'
            elif x > COAST_X - 6 and rnd.random() < 0.3:
                kind[y][x] = 'T'

    # ---- networks: resolve road / rail / crossing values ------------------------------
    def is_road(x, y):
        return inb(x, y) and kind[y][x] in ('R', 'Rw', 'X')

    def is_rail(x, y):
        return inb(x, y) and kind[y][x] in ('L', 'Lw', 'X')

    def refine(raw):
        m = raw & 15
        if raw & (E | Wb) == (E | Wb):
            if raw & (NE | NW) == (NE | NW):
                m &= ~N
            if raw & (SE | SW) == (SE | SW):
                m &= ~S
        if raw & (N | S) == (N | S):
            if raw & (NE | SE) == (NE | SE):
                m &= ~E
            if raw & (NW | SW) == (NW | SW):
                m &= ~Wb
        return m

    NBR = ((-1, -1, NW), (0, -1, N), (1, -1, NE), (-1, 0, Wb), (1, 0, E),
           (-1, 1, SW), (0, 1, S), (1, 1, SE))

    def autotile(x, y, net, tab):
        m = refine(sum(bit for dx, dy, bit in NBR if net(x + dx, y + dy)))
        return {15: tab['x4'], N | Wb: tab['nw'], N | E: tab['ne'], S | Wb: tab['sw'],
                S | E: tab['se'], N | E | Wb: tab['tn'], S | E | Wb: tab['ts'],
                N | S | E: tab['te'], N | S | Wb: tab['tw']}.get(
                    m, tab['v'] if m & (N | S) else tab['h'])

    for y in range(H):
        for x in range(W):
            k = kind[y][x]
            if k == 'R':
                val[y][x] = autotile(x, y, is_road, ROAD)
            elif k == 'L':
                val[y][x] = autotile(x, y, is_rail, RAIL)
            elif k in ('Rw', 'Lw'):
                net, tab = (is_road, ROAD) if k == 'Rw' else (is_rail, RAIL)
                val[y][x] = tab['br_v'] if (net(x, y - 1) or net(x, y + 1)) else tab['br_h']
            elif k == 'X':
                rail_ew = kind[y][x - 1] in ('L', 'Lw') or kind[y][x + 1] in ('L', 'Lw')
                val[y][x] = RAIL['h_road'] if rail_ew else RAIL['v_road']

    # ---- power: flood from the plants, connect what is not reached ---------------------
    def is_node(v):
        return (PL_H <= v <= PL_POLE or v in (ROAD['h_power'], ROAD['v_power'],
                                               RAIL['h_power'], RAIL['v_power'], PBR_H, PBR_V)
                or ZONE0 <= v < ZONE0 + 27 or 198 <= v <= 233 or v in (POLICE, POLICE + 1)
                or FIRE <= v <= 254 or STADIUM <= v <= SEAPORT + 1 or COAL <= v <= NUKE + 1)

    def flood():
        pw = [[0] * W for _ in range(H)]
        st = []
        for (x, y, _) in plants:
            pw[y][x] = 1
            st.append((x, y))
        while st:
            x, y = st.pop()
            for dx, dy in ((0, -1), (0, 1), (1, 0), (-1, 0)):
                nx, ny = x + dx, y + dy
                if inb(nx, ny) and not pw[ny][nx] and is_node(val[ny][nx]):
                    pw[ny][nx] = 1
                    st.append((nx, ny))
        return pw

    def passable(x, y):
        return inb(x, y) and kind[y][x] in ('G', 'T')

    straight = {ROAD['h']: 'h', ROAD['v']: 'v', RAIL['h']: 'h', RAIL['v']: 'v'}
    lines = 0
    for _ in range(500):
        pw = flood()
        targets = {(x, y) for y in range(H) for x in range(W)
                   if is_node(val[y][x]) and not pw[y][x]}
        if not targets:
            break
        # BFS from every powered cell through ground / trees (new lines),
        # straight across a straight road / rail (a power crossing) and
        # straight across water (power bridges).
        prev = {}
        frontier = [(x, y) for y in range(H) for x in range(W) if pw[y][x]]
        for c in frontier:
            prev[c] = None
        hit = None
        while frontier and not hit:
            nxt = []
            for (x, y) in frontier:
                if hit:
                    break
                for dx, dy in ((0, -1), (0, 1), (1, 0), (-1, 0)):
                    nx, ny = x + dx, y + dy
                    if not inb(nx, ny):
                        continue
                    steps = [(nx, ny)]
                    v = val[ny][nx]
                    if kind[ny][nx] in ('R', 'L') and v in straight and \
                            ((straight[v] == 'v') == (dx != 0)):
                        steps.append((nx + dx, ny + dy))
                    elif kind[ny][nx] == 'W':
                        while inb(*steps[-1]) and kind[steps[-1][1]][steps[-1][0]] == 'W' \
                                and len(steps) < 12:
                            steps.append((steps[-1][0] + dx, steps[-1][1] + dy))
                    end = steps[-1]
                    if not inb(*end) or end in prev:
                        continue
                    if not (passable(*end) or end in targets):
                        continue
                    p = (x, y)
                    for c in steps:
                        prev[c] = p
                        p = c
                    if end in targets:
                        hit = end
                        break
                    nxt.append(end)
            frontier = nxt
        if not hit:
            raise SystemExit(f'power: cannot reach {sorted(targets)[0]}')
        c = prev[hit]
        while c is not None and not pw[c[1]][c[0]]:
            x, y = c
            px, py = prev[c]
            if kind[y][x] in ('G', 'T'):
                kind[y][x] = 'P'
                val[y][x] = PL_H
                lines += 1
            elif kind[y][x] in ('R', 'L'):
                tab = ROAD if kind[y][x] == 'R' else RAIL
                val[y][x] = tab['v_power'] if straight[val[y][x]] == 'v' else tab['h_power']
                kind[y][x] += 'p'
            elif kind[y][x] == 'W':
                kind[y][x] = 'Pb'
                val[y][x] = PBR_V if px == x else PBR_H
            c = prev[c]
    pw = flood()
    assert all(pw[y][x] for y in range(H) for x in range(W) if is_node(val[y][x]))

    # power-line orientation (powerlines.asm, without the pole demotion)
    def pconn(x, y, d):
        if not inb(x, y):
            return False
        v = val[y][x]
        if PL_H <= v <= PL_POLE:
            return True
        if v in (ROAD['h_power'], RAIL['h_power']):
            return d in ('n', 's')
        if v in (ROAD['v_power'], RAIL['v_power']):
            return d in ('w', 'e')
        return False

    DIRS = ((-1, -1, NW, 'd'), (0, -1, N, 'n'), (1, -1, NE, 'd'), (-1, 0, Wb, 'w'),
            (1, 0, E, 'e'), (-1, 1, SW, 'd'), (0, 1, S, 's'), (1, 1, SE, 'd'))
    for y in range(H):
        for x in range(W):
            if kind[y][x] != 'P':
                continue
            m = refine(sum(bit for dx, dy, bit, d in DIRS if pconn(x + dx, y + dy, d)))
            if m == 0:
                def st(x, y):
                    return inb(x, y) and is_node(val[y][x]) and not PL_H <= val[y][x] <= PL_POLE
                if st(x, y - 1) and st(x, y + 1):
                    m = N | S
            if m & (N | S) and m & (E | Wb):
                val[y][x] = PL_POLE
            elif m & (N | S):
                val[y][x] = PL_V
            else:
                val[y][x] = PL_H

    # ---- water shores and tree masks --------------------------------------------------
    def wet(x, y):
        return inb(x, y) and (kind[y][x] in ('W', 'Pb') or val[y][x] in BRIDGES)

    def treed(x, y):
        return inb(x, y) and kind[y][x] == 'T'

    for y in range(H):
        for x in range(W):
            if kind[y][x] == 'W':
                m = (N if wet(x, y - 1) else 0) | (S if wet(x, y + 1) else 0) | \
                    (E if wet(x + 1, y) else 0) | (Wb if wet(x - 1, y) else 0)
                val[y][x] = WATER if m == 15 else SHORE0 + m
            elif kind[y][x] == 'T':
                m = (N if treed(x, y - 1) else 0) | (S if treed(x, y + 1) else 0) | \
                    (E if treed(x + 1, y) else 0) | (Wb if treed(x - 1, y) else 0)
                val[y][x] = TREE0 + m

    # ---- registries -------------------------------------------------------------------
    nz = {k: len(v) for k, v in zones.items()}
    flat = [v for row in val for v in row]
    transport = sum(1 for v in flat if 8 <= v <= 22 or 155 <= v <= 171)
    parks = flat.count(PARK)
    cap = sum(NUKE_OUT if t else COAL_OUT for (_, _, t) in plants)
    print('zones', nz, 'police', len(police), 'fire', len(fire), 'plants', len(plants),
          f'(capacity {cap})', 'power lines', lines)
    est_in = (TAX_R * 1000 * nz['R'] + TAX_C * 900 * nz['C'] + TAX_I * 900 * nz['I']) // 100
    est_out = transport * 12 + parks * 300 + (len(police) + len(fire)) * 1200
    print(f'transport cells {transport}, parks {parks}: upkeep ${est_out}/year; '
          f'income when developed about ${est_in}/year')
    assert all(n <= ZMAX for n in nz.values()) and len(police) <= SMAX and len(fire) <= SMAX
    assert sum(nz.values()) <= cap, f'power capacity {cap} < {sum(nz.values())} zones'
    assert len(plants) <= PLANT_MAX

    def amounts(lst, lo, hi):
        return [rnd.randint(lo, hi) // 10 * 10 for _ in lst]

    rpop = amounts(zones['R'], 500, 800)
    cdev = amounts(zones['C'], 450, 750)
    idev = amounts(zones['I'], 550, 850)

    body = bytearray()
    body += START_FUNDS.to_bytes(4, 'little')
    body += bytes([START_MONTH]) + START_YEAR.to_bytes(2, 'little')
    body += bytes([len(plants)])
    for f in range(4):
        arr = [(p[0], p[1], p[2], 90 if p[2] else 45)[f] for p in plants]
        body += bytes(arr + [0] * (PLANT_MAX - len(arr)))
    body += bytes([2])                                  # sim_speed: fast

    def reg(lst, amt):
        n = len(lst)
        pad = [0] * (ZMAX - n)
        return bytes([n]) + bytes([p[0] for p in lst] + pad) + bytes([p[1] for p in lst] + pad) \
            + bytes([a & 255 for a in amt] + pad) + bytes([a >> 8 for a in amt] + pad) \
            + bytes([rnd.randrange(64) for _ in lst] + pad)

    body += reg(zones['R'], rpop) + reg(zones['C'], cdev) + reg(zones['I'], idev)
    for lst in (police, fire):
        pad = [0] * (SMAX - len(lst))
        body += bytes([len(lst)]) + bytes([p[0] for p in lst] + pad) \
            + bytes([p[1] for p in lst] + pad)
    body += bytes([TAX_R, TAX_C]) + bytes(24)
    assert len(body) == 2600 + 3 * 5 * (ZMAX - 128), len(body)

    header = bytearray(b'MEGASIM\0') + bytes([SAVE_VERSION, TAX_I, 100, 100, 100, 1, 0, 0])
    mp = bytes(flat)
    ovr = open(os.path.join(ROOT, 'target', 'ovr-sim'), 'rb').read()[2:]
    state = ovr[SIM_STATE_ADDR - OVR_ADDR:SIM_STATE_ADDR - OVR_ADDR + SIM_STATE_LEN]
    state = state.ljust(SIM_STATE_LEN, b'\0')
    pop = sum(rpop)
    trailer = bytes(SCN_STATE_BYTES) + bytes(HIST_BYTES) + \
        bytes([pop & 255, (pop >> 8) & 255, pop >> 16, 0xFF, 0xFF, 0, 0]) + state
    data = bytes(header) + bytes(body) + mp + trailer
    assert len(data) == 52426, len(data)
    open(out, 'wb').write(data)
    print(f'{out}: {len(data)} bytes, seed population {pop}')
    if preview:
        write_preview(val, preview)


def airport_layout():
    src = open(os.path.join(ROOT, 'src', 'assets', 'airport.asm')).read()
    part = src.split('airport_layout:')[1].split('airport_chars:')[0]
    out = []
    for line in part.splitlines():
        line = line.strip()
        if line.startswith('.byte'):
            out += [int(t) for t in line[5:].split(',')]
    assert len(out) == 256
    return out


def write_preview(val, path):
    from PIL import Image
    img = Image.new('RGB', (W, H))
    px = img.load()
    for y in range(H):
        for x in range(W):
            v = val[y][x]
            if v == 0 or 111 <= v <= 125:
                c = (40, 80, 200)
            elif v == 1:
                c = (150, 130, 80)
            elif 95 <= v <= 110:
                c = (30, 120, 40)
            elif 8 <= v <= 22:
                c = (60, 60, 60)
            elif 155 <= v <= 171:
                c = (120, 70, 40)
            elif 24 <= v <= 26 or v in (153, 154):
                c = (250, 250, 0)
            elif 126 <= v <= 134 or 198 <= v <= 215:
                c = (60, 200, 60)
            elif 135 <= v <= 143 or 225 <= v <= 233:
                c = (80, 120, 255)
            elif 144 <= v <= 152 or 216 <= v <= 224:
                c = (230, 200, 40)
            elif v in (173, 174):
                c = (100, 220, 100)
            elif v >= 243:
                c = (200, 200, 200)
            else:
                c = (255, 0, 255)
            px[x, y] = c
    img.resize((W * 4, H * 4), Image.NEAREST).save(path)


if __name__ == '__main__':
    main()
