;=======================================================================================
; Map actors: hardware sprites 6 and 7 drawn over the city. The movement logic
; lives in the lowram segment; drawing and state in the main segment.
;
;   slot 0 (sprite 6): a plane taking off from a powered airport now and then
;                      and flying off the map east or west.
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
; ovr-sim owns ACT_TRUCK (it calls actor_place_cell); actors_frame drops it as
; soon as disaster_active says the fire is over (New City, load, burnt out) and
; runs the plane / ship itself.
;
; The tornado and the monster are the "big actor" (big_frame, below): hardware
; sprites 4 (left half) and 5 (right half), 16-colour, 16x21 each, X- and
; Y-expanded to a 64x42 picture, animated, gliding between the cells ovr-sim
; exports.
;=======================================================================================

ACT_NONE                = 0
ACT_TRUCK               = 1
ACT_PLANE               = 2
ACT_SHIP                = 3

ACT_PLANE_GAP           = 100       ; x 8 frames between planes (~13 s)
ACT_SHIP_GAP            = 60        ; x 8 frames between ships (~8 s)
ACT_SHIP_LIFE           = 250       ; ship moves (1 px every 4 frames) before it docks

ACT_VIS_W               = MAIN_TILE_COLS * CITY_TILE_PIXELS - 16
ACT_VIS_TOP             = FIRST_VISIBLE_TILE_ROW * CITY_TILE_PIXELS
ACT_VIS_H               = (MAIN_TILE_ROWS - FIRST_VISIBLE_TILE_ROW) * CITY_TILE_PIXELS - 16
ACT_SPR_PTR             = ACTOR_SPR_ADDR / 64
ACT_WORLD_W             = CELL_COLS * 8

        .section lowram

