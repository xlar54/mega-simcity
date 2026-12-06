;=======================================================================================
; MEGA-SimCity platform constants.
;=======================================================================================

; --- test switches (performance investigation) ---
DEBUG_RASTER            = 0     ; 1 = border red while the main loop works each frame
TRAFFIC_ANIM            = 1     ; 0 = no 8-frame full-view redraw for the traffic animation

BORDERCOL               = $D020
BACKCOL                 = $D021
VIC4_KEY                = $D02F
VIC_RASTER              = $D012
VIC3_CTRL               = $D031
VIC4_CTRL               = $D054
VIC4_HOTREGS            = $D05D
VIC4_LINESTPLSB         = $D058
VIC4_LINESTPMSB         = $D059
VIC4_SCRNPTRLSB         = $D060
VIC4_SCRNPTRMSB         = $D061
VIC4_SCRBPTRBNK         = $D062
VIC4_SCRNPTRMB          = $D063
VIC4_COLPTRLSB          = $D064
VIC4_COLPTRMSB          = $D065
VIC4_COLPTRBNK          = $D066
VIC4_COLPTRMB           = $D067
VIC4_CHARPTRLSB         = $D068
VIC4_CHARPTRMSB         = $D069
VIC4_CHARPTRBNK         = $D06A
VIC4_CHARPTRMB          = $D06B
VIC4_TEXTXPOS           = $D04C
VIC4_TEXTYPOS           = $D04E
VIC4_CHRCOUNT           = $D05E
VIC4_SPRXMSB9           = $D05F
VIC4_SPRPTRADRLSB       = $D06C
VIC4_SPRPTRADRMSB       = $D06D
VIC4_SPRPTRBNK          = $D06E
VIC4_SPRYMSB8           = $D077
VIC4_SPRYMSB9           = $D078
VIC4_DISPROWS           = $D07B
MEGA_KEYQUEUE           = $D610
PLATFORM_FLAGS          = $D60F   ; per Xemu author: bit5 (=$20) set = real HW, clear = Xemu
PLATFORM_REAL_HW_BIT    = $20
CIA1_PORT_B             = $DC01
CIA1_PORT_A             = $DC00
CIA1_DDRA               = $DC02
CIA1_DDRB               = $DC03
M65_POT_PORT_A_X        = $D620
M65_POT_PORT_A_Y        = $D621
M65_POT_PORT_B_X        = $D622
M65_POT_PORT_B_Y        = $D623

