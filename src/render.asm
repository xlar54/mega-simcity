;=======================================================================================
; Framed FCM renderer.
;=======================================================================================

; The map and chrome occupy non-overlapping screen rows: render_viewport skips
; the tile rows hidden under the top chrome (FIRST_VISIBLE_TILE_ROW), so the map
; never draws into the chrome. The chrome is therefore drawn once at init and not
; redrawn on scroll -- redrawing it every scroll frame is what made the bar
; flicker (real HW) and let the map bleed into it (Xemu).
render_init:
        jsr render_ui
        jsr render_viewport
        lda #0
        sta render_ui_dirty
        sta render_view_dirty
        rts

render_frame:
        ; While a popup overlay is open, freeze the map: the popup chars sit on
        ; top of the viewport region and a full render_viewport would scrub
        ; them off. Chrome (row 0 menu / FUNDS / DATE / top buttons) is still
        ; allowed to redraw because none of those overlap the popup rect.
        ; overlay_close marks the view dirty so it catches up here on the next
        ; frame after the player clicks OK.
        lda overlay_active
        bne _rf_ui
        lda render_view_dirty
        beq _rf_ui
        jsr render_viewport
        jsr minimap_after_viewport  ; rebuild the minimap pixels / re-stamp its window
        lda #0
        sta render_view_dirty

_rf_ui:
        lda render_ui_dirty
        beq _rf_done
        jsr render_ui
        lda #0
        sta render_ui_dirty
_rf_done:
        jmp minimap_update          ; tail call: per-frame minimap rebuild/redraw (no-op if closed)

render_mark_ui_dirty:
        lda #1
        sta render_ui_dirty
        rts

render_mark_view_dirty:
        lda #1
        sta render_view_dirty
        rts

render_ui:
        ; Menu and city/status strips.
        lda #VIEW_COLS
        sta render_fill_w
        lda #1
        sta render_fill_h

        lda #UI_TILE_MENU
        ldx #0
        ldy #0
        jsr render_fill_rect
        ; Row 0's colour bytes: bold + reverse, so the bar paints from the
        ; alternate palette bank (navy, like the dialog title bars).
        lda #<($FF80000 + 1)
        sta PTR
        lda #>($FF80000 + 1)
        sta PTR+1
        lda #`($FF80000 + 1)
        sta PTR+2
        lda #$0F
        sta PTR+3
        ldz #0
        lda #TOPBAR_ATTR
