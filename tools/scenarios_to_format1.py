"""One-off: convert the scenario cities (src/assets/scenarios/scn-*.sav, written
by the stage-5 build as save version 8) to save format 1.

Format 1 (see src/overlays/ovr-disk.asm) differs from v8 in three ways:
  * header byte 8 (version) = 1;
  * building cells use the building layer (src/platform.asm BUILDING LAYER):
    each of the seven fixed-footprint buildings is origin / body instead of
    one value per footprint position;
  * a second trailer follows the graph history: eval_pop_year (3, the
    population, as a v8 load set it), eval_score_last ($FFFF = none yet),
    disaster_active, disaster_pending (0), then SIM_STATE_LEN bytes of
    ovr-sim state, taken from the freshly built ovr-sim overlay (= the state
    a v8 load reset ovr-sim to).

usage: python tools/scenarios_to_format1.py   (after build.bat; rewrites the
       files in place, refusing any file that is not version 8)
"""
import glob
import os

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

# v8 value ranges (first value, positions) -> format-1 origin value.
# Must match src/platform.asm (*_CELL_FIRST).
V8_TO_ORIGIN = [
    (28, 16, 28),    # stadium
    (44, 16, 30),    # seaport
    (71, 12, 71),    # coal plant
    (83, 12, 73),    # nuclear plant
    (173, 16, 173),  # park
    (189, 9, 175),   # police
    (234, 9, 234),   # fire station
]
HEADER = 16
BODY = 2600
MAP = 48000
SCN = 9
HIST = 2 + 112 * 6 * 2
SIM_STATE_ADDR, SIM_STATE_LEN, OVR_ADDR = 0xAE40, 0x1C0, 0xA000
OFS_ZONE_COUNT = HEADER + 4 + 3 + 1 + 4 * 32 + 1        # 153
OFS_POP_LO = OFS_ZONE_COUNT + 1 + 2 * 128
OFS_POP_HI = OFS_POP_LO + 128


def conv(v):
    for first, n, origin in V8_TO_ORIGIN:
        if first <= v < first + n:
            return origin + (1 if v != first else 0)
    return v


def main():
    ovr = open(os.path.join(ROOT, 'target', 'ovr-sim'), 'rb').read()[2:]
    state = ovr[SIM_STATE_ADDR - OVR_ADDR:SIM_STATE_ADDR - OVR_ADDR + SIM_STATE_LEN]
    # 64tass does not emit reserved-but-unfilled bytes at the end of the
    # overlay, so the block can come out a few bytes short: pad with zeros.
    state = state.ljust(SIM_STATE_LEN, b'\0')
    assert len(state) == SIM_STATE_LEN
    for fn in sorted(glob.glob(os.path.join(ROOT, 'src', 'assets', 'scenarios', 'scn-*.sav'))):
        d = bytearray(open(fn, 'rb').read())
        assert d[:7] == b'MEGASIM' and d[8] == 8, f'{fn}: not a v8 save'
        assert len(d) == HEADER + BODY + MAP + SCN + HIST, f'{fn}: unexpected size'
        d[8] = 1
        m0 = HEADER + BODY
        d[m0:m0 + MAP] = bytes(conv(v) for v in d[m0:m0 + MAP])
        n = d[OFS_ZONE_COUNT]
        pop = sum(d[OFS_POP_LO + i] + 256 * d[OFS_POP_HI + i] for i in range(n))
        d += bytes([pop & 255, (pop >> 8) & 255, pop >> 16, 0xFF, 0xFF, 0, 0]) + state
        open(fn, 'wb').write(d)
        print(f'{os.path.basename(fn)}: population {pop}, {len(d)} bytes')


if __name__ == '__main__':
    main()
