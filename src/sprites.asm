;=======================================================================================
; Sprite layer: owns all VIC sprite registers, shapes, and the pointer table.
;
; Sprite 0 = mouse pointer (follows mouse_x/y).
; Sprite 1 = yellow map cursor block (follows mouse_tile_x/y when over the map).
; Sprite 2 = toolbox selector block, positioned only on a toolbar click.
; Sprite 3 = the tool-footprint cursor (road / zone / plant / park / airport).
; Sprites 4-7 belong to actors.asm (4 + 5 the tornado / monster, 6 + 7 the
; plane, ship and fire truck).
;
; Handlers (mouse.asm, viewport, toolbar) only set logical state. sprites_refresh
; reflects sprites 0 and 1 onto the hardware once per frame; sprite 2 moves only
; via sprite_position_selector (on click / at init). No other module pokes
; sprite registers.
;=======================================================================================

; Detect Xemu vs real hardware and set the per-sprite X correction. The Xemu
; author specifies PLATFORM_FLAGS ($D60F) bit 5: set on real MEGA65 hardware,
; clear under Xemu. Real hardware renders sprites ~16px left of Xemu, so shift
; every sprite X right by SPRITE_X_HW_FIX there. Must run after the VIC-IV I/O
; unlock (enable_40mhz) and before any sprite is positioned.
detect_platform:
        lda #0
        sta sprite_x_fix
        lda PLATFORM_FLAGS
        and #PLATFORM_REAL_HW_BIT
        beq +
        lda #SPRITE_X_HW_FIX
        sta sprite_x_fix
+       rts

; One-time hardware setup for all sprites, then place them from current state.
sprites_init:
        lda SPRITE_X_MSB
        and #%11000000              ; clear MSB bits for sprites 0-5
        sta SPRITE_X_MSB
        lda VIC4_SPRXMSB9
        and #%11000000
        sta VIC4_SPRXMSB9
        lda VIC4_SPRYMSB8
        and #%11000000
        sta VIC4_SPRYMSB8
        lda VIC4_SPRYMSB9
        and #%11000000
        sta VIC4_SPRYMSB9
        lda #0
        sta SPRITE0_X
        sta SPRITE0_Y
        sta SPRITE1_X
        sta SPRITE1_Y
        sta SPRITE2_X
        sta SPRITE2_Y
        sta SPRITE3_X
        sta SPRITE3_Y

        lda #<mouse_sprite_ptrs
        sta VIC4_SPRPTRADRLSB
        lda #>mouse_sprite_ptrs
        sta VIC4_SPRPTRADRMSB
        lda #$80
        sta VIC4_SPRPTRBNK

        lda #PTR_CLEAR              ; 16-colour pointer: its see-through nibble
        sta SPRITE0_COLOR
        lda #$0A
        sta SPRITE1_COLOR
        lda #$00                ; black selector box
        sta SPRITE2_COLOR
        lda #$0A                ; yellow road cursor (8x8)
        sta SPRITE3_COLOR

        lda SPRITE_MULTICOLOR
        and #%11000000          ; sprites 0-5 mono
        sta SPRITE_MULTICOLOR
        lda SPRITE_X_EXPAND
        and #%11000000          ; sprites 0-5 not X-expanded
        sta SPRITE_X_EXPAND
        lda SPRITE_Y_EXPAND
        and #%11000000          ; sprites 0-5 not Y-expanded
        sta SPRITE_Y_EXPAND
        lda SPRITE_PRIORITY
        and #%11000000          ; sprites 0-5 in front of the foreground
        sta SPRITE_PRIORITY
        lda #%00000001          ; sprite 0 (pointer): 16-colour, 16 px wide, 8 bytes
        tsb SPRITE_16COLOUR     ; a row (black outline over a white fill)
        trb $D057               ; (not the 64-px-wide rows)

        lda SPRITE_ENABLE
        and #%11000000
        ora #%00000101          ; sprite 0 (pointer) + 2 (selector); 4/5 = big actor
        sta SPRITE_ENABLE

        ; Shape pointers: 0 = arrow, 1 = block, 2 = block (selector).
        jsr mouse_use_pointer_shape
        jsr mouse_use_block_shape
        lda #<(sprite_selector_shape / 64)
        sta mouse_sprite_ptrs+4
        lda #>(sprite_selector_shape / 64)
        sta mouse_sprite_ptrs+5
        lda #<(sprite_road_cursor_shape / 64)
        sta mouse_sprite_ptrs+6
        lda #>(sprite_road_cursor_shape / 64)
        sta mouse_sprite_ptrs+7

        ; Initial placement from current state.
        jsr mouse_position_pointer_on_cursor_sprite
        jsr mouse_position_block_sprite
        jsr sprite_position_selector
        rts

