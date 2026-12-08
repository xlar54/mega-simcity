# MCTS tileset file format

A tileset file holds a palette and a set of tiles drawn in MEGA65 full-colour
(256-colour) characters. It describes itself: a program can read the file and
know each tile's size, name and colours without knowing which game it belongs
to. The tile editor (TILE-EDIT) and the game both read and write this format.

Version 1.

## On disk

The file is saved as a PRG, so the KERNAL puts a 2-byte load address in front
of it. Writers put `$00 $00` there. Those two bytes are not part of the format:
every offset below counts from the byte after them (the `M` of `MCTS`).

The whole file, without the 2 PRG bytes, must be no larger than 65,534 bytes,
so that a single KERNAL load can bring it into one 64 KB bank. A game may set
a smaller limit of its own.

## Layout

The file has four parts, in this order:

| Part | Size | Starts at |
|---|---|---|
| Header | header length (64 in version 1) | 0 |
| Tile table | 16 × tile count | header length |
| Palette | 3 × colour count | header length + 16 × tile count |
| Character data | 64 bytes per character, to the end of the file | palette start + 3 × colour count |

Readers must use the header length field to find the tile table, not a fixed
64, so that a later version can add header fields.

### Header

| Offset | Size | Field | Notes |
|---|---|---|---|
| 0 | 4 | ID | `MCTS` (`$4D $43 $54 $53`). A file without it is not a tileset. |
| 4 | 1 | Version | 1. |
| 5 | 2 | Header length | 64. Where the tile table starts. |
| 7 | 1 | Character format | 0 = full-colour, 64 bytes per character. Other values are reserved. |
| 8 | 12 | Tileset name | PETSCII, padded with spaces. |
| 20 | 1 | Colour count | Number of palette colours, counted from colour 0. 1–255, or 0 for 256. |
| 21 | 2 | Tile count | Number of entries in the tile table. |
| 23 | 41 | Spare | Zero. |

### Tile table

One 16-byte entry per tile.

| Offset | Size | Field | Notes |
|---|---|---|---|
| 0 | 2 | Tile ID | 1–65535, unique within the file. 0 is never used, so a game can use it to mean "no tile". |
| 2 | 1 | Width | In 8×8 characters, 1–255. |
| 3 | 1 | Height | In 8×8 characters, 1–255. |
| 4 | 1 | Flags | Zero. Reserved. |
| 5 | 1 | Category | 0 = none. Other values are defined by each game. |
| 6 | 10 | Tile name | PETSCII, padded with spaces. |

### Palette

Three blocks, each one byte per colour: every colour's red, then every
colour's green, then every colour's blue.

Each byte has its two halves (nibbles) swapped, which is how the VIC-IV
palette registers take them: a red of `$37` is stored as `$73`. Each block can
be copied straight to `$D100` (red), `$D200` (green) or `$D300` (blue),
starting at colour 0.

A program that loads a palette of fewer than 256 colours leaves the other
colours as they were.

### Character data

Each character is 64 bytes: 8 rows of 8 pixels, one byte per pixel, each byte
a palette colour.

The tiles' characters are stored back to back, in the order of the tile table,
with nothing between them. Inside a tile, characters run left to right, then
top to bottom:

```
character = tile's first character + row × width + column
```

Nothing in the file says where a tile starts. A reader works it out by adding
up width × height for each tile before it in the table. The character data
holds exactly the sum of width × height over all the tiles.

## Rules

- **Byte order:** two-byte fields are low byte first.
- **Names** are upper-case PETSCII, padded with spaces (`$20`), so they print
  straight to the screen.
- **Unknown values:** writers set flags, spare bytes and reserved values to
  zero. Readers ignore flags and spare bytes they don't understand.
- **Versions:** adding a field in spare space does not change the version.
  Moving or changing the meaning of a field does. A reader refuses a version
  newer than it knows.
- **Tile IDs, not positions:** programs refer to tiles by ID. Tiles may be
  reordered, inserted or deleted (the editor may do all three), so a tile's
  position in the table means nothing outside the file. A game builds an
  ID → first-character table when it loads the file, and reports an ID it
  needs but can't find rather than drawing something else.
- **Character numbers are the game's business:** the file says nothing about
  where a game puts the characters in its character memory.

## Reading a file

1. Skip the 2 PRG bytes.
2. Check the ID is `MCTS`, the version is 1 or lower and the character format
   is 0.
3. Tile table at header length; palette at header length + 16 × tile count;
   character data at the palette start + 3 × colour count (with colour count
   0 meaning 256).
4. Walk the tile table keeping a running character count: each tile's first
   character is the count so far; then add width × height.
5. Check the character data is exactly 64 × that total.

## Worked example

A tileset called `DEMO` with 16 colours and two tiles:

- ID 1, `GRASS`, 1×1 characters, category 1.
- ID 2, `HOUSE`, 2×2 characters, category 4.

