# Minimap window

Optional, non-modal window showing the whole city (120x100 tiles) with a rectangle for
the current viewport. One pixel (one colour) per tile, taken from the tile's top-left map cell:
a 1:1 cell map (240x200 px) would not fit on the 320x200 screen. Source: `src/minimap.asm`.

## Use
* Toggle: rail slot 15 (bottom-right button, the old "?" placeholder), icon = tiny map with a viewport frame.
* Click (or hold and drag) inside the map area: the view jumps so that spot is centred.
* Title bar: drag the window (moves in whole-tile steps). The small button at the left end of the
  title bar toggles the pin (a pinned window cannot be dragged); the X at the right end closes it.
* Title label (`MAP` by default, window columns 3..13): click to cycle the data overlays
  MAP, ZONES, POWER, TRAFFIC, POLLUTION, CRIME, LAND VALUE, POLICE, FIRE COVER (`mm_mode`
  0..8). Modes 1..8 are drawn by `src/overlays/ovr-mmap.asm` (streamed into `$A000`
  through `mmap_ovr_call`, read-only), which also writes the label into `mm_title`.
  The block layers (pollution .. fire cover) use one heat scale: dark grey = 0, green < 64,
  yellow < 128, orange < 192, red; water always stays blue.
* Closing redraws only the map tiles that were under the window (`minimap_restore_rect`).
* While the pointer is over the window the map-cursor sprites are hidden and clicks never
  paint the map, even if a press that started in the window ends outside it.

## How it fits the existing code
* `render_viewport` skips the tiles covered by the window; `render_frame` calls
  `minimap_after_viewport` / `minimap_update` at its end.
* Popups (`overlay_active`) stay modal: the minimap does nothing while one is open, and
  re-stamps itself afterwards (popup close marks the view dirty).
* `MINIMAP_PAUSES_SIM = 1` (top of `minimap.asm`) freezes the simulation clock while the
  window is open, like a popup does. Default 0 (the sim keeps running).

## Cost
* Chars: 3 glyphs (pin up/down, close) + 208 content chars (ids 368..578), see `ui_tile_layout.asm`.
* The minimap bitmap is rebuilt one tile row at a time, at most every `MM_MIN_FRAMES` frames,
  when something changed, and at least every 64 frames (`MM_REFRESH_MASK`).
* Colour table: `mm_color_tab` (assembly-time, from the cell value ranges documented in `docs/TILE_RULES.md`).
