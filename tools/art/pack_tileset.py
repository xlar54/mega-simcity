"""Build MEGA-CITY's TILESET disk file (MCTS format, docs/TILESET_FORMAT.md).

Run by build.bat after the art sources are assembled into target/art/:
    tileset_chars.prg + .lbl   src/assets/tileset.asm (char-indexed)
    bldgart.prg + .lbl         src/assets/buildings.asm
    zonevar.prg                src/assets/zonevar.asm
    airport_full.prg           src/assets/airport.asm (cursor, layout, chars)
    palette.prg                src/assets/palette.asm

Writes:
    target/tileset             the MCTS file: palette + every map tile
    target/airport             the airport's cursor sprite + layout ($300 bytes)
    src/shared/tileset_place.asm
                               where the loader puts each tile (tset_runs)

The game finds tiles by ID. TILE IDS MUST NEVER CHANGE: a tileset saved by
TILE-EDIT carries them, and the loader looks each one up. Add new tiles with
new IDs.

Most tiles are plain rectangles copied whole to their characters. The seaport
and the airport are pictures whose repeated cells share one character in the
game; the file holds the whole picture and the loader takes each shared
character from the first cell that uses it.
"""

import os
import re
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from mcts import Tile, Tileset, swap  # noqa: E402

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), '..', '..'))
ART = os.path.join(ROOT, 'target', 'art')

TERRAIN, TRANSPORT, ZONES, BUILDINGS, EFFECTS = 1, 2, 3, 4, 5


def prg(name):
    return open(os.path.join(ART, name), 'rb').read()[2:]


def labels(name):
    out = {}
    for line in open(os.path.join(ART, name)):
        m = re.match(r'\s*(\w+)\s*=\s*(\$[0-9a-fA-F]+|-?\d+)\s*$', line)
        if m:
            v = m.group(2)
            out[m.group(1).upper()] = int(v[1:], 16) if v[0] == '$' else int(v)
    return out


def chars_at(blob, first, n):
    return [blob[(first + k) * 64:(first + k + 1) * 64] for k in range(n)]


class Packer:
    def __init__(self):
        self.tiles = []
        self.runs = []                      # (id, cell, count, w, h, dest asm expression)

    def rect(self, tid, name, cat, w, h, chars, dest):
        """A tile copied whole: its characters go to dest, dest + 64, ..."""
        self.tiles.append(Tile(tid, name, w, h, chars, cat))
        self.runs.append((tid, 0, w * h, w, h, dest))

    def gather(self, tid, name, cat, w, h, pool, layout, dest):
        """A picture of shared characters: cell i shows pool[layout[i]]. The
        file holds every cell; the loader copies pool character k from the
        first cell that shows it, to dest + k*64."""
        cells = [pool[k] for k in layout]
        self.tiles.append(Tile(tid, name, w, h, cells, cat))
        first = []
        for k in range(len(pool)):
            if k not in layout:
                raise SystemExit(f'{name}: shared character {k} is not in the picture')
            first.append(layout.index(k))
        k = 0
        while k < len(pool):
            n = 1
            while k + n < len(pool) and first[k + n] == first[k] + n and n < 255:
                n += 1
            self.runs.append((tid, first[k], n, w, h, f'{dest} + {k} * 64'))
            k += n


def zonevar_items():
    """Items of src/assets/zonevar.asm in file order: (tier, name, cells)."""
    items = []
    for line in open(os.path.join(ROOT, 'src/assets/zonevar.asm')):
        m = re.match(r'\s*; (apt|ind|com|house lot) (\w+) cell 0\s*$', line)
        if m:
            tier = 'lot' if m.group(1) == 'house lot' else m.group(1)
            items.append((tier, m.group(2), 1 if tier == 'lot' else 9))
    return items


def tier_names():
    """The four 3x3 pictures written into tileset.asm by gen_zonevar.py."""
    t = open(os.path.join(ROOT, 'src/assets/tileset.asm')).read()
    out = {}
    for lbl in ('tileset_residential_houses', 'tileset_apartments',
                'tileset_industrial_heavy', 'tileset_commercial_heavy'):
        m = re.search(r'>>> gen_zones: ' + lbl + r' = (\w+) picture "(\w+)"', t)
        out[lbl] = (m.group(1), m.group(2)) if m else ('zone', lbl)
    return out


# Tile names set by hand (in TILE-EDIT) instead of made from the variant name.
NAMES = {'com supermarket': 'COM-OFFICE'}


def short(s):
    if s in NAMES:
        return NAMES[s]
    return s.upper().replace('_', ' ')[:10]


def seaport_layout():
    vals = []
    for line in open(os.path.join(ROOT, 'src/assets/seaport_layout.asm')):
        m = re.match(r'\s*\.byte\s+(.*)$', line)
        if m:
            vals += [int(v) for v in m.group(1).split(',')]
    return vals


