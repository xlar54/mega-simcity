# MEGA-SimCity — Known Issues / TODO

Tracking known issues. Severity from the code review; line numbers are on
`master` and may drift as the code changes — re-grep if they look off.

## High

- [x] **POT read spin-forever fixed.** `mouse_read_pot_x` / `mouse_read_pot_y`
      now cap the stable-read retries at `MOUSE_POT_READ_TRIES` ($20) and fall
      back to the previous sample (that axis registers no movement) instead of
      looping forever inside the `sei` section.

## Medium

- [x] **Spacebar down-scroll diagnostic removed.** Was in `input_poll`
      (`input_space_held` intercept) forcing `INPUT_MOVE_DOWN` on held space and
      blocking the normal space-to-paint path. Removed the intercept, the
      `input_space_held` routine, and its scratch vars; keyboard space now
      reaches `_ip_paint` via the key queue.

- [x] **Disk loads retry forever on failure.** Every boot asset now goes
      through `boot_kload` (`src/assets.asm`): three attempts, then a red
      border and "DISK ERROR LOADING <name>". `mega-simcity` itself is loaded
      the same way (into Attic, early, while the splash is up); the `$1600`
      trampoline only DMAs it into place.

- [ ] **UI tile index file is ignored by the loader.** The index exists in
      `src/assets/ui_tiles.asm` (~line 40), but the runtime loader DMAs using
      hard-coded compile-time offsets in `src/assets.asm` (~line 200). Works
      today, but undermines the index and will break when tiles become
      variable size.
      *Fix:* have the loader actually read the index.

## Low

- [x] **World-gen seed is fixed at `$ACE1`.** *Done (better-worldgen):*
      `world_gen_seed` mixes the MEGA65 RTC (`$D710-$D715`), both CIAs' TOD
      clocks and timers and the raster into a 32-bit LFSR state at every boot.
      `WORLDGEN_FIXED_SEED = 1` in `src/world_gen.asm` switches back to the
      constant `WORLDGEN_DEV_SEED` for reproducible test maps.

- [ ] **Map save-file format version + migration hook.** When load/save lands,
      stamp a small header on the saved map (magic + format version + zone
      encoding flag). The bit-7 zone-literal encoding was retired in c191d14;
      any save written before that has zone cells like `$A0` / `$A9` / `$B2`
      that today's `cell_to_char` would route through `_ctc_unknown` (i.e.
      render as water-TL). Loader can either reject old saves with a clear
      message or convert literal-zone cells to `ZONE_CELL_FIRST + offset` on
      the fly. No existing saves today; add this before the LOAD/SAVE icons
      get wired to actual disk I/O.

- [x] **Toolbar slot-0 redraw workaround removed.** Root cause was the 45GS02
      `stz` bug (stores Z, not zero) corrupting render/loop counters. After the
      codebase-wide `stz` -> `lda #0`/`sta` fix, slot 0 renders correctly and the
      redraw-after-loop hack in `toolbar_render` is gone.

## Encoding ceilings (scaling, guarded today)

Both are guarded by `.cerror` lines (see `src/platform.asm` and
`src/shared/ui_tile_layout.asm`); the build will fail with a pointed message
when we cross either limit.

- [x] **`cell_to_char` returns an 8-bit char id.** Done: `render_draw_tile`
      writes through `set_fcm_char16` with `snc_char_hi` (the airport's art
      lives at char 1548+ in bank 5).

- [x] **Map-cell `$80` zone-literal collision.** Gone: the bit-7 encoding was
      retired and zones are ordinary values (126..152).