SPRITE0_X               = $D000
SPRITE0_Y               = $D001
SPRITE1_X               = $D002
SPRITE1_Y               = $D003
SPRITE2_X               = $D004
SPRITE2_Y               = $D005
SPRITE3_X               = $D006
SPRITE3_Y               = $D007
SPRITE4_X               = $D008
SPRITE4_Y               = $D009
SPRITE5_X               = $D00A
SPRITE5_Y               = $D00B
SPRITE_X_MSB            = $D010
SPRITE_ENABLE           = $D015
SPRITE_Y_EXPAND         = $D017
SPRITE_PRIORITY         = $D01B
SPRITE_MULTICOLOR       = $D01C
SPRITE_X_EXPAND         = $D01D
SPRITE0_COLOR           = $D027
SPRITE1_COLOR           = $D028
SPRITE2_COLOR           = $D029
SPRITE3_COLOR           = $D02A
SPRITE4_COLOR           = $D02B
SPRITE5_COLOR           = $D02C
SPRITE_16COLOUR         = $D06B    ; VIC-IV SPR16EN: bit n = sprite n is 16-colour (also VIC4_CHARPTRMB's address above: that name is wrong, $D06B holds no char pointer)

MULTINA                 = $D770
MULTINB                 = $D774
MULTOUT                 = $D778

KERNAL_SETBNK           = $FF6B
KERNAL_CHROUT           = $FFD2     ; same as BSOUT -- one byte to current output channel
KERNAL_GETIN            = $FFE4
KERNAL_SETLFS           = $FFBA
KERNAL_SETNAM           = $FFBD
KERNAL_OPEN             = $FFC0     ; in-game file open (write mode for save)
KERNAL_CLOSE            = $FFC3
KERNAL_CHKIN            = $FFC6     ; redirect CHRIN to an open file
KERNAL_CHKOUT           = $FFC9     ; redirect CHROUT to an open file
KERNAL_CLRCHN           = $FFCC     ; restore default I/O channels
KERNAL_CHRIN            = $FFCF     ; one byte from current input channel
KERNAL_LOAD             = $FFD5
KERNAL_SAVE             = $FFD8
KERNAL_PLOT             = $FFF0
KERNAL_READST           = $FFB7     ; I/O status byte (bit 7 = device not present)

; Keep runtime display buffers away from the KERNAL/DOS workspace range at
; $10000-$11FFF and the color-RAM mirror near the top of bank 1.
SCREEN_RAM              = $16000
TEXT_SCREEN_RAM         = $0800
TEXT_COLOR_RAM          = $D800
CHAR_DATA               = $40000
CHAR_CODE_BASE          = $1000

PTR2                    = $FA
PTR                     = $FC
; 4-byte zero-page pointer for the power flood-fill's Attic work stack (power.asm).
; Sits in the free $F0-$F5 block, below MAP_PTR; only used during a power recompute.
POWER_STACK_PTR         = $F0
; 4-byte zero-page pointer for 32-bit indirect access to the world map in Attic.
; Sits below PTR2 and survives set_fcm_char (which only clobbers PTR at $FC-$FF).
; Inside the KERNAL range ($90-$FA): safe only because in-game KERNAL calls
; are confined to the kio window (lowram.asm), which never holds MAP_PTR live.
MAP_PTR                 = $F6

MODE_BASIC              = 0
MODE_FCM40              = 5

; VIEW_COLS x VIEW_ROWS is the LOGICAL screen: 40x25 cells of 8x8 low-res
; pixels. Every coordinate in the game (cells, mouse, sprites, hit tests) is in
; this space.
VIEW_COLS               = 40
VIEW_ROWS               = 25

; HIRES (the game, loader and overlays): the VIC-IV runs 640x200 (H640, 80
; physical columns) so text can use thin hi-res glyphs, while all art keeps its
; low-res look. Each logical cell is drawn as TWO physical cells holding the
; art with every pixel doubled horizontally (see fcm_core.asm set_fcm_char16 /
; create_fcm_char16 and DBL_* below). Sprites are NOT switched to H640: they
; keep their 320-wide pixels and coordinates. The tile editor defines HIRES = 0
; before including this file and runs the classic 320x200 screen unchanged.
        .weak
HIRES                   = 1
        .endweak
.if HIRES
PHYS_COLS               = VIEW_COLS * 2
.else
PHYS_COLS               = VIEW_COLS
.endif

; VIC-IV FCM screen geometry. screen_mode (loaded from FCM_SCREEN_MODE) drives
; fcm_core's row stride, which is screen_mode*2 = PHYS_COLS cells per row.
FCM_SCREEN_MODE         = PHYS_COLS / 2
VIC_CHRCOUNT            = PHYS_COLS
VIC_LINESTEP            = PHYS_COLS * 2

; More than 40 physical columns needs H640 ($D031.7). Sprite X in 640 units
; ($D054.4) follows the LOGICAL width, so under HIRES sprites stay 320-based.
.if PHYS_COLS > 40
VIC_H640_BIT            = %10000000
.else
VIC_H640_BIT            = %00000000
.endif
.if VIEW_COLS > 40
VIC_SPRH640_BIT         = %00010000
.else
VIC_SPRH640_BIT         = %00000000
.endif

; Doubled char layout (HIRES). Logical char id -> 128 bytes: the left half
; (source pixels 0-3, each doubled) as one 64-byte FCM char, then the right
; half (pixels 4-7). Ids below 1024 sit at DBL_CHAR_ADDR + id*128 (banks 4-5);
; the airport's ids (AIRPORT_CHAR_BASE..) are doubled into bank 1 at
; DBL_AP_ADDR. Screen code = address / 64.
DBL_CHAR_ADDR           = $40000
DBL_CHAR_CODE           = DBL_CHAR_ADDR / 64            ; $1000
DBL_AP_ADDR             = $17000                        ; above SCREEN_RAM (4000 B)
DBL_AP_CODE             = DBL_AP_ADDR / 64              ; $5C0
DBL_AP_ADDR_END         = $1F800                        ; colour-RAM mirror starts here
; Thin hi-res text (HIRES): 128 single-cell glyphs built by the loader from the
; ROM's mixed-case character set ($2D800, C64 screen-code order: 1-26 a-z,
; 32-63 space/punctuation/digits, 65-90 A-Z), black on the panel grey. One
; glyph fills ONE physical cell, i.e. half a logical cell. Drawn by text_put
; (fcm_core.asm). THIN_FONT_ADDR is a multiple of $4000 so a glyph's screen
; code is THIN_CODE + glyph with no carry.
THIN_FONT_ADDR          = $14000
THIN_CODE               = THIN_FONT_ADDR / 64           ; $500
THIN_ROM_CHARSET        = $2D800
;
; UI text sets. Every set holds THIN_GLYPHS glyphs (ROM screen codes 0..95:
; lower case, punctuation, digits, upper case) drawn with ink pixel $FF, which
; the VIC-IV paints in the cell's colour-RAM colour (text_put writes it: the
; low nibble of colour-RAM byte 1; attribute mode is on, so inks are palette
; entries 0..15 and the high nibble stays 0). The background is baked into
; each set. The screen codes ROM text never uses (TG_*) hold frame / button /
; ledger pieces. The loader builds all four sets (boot_build_text_sets).
;   TXS_PANEL  dialog bodies, the top bar: ink on panel grey ($0C)
;   TXS_TOP    upper half of a 16 px navy bar (title bars, buttons): outline,
;              highlight, face, then ROM rows 0-3
;   TXS_BOT    lower half: ROM rows 4-7, face, shadow, outline. A label drawn
;              with TOP on row r and BOT on row r+1 sits centred in the bar.
;   TXS_PAPER  ledger paper: ink on cream, a pale blue rule on pixel row 7
; text_style = set << 4 | ink (text_put decodes it; see fcm_core.asm).
THIN_GLYPHS             = 96
THIN_SET_BYTES          = THIN_GLYPHS * 64              ; $1800
TXS_PANEL_ADDR          = THIN_FONT_ADDR                ; bank 1, $14000-$157FF
; Bank 0 $B000-$F7FF: above the overlay window, nothing in the game, the loader
; (it ends below $A000) or the in-game KERNAL I/O (kio window) uses it
; (pattern-tested across boot init, save, load, a scenario load and 5000+
; frames; see MEMORY.md). The VIC reads the RAM under the ROM / I/O mappings.
TXS_TOP_ADDR            = $0B000
TXS_BOT_ADDR            = $0C800
TXS_PAPER_ADDR          = $0E000
TXS_PANEL               = 0
TXS_TOP                 = 1
TXS_BOT                 = 2
TXS_PAPER               = 3
; Custom glyph codes (ROM screen codes thin text never draws).
TG_LCAP                 = 28        ; TOP/BOT: bar left end; PANEL: frame left edge
TG_RCAP                 = 30        ; TOP/BOT: bar right end; PANEL: frame right edge
TG_FRAME_B              = 31        ; PANEL: frame bottom edge
TG_FRAME_BL             = 64        ; PANEL: frame bottom-left corner
TG_FRAME_BR             = 91        ; PANEL: frame bottom-right corner
TG_GROOVE               = 92        ; PANEL: etched divider line
TG_MARGIN               = 28        ; PAPER: the red margin line
TG_RULE1                = 30        ; PAPER: single rule (above a total)
TG_RULE2                = 31        ; PAPER: double rule (under the net figure)
; Inks (palette entries 0..15 of the game palette).
INK_BLACK               = 0
INK_NAVY                = 1
INK_GREEN               = 3
INK_GREY                = 5
INK_AMBER               = 9
INK_RED                 = 13
INK_WHITE               = 15
INK_GOLD                = 6
; Styles: set << 4 | ink.
ST_PANEL                = TXS_PANEL << 4 | INK_BLACK
ST_PANEL_NAVY           = TXS_PANEL << 4 | INK_NAVY
ST_PANEL_GREEN          = TXS_PANEL << 4 | INK_GREEN
ST_PANEL_RED            = TXS_PANEL << 4 | INK_RED
ST_PANEL_AMBER          = TXS_PANEL << 4 | INK_AMBER
ST_PANEL_GREY           = TXS_PANEL << 4 | INK_GREY
ST_PAPER                = TXS_PAPER << 4 | INK_BLACK
ST_PAPER_NAVY           = TXS_PAPER << 4 | INK_NAVY
ST_PAPER_GREEN          = TXS_PAPER << 4 | INK_GREEN
ST_PAPER_RED            = TXS_PAPER << 4 | INK_RED
ST_PAPER_GREY           = TXS_PAPER << 4 | INK_GREY
; UI palette entries, set by the loader (boot_ui_palette) after the game
; palette; palette.asm leaves 125..255 zero, so these are ours.
PAL_NAVY                = 240       ; bar face
PAL_NAVY_HI             = 241       ; bar highlight
PAL_NAVY_LO             = 242       ; bar shadow
PAL_PAPER               = 243       ; ledger paper
PAL_RULE                = 244       ; ledger rule (pale blue)
PAL_MARGIN              = 245       ; ledger margin (red)
PAL_SHADE               = 246       ; panel frame shadow (mid grey)
PAL_INKRULE             = 247       ; ledger total rules (dark blue-grey)
PAL_PANEL               = $0C       ; the game's light grey
TOPBAR_ATTR             = $60       ; colour-RAM bold + reverse: alternate palette bank (top bar)
PAL_LIGHT               = $0F       ; white highlight
PAL_OUTLINE             = $00       ; black (pixel 0 = the black background)
COLRAM_DELTA            = $FF80000 - SCREEN_RAM         ; screen word -> colour-RAM word
; (The airport cursor + layout table move to AIRPORT_RT_ADDR, bank 1, for the
; same reason: see ui_tile_layout.asm.)
; Boot-only Attic scratch for the expansion pass (loader).
ATTIC_EXPAND_PHYS       = $8780000             ; (Attic is 8 MB: $8000000-$87FFFFF)
; Boot-only: the loader KERNAL-loads mega-simcity.prg's body here early (while the
; splash is up), and its trampoline DMAs it to LOWRAM_ADDR at the very end.
ATTIC_MAINIMG_PHYS      = $87A0000

UI_TOP_ROWS             = 3
UI_LEFT_COLS            = 4
UI_RIGHT_COLS           = 0
UI_BOTTOM_ROWS          = 0

; The visible map can overlap the static chrome by whole FCM cells. Keeping
; these as constants lets us later widen the viewport or hide the top/left UI
; chrome without touching render or mouse hit-testing code.
MAP_OVERLAP_LEFT_COLS   = 0      ; map starts after the toolbar (no left overlap)
MAP_OVERLAP_TOP_ROWS    = 2
MAP_RIGHT_MARGIN_COLS   = UI_RIGHT_COLS
MAP_BOTTOM_MARGIN_ROWS  = UI_BOTTOM_ROWS

