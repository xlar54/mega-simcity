MEGA-SimCity
============

A native MEGA65 city-builder scaffold inspired by SimCity. The display uses FCM
mode (Full Colour Mode: 8x8 chars, one byte per pixel = an 8-bit palette index)
at 320x200 pixels: 40 columns by 25 rows of 8x8 full-color cells. City tiles are
16x16 pixels (a 2x2 block of FCM cells). An 18x12-tile viewport scrolls over a
120x100-tile city map (240x200 cells, held in Attic RAM), framed by a top status
bar and a left tool rail.

Build
-----

Run `build.bat` from this directory. It assembles `src/main.asm` with 64tass and
writes `target/mega-simcity.d81`. It also assembles `src/assets/tileset.asm` and
`src/assets/ui_tiles.asm` as separate disk files named `tileset` and `uitiles`.

Run
---

Run `run.bat` to build and launch the D81 in Xemu.

Controls
--------

Mouse-first (a 1351-compatible mouse in control port 1):

- Move the mouse to move the pointer. Push the pointer against a screen edge to
  scroll the map.
- Click a tool icon in the left rail to select it; the black selector box moves to
  the chosen tool.
- Hold the left button over the map to paint the selected tile.

On-screen simulation readouts:

- **R/C/I demand meter** (bottom of the left rail): three bars, green =
  residential, blue = commercial, yellow = industrial. A bar above the centre
  line means the city wants more of that zone; below means there is too much.
  Recomputed every sim month.
- **News bar** (status row 2, right of the top buttons): one short Sim message
  per month, rotating through the current problems -- e.g. `JOBS WANTED: ZONE
  INDUSTRY`, zones without power or roads, high taxes, crime, pollution, low
  funds, a missing stadium / seaport / airport (`CITIZENS DEMAND A STADIUM`,
  `INDUSTRY NEEDS A SEAPORT`, `COMMERCE NEEDS AN AIRPORT`), a disaster in
  progress, underfunded roads -- or `THE CITY IS RUNNING SMOOTHLY`.
  **Click the news bar to go to the problem**: the view jumps to the fire,
  flood, tornado or earthquake, to a zone without power or road access, or to
  the worst crime / pollution block; tax, funds and road-funding messages open
  the budget window; anything else centres on downtown.
- **Minimap data overlays** (minimap window, last rail button): click the
  title label to cycle MAP, ZONES (R green, C cyan, I yellow), POWER (powered
  buildings yellow, unpowered red, lines and plants white), TRAFFIC (roads from
  grey through green, yellow, orange to red), POLLUTION, CRIME, LAND VALUE,
  POLICE and FIRE COVER (heat scale: dark = none, then green, yellow, orange,
  red).
- **City evaluation** (`E` key or the report-card button at the right of the
  top strip): approval poll (YES / NO), the three worst
  problems (crime, pollution, housing costs, taxes, unemployment, traffic,
  power outages) as a share of citizens, population, net migration since the
  last year end, assessed city value, city class (VILLAGE, TOWN, CITY,
  CAPITAL, METROPOLIS, MEGALOPOLIS by population: 2,000 / 10,000 / 50,000 /
  100,000 / 500,000) and an overall score from 0 to 1000. Click OK to close,
  or `GRAPHS...` to open the history graphs.
- **History graphs** (from the evaluation window): the last 112 months, 2
  pixels per month with the oldest on the left, of residential population,
  commercial and industrial development, average crime, average pollution
  and cash. Each line is scaled to its own peak. Click a legend entry to hide
  or show that line. The samples live in `ovr-sim2`'s Attic slot, so they cost
  no resident RAM. Since save v8 they are saved with the city (1,346 bytes
  after the map) and come back on load; a new city, or a save older than v8,
  starts them again.
- **Inspect** (arrow button): click a cell for a window with its type in the
  title, then land VALUE (LOW / MID / HIGH / TOP), CRIME and POLLUTION (NONE /
  LOW / MID / HIGH, each with its 0-255 reading), POWER (YES / NO) and TRAFFIC
  (NONE / LIGHT / MID / HEAVY / JAM). Power plants also show the years left.
