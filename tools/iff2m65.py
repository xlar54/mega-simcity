#!/usr/bin/env python3
"""IFF ILBM (640x200, up to 16 colours) -> MEGA65 boot splash disk asset.

usage: tools/iff2m65.py <in.iff> <out-prg> [--preview out.png]

Input: a standard Amiga IFF ILBM picture, 640x200, 1..4 bitplanes (2..16
colours), uncompressed or ByteRun1, with a CMAP. A mask plane (masking 1) is
skipped; HAM / EHB / 24-bit pictures are refused. Draw it in any paint program
(Deluxe Paint, Personal Paint, GrafX2, ...): pixels are twice as tall as wide,
as on an Amiga hi-res screen.

Output (the loader's "splash" asset, see src/splash.asm): a PRG whose 2-byte
header is $0000 (the loader LOADs it to a fixed address and ignores it), then

  +0       64000 bytes  1000 nybble-colour (NCM) chars, 40 columns x 25 rows
                        in row order: each char is 16x8 pixels, 8 bytes a row,
                        low nybble = left pixel; the nybble is the colour index
  +64000   48 bytes     palette: 16 red, 16 green, 16 blue, as MEGA65 palette
                        register values (nybbles swapped)

The loader shows it in H640 with 16-bit NCM chars: colour n is palette entry
SPLASH_PAL_BASE + n (index 0 through the background register).
"""
import struct, sys

W, H = 640, 200
COLS, ROWS = W // 16, H // 8


class IffError(Exception):
    pass


# ---------------------------------------------------------------------------
# reading
# ---------------------------------------------------------------------------

def _unpack_byterun1(data, pos, n):
    out = bytearray()
    while len(out) < n:
        if pos >= len(data):
            raise IffError('BODY ends inside a compressed row')
        c = data[pos]; pos += 1
        if c < 128:
            out += data[pos:pos + c + 1]; pos += c + 1
        elif c > 128:
            out += bytes([data[pos]]) * (257 - c); pos += 1
        # 128 = no-op
    if len(out) != n:
        raise IffError('ByteRun1 run crosses a row boundary')
    return bytes(out), pos