; Per-frame: reflect current state onto the hardware. Pointer always; cursor
; block only over the map. The selector (sprite 2) is NOT refreshed here -- it
; moves only when a toolbar icon is clicked (toolbar_handle_click calls
; sprite_position_selector), so it stays put and never tracks the pointer.
sprites_refresh:
        jsr mouse_use_pointer_shape
        jsr mouse_position_pointer_sprite

        lda overlay_active
        bne _sr_hide_cursors
        lda mouse_over_main
        beq _sr_hide_cursors
        lda selected_tile
        cmp #TILE_INSPECT
        beq _sr_hide_cursors        ; inspect mode: no map cursor, just the pointer
        cmp #TILE_DISK
        beq _sr_hide_cursors        ; disk options is a menu action, not a paint tool

        ; Cursor size follows the tool footprint: road -> 8x8 (sprite 3),
        ; zones -> 24x24 (sprite 3, Y-expanded), everything else -> 16x16 (sprite 1).
        cmp #TILE_ROAD
        beq _sr_road
        cmp #TILE_GROUND
        beq _sr_road                ; bulldozer also uses the 8x8 cursor
        cmp #TILE_POWER
        beq _sr_road                ; power lines are 1x1 -> 8x8 cursor
        cmp #TILE_RAIL
        beq _sr_road                ; rail is 1x1 -> 8x8 cursor
        cmp #TILE_COALPP
        beq _sr_coalpp              ; coal plant -> 24x32 cursor
        cmp #TILE_NUCLEARPP
        beq _sr_coalpp              ; nuclear plant: same 3x4 footprint, same cursor
        cmp #TILE_PARK
        beq _sr_park                ; park -> 32x32 cursor (X- and Y-expanded)
        cmp #TILE_STADIUM
        beq _sr_park                ; stadium: 4x4 like the park
        cmp #TILE_SEAPORT
        beq _sr_seaport             ; seaport: 8x8, 64x64 px
        cmp #TILE_AIRPORT
        bne +
        jmp sr_airport              ; airport: 8x8 cursor (lowram.asm)
+
        cmp #TILE_RESIDENTIAL
        bcc _sr_block               ; water -> 16x16
        jsr mouse_hide_block_sprite
        jsr sprite3_use_zone_shape
        jsr mouse_position_road_cursor
        bra _sr_color_sprite3

_sr_coalpp:
        jsr mouse_hide_block_sprite
        jsr sprite3_use_coalpp_shape
        jsr mouse_position_road_cursor
        bra _sr_color_sprite3

; The seaport: the airport's 64x64 outline sprite, not expanded (8x8 cells).
_sr_seaport:
        jsr mouse_hide_block_sprite
        lda #<(AIRPORT_CURSOR_ADDR / 64)
        sta mouse_sprite_ptrs+6
        lda #>(AIRPORT_CURSOR_ADDR / 64)
        sta mouse_sprite_ptrs+7
        lda #%00001000
        trb SPRITE_Y_EXPAND
        trb SPRITE_X_EXPAND
        tsb $D055
        tsb $D057
        lda #64
        sta $D056
        jsr mouse_position_road_cursor
        jmp sr_color_sprite3_h

_sr_park:
        jsr mouse_hide_block_sprite
        jsr sprite3_use_park_shape
        jsr mouse_position_road_cursor
        bra _sr_color_sprite3

_sr_block:
        jsr mouse_hide_road_cursor
        jsr mouse_use_block_shape
        jsr mouse_position_block_sprite
        rts                          ; 2x2 water tool: live-color not yet wired

_sr_road:
        jsr mouse_hide_block_sprite
        jsr sprite3_use_road_shape
        jsr mouse_position_road_cursor
        bra _sr_color_sprite3

; Recolor sprite 3 based on whether the current selection would place
; successfully at the cursor cell. cursor_placement_valid only flips RED for
; structures + zones today (per its comment); other tools always return SET
; and stay yellow. Color indices target this game's custom palette
; (tiles_init_palette in assets.asm): $0D = red, $0A = yellow.
_sr_color_sprite3:
        lda #21                      ; normal height for sprite 3 (sr_airport sets 32)
        sta $D056
        lda #%00001000               ; and normal width (sr_airport sets 64 px)
        trb $D057
sr_color_sprite3_h = *
        jsr cursor_placement_valid
        lda #$0D                     ; red = cannot place
        bcc _sr_set_sprite3
        lda #$0A                     ; yellow = OK