MAIN_COL                = UI_LEFT_COLS - MAP_OVERLAP_LEFT_COLS
MAIN_ROW                = UI_TOP_ROWS - MAP_OVERLAP_TOP_ROWS
MAIN_FCM_COLS           = VIEW_COLS - MAIN_COL - MAP_RIGHT_MARGIN_COLS
MAIN_TILE_COLS          = MAIN_FCM_COLS / 2
MAIN_TILE_ROWS          = 12
MAIN_FCM_ROWS           = MAIN_TILE_ROWS * 2
; The map's top MAP_OVERLAP_TOP_ROWS cell rows sit under the top chrome and are
; never visible, so render_viewport starts here and skips the tile rows they
; cover. This keeps the map from drawing into the chrome (the bleed/tearing seen
; on scroll) so the chrome never needs redrawing over the map -- which is what
; made the menu bar flicker. Requires the overlap to be a whole number of tiles.
FIRST_VISIBLE_TILE_ROW  = MAP_OVERLAP_TOP_ROWS / 2
FCM_CELL_PIXELS         = 8
CITY_TILE_PIXELS        = 16
MAIN_PIXEL_X            = MAIN_COL * FCM_CELL_PIXELS
MAIN_PIXEL_Y            = MAIN_ROW * FCM_CELL_PIXELS
MAIN_PIXEL_RIGHT        = (MAIN_COL + MAIN_FCM_COLS) * FCM_CELL_PIXELS
MAIN_PIXEL_BOTTOM       = (MAIN_ROW + MAIN_FCM_ROWS) * FCM_CELL_PIXELS
CURSOR_PIXEL_X          = MAIN_PIXEL_X
CURSOR_TOP_FCM_ROWS     = 2
CURSOR_ROW              = MAIN_ROW + CURSOR_TOP_FCM_ROWS
CURSOR_TILE_MIN_Y       = CURSOR_TOP_FCM_ROWS / 2
CURSOR_PIXEL_Y          = CURSOR_ROW * FCM_CELL_PIXELS
CURSOR_PIXEL_RIGHT      = MAIN_PIXEL_RIGHT
CURSOR_PIXEL_BOTTOM     = MAIN_PIXEL_BOTTOM
; SPRITE_SCREEN_X is the base sprite-X for the screen's left edge. On real MEGA65
; hardware sprites render ~16px left of where Xemu puts them, so an additional
; runtime offset (sprite_x_fix in sprites.asm, set by detect_platform from the
; PLATFORM_FLAGS bit) is added when each sprite's X register is written.
; paint/hit-testing use the logical mouse coords (not SPRITE_SCREEN_X), so they
; are unaffected by the correction.
SPRITE_SCREEN_X         = $18    ; 24 = standard sprite-X for screen left edge
SPRITE_SCREEN_Y         = 50
SPRITE_X_HW_FIX         = 16     ; runtime correction added on real hardware
MOUSE_MIN_X             = $10000 - SPRITE_SCREEN_X
MOUSE_MAX_X             = (VIEW_COLS * FCM_CELL_PIXELS) - 1
MOUSE_MAX_Y             = (VIEW_ROWS * FCM_CELL_PIXELS) - 1
MOUSE_MAX_DELTA         = 24
MOUSE_MAX_Y_STEP        = 24
MOUSE_POINTER_WIDTH     = 9
MOUSE_POINTER_HEIGHT    = 15
MOUSE_POINTER_CELL_HEIGHT = 24
MOUSE_POINTER_MAX_X     = MOUSE_MAX_X - MOUSE_POINTER_WIDTH + 1
MOUSE_POINTER_MAX_Y     = MOUSE_MAX_Y - MOUSE_POINTER_HEIGHT + 1
MOUSE_START_TILE_X      = MAIN_TILE_COLS / 2
MOUSE_START_TILE_Y      = MAIN_TILE_ROWS / 2
MOUSE_START_X           = MAIN_PIXEL_X + (MOUSE_START_TILE_X * CITY_TILE_PIXELS)
MOUSE_START_Y           = MAIN_PIXEL_Y + (MOUSE_START_TILE_Y * CITY_TILE_PIXELS)
MOUSE_SCROLL_DOWN_Y     = CURSOR_PIXEL_BOTTOM - SPRITE_SCREEN_Y - MOUSE_POINTER_CELL_HEIGHT
MOUSE_SPRITE_MAX_Y      = 249
MOUSE_BUTTON_LEFT       = $10
MOUSE_BUTTON_SETTLE     = $40    ; busy-wait after DDR->input before reading
                                 ; PORT_B (R5 CIA settle for reliable reads)
MOUSE_POT_READ_TRIES    = $20    ; cap on POT stable-read retries (anti-wedge)
MOUSE_SCROLL_DELAY      = 2
MOUSE_SCROLL_LEFT       = $01
MOUSE_SCROLL_RIGHT      = $02
MOUSE_SCROLL_UP         = $04
MOUSE_SCROLL_DOWN       = $08
MOUSE_POT_PORT1_SELECT  = $7F
CPU_40MHZ_BIT           = $40

; The map is stored at 8x8-cell resolution (CELL_*). The viewport, cursor,
; hit-testing and scrolling still work in 16x16 tiles (CITY_*); a 16x16 tile is
; a 2x2 block of same-type cells, so tile (tx,ty) maps to cell (tx*2,ty*2).
; Full SimCity/Amiga map: 1920x1600 px = 120x100 tiles = 240x200 cells = 48,000
; bytes. Too big for bank 0, so the cell array lives in Attic (see ATTIC_MAP_*).
CITY_COLS               = 120
CITY_ROWS               = 100
CITY_MAP_SIZE           = CITY_COLS * CITY_ROWS
CITY_VIEW_MAX_X         = CITY_COLS - MAIN_TILE_COLS
CITY_VIEW_MAX_Y         = CITY_ROWS - MAIN_TILE_ROWS

CELL_COLS               = CITY_COLS * 2
CELL_ROWS               = CITY_ROWS * 2
CELL_MAP_SIZE           = CELL_COLS * CELL_ROWS

TILE_WATER              = 0
TILE_GROUND             = 1
TILE_ROAD               = 2     ; tool id; road map cells use ROAD_CELL_* (below)
TILE_RESIDENTIAL        = 3
TILE_COMMERCIAL         = 4
TILE_INDUSTRIAL         = 5
TILE_POWER              = 6     ; tool id for the power-LINE tool (1x1, see below)
TILE_COALPP             = 7     ; tool id for the coal power plant (3x4 structure)
TILE_NUCLEARPP          = 8     ; tool id for the nuclear power plant (3x4 structure)
TILE_INSPECT            = 9     ; pointer/inspect mode (no placement, queries the map)
TILE_DISK               = 10    ; menu action: open disk options panel (load/save)
; TILE id 11 is unused (was TILE_SAVE before LOAD+SAVE were consolidated)
TILE_RAIL               = 12    ; tool id for the rail tool (1x1, see RAIL_CELL_* below)
TILE_PARK               = 13    ; tool id for the small park (4x4 cells = 2x2 tiles, see PARK_CELL_*)
TILE_POLICE             = 14    ; tool id for the police department (4x4 cells = 2x2 tiles, see POLICE_CELL_*)
TILE_FIRESTATION        = 15    ; tool id for the fire department (3x3 cells, see FIRESTATION_CELL_*)
TILE_SPEED              = 16    ; tool id for the speed-picker top-strip button (popup-only, no map cells)
TILE_BUDGET             = 17    ; menu action: open the annual-budget popup for tax-rate adjustment
TILE_DISASTER           = 18    ; menu action: open the disaster picker popup
TILE_STADIUM            = 19    ; tool id for the stadium (4x4 cells, see STADIUM_CELL_*)
TILE_SEAPORT            = 20    ; tool id for the seaport (8x8 cells, must touch water)
TILE_AIRPORT            = 21    ; tool id for the airport (16x16 cells, see AIRPORT_CELL_*)
TILE_EVAL               = 22    ; menu action: open the city evaluation window

; Game speed enum (sim_speed) + per-speed frames-per-month. The clock uses
; these to pick the rollover threshold. Lower frame counts mean faster months.
SPEED_SLOW              = 0
SPEED_NORMAL            = 1
SPEED_FAST              = 2
FPM_SLOW                = 2250
FPM_NORMAL              = 1125
FPM_FAST                = 563
; TILE_RESIDENTIAL/COMMERCIAL/INDUSTRIAL are tool ids; on the map a zone is a
; 3x3 block of zone cells (see ZONE_CELL_* below).
ZONE_SIZE               = 3      ; 3x3 cells

