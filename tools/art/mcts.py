"""MCTS tileset files: read, write, describe. Game-independent.

The format is documented in docs/TILESET_FORMAT.md. In short: a 64-byte
header, a 16-byte entry per tile, the palette (all reds, all greens, all
blues, nibble-swapped), then every tile's 64-byte full-colour characters back
to back. On disk it is a PRG, so a 2-byte $00 $00 load address comes first.

Library use:
    from mcts import Tile, Tileset
    ts = Tileset('MY GAME', palette=[(r, g, b), ...])   # 0..255 display values
    ts.tiles.append(Tile(1, 'GRASS', 1, 1, [bytes(64)], category=1))
    ts.save('target/tileset')
    ts = Tileset.load('target/tileset')

Command line:
    python mcts.py info FILE            header and tile list
    python mcts.py png FILE OUT.png     every tile drawn on a sheet
"""

import struct
import sys

MAGIC = b'MCTS'
VERSION = 1
HEADER_LEN = 64
ENTRY_LEN = 16
FMT_FCM = 0                 # 256-colour characters, 64 bytes each
CHAR_BYTES = 64
NAME_LEN = 12
TILE_NAME_LEN = 10
MAX_BODY = 65534            # one KERNAL load into a 64 KB bank


def petscii_name(s, n):
    """Upper-case PETSCII, padded with spaces. Letters, digits and the
    printable ASCII punctuation are the same bytes in PETSCII upper case."""
    s = s.upper()
    if len(s) > n:
        raise ValueError(f'name {s!r} is longer than {n} characters')
    for ch in s:
        if not (0x20 <= ord(ch) <= 0x5F):
            raise ValueError(f'name {s!r}: {ch!r} is not printable PETSCII')
    return s.encode('ascii').ljust(n, b' ')


def swap(v):
    """Display value <-> VIC-IV palette byte (the two nibbles swapped)."""
    return ((v & 0x0F) << 4) | (v >> 4)


class Tile:
    def __init__(self, tid, name, w, h, chars, category=0, flags=0):
        self.id, self.name, self.w, self.h = tid, name, w, h
        self.chars = [bytes(c) for c in chars]
        self.category, self.flags = category, flags

    def check(self):
        if not 1 <= self.id <= 0xFFFF:
            raise ValueError(f'tile {self.name}: id {self.id} out of range 1..65535')
        if not (1 <= self.w <= 255 and 1 <= self.h <= 255):
            raise ValueError(f'tile {self.name}: size {self.w}x{self.h} out of range')
        if len(self.chars) != self.w * self.h:
            raise ValueError(f'tile {self.name}: {len(self.chars)} characters for {self.w}x{self.h}')
        for c in self.chars:
            if len(c) != CHAR_BYTES:
                raise ValueError(f'tile {self.name}: a character is not {CHAR_BYTES} bytes')