_sr_set_sprite3:
        sta SPRITE3_COLOR
        rts

_sr_hide_cursors:
        jsr mouse_hide_block_sprite
        jmp mouse_hide_road_cursor

; Shape sprite 3 as the 8x8 road cursor (no Y-expand, no X-expand).
sprite3_use_road_shape:
        lda #<(sprite_road_cursor_shape / 64)
        sta mouse_sprite_ptrs+6
        lda #>(sprite_road_cursor_shape / 64)
        sta mouse_sprite_ptrs+7
        lda SPRITE_Y_EXPAND
        and #%11110111
        sta SPRITE_Y_EXPAND
        lda SPRITE_X_EXPAND
        and #%11110111
        sta SPRITE_X_EXPAND
        rts

; Shape sprite 3 as the 24x32 coal-plant cursor (Y-expanded: 16 rows -> 32px tall;
; X NOT expanded so the box stays 24px wide).
sprite3_use_coalpp_shape:
        lda #<(sprite_coalpp_cursor_shape / 64)
        sta mouse_sprite_ptrs+6
        lda #>(sprite_coalpp_cursor_shape / 64)
        sta mouse_sprite_ptrs+7
        lda SPRITE_Y_EXPAND
        ora #%00001000
        sta SPRITE_Y_EXPAND
        lda SPRITE_X_EXPAND
        and #%11110111
        sta SPRITE_X_EXPAND
        rts

; Shape sprite 3 as the 24x24 zone cursor (Y-expanded: 12 rows -> 24px tall;
; X NOT expanded so the box stays 24px wide).
sprite3_use_zone_shape:
        lda #<(sprite_zone_cursor_shape / 64)
        sta mouse_sprite_ptrs+6
        lda #>(sprite_zone_cursor_shape / 64)
        sta mouse_sprite_ptrs+7
        lda SPRITE_Y_EXPAND
        ora #%00001000
        sta SPRITE_Y_EXPAND
        lda SPRITE_X_EXPAND
        and #%11110111
        sta SPRITE_X_EXPAND
        rts

; Shape sprite 3 as the 32x32 park cursor. The MEGA65 hardware sprite is 24
; pixels wide native; we use both expand bits (Y for 16 rows -> 32 px tall, X
; for each source pixel to display 2 px wide). With X-expand, source pixel N
; renders at display pixels 2N..2N+1, so to terminate the box outline at
; display col 31 (the right edge of the 4-cell-wide park footprint), the right
; edge of the bitmap sits at source col 15 (byte 1, bit 0). Bytes at source
; cols 16..23 (byte 2) are zero, hiding the rest of the sprite. Result: a
; clean 32x32 outline despite the underlying 48x42 expanded sprite area.
sprite3_use_park_shape:
        lda #<(sprite_park_cursor_shape / 64)
        sta mouse_sprite_ptrs+6
        lda #>(sprite_park_cursor_shape / 64)
        sta mouse_sprite_ptrs+7
        lda SPRITE_Y_EXPAND
        ora #%00001000
        sta SPRITE_Y_EXPAND
        lda SPRITE_X_EXPAND
        ora #%00001000
        sta SPRITE_X_EXPAND
        rts

sprites_shutdown:
        lda SPRITE_ENABLE
        and #%11000000
        sta SPRITE_ENABLE
        lda #%00000001              ; the pointer back to a mono sprite
        trb SPRITE_16COLOUR
        rts

mouse_position_pointer_sprite:
        lda mouse_x
        sta mouse_sprite_x
        lda mouse_x+1
        sta mouse_sprite_x+1

        lda mouse_sprite_x+1
        bmi _mpps_check_min_x
        cmp #>MOUSE_MAX_X
        bcc _mpps_add_screen_x
        bne _mpps_cap_x
        lda mouse_sprite_x
        cmp #<(MOUSE_MAX_X + 1)
        bcc _mpps_add_screen_x

_mpps_cap_x:
        lda #<MOUSE_MAX_X
        sta mouse_sprite_x
        lda #>MOUSE_MAX_X
        sta mouse_sprite_x+1
        bra _mpps_add_screen_x

_mpps_check_min_x:
        cmp #>MOUSE_MIN_X
        bne _mpps_min_x
        lda mouse_sprite_x
        cmp #<MOUSE_MIN_X
        bcs _mpps_add_screen_x

_mpps_min_x:
        lda #<MOUSE_MIN_X
        sta mouse_sprite_x
        lda #>MOUSE_MIN_X
        sta mouse_sprite_x+1

