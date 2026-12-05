;=======================================================================================
; Minimap window.
;
; An optional window that shows the whole 120x100-tile city at one pixel per tile
; (the colour of the tile's top-left map cell), with a white rectangle marking the
; part of the map on screen. A click (or click-and-drag) inside the map area
; jumps the view there. The window is toggled by the last slot of the left tool
; rail (MINIMAP_SLOT, formerly the unused "?" placeholder).
;
; Window (18 x 16 FCM cells = 144 x 128 px), local cell coordinates:
;
;       col:  0  1  2  3  4  5 ......... 16 17
;   row  0:   border (top)                     <- drag handle
;   row  1:   |  PIN . M  A  P .......  X  |   <- drag handle (except PIN and X)
;   rows 2-14 | 16 x 13 cells of map pixels |   <- click = jump the view
;   row 15:   border (bottom)
;
;   PIN  raised = floating (drag the title bar to move it); pressed = pinned in
;        place (title bar no longer drags).
;   X    closes the window (same as clicking the rail icon again).
;
; The map area is 128 x 104 px; the 120 x 100 px minimap sits in the middle of it
; with a panel-coloured margin. Its pixels are written straight into 208 dedicated
; char bitmaps (MM_CONTENT_CHAR_BASE..) and the window's screen cells just point at
; them, so moving the window only re-stamps screen cells; it never rebuilds pixels.
;
; Interaction with the map renderer (render.asm):
;   * The window is aligned to the 16x16 tile grid (even column, odd row, whole
;     tiles), and render_viewport skips every tile under it, so a map redraw never
;     scrubs the window and the window never needs redrawing for it.
;   * Closing or moving the window redraws only the tiles that were under it
;     (minimap_restore_rect), not the whole map.
;   * A modal popup (inspect, budget, save/load, ...) still works on top of an open
;     minimap: the window is inert while overlay_active, and when the popup closes
;     the view-dirty redraw also re-stamps the window (minimap_update).
;   * Unlike the popups the window is not modal: the map, tools and the simulation
;     keep running while it is open. Set MINIMAP_PAUSES_SIM = 1 to freeze the
;     clock while it is open, the way a popup does (clock.asm).
;
; Pixel colours come from mm_color_tab (cell value -> palette index, built at
; assembly time from the cell-range constants in platform.asm).
;=======================================================================================

MINIMAP_PAUSES_SIM  = 0             ; 1 = clock stops while the minimap is open

MM_WIN_W            = 18            ; cells (even: whole tiles)
MM_WIN_H            = 16            ; cells (even: whole tiles)
MM_CONTENT_COLS     = 16            ; map area, in cells
MM_CONTENT_ROWS     = 13
MM_CONTENT_CHARS    = MM_CONTENT_COLS * MM_CONTENT_ROWS     ; 208 char bitmaps
MM_PAD_X            = (MM_CONTENT_COLS * 8 - CITY_COLS) / 2 ; 4 px margin left/right
MM_PAD_Y            = (MM_CONTENT_ROWS * 8 - CITY_ROWS) / 2 ; 2 px margin top/bottom
MM_TILES_W          = MM_WIN_W / 2
MM_TILES_H          = MM_WIN_H / 2

; Window position limits (cells). Column must be even and row odd so the window
; covers whole map tiles (tile (tx,ty) occupies cols MAIN_COL+2tx.., rows MAIN_ROW+2ty..).
MM_COL_MIN          = MAIN_COL
MM_COL_MAX          = VIEW_COLS - MM_WIN_W
MM_ROW_MIN          = MAIN_ROW + 2      ; keep clear of the chrome rows
MM_ROW_MAX          = VIEW_ROWS - MM_WIN_H
MM_COL_DEFAULT      = MM_COL_MAX
MM_ROW_DEFAULT      = MM_ROW_MAX

; Content chars in the 640-mode doubled layout (platform.asm DBL_*): logical
; char k = 128 bytes at MM_CHAR_PHYS + k*128, left half then right half.
MM_CHAR_PHYS        = DBL_CHAR_ADDR + MM_CONTENT_CHAR_BASE * 128
        .cerror !HIRES, "minimap.asm writes the HIRES doubled char layout"
MM_REFRESH_MASK     = $3F           ; also rebuild the pixels every 64 frames
MM_MIN_FRAMES       = 2             ; at most one pixel rebuild per this many frames

; Palette indices (the game's existing palette; see assets/palette.asm).
MM_C_PANEL          = $0C
MM_C_RECT           = $0F           ; viewport rectangle (white)
MM_C_WATER          = $08
MM_C_GROUND         = $10
MM_C_TREE           = $03
MM_C_ROAD           = $0C
MM_C_RAIL           = $05
MM_C_POWER          = $09
MM_C_RES            = $07           ; residential: built / zoned-only
MM_C_RES_EMPTY      = $02
MM_C_COM            = $0E           ; commercial
MM_C_COM_EMPTY      = $18
MM_C_IND            = $06           ; industrial
MM_C_IND_EMPTY      = $24
MM_C_PARK           = $02
MM_C_POLICE         = $01
MM_C_FIRE           = $0D
MM_C_PLANT          = $0B
MM_C_DEBRIS         = $0B
MM_C_BURN           = $0D           ; fire (red)
MM_C_TORNADO        = $0F
MM_C_AIRBLDG        = $2E           ; airport terminal / hangars (cream)

; Data overlays: mode 0 is the plain map (rendered here); modes 1.. are drawn by
; the ovr-mmap overlay (zones, power, traffic, pollution, crime, land value,
; police and fire coverage). Clicking the title label cycles the mode; the
; overlay writes the label into mm_title.
MM_MODE_COUNT       = 9
MM_TITLE_COL        = 3             ; window-local columns of the clickable label
MM_TITLE_LEN        = 11
MMAP_FN_RENDER      = 0             ; ovr-mmap entry points (A on entry)
MMAP_FN_TITLE       = 1

        .cerror (MM_COL_MIN & 1) != 0,      "minimap column limits must be even (tile aligned)"
        .cerror (MM_COL_MAX & 1) != 0,      "minimap column limits must be even (tile aligned)"
        .cerror (MM_ROW_MIN & 1) == 0,      "minimap row limits must be odd (tile aligned)"
        .cerror (MM_ROW_MAX & 1) == 0,      "minimap row limits must be odd (tile aligned)"
        .cerror MM_WIN_H - 3 != MM_CONTENT_ROWS, "minimap window height = content rows + border + title + border"
        .cerror MM_WIN_W - 2 != MM_CONTENT_COLS, "minimap window width = content cols + 2 borders"
        .cerror MM_CONTENT_CHAR_BASE + MM_CONTENT_CHARS > 1024, "minimap chars exceed resident char-bank window"
        .cerror MM_PAD_X < 0,               "minimap content narrower than the map"

;---------------------------------------------------------------------------------------
; minimap_init (boot, once): install the 3 title-bar glyph bitmaps, blank the content
; chars to panel colour, blank the pixel line buffer. The window starts closed.
;---------------------------------------------------------------------------------------
minimap_init:
        #STAMP_CHAR MM_PIN_UP_CHAR, mm_glyph_pin_up
        #STAMP_CHAR MM_PIN_DN_CHAR, mm_glyph_pin_dn
        #STAMP_CHAR MM_CLOSE_CHAR,  mm_glyph_close

        ; Blank the content chars: DMA fill of MM_CONTENT_CHARS*64 bytes in CHAR_DATA's bank.
        lda #$00
        sta $D707
        .byte $80, $00              ; src MB (unused by fill)
        .byte $81, $00              ; dst MB = $00
        .byte $00                   ; end of option list
        .byte $03                   ; FILL
        .word MM_CONTENT_CHARS * 128
        .byte MM_C_PANEL, $00       ; fill byte (src addr lo)
        .byte $00                   ; src bank
        .word <>MM_CHAR_PHYS        ; dst addr
        .byte `MM_CHAR_PHYS         ; dst bank
        .byte $00                   ; command high byte
        .word $0000                 ; modulo

        ldx #MM_CONTENT_COLS * 8 - 1
        lda #MM_C_PANEL
_mmi_line:
        sta mm_line,x
        dex
        bpl _mmi_line

        lda #0
        sta mm_open
        sta mm_drag
        sta mm_jump
        sta mm_pinned
        lda #MM_COL_DEFAULT
        sta mm_col
        lda #MM_ROW_DEFAULT
        sta mm_row
        jsr minimap_set_geometry
        rts

; Tile rectangle covered by the window (viewport tile coordinates).
minimap_set_geometry:
        lda mm_col
        sec
        sbc #MAIN_COL
        lsr
        sta mm_tx0
        lda mm_row
        sec
        sbc #MAIN_ROW
        lsr
        sta mm_ty0
        rts

;---------------------------------------------------------------------------------------
; Rail icon: open / close.
;---------------------------------------------------------------------------------------
minimap_toggle:
        lda mm_open
        bne minimap_close
        lda #1
        sta mm_open
        sta mm_pix_dirty
        sta mm_frame_dirty
        lda #MM_MIN_FRAMES
        sta mm_since                ; rebuild the pixels on the very next minimap_update
        lda #0
        sta mm_drag
        sta mm_jump
        rts

minimap_close:
        lda #0
        sta mm_open
        sta mm_drag
        sta mm_jump
        sta mm_pix_dirty
        sta mm_frame_dirty
        lda #1
        sta mouse_ignore_left_until_release     ; a click on the X must not paint the map
        ; fall through: put the map back under the window

; Redraw only the map tiles that lie under the window's current rectangle.
minimap_restore_rect:
        lda #0                      ; the title row's cells become map again
        jsr mm_title_attr
        lda mm_ty0
        sta mm_ry
_mrr_row:
        lda mm_tx0
        sta mm_rx
_mrr_col:
        lda mm_rx
        sta render_tile_x
        lda mm_ry
        sta render_tile_y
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
        inc mm_rx
        lda mm_rx
        sec
        sbc mm_tx0
        cmp #MM_TILES_W
        bne _mrr_col
        inc mm_ry
        lda mm_ry
        sec
        sbc mm_ty0
        cmp #MM_TILES_H
        bne _mrr_row
        rts

;---------------------------------------------------------------------------------------
; Render-loop hooks (render.asm).
;---------------------------------------------------------------------------------------

; render_viewport just redrew the map (skipping the window's tiles). The pixels
; are stale (map or view changed) and a popup that closed may have left debris
; on the window's cells, so rebuild both.
minimap_after_viewport:
        lda mm_open
        beq _maf_done
        lda #1
        sta mm_pix_dirty
        sta mm_frame_dirty
_maf_done:
        rts

; Once per frame at the end of render_frame.
minimap_update:
        lda mm_open
        beq _mu_done
        lda overlay_active
        bne _mu_done                ; a popup is on top: leave the screen alone
        inc mm_tick
        lda mm_since
        cmp #MM_MIN_FRAMES
        bcs _mu_have_since
        inc mm_since
_mu_have_since:
        lda mm_tick
        and #MM_REFRESH_MASK
        bne _mu_no_refresh
        lda #1
        sta mm_pix_dirty            ; pick up changes the sim made without a view redraw
_mu_no_refresh:
        lda mm_pix_dirty
        beq _mu_frame
        lda mm_since
        cmp #MM_MIN_FRAMES
        bcc _mu_frame
        lda #0
        sta mm_pix_dirty
        sta mm_since
        jsr minimap_render_pixels
_mu_frame:
        lda mm_frame_dirty
        beq _mu_done
        lda #0
        sta mm_frame_dirty
        jmp minimap_draw_frame
_mu_done:
        rts

;---------------------------------------------------------------------------------------
; Mouse. Called from mouse_dispatch before edge-scrolling. Returns carry SET when the
; pointer/button state belongs to the window (the caller then skips map handling).
;---------------------------------------------------------------------------------------
minimap_handle_mouse:
        lda mm_open
        bne _mhm_open
        clc
        rts
_mhm_open:
        lda mm_drag
        beq _mhm_no_drag
        lda mouse_buttons
        and #MOUSE_BUTTON_LEFT
        bne _mhm_dragging
        lda #0
        sta mm_drag                 ; released
        bra _mhm_eat
_mhm_dragging:
        jsr mm_drag_update
        bra _mhm_eat
_mhm_no_drag:
        jsr mm_classify             ; A = region
        sta mm_region
        lda mm_jump
        beq _mhm_no_jump
        lda mouse_buttons
        and #MOUSE_BUTTON_LEFT
        bne _mhm_jumping
        lda #0
        sta mm_jump                 ; released
        bra _mhm_eat
_mhm_jumping:
        lda mm_region
        cmp #MM_R_CONTENT
        bne _mhm_eat                ; wandered off the map area: just hold
        jsr mm_jump_to_pointer
        bra _mhm_eat
_mhm_no_jump:
        lda mm_region
        beq _mhm_pass               ; pointer not over the window
        lda mouse_left_click
        beq _mhm_eat                ; hovering
        lda #1
        sta mouse_ignore_left_until_release     ; this press belongs to the window, even if the
                                                ; pointer leaves it while held (no stray painting)
        lda mm_region
        cmp #MM_R_CONTENT
        beq _mhm_start_jump
        cmp #MM_R_PIN
        beq _mhm_pin
        cmp #MM_R_CLOSE
        beq _mhm_close
        cmp #MM_R_TITLE
        bne _mhm_eat                ; inert border
        lda mm_lr                   ; title-bar label: next data overlay
        cmp #1
        bne _mhm_title_drag
        lda mm_lc
        sec
        sbc #MM_TITLE_COL
        cmp #MM_TITLE_LEN
        bcc _mhm_mode
_mhm_title_drag:
        lda mm_pinned
        bne _mhm_eat                ; pinned: title bar doesn't drag
        lda #1
        sta mm_drag
        lda mm_lc
        sta mm_grab_c
        lda mm_lr
        sta mm_grab_r
        bra _mhm_eat
_mhm_start_jump:
        lda #1
        sta mm_jump
        jsr mm_jump_to_pointer
        bra _mhm_eat
_mhm_mode:
        jsr audio_click
        ldx mm_mode
        inx
        cpx #MM_MODE_COUNT
        bcc +
        ldx #0
+       stx mm_mode
        lda #MMAP_FN_TITLE
        jsr mmap_ovr_call           ; label -> mm_title
        lda #1
        sta mm_pix_dirty
        sta mm_frame_dirty
        lda #MM_MIN_FRAMES
        sta mm_since
        bra _mhm_eat
_mhm_pin:
        jsr audio_click
        lda mm_pinned
        eor #1
        sta mm_pinned
        lda #1
        sta mm_frame_dirty
        bra _mhm_eat
_mhm_close:
        jsr audio_click
        jsr minimap_close
_mhm_eat:
        lda #0
        sta mouse_over_main         ; hides the map cursor sprites while over the window
        sec
        rts
_mhm_pass:
        clc
        rts

MM_R_NONE           = 0
MM_R_TITLE          = 1             ; top border + title bar: drag handle
MM_R_PIN            = 2
MM_R_CLOSE          = 3
MM_R_CONTENT        = 4
MM_R_BORDER         = 5

; Pointer position in whole cells (mm_pcol/mm_prow), clamped to the screen.
mm_pointer_cell:
        lda mouse_x+1
        bmi _mpc_zero_x
        lsr                         ; (hi:lo) >> 3 -> cell column 0..39
        lda mouse_x
        ror
        lsr
        lsr
        bra _mpc_have_x
_mpc_zero_x:
        lda #0
_mpc_have_x:
        sta mm_pcol
        lda mouse_y+1
        bne _mpc_zero_y
        lda mouse_y
        lsr
        lsr
        lsr
        bra _mpc_have_y
_mpc_zero_y:
        lda #0
_mpc_have_y:
        sta mm_prow
        rts

; Which part of the window is under the pointer? Returns A = MM_R_*, and leaves the
; window-local cell in mm_lc / mm_lr.
mm_classify:
        lda mouse_x+1
        bmi _mcl_out
        cmp #2
        bcs _mcl_out
        lda mouse_y+1
        bne _mcl_out
        jsr mm_pointer_cell
        sec
        lda mm_pcol
        sbc mm_col
        bcc _mcl_out
        cmp #MM_WIN_W
        bcs _mcl_out
        sta mm_lc
        sec
        lda mm_prow
        sbc mm_row
        bcc _mcl_out
        cmp #MM_WIN_H
        bcs _mcl_out
        sta mm_lr
        cmp #2
        bcs _mcl_below_title
        cmp #1
        bne _mcl_title              ; row 0: top border
        lda mm_lc
        cmp #1
        beq _mcl_pin
        cmp #MM_WIN_W - 2
        beq _mcl_close
_mcl_title:
        lda #MM_R_TITLE
        rts
_mcl_pin:
        lda #MM_R_PIN
        rts
_mcl_close:
        lda #MM_R_CLOSE
        rts
_mcl_below_title:
        cmp #MM_WIN_H - 1
        beq _mcl_border
        lda mm_lc
        beq _mcl_border
        cmp #MM_WIN_W - 1
        beq _mcl_border
        lda #MM_R_CONTENT
        rts
_mcl_border:
        lda #MM_R_BORDER
        rts
_mcl_out:
        lda #MM_R_NONE
        rts

; Move the window so the grabbed point follows the pointer, snapped to the tile grid.
mm_drag_update:
        jsr mm_pointer_cell
        lda mm_pcol
        sec
        sbc mm_grab_c
        bcs +
        lda #0
+       and #$FE                    ; even column
        cmp #MM_COL_MIN
        bcs +
        lda #MM_COL_MIN
+       cmp #MM_COL_MAX + 1
        bcc +
        lda #MM_COL_MAX
+       sta mm_newcol
        lda mm_prow
        sec
        sbc mm_grab_r
        bcs +
        lda #0
+       ora #1                      ; odd row
        cmp #MM_ROW_MIN
        bcs +
        lda #MM_ROW_MIN
+       cmp #MM_ROW_MAX + 1
        bcc +
        lda #MM_ROW_MAX
+       sta mm_newrow
        lda mm_newcol
        cmp mm_col
        bne _mdu_move
        lda mm_newrow
        cmp mm_row
        beq _mdu_done
_mdu_move:
        jsr minimap_restore_rect    ; map back under the old rectangle
        lda mm_newcol
        sta mm_col
        lda mm_newrow
        sta mm_row
        jsr minimap_set_geometry
        lda #1
        sta mm_frame_dirty
_mdu_done:
        rts

; Centre the view on the minimap pixel under the pointer (pointer must be over the map
; area; mm_lc / mm_lr are set by mm_classify). Visible map tile rows are
; view_y+1..view_y+MAIN_TILE_ROWS-1 (tile row 0 sits under the chrome), so aim for +6.
mm_jump_to_pointer:
        lda mm_lc                   ; px = (lc-1)*8 + pointer x within the cell
        sec
        sbc #1
        asl
        asl
        asl
        sta mm_tmp
        lda mouse_x
        and #7
        clc
        adc mm_tmp
        sec
        sbc #MM_PAD_X
        bcs +
        lda #0
+       cmp #CITY_COLS
        bcc +
        lda #CITY_COLS - 1
+       sec                         ; view_x = tx - MAIN_TILE_COLS/2
        sbc #MAIN_TILE_COLS / 2
        bcs +
        lda #0
+       cmp #CITY_VIEW_MAX_X + 1
        bcc +
        lda #CITY_VIEW_MAX_X
+       sta mm_newcol
        lda mm_lr                   ; py = (lr-2)*8 + pointer y within the cell
        sec
        sbc #2
        asl
        asl
        asl
        sta mm_tmp
        lda mouse_y
        and #7
        clc
        adc mm_tmp
        sec
        sbc #MM_PAD_Y
        bcs +
        lda #0
+       cmp #CITY_ROWS
        bcc +
        lda #CITY_ROWS - 1
+       sec                         ; view_y = ty - (MAIN_TILE_ROWS/2)
        sbc #MAIN_TILE_ROWS / 2
        bcs +
        lda #0
+       cmp #CITY_VIEW_MAX_Y + 1
        bcc +
        lda #CITY_VIEW_MAX_Y
+       sta mm_newrow
        lda mm_newcol
        cmp view_x
        bne _mjp_apply
        lda mm_newrow
        cmp view_y
        beq _mjp_done
_mjp_apply:
        lda mm_newcol
        sta view_x
        lda mm_newrow
        sta view_y
        jmp render_mark_view_dirty  ; redraws the map; minimap_after_viewport refreshes the rectangle
_mjp_done:
        rts

;---------------------------------------------------------------------------------------
; Drawing.
;---------------------------------------------------------------------------------------

; Colour-RAM attributes of the title-bar cells (window cols 1..W-2, row 1):
; A = TOPBAR_ATTR (navy bar from the alternate palette bank, like the top bar)
; or 0 (plain, before the map is drawn back there).
mm_title_attr:
        sta mm_tmp
        lda mm_row
        inc a
        sta snc_row
        lda mm_col
        inc a
        asl                         ; physical column
        jsr fcm_scr_ptr
        clc
        lda PTR+1
        adc #>COLRAM_DELTA
        sta PTR+1
        lda PTR+2
        adc #`COLRAM_DELTA
        sta PTR+2
        lda #COLRAM_DELTA >> 24
        sta PTR+3
        ldz #1
        lda mm_tmp
-       sta [PTR],z
        inz
        inz
        cpz #(MM_WIN_W - 2) * 4 + 1
        bne -
        ldz #0
        stz PTR+3
        rts

; Stamp every screen cell of the window (border, title bar, map-area chars).
minimap_draw_frame:
        lda #TOPBAR_ATTR
        jsr mm_title_attr
        lda #0
        sta mm_dr
_mdf_row:
        lda #0
        sta mm_dc
_mdf_col:
        jsr mm_pick_char            ; A = char lo, X = char hi
        stx snc_char_hi
        pha
        clc
        lda mm_dc
        adc mm_col
        tax
        clc
        lda mm_dr
        adc mm_row
        tay
        pla
        jsr set_fcm_char16
        inc mm_dc
        lda mm_dc
        cmp #MM_WIN_W
        bne _mdf_col
        inc mm_dr
        lda mm_dr
        cmp #MM_WIN_H
        bne _mdf_row
        rts

; Char for window-local cell (mm_dc, mm_dr) -> A = lo, X = hi.
mm_pick_char:
        lda mm_dr
        beq _mpk_top
        cmp #MM_WIN_H - 1
        beq _mpk_bottom
        lda mm_dc
        beq _mpk_left
        cmp #MM_WIN_W - 1
        beq _mpk_right
        lda mm_dr
        cmp #1
        beq _mpk_title
        ; map area: char = MM_CONTENT_CHAR_BASE + (dr-2)*16 + (dc-1)
        sec
        sbc #2
        asl
        asl
        asl
        asl                         ; (dr-2)*16 <= 12*16 = 192
        sta mm_tmp
        lda mm_dc
        clc
        adc mm_tmp                  ; + dc (the -1 is folded into the base below)
        sta mm_tmp
        lda #<(MM_CONTENT_CHAR_BASE - 1)
        clc
        adc mm_tmp
        pha
        lda #>(MM_CONTENT_CHAR_BASE - 1)
        adc #0
        tax
        pla
        rts
_mpk_title:
        lda mm_dc
        cmp #1
        beq _mpk_pin
        cmp #MM_WIN_W - 2
        beq _mpk_x
        sec
        sbc #MM_TITLE_COL
        cmp #MM_TITLE_LEN
        bcs _mpk_blank
        tax
        lda mm_title,x
        ldx #0
        rts
_mpk_blank:
        lda #UI_TILE_PANEL
        ldx #0
        rts
_mpk_pin:
        lda mm_pinned
        bne +
        lda #<MM_PIN_UP_CHAR
        ldx #>MM_PIN_UP_CHAR
        rts
+       lda #<MM_PIN_DN_CHAR
        ldx #>MM_PIN_DN_CHAR
        rts
_mpk_x:
        lda #<MM_CLOSE_CHAR
        ldx #>MM_CLOSE_CHAR
        rts
_mpk_top:
        lda mm_dc
        beq _mpk_tl
        cmp #MM_WIN_W - 1
        beq _mpk_tr
        lda #<BORDER_T_CHAR
        ldx #>BORDER_T_CHAR
        rts
_mpk_tl:
        lda #<BORDER_TL_CHAR
        ldx #>BORDER_TL_CHAR
        rts
_mpk_tr:
        lda #<BORDER_TR_CHAR
        ldx #>BORDER_TR_CHAR
        rts
_mpk_bottom:
        lda mm_dc
        beq _mpk_bl
        cmp #MM_WIN_W - 1
        beq _mpk_br
        lda #<BORDER_B_CHAR
        ldx #>BORDER_B_CHAR
        rts
_mpk_bl:
        lda #<BORDER_BL_CHAR
        ldx #>BORDER_BL_CHAR
        rts
_mpk_br:
        lda #<BORDER_BR_CHAR
        ldx #>BORDER_BR_CHAR
        rts
_mpk_left:
        lda #<BORDER_L_CHAR
        ldx #>BORDER_L_CHAR
        rts
_mpk_right:
        lda #<BORDER_R_CHAR
        ldx #>BORDER_R_CHAR
        rts

; Rebuild the 120x100 pixels: one map row of tiles at a time (the TL cell of every
; tile), composed into mm_line, then copied into the 16 content chars of that pixel
; row. The viewport rectangle is drawn into the line before it is copied.
minimap_render_pixels:
        lda mm_mode
        beq +
        lda #MMAP_FN_RENDER
        jmp mmap_ovr_call           ; data overlay: ovr-mmap draws the pixels
+       lda view_y                  ; visible tile rows view_y+1 .. view_y+MAIN_TILE_ROWS-1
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
_mrp_row:
        lda mm_rowoff
        sta MAP_PTR
        lda mm_rowoff+1
        sta MAP_PTR+1
        lda #`ATTIC_MAP_PHYS
        sta MAP_PTR+2
        lda #ATTIC_MAP_PHYS >> 24
        sta MAP_PTR+3

        ldy #MM_PAD_X
        ldz #0
_mrp_px:
        lda [MAP_PTR],z
        tax
        lda mm_color_tab,x
        sta mm_line,y
        inz
        inz
        iny
        cpy #MM_PAD_X + CITY_COLS
        bne _mrp_px

        ; viewport rectangle
        lda mm_ty
        cmp mm_ry0
        bcc _mrp_copy
        cmp mm_ry1
        beq _mrp_hedge
        bcs _mrp_copy
        cmp mm_ry0
        beq _mrp_hedge
        lda #MM_C_RECT              ; middle row: left and right edges
        ldy mm_rx0
        sta mm_line,y
        ldy mm_rx1
        sta mm_line,y
        bra _mrp_copy
_mrp_hedge:                         ; top / bottom row: full width
        lda #MM_C_RECT
        ldy mm_rx0
_mrp_h:
        sta mm_line,y
        cpy mm_rx1
        beq _mrp_copy
        iny
        bra _mrp_h

_mrp_copy:
        jsr mm_store_line           ; mm_line -> the content chars of this pixel row

        clc                         ; next tile row = 2 cell rows = 480 bytes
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
        jmp _mrp_row
+       rts

;---------------------------------------------------------------------------------------
; mm_store_line: copy mm_line (MM_CONTENT_COLS*8 pixels) into pixel row
; py = mm_ty + MM_PAD_Y of the content chars, every pixel doubled for the 640
; screen. Also called by ovr-mmap. Sets mm_py; clobbers A, X, Z, PTR.
;---------------------------------------------------------------------------------------
mm_store_line:
        lda mm_ty
        clc
        adc #MM_PAD_Y
        sta mm_py
        and #7
        asl
        asl
        asl                         ; (py&7)*8
        clc
        adc #<MM_CHAR_PHYS
        sta PTR
        lda mm_py
        and #$F8                    ; (py>>3)*2048 bytes = (py&$F8) pages
        adc #>MM_CHAR_PHYS
        sta PTR+1
        lda #`MM_CHAR_PHYS
        adc #0
        sta PTR+2
        lda #0
        sta PTR+3
        ldx #0
_msl_cc:
        ldz #0                      ; pixels 0-3 -> left half
_msl_l:
        lda mm_line,x
        sta [PTR],z
        inz
        sta [PTR],z
        inz
        inx
        cpz #8
        bne _msl_l
        ldz #64                     ; pixels 4-7 -> right half
_msl_r:
        lda mm_line,x
        sta [PTR],z
        inz
        sta [PTR],z
        inz
        inx
        cpz #72
        bne _msl_r
        clc
        lda PTR
        adc #128
        sta PTR
        bcc +
        inc PTR+1
        bne +
        inc PTR+2
+       cpx #MM_CONTENT_COLS * 8
        bne _msl_cc
        rts

;---------------------------------------------------------------------------------------
; Cell value -> minimap palette index (assembly-time table).
;---------------------------------------------------------------------------------------
mm_color_tab:
        .for v = 0, v < 256, v += 1
        .if v == TILE_WATER || (v >= WATER_SHORE_CELL_FIRST && v <= WATER_SHORE_CELL_LAST)
        .byte MM_C_WATER
        .elsif v == TILE_GROUND
        .byte MM_C_GROUND
        .elsif v >= TREE_CELL_FIRST && v <= TREE_CELL_LAST
        .byte MM_C_TREE
        .elsif v >= ROAD_CELL_FIRST && v <= ROAD_CELL_LAST
        .byte MM_C_ROAD
        .elsif v >= POWERLINE_CELL_FIRST && v <= POWERLINE_CELL_LAST
        .byte MM_C_POWER
        .elsif v >= POWER_BRIDGE_CELL_FIRST && v <= POWER_BRIDGE_CELL_LAST
        .byte MM_C_POWER
        .elsif v >= RAIL_CELL_FIRST && v <= RAIL_CELL_LAST
        .byte MM_C_RAIL
        .elsif (v >= COALPP_CELL_FIRST && v <= COALPP_CELL_LAST) || (v >= NUCLEARPP_CELL_FIRST && v <= NUCLEARPP_CELL_LAST)
        .byte MM_C_PLANT
        .elsif v >= ZONE_CELL_FIRST && v < ZONE_CELL_FIRST + 9
        .byte MM_C_RES_EMPTY
        .elsif v >= ZONE_CELL_FIRST + 9 && v < ZONE_CELL_FIRST + 18
        .byte MM_C_COM_EMPTY
        .elsif v >= ZONE_CELL_FIRST + 18 && v <= ZONE_CELL_LAST
        .byte MM_C_IND_EMPTY
        .elsif v >= RES_HOUSE_CELL_FIRST && v <= APT_CELL_LAST
        .byte MM_C_RES
        .elsif v >= COM_HEAVY_CELL_FIRST && v <= COM_HEAVY_CELL_LAST
        .byte MM_C_COM
        .elsif v >= IND_HEAVY_CELL_FIRST && v <= IND_HEAVY_CELL_LAST
        .byte MM_C_IND
        .elsif v >= PARK_CELL_FIRST && v <= PARK_CELL_LAST
        .byte MM_C_PARK
        .elsif v >= POLICE_CELL_FIRST && v <= POLICE_CELL_LAST
        .byte MM_C_POLICE
        .elsif v >= FIRESTATION_CELL_FIRST && v <= FIRESTATION_CELL_LAST
        .byte MM_C_FIRE
        .elsif v >= SPECIAL_CELL_FIRST && v <= SPECIAL_CELL_LAST
        .byte MM_C_PLANT
        .elsif v == AIRPORT_CELL_FIRST || v == AIRPORT_CELL_GRASS
        .byte MM_C_PARK             ; airport classes: grass, runways / aprons, buildings
        .elsif v == AIRPORT_CELL_TARMAC
        .byte MM_C_ROAD
        .elsif v >= AIRPORT_CELL_BUILDING && v <= AIRPORT_CELL_LAST
        .byte MM_C_AIRBLDG
        .elsif v == DEBRIS_CELL_FIRST
        .byte MM_C_DEBRIS
        .elsif v >= FIRE_CELL_A && v <= FIRE_CELL_NEW
        .byte MM_C_BURN
        .elsif v == FLOOD_CELL
        .byte MM_C_WATER
        .elsif v == TORNADO_CELL || v == MONSTER_CELL
        .byte MM_C_TORNADO
        .elsif v == RADIATION_CELL
        .byte 6                         ; fallout (yellow)
        .else
        .byte MM_C_GROUND
        .fi
        .next

;---------------------------------------------------------------------------------------
; Title-bar glyphs (8x8, palette indices): PIN raised = floating, PIN pressed = pinned
; (red pin), CLOSE = X. Same raised bevel as the popup border: white top/left, grey
; bottom/right, panel ($0C) face.
;---------------------------------------------------------------------------------------
mm_glyph_pin_up:
        .byte $0F,$0F,$0F,$0F,$0F,$0F,$0F,$05
        .byte $0F,$0C,$0C,$0C,$0C,$0C,$0C,$05
        .byte $0F,$0C,$0C,$00,$00,$0C,$0C,$05
        .byte $0F,$0C,$00,$0C,$0C,$00,$0C,$05
        .byte $0F,$0C,$00,$0C,$0C,$00,$0C,$05
        .byte $0F,$0C,$0C,$00,$00,$0C,$0C,$05
        .byte $0F,$0C,$0C,$0C,$0C,$0C,$0C,$05
        .byte $05,$05,$05,$05,$05,$05,$05,$05
mm_glyph_pin_dn:
        .byte $05,$05,$05,$05,$05,$05,$05,$0F
        .byte $05,$0C,$0C,$0C,$0C,$0C,$0C,$0F
        .byte $05,$0C,$0C,$00,$00,$0C,$0C,$0F
        .byte $05,$0C,$00,$0D,$0D,$00,$0C,$0F
        .byte $05,$0C,$00,$0D,$0D,$00,$0C,$0F
        .byte $05,$0C,$0C,$00,$00,$0C,$0C,$0F
        .byte $05,$0C,$0C,$0C,$0C,$0C,$0C,$0F
        .byte $0F,$0F,$0F,$0F,$0F,$0F,$0F,$0F
mm_glyph_close:
        .byte $0F,$0F,$0F,$0F,$0F,$0F,$0F,$05
        .byte $0F,$0C,$0C,$0C,$0C,$0C,$0C,$05
        .byte $0F,$0C,$00,$0C,$0C,$00,$0C,$05
        .byte $0F,$0C,$0C,$00,$00,$0C,$0C,$05
        .byte $0F,$0C,$0C,$00,$00,$0C,$0C,$05
        .byte $0F,$0C,$00,$0C,$0C,$00,$0C,$05
        .byte $0F,$0C,$0C,$0C,$0C,$0C,$0C,$05
        .byte $05,$05,$05,$05,$05,$05,$05,$05

;---------------------------------------------------------------------------------------
; State
;---------------------------------------------------------------------------------------
mm_open:                .byte 0     ; window visible
mm_mode:                .byte 0     ; data overlay (0 = plain map, see MM_MODE_COUNT)
mm_title:               .byte UI_TEXT_M, UI_TEXT_A, UI_TEXT_P   ; title label (ovr-mmap rewrites it)
                        .fill MM_TITLE_LEN - 3, UI_TILE_PANEL
mm_pinned:              .byte 0     ; 1 = title bar doesn't drag
mm_col:                 .byte 0     ; window top-left cell (even col, odd row)
mm_row:                 .byte 0
mm_tx0:                 .byte 0     ; window's top-left tile (viewport tile coordinates)
mm_ty0:                 .byte 0
mm_drag:                .byte 0     ; title bar being dragged
mm_grab_c:              .byte 0     ; where in the window the drag grabbed it
mm_grab_r:              .byte 0
mm_jump:                .byte 0     ; click-and-hold panning in the map area
mm_region:              .byte 0
mm_pix_dirty:           .byte 0     ; pixels need rebuilding
mm_frame_dirty:         .byte 0     ; screen cells need re-stamping
mm_tick:                .byte 0
mm_since:               .byte 0     ; frames since the last pixel rebuild
mm_pcol:                .byte 0     ; pointer cell
mm_prow:                .byte 0
mm_lc:                  .byte 0     ; pointer cell relative to the window
mm_lr:                  .byte 0
mm_newcol:              .byte 0
mm_newrow:              .byte 0
mm_rx:                  .byte 0
mm_ry:                  .byte 0
mm_dc:                  .byte 0
mm_dr:                  .byte 0
mm_tmp:                 .byte 0
mm_tmp2:                .byte 0
mm_ty:                  .byte 0
mm_py:                  .byte 0
mm_ry0:                 .byte 0
mm_ry1:                 .byte 0
mm_rx0:                 .byte 0
mm_rx1:                 .byte 0
mm_rowoff:              .word 0
mm_line:                .fill MM_CONTENT_COLS * 8, MM_C_PANEL   ; one pixel row of the map area