- **Start a new city** (disk button -> `NEW CITY`): pick EASY, MEDIUM or HARD
  to throw the current city away and start a fresh map in January. EASY
  starts with $40,000, demand behaves as if taxes were 2 points lower, and
  random disasters are rarer (3 in 256 per month). MEDIUM is $20,000 and
  neutral (5 in 256). HARD is $10,000, demand behaves as if taxes were 2
  points higher, and disasters are more common (10 in 256). OK backs out
  without changing anything. The difficulty is saved with the city.
- **Scenarios** (disk button -> `NEW CITY` -> `SCENARIO...`): as in the classic
  game, a ready-built city with a disaster on the way, a time limit and a
  goal. Click one of the six rows to load that city from the disk; the clock
  for the disaster and the deadline starts from the date in the file, and
  random disasters are switched off for the run. At the deadline a `SCENARIO
  WON` or `SCENARIO LOST` window shows the goal, the measured result and a
  verdict; after OK the city carries on in free play. A scenario in progress
  is saved with the city (since save v8) and resumes on load.

  | Scenario | Disaster | Strikes | Time | Goal |
  |---|---|---|---|---|
  | FIRE | fire | month 2 | 2 years | population 20,000 or more (about 20,750 before the fire) |
  | FLOOD | flood | month 1 | 2 years | population 30,000 or more |
  | MELTDN | meltdown of the city's nuclear plant | month 3 | 3 years | population 24,000 or more |
  | MONSTER | monster | month 2 | 2 years | population 24,000 or more |
  | CRIME | riot | month 6 | 3 years | average crime under 50 (starts near 107) |
  | TRAFFIC | none | - | 2 years | jams under 60: under 60% of busy road cells at full traffic (starts at 93%) |

  The six cities (about 17,800-22,200 people in July 2028, $20,000 in the bank) are ordinary
  v8 save files, `scn-fire` ... `scn-traffic` (SEQ) on the disk, built from
  `src/assets/scenarios/`; they can also be opened with `LOAD CITY` for free
  play. A disaster that finds the city busy with another one strikes the
  next quiet month. Traffic here counts the active zones within 8 cells of a
  road cell (capped at 4 = full), so cleaning it up means thinning out the
  densest blocks or giving traffic routes past smaller ones; roads with no
  traffic at all are left out of the share, so unused road does not help.

Special buildings (left rail, using the original icons):

| Slot | Building | Footprint | Cost | Effect |
|---|---|---|---|---|
| 10 | Stadium | 4x4 cells | $3,000 | wanted by residents above ~3,200 people |
| 11 | Seaport | 4x4 cells, must touch water | $5,000 | wanted by industry above ~2,400 development |
| 14 | Airport | 16x16 cells (crossing runways, terminal, tower, hangars, parking) | $10,000 | wanted by commerce above ~2,400 development |

Each needs power. Once the city is big enough to want one, that zone type's
demand valve is capped (growth stalls) until a powered one is built; with it
in place the valve gets a +12 bonus instead. Seaports and airports pollute
their neighbourhood like factories. The airport is the largest building in the
game: a 16x16 footprint (four times the stadium's width, about five R/C/I
zones across) laid out like a real field: a long main runway tilted about 12 degrees
across most of the site, crossed near its west end by a shorter crosswind
runway at about 35 degrees (edge lines, centre dashes, piano-key
thresholds, edge lights), parallel taxiways with exits along the main
runway, an apron and a terminal with three jet bridges and planes at the
gates, a control tower, two hangars, a fuel farm, a radar, and a parking lot with cars on the south side, its access
road open to the map edge below. Its build cursor is a 16x16 outline,
placement needs all 256 cells clear, and the bulldozer removes the whole
airport from any of its cells ($256). Older saves are converted on load: the
8x8 airport of v9 files, the 6x6 one of v7 / v8 files and the 3x4 one of
v4..v6 files become a 16x16 airport at the same corner, or shifted up to 8
cells left and / or up if that fits, otherwise rubble. On the minimap the
airport shows grass, tarmac and buildings in their own colours.

**Zone art.** Empty and developed R/C/I zones are drawn top-down with light
from the upper left: residential grows from a lawn plot to gabled houses with
yards, trees, driveways and a pool, then to an apartment block and tower with
a car park; commercial from a paved lot to a glass office tower with shops,
awnings, roof AC units and parking; industrial from a dirt yard to a
corrugated warehouse with a smokestack, tanks, trucks and containers. The art
and its palette entries (64 onwards) are generated by `tools/art/gen_zones.py`
into `src/assets/tileset.asm` and `src/assets/palette.asm`.