_mpps_add_screen_x:
        clc                         ; - 1: the arrow's tip is 1 px in, inside its outline
        lda mouse_sprite_x
        adc #<(SPRITE_SCREEN_X - 1)
        sta mouse_sprite_x
        lda mouse_sprite_x+1
        adc #>(SPRITE_SCREEN_X - 1)
        sta mouse_sprite_x+1

_mpps_y:
        lda mouse_y+1
        bmi _mpps_min_y
        beq _mpps_check_y_max
        lda #MOUSE_MAX_Y
        bra _mpps_store_y

_mpps_check_y_max:
        lda mouse_y
        cmp #(MOUSE_MAX_Y + 1)
        bcc _mpps_store_y
        lda #MOUSE_MAX_Y
        bra _mpps_store_y

_mpps_min_y:
        lda #0
_mpps_store_y:
        clc
        adc #SPRITE_SCREEN_Y - 1
        sta mouse_sprite_y
        jmp mouse_set_sprite_position

mouse_position_pointer_on_cursor_sprite:
        lda mouse_over_main
        beq mouse_position_pointer_sprite

        lda mouse_tile_x
        sta mouse_sprite_x
        lda #0
        sta mouse_sprite_x+1
        ldx #4
_mppoc_x_shift:
        asl mouse_sprite_x
        rol mouse_sprite_x+1
        dex
        bne _mppoc_x_shift

        clc
        lda mouse_sprite_x
        adc #<(SPRITE_SCREEN_X + MAIN_PIXEL_X + 2)
        sta mouse_sprite_x
        lda mouse_sprite_x+1
        adc #>(SPRITE_SCREEN_X + MAIN_PIXEL_X + 2)
        sta mouse_sprite_x+1

        lda mouse_tile_y
        asl
        asl
        asl
        asl
        clc
        adc #(SPRITE_SCREEN_Y + MAIN_PIXEL_Y + 2)
        sta mouse_sprite_y
        jmp mouse_set_sprite_position

mouse_position_block_sprite:
        lda mouse_tile_x
        sta mouse_sprite_x
        lda #0
        sta mouse_sprite_x+1
        ldx #4
_mpb_x_shift:
        asl mouse_sprite_x
        rol mouse_sprite_x+1
        dex
        bne _mpb_x_shift

        clc
        lda mouse_sprite_x
        adc #<(SPRITE_SCREEN_X + MAIN_PIXEL_X)
        sta mouse_sprite_x
        lda mouse_sprite_x+1
        adc #>(SPRITE_SCREEN_X + MAIN_PIXEL_X)
        sta mouse_sprite_x+1

        lda mouse_tile_y
        asl
        asl
        asl
        asl
        clc
        adc #(SPRITE_SCREEN_Y + MAIN_PIXEL_Y)
        sta mouse_sprite_y
        jmp mouse_set_block_sprite_position

mouse_set_sprite_position:
        clc                         ; apply real-hardware sprite-X correction
        lda mouse_sprite_x
        adc sprite_x_fix
        sta mouse_sprite_x
        lda mouse_sprite_x+1
        adc #0
        sta mouse_sprite_x+1

        lda SPRITE_X_MSB
        and #$FE
        sta SPRITE_X_MSB
        lda mouse_sprite_x+1
        and #$01
        beq +
        lda SPRITE_X_MSB
        ora #$01
        sta SPRITE_X_MSB
+
        lda VIC4_SPRXMSB9
        and #$FE
        sta VIC4_SPRXMSB9
        lda mouse_sprite_x+1
        and #$02
        beq +
        lda VIC4_SPRXMSB9
        ora #$01
        sta VIC4_SPRXMSB9
+
        lda VIC4_SPRYMSB8
        and #$FE
        sta VIC4_SPRYMSB8
        lda VIC4_SPRYMSB9
        and #$FE
        sta VIC4_SPRYMSB9

        lda mouse_sprite_x
        sta SPRITE0_X
        lda mouse_sprite_y
        sta SPRITE0_Y
        rts

mouse_set_block_sprite_position:
        clc                         ; apply real-hardware sprite-X correction
        lda mouse_sprite_x
        adc sprite_x_fix
        sta mouse_sprite_x
        lda mouse_sprite_x+1
        adc #0
        sta mouse_sprite_x+1

        lda SPRITE_X_MSB
        and #%11111101
        sta SPRITE_X_MSB
        lda mouse_sprite_x+1
        and #$01
        beq +
        lda SPRITE_X_MSB
        ora #%00000010
        sta SPRITE_X_MSB
