#!/usr/bin/env python3
"""Convert a MEGA-SimCity save from format 1 to format 2, in place.

Format 2 (SAVE_VERSION = 2, ovr-disk.asm header comment) is format 1 with
the residential, commercial and industrial registries grown from 128 to 255
slots each (ZONE_POP_MAX_COUNT): every one of their five arrays is padded
with zeros from 128 to 255 entries. Everything else is copied unchanged.

    python tools/save_v1_to_v2.py src/assets/cities/metropolis.sim src/assets/scenarios/*.sav
"""
import sys

MAGIC = b"MEGASIM\0"
VERSION_OFS = 8
OLD_N, NEW_N = 128, 255
PLANT_MAX = 32
# header, funds, clock, plant registry (count + 4 arrays), sim_speed
REG_START = 16 + 4 + 3 + (1 + 4 * PLANT_MAX) + 1
KINDS = 3            # residential, commercial, industrial
ARRAYS = 5           # org_x, org_y, value lo, value hi, rand


def convert(data: bytes) -> bytes:
    if data[:8] != MAGIC:
        raise ValueError("not a MEGA-SimCity save")
    if data[VERSION_OFS] == 2:
        raise ValueError("already format 2")
    if data[VERSION_OFS] != 1:
        raise ValueError(f"format {data[VERSION_OFS]}, expected 1")
    out = bytearray(data[:REG_START])
    out[VERSION_OFS] = 2
    p = REG_START
    for _ in range(KINDS):
        count = data[p]
        if count > OLD_N:
            raise ValueError("registry count above 128 in a format-1 file")
        out.append(count)
        p += 1
        for _ in range(ARRAYS):
            out += data[p:p + OLD_N] + bytes(NEW_N - OLD_N)
            p += OLD_N
    out += data[p:]
    return bytes(out)


def main(paths):
    for path in paths:
        with open(path, "rb") as f:
            data = f.read()
        new = convert(data)
        with open(path, "wb") as f:
            f.write(new)
        print(f"{path}: {len(data)} -> {len(new)} bytes")


if __name__ == "__main__":
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    main(sys.argv[1:])