class Tileset:
    def __init__(self, name, palette=None, tiles=None):
        self.name = name
        self.palette = list(palette or [])          # [(r, g, b)] display values 0..255
        self.tiles = list(tiles or [])

    # ---- writing ----
    def to_bytes(self):
        ncol = len(self.palette)
        if not 1 <= ncol <= 256:
            raise ValueError(f'{ncol} palette colours (1..256)')
        ids = set()
        for t in self.tiles:
            t.check()
            if t.id in ids:
                raise ValueError(f'tile id {t.id} is used twice')
            ids.add(t.id)
        if len(self.tiles) > 0xFFFF:
            raise ValueError('too many tiles')
        hdr = (MAGIC + bytes([VERSION]) + struct.pack('<H', HEADER_LEN) + bytes([FMT_FCM])
               + petscii_name(self.name, NAME_LEN) + bytes([ncol & 0xFF])
               + struct.pack('<H', len(self.tiles)))
        hdr = hdr.ljust(HEADER_LEN, b'\0')
        table = b''.join(struct.pack('<HBBBB', t.id, t.w, t.h, t.flags, t.category)
                         + petscii_name(t.name, TILE_NAME_LEN) for t in self.tiles)
        pal = bytes(swap(c[0]) for c in self.palette) + bytes(swap(c[1]) for c in self.palette) \
            + bytes(swap(c[2]) for c in self.palette)
        chars = b''.join(c for t in self.tiles for c in t.chars)
        body = hdr + table + pal + chars
        if len(body) > MAX_BODY:
            raise ValueError(f'tileset is {len(body)} bytes; the limit is {MAX_BODY}')
        return body

    def save(self, path):
        body = self.to_bytes()
        with open(path, 'wb') as f:
            f.write(b'\0\0' + body)
        return len(body)

    # ---- reading ----
    @classmethod
    def from_bytes(cls, body):
        if body[:4] != MAGIC:
            raise ValueError('not an MCTS tileset (no MCTS id)')
        ver = body[4]
        if ver > VERSION:
            raise ValueError(f'version {ver} is newer than this reader ({VERSION})')
        hlen = struct.unpack_from('<H', body, 5)[0]
        if body[7] != FMT_FCM:
            raise ValueError(f'character format {body[7]} is not supported')
        name = body[8:8 + NAME_LEN].decode('ascii', 'replace').rstrip()
        ncol = body[20] or 256
        ntiles = struct.unpack_from('<H', body, 21)[0]
        p = hlen
        entries = []
        for _ in range(ntiles):
            tid, w, h, flags, cat = struct.unpack_from('<HBBBB', body, p)
            tname = body[p + 6:p + ENTRY_LEN].decode('ascii', 'replace').rstrip()
            entries.append((tid, w, h, flags, cat, tname))
            p += ENTRY_LEN
        r, g, b = body[p:p + ncol], body[p + ncol:p + 2 * ncol], body[p + 2 * ncol:p + 3 * ncol]
        palette = [(swap(r[i]), swap(g[i]), swap(b[i])) for i in range(ncol)]
        p += 3 * ncol
        tiles = []
        for tid, w, h, flags, cat, tname in entries:
            n = w * h
            chars = [body[p + k * CHAR_BYTES:p + (k + 1) * CHAR_BYTES] for k in range(n)]
            p += n * CHAR_BYTES
            tiles.append(Tile(tid, tname, w, h, chars, cat, flags))
        if p != len(body):
            raise ValueError(f'character data is {len(body) - (p - sum(t.w * t.h for t in tiles) * CHAR_BYTES)} '
                             f'bytes; the tile table needs {sum(t.w * t.h for t in tiles) * CHAR_BYTES}')
        return cls(name, palette, tiles)

    @classmethod
    def load(cls, path):
        data = open(path, 'rb').read()
        return cls.from_bytes(data[2:])           # skip the PRG load address

    def tile(self, tid):
        for t in self.tiles:
            if t.id == tid:
                return t
        raise KeyError(tid)


def sheet(ts, cols=16):
    """Every tile drawn at 1:1 on a grey sheet, in table order (PIL image)."""
    from PIL import Image
    pal = ts.palette + [(0, 0, 0)] * (256 - len(ts.palette))
    pad, x, y, rowh, maxw = 4, 4, 4, 0, cols * 8 * 4
    places = []
    for t in ts.tiles:
        w, h = t.w * 8, t.h * 8
        if x + w > maxw and x > pad:
            x, y = pad, y + rowh + pad
            rowh = 0
        places.append((t, x, y))
        x += w + pad
        rowh = max(rowh, h)
    im = Image.new('RGB', (maxw + pad, y + rowh + pad), (60, 60, 60))
    px = im.load()
    for t, ox, oy in places:
        for k, c in enumerate(t.chars):
            cx, cy = ox + (k % t.w) * 8, oy + (k // t.w) * 8
            for i, v in enumerate(c):
                px[cx + i % 8, cy + i // 8] = pal[v]
    return im


def main(argv):
    if len(argv) >= 2 and argv[0] == 'info':
        ts = Tileset.load(argv[1])
        nch = sum(t.w * t.h for t in ts.tiles)
        print(f'{argv[1]}: "{ts.name}", {len(ts.palette)} colours, {len(ts.tiles)} tiles, {nch} characters')
        for t in ts.tiles:
            print(f'  {t.id:5d}  {t.name:10s}  {t.w:3d}x{t.h:<3d}  cat {t.category}  flags {t.flags}')
    elif len(argv) >= 3 and argv[0] == 'png':
        sheet(Tileset.load(argv[1])).save(argv[2])
    else:
        print(__doc__)
        return 1
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
