;=======================================================================================
; Popup (resident shared code for every overlay).
;
; Generic modal popup the inspector / save / load overlays all build on. Each
; overlay sets the geometry vars (popup_w/h/l/t) BEFORE calling overlay_open;
; overlay_open then derives the OK button position (centred horizontally, one
; row above the bottom edge) and renders the title bar + body + OK button.
; The hit-test runs against the derived pixel bounds so the same code handles
; any popup size.
;
; A convenience helper `overlay_set_default_geometry` sets 16x8 cells centred
; in the 40-col view (cols 12..27 / rows 8..15) -- the size every overlay used
; before the parameterisation pass.
;
; While the overlay is open:
;   * mouse_handle_ui_click forwards every confirmed left-click here first;
;     clicks on the OK rect close the popup, everything else is swallowed.
;   * render_frame skips render_viewport so the map redraw doesn't paint over
;     the popup chars. Chrome rows (0..2) are still redrawn because they're
;     above the popup and never overlap it.
;   * overlay_close marks the view dirty so the next frame repaints the
;     popup-sized region from the unchanged cell values underneath.
;=======================================================================================

; Fixed parts of the popup design (intrinsic to the OK button glyphs and the
; one-cell title-bar inset). Popup size and position are runtime.
POPUP_OK_W              = 4     ; cells across (32 px)
POPUP_OK_H              = 2     ; cells down (16 px)
POPUP_OK_PIXEL_W        = POPUP_OK_W * 8
POPUP_OK_PIXEL_H        = POPUP_OK_H * 8
POPUP_TITLE_COL_LOCAL   = 1
POPUP_TITLE_ROW_LOCAL   = 1     ; row 0 is the border top; title sits just inside
POPUP_DEFAULT_W         = 16
POPUP_DEFAULT_H         = 8
POPUP_DEFAULT_L         = (VIEW_COLS - POPUP_DEFAULT_W) / 2     ; 12
POPUP_DEFAULT_T         = 8
; tile_names.asm `.cerror`s use this for compile-time string-length checks.
; Tied to the default-popup width since the inspector uses default geometry.
POPUP_TITLE_MAX         = POPUP_DEFAULT_W - 2                    ; 14

;---------------------------------------------------------------------------------------
; overlay_set_default_geometry: 16x8 cells centred horizontally, anchored at
; row 8. Convenience for overlays that don't care about size.
;---------------------------------------------------------------------------------------
overlay_set_default_geometry:
        lda #POPUP_DEFAULT_W
        sta popup_w
        lda #POPUP_DEFAULT_H
        sta popup_h
        lda #POPUP_DEFAULT_L
        sta popup_l
        lda #POPUP_DEFAULT_T
        sta popup_t
        rts

;---------------------------------------------------------------------------------------
; overlay_open
;   A:X = pointer to the title string (each byte is a UI_TEXT_* char id)
;   Y   = title length (clamped to popup_w - 2)
;   Caller has pre-set popup_l / popup_t / popup_w / popup_h.
;
; Derives OK button position + pixel hit-test bounds from the geometry vars,
; draws the popup, sets overlay_active = 1.
;---------------------------------------------------------------------------------------
overlay_open:
        sta overlay_title_ptr
        stx overlay_title_ptr+1

        ; Clamp title length to the title bar's inside (popup_w * 2 - 2 thin
        ; cells: the bar's two end caps).
        sty overlay_title_len
        lda popup_w
        asl
        dec a
        dec a
        cmp overlay_title_len
        bcs +
        sta overlay_title_len
+
        ; popup_ok_col = popup_l + (popup_w - POPUP_OK_W) / 2 (centred horizontally)
        sec
        lda popup_w
        sbc #POPUP_OK_W
        lsr
        clc
        adc popup_l
        sta popup_ok_col

        ; popup_ok_row = popup_t + popup_h - POPUP_OK_H - 1 (one cell padding above bottom)
        clc
        lda popup_t
        adc popup_h
        sec
        sbc #(POPUP_OK_H + 1)
        sta popup_ok_row

        ; Pixel hit-test bounds for overlay_handle_click and overlays that
        ; want to drive their own mouse loop (save/load).
        lda popup_ok_col
        asl
        asl
        asl
        sta popup_ok_x_pixel
        clc
        adc #POPUP_OK_PIXEL_W
        sta popup_ok_x_pixel_end
        lda popup_ok_row
        asl
        asl
        asl
        sta popup_ok_y_pixel
        clc
        adc #POPUP_OK_PIXEL_H
        sta popup_ok_y_pixel_end

        jsr overlay_draw_panel
        jsr overlay_draw_title_text
        jsr overlay_draw_ok

        lda #1
        sta overlay_active
        lda #ST_PANEL                   ; the body's default text style
        sta text_style
        rts