def read_ilbm(path):
    """Returns (width, height, rows of colour indices, palette [(r,g,b)])."""
    with open(path, 'rb') as f:
        data = f.read()
    if len(data) < 12 or data[0:4] != b'FORM' or data[8:12] != b'ILBM':
        raise IffError('not an IFF ILBM file (expected FORM....ILBM)')
    end = min(len(data), 8 + struct.unpack('>I', data[4:8])[0])
    pos = 12
    bmhd = cmap = body = None
    camg = 0
    while pos + 8 <= end:
        cid = data[pos:pos + 4]
        size = struct.unpack('>I', data[pos + 4:pos + 8])[0]
        chunk = data[pos + 8:pos + 8 + size]
        if cid == b'BMHD':
            bmhd = chunk
        elif cid == b'CMAP':
            cmap = chunk
        elif cid == b'CAMG':
            camg = struct.unpack('>I', chunk[:4])[0]
        elif cid == b'BODY':
            body = chunk
        pos += 8 + size + (size & 1)
    if bmhd is None or body is None:
        raise IffError('missing BMHD or BODY chunk')
    w, h, _x, _y, planes, masking, comp, _pad, _tc, _xa, _ya, _pw, _ph = struct.unpack('>HHhhBBBBHBBhh', bmhd[:20])
    if camg & 0x0800:
        raise IffError('HAM pictures are not supported; save as 16 colours')
    if camg & 0x0080:
        raise IffError('Extra-Half-Brite pictures are not supported; save as 16 colours')
    if planes == 24 or planes > 8:
        raise IffError('%d-bit pictures are not supported; save as 16 colours' % planes)
    if comp not in (0, 1):
        raise IffError('unknown BODY compression %d' % comp)
    if cmap is None:
        raise IffError('missing CMAP (palette) chunk')
    pal = [tuple(cmap[i:i + 3]) for i in range(0, len(cmap) - 2, 3)]
    rowbytes = ((w + 15) // 16) * 2
    nplanes = planes + (1 if masking == 1 else 0)
    rows = []
    p = 0
    for y in range(h):
        planebuf = []
        for pl in range(nplanes):
            if comp == 1:
                row, p = _unpack_byterun1(body, p, rowbytes)
            else:
                row = body[p:p + rowbytes]; p += rowbytes
                if len(row) != rowbytes:
                    raise IffError('BODY too short')
            planebuf.append(row)
        line = []
        for x in range(w):
            byte, bit = x >> 3, 7 - (x & 7)
            v = 0
            for pl in range(planes):
                v |= ((planebuf[pl][byte] >> bit) & 1) << pl
            line.append(v)
        rows.append(line)
    return w, h, planes, rows, pal


# ---------------------------------------------------------------------------
# writing (used by tools/art/gen_splash.py)
# ---------------------------------------------------------------------------

def _pack_byterun1(row):
    out = bytearray()
    i, n = 0, len(row)
    while i < n:
        # run of identical bytes?
        j = i + 1
        while j < n and j - i < 128 and row[j] == row[i]:
            j += 1
        if j - i >= 3:
            out += bytes([257 - (j - i), row[i]])
            i = j
            continue
        # literal: up to the next run of 3
        j = i
        while j < n and j - i < 128:
            if j + 2 < n and row[j] == row[j + 1] == row[j + 2]:
                break
            j += 1
        out += bytes([j - i - 1]) + bytes(row[i:j])
        i = j
    return bytes(out)


def write_ilbm(path, w, h, rows, palette, planes=4):
    """rows: h lists of w colour indices (< 2**planes). Hi-res, ByteRun1."""
    rowbytes = ((w + 15) // 16) * 2
    body = bytearray()
    for line in rows:
        for pl in range(planes):
            row = bytearray(rowbytes)
            for x, v in enumerate(line):
                if (v >> pl) & 1:
                    row[x >> 3] |= 0x80 >> (x & 7)
            body += _pack_byterun1(row)
    # x/y aspect 5:11 = hi-res non-interlaced (pixels about twice as tall as wide)
    bmhd = struct.pack('>HHhhBBBBHBBhh', w, h, 0, 0, planes, 0, 1, 0, 0, 5, 11, w, h)
    cmap = b''.join(bytes(c) for c in palette[:1 << planes])
    camg = struct.pack('>I', 0x8000)                  # HIRES

    def chunk(cid, payload):
        return cid + struct.pack('>I', len(payload)) + payload + (b'\0' if len(payload) & 1 else b'')

    form = b'ILBM' + chunk(b'BMHD', bmhd) + chunk(b'CMAP', cmap) + chunk(b'CAMG', camg) + chunk(b'BODY', bytes(body))
    with open(path, 'wb') as f:
        f.write(b'FORM' + struct.pack('>I', len(form)) + form)


# ---------------------------------------------------------------------------
# MEGA65 conversion
# ---------------------------------------------------------------------------

def m65_byte(v):
    """8-bit colour component -> MEGA65 palette register value (nybbles swapped)."""
    return ((v & 0x0F) << 4) | (v >> 4)


def convert(rows, pal):
    chars = bytearray()
    for cr in range(ROWS):
        for cc in range(COLS):
            for py in range(8):
                line = rows[cr * 8 + py]
                for bx in range(8):
                    lo = line[cc * 16 + bx * 2]
                    hi = line[cc * 16 + bx * 2 + 1]
                    chars.append(lo | (hi << 4))
    pal = list(pal[:16]) + [(0, 0, 0)] * (16 - min(16, len(pal)))
    palbytes = bytes(m65_byte(c[0]) for c in pal) + bytes(m65_byte(c[1]) for c in pal) + bytes(m65_byte(c[2]) for c in pal)
    return bytes(chars) + palbytes


def main(argv):
    if len(argv) < 2:
        raise SystemExit(__doc__)
    src, dst = argv[0], argv[1]
    preview = argv[argv.index('--preview') + 1] if '--preview' in argv else None
    try:
        w, h, planes, rows, pal = read_ilbm(src)
    except (IffError, OSError, struct.error) as e:
        raise SystemExit('iff2m65: %s: %s' % (src, e))
    if (w, h) != (W, H):
        raise SystemExit('iff2m65: %s is %dx%d; the splash must be exactly 640x200 '
                         '(hi-res, non-interlaced)' % (src, w, h))
    if planes > 4:
        raise SystemExit('iff2m65: %s has %d bitplanes (%d colours); the splash allows at most 4 '
                         '(16 colours) -- reduce the colours in your paint program' % (src, planes, 1 << planes))
    used = max(max(r) for r in rows)
    if used >= len(pal):
        raise SystemExit('iff2m65: %s uses colour %d but its CMAP has only %d entries' % (src, used, len(pal)))
    data = convert(rows, pal)
    assert len(data) == COLS * ROWS * 64 + 48
    with open(dst, 'wb') as f:
        f.write(b'\x00\x00' + data)
    print('iff2m65: %s -> %s (%d bytes, %d planes)' % (src, dst, len(data) + 2, planes))
    if preview:
        from PIL import Image
        img = Image.new('RGB', (W, H * 2))
        px = img.load()
        for y in range(H):
            for x in range(W):
                c = pal[rows[y][x]]
                px[x, y * 2] = c
                px[x, y * 2 + 1] = c
        img.save(preview)


if __name__ == '__main__':
    main(sys.argv[1:])