CITY_TILE_TYPE_COUNT    = 7
CITY_CHARS_PER_TILE     = 4
CITY_CHAR_CURSOR        = CITY_TILE_TYPE_COUNT * CITY_CHARS_PER_TILE
; Road cells (1x1) live in a contiguous block whose cell value EQUALS its char
; index (8..14), so cell_to_char maps a road with no arithmetic and the block can
; grow (chars 21-23 are free) before it would reach the power-line chars at 24.
; Orientation is chosen from a cell's road neighbours (see city.asm road_refresh).
ROAD_CELL_H             = 8     ; horizontal
ROAD_CELL_V             = 9     ; vertical (char 8 rotated 90 deg)
ROAD_CELL_4WAY          = 10    ; roads on all four sides (plain asphalt square)
ROAD_CELL_CURVE_NW      = 11    ; connects north + west
ROAD_CELL_CURVE_NE      = 12    ; connects north + east
ROAD_CELL_CURVE_SW      = 13    ; connects south + west
ROAD_CELL_CURVE_SE      = 14    ; connects south + east
ROAD_CELL_T_N           = 15    ; T-junction, connects N+E+W (closed south)
ROAD_CELL_T_S           = 16    ; T-junction, connects S+E+W (closed north)
ROAD_CELL_T_E           = 17    ; T-junction, connects N+S+E (closed west)
ROAD_CELL_T_W           = 18    ; T-junction, connects N+S+W (closed east)
; Straight roads with a power line crossing over them (only straight H/V roads can
; cross; curves/T/4-way never do). Chosen by road_refresh when power lines sit on
; both perpendicular sides of the road -- see roads.asm road_power_ns/road_power_ew.
ROAD_CELL_H_POWER       = 19    ; horizontal road, vertical power line crossing
ROAD_CELL_V_POWER       = 20    ; vertical road, horizontal power line crossing
; Bridges: straight road over water. road_refresh leaves these alone (no curves,
; T-junctions, or 4-ways over water) and adjacent water cells treat them as
; water for shoreline-mask purposes so the shore flows under the span.
ROAD_CELL_BRIDGE_H      = 21    ; horizontal road on water
ROAD_CELL_BRIDGE_V      = 22    ; vertical road on water
ROAD_CELL_FIRST         = ROAD_CELL_H
ROAD_CELL_LAST          = ROAD_CELL_BRIDGE_V
; Neighbour direction bits used by road_refresh to choose the orientation. The
; diagonals are used to spot a parallel road running alongside (so two adjacent
; parallel roads stay straight rather than forming a junction).
ROAD_BIT_N              = $01
ROAD_BIT_S              = $02
ROAD_BIT_E              = $04
ROAD_BIT_W              = $08
ROAD_BIT_NE             = $10
ROAD_BIT_NW             = $20
ROAD_BIT_SE             = $40
ROAD_BIT_SW             = $80
; Power-line cells (1x1) occupy three of the four chars (24..26) that the old
; 2x2 power placeholder used; like roads, the cell value EQUALS its char index
; so cell_to_char needs no arithmetic. Orientation follows a cell's power-line
; neighbours (powerlines.asm) and there are no curves. A "pole" (crossarm)
; appears at every intersection. These reuse the ROAD_BIT_* direction bits.
;
; Cell value 27 (the old POWERLINE_CELL_POLE_V) is RETIRED: the cross bitmap
; for an intersection is rotation-symmetric, so powerline_refresh uses POLE_H
; for every orientation. That freed char slot 27 for popup OK button art
; (BTN_OK_TR_CHAR in ui_tile_layout.asm). Leaving 27 in the powerline range
; would be a latent collision -- a stray map cell of value 27 would render
; using char 27, which is now the popup button corner. So 27 is excluded from
; POWERLINE_CELL_LAST below; cell_to_char's _ctc_unknown sentinel catches a
; stray value 27 by drawing the blue water-TL chip.
;
; NOTE: the coal power PLANT is a separate, larger building -- these constants
; are only the wires/poles.
POWERLINE_CELL_H        = 24    ; horizontal wires
POWERLINE_CELL_V        = 25    ; vertical wires
POWERLINE_CELL_POLE_H   = 26    ; pole (crossarm) at any intersection
POWERLINE_CELL_FIRST    = POWERLINE_CELL_H
POWERLINE_CELL_LAST     = POWERLINE_CELL_POLE_H
POWERLINE_POLE_EVERY    = 4     ; every 4th placed line becomes a pole
; 3x3 zone cells: 3 zone types (R/C/I) x 9 positions at char offsets 32..58.
; Bitmaps are part of the tileset disk asset (after the base tiles) and DMA'd
; into char RAM. A painted zone cell stores ZONE_CELL_FIRST + zone_index*9 +
; position; cell_to_char (render.asm) translates the range to char ids the same
; way structures/trees/water-shore do. ZONE_CELL_FIRST + offset gives the cell
; value; ZONE_GEN_BASE + offset gives the matching char id. The TL cell of each
; zone is at offset 0 within its zone block, so is_zone_origin_value checks
; offsets {0, 9, 18}.
ZONE_GEN_BASE           = 32
ZONE_TYPE_COUNT         = 3      ; residential, commercial, industrial
ZONE_CELL_CHAR_COUNT    = ZONE_TYPE_COUNT * ZONE_SIZE * ZONE_SIZE   ; 27 distinct cells
; ---------------------------------------------------------------------------
; BUILDING LAYER (save format 1). Every fixed-footprint building (the structures.asm
; rows: coal / nuclear plant, park, police, fire station, stadium, seaport)
; spends exactly TWO map values:
;   X_CELL_FIRST  the ORIGIN (top-left) cell -- unique, so every "count / find
;                 the buildings" scan still compares one value;
;   X_CELL_BODY   every other cell of the footprint (= X_CELL_FIRST + 1).
; The cell's position in its footprint (dy*cols + dx, 0 at the origin) lives
; in the building side plane ATTIC_BLDG_PHYS (one byte per map cell, same
; offset as the map cell). cell_to_char draws struct_char_base + plane byte;
; struct_find_origin (lowram.asm) recovers the origin from it. The airport
; (16x16) uses the same plane, holding its art-char index (layout table).
; X_CELL_COUNT is the number of footprint cells = art chars (cols * rows).
; The plane is not saved: footprints are only ever placed and demolished
; whole, so ovr-sim2's fixup rebuilds it from the origins after every load.
; Before the layer each building spent one value per position (90 values for
; these seven); now 14, which freed 32..59, 75..94, 177..197 and 236..242.
BLDG_CELL_VALUES        = 2      ; map values per layered building (origin + body)
; ---------------------------------------------------------------------------
; Coal power plant: a 3-wide x 4-tall (24x32 px) structure of 12 distinct cells.
; Char ids 32..58 are taken by zones and 64..173 by the UI tileset, and the zone
; "literal" encoding only reaches char 127, so the plant's bitmaps live ABOVE the
; UI at chars COALPP_CHAR_BASE.. (see ui_tile_layout.asm). Map: origin + body
; (building layer above); cell_to_char adds the side-plane position.
COALPP_COLS             = 3
COALPP_ROWS             = 4
COALPP_CELL_COUNT       = COALPP_COLS * COALPP_ROWS                 ; 12 cells / chars
COALPP_CELL_FIRST       = 71     ; origin
COALPP_CELL_BODY        = COALPP_CELL_FIRST + 1                     ; 72
COALPP_CELL_LAST        = COALPP_CELL_BODY                          ; 72
; Nuclear power plant: same 3x4 footprint as coal, different cost / art / future
; output and lifespan. Its two values follow the coal plant's.
NUCLEARPP_COLS          = 3
NUCLEARPP_ROWS          = 4
NUCLEARPP_CELL_COUNT    = NUCLEARPP_COLS * NUCLEARPP_ROWS           ; 12 cells / chars
NUCLEARPP_CELL_FIRST    = COALPP_CELL_LAST + 1                      ; 73 origin
NUCLEARPP_CELL_BODY     = NUCLEARPP_CELL_FIRST + 1                  ; 74
NUCLEARPP_CELL_LAST     = NUCLEARPP_CELL_BODY                       ; 74 (75..94 free)

; Tree cells (1x1) scattered at world-gen time and auto-tiled the way roads
; are: the cell value carries a 4-neighbor mask (N|E|S|W) of adjacent trees so
; cell_to_char can pick the right outline/edge/corner bitmap with no per-frame
; mask recompute. The mask occupies the low 4 bits; value = TREE_CELL_FIRST +
; mask. Bulldozing a tree (and only that) refreshes the 4 neighbors.
TREE_CELL_FIRST         = 95
TREE_CELL_COUNT         = 16    ; one variant per 4-neighbor mask (0..15)
TREE_CELL_LAST          = TREE_CELL_FIRST + TREE_CELL_COUNT - 1     ; 110
TREE_BIT_N              = $01   ; same bit layout as roads (ROAD_BIT_*) so
TREE_BIT_E              = $04   ; future shared helpers can switch on type only
TREE_BIT_S              = $02
TREE_BIT_W              = $08

