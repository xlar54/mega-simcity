# MEGA-SimCity — Memory Map

Where everything lives in the MEGA65's 28-bit address space. Addresses are
physical (28-bit) unless noted. Keep this in sync when you move a region — it is
the project's authoritative layout (see also the constants in `src/platform.asm`).

The MEGA65 has three memory areas this project uses:
- **Chip/fast RAM** — 384 KB, `$00000-$5FFFF` (banks 0-5). CPU-addressable; the
  VIC-IV fetches screen/char data from here.
- **Attic / HyperRAM** — 8 MB, `$08000000+` (MB `$80+`). Not directly
  CPU-addressable: reach it via DMA or 45GS02 32-bit indirect addressing. The
  VIC-IV **cannot** read it.
- **Colour RAM** — 32 KB at `$FF80000` (VIC-IV attribute RAM).

## Chip / fast RAM ($00000-$5FFFF)

| Region | Address | Contents |
|---|---|---|
| Zero page | `$D0-$E9`, `$F6-$FF` | pointers (see below) |
| Stack | `$0100-$01FF` | CPU stack |
| Text screen | `$0800` | legacy C65 text screen (BASIC mode only) |
| Low RAM segment | `$1700-$1EFF` | `lowram.asm` (`.dsection lowram`): overlay stubs, sim hooks, airport layout, news texts. The PRG loads from `$1700`; this range only held the loader's palette shadow before the game starts |
| BASIC stub | `$2001` | `SYS 8210` one-liner that launches the game |
| Main program | `$1700-$9FFF` | `mega-simcity.prg`: the lowram section, then resident code + data (ends about `$983F`; `.cerror` at `$A000`). DMA'd there from Attic by the `$1600` trampoline |
| Overlay window | `$A000-$AFFF` | `OVR_WINDOW_ADDR`: one overlay at a time, DMA'd in from its Attic slot |
| Text set TOP | `$0B000-$0C7FF` | `TXS_TOP_ADDR`: thin glyphs 0..95 cut for the upper half of a navy title bar / button (built by the loader's `boot_build_text_sets`) |
| Text set BOT | `$0C800-$0DFFF` | `TXS_BOT_ADDR`: the lower half of the same bars |
| Text set PAPER | `$0E000-$0F7FF` | `TXS_PAPER_ADDR`: glyphs on ledger paper (the budget) |
| Zone variants F | `$0F800-$0FC7F` | one building picture (9 doubled chars), see "Zone variants" |
| Riot sprite frames | `$0FCC0-$0FFBF` | `RIOT_SPR_ADDR`: 4 x 192 B, 16-colour, sprite 4 (`boot_big_sprites`) |
| Wait-screen black char | `$0FFC0-$0FFFF` | `ZV_WAIT_BLACK_ADDR`: the loader's boot wait screen only |
| **Bank 1** | `$10000-$11FFF` | **RESERVED — C65 KERNAL/DOS workspace, do not use** |
| Airport cursor | `$12000` | `AIRPORT_RT_ADDR` (`boot_expand_chars`) |
| Zone variants C | `$12300-$13EFF` | six building pictures + four house lots |
| Text set PANEL | `$14000-$157FF` | `TXS_PANEL_ADDR` = `THIN_FONT_ADDR`: thin glyphs on popup grey, plus the frame / groove pieces |
| Zone variants D | `$15800-$15FFF` | one building picture + seven house lots |
| FCM screen | `$16000` | `SCREEN_RAM` — char-code matrix the VIC-IV displays |
| Doubled airport chars | `$17000-$1D97F` | `DBL_AP_ADDR` (211 chars x 128 B) |
| Zone variants E | `$1D980-$1DF7F` | one building picture + three house lots |
| Big actor sprites | `$1E000-$1F4FF` | `BIG_SPR_ADDR`: tornado / monster frames, 14 x 384 B, 16-colour (`boot_big_sprites`); the colour-RAM mirror starts at `$1F800` |
| **Bank 4** | `$40000` | `CHAR_DATA` — FCM glyph bitmaps (64 bytes/char) |
| **Bank 5** | `$50000` | boot asset staging buffer (`TILESET_STAGE_BANK`) |
| Actor shapes | `$5F000-$5F17F` | `ACTOR_SPR_ADDR`: 64-byte slots 0..3 = truck, plane right / left, ship (16x16 mono sprites); slots 4..5 = the unpowered bolt as one doubled 640-mode char, char id `BOLT_CHAR_ID` = 994 (`$5F100`) |
| Boot splash (loader only) | see below | picture shown while the loader runs |

Char ids 965..991 and 995..1023 (doubled, `$5E280-$5EFFF` / `$5F180-$5FFFF`) are
zone variant regions A / B (see "Zone variants").

Char data detail: bank 4 holds 64 KB / 64 = **1024 chars**; ~174 used (city
tiles, zone cells, cursor, UI chrome, font, toolbar buttons). See `TODO.md`
"Stream tiles from Attic" for the plan when this fills up.

Boot asset staging: `tileset` / `uitiles` are KERNAL-LOADed into bank 5
(`$50000`), then DMA-copied up to Attic. Bank 5 (top of the 384 KB) keeps the
buffer clear of program code in bank 0. See `src/assets.asm`.

## Boot splash (loader only, `src/splash.asm`)

`src/assets/splash.iff` (IFF ILBM 640x200, 16 colours) -> `tools/iff2m65.py`
(run by build.bat / build.sh) -> disk file `splash`: 1000 NCM chars (64000 B,
40x25 cells of 16x8 pixels, 4 bits a pixel) + 48 B palette. Shown in H640 with
16-bit chars and nybble colour; colour n = palette entry `$10 + n` of the bank
the VIC shows. It is up from the first load to the last KERNAL call; nothing
of it is left once `boot_expand_chars` runs.

| What | Address | Free because |
|---|---|---|
| LOAD target | `$40000-$4FA31` (bank 4) | char RAM is filled only from `tiles_load` on, after the copy out |
| chars 0..863 | `$12000-$1F7FF` (bank 1) | airport cursor / PANEL text set / doubled airport chars are written there by `boot_expand_chars`, after `splash_off`; `$16000` (game `SCREEN_RAM`) is zeroed by `splash_off` |
| screen codes | `$0A000-$0A7CF` (bank 0) | above the loader (asserted); `mega-simcity.prg` is copied over `$1700-$9FFF` only at the very end |
| chars 864..999 | `$0A800-$0C9FF` (bank 0) | as above; the TOP / BOT text sets (`$0B000+`) are built over it after `splash_off` |
| colour RAM | `$FF81000-$FF817CF` | clear of the KERNAL's 80x25 text colours at offset 0; main clears colour RAM |
| palette | entries `$10-$1F` | the game palette is applied after `splash_off` |
| main program image | Attic `$87A0000` (`ATTIC_MAINIMG_PHYS`) | KERNAL-loaded in stage 1 (via the bank-5 stage); the `$1600` trampoline DMAs it to `$1700` |

## Zero page pointers

All are in the base page (page 0). The 32-bit ones are used with `[zp],z`
(45GS02 32-bit indirect) to reach beyond bank 0.

| Addr | Name | Width | Use |
|---|---|---|---|
| `$D0-$E7` | `LYR_P0`..`LYR_P5` | 6 x 32-bit | layer row pointers (`landvalue.asm`) |
| `$E8-$E9` | `NEWS_SRC` | 16-bit | news-bar text source (`news.asm`) |
| `$F6-$F9` | `MAP_PTR` | 32-bit | world-map cell pointer into Attic; survives `set_fcm_char` |
| `$FA-$FB` | `PTR2` | 16-bit | scratch; char-bitmap source in `create_fcm_char` |
| `$FC-$FF` | `PTR` | 32-bit | scratch; clobbered by `set_fcm_char` |

The runtime never calls KERNAL (only boot loading does), so the KERNAL zp range
is free for the game after boot — that's why `MAP_PTR` can sit at `$F6` and the
layer / news pointers at `$D0-$E9`.

## Attic / HyperRAM ($08000000+)

| Region | Address | MB | Size | Contents |
|---|---|---|---|---|
| Tile/asset library | `$08000000` | `$80` | 2 MB reserved | `tileset` `$08000000` (1792 B), `uitiles` `$08001000` (7040 B), `zonevar` `$08010000` (`ATTIC_ZONEVAR_PHYS`, 151 chars x 64 B, boot only) |
| Overlay slots | `$08100000` | `$81` | 4 KB each | budget `$08100000`, disaster `$08101000`, evaluation `$08102000` (`ATTIC_OVR_EVAL_*`), simulation `$08103000` (`ATTIC_OVR_SIM_*`, written back after every call), minimap data overlays `$08104000` (`ATTIC_OVR_MMAP_*`), sim2 `$08105000` (written back; graph history at `$08105600`), graphs `$08106000`, new city `$08107000`, scenario `$08108000`, load-city dialog `$08109000` (`ATTIC_OVR_LOADDLG_*`), zone passes `$0810A000` (`ATTIC_OVR_ZONES_*`) |
| **World map** | `$08200000` | `$82` | 48,000 B | `ATTIC_MAP_PHYS` — 240x200 cell array, 1 byte/cell |
| Power | `$08300000` | `$83` | 48,000 B | power-grid array, same 16-bit offsets as the map |
| **Building plane** | `$08310000` | `$83` | 48,000 B | `ATTIC_BLDG_PHYS` — side plane of the building layer, same 16-bit offsets as the map (64K-aligned); not saved, rebuilt after every load / New City |
| Traffic | `$08600000` | `$86` | 48,000 B | `ATTIC_TRAFFIC_PHYS` — traffic level per cell (0..4), same offsets as the map; scratch copy for the month-end build at `$08610000` (`ATTIC_TRAFFIC_NEW_PHYS`) |

| World-gen scratch | `$08210000` | `$82` | 256 KB | boot-time only (`world_gen.asm`) |
| **Sim layers** | `$08250000` | `$82` | 10 x 4 KB | `landvalue.asm`: layer L at `$08250000 + L*$1000`; 62x52 padded block grid, stride 64. Slot `$90` (`$08259000`) = fire coverage (`overlays/firecov.asm`) |

World map: 120x100 tiles = 240x200 cells (a 16x16 tile = 2x2 cells). Read/written
with 32-bit indirect via `MAP_PTR` (`city_cell_ptr` builds the address); filled at
boot by a single DMA fill (`city_fill_ground`). Placed 2 MB in to leave the first
2 MB for the asset library to grow.

## Colour RAM

`$FF80000` — 32 KB VIC-IV attribute/colour RAM (set up in
`src/graphics/fcm_screen.asm`, cleared by `clear_color_ram_fcm`). The cleared
state leaves the per-char NCM bit off, so chars render as full-byte FCM pixels.

Thin text uses it for ink: `text_put` writes the cell's ink (palette 0..15)
into the low nibble of colour-RAM byte 1 (`COLRAM_DELTA`), and the `$FF`
pixels of the text-set glyphs paint in that ink. `text_style` (`set << 4 |
ink`, `ST_*` in `platform.asm`) picks the set and the ink. The high nibble
(blink / reverse / bold / underline: attribute mode is on) is always 0.
Main's `set_screen_mode` clears colour RAM, so the loader's boot wait screen
can only rely on ink 0.

## Sprite palette bank

Sprites read their colours from their own palette bank (`$D070` SPRPALSEL),
set by the loader's `boot_big_sprites`: the bank after the one the screen
shows (`BTPALSEL` xor 1; 2 on a normal boot). It is a copy of all 256 game
entries (so the mono sprites keep colours 0..15), except entries 65..79 and
81..95: the big actor's 15 colours (`big_sprite_pal`, generated by
`tools/art/gen_actor_sprites.py`). A 16-colour sprite n paints entry
n*16 + pixel, so sprites 4 and 5 use 64..95. Runtime palette edits to the
screen's bank do not reach the sprite bank.