- [x] **The one-byte map cell is nearly full.** Done with option (a), the
      building layer (platform.asm BUILDING LAYER, MEMORY.md "Building layer
      and save format 1"): stadium, seaport, coal, nuclear, park, police and
      fire use 2 map values each (origin / body) and keep their footprint
      position in the Attic side plane `ATTIC_BLDG` (was `ATTIC_APAUX`), which
      the airport shares. Freed 76 values: 32..59, 75..94, 177..197,
      236..242 (67..70 were already free; 247..254 stay reserved for the
      airport). A new fixed-footprint building costs 2 values plus a
      structure-table row. Save format reset to version 1.

- [ ] **Resident RAM is nearly full.** Main ends at `$9FAF` (about 80 bytes
      before `$A000`) and the lowram segment at about `$1EE8` (about 23 bytes
      before `$1F00`). New resident features should go into overlays, or free
      `$0200-$15FF` the way the template's `kst_low_take` does.

## Save / load

- [~] **In-game KERNAL I/O hardening for real hardware.** Done in code:
      `kio_enter` / `kio_leave` (`src/lowram.asm`) restore the boot `$01` /
      `$D030` captured at `main_entry`, the KERNAL keyboard DDRs and IRQs-on
      around every `ovr-disk` KERNAL call. **Still needs a save / load test on
      a real MEGA65** (SD card and, if available, a real drive).

- [x] **Save error reporting.** `odv_do_save` returns an error for OPEN /
      CHKOUT failures and for drive errors 20+ (read from channel 15 after
      CLOSE); the result popup says "Save Error" and keeps the old filename.

- [x] **Load.** (Done in `ovr-disk`.) Symmetric overlay that reads a save file back into the map +
      funds + clock state. Same architecture as save (loaded from disk into
      Attic at boot, DMA'd to $A000 on demand, drives its own modal loop).
      Needs a filename picker that reads the disk directory rather than
      typed entry.

## Feature gaps (stage 2 follow-ups)

- [x] Stadium / seaport / airport are buildable and drive demand caps; news bar
      asks for them; industrial tax; police need power; meter refreshes after
      a disk load; city evaluation window (`E`).
- [~] **Bigger footprints.** Stage 4 made the airport 6x6 cells, stage 5 8x8,
      stage 6 16x16 (art through an Attic side plane, so it is no longer
      limited by its 12 cell values). Still open: classic SimCity uses
      4x4 tiles (8x8 cells) for stadium/seaport. Here they reuse the park
      (4x4 cells) and coal-plant (3x4 cells) cursor shapes. Map values are no
      longer the limit (the building layer uses 2 per building whatever its
      size, see "Encoding ceilings"); a bigger footprint now needs art chars,
      a cursor shape and a plane position below 256.
- [~] **Airport / seaport extras.** Planes take off from a powered airport and
      ships sail out of a powered seaport (`src/actors.asm`, sprites 6 / 7). Still no crashes or flight paths;
      seaports do not need a coastline orientation; no stadium game-day traffic.
- [~] **Evaluation history.** Stage 4 adds the history graphs (112 months
      of R/C/I, crime, pollution, cash), saved with the city since v8 (stage
      5), and (v11) the evaluation shows the score change since the last year end;
      `eval_pop_year` and `eval_score_last` are saved.
- [x] **Top-strip button for the evaluation.** (stage 4: report-card icon) It opens from the `E` key only;
      a 2x2 icon in the top strip would match the other popups.
- [x] **Save/load in the xemu harness.** Stage 4: the test ROM stubs OPEN /
      CLOSE / CHKIN / CHKOUT / CLRCHN / CHRIN / CHROUT against one in-memory
      file in Attic. A v7 save -> change -> load round trip and a v6 file with
      an old 3x4 airport both passed then (old versions no longer load since
      the format-1 reset). A check on a real drive / SD card is still worth
      doing.

## Stage 3 follow-ups (disasters, minimap overlays, funding)

- [x] Minimap data overlays (click the minimap title), fire / flood /
      tornado / earthquake, fire coverage from powered fire stations, budget
      funding sliders with police / fire strength scaling and road / rail
      wear, news-bar goto.
- [x] **Riot and monster disasters.** (stage 4)
- [x] **Random disasters** with the RANDOM toggle in the picker (stage 4).
- [x] **Monster is one cell.** A 16x16 sprite (actor slot 0) now follows it.
- [x] **Fire engines / visible fire-fighting.** A fire truck (actor slot 1)
      drives from the first fire station to the first fire, one cell per sim
      tick, and fires within one cell of it go out.
- [x] **Disaster cleanup refreshes.** (stage 4: `reorient` / `reorient_cell`
      in ovr-sim after every wrecked footprint or cell, wear included.)
- [x] **Disaster state is saved** (v11): ovr-sim's state block at
      `SIM_STATE_ADDR` plus `disaster_active` / `disaster_pending` go in the
      file, so fires, floods and tornadoes carry on after a load.
- [ ] **Funding is per-service, not per-month.** The sliders change what the
      year-end bill pays; the monthly running total in finance.asm is still the
      full request.
- [~] **Traffic overlay is road-only and coarse** (5 levels from the existing
      per-cell traffic snapshot). Traffic now feeds pollution: the land-value
      sample pass adds level * `LV_TRAFFIC_POLL` per sampled road cell.
- [ ] **The minimap data overlays are rebuilt every 64 frames from the
      overlay** (DMA 4 KB in + one pass); fine today, but it is the first
      thing to optimise if the frame budget gets tight.

## Stage 4 follow-ups

- [x] **Graph history is saved** (stage 5, save v8 trailer).
- [ ] **New City reuses the world generator seed path**; there is no map
      preview or "generate again" button as in classic SimCity.
- [ ] **Difficulty does not scale costs** (only starting funds, demand via
      the effective tax and the random-disaster chance).
- [ ] **Resident headroom is small**: after stage 6 about 785 bytes below
      `$A000` (code ends near `$9CEE`) and about 770 bytes left in low RAM
      (`$1BFF-$1EFF`; the airport cursor moved to the bank-5 asset). Bank 5
      above `$5B500` (after the airport chars) is free for more art. Further
      growth should go into overlays first.

## Stage 5 follow-ups

- [x] **Month-end freeze.** The ~33-frame stall is now 16 steps of 1-4
      frames (`ct_phase_step`), traffic walks the map linearly, and long loops
      latch mouse presses so a short click is not lost.
- [x] **Scenarios** (six, from NEW CITY -> SCENARIO...), WIN / LOSE window,
      scenario state and graph history in save v8.
- [ ] **Scenario cities share one map spot.** All six were grown by a test
      script on the fixed test terrain in the same corner with similar zone
      grids; hand-built cities with their own terrain (a real river town for
      FLOOD, a port for MONSTER) would make them more distinct.
- [ ] **Scenario balance is a first pass.** Targets were set from a
      do-nothing run in the emulator so that waiting loses: FIRE falls to
      ~15,600 (goal 20,000), FLOOD grows to ~27,900 (goal 30,000; the flood
      does little damage), MELTDN ends near 20,900 (goal 24,000), MONSTER
      near 21,700 (goal 24,000), CRIME drifts down to ~57 (goal under 50),
      TRAFFIC stays at 93% (goal under 60). Not play-tested by hand.
- [x] **Airport 8x8** with a 64x64 cursor; save v9; v4..v8 airports are
      converted on load (tested: v8 6x6, v6 3x4 incl. a shifted rebuild).
- [x] **Zone art redrawn** top-down (`tools/art/gen_zones.py`).
- [x] **Airport 16x16** (stage 6): X runways, terminal, gates, tower,
      hangars, parking; save v10 converts 3x4 / 6x6 / 8x8 airports (tested:
      v9 two airports -> one rebuilt, one boxed in -> rubble; v8 6x6 and v6
      3x4 in the open -> rebuilt; v10 save -> New City -> load round trip).
- [x] **Airport runways re-angled** (stage 7): main runway ~12 deg, shorter
      crosswind at ~35 deg crossing near the west end, parallel taxiways;
      buildings re-placed clear of the runways (art only, 211 chars, no code
      change; v10 reload + minimap re-tested).
- [ ] **Airport side effects at 16x16.** Every airport cell still counts as
      factory-strength pollution in the land-value pass, so the bigger
      footprint pollutes a bigger area; only the origin counts for demand.
      A partly destroyed airport (tornado / monster) keeps its art, but a
      save of one whose origin was destroyed loads with plain grass in the
      remaining cells.
- [x] **Density tiers** (feature/density). A zone's capacity follows the
      same 0..3 band the zone pictures use (zone_growth.asm zone_band): R / C
      400 / 800 / 1300 / 2000 by people density + land value / 4, I
      1000 / 1150 / 1300 / 1500 by land value; a zone whose band falls shrinks
      40 a month towards its cap. The pictures were already per band (zone
      variants), so the cell encoding is unchanged.
- [x] **Zone registries 255 per kind** (was 128; save format 2). The month-end
      zone passes moved into the ovr-zones overlay to pay for it. Placement is
      refused (red cursor) once a kind's registry is full.
- [ ] **TRAFFIC goal and the traffic model.** Traffic is "active zones within
      8 cells" (capped at 4), not trips over a network, so the cleanup goal
      is about thinning dense blocks rather than adding capacity; there is
      no mass transit. A real trip model would make it play like the classic
      scenario.
- [ ] **No scenario intro text or news.** The picker shows the goal line only;
      the disaster announces itself on the news bar as usual.
- [ ] **Year-end budget during a scenario** still opens as normal (the
      deadline window waits until it is closed).

## Rail (deferred work)## Rail (deferred work)

- [ ] **Axis-aware neighbour classifier for *_POWER and *_ROAD crossings.**
      The shared engine treats any cell in `[ln_first, ln_last_p1)` plus the
      two `ln_extra_*` slots as a connection regardless of which cardinal/
      diagonal direction the scan came from. That's fine for the cardinal
      cases (a road N of a `RAIL_H_ROAD` is correctly seen as a road) but
      sloppy for diagonals -- a `RAIL_V_ROAD` at the NE corner would still
      count as a "road at NE" for the parallel-run drop test even though
      its road segment runs E/W, not N/S. The road+power crossings already
      have the same axis-naive sloppiness. Per-direction classifier in
      `linear_net.asm` would close it for all four crossing kinds.

- [ ] **Rail maintenance.** Rules give $4/tile/year for land rail, $10/tile
      for tunnels. We don't have any maintenance accounting yet; queue with
      the broader yearly-tick simulation work.

- [ ] **Distinct rail-build sfx.** `_cps_rail*` currently reuses
      `audio_road_build` (a quick blip) as a placeholder.

## Deferred (scaling)

- [ ] **Stream tiles from Attic when char RAM fills up.** Today every tile is
      DMA'd resident into char RAM at boot (`tiles_load` / `ui_load`,
      `src/assets.asm` Stage 2). Bank 4 holds 64KB / 64 = ~1024 chars; only ~174
      are used, so there's lots of headroom. The VIC-IV **cannot** fetch glyphs
      from Attic, so once the art outgrows the resident budget, keep the master
      library in Attic and DMA only currently-needed tiles into a char-RAM cache
      on demand. The `bank 5 -> Attic -> char RAM` hop already exists for exactly
      this; don't build the cache/eviction logic until needed.
      *When implementing:* add a per-asset index — `id`, `width_chars`,
      `height_chars`, `size_bytes`, `attic_addr`, `attic_bank`, `attic_mb` — to
      describe each tile for the on-demand DMA. (Related: the Medium item about
      the loader ignoring the UI tile index.)

## World map & simulation (planned)

Target map is the classic/Amiga SimCity size: 1920x1600 px = **120x100 tiles**.
At this project's 8x8 cell resolution (1 tile = 2x2 cells) that's **240x200 =
48,000 cells**, 1 byte/cell = **~47 KB**. (Today's map is 64x32 tiles = 128x64
cells = 8 KB, currently `city_cells` at the end of `main.asm`. Superseded:
the map is now 120x100 tiles in Attic, see `MEMORY.md`.)

- [ ] **Phase 1 — full world map in Attic (start here).** Move the cell array to
      Attic and grow it to 240x200. Proposed layout: tile/asset library stays at
      Attic start (`$08000000`, MB `$80`, 2 MB reserved); world map at **Attic +
      2 MB = `$08200000` (MB `$82`)**, on a clean megabyte boundary.
      *Access:* the CPU can't reach Attic with normal addressing, so rewrite
      `city_cell_ptr` and the paint/render reads to use 45GS02 32-bit indirect
      addressing (`lda [zp],z` with a 28-bit base) instead of the current 16-bit
      zp-indirect. The renderer is dirty-flag based (~864 cell reads on a full
      viewport redraw, only on scroll/paint), so direct 32-bit Attic access is
      fast enough — no DMA-window cache needed unless profiling says so. If it
      ever is needed, that's the same "Attic master + chip-RAM working window"
      pattern as the tile-streaming item above.

- [ ] **Phase 2+ — simulation overlay layers.** *(Partly done: pollution,
      people density, land value, crime and police coverage are in
      `landvalue.asm` on a 60x50 block grid in Attic, feeding zone growth;
      R/C/I demand valves + meter in `demand.asm`; Sim messages in `news.asm`.
      Fire coverage and minimap overlays are in (stage 3). Still open:
      rate-of-growth, traffic pollution.)* Derived from the main map,
      mostly **coarser** resolution and **recomputed each sim tick** (scratch, not
      save state), so they're small (~20 KB combined) and are good candidates for
      **chip RAM** (fast direct access) rather than Attic. Bring online as the
      RCI growth model is built:
      - **Power grid** — flood-fill from plants along conductive tiles; zones
        won't develop unpowered. Full tile res, bitmap (~1.5 KB). *Needed first,
        alongside zones/roads.*
      - **Population density** — half res (60x50, ~3 KB); feeds traffic, crime,
        growth.
      - **Traffic density** — half res; high traffic suppresses desirability,
        drives road/rail demand.
      - **Pollution** — half res; from industry, traffic, coal plants; lowers
        land value & desirability.
      - **Land value** — half res; distance-to-center + terrain (water/parks
        raise) minus pollution/crime; drives R/C growth.
      - **Crime** — half res; rises with density, falls with police coverage +
        land value.
      - **Police / fire coverage**, **rate of growth** — eighth res (~15x13,
        <1 KB each); station effect radius / growth indicators.
      Core feedback loop: pollution + crime + traffic pull land value down/up ->
      land value + power + RCI demand decide zone growth/decline -> growth feeds
      population density -> density regenerates traffic and pollution.

## Power plant simulation (planned)

The power flood-fill is in (`src/power.asm`); these extend it.

- [x] **Plant power-output capacity (v1, raster-order).** Per-row `struct_output`
      is in the descriptor table; `power_recompute` sums it across post-prune
      origins into `total_power_capacity` and `power_apply_capacity` does a
      raster scan that zeros each zone's power-array cells once the running
      tally has exceeded the cap. Pooled across plants on the network.
- [ ] **Power-output capacity v2: pick by flood order, not raster order.** Raster
      keeps top-left zones powered and drops bottom-right -- feels wrong vs
      "drop the zones farthest from the plant." Record zones in flood mark-order
      (e.g. into an Attic list as `power_try_cell` marks them) and trim the tail
      instead of doing a raster pass. Random is another option if a deterministic
      visual ranking isn't worth the bookkeeping.

- [x] **Plant failure (stage 4).** At 0 years left a coal plant is removed
      (news); a nuclear plant melts down (fallout, `RADIATION_CELL`). Aged
      art is still open. Original note:
- [ ] **Plant aging + failure.** Track a per-plant age (game-months since
      placement) alongside `plant_origin_x/y`; once it exceeds a lifetime
      constant the plant stops seeding the flood. Coal ~50 game-years, nuclear
      ~80. Nuclear "meltdown" is a more dramatic failure (clears surrounding
      cells / triggers a disaster event) -- coal just goes dark. Plant tile art
      could progressively swap to an "aged" variant near end-of-life as a visual
      warning. Needs `clock.asm` -- already in.

## Resolved this session

- [x] **45GS02 STZ bug (the big one).** `stz` stores the Z register, not zero
      (see `.claude/CLAUDE.md`). Replaced every `stz` with `lda #0`/`sta`. Root
      cause of the selector "following the mouse" (the left-click edge never
      cleared, so the toolbar handler ran every frame) plus latent counter/flag
      corruption (render loops, tile compute, dirty flags).
- [x] **Sprite alignment.** `SPRITE_SCREEN_X` was 40; correct is 24 (standard
      sprite-X for the screen's left edge). Pointer, map cursor, and selector now
      align to the screen and to clicks.
- [x] **Map / toolbar layout.** `MAP_OVERLAP_LEFT_COLS = 0` so the map starts
      after the toolbar; chrome (`render_ui`) is drawn on top of the viewport.
- [x] **Selector finalized.** Sprite 2 moves only on a confirmed toolbar click,
      sits on the selected tool, is black, and uses a dedicated 17px-wide
      `sprite_selector_shape` (sprite 1 keeps the 16px box).
- [x] **Module split.** `sprites.asm` (all sprite hw/positioning), `viewport.asm`
      (map geometry/scroll), `toolbar.asm` (button render + click->tool), with
      region dispatch in `main.asm`; `mouse.asm` is now the device driver.
- [x] **Temp diagnostics removed.** Cyan selector -> black; border click-test gone.

## Sprite contract (reference)

- Sprite 0 — mouse pointer (positioned in `mouse_position_pointer_sprite`,
  `src/sprites.asm`).
- Sprite 1 — yellow map cursor block (`mouse_position_block_sprite`, 16px box).
- Sprite 2 — toolbox selection block (dedicated 17px `sprite_selector_shape`);
  positioned by `sprite_position_selector` in `src/sprites.asm`, called only
  from `sprites_init` (startup) and `toolbar_handle_click` (a confirmed
  left-click in the toolbar band). Never moves on hover.