; Water shoreline cells (1x1) for the curved boundary between water and ground.
; Same autotile model as trees, but the mask counts WATER neighbors (a set bit
; = that neighbor is also water -> no shoreline there). Mask 15 = fully
; surrounded by water = keep as plain TILE_WATER (no per-cell value needed).
; So we only need 15 shoreline-cell values, one per mask 0..14.
WATER_SHORE_CELL_FIRST  = TREE_CELL_LAST + 1                        ; 111
WATER_SHORE_CELL_COUNT  = 15
WATER_SHORE_CELL_LAST   = WATER_SHORE_CELL_FIRST + WATER_SHORE_CELL_COUNT - 1   ; 125
WATER_BIT_N             = $01
WATER_BIT_E             = $04
WATER_BIT_S             = $02
WATER_BIT_W             = $08

; Zone cells: 27 = 3 zone types * 9 positions, all reached via cell_to_char's
; range-translation path (same model as trees / water-shore / structures). The
; old `bit-7 = literal char` convention is gone, which frees up 153..255 for
; future terrain and buildings.
ZONE_CELL_FIRST         = WATER_SHORE_CELL_LAST + 1                 ; 126
ZONE_CELL_COUNT         = ZONE_CELL_CHAR_COUNT                      ; 27
ZONE_CELL_LAST          = ZONE_CELL_FIRST + ZONE_CELL_COUNT - 1     ; 152

; Power-line bridge cells: straight power line over water. Road bridges live in
; the contiguous ROAD_CELL range (chars 21/22 in the city tileset), but power
; bridges can't follow that pattern because chars 28-31 are cursor chars; so
; they use a translated range like trees/shore/zones do.
POWER_BRIDGE_CELL_FIRST = ZONE_CELL_LAST + 1                        ; 153
POWER_BRIDGE_CELL_COUNT = 2
POWER_BRIDGE_CELL_LAST  = POWER_BRIDGE_CELL_FIRST + POWER_BRIDGE_CELL_COUNT - 1  ; 154
POWER_BRIDGE_CELL_H     = POWER_BRIDGE_CELL_FIRST                   ; 153
POWER_BRIDGE_CELL_V     = POWER_BRIDGE_CELL_FIRST + 1               ; 154

; --- Rail (1x1, translated range -- 17 cells, char base 256+) ---
; Second linear network on top of the shared linear_net.asm engine: the cell
; range follows the same H/V/4-way/curve/T pattern roads use, plus *_POWER for
; perpendicular power-line crossings, BRIDGE_H/V for straight-only spans over
; water, and *_ROAD for right-angle road crossings. cell_to_char maps
; RAIL_CELL_FIRST+offset to RAIL_CHAR_BASE+offset -- the first range that
; actually lives above char id 255, which is what the 16-bit char pipeline
; was built for.
;
; RAIL_H_ROAD = horizontal rail (E/W) with a vertical road (N/S) crossing.
; RAIL_V_ROAD = vertical rail (N/S) with a horizontal road (E/W) crossing.
; Cell value lives in the rail range; roads.asm extends its neighbour
; classifier so the road engine still sees the crossing as a road. The cells
; are sticky -- linear_net's engine skip-list (ln_xnet_h/v) prevents either
; refresh from rewriting them.
RAIL_CELL_FIRST         = POWER_BRIDGE_CELL_LAST + 1                ; 155
RAIL_CELL_H             = RAIL_CELL_FIRST                            ; 155
RAIL_CELL_V             = RAIL_CELL_FIRST + 1                        ; 156
RAIL_CELL_4WAY          = RAIL_CELL_FIRST + 2                        ; 157
RAIL_CELL_CURVE_NW      = RAIL_CELL_FIRST + 3                        ; 158
RAIL_CELL_CURVE_NE      = RAIL_CELL_FIRST + 4                        ; 159
RAIL_CELL_CURVE_SW      = RAIL_CELL_FIRST + 5                        ; 160
RAIL_CELL_CURVE_SE      = RAIL_CELL_FIRST + 6                        ; 161
RAIL_CELL_T_N           = RAIL_CELL_FIRST + 7                        ; 162
RAIL_CELL_T_S           = RAIL_CELL_FIRST + 8                        ; 163
RAIL_CELL_T_E           = RAIL_CELL_FIRST + 9                        ; 164
RAIL_CELL_T_W           = RAIL_CELL_FIRST + 10                       ; 165
RAIL_CELL_H_POWER       = RAIL_CELL_FIRST + 11                       ; 166
RAIL_CELL_V_POWER       = RAIL_CELL_FIRST + 12                       ; 167
RAIL_CELL_BRIDGE_H      = RAIL_CELL_FIRST + 13                       ; 168
RAIL_CELL_BRIDGE_V      = RAIL_CELL_FIRST + 14                       ; 169
RAIL_CELL_H_ROAD        = RAIL_CELL_FIRST + 15                       ; 170
RAIL_CELL_V_ROAD        = RAIL_CELL_FIRST + 16                       ; 171
RAIL_CELL_COUNT         = 17
RAIL_CELL_LAST          = RAIL_CELL_FIRST + RAIL_CELL_COUNT - 1     ; 171

; --- Debris (1x1, translated range -- 1 cell) ---
; Left behind when a structure (coal/nuclear plant today; future fires) gets
; bulldozed. The cell renders as a single rubble bitmap and behaves like
; ground for placement rules EXCEPT every paint tool rejects it: the player
; has to bulldoze the debris first (clearing it to TILE_GROUND for
; COST_BULLDOZE), then build whatever they want on the cleared cell.
DEBRIS_CELL_FIRST       = RAIL_CELL_LAST + 1                        ; 172
DEBRIS_CELL_COUNT       = 1
DEBRIS_CELL_LAST        = DEBRIS_CELL_FIRST + DEBRIS_CELL_COUNT - 1 ; 172
DEBRIS_CELL             = DEBRIS_CELL_FIRST                          ; the value

; --- Park (4x4 cells, 32x32 px, 2x2 tiles) ---
; A decorative top-down park: trees in the four corners, a 2x2 cell stone
; fountain in the middle, grass with flowers around the rest. Routed through
; the structures.asm table the same way the coal/nuclear plants are, so
; placement + cell encoding + cell_to_char + bulldoze-to-debris all reuse
; existing code. Park is neither a power source nor a power consumer
; (struct_flags = 0 in structures.asm); it just sits there looking nice.
PARK_COLS               = 4
PARK_ROWS               = 4
PARK_CELL_COUNT         = PARK_COLS * PARK_ROWS                      ; 16 cells / chars
PARK_CELL_FIRST         = DEBRIS_CELL_LAST + 1                       ; 173 origin
PARK_CELL_BODY          = PARK_CELL_FIRST + 1                        ; 174
PARK_CELL_LAST          = PARK_CELL_BODY                             ; 174

; --- Residential houses (3x3 cells, low-density evolution) ---
; When a residential zone's per-zone pop crosses POP_HOUSES_THRESHOLD
; (population.asm) the 9 ZONE_CELL_FIRST..+8 cells get rewritten with
; RES_HOUSE_CELL_FIRST..+8. Same 3x3 footprint, same offset layout (dy*3+dx);
; cell_to_char and is_zone_value treat the new range the same way as the empty
; residential zone -- they just point at different bitmaps. Future C / I
; evolution follows the same pattern, allocated above this block.
RES_HOUSE_COLS          = ZONE_SIZE                                  ; 3
RES_HOUSE_ROWS          = ZONE_SIZE                                  ; 3
RES_HOUSE_CELL_COUNT    = RES_HOUSE_COLS * RES_HOUSE_ROWS            ; 9
RES_HOUSE_CELL_FIRST    = 198                                        ; (177..197 free below)
RES_HOUSE_CELL_LAST     = RES_HOUSE_CELL_FIRST + RES_HOUSE_CELL_COUNT - 1   ; 206

