;=======================================================================================
; Map actors: hardware sprites 6 and 7 drawn over the city. The movement logic
; lives in the lowram segment; drawing and state in the main segment.
;
;   slot 0 (sprite 6): the monster while it walks (ovr-sim exports its cell
;                      every tick), otherwise a plane taking off from a powered
;                      airport now and then and flying off the map east or west.
;   slot 1 (sprite 7): the fire truck while a fire burns (ovr-sim drives it one
;                      cell per tick from the first fire station towards the
;                      first fire, and fires within one cell of it go out),
;                      otherwise a ship that sails out of a powered seaport over
;                      open water, turning back at the shore.
;
; Positions are world pixels (cell * 8 + 4 = cell centre); sprites are 16x16
; shapes (assets/actor_shapes.asm, DMA'd to ACTOR_SPR_ADDR by the loader) drawn
; centred on that point. An actor is only shown when its whole sprite is
; inside the visible map (not under the toolbar / top chrome), and never while
; a popup or the minimap window is open, so the sprites never cover UI.
;
; ovr-sim owns ACT_MONSTER / ACT_TRUCK (it calls actor_place_cell); actors_frame
; drops them as soon as disaster_active says the disaster is over (New City,
; load, burnt out) and runs the plane / ship itself.
;=======================================================================================

ACT_NONE                = 0
ACT_MONSTER             = 1
ACT_TRUCK               = 2
ACT_PLANE               = 3
ACT_SHIP                = 4

ACT_PLANE_GAP           = 100       ; x 8 frames between planes (~13 s)
ACT_SHIP_GAP            = 60        ; x 8 frames between ships (~8 s)
ACT_SHIP_LIFE           = 250       ; ship moves (1 px every 4 frames) before it docks

ACT_VIS_W               = MAIN_TILE_COLS * CITY_TILE_PIXELS - 16
ACT_VIS_TOP             = FIRST_VISIBLE_TILE_ROW * CITY_TILE_PIXELS
ACT_VIS_H               = (MAIN_TILE_ROWS - FIRST_VISIBLE_TILE_ROW) * CITY_TILE_PIXELS - 16
ACT_SPR_PTR             = ACTOR_SPR_ADDR / 64
ACT_WORLD_W             = CELL_COLS * 8

        .section lowram

; One-time sprite setup for sprites 6 and 7 (after sprites_init).
actors_init:
        lda #$C0
        trb SPRITE_ENABLE
        trb SPRITE_X_MSB
        trb SPRITE_MULTICOLOR
        trb SPRITE_X_EXPAND
        trb SPRITE_Y_EXPAND
        trb SPRITE_PRIORITY         ; in front of the map chars
        trb VIC4_SPRXMSB9
        trb VIC4_SPRYMSB8
        trb VIC4_SPRYMSB9
        lda #0
        sta actor_kind
        sta actor_kind+1
        rts

; X = slot, A = kind, act_cx / act_cy = cell. Sets the actor's cell and its
; world-pixel position (cell centre). Preserves X.
actor_place_cell:
        sta actor_kind,x
        lda act_cx
        sta actor_cx,x
        jsr _apc_px
        sta actor_xl,x
        lda act_hi
        sta actor_xh,x
        lda act_cy
        sta actor_cy,x
        jsr _apc_px
        sta actor_yl,x
        lda act_hi
        sta actor_yh,x
        rts
_apc_px:                            ; A = cell -> A = lo, act_hi = hi of cell*8+4
        sta act_lo
        lda #0
        sta act_hi
        asl act_lo
        rol act_hi
        asl act_lo
        rol act_hi
        asl act_lo
        rol act_hi
        lda act_lo
        ora #4
        rts

; Once a frame, after sprites_refresh.
actors_frame:
        inc act_frame
        ; drop monster / truck once ovr-sim says that disaster is over
        lda actor_kind
        cmp #ACT_MONSTER
        bne +
        lda disaster_active
        and #DIS_ACTIVE_MONSTER
        bne +
        sta actor_kind
+       lda actor_kind+1
        cmp #ACT_TRUCK
        bne +
        lda disaster_active
        and #DIS_ACTIVE_FIRE
        bne +
        sta actor_kind+1
+       jsr act_run_plane
        jsr act_run_ship
        ldx #1
-       jsr act_draw
        dex
        bpl -
        rts

;--- plane (slot 0) ---------------------------------------------------------------------
act_run_plane:
        lda actor_kind
        beq _ap_idle
        cmp #ACT_PLANE
        bne _ap_done                ; the monster has the slot
        ldx #0
        jsr act_move
        lda actor_xl                ; off the world (or wrapped below 0)?
        cmp #<ACT_WORLD_W
        lda actor_xh
        sbc #>ACT_WORLD_W
        bcc _ap_done
        lda #0
        sta actor_kind
        lda #ACT_PLANE_GAP
        sta act_plane_wait
_ap_done:
        rts
_ap_idle:
        jsr act_tick8
        bne _ap_done
        lda act_plane_wait
        beq +
        dec act_plane_wait
        rts
+       lda demand_have+2           ; powered airports
        beq _ap_done
        ldx #2
        jsr act_special_cell
        lda act_cx                  ; centre of the 16x16 airport
        clc
        adc #AIRPORT_COLS / 2
        sta act_cx
        lda act_cy
        clc
        adc #AIRPORT_ROWS / 2
        sta act_cy
        ldx #0
        lda #ACT_PLANE
        jsr actor_place_cell
        lda #0
        sta actor_dy
        lda VIC_RASTER              ; east or west
        eor act_frame
        and #1
        bne +
        lda #$FF
+       sta actor_dx
        rts

;--- ship (slot 1) ----------------------------------------------------------------------
act_run_ship:
        lda actor_kind+1
        beq _as_idle
        cmp #ACT_SHIP
        bne _as_done                ; the fire truck has the slot
        lda act_frame
        and #3
        bne _as_done
        dec act_ship_moves
        beq _as_end
        lda actor_xl+1              ; at a cell centre: look at the cell ahead
        ora actor_yl+1
        and #7
        cmp #4
        bne _as_step
        ldx #1
        jsr act_cell_of
        clc
        lda act_cx
        adc actor_dx+1
        sta city_ptr_x
        clc
        lda act_cy
        adc actor_dy+1
        sta city_ptr_y
        jsr act_is_water
        beq _as_step
        sec                         ; shore ahead: turn round
        lda #0
        sbc actor_dx+1
        sta actor_dx+1
        sec
        lda #0
        sbc actor_dy+1
        sta actor_dy+1
_as_step:
        ldx #1
        jmp act_move
_as_end:
        lda #0
        sta actor_kind+1
        lda #ACT_SHIP_GAP
        sta act_ship_wait
_as_done:
        rts
_as_idle:
        jsr act_tick8
        bne _as_done
        lda act_ship_wait
        beq +
        dec act_ship_wait
        rts
+       lda demand_have+1           ; powered seaports
        beq _as_done
        ldx #1
        jsr act_special_cell        ; act_cx / act_cy = seaport origin
        ldy #3                      ; first open-water cell beside it
_as_try:
        clc
        lda act_cx
        adc act_spot_dx,y
        sta city_ptr_x
        cmp #CELL_COLS
        bcs _as_next
        clc
        lda act_cy
        adc act_spot_dy,y
        sta city_ptr_y
        cmp #CELL_ROWS
        bcs _as_next
        phy
        jsr act_is_water
        ply
        beq _as_spawn
_as_next:
        dey
        bpl _as_try
        lda #ACT_SHIP_GAP           ; no water beside it: try again later
        sta act_ship_wait
        rts
_as_spawn:
        lda city_ptr_x
        sta act_cx
        lda city_ptr_y
        sta act_cy
        lda act_dir_dx,y
        sta actor_dx+1
        lda act_dir_dy,y
        sta actor_dy+1
        lda #ACT_SHIP_LIFE
        sta act_ship_moves
        ldx #1
        lda #ACT_SHIP
        jmp actor_place_cell

; Z set on every 8th frame.
act_tick8:
        lda act_frame
        and #7
        rts

; city_ptr_x / y -> Z set if that cell is open water. Clobbers A, Z reg.
act_is_water:
        jsr city_cell_ptr
        ldz #0
        lda [MAP_PTR],z
        cmp #TILE_WATER
        rts

; X = slot: add (dx, dy) (signed) to the world-pixel position. Preserves X.
act_move:
        lda actor_dx,x
        clc
        adc actor_xl,x
        sta actor_xl,x
        lda actor_dx,x
        and #$80
        beq +
        lda #$FF
+       adc actor_xh,x
        sta actor_xh,x
        lda actor_dy,x
        clc
        adc actor_yl,x
        sta actor_yl,x
        lda actor_dy,x
        and #$80
        beq +
        lda #$FF
+       adc actor_yh,x
        sta actor_yh,x
        rts

; X = slot -> act_cx / act_cy = the cell under the actor. Preserves X.
act_cell_of:
        lda actor_xh,x
        sta act_hi
        lda actor_xl,x
        jsr _aco_div8
        sta act_cx
        lda actor_yh,x
        sta act_hi
        lda actor_yl,x
        jsr _aco_div8
        sta act_cy
        rts
_aco_div8:
        lsr act_hi
        ror a
        lsr act_hi
        ror a
        lsr act_hi
        ror a
        rts

; X = SPECIAL_* index (1 seaport, 2 airport) -> act_cx / act_cy = the origin
; cell demand_count_special saw last (offset / CELL_COLS).
act_special_cell:
        lda dv_special_pos_lo,x
        sta act_lo
        lda dv_special_pos_hi,x
        sta act_hi
        lda #0
        sta act_cy
-       sec
        lda act_lo
        sbc #CELL_COLS
        tay
        lda act_hi
        sbc #0
        bcc +
        sta act_hi
        sty act_lo
        inc act_cy
        bra -
+       lda act_lo
        sta act_cx
        rts

        .send

;--- drawing (main segment: lowram is full) ---------------------------------------------
; X = slot (sprite 6 + X). Preserves X.
act_draw:
        lda overlay_active
        ora mm_open
        bne _ad_off
        lda actor_kind,x
        beq _ad_off
        ; act_sx = x - view_x * 16 - 8, must be 0 .. ACT_VIS_W-1
        lda view_x
        jsr _ad_view16
        sec
        lda actor_xl,x
        sbc act_lo
        sta act_sx
        lda actor_xh,x
        sbc act_hi
        sta act_sx+1
        bcc _ad_off
        lda act_sx
        cmp #<ACT_VIS_W
        lda act_sx+1
        sbc #>ACT_VIS_W
        bcs _ad_off
        ; act_sy = y - view_y * 16 - 8 - ACT_VIS_TOP, must be 0 .. ACT_VIS_H-1
        lda view_y
        jsr _ad_view16
        clc
        lda act_lo
        adc #ACT_VIS_TOP
        sta act_lo
        bcc +
        inc act_hi
+       sec
        lda actor_yl,x
        sbc act_lo
        sta act_sy
        lda actor_yh,x
        sbc act_hi
        bcc _ad_off
        bne _ad_off                 ; >= 256: below the map
        lda act_sy
        cmp #ACT_VIS_H
        bcs _ad_off
        ; hardware position
        txa
        asl
        tay                         ; Y = 2 * slot (sprite 6 / 7 register pair)
        clc
        lda act_sy
        adc #ACT_VIS_TOP + MAIN_PIXEL_Y + SPRITE_SCREEN_Y
        sta SPRITE0_Y + 12,y
        clc
        lda act_sx
        adc #<(MAIN_PIXEL_X + SPRITE_SCREEN_X)
        sta act_lo
        lda act_sx+1
        adc #>(MAIN_PIXEL_X + SPRITE_SCREEN_X)
        sta act_hi
        clc
        lda act_lo
        adc sprite_x_fix
        sta SPRITE0_X + 12,y
        lda act_hi
        adc #0
        beq +
        lda act_bit,x
        tsb SPRITE_X_MSB
        bra ++
+       lda act_bit,x
        trb SPRITE_X_MSB
+       ; shape: per kind, the plane faces the way it flies
        ldy actor_kind,x
        lda act_kind_shape-1,y
        cpy #ACT_PLANE
        bne +
        ldy actor_dx,x
        bpl +
        inc a                       ; plane_l follows plane_r
+       clc
        adc #<ACT_SPR_PTR           ; never carries (asserted below)
        pha
        txa
        asl
        tay
        pla
        sta mouse_sprite_ptrs + 12,y
        lda #>ACT_SPR_PTR
        sta mouse_sprite_ptrs + 13,y
        .cerror (<ACT_SPR_PTR) + ACT_SHAPE_COUNT > 256, "actor sprite pointers must not cross a 256-pointer page"
        ldy actor_kind,x
        lda act_kind_color-1,y
        sta SPRITE0_COLOR + 6,x
        lda act_bit,x
        tsb SPRITE_ENABLE
        rts
_ad_off:
        lda act_bit,x
        trb SPRITE_ENABLE
        rts
_ad_view16:                         ; A = view tile -> act_lo/hi = A * 16 + 8
        sta act_lo
        lda #0
        sta act_hi
        ldy #4
-       asl act_lo
        rol act_hi
        dey
        bne -
        lda act_lo
        ora #8
        sta act_lo
        rts

act_bit:        .byte $40, $80
act_kind_shape: .byte ACT_SHAPE_MONSTER, ACT_SHAPE_TRUCK, ACT_SHAPE_PLANE_R, ACT_SHAPE_SHIP
act_kind_color: .byte 7, 13, 15, 15         ; green, red, white, white
act_spot_dx:    .char -1, 4, 1, 1           ; open water beside a 4x4 seaport:
act_spot_dy:    .char 1, 1, -1, 4           ; W, E, N, S of its origin
act_dir_dx:     .char -1, 1, 0, 0           ; ...and the way the ship heads out
act_dir_dy:     .char 0, 0, -1, 1

actor_kind:     .byte 0, 0
actor_cx:       .byte 0, 0                  ; cell (monster / truck)
actor_cy:       .byte 0, 0
actor_xl:       .byte 0, 0                  ; world pixel position (cell centre)
actor_xh:       .byte 0, 0
actor_yl:       .byte 0, 0
actor_yh:       .byte 0, 0
actor_dx:       .char 0, 0                  ; plane / ship velocity, px per step
actor_dy:       .char 0, 0
act_cx:         .byte 0
act_cy:         .byte 0
act_lo:         .byte 0
act_hi:         .byte 0
act_sx:         .word 0
act_sy:         .byte 0
act_frame:      .byte 0
act_plane_wait: .byte ACT_PLANE_GAP / 4
act_ship_wait:  .byte ACT_SHIP_GAP / 4
act_ship_moves:  .byte 0