+
        lda VIC4_SPRXMSB9
        and #%11111101
        sta VIC4_SPRXMSB9
        lda mouse_sprite_x+1
        and #$02
        beq +
        lda VIC4_SPRXMSB9
        ora #%00000010
        sta VIC4_SPRXMSB9
+
        lda VIC4_SPRYMSB8
        and #%11111101
        sta VIC4_SPRYMSB8
        lda VIC4_SPRYMSB9
        and #%11111101
        sta VIC4_SPRYMSB9

        lda mouse_sprite_x
        sta SPRITE1_X
        lda mouse_sprite_y
        sta SPRITE1_Y

        lda SPRITE_ENABLE
        ora #%00000010
        sta SPRITE_ENABLE
        rts

mouse_hide_block_sprite:
        lda SPRITE_ENABLE
        and #%11111101
        sta SPRITE_ENABLE
        rts

; Position sprite 3 (8x8 road cursor) over the 8x8 cell under the pointer.
mouse_position_road_cursor:
        lda mouse_cell_x
        sta mouse_sprite_x
        lda #0
        sta mouse_sprite_x+1
        asl mouse_sprite_x          ; cell_x * 8 -> pixels
        rol mouse_sprite_x+1
        asl mouse_sprite_x
        rol mouse_sprite_x+1
        asl mouse_sprite_x
        rol mouse_sprite_x+1

        clc
        lda mouse_sprite_x
        adc #<(SPRITE_SCREEN_X + MAIN_PIXEL_X)
        sta mouse_sprite_x
        lda mouse_sprite_x+1
        adc #>(SPRITE_SCREEN_X + MAIN_PIXEL_X)
        sta mouse_sprite_x+1

        lda mouse_cell_y
        asl
        asl
        asl                         ; cell_y * 8
        clc
        adc #(SPRITE_SCREEN_Y + MAIN_PIXEL_Y)
        sta mouse_sprite_y

mouse_set_road_cursor_position:
        clc                         ; apply real-hardware sprite-X correction
        lda mouse_sprite_x
        adc sprite_x_fix
        sta mouse_sprite_x
        lda mouse_sprite_x+1
        adc #0
        sta mouse_sprite_x+1

        lda SPRITE_X_MSB
        and #%11110111
        sta SPRITE_X_MSB
        lda mouse_sprite_x+1
        and #$01
        beq +
        lda SPRITE_X_MSB
        ora #%00001000
        sta SPRITE_X_MSB
+
        lda VIC4_SPRXMSB9
        and #%11110111
        sta VIC4_SPRXMSB9
        lda mouse_sprite_x+1
        and #$02
        beq +
        lda VIC4_SPRXMSB9
        ora #%00001000
        sta VIC4_SPRXMSB9
+
        lda VIC4_SPRYMSB8
        and #%11110111
        sta VIC4_SPRYMSB8
        lda VIC4_SPRYMSB9
        and #%11110111
        sta VIC4_SPRYMSB9

        lda mouse_sprite_x
        sta SPRITE3_X
        lda mouse_sprite_y
        sta SPRITE3_Y

        lda SPRITE_ENABLE
        ora #%00001000
        sta SPRITE_ENABLE
        rts

mouse_hide_road_cursor:
        lda SPRITE_ENABLE
        and #%11110111
        sta SPRITE_ENABLE
        rts

; Place sprite 2 (selector box) over selected_tool's toolbar slot. Column: even
; slots -> left, odd -> right. Row pair advances by 16 pixels per toolbar row.
; Uses toolbox sprite coordinates, not the general mouse/map pointer offset.
sprite_position_selector:
        lda selected_tool
        cmp #UI_BTN_COUNT
        bcc +
        lda #0
        sta selected_tool
+
        lda selected_tool
        and #1
        beq _sps_left
        lda #(UI_TOOL_SELECTOR_X + ((UI_TOOL_COL_RIGHT - UI_TOOL_COL_LEFT) * FCM_CELL_PIXELS))
        bra _sps_x_done
_sps_left:
        lda #UI_TOOL_SELECTOR_X
_sps_x_done:
        clc                         ; apply real-hardware sprite-X correction
        adc sprite_x_fix
        sta SPRITE2_X

        lda selected_tool
        and #$FE
        asl
        asl
        asl
        clc
        adc #UI_TOOL_SELECTOR_Y
        sta SPRITE2_Y

        lda SPRITE_X_MSB
        and #%11111011
        sta SPRITE_X_MSB
        lda VIC4_SPRXMSB9
        and #%11111011
        sta VIC4_SPRXMSB9
        lda VIC4_SPRYMSB8
        and #%11111011
        sta VIC4_SPRYMSB8
        lda VIC4_SPRYMSB9
        and #%11111011
        sta VIC4_SPRYMSB9
        rts