; --- Residential apartments (3x3 cells, mid-density evolution) ---
; Second residential tier: a houses-density zone whose per-zone pop crosses
; POP_APARTMENTS_THRESHOLD rewrites its 9 cells to APT_CELL_FIRST..+8.
; Same 3x3 footprint, same dispatch pattern as houses.
APT_COLS                = ZONE_SIZE                                  ; 3
APT_ROWS                = ZONE_SIZE                                  ; 3
APT_CELL_COUNT          = APT_COLS * APT_ROWS                        ; 9
APT_CELL_FIRST          = RES_HOUSE_CELL_LAST + 1                    ; 207
APT_CELL_LAST           = APT_CELL_FIRST + APT_CELL_COUNT - 1        ; 215

; --- Industrial heavy (3x3 cells, developed industrial evolution) ---
; Industrial counterpart to RES_HOUSE. When an industrial zone's per-zone
; dev level crosses the per-cell thresholds, the 9 ZONE_CELL_FIRST+18..+26
; cells get rewritten with IND_HEAVY_CELL_FIRST..+8. Same dispatch model.
IND_HEAVY_COLS          = ZONE_SIZE                                  ; 3
IND_HEAVY_ROWS          = ZONE_SIZE                                  ; 3
IND_HEAVY_CELL_COUNT    = IND_HEAVY_COLS * IND_HEAVY_ROWS            ; 9
IND_HEAVY_CELL_FIRST    = APT_CELL_LAST + 1                          ; 216
IND_HEAVY_CELL_LAST     = IND_HEAVY_CELL_FIRST + IND_HEAVY_CELL_COUNT - 1  ; 224

; --- Commercial heavy (3x3 cells, developed commercial evolution) ---
; Commercial counterpart to RES_HOUSE / IND_HEAVY. Same dispatch model.
COM_HEAVY_COLS          = ZONE_SIZE                                  ; 3
COM_HEAVY_ROWS          = ZONE_SIZE                                  ; 3
COM_HEAVY_CELL_COUNT    = COM_HEAVY_COLS * COM_HEAVY_ROWS            ; 9
COM_HEAVY_CELL_FIRST    = IND_HEAVY_CELL_LAST + 1                    ; 225
COM_HEAVY_CELL_LAST     = COM_HEAVY_CELL_FIRST + COM_HEAVY_CELL_COUNT - 1  ; 233

; --- Police department (3x3 cells, 24x24 px) ---
; Same 3x3 footprint as a residential / commercial / industrial zone. Top 2
; rows are the blue PD building (white border + "PD" letters in the centre
; cell); bottom row is the landscaped grounds (grass with flowers and a
; small driveway). Same structures.asm dispatch as park / coal / nuclear;
; struct_flags = 0 (consumes power but is not a source; is_power_node has
; a special-case check for the police cell range below ZONE so the power
; flood reaches it).
POLICE_COLS             = 3
POLICE_ROWS             = 3
POLICE_CELL_COUNT       = POLICE_COLS * POLICE_ROWS                  ; 9 cells / chars
POLICE_CELL_FIRST       = PARK_CELL_LAST + 1                         ; 175 origin
POLICE_CELL_BODY        = POLICE_CELL_FIRST + 1                      ; 190
POLICE_CELL_LAST        = POLICE_CELL_BODY                           ; 176 (177..197 free)

; --- Fire department (3x3 cells, 24x24 px) ---
; Same shape as the police HQ but red ($0D) instead of blue ($08), with "FD"
; lettering in the centre cell. Consumes power (is_power_node has a
; FIRESTATION range check, mirroring police), and population.asm gives nearby
; R/C/I zones a development bonus when a fire HQ is within FIRESTATION_RADIUS
; Manhattan cells. struct_flags = STRUCT_FLAG_IS_FIRESTATION drives the
; population_register_firestation call from cps_structure.
FIRESTATION_COLS        = 3
FIRESTATION_ROWS        = 3
FIRESTATION_CELL_COUNT  = FIRESTATION_COLS * FIRESTATION_ROWS                 ; 9 cells / chars
FIRESTATION_CELL_FIRST  = COM_HEAVY_CELL_LAST + 1                              ; 234 origin
FIRESTATION_CELL_BODY   = FIRESTATION_CELL_FIRST + 1                           ; 235
FIRESTATION_CELL_LAST   = FIRESTATION_CELL_BODY                                ; 235 (236..242 free)

; --- Stadium (4x4 cells) / seaport (8x8 cells) ---
; Values 27..70 stopped being literal chars when the old bit-7 encoding went
; away (27 itself stays retired, see POWERLINE above). The two 4x4 buildings
; take 28..31 (origin + body each), one contiguous SPECIAL_CELL_* range; 32..59
; are free. cell_to_char reaches them through the structure-table fallback.
; Art: src/assets/buildings.asm.
STADIUM_COLS            = 4
STADIUM_ROWS            = 4
STADIUM_CELL_COUNT      = STADIUM_COLS * STADIUM_ROWS                ; 16 cells / chars
STADIUM_CELL_FIRST      = 28                                         ; origin
STADIUM_CELL_BODY       = STADIUM_CELL_FIRST + 1                     ; 29
STADIUM_CELL_LAST       = STADIUM_CELL_BODY                          ; 29
SEAPORT_COLS            = 8         ; a container port: rail, warehouses, yard,
SEAPORT_ROWS            = 8         ; quay + cranes, basin with ship, pier, tug
SEAPORT_CELL_COUNT      = SEAPORT_COLS * SEAPORT_ROWS                ; 64 cells; the art is
                                    ; SEAPORT_ART_CHARS unique chars (render.asm
                                    ; seaport_layout maps position -> char)
SEAPORT_CELL_FIRST      = STADIUM_CELL_LAST + 1                      ; 30 origin
SEAPORT_CELL_BODY       = SEAPORT_CELL_FIRST + 1                     ; 31
SEAPORT_CELL_LAST       = SEAPORT_CELL_BODY                          ; 31 (32..59 free)
; --- Airport (16x16 cells: X runways, taxiways, terminal + gates, tower, hangars,
; fuel farm, parking lot) ---
; Four times the stadium's width (stage 6; 8x8 in stage 5, 6x6 in stage 4, 3x4
; before). The map holds a class per cell (origin / grass / tarmac / building --
; the minimap colours them) and the art char index comes from the building side
; plane (ATTIC_BLDG, see BUILDING LAYER above). Only the origin
; (AIRPORT_CELL_FIRST) is unique; struct_find_origin (lowram.asm) finds it by
; scanning up-left.
AIRPORT_COLS            = 16        ; stage 6: 16x16
AIRPORT_ROWS            = 16
AIRPORT_CELL_COUNT      = 12                                         ; reserved range
AIRPORT_CELL_FIRST      = 243
AIRPORT_CELL_LAST       = AIRPORT_CELL_FIRST + AIRPORT_CELL_COUNT - 1    ; 254
AIRPORT_CELL_GRASS      = AIRPORT_CELL_FIRST + 1                     ; 244 (classes; 247..254 unused)
AIRPORT_CELL_TARMAC     = AIRPORT_CELL_FIRST + 2                     ; 245
AIRPORT_CELL_BUILDING   = AIRPORT_CELL_FIRST + 3                     ; 246
; --- Disaster cells (fire, flood, tornado) in the free 60..70 gap ---
; Written only by the simulation overlay (overlays/ovr-sim.asm). They are not
; structures: cell_to_char maps DISASTER_CELL_FIRST + n to disaster_char_tab[n]
; (fire flicker A/B, flood water, tornado funnel; art in buildings.asm). A
; newly lit fire is FIRE_CELL_NEW for one tick so it cannot spread again in
; the pass that lit it.
FIRE_CELL_A             = 60
FIRE_CELL_B             = 61
FIRE_CELL_NEW           = 62
FLOOD_CELL              = 63
TORNADO_CELL            = 64        ; retired: the tornado / monster are sprites now
MONSTER_CELL            = 65        ; (actors.asm big_frame); nothing writes 64 / 65
RADIATION_CELL          = 66        ; nuclear fallout: unbuildable, decays slowly
DISASTER_CELL_FIRST     = FIRE_CELL_A
DISASTER_CELL_LAST      = RADIATION_CELL
        .cerror DISASTER_CELL_FIRST <= SEAPORT_CELL_LAST, "disaster cells overlap the seaport range"
        .cerror DISASTER_CELL_LAST >= COALPP_CELL_FIRST, "disaster cells overlap the coal plant range"