## Alternate palette bank (navy title bars)

`boot_big_sprites` also fills bank `BTPALSEL` xor 2 and selects it as the
VIC-IV alternate bank (`$D070` ABTPALSEL). It is a copy of the game palette
except `topbar_pal_*` (assets.asm): 12 (panel grey) = navy, 0 = white (the old
UI font's ink, which is pixel 0 = background), and 16 + ink for inks 0 / 1 /
3 / 13, because bold reads a cell's ink as 16 + ink. A cell whose colour-RAM
byte 1 has bold + reverse (`TOPBAR_ATTR` = $60; attributes are on, `$D031`
bit 5) paints from this bank. Users: screen row 0 (render_ui sets the row's
colour bytes; text_put adds the bits on row 0) and the map window's title row
(`mm_title_attr`, cleared again in `minimap_restore_rect`). Any other cell
must keep those bits clear: entries 16..23 are the ground browns. Every
colour-RAM ink the game writes is 0..15, so attributes never fire by accident.

## UI palette entries

Entries 240-247 (`PAL_NAVY` .. `PAL_INKRULE`, `platform.asm`) are the UI
chrome colours, written by the loader (`boot_ui_palette`): navy, navy
highlight, navy shadow, ledger paper, ledger rule, margin red, shade grey and
the dark ledger rule. Art must not use them.

## Simulation layers

Land value, crime, pollution, people density, scenery and police coverage are
in Attic at `$08250000` (see the table above): one byte per 4x4-cell block on a
60x50 grid, each layer padded to 62x52 with a row stride of 64 so the blur
never needs edge checks. Recomputed monthly (scratch, not save state). Read
with 32-bit indirect through `LYR_P0..P5`. The demand meter uses 24 FCM chars
at `DEMAND_METER_CHAR_BASE` (`src/shared/ui_tile_layout.asm`).

## Special buildings, evaluation, save format

- Map cell values (history: stadium was 28..43 and seaport 44..59, one value
  per 4x4 position; since the building layer they are 28/29 and 30/31 -- see
  "Building layer and save format 1" below), airport 243..254 (3x4 until
  stage 4, 6x6 in stage 4, 8x8 in stage 5, 16x16 since stage 6 -- see below).
  Value 27 stays retired.
- Chars: building art at `BLDG_CHAR_BASE` = 603..650 (44 chars + 4 disaster chars), loaded at boot
  from the disk asset `bldgart` (stadium, seaport, disasters, eval icon since stage 6; generated by `tools/art/gen_buildings.py` into
  `src/assets/buildings.asm`; the loader stages it in bank 5 and DMAs it into
  char RAM). Evaluation glyphs `%`, `+`, `-`, `?` at `EVAL_GLYPH_BASE` =
  651..654, stamped by `ovr-eval` whenever the window opens.
- Resident state: `demand_have` / `demand_need` (demand.asm), `eval_pop_year`
  (evaluation.asm), `finance_ind_tax_rate`, `news_last_unpowered`.
- (stage 2/3, history) Save files were v6: same body as v4, header byte 9 =
  industrial tax rate, bytes 10..12 = road / police / fire funding %. None of
  the old versions load any more: the format was reset to version 1 (below).

## Disasters, minimap overlays, funding (stage 3)

- Resident code ends at about `$9EDA` (cerror at `$A000`), so the new logic
  lives in two overlays: `ovr-sim` (disasters, fire coverage, road wear,
  news goto; 3.3 KB) and `ovr-mmap` (minimap data overlays; 1.1 KB). Both are
  streamed into `$A000` only while no popup is open (`overlay_active` = 0);
  `sim_ovr_call` DMAs `ovr-sim` back to its Attic slot after every call so
  its fire / flood lists, tornado state and random seed persist.
- Resident additions (~400 bytes): `disaster_pending`, `disaster_active`,
  `sim_open_budget`, the two DMA stubs and the tick gate (disaster.asm);
  `mm_mode` + the 11-char `mm_title` label (minimap.asm);
  `finance_fund_road/police/fire` (finance.asm); `lv_police_power` +
  `lv_scale_pct` (landvalue.asm); the news-bar click test (main.asm).
- Map cells 60..64: `FIRE_CELL_A`, `FIRE_CELL_B` (flicker), `FIRE_CELL_NEW`
  (caught this tick), `FLOOD_CELL`, `TORNADO_CELL`. Art: 4 chars at
  `DISASTER_ART_BASE` = 647..650 (in `bldgart`), so `EVAL_GLYPH_BASE` moved to
  651..654; budget slider glyphs at `SLIDER_GLYPH_BASE` = 655..656.

## Planned (not yet allocated)

- Rate-of-growth overlay for the minimap. See `TODO.md` "World map &
  simulation".

## Stage 4: low RAM, sim2, graphs, new city, 6x6 airport

- **Low RAM**: resident memory above `$2001` was full (~290 bytes left), so
  `mega-simcity.prg` now starts at `$1700` and the `lowram` section (up to
  `$1EFF`, cerror-checked) holds code that only resident code calls:
  - `ovl_load` / `ovl_save` / `ovl_call` / `ovl_open`: one set of DMA stubs
    for the stage-4 slots (X = slot `OVL_SIM2` 0, `OVL_GRAPH` 1,
    `OVL_NEWCITY` 2; A = function for `ovl_call`).
  - `sim_tick_hook` (every frame while no popup is open): a pending
    `ui_request` (slot + 1) repaints the map and opens that popup overlay; a
    non-zero `load_fixup` runs sim2's fix-up pass; otherwise the disaster tick.
  - `sim_monthly_all`: ovr-sim MONTHLY, then ovr-sim2 MONTHLY.
  - State: `ui_request`, `sim_reset_req` (bit 0 resets ovr-sim, bit 1
    ovr-sim2), `load_fixup` (non-zero = run the fix-up pass: the version just
    loaded, i.e. 1, or 1 after New City),
    `game_difficulty` (0 easy, 1 medium, 2 hard), `disaster_auto`, `ovl_cur`.
  - Airport helpers `airport_layout`, `struct_layout_offset`,
    `struct_find_origin`, the 24x24 airport cursor sprite, `dv_apply_tax_diff`
    and every news text / pointer table.
- **ovr-sim2** (`$08105000`, written back after each call): monthly history
  ring at `$A600` inside its own window (`hist_count`, `hist_head`, then 6
  series x 112 samples x 16-bit: R population/16, C dev/16, I dev/16, average
  crime, average pollution, funds/16), random disasters, plant failure and the
  after-load fix-up.
- **ovr-graph** copies the history out of sim2's slot (`$08105600`) and draws
  it into `GRAPH_COLS` x `GRAPH_ROWS` = 28x11 chars at `GRAPH_CHAR_BASE`
  (663..970) plus 6 legend swatches at `GRAPH_SWATCH_BASE` (971..976).
- **Airport** was 6x6 cells in stage 4 (8x8 since stage 5, see below). There
  are only 12 free cell values (243..254), so the cells map through
  `airport_layout` onto 12 unique tiles (repeated grass / runway pieces). Only
  the origin cell holds 243; demolish and the inspector find the origin with
  `struct_find_origin` (scans `AIRPORT_COLS-1` cells up and left for 243).
- **Map cells** 65 `MONSTER_CELL`, 66 `RADIATION_CELL` (unbuildable; the
  bulldozer skips it). Disaster art is 6 chars; the eval button icon (4
  chars) follows at `EVAL_ICON_CHAR_BASE`; `BLDG_CHAR_COUNT` = 54 (603..656),
  `EVAL_GLYPH_BASE` 657..660, `SLIDER_GLYPH_BASE` 661..662.
- **Save files were v7** (stage 4, history): header byte 13 =
  `game_difficulty`, byte 14 = `disaster_auto` (still the layout of format 1).

## Stage 5: phased month end, scenarios, save v8

- **Month end** (`clock.asm`): the date roll-over only sets
  `month_phase` = 1 (and `ct_year_end` in December); each later
  `clock_tick` runs one `ct_phase_tab` step (RTS dispatch) until
  `CT_PHASES`. Order: power flush, traffic (4 steps, see "Frame budget"
  below), land value (sample, three blurs, police, value/crime), demand +
  residential, industrial, commercial, finance, `sim_monthly_all`, year end.
  A load / New City clears `month_phase`.
- **Click latch** (`mouse.asm`): `mouse_latch` (called once per row / zone
  in the long loops) sets `mouse_latched` when the button is down;
  `mouse_slow` (set to 2 by each phase step) lets a 1-frame press count.
  `mouse_update_click` emits the click on release if either is set.
- **Scenario state** (lowram, 9 bytes saved): `scn_id`, `scn_goal`,
  `scn_target` (16-bit), `scn_dis`, `scn_dis_at`, `scn_deadline` (month
  index = year * 12 + month); plus `scn_pending`, `scn_result`, `scn_last`,
  `scn_value`, `disk_auto_load`. Rules: `SCN1_*` .. `SCN6_*` in lowram.asm,
  copied into tables in ovr-sim2 (`scn_apply` from FIXUP, `scn_check` from
  MONTHLY; TRAFFIC uses `scn_jam_pct`, a 48000-cell walk at the deadline).
- **ovr-scenario** (slot `OVL_SCEN` 3, Attic `$08108000`; `UI_REQ_SCEN` = 4):
  picker when `scn_result` = 0, else the result window. Picking sets
  `scn_pending`, `current_city_filename` = `SCN-*` and `ui_request` =
  `UI_REQ_DISKLOAD` ($80): `sim_tick_hook` then sets `disk_auto_load` and
  enters ovr-disk, which loads that file with no menu (error -> the normal
  LOAD ERROR window) and clears `current_city_filename_len`.
- **Save files were v8** (history; 51,971 bytes): v7 layout (16-byte header,
  body, 48000-byte map at offset 2616), then the trailer: `SCN_STATE_BYTES`
  (9) of scenario state and `HIST_BYTES` (1,346) of graph history copied from
  / to ovr-sim2's Attic slot (`$08105600`). Format 1 keeps this and adds a
  second trailer (see "Building layer and save format 1").
- **Save v9 / 8x8 airport** (stage 5, history): `AIRPORT_COLS`/`ROWS` = 8, tiles: 0 origin hangar,
  1 hangar, 2 tower, 3 terminal entrance, 4 terminal bay, 5 apron, 6 parked
  plane, 7 taxiway, 8 lit grass, 9/10/11 runway threshold / middle / end
  (`airport_layout` 8x8 in lowram.asm must match `AIRPORT_LAYOUT` in
  `tools/art/gen_buildings.py`). The cursor is a 64-pixel-wide sprite
  (`$D057` bit 3, 8 bytes x 32 rows, first 4 bytes drawn, X- and Y-expanded,
  `$D056` = 32); `_sr_color_sprite3` resets width and height for the other
  tools. (The old-airport conversion in the fix-up pass is gone with format 1.)
- **Zone art** (stage 5): `tools/art/gen_zones.py` draws the empty R/C/I
  zones, houses, apartments, commercial and industrial pictures and writes
  them into `tileset.asm` (between its zone markers) plus palette entries
  64.. into `palette.asm` (`>>> gen_zones` / `<<< gen_zones`). Re-running it
  is idempotent. The sim still has one developed tier for C and I and two
  (houses, apartments) for R; more tiers need free cell values.
- **Save v10 / 16x16 airport** (stage 6). The 8x8 notes above are history.
  - Map values: 243 origin, 244 grass, 245 tarmac, 246 building (the class
    of the cell's art; the minimap colours them); 247..254 stay reserved.
  - Art: disk asset `airport` (`tools/art/gen_airport.py` ->
    `src/assets/airport.asm` + constants in `src/shared/airport_art.asm`),
    KERNAL-loaded raw by the loader (`boot_load_airport`, last) into bank 5
    at `AIRPORT_ASSET_ADDR` = `$58000`: +`$000` the 64x64 1-bit cursor
    sprite, +`$200` the 256-byte layout (cell dy*16+dx -> char index),
    +`$300` the unique FCM chars (211 now, stage 7 angled runways; char ids from
    `AIRPORT_CHAR_BASE` = 1548, i.e. above 1023 -- char RAM is
    `CHAR_DATA + id*64`, and bank 5 is free once the boot stage is done).
    Chars are sorted by class: `[0, AIRPORT_ART_T1)` grass,
    `[T1, T2)` tarmac, the rest buildings; char 0 is plain grass.
  - Side plane: was `ATTIC_APAUX_PHYS` for the airport only; it is now the
    building layer's plane (`ATTIC_BLDG_PHYS`, below). For airport cells it
    holds the art char index.
  - Cursor: 64-pixel-wide sprite (`$D057` bit 3), 64 rows (`$D056` = 64),
    X- and Y-expanded = 128x128; 16-bit sprite pointer `$1600`. The low-RAM
    copy of the old cursor and the 8x8 layout table are gone.
  - `structure_demolish_at_cell` read the cols*rows product back after
    writing the multiplier's first input, which broke at 256 cells; fixed.
- **Scenario files**: `src/assets/scenarios/scn-*.sav`, written to the disk as
  SEQ `scn-fire` .. `scn-traffic` (build.sh `-T SEQ`, build.bat `"name,s"`).
  They were generated with `work/fg5/gen.py` in the test harness (as v8)
  and converted to format 1 with `tools/scenarios_to_format1.py`.

## Building layer and save format 1

- **Building layer** (platform.asm BUILDING LAYER): the seven fixed-footprint
  buildings use `BLDG_CELL_VALUES` = 2 map values each, ORIGIN
  (`X_CELL_FIRST`) and BODY (`X_CELL_BODY` = `X_CELL_LAST`):
  stadium 28/29, seaport 30/31, coal 71/72, nuclear 73/74, park 173/174,
  police 175/176, fire 234/235. The airport keeps 243 origin + 244..246
  classes (247..254 reserved). Freed: 32..59, 75..94, 177..197, 236..242
  (76 values; 67..70 were already free). Free values are `CL_NONE` in the
  ovr-sim classifier and "unknown" in the inspector.
- **Plane**: `ATTIC_BLDG_PHYS` = `$8310000` (MB `$83`, bank `$01`),
  64K-aligned, so a cell's plane pointer is just `city_ptr_lo/hi` with bank
  `$01` (`bldg_plane_ptr`, render.asm; keeps X/Y/Z). Per building cell it
  holds the footprint position dy*cols+dx (airport: the art char index).
  - `cell_to_char` (`_ctc_struct_hit`): char = `struct_char_base` + plane.
  - `struct_layout_offset` (lowram): A = position; stores the plane byte
    (airport: through the layout table) and returns the class (0 origin,
    1 body; airport 1..3 by the T1/T2 thresholds). `structure_stamp` adds
    the class to `struct_cell_base`.
  - `struct_find_origin` (lowram): divides the plane byte by `struct_cols`
    to get dx/dy back (the A input is ignored).
  - `struct_val_count` (structures.asm, was `struct_cell_count`): map values
    per structure row (2, or `AIRPORT_CELL_COUNT`).
  - Footprints are only ever placed and demolished whole (disasters go
    through `structure_demolish_at_cell` too), so the plane can be rebuilt
    from the origins: the plane is not saved. ovr-sim2 `s2_fixup` (every
    load and New City, `load_fixup` != 0) DMA-fills it with 0, then for each
    cell equal to a `struct_cell_base` re-stamps the footprint's plane bytes
    (`fx_stamp`), then marks power dirty and recomputes demand.
- **Save format 1** (`SAVE_VERSION` = 1, lowram.asm; reset from v11 when the
  building layer came in, old saves were dropped). Only version 1 loads;
  anything else is "Load Error" (the header is checked before any state
  changes). 52,490 bytes: 16 header, 2600 body, 48000 map (origin / body
  values), 9 scenario state, 1346 graph history, 7 (`eval_pop_year` 3,
  `eval_score_last` 2, `disaster_active`, `disaster_pending`), 512 ovr-sim
  state (`SIM_STATE_LEN`). Full layout in the ovr-disk.asm header.
- **Big actors** (still format 1, but 52,426 bytes): ovr-sim's state block
  moved to `SIM_STATE_ADDR` = `$AE40`, `SIM_STATE_LEN` = 448 (`FIRE_MAX`
  112, `FLOOD_MAX` 80) to make room for the monster's fire breath; it gained
  `mon_tx` / `mon_ty` (the monster's goal) and lost `tor_under`. The scenario
  files were cut by the 64 (zero) bytes at the end. Older saves are not
  supported. The tornado / monster are no longer drawn into the map (map
  values 64 / 65 are retired); ovr-sim exports `big_kind`, `big_cx` /
  `big_cy` and `big_breath` to actors.asm every tick.

## Load City dialog (ovr-loaddlg)

- Player saves are SEQ files `<NAME>.SIM` (NAME up to `CITY_FILENAME_MAX` = 12,
  so 16 characters with the suffix). ovr-disk appends `.SIM` in
  `odv_copy_filename` (also used for the existence check and the scratch
  command); the save field no longer accepts `.`. Scenario loads
  (`DAL_SCENARIO`) still use the exact name (`SCN-*`).
- Disk menu "Load City" sets `ui_request` = `UI_REQ_LOADDLG` (slot
  `OVL_LOADDLG` 4, Attic `$08109000`). The dialog reads the directory through
  the KERNAL (`OPEN 2,8,0,"$"` in the kio window), keeps the `*.SIM` names
  (max 64, sorted) and shows 8 rows with a scroll bar. Load stores the bare
  name in `current_city_filename`, `disk_auto_load` = `DAL_PLAYER` - 1 and
  `ui_request` = `UI_REQ_DISKLOAD`; lowram `_sth_diskload` increments
  `disk_auto_load` (scenario requests leave it 0 -> `DAL_SCENARIO`) and enters
  ovr-disk, whose `odv_auto_load` loads `NAME.SIM` and shows "Loaded" / the
  load error.
- Its list / frame / scroll-bar / button chars are built at open time in the
  graph window's char block (`GRAPH_CHAR_BASE`, 215 physical chars at
  `DBL_CHAR_ADDR + GRAPH_CHAR_BASE * 128`); ovr-graph rebuilds that block on
  every open, so the two never conflict.


## Zone variants (display only)

- **What**: developed zones are drawn from several pictures per tier instead of
  one. The map encoding, the save format and the sim are unchanged: a cell is
  still `RES_HOUSE` / `APT` / `IND_HEAVY` / `COM_HEAVY_CELL_FIRST` + position.
  `render.asm` `zv_char` (called by `cell_to_char`) picks the look:
  - tier = (value - `RES_HOUSE_CELL_FIRST`) / 9: 0 houses, 1 apartments,
    2 industrial, 3 commercial; pos = the rest (dy*3+dx); the zone origin is
    the cell minus `offset_to_dx/dy[pos]`.
  - band 0..3 from the layer block of the origin (`((x+1)>>2)+1`, like
    `lv_growth_scale`) against `zv_thr[tier]`: land value for houses and
    industry; people density (`LYR_DENS`) + land value / 4 for apartments and
    commercial (crime and pollution pull land value down downtown, density
    finds the core).
  - choice 0..3 = `(T[(x + T[y & 15]) & 15] + x/16 + y/8) & 3` on the origin
    (`zv_hash` = T; neighbours at pitch 3..8 match ~25% of the time).
  - slot = `zv_band[tier*4 + band] + choice`; char = `zv_slot[slot]` + pos.
    Houses work per cell: every cell is a one-char lot hashed on its own
    coordinates, and pos is not added.
  A zone's look changes only when its band does (the layers are recomputed at
  month end, and by ovr-disk after a load), so it "evolves"; a save / load
  round trip of METROPOLIS redraws identically.
- **Art**: `tools/art/gen_zonevar.py` (run it, or `gen_zones.py`, which calls it;
  it reuses gen_zones' Pic helpers, palette 64.. and light; new colours were
  appended to gen_zones' palette). 19 pictures: apartments walk-ups, garden
  apartments, condos, twin towers, tower; industry factory, tank farm,
  container yard, warehouses, light works; commercial gas station, diner +
  motel, strip mall + cinema, supermarket, shopping plaza, shopping mall,
  hotel / department store, office park, skyscrapers. 16 house lots, cheap to
  rich (shack .. estate). Each tier lists its pictures cheap -> dear and a band
  takes 4 consecutive entries (`BAND_START`; `DUPS` repeats a picture without
  new chars).
- **Memory**: a picture needs 9 contiguous doubled chars (128 B each), a lot one.
  Region G is the tileset's four old tier blocks (chars 293..328); the rest is
  the disk asset `zonevar` (151 chars), KERNAL-loaded at boot into Attic
  `$08010000`, and doubled by `boot_expand_chars` into regions A (ids
  965..991), B (ids 995..1023), C `$12300`, D `$15800`, E `$1D980`, F `$0F800`
  (table `ZV_REGIONS`, overflow `.cerror`s in `shared/zonevar_art.asm`).
  Chars outside the ids-below-1024 block get ids through `ZV_ID(addr)`: bit 15
  set, so `set_fcm_char16` takes its airport path, whose 16-bit code =
  id*2 + (`DBL_AP_CODE` - `AIRPORT_CHAR_BASE`*2) lands on the address. The
  loader's wait-screen black char moved from `$5EFC0` to `$0FFC0`.
- **Resident space**: `world_gen.asm` (boot / New City terrain, ~1.4 KB) moved
  into `ovr-newcity` behind a jump vector (`WORLDGEN_VECTOR` = `$A003`); main
  loads ovr-newcity before `city_init` at boot, and New City already runs from
  it. `worldgen_rng` stays resident (city.asm; ovr-sim / ovr-sim2 seed from it).
  `cell_to_char`'s tree .. debris checks are one table (`ctc_rng_*`).

## Zone passes overlay, 255-zone registries, density tiers, save format 2

- **ovr-zones** (slot `OVL_ZONES` 5, Attic `$0810A000`): `src/zone_growth.asm`,
  the R / I / C month-end passes, the per-cell development passes, the
  traffic recompute and `lv_growth_scale` (moved out of population.asm and
  landvalue.asm; ~3.3 KB of resident RAM freed). Entered through
  `zones_call` (population.asm; Y = `ZN_*` jump-table offset, A / X passed
  through), no write-back: all its scratch is per call. The registries, the
  gate helpers ovr-sim calls by address (`is_zone_powered_at_tmp`,
  `compute_road_side_mask`), `traffic_ptr_into_map`, `traffic_init` (now a
  DMA fill) and `offset_to_dx/dy` stay resident.
- **After a load / New City** the lowram fix-up hook runs ovr-sim2's fix-up,
  then `ZN_AFTER_LOAD`: traffic, then `landvalue_recompute` and
  `demand_compute` (ovr-disk no longer rebuilds the layers: once only,
  because land value feeds on last month's crime).
- **Registries**: `ZONE_POP_MAX_COUNT` = 255 R, C and I (5 bytes a slot,
  1,275 bytes per kind); police / fire `SERVICE_MAX_COUNT` = 128.
  `city_zone_can_place` refuses a zone whose kind is full.
- **Density tiers**: `zone_grow_capped` holds each zone to the capacity of
  its band (`zone_band`: R / C people density + land value / 4 against
  40 / 66 / 92, I land value against 64 / 82 / 98, as render.asm `zv_thr`);
  R / C caps 400 / 800 / 1300 / 2000, I 1000 / 1150 / 1300 / 1500. Above the
  cap a zone loses `DENSITY_SHRINK` (40) a month down to it.
- **Save format** (`SAVE_VERSION` = 1, reset: old saves need not load): zone
  registries at 255 slots each, then after the graph history the resident
  `save_block` (news.asm: eval / disaster bytes, mayor name in thin text, city
  name in ASCII), then ovr-sim's state (54,357 bytes). METROPOLIS and the
  scenario files carry city names (EMBERTON, RIVERBEND, ...), no mayor.

## Frame budget: sliced month end, spread power flood, partial redraws

Real HW reads Attic (HyperRAM) slower than the emulator, so long single-frame
jobs showed as stutter (`DEBUG_RASTER` = 1 in platform.asm paints the border
red while the main loop works; a fully red border is an overrun).

- **Sliced steps** (`clock.asm`): a step works until `frame_time_left`
  (9-bit raster past `CT_DEADLINE_LINE` = 160; the frame's work starts at
  ~256) says stop, always doing at least one unit; it hands its place back
  with `ct_slice_again` / `ct_keep_going` (A = resume point -> `ct_resume`,
  sets `ct_again`) and `_ct_phase` runs the same step next frame. A finished
  step leaves `ct_resume` = 0; the roll-over clears it too. Sliced: traffic
  steps 0-2 (origins left), `lv_sample_pass_sliced` / `lv_blur_sliced`
  (block row), R / I / C passes (registry index), finance map scan (page),
  ovr-sim `sim_monthly` map walk (row; `sim_monthly_all` holds the news and
  sim2 until it is done). The one-shot forms (`traffic_recompute`,
  `lv_blur`, `lv_sample_pass`, after a load) run to the end.
- **Traffic** (`zone_growth.asm traffic_step`): scattered, not gathered --
  each active origin adds 1 (to `TRAFFIC_LEVEL_MAX`) to the road cells in its
  radius-8 diamond, into the scratch array `ATTIC_TRAFFIC_NEW_PHYS`
  (`$08610000`), DMA'd over the live array by step 3. Same values as the old
  per-road-cell count (checked against it); ~50x cheaper on METROPOLIS.
- **Power** (`power.asm`): `power_cell_class` (256 bytes, rebuilt per
  recompute): `PCC_NODE`, `PCC_ORIGIN`, `PCC_BLINK`, `PCC_SPECIAL`. The
  flood stack holds the cell offset (4 bytes an entry). `power_update`
  spreads the flood over frames (`pwr_busy`; POWER_STACK_PTR parked in
  `pwr_sp_save`), waits while the mouse button is down, and
  `power_flush_if_dirty` restarts and finishes a flood in progress. The
  capacity pass is skipped when R + C + I registries <= capacity. The flood
  counts powered stadium / seaport / airport origins (`pwr_special_*`);
  `demand_count_special` copies them instead of scanning the map.
- **Redraws**: the 8-frame traffic animation redraws only the visible
  `ROAD_CELL_H` / `ROAD_CELL_V` cells (`render_traffic_step`), not the whole
  view; the blink scan tests `PCC_BLINK`; the R/C/I meter is rebuilt only
  when a bar height changes (`dm_drawn_h`).