mouse_use_pointer_shape:
        lda #MOUSE_SPRITE_POINTER
        sta mouse_sprite_mode
mouse_busy_off:                     ; the arrow again (A changed)
        lda #<(mouse_pointer_sprite / 64)
        sta mouse_sprite_ptrs
        lda #>(mouse_pointer_sprite / 64)
        sta mouse_sprite_ptrs+1
        rts

; The hourglass, for work that holds the main loop: disk I/O (lowram kio_enter;
; kio_leave puts the arrow back), a new city's terrain, a loaded city's fixup.
; The next frame's sprites_refresh puts the arrow back in any case. A changed.
mouse_busy_on:
        lda #<(mouse_busy_sprite / 64)
        sta mouse_sprite_ptrs
        lda #>(mouse_busy_sprite / 64)
        sta mouse_sprite_ptrs+1
        rts

mouse_use_block_shape:
        lda #MOUSE_SPRITE_BLOCK
        sta mouse_sprite_mode
        lda #<(mouse_block_sprite / 64)
        sta mouse_sprite_ptrs+2
        lda #>(mouse_block_sprite / 64)
        sta mouse_sprite_ptrs+3
        rts

mouse_sprite_x:
        .word 0
mouse_sprite_y:
        .byte 0
mouse_sprite_mode:
        .byte 0
sprite_x_fix:
        .byte 0                     ; real-hardware sprite-X correction (0 or 16)

        .align 16
mouse_sprite_ptrs:
        .fill 16, 0