; Stadium + seaport share one contiguous "special building" range so the power
; flood / conductor tests need a single range check for both.
SPECIAL_CELL_FIRST      = STADIUM_CELL_FIRST
SPECIAL_CELL_LAST       = SEAPORT_CELL_LAST
        .cerror SEAPORT_CELL_LAST >= COALPP_CELL_FIRST, "stadium/seaport cells overlap the coal plant range"
        .cerror AIRPORT_CELL_LAST >= 255,               "airport cell range LAST is 255; cmp #LAST+1 idiom truncates"
        ; Building layer: origin + body.
        .cerror STADIUM_CELL_LAST - STADIUM_CELL_FIRST + 1 != BLDG_CELL_VALUES || SEAPORT_CELL_LAST - SEAPORT_CELL_FIRST + 1 != BLDG_CELL_VALUES, "building layer: 2 values per building"
        .cerror COALPP_CELL_LAST - COALPP_CELL_FIRST + 1 != BLDG_CELL_VALUES || NUCLEARPP_CELL_LAST - NUCLEARPP_CELL_FIRST + 1 != BLDG_CELL_VALUES, "building layer: 2 values per building"
        .cerror PARK_CELL_LAST - PARK_CELL_FIRST + 1 != BLDG_CELL_VALUES || POLICE_CELL_LAST - POLICE_CELL_FIRST + 1 != BLDG_CELL_VALUES || FIRESTATION_CELL_LAST - FIRESTATION_CELL_FIRST + 1 != BLDG_CELL_VALUES, "building layer: 2 values per building"

; Encoding guards. cell_to_char checks each range in order, so the contiguous
; building/terrain ranges must stay below ZONE_CELL_FIRST (or each other), and
; the whole encoded space must stay inside a single byte.
        .cerror NUCLEARPP_CELL_LAST >= ZONE_CELL_FIRST, "structure cell range overlaps zones"
        .cerror TREE_CELL_LAST >= ZONE_CELL_FIRST,      "tree cell range overlaps zones"
        .cerror WATER_SHORE_CELL_LAST >= ZONE_CELL_FIRST, "water-shore cell range overlaps zones"
        .cerror POWER_BRIDGE_CELL_LAST >= 255,          "power-bridge cell range LAST is 255; cmp #LAST+1 idiom truncates"
        .cerror RAIL_CELL_LAST >= 255,                  "rail cell range LAST is 255; cmp #LAST+1 idiom truncates"
        .cerror DEBRIS_CELL_LAST >= 255,                "debris cell range LAST is 255; cmp #LAST+1 idiom truncates"
        .cerror PARK_CELL_LAST >= 255,                  "park cell range LAST is 255; cmp #LAST+1 idiom truncates"
        .cerror POLICE_CELL_LAST >= 255,                "police cell range LAST is 255; cmp #LAST+1 idiom truncates"
        .cerror RES_HOUSE_CELL_LAST >= 255,             "residential-house cell range LAST is 255; cmp #LAST+1 idiom truncates"
        .cerror APT_CELL_LAST >= 255,                   "apartment cell range LAST is 255; cmp #LAST+1 idiom truncates"
        .cerror IND_HEAVY_CELL_LAST >= 255,             "industrial-heavy cell range LAST is 255; cmp #LAST+1 idiom truncates"
        .cerror COM_HEAVY_CELL_LAST >= 255,             "commercial-heavy cell range LAST is 255; cmp #LAST+1 idiom truncates"
        .cerror FIRESTATION_CELL_LAST >= 255,           "fire station cell range LAST is 255; cmp #LAST+1 idiom truncates"
        ; Range checks elsewhere use `cmp #FOO_LAST+1`, so LAST itself must
        ; stay strictly below 255 -- LAST==255 would produce `cmp #256`, which
        ; truncates to `cmp #0` and corrupts the range test.
        .cerror ZONE_CELL_LAST >= 255,                  "zone cell range LAST is 255; cmp #LAST+1 idiom truncates -- shrink the range or rework the test"
; Tileset disk asset = char-indexed map viewport charset. It contains chars
; 0..TILESET_ASSET_CHARS-1 so the editor, disk asset, and runtime char ids all
; agree. UI/control-only chars are still stamped from assets.asm / uitiles.
TILESET_BODY_SIZE       = CITY_TILE_TYPE_COUNT * CITY_CHARS_PER_TILE * 64
TILESET_ZONE_SIZE       = ZONE_CELL_CHAR_COUNT * 64
TILESET_COALPP_SIZE     = COALPP_CELL_COUNT * 64
TILESET_NUCLEARPP_SIZE  = NUCLEARPP_CELL_COUNT * 64
TILESET_ASSET_CHARS     = 346    ; 329 (through COM_HEAVY) + 9 fire station + 8 traffic road
TILESET_ASSET_SIZE      = TILESET_ASSET_CHARS * 64