-       sta [PTR],z
        inz
        inz
        cpz #PHYS_COLS * 2
        bne -
        ldz #0
        stz PTR+3                   ; (Z = 0: clears the 28-bit pointer's top byte)

        lda #UI_TILE_STATUS_LIGHT
        ldx #0
        ldy #1
        jsr render_fill_rect

        lda #UI_TILE_STATUS_LIGHT
        ldx #0
        ldy #2
        jsr render_fill_rect

        ; Title at the top-left of the menu bar, in thin text: the city's name
        ; (news.asm city_name, ASCII upper case -> thin = | $80) or the game's.
        lda #<str_game_title
        sta text_src
        lda #>str_game_title
        sta text_src+1
        ldx city_name_len
        beq ++
        lda #0
        sta city_title_buf,x
-       dex
        bmi +
        lda city_name,x
        ora #$80
        sta city_title_buf,x
        bra -
+       lda #<city_title_buf
        sta text_src
        lda #>city_title_buf
        sta text_src+1
+
        lda #ST_PANEL_NAVY
        sta text_style
        ldx #2
        ldy #0
        jsr text_print
        lda #ST_PANEL
        sta text_style
        jsr funds_render            ; FUNDS: $xxx,xxx at cols 30+, row 0
        jsr clock_render            ; DATE:  Mmm YYYY at cols 20+, row 0
        jsr population_render        ; POP:   icon + 7 digits at cols 30+, row 1

        ; Left toolbar and right window edge.
        lda #UI_LEFT_COLS
        sta render_fill_w
        lda #MAIN_FCM_ROWS
        sta render_fill_h
        lda #UI_TILE_PANEL
        ldx #0
        ldy #MAIN_ROW
        jsr render_fill_rect

        lda #UI_RIGHT_COLS
        sta render_fill_w
        lda #VIEW_ROWS-UI_TOP_ROWS
        sta render_fill_h
        lda #UI_TILE_FRAME
        ldx #VIEW_COLS-UI_RIGHT_COLS
        ldy #UI_TOP_ROWS
        jsr render_fill_rect

        jsr toolbar_render
        jsr render_top_buttons      ; on top of the panel + status fills (toolbar.asm)
        jsr demand_meter_place      ; R/C/I meter in the rail panel under the buttons (demand.asm)
        jmp news_render             ; news bar on status row 2 (news.asm)

render_fill_rect:
        sta render_fill_tile
        stx render_fill_left
        sty render_fill_top
        lda render_fill_w
        beq _rfr_done
        lda render_fill_h
        beq _rfr_done
        lda render_fill_h
        sta render_fill_rows
        lda render_fill_top
        sta render_row

_rfr_row:
        lda render_fill_left
        sta render_col
        lda render_fill_w
        sta render_fill_cols

_rfr_col:
        lda render_fill_tile
        ldx render_col
        ldy render_row
        jsr set_fcm_char
        inc render_col
        dec render_fill_cols
        bne _rfr_col

        inc render_row
        dec render_fill_rows
        bne _rfr_row
_rfr_done:
        rts

render_viewport:
        lda #FIRST_VISIBLE_TILE_ROW  ; skip tile rows hidden under the top chrome
        sta render_tile_y
_rv_row:
        lda #0
        sta render_tile_x
_rv_col:
        ; Skip tiles that lie under the minimap window (minimap.asm); it owns those cells.
        lda mm_open
        beq _rv_draw
        lda render_tile_x
        sec
        sbc mm_tx0
        cmp #MM_TILES_W
        bcs _rv_draw
        lda render_tile_y
        sec
        sbc mm_ty0
        cmp #MM_TILES_H
        bcc _rv_next
_rv_draw:
        clc
        lda view_x
        adc render_tile_x
        asl                         ; cell_x = (view_x + tile_x) * 2
        sta city_ptr_x
        clc
        lda view_y
        adc render_tile_y
        asl                         ; cell_y = (view_y + tile_y) * 2
        sta city_ptr_y
        jsr city_cell_ptr
        jsr render_draw_tile
_rv_next:
        inc render_tile_x
        lda render_tile_x
        cmp #MAIN_TILE_COLS
        bne _rv_col

        inc render_tile_y
        lda render_tile_y
        cmp #MAIN_TILE_ROWS
        bne _rv_row
        rts

; Draw a 16x16 tile as its four 8x8 cells. MAP_PTR = the tile's top-left cell in
; Attic; each cell maps to a char via cell_to_char (type quadrant, literal char,
; or road). Cells are read with 32-bit indirect addressing ([MAP_PTR],z),
; z = 0/1/CELL_COLS/CELL_COLS+1.
; MAP_PTR ($F6-$F9) survives set_fcm_char, which only touches PTR ($FC-$FF).
render_draw_tile:
        lda render_tile_x
        asl
        clc
        adc #MAIN_COL
        sta render_screen_col

        lda render_tile_y
        asl
        clc
        adc #MAIN_ROW
        sta render_screen_row

        ldz #0                      ; TL cell, parity 0
        lda [MAP_PTR],z
        ldx #0
        jsr cell_to_char
        jsr rdt_stamp_char         ; common 16-bit write with snc_char_hi
        ldx render_screen_col
        ldy render_screen_row
        jsr set_fcm_char16

        ldz #1                      ; TR cell, parity 1
        lda [MAP_PTR],z
        ldx #1
        jsr cell_to_char
        jsr rdt_stamp_char
        ldx render_screen_col
        inx
        ldy render_screen_row
        jsr set_fcm_char16

        ldz #CELL_COLS              ; BL cell, parity 2
        lda [MAP_PTR],z
        ldx #2
        jsr cell_to_char
        jsr rdt_stamp_char
        ldx render_screen_col
        ldy render_screen_row
        iny
        jsr set_fcm_char16

        ldz #CELL_COLS+1           ; BR cell, parity 3
        lda [MAP_PTR],z
        ldx #3
        jsr cell_to_char
        jsr rdt_stamp_char
        ldx render_screen_col
        inx
        ldy render_screen_row
        iny
        jsr set_fcm_char16
        rts

; Traffic animation step (game_tick, every 8 frames): redraw only the visible
; animated road cells (ROAD_CELL_H / ROAD_CELL_V) instead of the whole view.
; Every other cell's char does not depend on traffic_anim_step, so it stays.
; The map starts on a 64 KB boundary, so a tile's MAP_PTR (lo/hi) is just its
; cell offset city_ptr_lo/hi; walking a row is +2 per tile.
render_traffic_step:
        lda render_view_dirty
        bne _rts_done               ; a full redraw is coming this frame anyway
        lda #FIRST_VISIBLE_TILE_ROW
        sta render_tile_y
_rts_row:
        lda #0
        sta render_tile_x
        lda view_x
        asl
        sta city_ptr_x
        clc
        lda view_y
        adc render_tile_y
        asl
        sta city_ptr_y
        jsr city_cell_ptr           ; MAP_PTR+2/3 = the map; lo/hi = row start
_rts_col:
        lda mm_open                 ; tiles under the minimap window are its own
        beq _rts_draw
        lda render_tile_x
        sec
        sbc mm_tx0
        cmp #MM_TILES_W
        bcs _rts_draw
        lda render_tile_y
        sec
        sbc mm_ty0
        cmp #MM_TILES_H
        bcc _rts_next
_rts_draw:
        lda city_ptr_lo
        sta MAP_PTR
        lda city_ptr_hi
        sta MAP_PTR+1
        ldz #0
        ldx #0
        jsr _rts_quad
        ldz #1
        ldx #1
        jsr _rts_quad
        ldz #CELL_COLS
        ldx #2
        jsr _rts_quad
        ldz #CELL_COLS+1
        ldx #3
        jsr _rts_quad
_rts_next:
        clc                         ; next tile: two cells right
        lda city_ptr_lo
        adc #2
        sta city_ptr_lo
        bcc +
        inc city_ptr_hi
+       inc city_ptr_x
        inc city_ptr_x
        inc render_tile_x
        lda render_tile_x
        cmp #MAIN_TILE_COLS
        bne _rts_col
        inc render_tile_y
        lda render_tile_y
        cmp #MAIN_TILE_ROWS
        bne _rts_row
_rts_done:
        rts
        .cerror (ATTIC_MAP_PHYS & $FFFF) != 0, "render_traffic_step: MAP_PTR lo/hi = the cell offset"

; One quadrant: Z = its offset from the tile's TL cell, X = parity (0..3).
_rts_quad:
        lda [MAP_PTR],z
        cmp #ROAD_CELL_H
        beq +
        cmp #ROAD_CELL_V
        beq +
        rts
+       stx rts_par
        jsr cell_to_char            ; traffic path: reads the traffic array at Z
        sta rts_char
        lda ctc_char_hi
        sta snc_char_hi
        lda render_tile_x           ; screen col = MAIN_COL + tile_x*2 + (parity & 1)
        asl
        clc
        adc #MAIN_COL
        sta rts_col
        lda rts_par
        and #1
        clc
        adc rts_col
        tax
        lda render_tile_y           ; screen row = MAIN_ROW + tile_y*2 + (parity >> 1)
        asl
        clc
        adc #MAIN_ROW
        sta rts_col
        lda rts_par
        lsr
        clc
        adc rts_col
        tay
        lda rts_char
        jmp set_fcm_char16
rts_par:        .byte 0
rts_char:       .byte 0
rts_col:        .byte 0

; Helper: cell_to_char's outputs are A = char low and ctc_char_hi = char high;
; set_fcm_char16 takes A as its low byte too, but reads its high byte from
; snc_char_hi. Copy the high byte across and leave A untouched.
rdt_stamp_char:
        pha
        lda ctc_char_hi
        sta snc_char_hi
        pla
        rts

; A = cell value, X = parity (0-3) -> A = char-id low byte, ctc_char_hi = high byte.
;   ROAD_CELL_H/V               -> animated traffic road chars on sparse phases
;   other ROAD_CELL_FIRST..LAST -> road; the value IS the char (no arithmetic)
;   POWERLINE_CELL_FIRST..LAST  -> power line; the value IS the char
;   TREE_CELL_FIRST..LAST       -> tree;        char = TREE_CHAR_BASE + (value - TREE_CELL_FIRST)
;   WATER_SHORE_CELL_FIRST..LAST -> shoreline;  char = WATER_SHORE_CHAR_BASE + (value - WATER_SHORE_CELL_FIRST)
;   ZONE_CELL_FIRST..LAST       -> zone;        char = ZONE_GEN_BASE + (value - ZONE_CELL_FIRST)
;   POWER_BRIDGE_CELL_FIRST..LAST -> bridge;    char = POWER_BRIDGE_CHAR_BASE + (value - POWER_BRIDGE_CELL_FIRST)
;   RAIL_CELL_FIRST..LAST       -> rail;        char = RAIL_CHAR_BASE + (value - RAIL_CELL_FIRST)
;   DEBRIS_CELL_FIRST..LAST     -> debris;      char = DEBRIS_CHAR_BASE + (value - DEBRIS_CELL_FIRST)
;     (tree .. debris: one table, ctc_rng_*, below)
;   RES_HOUSE_CELL_FIRST..COM_HEAVY_CELL_LAST -> developed zone: a building
;                                 variant picked by zv_char (below)
;   structures (structures.asm rows)   -> char_base + building side-plane byte
;   otherwise (water/ground/power base types) -> 2x2 tile, char = type*4 + parity
;
; The translated ranges, the zone variants and the
; structure-table path all carry into ctc_char_hi: low byte add carry + the hi
; half of the base = the full 16-bit char id. ctc_char_hi defaults to 0 (cleared
; at entry) for the no-translate paths (road, power line, base-type), which
; encode their char id in the 8-bit cell value itself -- those ranges are
; capped at 255 by the cell-encoding budget. The road traffic animation is a
; display-only exception: ROAD_CELL_H/V still live in the 8-bit map range, but
; can render as alternate chars above 255. Any future 1x1 paint tool whose
; art may live above char 255 should use a translated range
; (FIRST..LAST -> CHAR_BASE + offset) the same way trees/zones do, NOT the
; road/powerline "value is the char" shortcut.
cell_to_char:
        pha
        lda #0
        sta ctc_char_hi
        pla
        cmp #ROAD_CELL_H
        beq _ctc_traffic_h
        cmp #ROAD_CELL_V
        beq _ctc_traffic_v
        cmp #ROAD_CELL_FIRST
        bcc _ctc_type
        cmp #ROAD_CELL_LAST+1
        bcc _ctc_done               ; road: A already holds the char
        cmp #POWERLINE_CELL_FIRST
        bcc _ctc_type
        cmp #POWERLINE_CELL_LAST+1
        bcc _ctc_done               ; power line: A already holds the char
        cmp #TREE_CELL_FIRST
        bcc _ctc_struct_scan        ; below trees -> fall through to structure table
        cmp #RES_HOUSE_CELL_FIRST
        bcc _ctc_ranges
        cmp #COM_HEAVY_CELL_LAST+1
        bcs _ctc_ranges
        jmp zv_char                 ; developed zone: a building variant (below)
_ctc_ranges:
        ; Translated ranges: char = value - FIRST + CHAR_BASE = value + delta
        ; (16-bit delta, so a char base above 255 carries into the high byte).
        ldy #CTC_RANGES - 1
_ctc_rl:
        cmp ctc_rng_first,y
        bcc _ctc_rn
        cmp ctc_rng_end,y
        bcc _ctc_rhit
_ctc_rn:
        dey
        bpl _ctc_rl
        bra _ctc_struct_scan
_ctc_rhit:                          ; carry clear from the bcc
        adc ctc_rng_dlo,y
        tax
        lda ctc_rng_dhi,y
        adc #0
        sta ctc_char_hi
        txa
        rts
_ctc_traffic_h:
        jsr _ctc_load_traffic_threshold
        lda traffic_anim_step
        clc
        adc city_ptr_x
        sta ctc_phase
        txa
        and #1                      ; TR/BR are one cell to the right
        clc
        adc ctc_phase
        and #$07                    ; phase 0..7
        cmp ctc_traffic_threshold   ; per-cell threshold from Attic
        bcs _ctc_traffic_h_base
        clc
        adc #<TRAFFIC_ROAD_H_BASE
        pha
        lda #>TRAFFIC_ROAD_H_BASE
        adc #0
        sta ctc_char_hi
        pla
        rts
_ctc_traffic_h_base:
        lda #ROAD_CELL_H
        rts
_ctc_traffic_v:
        jsr _ctc_load_traffic_threshold
        lda traffic_anim_step
        clc
        adc city_ptr_y
        sta ctc_phase
        txa
        lsr                         ; BL/BR are one cell down
        and #1
        clc
        adc ctc_phase
        and #$07
        cmp ctc_traffic_threshold
        bcs _ctc_traffic_v_base
        clc
        adc #<TRAFFIC_ROAD_V_BASE
        pha
        lda #>TRAFFIC_ROAD_V_BASE
        adc #0
        sta ctc_char_hi
        pla
        rts
_ctc_traffic_v_base:
        lda #ROAD_CELL_V
        rts

; Read the Attic traffic_level for the cell currently being processed by
; cell_to_char and stash it in ctc_traffic_threshold. The caller (render_
; draw_tile) has set MAP_PTR at the tile's TL cell and loaded the current
; quadrant's value via [MAP_PTR],z with z = 0 / 1 / CELL_COLS / CELL_COLS+1
; just before calling us; that same z still sits in Z here. We mirror the
; cell base offset into PTR (= ATTIC_TRAFFIC_PHYS + city_ptr_lo/hi) and
; reuse Z to land on this quadrant's traffic entry. MAP_PTR is untouched
; so render_draw_tile's next [MAP_PTR],z read still hits the map.
_ctc_load_traffic_threshold:
        clc
        lda #<ATTIC_TRAFFIC_PHYS
        adc city_ptr_lo
        sta PTR
        lda #>ATTIC_TRAFFIC_PHYS
        adc city_ptr_hi
        sta PTR+1
        lda #`ATTIC_TRAFFIC_PHYS
        adc #0
        sta PTR+2
        lda #(ATTIC_TRAFFIC_PHYS >> 24)
        adc #0
        sta PTR+3
        lda [PTR],z
        sta ctc_traffic_threshold
        rts
_ctc_struct_scan:
        ; Disaster cells (fire / flood / tornado, platform.asm) sit in the gap
        ; below the coal plant: one table lookup, all chars in one 256 page.
        cmp #DISASTER_CELL_FIRST
        bcc _ctc_table_scan
        cmp #DISASTER_CELL_LAST+1
        bcs _ctc_table_scan
        tay
        lda #>DISASTER_ART_BASE
        sta ctc_char_hi
        lda ctc_disaster_tab - DISASTER_CELL_FIRST,y
        rts
_ctc_table_scan:
        ; Structure table: scan rows for a value in [base, base + count). For a
        ; match the map value is only origin / body (or an airport class); the
        ; char is struct_char_base + the building side-plane byte (footprint
        ; position, or the airport's art index) at the same cell offset -- same
        ; Z as the caller's map read, like the traffic threshold above. The
        ; high byte goes to ctc_char_hi -- including any carry from the low-byte
        ; add -- so structures whose art lives above char id 255 render correctly.
        sta ctc_value
        ldy #0
_ctc_struct_loop:
        cpy #struct_count
        bcs _ctc_no_struct
        lda ctc_value
        cmp struct_cell_base,y
        bcc _ctc_struct_next
        sec
        sbc struct_cell_base,y
        cmp struct_val_count,y
        bcc _ctc_struct_hit
_ctc_struct_next:
        iny
        bra _ctc_struct_loop
_ctc_struct_hit:
        jsr bldg_plane_ptr          ; keeps Y and Z
        lda [PTR],z
        cpy #STRUCT_ROW_SEAPORT     ; the seaport: position -> its art char
        bne +
        phx
        tax
        lda seaport_layout,x
        plx
+       clc
        adc struct_char_base_lo,y   ; A = char low (with carry to hi below)
        pha                          ; save char low across the high-byte compute
        lda struct_char_base_hi,y
        adc #0                       ; + carry from the low add
        sta ctc_char_hi
        pla                          ; restore char low for the return
        rts
_ctc_no_struct:
        lda ctc_value               ; restore original cell value for type path
_ctc_type:
        ; Base-type render: char = value*4 + parity. Valid only for TILE_WATER
        ; (0) and TILE_GROUND (1); every other map cell goes through one of the
        ; range translations above. Trap anything else here (unallocated values
        ; in 153..255 reach this via the no-struct fall-through; gaps like
        ; 21..23 reach it via the road/powerline bcc) so an accidental write
        ; doesn't render as `value*4` wrapped into an arbitrary char.
        cmp #2
        bcs _ctc_unknown
        asl
        asl
        sta render_char_base
        txa
        clc
        adc render_char_base
_ctc_done:
        rts
_ctc_unknown:
        ; Sentinel: render water-TL (char 0). A blue square showing up on land
        ; is a clear "this cell value didn't map to anything" signal in xemu.
        lda #0
        rts

; PTR = the building side plane entry of the cell at city_ptr_lo/hi (set by the
; last city_cell_ptr): ATTIC_BLDG_PHYS is 64K-aligned, so the cell offset is
; its low 16 bits. Keeps X, Y, Z. Used by cell_to_char, struct_layout_offset
; and struct_find_origin (lowram.asm) and ovr-sim2's fixup.
bldg_plane_ptr:
        lda city_ptr_lo
        sta PTR
        lda city_ptr_hi
        sta PTR+1
        lda #`ATTIC_BLDG_PHYS
        sta PTR+2
        lda #(ATTIC_BLDG_PHYS >> 24)
        sta PTR+3
        rts

        .include "assets/seaport_layout.asm"
        .cerror * - seaport_layout != SEAPORT_COLS * SEAPORT_ROWS, "seaport layout size"

; FIRE_CELL_A, FIRE_CELL_B, FIRE_CELL_NEW, FLOOD_CELL, TORNADO_CELL -> char low byte.
ctc_disaster_tab:
        .byte <DISASTER_ART_BASE, <DISASTER_ART_BASE + 1, <DISASTER_ART_BASE
        .byte <DISASTER_ART_BASE + 2, <DISASTER_ART_BASE + 3
        .byte <DISASTER_ART_BASE + 4, <DISASTER_ART_BASE + 5
        .cerror (>DISASTER_ART_BASE) != (>(DISASTER_ART_BASE + DISASTER_ART_COUNT - 1)), "disaster chars must share one 256-char page"
        .cerror DISASTER_CELL_LAST - DISASTER_CELL_FIRST != 6, "disaster_char_tab expects seven disaster cells"

; cell_to_char's translated ranges: first value, last value + 1, char delta
; (CHAR_BASE - FIRST, 16-bit).
CTC_RNG = [(TREE_CELL_FIRST, TREE_CELL_LAST, TREE_CHAR_BASE), (WATER_SHORE_CELL_FIRST, WATER_SHORE_CELL_LAST, WATER_SHORE_CHAR_BASE), (ZONE_CELL_FIRST, ZONE_CELL_LAST, ZONE_GEN_BASE), (POWER_BRIDGE_CELL_FIRST, POWER_BRIDGE_CELL_LAST, POWER_BRIDGE_CHAR_BASE), (RAIL_CELL_FIRST, RAIL_CELL_LAST, RAIL_CHAR_BASE), (DEBRIS_CELL_FIRST, DEBRIS_CELL_LAST, DEBRIS_CHAR_BASE)]
CTC_RANGES = len(CTC_RNG)
ctc_rng_first:  .byte CTC_RNG[:,0]
ctc_rng_end:    .byte CTC_RNG[:,1] + 1
ctc_rng_dlo:    .byte <(CTC_RNG[:,2] - CTC_RNG[:,0])
ctc_rng_dhi:    .byte >(CTC_RNG[:,2] - CTC_RNG[:,0])
        .cerror TREE_CELL_FIRST > RES_HOUSE_CELL_FIRST || DEBRIS_CELL_LAST >= RES_HOUSE_CELL_FIRST, "cell_to_char: the translated ranges sit between the power lines and the developed zones"

;---------------------------------------------------------------------------------------
; Zone variants (display only). A developed zone cell (RES_HOUSE_CELL_FIRST ..
; COM_HEAVY_CELL_LAST: tier = (value - first) / 9 -- 0 houses, 1 apartments,
; 2 industrial, 3 commercial -- and footprint position pos = dy*3+dx) is drawn
; from one of several pictures (tools/art/gen_zonevar.py, tables in
; shared/zonevar_art.asm). The choice depends only on the zone origin and the
; land value there, so a zone keeps its look while the land value holds and
; "evolves" when it moves to another band:
;   band   = the origin's block against zv_thr (0..3): land value for houses
;            and industry, people density + land value / 4 for apartments and
;            commercial (the dense core gets towers and skyscrapers)
;   choice = a hash of the origin's cell coordinates, 0..3
;   slot   = zv_band[tier*4 + band] + choice;  char = zv_slot[slot] + pos.
; Houses are per cell instead: every cell is its own lot, hashed on its own
; coordinates, and the slot is a one-char house (pos is not added).
; In: A = value, X = parity (0..3), city_ptr_x/y = the tile's top-left cell (or
; the cell itself with X = 0, as blink_cell does). Out: like cell_to_char.
; Clobbers X, Y, Z, PTR.
;---------------------------------------------------------------------------------------
        .cerror LYR_LV != 0, "zv_char reads the land-value layer at LAYER_PHYS + row*64 + col"
        .cerror APT_CELL_FIRST != RES_HOUSE_CELL_FIRST + 9 || IND_HEAVY_CELL_FIRST != APT_CELL_FIRST + 9 || COM_HEAVY_CELL_FIRST != IND_HEAVY_CELL_FIRST + 9, "zv_char: tiers are consecutive 9-value blocks: houses, apartments, industrial, commercial"
zv_char:
        sec
        sbc #RES_HOUSE_CELL_FIRST
        ldy #0
-       cmp #9
        bcc +
        sbc #9
        iny
        bra -
+       sta zv_pos
        sty zv_tier
        txa                         ; this cell = city_ptr + parity
        and #1
        clc
        adc city_ptr_x
        sta zv_x
        txa
        lsr
        clc
        adc city_ptr_y
        sta zv_y
        cpy #0
        beq +                       ; houses: the cell is its own lot
        ldx zv_pos                  ; others: back to the zone origin
        lda zv_x
        sec
        sbc offset_to_dx,x
        sta zv_x
        lda zv_y
        sec
        sbc offset_to_dy,x
        sta zv_y
+       lda zv_y                    ; land value: padded block row ((y+1) >> 2) + 1
        inc a
        lsr
        lsr
        inc a
        sta PTR+1
        lda #0                      ; row * LAYER_STRIDE (64)
        lsr PTR+1
        ror a
        lsr PTR+1
        ror a
        sta PTR
        lda zv_x                    ; + padded column ((x+1) >> 2) + 1 (< 64)
        inc a
        lsr
        lsr
        inc a
        ora PTR
        sta PTR
        lda #`LAYER_PHYS
        sta PTR+2
        lda #LAYER_PHYS >> 24
        sta PTR+3
        ldz #0
        lda [PTR],z                 ; land value
        ldy zv_tier
        ldx zv_thr_off,y
        cpy #ZV_TIER_APT
        beq _zvc_dense
        cpy #ZV_TIER_COM
        bne _zvc_band
_zvc_dense:                         ; apartments / commercial: people density + land value / 4
        lsr                         ; (land value alone misses the core: crime and
        lsr                         ; pollution pull it down downtown)
        sta zv_t
        lda PTR+1
        ora #LYR_DENS
        sta PTR+1
        lda [PTR],z
        clc
        adc zv_t
        bcc _zvc_band
        lda #255
_zvc_band:
        ldy #3
-       cmp zv_thr,x
        bcc +
        inx
        dey
        bne -
+       tya
        eor #3                      ; band = 3 - Y
        sta zv_t
        lda zv_tier
        asl
        asl
        ora zv_t
        tax                         ; X = tier*4 + band
        lda zv_y                    ; choice = (T[(x + T[y & 15]) & 15] + x/16 + y/8) & 3
        and #15
        tay
        lda zv_hash,y
        clc
        adc zv_x
        and #15
        tay
        lda zv_hash,y
        sta zv_t
        lda zv_x
        lsr
        lsr
        lsr
        lsr
        clc
        adc zv_t
        sta zv_t
        lda zv_y
        lsr
        lsr
        lsr
        clc
        adc zv_t
        and #3
        clc
        adc zv_band,x
        tay                         ; Y = slot
        lda zv_tier
        beq +                       ; houses: A = 0
        lda zv_pos
+       clc
        adc zv_slot_lo,y
        tax
        lda zv_slot_hi,y
        adc #0
        sta ctc_char_hi
        txa
        rts

; Band thresholds per tier. Land value is ~40 + downtown bonus (0..40) +
; scenery - pollution / 2 - crime / 4; density is the blurred people layer.
ZV_TIER_APT = 1
ZV_TIER_COM = 3
zv_thr_off:     .byte 0, 3, 6, 9
zv_thr:         .byte 64, 82, 98    ; houses: land value
                .byte 40, 66, 92    ; apartments: density + land value / 4
                .byte 64, 82, 98    ; industrial: land value
                .byte 40, 66, 92    ; commercial: density + land value / 4
zv_hash:        .byte 73, 40, 5, 135, 62, 230, 126, 18, 69, 61, 2, 15, 68, 99, 56, 93
zv_band:        .byte ZV_BAND_FIRST
zv_slot_lo:     .byte <ZV_SLOT_IDS
zv_slot_hi:     .byte >ZV_SLOT_IDS
zv_pos:         .byte 0
zv_tier:        .byte 0
zv_x:           .byte 0
zv_y:           .byte 0
zv_t:           .byte 0

; Redraw the single viewport tile containing cell (city_ptr_x, city_ptr_y), if
; that tile is currently visible; otherwise do nothing. Paint paths use this so
; dropping a tile redraws only the affected tile -- a full render_viewport every
; paint frame races the raster and flashes map content through the chrome at the
; top. The painted tile is always below the chrome (cursor Y is clamped), so a
; targeted redraw never touches the overlap rows.
render_redraw_cell_tile:
        lda city_ptr_x
        lsr                         ; map tile x = cell x / 2
        sec
        sbc view_x                  ; viewport-relative tile x
        bcc _rrct_skip              ; left of viewport
        cmp #MAIN_TILE_COLS
        bcs _rrct_skip              ; right of viewport
        sta render_tile_x

        lda city_ptr_y
        lsr                         ; map tile y = cell y / 2
        sec
        sbc view_y                  ; viewport-relative tile y
        bcc _rrct_skip              ; above viewport
        cmp #MAIN_TILE_ROWS
        bcs _rrct_skip              ; below viewport
        cmp #FIRST_VISIBLE_TILE_ROW
        bcc _rrct_skip              ; hidden under top chrome (overlap rows)
        sta render_tile_y

        clc                         ; cell ptr = (view + tile) * 2 (tile top-left)
        lda view_x
        adc render_tile_x
        asl
        sta city_ptr_x
        clc
        lda view_y
        adc render_tile_y
        asl
        sta city_ptr_y
        jsr city_cell_ptr
        jmp render_draw_tile
_rrct_skip:
        rts

;---------------------------------------------------------------------------------------
; Unpowered blink (display only). Every BLINK_FRAMES frames blink_phase flips.
; On the bolt phase the middle cell of every unpowered zone / power-using
; building on screen shows the bolt char (BOLT_CHAR_ID); on the other phase the
; middle cell of every such origin -- powered or not -- is redrawn from the map,
; so a zone that just got power is never left showing a bolt. Only screen RAM
; changes: the map, the power array, saves and the minimap never see the bolt.
; A full redraw (scroll, popup close) just wipes the bolts until the next bolt
; phase; while a popup is open nothing is drawn (its close repaints the map).
; Middle cell: (1,1) from the origin for 3x3 zones / stations, the 4x4
; stadium and the 8x8 seaport (its warehouse roof), (7,7) for the 16x16 airport.
;---------------------------------------------------------------------------------------
BLINK_FRAMES            = 30        ; frames per phase (~0.5 s)
BLINK_MARGIN            = 7         ; scan this many cells left of / above the view: an
                                    ; origin off screen can have its middle cell on it
        .cerror BLINK_MARGIN < FIRST_VISIBLE_TILE_ROW * 2, "blink_update: BLINK_MARGIN below the hidden rows"
        .cerror BLINK_MARGIN < AIRPORT_COLS / 2 - 1, "blink_update: BLINK_MARGIN must reach the airport's middle cell"

blink_update:
        lda pwr_busy                ; power array half built: wait for the flood
        beq +
        rts
+       lda overlay_active
        beq +
        lda #0
        sta blink_phase
        rts
+       dec blink_timer
        bpl _blu_done
        lda #BLINK_FRAMES - 1
        sta blink_timer
        lda blink_phase
        eor #1
        sta blink_phase
        ; cells bl_x .. bl_xend-1, rows bl_y .. bl_yend-1
        lda view_y
        asl
        pha
        clc
        adc #MAIN_TILE_ROWS * 2
        sta bl_yend
        pla
        sec
        sbc #BLINK_MARGIN - FIRST_VISIBLE_TILE_ROW * 2
        bcs +
        lda #0
+       sta bl_y
        lda view_x
        asl
        pha
        clc
        adc #MAIN_TILE_COLS * 2
        sta bl_xend
        pla
        sec
        sbc #BLINK_MARGIN
        bcs +
        lda #0
+       sta bl_x
_blu_row:
        lda bl_x
        sta city_ptr_x
        lda bl_y
        sta city_ptr_y
        jsr city_cell_ptr
        ldz #0
_blu_col:
        lda [MAP_PTR],z
        tax
        lda power_cell_class,x      ; one lookup rejects all but blink origins
        and #PCC_BLINK              ; (table built by every power recompute)
        beq _blu_next
        txa
        jsr blink_middle            ; carry set: an origin, X = middle offset
        bcc _blu_next
        stx bl_mid
        tza
        sta bl_z
        jsr power_ptr_into_map      ; the same cell in the power array (Z kept)
        lda [MAP_PTR],z
        beq _blu_draw               ; unpowered
        lda blink_phase
        bne _blu_fix                ; powered: no bolt
_blu_draw:
        clc
        lda bl_x
        adc bl_z
        adc bl_mid
        sta city_ptr_x
        clc
        lda bl_y
        adc bl_mid
        sta city_ptr_y
        jsr blink_cell
_blu_fix:
        lda bl_x                    ; back to the row
        sta city_ptr_x
        lda bl_y
        sta city_ptr_y
        jsr city_cell_ptr
        ldz bl_z
_blu_next:
        inz
        tza
        clc
        adc bl_x
        cmp bl_xend
        bcc _blu_col
        inc bl_y
        lda bl_y
        cmp bl_yend
        bcc _blu_row
_blu_done:
        rts

; A = map value -> carry set and X = the middle cell's offset (dx = dy) when it
; is the origin of a zone or of a building that needs power. Keeps A.
blink_middle:
        ldx #1
        jsr is_zone_origin_value
        bcs _blm_yes
        cmp #POLICE_CELL_FIRST
        beq _blm_yes
        cmp #FIRESTATION_CELL_FIRST
        beq _blm_yes
        cmp #STADIUM_CELL_FIRST
        beq _blm_yes
        cmp #SEAPORT_CELL_FIRST
        beq _blm_yes
        ldx #AIRPORT_COLS / 2 - 1
        cmp #AIRPORT_CELL_FIRST
        beq _blm_yes
        clc
        rts
_blm_yes:
        sec
        rts

; city_ptr_x / y = a middle cell: draw it (the bolt, or its map char) if it is
; inside the visible map and not under the minimap window.
blink_cell:
        lda view_x
        asl
        sta bl_t
        lda city_ptr_x
        sec
        sbc bl_t
        bcc _blc_skip
        cmp #MAIN_TILE_COLS * 2
        bcs _blc_skip
        sta bl_cx
        lda view_y
        asl
        sta bl_t
        lda city_ptr_y
        sec
        sbc bl_t
        bcc _blc_skip
        cmp #MAIN_TILE_ROWS * 2
        bcs _blc_skip
        cmp #FIRST_VISIBLE_TILE_ROW * 2
        bcc _blc_skip
        sta bl_cy
        lda mm_open
        beq _blc_draw
        lda bl_cx
        lsr
        sec
        sbc mm_tx0
        cmp #MM_TILES_W
        bcs _blc_draw
        lda bl_cy
        lsr
        sec
        sbc mm_ty0
        cmp #MM_TILES_H
        bcc _blc_skip
_blc_draw:
        lda blink_phase
        beq _blc_map
        lda #>BOLT_CHAR_ID
        sta snc_char_hi
        lda #<BOLT_CHAR_ID
        bra _blc_put
_blc_map:
        jsr city_cell_ptr
        ldz #0
        lda [MAP_PTR],z
        ldx #0                      ; zone / building cells ignore the parity
        jsr cell_to_char
        ldx ctc_char_hi
        stx snc_char_hi
_blc_put:
        pha
        lda bl_cx
        clc
        adc #MAIN_COL
        tax
        lda bl_cy
        clc
        adc #MAIN_ROW
        tay
        pla
        jmp set_fcm_char16
_blc_skip:
        rts

blink_timer:    .byte 0
blink_phase:    .byte 0             ; 1 = bolts showing
bl_t:           .byte 0
bl_x:           .byte 0
bl_y:           .byte 0
bl_xend:        .byte 0
bl_yend:        .byte 0
bl_z:           .byte 0
bl_mid:         .byte 0
bl_cx:          .byte 0
bl_cy:          .byte 0

render_col:
        .byte 0
render_row:
        .byte 0
render_tile_x:
        .byte 0
render_tile_y:
        .byte 0
render_tile_id:
        .byte 0
render_char_base:
        .byte 0
ctc_value:                  ; cell_to_char: saved cell value across the struct loop
        .byte 0
ctc_phase:                  ; cell_to_char: temporary traffic phase
        .byte 0
ctc_traffic_threshold:      ; cell_to_char: per-cell traffic level (0..4)
        .byte 0             ; read from Attic by ctc_load_traffic_threshold
ctc_char_hi:                ; cell_to_char: high byte of the 16-bit char id (A holds low)
        .byte 0
render_screen_col:
        .byte 0
render_screen_row:
        .byte 0
render_fill_tile:
        .byte 0
render_fill_left:
        .byte 0
render_fill_top:
        .byte 0
render_fill_w:
        .byte 0
render_fill_h:
        .byte 0
render_fill_cols:
        .byte 0
render_fill_rows:
        .byte 0
render_ui_dirty:
        .byte 0
render_view_dirty:
        .byte 0