Disasters (top-strip flame button): tick one in the picker and click OK; it
starts as soon as the popup closes and the news bar reports it. The picker's
last row, `RANDOM`, turns random disasters on or off (on by default, saved
with the city). With it on, each month has a small chance (set by the
difficulty) of a random fire, flood, tornado, earthquake, riot or monster.
Anything a disaster wrecks has the roads, rails and power lines next to it
re-joined, so a road that ran into a burnt-out block ends cleanly instead of
pointing into rubble.

- **Fire** spreads through zones, buildings, parks and (less readily) trees; a
  zone or building catches as a whole. Roads, rails, water and bare ground are
  fire breaks. Burning cells burn out or spread on their own; powered fire
  stations put them out (chance = the block's fire coverage). Burnt cells
  become rubble, which the bulldozer clears.
- **Flood** rises from a shoreline near the city, wrecks what it reaches,
  then recedes to bare ground.
- **Tornado** wanders ~48 cells from near a zone, flattening buildings to
  rubble and trees to ground.
- **Earthquake** hits ~48 random cells around downtown: buildings collapse to
  rubble (some catch fire) and plain roads crack.
- **Riot** breaks out in the worst crime block: zones and buildings within
  8 cells of it are set alight (about 24 tries).
- **Monster** walks ~96 cells from near a zone (it shares the tornado's path
  code), trampling buildings, zones, roads, rails and lines to rubble.
- **Meltdown** (also listed in the picker) hits a nuclear plant: the plant
  catches fire and about 40 cells of radioactive fallout (yellow trefoil
  tiles) land within 8 cells, wrecking what they hit. Radiation cannot be
  bulldozed or built on; each cell decays to ground with a 1-in-64 chance per
  month.
- **Plant failure**: a power plant that reaches the end of its life fails. A
  worn-out coal plant shuts down and is removed (the news bar says so); a
  worn-out nuclear plant melts down.

Keyboard shortcuts:

- `0`-`6`: pick and paint a tile type (water, grass, road, residential,
  commercial, industrial, power)
- `Space`: paint the current tile at the cursor
- `E`: open the city evaluation window
- `Q`: restore the default screen and return to BASIC

Architecture
------------

At boot, `tileset` and `uitiles` are loaded from disk into a chip-RAM staging
buffer, DMA-copied to Attic RAM, then DMA-copied into VIC-visible FCM character
RAM. The graphics layer (`src/graphics/`) vendors a minimal MEGA65 FCM screen
setup plus FCM character helpers.

The runtime is split into focused modules, with the master loop and region
dispatch in `main.asm`:

- `platform.asm` — hardware register and layout constants
- `mouse.asm` — 1351 device driver: reads motion/buttons into state
- `viewport.asm` — map geometry: pointer hit-testing, tile/cursor, edge-scroll
- `toolbar.asm` — tool-rail rendering and click-to-select-tool
- `sprites.asm` — all VIC sprite hardware and positioning
- `render.asm` — static chrome and map-tile rendering
- `city.asm` — city map state
- `population.asm` — monthly R/C/I zone growth passes
- `landvalue.asm` — coarse land value / pollution / crime / police layers and
  the growth hook every zone uses
- `demand.asm` — R/C/I demand valves and the on-screen demand meter
- `news.asm` — monthly Sim messages on the news bar
- `evaluation.asm` + `overlays/ovr-eval.asm` — city evaluation window (the
  overlay is streamed into the `$A000` window like the budget popup)
- `disaster.asm` + `overlays/ovr-sim.asm` — disasters, fire coverage, road
  wear and the news-bar goto. `ovr-sim` runs in the `$A000` window whenever no
  popup is open and is written back to Attic after each call, so its state
  persists without using resident RAM
- `overlays/ovr-sim2.asm` — the second simulation overlay (also written back):
  history samples for the graphs, random disasters, plant failure and the
  after-load fix-up pass (old airports)
- `overlays/ovr-graph.asm`, `overlays/ovr-newcity.asm` — history graphs and
  the Start New City window
- `overlays/ovr-scenario.asm` — the scenario picker and the WIN / LOSE window;
  the scenario rules (disaster month, deadline, goal check) are in `ovr-sim2`
- `lowram.asm` — code and tables placed at `$1700-$1EFF` (below the BASIC
  start; free once the loader has finished): the generic overlay stubs, the
  per-frame and monthly overlay hooks, the airport layout helpers and the news
  texts. Resident code above `$2001` ends near `$9DAF`
- `overlays/ovr-mmap.asm` — minimap data overlays (`firecov.asm` is shared
  with `ovr-sim`)
- `input.asm` — keyboard
- `assets.asm`, `src/assets/` — tile/UI tile data and the shared palette
- `splash.asm` (loader only) — the boot splash: `src/assets/splash.iff`, an
  IFF ILBM picture (640x200, 16 colours), converted at build time by
  `tools/iff2m65.py` into the disk file `splash` and shown while the loader
  loads everything else. To change it, save your own 640x200 16-colour IFF
  over `src/assets/splash.iff` and rebuild (`tools/art/gen_splash.py` draws
  the default one)

Each frame: read input -> dispatch by region (toolbar / map / off-map) -> tick ->
render -> reflect state onto sprites. Three sprites are used: 0 = mouse pointer,
1 = yellow map cursor, 2 = black tool selector.

Simulation (monthly)
--------------------

The month end is spread over 16 frames (`ct_phase_step` in `clock.asm`, one
step per frame after the date rolls over) instead of one ~33-frame stall:
power, traffic in four bands of rows, land value in four steps, demand and
the residential pass, industrial, commercial, finance, the simulation
overlays and news, then the year end (evaluation and the budget window).
No step takes more than about 4 frames at full speed. The long loops also
latch a mouse press (`mouse_latch`), so a click that comes and goes inside a
slow frame is still delivered when the button is released.

- **Layers** (`landvalue.asm`) live on a 60x50 grid of 4x4-cell blocks in Attic:
  pollution (coal plants, factories), scenery (water, trees, parks), people
  density, police coverage, land value and crime. Raw samples are blurred with a
  1-2-1 kernel so parks help their neighbours and smoke drifts.
  - Land value = 40 + scenery + downtown bonus (near the centre of the built-up
    area) - pollution/2 - last month's crime/4.
  - Crime (only where people live) = density*3/4 + extra when land is cheap -
    police coverage (a diamond around each powered police station; an
    unpowered station covers nothing).
- **Demand** (`demand.asm`): residents want jobs (C + I + a small outside
  market), shops want customers (R/2), industry wants workers (R/2 + export
  market). Each valve is -64..+64; residential, commercial and industrial taxes
  above 7% pull their valve down (below 7% push it up). Stadium / seaport /
  airport caps and bonuses are applied last.
- **Taxes** (budget window, `$` button or at the year end): residential tax on
  population, commercial and industrial tax on their current development.
  Each rate is 0..20%, default 7%.
- **Service funding** (same window): ROADS, POLICE and FIRE sliders, 0..100%
  in 10% steps (click a bar cell; the cell left of the bar is 0%). The year-end
  bill pays that share of each service's request. Police and fire coverage
  strength scales with funding; below 100% road funding, plain road and rail
  cells crumble to rubble each month (about (100 - funding) x 0.012% per cell
  per month) and the news bar says `ROADS CRUMBLE: FUND THEM`.
- **Fire coverage**: a diamond of 3 blocks around each powered fire station,
  like police, rebuilt monthly in the spare layer slot `$08259000`.
- **Growth**: every zone's monthly growth amount is scaled by its block's land
  value, crime and pollution and by its demand valve (`lv_growth_scale`). A zone
  shrinks instead of growing when its valve is very negative, when crime is
  severe (R and C) or when pollution is severe (R).

Note: this is a 45GS02 target. `STZ` stores the Z register (not zero) on this CPU;
use `LDA #0 / STA`. See `.claude/CLAUDE.md` for MEGA65 notes and gotchas,
`docs/PLAN.md` for the build-out plan, `MEMORY.md` for the memory map, and
`TODO.md` for known issues and deferred/scaling work.