; Boot staging buffer: KERNAL-LOAD lands here in chip RAM, then DMA to Attic.
; Bank 5 ($50000, the top 64K of the MEGA65's 384K) keeps it clear of program
; code in bank 0, which previously grew into the old $6000 buffer and crashed.
TILESET_STAGE_BANK      = $05
TILESET_STAGE_ADDR      = $0000
ATTIC_TILE_MB           = $80
ATTIC_TILE_BANK         = $00
ATTIC_TILE_ADDR         = $0000

; World map cell array in Attic, 2 MB past the asset library (clean MB boundary;
; leaves the first 2 MB of Attic for the tile/asset library to grow into).
; Physical $08200000 = MB $82. ATTIC_MAP_PHYS is the same address as the CPU sees
; it for 32-bit indirect addressing ([MAP_PTR],z).
ATTIC_MAP_MB            = $82
ATTIC_MAP_BANK          = $00
ATTIC_MAP_ADDR          = $0000
ATTIC_MAP_PHYS          = $8200000

; Power-propagation scratch (power.asm), one MB each past the world map:
;   $83 = "powered" marker, 1 byte/cell (flood-fill visited + result).
;   $84 = flood-fill work stack of (cx,cy) byte pairs.
ATTIC_POWER_MB          = $83
ATTIC_POWER_BANK        = $00
ATTIC_POWER_ADDR        = $0000
ATTIC_POWER_PHYS        = $8300000
ATTIC_PSTACK_PHYS       = $8400000
; Building side plane (BUILDING LAYER above; the stage-6 airport plane,
; generalised to every building): 1 byte per map cell at the map cell's offset.
; Structure cells: the footprint position (dy*cols+dx), or for the airport the
; art char index; cell_to_char draws struct_char_base + this byte. Other cells:
; don't care. Not saved: ovr-sim2's fixup pass clears it and rebuilds it from
; the building origins after every load / New City.
ATTIC_BLDG_MB           = $83
ATTIC_BLDG_BANK         = $01
ATTIC_BLDG_PHYS         = $8310000
        .cerror (ATTIC_BLDG_PHYS & $FFFF) != 0, "bldg_plane_ptr adds the cell offset to a 64K-aligned plane"
        .cerror ATTIC_BLDG_PHYS < ATTIC_POWER_PHYS + CELL_MAP_SIZE, "building plane overlaps the power array"

; Loader trampoline page. The boot loader (loader.asm) parks its tail
; KERNAL_LOAD routine here and JMPs to it so the subsequent KERNAL_LOAD of
; mega-simcity.prg at $2001 can overwrite the loader without trampling its
; own caller. $1600-$16FF is documented in the MEGA65 Compendium / CLAUDE.md
; as "always available for program use," meaning no KERNAL/BASIC code lives
; there and no part of mega-simcity.prg's load range ($2001..end) touches it.
; This file reserves the constant so no other module is tempted to use $1600.
TRAMP_DEST              = $1600

; Palette shadow buffer. The boot loader KERNAL_LOADs the PALETTE file into
; staging, then DMAs the 768-byte body (256 R + 256 G + 256 B, MEGA65
; nibble-swapped, ready-to-write VIC-IV bytes) into here. tiles_apply_palette
; then walks the shadow into $D100/$D200/$D300. The shadow lives in the
; "always available" $1600-$1EFF region documented in CLAUDE.md, just past
; the trampoline page -- $1700..$19FF inclusive (3 pages = 768 bytes).
PALETTE_SHADOW_ADDR     = $1700
PALETTE_BODY_SIZE       = 768

; Overlays -- separate PRGs that the player invokes from the toolbar (SAVE /
; LOAD / INSPECT today). Each is loaded from disk into its own Attic slot at
; boot (mirroring the tile assets); on demand the main game DMAs the active
; overlay from Attic to $A000 and tail-jumps in. All overlays share the same
; CPU window ($A000-$AFFF) -- only one is live at a time. The 4KB ($1000)
; window has comfortably fit every overlay so far (popup UI, keyboard input
; loop, streamed disk I/O).
OVR_WINDOW_ADDR          = $A000
OVR_WINDOW_SIZE          = $1000        ; 4 KB CPU window shared by every overlay
OVR_ASSET_SIZE           = OVR_WINDOW_SIZE
ATTIC_OVR_DISK_MB        = $85
ATTIC_OVR_DISK_BANK      = $00
ATTIC_OVR_DISK_ADDR      = $0000
ATTIC_OVR_DISK_PHYS      = $8500000
; Traffic-level array, 1 byte per cell. Populated by traffic_recompute
; in population.asm at the monthly tick (counts R/C/I origins within
; TRAFFIC_RADIUS of each road cell, clamped at TRAFFIC_LEVEL_MAX). Read
; by cell_to_char in render.asm to vary the per-cell phase threshold so
; busy corridors animate more cars than rural roads.
ATTIC_TRAFFIC_MB         = $86
ATTIC_TRAFFIC_BANK       = $00
ATTIC_TRAFFIC_ADDR       = $0000
ATTIC_TRAFFIC_PHYS       = $8600000
; Scratch for the month-end traffic build (traffic_step): counts are
; scattered here, then DMA'd over the live array in one go. Same 16-bit
; offsets as the map (64K-aligned).
ATTIC_TRAFFIC_NEW_MB     = $86
ATTIC_TRAFFIC_NEW_BANK   = $01
ATTIC_TRAFFIC_NEW_ADDR   = $0000
ATTIC_TRAFFIC_NEW_PHYS   = $8610000
ATTIC_OVR_INSPECTOR_MB   = $87
ATTIC_OVR_INSPECTOR_BANK = $00
ATTIC_OVR_INSPECTOR_ADDR = $0000
ATTIC_OVR_INSPECTOR_PHYS = $8700000
; Budget overlay lives in the otherwise-unused second asset-library MB. Keep
; it below $88 so real 8 MB Attic systems never DMA from outside RAM. Small
; overlays after it share the same MB at 4 KB-aligned offsets.
ATTIC_OVR_BUDGET_MB      = $81
ATTIC_OVR_BUDGET_BANK    = $00
ATTIC_OVR_BUDGET_ADDR    = $0000
ATTIC_OVR_BUDGET_PHYS    = $8100000
ATTIC_OVR_DISASTER_MB    = $81
ATTIC_OVR_DISASTER_BANK  = $00
ATTIC_OVR_DISASTER_ADDR  = $1000
ATTIC_OVR_DISASTER_PHYS  = $8101000
ATTIC_OVR_EVAL_MB        = $81          ; city evaluation overlay (ovr-eval.asm)
ATTIC_OVR_EVAL_BANK      = $00
ATTIC_OVR_EVAL_ADDR      = $2000
ATTIC_OVR_EVAL_PHYS      = $8102000
; Simulation-services overlay (overlays/ovr-sim.asm): disasters, road wear,
; fire coverage, news-bar goto. Called from the main loop when no popup is
; open and written back to its slot afterwards, so its variables persist.
ATTIC_OVR_SIM_MB         = $81
ATTIC_OVR_SIM_BANK       = $00
ATTIC_OVR_SIM_ADDR       = $3000
ATTIC_OVR_SIM_PHYS       = $8103000
; Minimap data-overlay renderer (overlays/ovr-mmap.asm), read-only.
ATTIC_OVR_MMAP_MB        = $81
ATTIC_OVR_MMAP_BANK      = $00
ATTIC_OVR_MMAP_ADDR      = $4000
ATTIC_OVR_MMAP_PHYS      = $8104000
; Stage-4 overlays (loaded through the generic ovl_* stubs in lowram.asm):
; ovr-sim2 (monthly history, random disasters, plant failure; written back),
; ovr-graph (history graphs popup), ovr-newcity (Start New City popup).
ATTIC_OVR_SIM2_MB        = $81
ATTIC_OVR_SIM2_ADDR      = $5000
ATTIC_OVR_GRAPH_MB       = $81
ATTIC_OVR_GRAPH_ADDR     = $6000
ATTIC_OVR_NEWCITY_MB     = $81
ATTIC_OVR_NEWCITY_ADDR   = $7000
ATTIC_OVR_SCEN_MB        = $81          ; scenario picker / result popup (stage 5)
ATTIC_OVR_SCEN_ADDR      = $8000
ATTIC_OVR_LOADDLG_MB     = $81          ; Load City dialog (ovr-loaddlg.asm)
ATTIC_OVR_LOADDLG_ADDR   = $9000
ATTIC_OVR_ZONES_MB       = $81          ; month-end zone passes (ovr-zones.asm)
ATTIC_OVR_ZONES_ADDR     = $A000
; Graph history: kept inside ovr-sim2's own (written-back) window at
; SIM2_HIST_ADDR: count, head, then HIST_SERIES rings of HIST_LEN 16-bit
; samples (one per game month). ovr-graph DMAs it out of the ovr-sim2 slot.
SIM2_HIST_ADDR           = $A600
HIST_LEN                 = 112
HIST_SERIES              = 6
HIST_BYTES               = 2 + HIST_LEN * HIST_SERIES * 2

; Low-RAM resident segment: $1700-$1EFF is free once the loader has applied
; the palette shadow (PALETTE_SHADOW_ADDR, boot only) and is outside the
; $1600 trampoline page, so mega-simcity.prg loads a second code segment
; there (section "lowram", see lowram.asm).
LOWRAM_ADDR              = $1700
LOWRAM_END               = $1F00

UI_TOOL_COL_LEFT        = 0      ; left button column (cells 0-1)
UI_TOOL_COL_RIGHT       = 2      ; right button column (cells 2-3)
UI_TOOL_ROW_TOP         = 3      ; top of the 2x8 toolbar grid (8 rows of 2x2)
UI_TOOL_PIXEL_RIGHT     = UI_LEFT_COLS * FCM_CELL_PIXELS
; Sprite 2 (selector) position for slot 0 (the bulldozer at FCM col 0, row 3).
; Same sprite-coordinate convention as the pointer/cursor: sprite = cell*8 + screen offset.
UI_TOOL_SELECTOR_X      = SPRITE_SCREEN_X + (UI_TOOL_COL_LEFT * FCM_CELL_PIXELS)
UI_TOOL_SELECTOR_Y      = SPRITE_SCREEN_Y + (UI_TOOL_ROW_TOP * FCM_CELL_PIXELS) + 1
CURSOR_TOOL_FREEZE_X    = 0      ; first visible map tile against the toolbar

INPUT_NONE              = 0
INPUT_MOVE_UP           = 1
INPUT_MOVE_DOWN         = 2
INPUT_MOVE_LEFT         = 3
INPUT_MOVE_RIGHT        = 4
INPUT_PAINT             = 5
INPUT_QUIT              = 6

KEY_CRSR_DOWN           = $11
KEY_CRSR_RIGHT          = $1D
KEY_CRSR_UP             = $AF
KEY_CRSR_LEFT           = $5F
KEY_CRSR_UP_ALT         = $91
KEY_CRSR_LEFT_ALT       = $9D
KEY_RETURN              = $0D
KEY_F7                  = $88