;---------------------------------------------------------------------------------------
; overlay_close
; Clears overlay_active and flags the map view dirty; the next render_frame
; repaints the popup-sized region from the unchanged cells.
;---------------------------------------------------------------------------------------
overlay_close:
        lda #0
        sta overlay_active
        ; Drop any body-click hook so a popup that registered one doesn't
        ; keep dispatching clicks after it closed.
        sta popup_body_click_hook
        sta popup_body_click_hook+1
        sta popup_ok_click_hook
        sta popup_ok_click_hook+1
        sta mouse_left_click
        lda #2
        sta mouse_left_debounce
        lda #1
        sta mouse_ignore_left_until_release
        ; Repaint the chrome as well as the map: a tall popup's navy title bar
        ; sits on status row 2 (the news bar), which the map repaint skips.
        jsr render_mark_ui_dirty
        jmp render_mark_view_dirty

;---------------------------------------------------------------------------------------
; overlay_handle_click
; Called from mouse_handle_ui_click when overlay_active is set. If the click
; is on the OK rect, closes the overlay; otherwise the click is swallowed so
; chrome / map underneath stays inert.
;---------------------------------------------------------------------------------------
overlay_handle_click:
        lda mouse_x+1
        bne _ohc_done               ; off-screen left -- can't be on OK
        ; OK rect first: closes the popup unconditionally.
        lda mouse_x
        cmp popup_ok_x_pixel
        bcc _ohc_body
        cmp popup_ok_x_pixel_end
        bcs _ohc_body
        lda mouse_y
        cmp popup_ok_y_pixel
        bcc _ohc_body
        cmp popup_ok_y_pixel_end
        bcs _ohc_body
        lda popup_ok_click_hook
        ora popup_ok_click_hook+1
        beq _ohc_default_ok
        jmp (popup_ok_click_hook)
_ohc_default_ok:
        jsr audio_click
        jsr overlay_close
        rts
_ohc_body:
        ; Body click: if the active popup registered a body-click hook
        ; (popup_body_click_hook != 0), dispatch through it. The hook
        ; reads mouse_x/y, updates whatever popup state it owns, and rts.
        ; Without a hook, the click is swallowed (existing behaviour).
        lda popup_body_click_hook
        ora popup_body_click_hook+1
        beq _ohc_done
        jmp (popup_body_click_hook)
_ohc_done:
        rts

;---------------------------------------------------------------------------------------
; Window look (thin cells, platform.asm TXS_* / TG_*):
;   rows 0-1        navy title bar (ui_bar), the title centred in white
;   rows 2..h-2     panel grey; frame edge pieces in the outermost physical
;                   columns (black outline + white highlight on the left,
;                   grey shadow + outline on the right)
;   row h-1         the bottom frame edge
; The OK button is a navy ui_bar too. Bodies draw on top in text_style.
;---------------------------------------------------------------------------------------
overlay_draw_panel:
        lda #ST_PANEL
        sta text_style
        lda popup_w
        asl
        sta odp_pw
        dec a
        sta odp_max_col                 ; last physical column (local)
        lda popup_h
        dec a
        sta odp_max_row
        lda #2                          ; rows 0-1 are the title bar
        sta overlay_row_idx
_odp_row:
        ldx #0
_odp_col:
        lda #$80 | TG_FRAME_B           ; bottom row
        ldy overlay_row_idx
        cpy odp_max_row
        beq _odp_bottom
        lda #$80 | TG_LCAP              ; frame left edge
        cpx #0
        beq _odp_put
        lda #$80 | TG_RCAP              ; frame right edge
        cpx odp_max_col
        beq _odp_put
        lda #$A0                        ; inside: blank panel
        bra _odp_put
_odp_bottom:
        cpx #0
        bne +
        lda #$80 | TG_FRAME_BL
+       cpx odp_max_col
        bne _odp_put
        lda #$80 | TG_FRAME_BR
_odp_put:
        phx
        pha
        lda popup_l
        asl
        stx odp_char_lo
        clc
        adc odp_char_lo
        tax
        clc
        lda popup_t
        adc overlay_row_idx
        tay
        pla
        jsr text_put
        plx
        inx
        cpx odp_pw
        bne _odp_col
        inc overlay_row_idx
        lda overlay_row_idx
        cmp popup_h
        bne _odp_row
        rts

;---------------------------------------------------------------------------------------
; The title bar: a full-width ui_bar on rows 0-1 with the title centred.
;---------------------------------------------------------------------------------------
overlay_draw_title_text:
        lda overlay_title_ptr
        sta ub_src
        lda overlay_title_ptr+1
        sta ub_src+1
        lda overlay_title_len
        sta ub_len
        lda #INK_WHITE
        sta ub_ink
        lda popup_l
        asl
        tax
        ldy popup_t
        lda odp_pw
        jmp ui_bar