; One-time sprite setup for sprites 4 to 7 (after sprites_init).
actors_init:
        lda #$F0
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
        ; drop the truck once ovr-sim says the fire is over
        lda actor_kind+1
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
        jsr act_is_water            ; keeps Y (a ply here replaced its Z with Y's)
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
        jsr act_view16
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
        jsr act_view16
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
+       lda act_bit,x               ; mono, unless it is the truck
        trb SPRITE_16COLOUR
        ldy actor_kind,x
        cpy #ACT_TRUCK
        bne +
        jmp act_draw_truck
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
act_view16:                         ; A = view tile -> act_lo/hi = A * 16 + 8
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

; The fire truck (slot 1, sprite 7): a 16-colour sprite facing the way it last
; moved (ovr-sim moves it a cell at a time), its light bar flashing red / blue
; by swapping sprite 7's palette entries 14 and 15 every 8 frames.
act_draw_truck:
        lda actor_cx+1              ; the way it went: E, W (x), N, S (y)
        cmp truck_lx
        beq _adt_y
        ldy #0
        bcs +
        iny
+       sty truck_dir
        bra _adt_keep
_adt_y:
        lda actor_cy+1
        cmp truck_ly
        beq _adt_keep
        ldy #3
        bcs +
        dey
+       sty truck_dir
_adt_keep:
        lda actor_cx+1
        sta truck_lx
        lda actor_cy+1
        sta truck_ly
        lda truck_dir               ; frame = dir * 3 pointers (192 bytes)
        sta act_lo
        asl
        adc act_lo
        clc
        adc #<TRUCK_SPR_PTR
        sta mouse_sprite_ptrs + 14
        lda #>TRUCK_SPR_PTR
        adc #0
        sta mouse_sprite_ptrs + 15
        lda #0                      ; nibble 0 is the see-through one
        sta SPRITE0_COLOR + 7
        lda #$80
        tsb SPRITE_16COLOUR
        tsb SPRITE_ENABLE
        lda act_frame               ; the lights: every 8 frames
        and #7
        bne _adt_done
        lda $D070                   ; edit the sprite palette bank (bits 3-2 ->
        pha                         ; MAPEDPAL, bits 7-6)
        and #$0C
        asl
        asl
        asl
        asl
        sta act_lo
        pla
        pha
        and #$3F
        ora act_lo
        sta $D070
        lda act_frame
        and #8
        beq +
        lda #6
+       tay                         ; Y = 0 / 6: this phase's 6 bytes
        ldx #0
-       lda truck_flash,y
        sta $D100 + 7 * 16 + 14,x
        lda truck_flash + 2,y
        sta $D200 + 7 * 16 + 14,x
        lda truck_flash + 4,y
        sta $D300 + 7 * 16 + 14,x
        iny
        inx
        cpx #2
        bne -
        pla
        sta $D070
        ldx #1                      ; (the caller's slot)
_adt_done:
        rts
TFN .function v
        .endf ((v & $0F) << 4) | (v >> 4)
; per phase: R (left, right), G (left, right), B (left, right), nibble-swapped
truck_flash:    .byte TFN(255), TFN(24), TFN(40), TFN(32), TFN(40), TFN(110)
                .byte TFN(110), TFN(40), TFN(18), TFN(70), TFN(18), TFN(255)
truck_dir:      .byte 2
truck_lx:       .byte 0
truck_ly:       .byte 0

act_bit:        .byte $40, $80
act_kind_shape: .byte ACT_SHAPE_TRUCK, ACT_SHAPE_PLANE_R, ACT_SHAPE_SHIP
act_kind_color: .byte 13, 15, 15            ; red, white, white
act_spot_dx:    .char -1, 8, 3, 3           ; open water beside an 8x8 seaport:
act_spot_dy:    .char 3, 3, -1, 8           ; W, E, N, S of its origin
act_dir_dx:     .char -1, 1, 0, 0           ; ...and the way the ship heads out
act_dir_dy:     .char 0, 0, -1, 1

actor_kind:     .byte 0, 0
actor_cx:       .byte 0, 0                  ; cell (truck)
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
;--- big actor: the tornado / the monster (sprites 4 + 5) --------------------------------
; ovr-sim exports big_kind (BIG_*) and big_cx / big_cy (the cell it is on) every
; disaster tick (16 frames, one cell per tick). Each frame the sprite glides 1 px
; per axis every other frame towards that cell's centre (8 px in 16 frames), or
; snaps there when it is far off (first frame, a load). Facing follows the last
; x step. Hidden while a popup / the minimap window is open, and unless the
; whole 64x42 picture is inside the visible map (sprites are never clipped).
; While big_breath is set (ovr-sim: the monster stopped to breathe fire) it
; shows the fire-breath frame instead of walking.
;
; How each kind is drawn (big_k* tables, indexed by kind - 1): the monster is
; both sprites X- and Y-expanded (64x42); the tornado is the same 32x21 art
; Y-expanded only (32x42, centred in the 64 px box); the riot is sprite 4
; alone, 16x21 unexpanded (RIOT_SPR_ADDR frames, the crowd in its top 16
; rows, centred on the cell). The 64x42 box is still what must fit the view.
BIG_NONE                = 0
BIG_TORNADO             = 1
BIG_MONSTER             = 2
BIG_RIOT                = 3
BIG_AX                  = 32        ; sprite left = point x - BIG_AX
BIG_AY                  = 36        ; sprite top  = point y - BIG_AY (feet / tip low)
BIG_VIS_W               = MAIN_TILE_COLS * CITY_TILE_PIXELS - 64
BIG_VIS_H               = (MAIN_TILE_ROWS - FIRST_VISIBLE_TILE_ROW) * CITY_TILE_PIXELS - 42
BIG_SNAP                = 24        ; further than this from the target: jump there
        .cerror BIG_VIS_W > 255 || BIG_VIS_H > 255, "big actor visible range must fit a byte"

big_frame:
        lda disaster_active         ; New City / load / the end: drop it
        and #DIS_ACTIVE_TORNADO | DIS_ACTIVE_MONSTER | DIS_ACTIVE_RIOT
        bne +
        sta big_kind
+       jsr wind_frame              ; the tornado's wind (audio.asm)
        lda big_breath              ; fire-breath frames left
        beq +
        dec big_breath
+       lda big_kind
        beq _bf_off
        ldx #1                      ; Y axis, then X
_bf_axis:
        lda big_cx,x                ; target = cell * 8 + 4
        sta act_lo
        lda #0
        sta act_hi
        ldy #3
-       asl act_lo
        rol act_hi
        dey
        bne -
        lda act_lo
        ora #4
        sta act_lo
        sec                         ; diff = target - current
        sbc big_pl,x
        tay                         ; Y = diff low
        lda act_hi
        sbc big_ph,x
        beq _bf_pos                 ; 0 .. 255
        cmp #$FF
        bne _bf_snap
        cpy #256 - BIG_SNAP         ; -1 .. -BIG_SNAP: step back
        bcc _bf_snap
        lda act_frame
        lsr
        bcs _bf_next
        lda big_pl,x
        bne +
        dec big_ph,x
+       dec big_pl,x
        txa
        bne _bf_next
        inc a
        sta big_face                ; moving left
        bra _bf_next
_bf_pos:
        tya
        beq _bf_next                ; there
        cmp #BIG_SNAP + 1
        bcs _bf_snap
        lda act_frame
        lsr
        bcs _bf_next
        inc big_pl,x
        bne +
        inc big_ph,x
+       txa
        bne _bf_next
        sta big_face                ; moving right
        bra _bf_next
_bf_snap:
        lda act_lo
        sta big_pl,x
        lda act_hi
        sta big_ph,x
_bf_next:
        dex
        bpl _bf_axis

        lda overlay_active
        ora mm_open
        bne _bf_off
        ; big_s = point - view * 16 - offset, both axes 0 .. limit-1
        ldx #1
_bf_vis:
        lda view_x
        cpx #0
        beq +
        lda view_y
+       jsr act_view16              ; act_lo/hi = view * 16 + 8 (Y clobbered)
        clc
        lda act_lo
        adc big_off,x
        sta act_lo
        bcc +
        inc act_hi
+       sec
        lda big_pl,x
        sbc act_lo
        sta big_s,x
        lda big_ph,x
        sbc act_hi
        bne _bf_off                 ; < 0 or >= 256
        lda big_s,x
        cmp big_lim,x
        bcs _bf_off
        dex
        bpl _bf_vis
        ; hardware position: the box's top left plus the kind's offsets; sprite
        ; 5 sits big_kx5 px right of sprite 4 (X bit 8 of each in $D010 bits 4 / 5)
        ldy big_kind
        lda big_s+1
        clc
        adc #ACT_VIS_TOP + MAIN_PIXEL_Y + SPRITE_SCREEN_Y
        clc
        adc big_kyo-1,y
        sta SPRITE4_Y
        sta SPRITE5_Y
        ldx #0
        lda big_s
        clc
        adc #MAIN_PIXEL_X + SPRITE_SCREEN_X
        bcc +
        inx
+       clc
        adc sprite_x_fix
        bcc +
        inx
+       clc
        adc big_kxo-1,y
        bcc +
        inx
+       sta SPRITE4_X
        ldy #$10
        jsr _bf_msb
        ldy big_kind
        clc
        adc big_kx5-1,y
        bcc +
        inx
+       sta SPRITE5_X
        ldy #$20
        jsr _bf_msb
        ; frame: tornado / riot (act_frame / 4) & 3; monster walking + 4 (right)
        ; / + 8 (left); breathing fire 12 / 13
        lda act_frame
        lsr
        lsr
        and #3
        ldy big_kind
        cpy #BIG_RIOT
        beq _bf_riot
        cpy #BIG_MONSTER
        bne _bf_shape
        ora #BIG_FR_MON_R
        ldx big_face
        beq +
        eor #BIG_FR_MON_R | BIG_FR_MON_L    ; 4..7 -> 8..11
+       ldy big_breath
        beq _bf_shape
        txa
        ora #BIG_FR_FIRE_R
_bf_shape:
        sta act_lo                          ; pointer = BIG_SPR_PTR + frame * 6
        asl
        adc act_lo
        asl
        adc #<BIG_SPR_PTR
        sta mouse_sprite_ptrs + 8
        adc #3
        sta mouse_sprite_ptrs + 10
        lda #>BIG_SPR_PTR
        sta mouse_sprite_ptrs + 9
        sta mouse_sprite_ptrs + 11
        bra _bf_show
_bf_riot:                                   ; pointer = RIOT_SPR_PTR + frame * 3
        sta act_lo
        asl
        adc act_lo
        adc #<RIOT_SPR_PTR
        sta mouse_sprite_ptrs + 8
        lda #>RIOT_SPR_PTR
        adc #0
        sta mouse_sprite_ptrs + 9
_bf_show:
        lda #0                              ; pixel value 0 is transparent
        sta SPRITE4_COLOR
        sta SPRITE5_COLOR
        lda #$30
        tsb SPRITE_16COLOUR
        trb SPRITE_X_EXPAND
        trb SPRITE_Y_EXPAND
        trb SPRITE_ENABLE
        ldy big_kind
        lda big_kxe-1,y
        tsb SPRITE_X_EXPAND
        lda big_kye-1,y
        tsb SPRITE_Y_EXPAND
        lda big_ken-1,y
        tsb SPRITE_ENABLE
        rts
_bf_off:
        lda #$30
        trb SPRITE_ENABLE
        rts
_bf_msb:                                    ; Y = the sprite's $D010 bit, X = bit 8
        pha
        tya
        cpx #0
        beq +
        tsb SPRITE_X_MSB
        pla
        rts
+       trb SPRITE_X_MSB
        pla
        rts
        .cerror BIG_FR_MON_R != 4 || BIG_FR_MON_L != 8 || BIG_FR_FIRE_R != 12 || BIG_FR_FIRE_L != 13, "big_frame: frame numbering"
        .cerror BIG_FRAME_BYTES != 6 * 64, "big_frame: a frame is 6 sprite blocks"

; per kind (tornado, monster, riot): sprite 4 x / y from the box's top left,
; sprite 5 x from sprite 4, X-expand, Y-expand and enable bits
big_kxo:        .byte 16, 0, BIG_AX - 8
big_kyo:        .byte 0, 0, BIG_AY - 8
big_kx5:        .byte 16, 32, 0
big_kxe:        .byte $00, $30, $00
big_kye:        .byte $30, $30, $00
big_ken:        .byte $30, $30, $10
        .cerror BIG_RIOT != 3, "big_k* tables: tornado, monster, riot"
big_off:        .byte BIG_AX - 8, BIG_AY - 8 + ACT_VIS_TOP
big_lim:        .byte BIG_VIS_W, BIG_VIS_H
big_kind:       .byte 0                     ; BIG_* (ovr-sim)
big_cx:         .byte 0                     ; its cell (ovr-sim); big_cy must follow
big_cy:         .byte 0
big_breath:     .byte 0                     ; frames left breathing fire (ovr-sim sets it)
big_pl:         .byte 0, 0                  ; shown world pixel x, y (low)
big_ph:         .byte 0, 0                  ; (high)
big_s:          .byte 0, 0                  ; position inside the visible map
big_face:       .byte 0                     ; 0 right, 1 left

act_plane_wait: .byte ACT_PLANE_GAP / 4
act_ship_wait:  .byte ACT_SHIP_GAP / 4
act_ship_moves:  .byte 0