| Offset | Bytes | Meaning |
|---|---|---|
| (disk) | `00 00` | PRG load address, not part of the format |
| 0 | `4D 43 54 53` | `MCTS` |
| 4 | `01` | Version 1 |
| 5 | `40 00` | Header length 64 |
| 7 | `00` | Full-colour characters |
| 8 | `44 45 4D 4F 20 20 20 20 20 20 20 20` | `DEMO` and 8 spaces |
| 20 | `10` | 16 colours |
| 21 | `02 00` | 2 tiles |
| 23 | 41 × `00` | Spare |
| 64 | `01 00 01 01 00 01` + `GRASS` and 5 spaces | Tile ID 1, 1×1, flags 0, category 1 |
| 80 | `02 00 02 02 00 04` + `HOUSE` and 5 spaces | Tile ID 2, 2×2, flags 0, category 4 |
| 96 | 16 bytes | Red, colours 0–15 |
| 112 | 16 bytes | Green, colours 0–15 |
| 128 | 16 bytes | Blue, colours 0–15 |
| 144 | 64 bytes | `GRASS`: its one character |
| 208 | 256 bytes | `HOUSE`: top-left, top-right, bottom-left, bottom-right |

The file is 464 bytes, 466 on disk. `GRASS` starts at character 0 and
`HOUSE` at character 1.

## MEGA-CITY

What this game uses on top of the format:

- **File:** `tileset` on the game disk, replacing the old `tileset`,
  `bldgart`, `zonevar`, `airport` art and `palette` files.
- **Palette:** all 256 colours (colour count 0). Colours 240–247 are the
  game's interface colours; the game writes them after loading the file, so
  tile art must not use them.
- **Categories:**

  | Value | Category |
  |---|---|
  | 0 | None |
  | 1 | Terrain: water, ground, shore, trees |
  | 2 | Transport: road, rail, power lines, bridges |
  | 3 | Zones: residential, commercial, industrial and their variants |
  | 4 | Buildings: stations, power plants, stadium, seaport, airport |
  | 5 | Effects: fire, debris, traffic |
- **What an edit can change:** pixels, names, categories, the palette and new
  tiles are all fine. The game expects each tile it uses at its built-in size:
  resizing one of those stops the game at boot with "the tileset's size is
  wrong for tile N" until the code is changed to match.
- **Seaport and airport:** these are stored as whole pictures, but the game
  shares identical characters inside them. Where a character appears more
  than once, the game takes the first copy, so edit that one.

## TILE-EDIT

On the game disk: `RUN "TILE-EDIT"`, then 2 and the file name (`tileset`).

The editor runs at 640×200 with thin text. The art can be shown two ways,
which changes nothing in the file:

- **Wide** (the default): every pixel is drawn twice as wide, the way this
  game shows its art. The browser shows 8 characters a row and the grid 3×3
  characters.
- **Thin**: one hi-res pixel per pixel, the way a game drawing 640-wide art
  would show it. The browser shows 16 characters a row and the grid 6×3.

Switch with `W`, by clicking "Pixels" in the title bar, or with option 4 on
the start menu.

The right side of the screen has three layouts. Press `M`, or click the tile
ID at the left of the title bar, to go to the next one:

- **Characters** (the default): every character of the tileset.
- **Big grid**: only the tile ID on the right, so the grid can show 4
  characters across (wide) or 8 (thin) instead of 3 or 6. Clicking the ID
  there also moves on.
- **Preview**: the whole tile as it is built, right-aligned, with the
  yellow box on the character under the mouse. The grid gets the room that
  is left. Clicking a character in the preview shows it on the grid. The
  preview shows up to 24 rows, and in wide pixels up to 25 characters across
  and 256 characters in all; a bigger tile shows its top-left part.

The grid is only as wide as the tile.

| Key or action | Does |
|---|---|
| Click a character on the right | Selects the tile it belongs to |
| Click an empty slot on the right | New blank tile (as `N`) |
| Cursor keys, or the arrow buttons by the grid | Move the grid's view over a tile too big for it (the buttons show only then) |
| `W`, or click "Pixels" | Wide or thin pixels |
| `M`, or click the tile ID | Next layout: characters, big grid, preview |
| Click a character in the preview | Shows it on the grid |
| `<` `>` | Tile one character narrower / wider (up to 32) |
| `-` `+` | Tile one character shorter / taller (up to 32) |
| `N` | New blank tile, the current tile's size, the next free ID |
| `R` | Rename the tile (up to 10 characters) |
| `DEL` | Delete the tile and its characters (asks first; the last tile stays) |
| `S` | Save menu: save the tileset, or export characters or palette as source |
| `Q` | Quit |

Resizing keeps each character at its column and row. Characters outside the
new size are dropped and new ones are blank. The editor holds up to 255 tiles
and 1024 characters.