; The pointers: 16-colour sprites (16 px wide, 21 rows of 8 bytes, high nibble =
; left pixel), padded to 192 bytes. Sprite 0's colour c is entry c of the sprite
; palette bank (assets.asm boot_big_sprites: a copy of the game's entries), so
; $0 = black, $F = white, $A = yellow; PTR_CLEAR is the see-through nibble
; (SPRITE0_COLOR). Generated: the arrow's fill with a 1 px outline round it.
PTR_CLEAR = 2
        .align 64
mouse_pointer_sprite:
        .byte $20,$22,$22,$22,$22,$22,$22,$22
        .byte $0F,$02,$22,$22,$22,$22,$22,$22
        .byte $0F,$F0,$22,$22,$22,$22,$22,$22
        .byte $0F,$FF,$02,$22,$22,$22,$22,$22
        .byte $0F,$FF,$F0,$22,$22,$22,$22,$22
        .byte $0F,$FF,$FF,$02,$22,$22,$22,$22
        .byte $0F,$FF,$FF,$F0,$22,$22,$22,$22
        .byte $0F,$FF,$FF,$FF,$02,$22,$22,$22
        .byte $0F,$FF,$FF,$FF,$F0,$22,$22,$22
        .byte $0F,$FF,$FF,$FF,$FF,$02,$22,$22
        .byte $0F,$FF,$FF,$00,$00,$22,$22,$22
        .byte $0F,$F0,$FF,$02,$22,$22,$22,$22
        .byte $0F,$02,$0F,$F0,$22,$22,$22,$22
        .byte $20,$22,$0F,$F0,$22,$22,$22,$22
        .byte $22,$22,$20,$FF,$02,$22,$22,$22
        .byte $22,$22,$20,$FF,$02,$22,$22,$22
        .byte $22,$22,$22,$00,$22,$22,$22,$22
        .byte $22,$22,$22,$22,$22,$22,$22,$22
        .byte $22,$22,$22,$22,$22,$22,$22,$22
        .byte $22,$22,$22,$22,$22,$22,$22,$22
        .byte $22,$22,$22,$22,$22,$22,$22,$22
        .fill 192 - 21 * 8, $22
        .align 64
mouse_busy_sprite:
        .byte $00,$00,$00,$00,$00,$00,$02,$22
        .byte $0F,$FF,$FF,$FF,$FF,$FF,$02,$22
        .byte $00,$00,$00,$00,$00,$00,$02,$22
        .byte $20,$FF,$FF,$FF,$FF,$F0,$22,$22
        .byte $20,$FA,$AA,$AA,$AA,$F0,$22,$22
        .byte $22,$0F,$AA,$AA,$AF,$02,$22,$22
        .byte $22,$20,$FA,$AA,$F0,$22,$22,$22
        .byte $22,$22,$0F,$AF,$02,$22,$22,$22
        .byte $22,$22,$20,$F0,$22,$22,$22,$22
        .byte $22,$22,$0F,$FF,$02,$22,$22,$22
        .byte $22,$20,$FF,$AF,$F0,$22,$22,$22
        .byte $22,$0F,$FA,$AA,$FF,$02,$22,$22
        .byte $20,$FF,$AA,$AA,$AF,$F0,$22,$22
        .byte $20,$FA,$AA,$AA,$AA,$F0,$22,$22
        .byte $00,$00,$00,$00,$00,$00,$02,$22
        .byte $0F,$FF,$FF,$FF,$FF,$FF,$02,$22
        .byte $00,$00,$00,$00,$00,$00,$02,$22
        .byte $22,$22,$22,$22,$22,$22,$22,$22
        .byte $22,$22,$22,$22,$22,$22,$22,$22
        .byte $22,$22,$22,$22,$22,$22,$22,$22
        .byte $22,$22,$22,$22,$22,$22,$22,$22
        .fill 192 - 21 * 8, $22

        .align 64
mouse_block_sprite:
        .byte %11111111,%11111111,%00000000
        .byte %10000000,%00000001,%00000000
        .byte %10000000,%00000001,%00000000
        .byte %10000000,%00000001,%00000000
        .byte %10000000,%00000001,%00000000
        .byte %10000000,%00000001,%00000000
        .byte %10000000,%00000001,%00000000
        .byte %10000000,%00000001,%00000000
        .byte %10000000,%00000001,%00000000
        .byte %10000000,%00000001,%00000000
        .byte %10000000,%00000001,%00000000
        .byte %10000000,%00000001,%00000000
        .byte %10000000,%00000001,%00000000
        .byte %10000000,%00000001,%00000000
        .byte %10000000,%00000001,%00000000
        .byte %11111111,%11111111,%00000000
        .byte %00000000,%00000000,%00000000
        .byte %00000000,%00000000,%00000000
        .byte %00000000,%00000000,%00000000
        .byte %00000000,%00000000,%00000000
        .byte %00000000,%00000000,%00000000
        .byte %00000000

        ; Selector box (sprite 2): same as mouse_block_sprite but 1px wider --
        ; right edge at pixel 16 instead of 15. Sprite 1 keeps the 16px box.
        .align 64
sprite_selector_shape:
        .byte %11111111,%11111111,%10000000
        .byte %10000000,%00000000,%10000000
        .byte %10000000,%00000000,%10000000
        .byte %10000000,%00000000,%10000000
        .byte %10000000,%00000000,%10000000
        .byte %10000000,%00000000,%10000000
        .byte %10000000,%00000000,%10000000
        .byte %10000000,%00000000,%10000000
        .byte %10000000,%00000000,%10000000
        .byte %10000000,%00000000,%10000000
        .byte %10000000,%00000000,%10000000
        .byte %10000000,%00000000,%10000000
        .byte %10000000,%00000000,%10000000
        .byte %10000000,%00000000,%10000000
        .byte %10000000,%00000000,%10000000
        .byte %11111111,%11111111,%10000000
        .byte %00000000,%00000000,%00000000
        .byte %00000000,%00000000,%00000000
        .byte %00000000,%00000000,%00000000
        .byte %00000000,%00000000,%00000000
        .byte %00000000,%00000000,%00000000
        .byte %00000000

        ; Road cursor (sprite 3): an 8x8 box outline (uses only the left byte).
        .align 64
sprite_road_cursor_shape:
        .byte %11111111,%00000000,%00000000
        .byte %10000001,%00000000,%00000000
        .byte %10000001,%00000000,%00000000
        .byte %10000001,%00000000,%00000000
        .byte %10000001,%00000000,%00000000
        .byte %10000001,%00000000,%00000000
        .byte %10000001,%00000000,%00000000
        .byte %11111111,%00000000,%00000000
        .byte %00000000,%00000000,%00000000
        .byte %00000000,%00000000,%00000000
        .byte %00000000,%00000000,%00000000
        .byte %00000000,%00000000,%00000000
        .byte %00000000,%00000000,%00000000
        .byte %00000000,%00000000,%00000000
        .byte %00000000,%00000000,%00000000
        .byte %00000000,%00000000,%00000000
        .byte %00000000,%00000000,%00000000
        .byte %00000000,%00000000,%00000000
        .byte %00000000,%00000000,%00000000
        .byte %00000000,%00000000,%00000000
        .byte %00000000,%00000000,%00000000
        .byte %00000000

        ; Zone cursor (sprite 3): a 24x24 box. Drawn as 12 rows (full sprite
        ; width) and Y-expanded x2 by sprite3_use_zone_shape to reach 24px tall.
        .align 64
sprite_zone_cursor_shape:
        .byte %11111111,%11111111,%11111111
        .byte %10000000,%00000000,%00000001
        .byte %10000000,%00000000,%00000001
        .byte %10000000,%00000000,%00000001
        .byte %10000000,%00000000,%00000001
        .byte %10000000,%00000000,%00000001
        .byte %10000000,%00000000,%00000001
        .byte %10000000,%00000000,%00000001
        .byte %10000000,%00000000,%00000001
        .byte %10000000,%00000000,%00000001
        .byte %10000000,%00000000,%00000001
        .byte %11111111,%11111111,%11111111
        .byte %00000000,%00000000,%00000000
        .byte %00000000,%00000000,%00000000
        .byte %00000000,%00000000,%00000000
        .byte %00000000,%00000000,%00000000
        .byte %00000000,%00000000,%00000000
        .byte %00000000,%00000000,%00000000
        .byte %00000000,%00000000,%00000000
        .byte %00000000,%00000000,%00000000
        .byte %00000000,%00000000,%00000000
        .byte %00000000

        ; Coal-plant cursor (sprite 3): a 24x32 box. 16 rows (full sprite width),
        ; Y-expanded x2 by sprite3_use_coalpp_shape to reach 32px tall.
        .align 64
sprite_coalpp_cursor_shape:
        .byte %11111111,%11111111,%11111111
        .byte %10000000,%00000000,%00000001
        .byte %10000000,%00000000,%00000001
        .byte %10000000,%00000000,%00000001
        .byte %10000000,%00000000,%00000001
        .byte %10000000,%00000000,%00000001
        .byte %10000000,%00000000,%00000001
        .byte %10000000,%00000000,%00000001
        .byte %10000000,%00000000,%00000001
        .byte %10000000,%00000000,%00000001
        .byte %10000000,%00000000,%00000001
        .byte %10000000,%00000000,%00000001
        .byte %10000000,%00000000,%00000001
        .byte %10000000,%00000000,%00000001
        .byte %10000000,%00000000,%00000001
        .byte %11111111,%11111111,%11111111
        .byte %00000000,%00000000,%00000000
        .byte %00000000,%00000000,%00000000
        .byte %00000000,%00000000,%00000000
        .byte %00000000,%00000000,%00000000
        .byte %00000000,%00000000,%00000000
        .byte %00000000

        ; Park cursor (sprite 3): a 32x32 box drawn into the first 16 source
        ; columns (bytes 0 and 1) of a 24-wide sprite, X-expanded x2 by
        ; sprite3_use_park_shape so source cols 0..15 render at display cols
        ; 0..31. Byte 2 is zero -- those source cols would have stretched
        ; into display cols 32..47 (16 px past the right edge of the park).
        ; Y-expanded x2 turns 16 rows into 32 px tall. Top edge (row 0) and
        ; bottom edge (row 15) span source cols 0..15 (= display 0..31);
        ; sides keep source col 0 and source col 15 lit (= display cols 0/1
        ; and 30/31, i.e. 2-px wide vertical lines at the box edges).
        .align 64
sprite_park_cursor_shape:
        .byte %11111111,%11111111,%00000000   ; row 0:  full top edge
        .byte %10000000,%00000001,%00000000   ; row 1:  L + R sides
        .byte %10000000,%00000001,%00000000   ; row 2
        .byte %10000000,%00000001,%00000000   ; row 3
        .byte %10000000,%00000001,%00000000   ; row 4
        .byte %10000000,%00000001,%00000000   ; row 5
        .byte %10000000,%00000001,%00000000   ; row 6
        .byte %10000000,%00000001,%00000000   ; row 7
        .byte %10000000,%00000001,%00000000   ; row 8
        .byte %10000000,%00000001,%00000000   ; row 9
        .byte %10000000,%00000001,%00000000   ; row 10
        .byte %10000000,%00000001,%00000000   ; row 11
        .byte %10000000,%00000001,%00000000   ; row 12
        .byte %10000000,%00000001,%00000000   ; row 13
        .byte %10000000,%00000001,%00000000   ; row 14
        .byte %11111111,%11111111,%00000000   ; row 15: full bottom edge
        .byte %00000000,%00000000,%00000000
        .byte %00000000,%00000000,%00000000
        .byte %00000000,%00000000,%00000000
        .byte %00000000,%00000000,%00000000
        .byte %00000000,%00000000,%00000000
        .byte %00000000