;---------------------------------------------------------------------------------------
; The OK button: a POPUP_OK_W x POPUP_OK_H navy ui_bar at (popup_ok_col,
; popup_ok_row) labelled "Ok".
;---------------------------------------------------------------------------------------
overlay_draw_ok:
        lda #<str_ok
        sta ub_src
        lda #>str_ok
        sta ub_src+1
        lda #2
        sta ub_len
        lda #INK_WHITE
        sta ub_ink
        lda popup_ok_col
        asl
        tax
        ldy popup_ok_row
        lda #POPUP_OK_W * 2
        jmp ui_bar
        .cerror POPUP_OK_H != 2, "the OK button is a two-row ui_bar"

;---------------------------------------------------------------------------------------
; overlay_groove: an etched divider (TG_GROOVE) across the panel inside on
; popup-local row A. Leaves text_style = ST_PANEL.
;---------------------------------------------------------------------------------------
overlay_groove:
        clc
        adc popup_t
        tay
        lda #ST_PANEL
        sta text_style
        lda popup_l
        asl
        tax
        inx                             ; first inside column
        lda odp_max_col
        dec a
        sta odp_char_lo                 ; inside cells to draw
-       lda #$80 | TG_GROOVE
        jsr text_put
        inx
        dec odp_char_lo
        bne -
        rts

;---------------------------------------------------------------------------------------
; ui_bar: a raised navy bar two rows tall (button or title bar).
;   X = first physical column, Y = top row, A = width in physical cells (>= 2)
;   ub_src / ub_len = the label (text_put bytes: $80 | glyph or UI_TEXT_* ids),
;   centred; ub_ink = its ink (INK_*).
; The top row uses TXS_TOP, the bottom row TXS_BOT: each label glyph is split
; across the two so it sits centred in the 16 px bar. Leaves text_style =
; ST_PANEL.
;---------------------------------------------------------------------------------------
ui_bar:
        sta ub_w
        stx ub_x
        sty ub_y
        sec
        sbc ub_len
        lsr
        sta ub_pad                      ; label start (bar-relative)
        ldx #0
_ub_cell:
        stx ub_i
        lda #$80 | TG_LCAP
        cpx #0
        beq _ub_put
        lda #$80 | TG_RCAP
        inx
        cpx ub_w
        beq _ub_put
        lda ub_i
        sec
        sbc ub_pad                      ; i - pad: before the label wraps high
        tay
        cpy ub_len
        lda #$A0
        bcs _ub_put
        jsr ub_get
_ub_put:
        sta ub_ch
        lda ub_ink
        ora #TXS_TOP << 4
        sta text_style
        lda ub_x
        clc
        adc ub_i
        tax
        ldy ub_y
        lda ub_ch
        jsr text_put
        lda ub_ink
        ora #TXS_BOT << 4
        sta text_style
        iny
        lda ub_ch
        jsr text_put
        ldx ub_i
        inx
        cpx ub_w
        bne _ub_cell
        lda #ST_PANEL
        sta text_style
        rts
ub_get:
        lda $FFFF,y
        rts
ub_src = ub_get + 1

        .enc "thin"
str_ok: .text "Ok"
        .enc "none"

;---------------------------------------------------------------------------------------
; State
;---------------------------------------------------------------------------------------

; Caller-set geometry (any cell coordinate up to VIEW_COLS x VIEW_ROWS).
popup_l:                .byte 0
popup_t:                .byte 0
popup_w:                .byte 0
popup_h:                .byte 0

; Derived by overlay_open from the geometry. Used by overlay_draw_ok and
; overlay_handle_click + the save/load overlays' own mouse loops.
popup_ok_col:           .byte 0
popup_ok_row:           .byte 0
popup_ok_x_pixel:       .byte 0
popup_ok_x_pixel_end:   .byte 0
popup_ok_y_pixel:       .byte 0
popup_ok_y_pixel_end:   .byte 0

; Existing state.
overlay_active:                 .byte 0
overlay_title_ptr:              .word 0
overlay_title_len:              .byte 0
overlay_row_idx:                .byte 0
overlay_col_idx:                .byte 0

; Optional body-click hook. When non-zero, overlay_handle_click jmp's through
; it for any click NOT on the OK rect, so the popup body can run its own
; click handler (rows, buttons, etc.). overlay_close clears the hook so it
; doesn't fire across popup boundaries. Hook should rts (not jmp); it may
; redraw whatever popup state changed.
popup_body_click_hook:          .word 0
popup_ok_click_hook:            .word 0

; overlay_draw_panel scratch.
odp_char_lo:                    .byte 0
odp_char_hi:                    .byte 0
odp_pw:                         .byte 0   ; popup_w * 2
ub_w:                           .byte 0   ; ui_bar scratch
ub_x:                           .byte 0
ub_y:                           .byte 0
ub_len:                         .byte 0
ub_pad:                         .byte 0
ub_i:                           .byte 0
ub_ch:                          .byte 0
ub_ink:                         .byte 0
odp_max_row:                    .byte 0   ; popup_h - 1, cached for the inner loop
odp_max_col:                    .byte 0   ; popup_w - 1, cached for the inner loop
