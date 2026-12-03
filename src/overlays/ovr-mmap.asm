;=======================================================================================
; Minimap data overlays (PRG, compiles to $A000).
;
; Streamed in by mmap_ovr_call (disaster.asm) from minimap.asm, only while no
; popup owns the $A000 window. Read-only: nothing here is written back.
; Entry: A = MMAP_FN_RENDER (draw the 120x100 pixels for mm_mode 1..8, same
; layout and viewport rectangle as minimap_render_pixels) or MMAP_FN_TITLE
; (write mm_mode's label into the title bar buffer mm_title).
;
; Modes (clicking the minimap title label cycles them):
;   0 MAP         plain map (resident renderer)
;   1 ZONES       R green, C cyan, I yellow, roads grey, rest dark
;   2 POWER       powered buildings yellow, unpowered red, lines + plants white
;   3 TRAFFIC     roads by traffic level: grey, green, yellow, orange, red
;   4 POLLUTION   \
;   5 CRIME        |  4x4-cell block layers as a heat scale:
;   6 LAND VALUE   |  dark grey 0, green <64, yellow <128, orange <192, red
;   7 POLICE       |  (police / fire = station coverage)
;   8 FIRE COVER  /
;=======================================================================================

        .cpu "45gs02"
        .include "../../target/mega-simcity.lbl"

        * = OVR_WINDOW_ADDR

AUX_PTR                 = $D4       ; power / traffic row pointer (landvalue scratch ZP)
MAP2_PTR                = $D8       ; second cell row of the tile (traffic mode)
TRF2_PTR                = $DC

; pixel colours (palette indices)
C_DARK                  = $0B
C_WATER                 = $08
C_GREY                  = $0C
C_GREEN                 = $07
C_YELLOW                = $06
C_ORANGE                = $09
C_RED                   = $0D
C_WHITE                 = $0F
C_CYAN                  = $0E
C_POWER                 = $0A

; mm_kind classes
K_OTHER                 = 0
K_WATER                 = 1
K_ROAD                  = 2         ; carries traffic
K_LINE                  = 3         ; power line / plant / power bridge
K_RES                   = 4
K_COM                   = 5
K_IND                   = 6
K_BLDG                  = 7         ; other power consumer (police, fire, specials)
K_RAIL                  = 8

; Road cell at [map],z? Remember it and keep the busiest traffic level.
TSAMPLE .macro map, trf
        lda [\map],z
        tax
        lda mm_kind,x
        cmp #K_ROAD
        bne +
        sta mr_road
        lda [\trf],z
        cmp mr_best
        bcc +
        sta mr_best
+
.endmacro

mmap_entry:
        cmp #MMAP_FN_TITLE
        beq mmap_title
        jmp mmap_render

;---------------------------------------------------------------------------------------
; Title label
;---------------------------------------------------------------------------------------
mmap_title:
        lda mm_mode
        asl
        tax
        lda label_tab,x
        sta _mt_src+1
        lda label_tab+1,x
        sta _mt_src+2
        ldx #MM_TITLE_LEN - 1
_mt_src:
        lda $FFFF,x
        sta mm_title,x
        dex
        bpl _mt_src
        rts

        .enc "mmtitle"
        .cdef "AZ", UI_TEXT_A
        .cdef "  ", UI_TILE_PANEL
label_tab:
        .word lbl_map, lbl_zones, lbl_power, lbl_traffic, lbl_poll
        .word lbl_crime, lbl_lv, lbl_police, lbl_fire
        .cerror (* - label_tab) / 2 != MM_MODE_COUNT, "one label per minimap mode"
lbl_map:        .text "MAP        "
lbl_zones:      .text "ZONES      "
lbl_power:      .text "POWER      "
lbl_traffic:    .text "TRAFFIC    "
lbl_poll:       .text "POLLUTION  "
lbl_crime:      .text "CRIME      "
lbl_lv:         .text "LAND VALUE "
lbl_police:     .text "POLICE     "
lbl_fire:       .text "FIRE COVER "
        .cerror * - lbl_fire != MM_TITLE_LEN, "labels are MM_TITLE_LEN wide"
        .enc "none"

;---------------------------------------------------------------------------------------
; Render
;---------------------------------------------------------------------------------------
mmap_render:
        lda mm_mode
        cmp #8
        bne +
        jsr firecov_build           ; coverage is cheap; always current
+       ldx mm_mode
        lda mode_layer,x
        sta mr_layer
        lda view_y                  ; viewport rectangle (as minimap_render_pixels)
        clc
        adc #1
        sta mm_ry0
        lda view_y
        clc
        adc #MAIN_TILE_ROWS - 1
        sta mm_ry1
        lda view_x
        clc
        adc #MM_PAD_X
        sta mm_rx0
        lda view_x
        clc
        adc #MAIN_TILE_COLS - 1 + MM_PAD_X
        sta mm_rx1

        lda #0
        sta mm_ty
        sta mm_rowoff
        sta mm_rowoff+1
_mr_row:
        lda mm_rowoff
        sta MAP_PTR
        sta AUX_PTR
        lda mm_rowoff+1
        sta MAP_PTR+1
        sta AUX_PTR+1
        lda #`ATTIC_MAP_PHYS
        sta MAP_PTR+2
        lda #ATTIC_MAP_PHYS >> 24
        sta MAP_PTR+3
        sta AUX_PTR+3
        lda mm_mode
        cmp #3
        bne +
        lda #`ATTIC_TRAFFIC_PHYS
        bra ++
+       lda #`ATTIC_POWER_PHYS
+       sta AUX_PTR+2
        ; second cell row of this tile row (traffic samples all four cells:
        ; a road on an odd row / column would miss the top-left sample)
        clc
        lda mm_rowoff
        adc #<CELL_COLS
        sta MAP2_PTR
        sta TRF2_PTR
        lda mm_rowoff+1
        adc #>CELL_COLS
        sta MAP2_PTR+1
        sta TRF2_PTR+1
        lda #`ATTIC_MAP_PHYS
        sta MAP2_PTR+2
        lda #`ATTIC_TRAFFIC_PHYS
        sta TRF2_PTR+2
        lda #ATTIC_MAP_PHYS >> 24
        sta MAP2_PTR+3
        sta TRF2_PTR+3
        lda mr_layer
        cmp #$FF
        beq +                       ; not a layer mode (layer ids reach $90: no bmi)
        lda mm_ty                   ; block row = ty / 2 (+1 border)
        lsr
        inc a
        ldx mr_layer
        ldy #LYR_SLOT0
        jsr lyr_row_ptr
+
        ldy #MM_PAD_X
        lda #0
        sta mr_z
_mr_px:
        ldz mr_z
        lda [MAP_PTR],z
        tax
        lda mm_kind,x
        sta mr_kind
        cmp #K_WATER
        bne +
        lda #C_WATER
        jmp _mr_put
+       ldx mm_mode
        cpx #1
        beq _mr_zones
        cpx #2
        beq _mr_power
        cpx #3
        beq _mr_traffic
        ; layer heat
        tya
        sec
        sbc #MM_PAD_X
        lsr
        inc a
        taz
        lda [LYR_P0],z
        beq _mr_dark
        cmp #64
        bcc _mr_green
        cmp #128
        bcc _mr_yellow
        cmp #192
        bcc _mr_orange
        lda #C_RED
        bra _mr_put
_mr_green:
        lda #C_GREEN
        bra _mr_put
_mr_yellow:
        lda #C_YELLOW
        bra _mr_put
_mr_orange:
        lda #C_ORANGE
        bra _mr_put
_mr_dark:
        lda #C_DARK
        bra _mr_put

_mr_zones:
        ldx mr_kind
        lda zone_col,x
        bra _mr_put

_mr_power:
        lda mr_kind
        cmp #K_LINE
        beq _mr_white
        cmp #K_RES
        bcc _mr_dark
        cmp #K_RAIL
        bcs _mr_dark
        lda [AUX_PTR],z             ; consumer: powered?
        beq +
        lda #C_POWER
        bra _mr_put
+       lda #C_RED
        bra _mr_put
_mr_white:
        lda #C_WHITE
        bra _mr_put

_mr_traffic:
        lda #0
        sta mr_road
        sta mr_best
        #TSAMPLE MAP_PTR, AUX_PTR
        inz
        #TSAMPLE MAP_PTR, AUX_PTR
        #TSAMPLE MAP2_PTR, TRF2_PTR
        dez
        #TSAMPLE MAP2_PTR, TRF2_PTR
        lda mr_road
        bne +
        jmp _mr_dark
+       lda mr_best
        cmp #5
        bcc +
        lda #4
+       tax
        lda traffic_col,x

_mr_put:
        sta mm_line,y
        inc mr_z
        inc mr_z
        iny
        cpy #MM_PAD_X + CITY_COLS
        beq +
        jmp _mr_px
+
        ; viewport rectangle
        lda mm_ty
        cmp mm_ry0
        bcc _mr_copy
        cmp mm_ry1
        beq _mr_hedge
        bcs _mr_copy
        cmp mm_ry0
        beq _mr_hedge
        lda #MM_C_RECT
        ldy mm_rx0
        sta mm_line,y
        ldy mm_rx1
        sta mm_line,y
        bra _mr_copy
_mr_hedge:
        lda #MM_C_RECT
        ldy mm_rx0
-       sta mm_line,y
        cpy mm_rx1
        beq _mr_copy
        iny
        bra -

_mr_copy:
        lda mm_ty
        clc
        adc #MM_PAD_Y
        sta mm_py
        and #7
        asl
        asl
        asl
        sta mm_tmp
        lda mm_py
        lsr
        lsr
        lsr
        asl
        asl
        sta mm_tmp2
        clc
        lda #<MM_CHAR_ADDR
        adc mm_tmp
        sta PTR
        lda #>MM_CHAR_ADDR
        adc mm_tmp2
        sta PTR+1
        lda #`CHAR_DATA
        sta PTR+2
        lda #0
        sta PTR+3
        ldx #0
_mr_cc:
        ldz #0
-       lda mm_line,x
        sta [PTR],z
        inx
        inz
        cpz #8
        bne -
        clc
        lda PTR
        adc #64
        sta PTR
        bcc +
        inc PTR+1
+       cpx #MM_CONTENT_COLS * 8
        bne _mr_cc

        clc
        lda mm_rowoff
        adc #<(CELL_COLS * 2)
        sta mm_rowoff
        lda mm_rowoff+1
        adc #>(CELL_COLS * 2)
        sta mm_rowoff+1
        inc mm_ty
        lda mm_ty
        cmp #CITY_ROWS
        beq +
        jmp _mr_row
+       rts

; layer per mode ($FF = not a layer mode)
mode_layer:
        .byte $FF, $FF, $FF, $FF, LYR_POLL, LYR_CRIME, LYR_LV, LYR_POLICE, LYR_FIRE
        .cerror * - mode_layer != MM_MODE_COUNT, "mode_layer: one entry per mode"
zone_col:       ; by K_*
        .byte C_DARK, C_WATER, C_GREY, C_DARK, C_GREEN, C_CYAN, C_YELLOW, C_DARK, C_DARK
traffic_col:
        .byte C_GREY, C_GREEN, C_YELLOW, C_ORANGE, C_RED

mm_kind:
        .for v = 0, v < 256, v += 1
        .if v == TILE_WATER || (v >= WATER_SHORE_CELL_FIRST && v <= WATER_SHORE_CELL_LAST) || v == FLOOD_CELL
        .byte K_WATER
        .elsif v == ROAD_CELL_H_POWER || v == ROAD_CELL_V_POWER
        .byte K_LINE
        .elsif v >= ROAD_CELL_FIRST && v <= ROAD_CELL_LAST
        .byte K_ROAD
        .elsif (v >= POWERLINE_CELL_FIRST && v <= POWERLINE_CELL_LAST) || (v >= POWER_BRIDGE_CELL_FIRST && v <= POWER_BRIDGE_CELL_LAST) || (v >= COALPP_CELL_FIRST && v <= NUCLEARPP_CELL_LAST)
        .byte K_LINE
        .elsif v >= RAIL_CELL_FIRST && v <= RAIL_CELL_LAST
        .byte K_RAIL
        .elsif (v >= ZONE_CELL_FIRST && v < ZONE_CELL_FIRST + 9) || (v >= RES_HOUSE_CELL_FIRST && v <= APT_CELL_LAST)
        .byte K_RES
        .elsif (v >= ZONE_CELL_FIRST + 9 && v < ZONE_CELL_FIRST + 18) || (v >= COM_HEAVY_CELL_FIRST && v <= COM_HEAVY_CELL_LAST)
        .byte K_COM
        .elsif (v >= ZONE_CELL_FIRST + 18 && v <= ZONE_CELL_LAST) || (v >= IND_HEAVY_CELL_FIRST && v <= IND_HEAVY_CELL_LAST)
        .byte K_IND
        .elsif (v >= POLICE_CELL_FIRST && v <= POLICE_CELL_LAST) || (v >= FIRESTATION_CELL_FIRST && v <= AIRPORT_CELL_LAST) || (v >= SPECIAL_CELL_FIRST && v <= SPECIAL_CELL_LAST)
        .byte K_BLDG
        .else
        .byte K_OTHER
        .fi
        .next

mr_layer:       .byte 0
mr_z:           .byte 0
mr_kind:        .byte 0
mr_road:        .byte 0
mr_best:        .byte 0

        .include "firecov.asm"

        .cerror * > OVR_WINDOW_ADDR + OVR_WINDOW_SIZE, "ovr-mmap overflows the overlay window"