def main():
    L = labels('tileset_chars.lbl')
    ts_blob = prg('tileset_chars.prg')
    p = Packer()

    def chars(base, n, off=0):
        return chars_at(ts_blob, L[base] + off, n)

    def dest(base, off=0):
        return f'CHAR_DATA + ({base} + {off}) * 64'

    # ---- tileset.asm (char-indexed; the characters stay where they are) ----
    p.rect(1, 'WATER', TERRAIN, 2, 2, chars_at(ts_blob, 0, 4), 'CHAR_DATA + 0 * 64')
    p.rect(2, 'GROUND', TERRAIN, 2, 2, chars_at(ts_blob, 4, 4), 'CHAR_DATA + 4 * 64')
    roads = ['ROAD H', 'ROAD V', 'ROAD X', 'ROAD NW', 'ROAD NE', 'ROAD SW', 'ROAD SE',
             'ROAD T N', 'ROAD T S', 'ROAD T E', 'ROAD T W', 'ROAD H PWR', 'ROAD V PWR',
             'BRIDGE H', 'BRIDGE V']
    for k, n in enumerate(roads):
        p.rect(10 + k, n, TRANSPORT, 1, 1, chars_at(ts_blob, 8 + k, 1), f'CHAR_DATA + {8 + k} * 64')
    for k, n in enumerate(['POWER H', 'POWER V', 'POWER POLE']):
        p.rect(30 + k, n, TRANSPORT, 1, 1, chars_at(ts_blob, 24 + k, 1), f'CHAR_DATA + {24 + k} * 64')
    for k, n in enumerate(['RES ZONE', 'COM ZONE', 'IND ZONE']):
        p.rect(40 + k, n, ZONES, 3, 3, chars('ZONE_GEN_BASE', 9, k * 9), dest('ZONE_GEN_BASE', k * 9))
    p.rect(50, 'COAL PLANT', BUILDINGS, 3, 4, chars('COALPP_CHAR_BASE', 12), dest('COALPP_CHAR_BASE'))
    p.rect(51, 'NUKE PLANT', BUILDINGS, 3, 4, chars('NUCLEARPP_CHAR_BASE', 12), dest('NUCLEARPP_CHAR_BASE'))
    for k in range(16):
        p.rect(60 + k, f'TREE {k}', TERRAIN, 1, 1, chars('TREE_CHAR_BASE', 1, k), dest('TREE_CHAR_BASE', k))
    for k in range(15):
        p.rect(80 + k, f'SHORE {k}', TERRAIN, 1, 1, chars('WATER_SHORE_CHAR_BASE', 1, k),
               dest('WATER_SHORE_CHAR_BASE', k))
    for k, n in enumerate(['PWR BRG H', 'PWR BRG V']):
        p.rect(100 + k, n, TRANSPORT, 1, 1, chars('POWER_BRIDGE_CHAR_BASE', 1, k), dest('POWER_BRIDGE_CHAR_BASE', k))
    rails = ['RAIL H', 'RAIL V', 'RAIL X', 'RAIL NW', 'RAIL NE', 'RAIL SW', 'RAIL SE',
             'RAIL T N', 'RAIL T S', 'RAIL T E', 'RAIL T W', 'RAIL H PWR', 'RAIL V PWR',
             'RAIL BRG H', 'RAIL BRG V', 'RAIL H RD', 'RAIL V RD']
    for k, n in enumerate(rails):
        p.rect(110 + k, n, TRANSPORT, 1, 1, chars('RAIL_CHAR_BASE', 1, k), dest('RAIL_CHAR_BASE', k))
    p.rect(130, 'DEBRIS', EFFECTS, 1, 1, chars('DEBRIS_CHAR_BASE', 1), dest('DEBRIS_CHAR_BASE'))
    p.rect(131, 'PARK', BUILDINGS, 4, 4, chars('PARK_CHAR_BASE', 16), dest('PARK_CHAR_BASE'))
    p.rect(132, 'POLICE', BUILDINGS, 3, 3, chars('POLICE_CHAR_BASE', 9), dest('POLICE_CHAR_BASE'))
    p.rect(133, 'FIRE STN', BUILDINGS, 3, 3, chars('FIRESTATION_CHAR_BASE', 9), dest('FIRESTATION_CHAR_BASE'))
    tn = tier_names()
    for k, (lbl, base) in enumerate((('tileset_residential_houses', 'RES_HOUSE_CHAR_BASE'),
                                     ('tileset_apartments', 'APT_CHAR_BASE'),
                                     ('tileset_industrial_heavy', 'IND_HEAVY_CHAR_BASE'),
                                     ('tileset_commercial_heavy', 'COM_HEAVY_CHAR_BASE'))):
        tier, name = tn[lbl]
        p.rect(140 + k, short(f'{tier} {name}'), ZONES, 3, 3, chars(base, 9), dest(base))
    for k in range(8):
        n = f'TRAFFIC {"HV"[k // 4]}{k % 4}'
        p.rect(150 + k, n, EFFECTS, 1, 1, chars('TRAFFIC_ROAD_H_BASE', 1, k), dest('TRAFFIC_ROAD_H_BASE', k))

    # ---- buildings.asm: stadium, seaport (shared chars), disasters, eval icon ----
    B = labels('bldgart.lbl')
    bl = prg('bldgart.prg')

    def bchars(lbl, n, off=0):
        return chars_at(bl, B[lbl] // 64 + off, n)

    p.rect(160, 'STADIUM', BUILDINGS, 4, 4, bchars('BLDG_STADIUM', 16), 'CHAR_DATA + STADIUM_CHAR_BASE * 64')
    lay = seaport_layout()
    pool = bchars('BLDG_SEAPORT', max(lay) + 1)
    p.gather(161, 'SEAPORT', BUILDINGS, 8, 8, pool, lay, 'CHAR_DATA + SEAPORT_CHAR_BASE * 64')
    for k, n in enumerate(['FIRE A', 'FIRE B', 'FLOOD', 'TORNADO', 'MONSTER', 'RADIATION']):
        p.rect(170 + k, n, EFFECTS, 1, 1, bchars('BLDG_DISASTER', 1, k), f'CHAR_DATA + (DISASTER_ART_BASE + {k}) * 64')
    p.rect(180, 'EVAL ICON', 0, 2, 2, bchars('BLDG_EVALICON', 4), 'CHAR_DATA + EVAL_ICON_CHAR_BASE * 64')

    # ---- airport.asm: 16x16 picture of shared chars ----
    ap = prg('airport_full.prg')
    ap_layout = list(ap[0x200:0x300])
    ap_pool = chars_at(ap[0x300:], 0, (len(ap) - 0x300) // 64)
    p.gather(190, 'AIRPORT', BUILDINGS, 16, 16, ap_pool, ap_layout, 'AIRPORT_ASSET_ADDR + $300')
    with open(os.path.join(ROOT, 'target', 'airport'), 'wb') as f:
        f.write(b'\0\0' + ap[:0x300])

    # ---- zonevar.asm: building variants, kept in Attic for the loader ----
    zv = prg('zonevar.prg')
    off = 0
    for k, (tier, name, n) in enumerate(zonevar_items()):
        w = 1 if n == 1 else 3
        p.rect(200 + k, short(f'{tier} {name}'), ZONES, w, w, chars_at(zv, off, n),
               f'ATTIC_ZONEVAR_PHYS + {off} * 64')
        off += n
    if off * 64 != len(zv):
        raise SystemExit(f'zonevar: {off} chars in the comments, {len(zv) // 64} in the asset')

    # ---- palette ----
    pb = prg('palette.prg')
    palette = [(swap(pb[i]), swap(pb[256 + i]), swap(pb[512 + i])) for i in range(256)]

    ts = Tileset('MEGA-CITY', palette, p.tiles)
    size = ts.save(os.path.join(ROOT, 'target', 'tileset'))

    out = ['; GENERATED by tools/art/pack_tileset.py -- do not edit.',
           '; Where the loader (assets.asm tset_place) puts each tile of the TILESET',
           '; file: tile ID, first cell, cells, the tile\'s expected width and height,',
           '; then the destination of the first cell (a 28-bit address).',
           f'TSET_ID_LIMIT           = {max(t.id for t in p.tiles) + 1}',
           f'TSET_RUN_COUNT          = {len(p.runs)}',
           'tset_runs:']
    for tid, cell, n, w, h, d in p.runs:
        out.append(f'        .word {tid}, {cell}')
        out.append(f'        .byte {n}, {w}, {h}')
        out.append(f'        .dword {d}')
    out.append('tset_runs_end:')
    out.append('        .cerror tset_runs_end - tset_runs != TSET_RUN_COUNT * 11, "tset_runs: 11 bytes a run"')
    path = os.path.join(ROOT, 'src', 'shared', 'tileset_place.asm')
    text = '\n'.join(out) + '\n'
    if not os.path.exists(path) or open(path).read() != text:
        open(path, 'w', newline='\n').write(text)
    nch = sum(t.w * t.h for t in p.tiles)
    print(f'tileset: {len(p.tiles)} tiles, {nch} chars, {size} bytes; {len(p.runs)} placement runs')


if __name__ == '__main__':
    main()
