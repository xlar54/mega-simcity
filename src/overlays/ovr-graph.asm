;=======================================================================================
; History graphs overlay (PRG, compiles to $A000).
;
; Opened from the evaluation window's GRAPHS row (ovr-eval sets ui_request;
; lowram sim_tick_hook streams us in after the evaluation popup closed).
; Copies the history rings out of ovr-sim2's Attic slot (SIM2_HIST_ADDR, see
; ovr-sim2.asm), then draws up to HIST_LEN months (2 px per month, oldest on
; the left) of six series into GRAPH_COLS x GRAPH_ROWS FCM chars:
;   RES / COM / IND   residential population, commercial and industrial
;                     development (/16)
;   CRIME / POLL      city-wide average crime and pollution
;   CASH              funds / 16
; Each series is scaled to its own maximum so its shape is readable. Clicking
; a legend entry hides / shows that series.
;=======================================================================================

        .cpu "45gs02"
        .include "../../target/mega-simcity.lbl"

        * = OVR_WINDOW_ADDR

GR_W                    = 34
GR_H                    = 19
GR_L                    = 5         ; inside the map view (as ovr-eval)
GR_T                    = 3
GR_COL                  = 3         ; popup-local position of the plot
GR_ROW                  = 2
GR_PW                   = GRAPH_COLS * 8
GR_PH                   = GRAPH_ROWS * 8
GR_YMAX                 = GR_PH - 2 ; top pixel row used by the curves
LEG_ROW                 = GR_ROW + GRAPH_ROWS + 1
LEG_COL0                = 3
LEG_STEP                = 10
GR_PTR                  = $FC       ; PTR: 32-bit char-RAM pointer (scratch)
GR_PHYS                 = DBL_CHAR_ADDR + GRAPH_CHAR_BASE * 128     ; plot chars, 640 doubled layout

C_BG                    = $00
C_GRID                  = $0B
C_AXIS                  = $0C

        .include "../shared/thin_enc.asm"
        .enc "thin"

graph_main:
        lda #GR_W
        sta popup_w
        lda #GR_H
        sta popup_h
        lda #GR_L
        sta popup_l
        lda #GR_T
        sta popup_t
        lda #<gr_body_click
        sta popup_body_click_hook
        lda #>gr_body_click
        sta popup_body_click_hook+1
        lda #<gr_ok
        sta popup_ok_click_hook
        lda #>gr_ok
        sta popup_ok_click_hook+1
        lda #<str_title
        ldx #>str_title
        ldy #STR_TITLE_LEN
        jsr overlay_open
        ; history out of ovr-sim2's slot
        lda #$00
        sta $D707
        .byte $80, ATTIC_OVR_SIM2_MB
        .byte $81, $00
        .byte $00
        .byte $00
        .word HIST_BYTES
        .word ATTIC_OVR_SIM2_ADDR + SIM2_HIST_ADDR - OVR_WINDOW_ADDR
        .byte $00
        .word gr_hist
        .byte $00
        .byte $00
        .word $0000
        jsr gr_place_chars
        jsr gr_legend
        jmp gr_draw

gr_ok:
        jsr audio_click
        jmp overlay_close

;---------------------------------------------------------------------------------------
; Screen: plot chars + legend
;---------------------------------------------------------------------------------------
gr_place_chars:
        lda #<GRAPH_CHAR_BASE
        sta gc_id
        lda #>GRAPH_CHAR_BASE
        sta gc_id+1
        lda #0
        sta gc_r
_gpc_row:
        lda #0
        sta gc_c
_gpc_col:
        lda gc_id+1
        sta snc_char_hi
        lda popup_l
        clc
        adc #GR_COL
        adc gc_c
        tax
        lda popup_t
        clc
        adc #GR_ROW
        adc gc_r
        tay
        lda gc_id
        jsr set_fcm_char16
        inc gc_id
        bne +
        inc gc_id+1
+       inc gc_c
        lda gc_c
        cmp #GRAPH_COLS
        bne _gpc_col
        inc gc_r
        lda gc_r
        cmp #GRAPH_ROWS
        bne _gpc_row
        rts

; Swatches (solid when shown, hollow when hidden) + labels.
gr_legend:
        ldx #0
_gl_ent:
        stx gc_s
        ; swatch bitmap
        jsr gr_swatch
        ; swatch char on screen
        ldx gc_s
        jsr gr_leg_pos              ; X = col, Y = row
        lda #>GRAPH_SWATCH_BASE
        sta snc_char_hi
        lda gc_s
        clc
        adc #<GRAPH_SWATCH_BASE
        jsr set_fcm_char16
        ; label
        ldx gc_s
        lda leg_lo,x
        sta PTR2
        lda leg_hi,x
        sta PTR2+1
        ldy #0
-       sty gc_k
        ldx gc_s
        jsr gr_leg_pos              ; X = logical col of the swatch, Y = row
        txa
        asl                         ; thin label: physical col = X * 2 + 3 + k
        clc
        adc #3
        adc gc_k
        tax
        phy
        ldy gc_k
        lda (PTR2),y
        ply
        cmp #0
        beq +
        jsr text_put
        ldy gc_k
        iny
        bra -
+       ldx gc_s
        inx
        cpx #HIST_SERIES
        bne _gl_ent
        rts

; X = series -> X = screen col of its swatch, Y = screen row.
gr_leg_pos:
        lda leg_col,x
        clc
        adc popup_l
        pha
        lda #LEG_ROW
        cpx #3
        bcc +
        inc a
+       clc
        adc popup_t
        tay
        plx
        rts

; Stamp swatch char gc_s: series colour, hollow (border only) when hidden.
gr_swatch:
        lda gc_s
        clc
        adc #<GRAPH_SWATCH_BASE
        sta gc_id
        lda #>GRAPH_SWATCH_BASE
        adc #0
        sta gc_id+1
        jsr gr_char_ptr
        ldx gc_s
        lda gr_bit,x
        and gr_hidden
        sta gc_tmp
        ldz #0
-       tza
        and #7
        beq _gsw_edge               ; x = 0
        cmp #7
        beq _gsw_edge
        tza
        cmp #8
        bcc _gsw_edge               ; y = 0
        cmp #56
        bcs _gsw_edge
        lda gc_tmp
        bne _gsw_bg                 ; hidden: hollow
_gsw_edge:
        ldx gc_s
        lda ser_col,x
        bra +
_gsw_bg:
        lda #C_BG
+       sta gc_pix                  ; 640 layout: byte z -> two doubled bytes
        stz gc_z                    ; (STZ stores the Z register: intended)
        tza
        jsr fcm_dbl_off
        taz
        lda gc_pix
        sta [GR_PTR],z
        inz
        sta [GR_PTR],z
        ldz gc_z
        inz
        cpz #64
        bne -
        rts

; gc_id = char number -> GR_PTR (= PTR) = its doubled bitmap (640 layout).
gr_char_ptr:
        lda gc_id
        ldx gc_id+1
        jmp fcm_char_addr

;---------------------------------------------------------------------------------------
; Plot
;---------------------------------------------------------------------------------------
gr_draw:
        ; clear the plot chars
        lda #$00
        sta $D707
        .byte $81, $00
        .byte $00
        .byte $03                   ; fill
        .word GRAPH_COLS * GRAPH_ROWS * 128
        .byte C_BG, $00
        .byte $00
        .word <>GR_PHYS
        .byte `GR_PHYS
        .byte $00
        .word $0000
        ; grid
        lda #C_GRID
        sta gp_col
        ldy #0
-       lda grid_y,y
        sta gp_y
        sty gc_k
        lda #0
        sta gp_x
-       jsr gr_plot
        inc gp_x
        lda gp_x
        cmp #GR_PW
        bne -
        ldy gc_k
        iny
        cpy #4
        bne --
        lda hist_count
        cmp #2
        bcs +
        jmp gr_no_data
+       ; oldest sample index = (head - count) mod HIST_LEN
        lda hist_head
        sec
        sbc hist_count
        bcs +
        adc #HIST_LEN
+       sta gc_start
        ldx #HIST_SERIES - 1        ; last to first, so RES ends up on top
_gd_ser:
        stx gc_s
        lda gr_bit,x
        and gr_hidden
        bne _gd_next_ser
        lda ser_col,x
        sta gp_col
        jsr gr_scale
        jsr gr_curve
_gd_next_ser:
        ldx gc_s
        dex
        bpl _gd_ser
        rts

; GR_SRC -> series gc_s; gc_max = its maximum; gc_f (24-bit) = GR_YMAX*65536/max.
gr_scale:
        ldx gc_s
        lda ser_lo,x
        sta _gs_lo+1
        sta gcl_ld1+1
        sta gcl_ld2+1
        clc
        adc #1
        sta _gs_hi+1
        lda ser_hi,x
        sta _gs_lo+2
        sta gcl_ld1+2
        sta gcl_ld2+2
        adc #0
        sta _gs_hi+2
        lda #1                      ; max starts at 1 (no divide by zero)
        sta gc_max
        lda #0
        sta gc_max+1
        ldx #0
_gs_loop:
_gs_hi:
        lda $FFFF,x
        cmp gc_max+1
        bcc _gs_next
        bne _gs_take
_gs_lo:
        lda $FFFF,x
        cmp gc_max
        bcc _gs_next
_gs_take:
        lda _gs_hi+1                ; re-read both bytes
        sta _gs_t1+1
        lda _gs_hi+2
        sta _gs_t1+2
        lda _gs_lo+1
        sta _gs_t0+1
        lda _gs_lo+2
        sta _gs_t0+2
_gs_t0:
        lda $FFFF,x
        sta gc_max
_gs_t1:
        lda $FFFF,x
        sta gc_max+1
_gs_next:
        inx
        inx
        cpx #HIST_LEN * 2
        bne _gs_loop
        ; quotient = (GR_YMAX << 16) / max   (24 / 16 restoring division)
        lda #0
        sta gc_f
        sta gc_f+1
        lda #GR_YMAX
        sta gc_f+2
        lda #0
        sta gc_r16
        sta gc_r16+1
        sta gc_r16+2
        ldx #24
-       asl gc_f
        rol gc_f+1
        rol gc_f+2
        rol gc_r16
        rol gc_r16+1
        rol gc_r16+2
        lda gc_r16
        sec
        sbc gc_max
        tay
        lda gc_r16+1
        sbc gc_max+1
        sta gc_tmp
        lda gc_r16+2
        sbc #0
        bcc +
        sta gc_r16+2
        lda gc_tmp
        sta gc_r16+1
        sty gc_r16
        inc gc_f
+       dex
        bne -
        rts
; Draw series gc_s with gp_col, scale gc_f, ring start gc_start.
gr_curve:
        lda #0
        sta gc_i
        lda #$FF
        sta gc_prev
_gcv_loop:
        ; sample index (gc_start + i) mod HIST_LEN, byte offset * 2
        lda gc_start
        clc
        adc gc_i
        cmp #HIST_LEN
        bcc +
        sbc #HIST_LEN
+       asl
        tax
gcl_ld1 = *
        lda $FFFF,x
        sta MULTINA
        inx
gcl_ld2 = *
        lda $FFFF,x
        sta MULTINA+1
        lda #0
        sta MULTINA+2
        sta MULTINA+3
        lda gc_f
        sta MULTINB
        lda gc_f+1
        sta MULTINB+1
        lda gc_f+2
        sta MULTINB+2
        lda #0
        sta MULTINB+3
        lda MULTOUT+2               ; (val * f) >> 16 = 0 .. GR_YMAX
        sta gc_tmp
        lda #GR_PH - 1
        sec
        sbc gc_tmp
        sta gc_y                    ; screen y (0 = top)
        ; x = 2 * i
        lda gc_i
        asl
        sta gp_x
        ; vertical joint from the previous sample, then this sample's 2 px
        lda gc_prev
        cmp #$FF
        beq _gcv_point
        sta gp_y
-       jsr gr_plot
        lda gp_y
        cmp gc_y
        beq _gcv_point
        bcc +
        dec gp_y
        bra -
+       inc gp_y
        bra -
_gcv_point:
        lda gc_y
        sta gp_y
        sta gc_prev
        jsr gr_plot
        inc gp_x
        jsr gr_plot
        inc gc_i
        lda gc_i
        cmp hist_count
        bne _gcv_loop
        rts

; Plot gp_col at (gp_x, gp_y) in the plot chars.
gr_plot:
        lda gp_y
        lsr
        lsr
        lsr
        tax
        lda gp_x
        and #$F8                    ; (x / 8) * 128 = (x & $F8) * 16
        sta GR_PTR
        lda #0
        sta GR_PTR+1
        asl GR_PTR
        rol GR_PTR+1
        asl GR_PTR
        rol GR_PTR+1
        asl GR_PTR
        rol GR_PTR+1
        asl GR_PTR
        rol GR_PTR+1
        lda gp_x
        and #4
        asl
        asl
        asl
        asl
        sta gc_tmp                  ; right half: +64
        lda gp_y
        and #7
        asl
        asl
        asl
        ora gc_tmp
        sta gc_tmp
        lda gp_x
        and #3
        asl
        ora gc_tmp
        ora GR_PTR                  ; (low byte of (x&$F8)*16 is $00 or $80)
        clc
        adc row_lo,x
        sta GR_PTR
        lda GR_PTR+1
        adc row_hi,x
        sta GR_PTR+1
        lda #`GR_PHYS
        sta GR_PTR+2
        lda #0
        sta GR_PTR+3
        ldz #0
        lda gp_col
        sta [GR_PTR],z
        inz
        sta [GR_PTR],z
        rts

gr_no_data:
        ldy #0
-       lda str_nodata,y
        beq +
        phy
        pha
        lda popup_l                 ; centred thin text over the plot
        asl
        clc
        adc #(GR_COL * 2 + GRAPH_COLS - STR_NODATA_LEN / 2)
        sta gc_tmp
        tya
        clc
        adc gc_tmp
        tax
        lda popup_t
        clc
        adc #GR_ROW + GRAPH_ROWS / 2
        tay
        pla
        jsr text_put
        ply
        iny
        bra -
+       rts

;---------------------------------------------------------------------------------------
; Legend click: toggle a series.
;---------------------------------------------------------------------------------------
gr_body_click:
        lda mouse_y
        lsr
        lsr
        lsr
        sec
        sbc popup_t
        sec
        sbc #LEG_ROW
        bcc _gbc_done
        cmp #2
        bcs _gbc_done
        sta gc_tmp                  ; 0 = first legend row, 1 = second
        lda mouse_x+1               ; 16-bit x / 8
        lsr
        lda mouse_x
        ror
        lsr
        lsr
        sec
        sbc popup_l
        sec
        sbc #LEG_COL0
        bcc _gbc_done
        ldx #0
-       cmp #LEG_STEP
        bcc +
        sbc #LEG_STEP
        inx
        bra -
+       cpx #3
        bcs _gbc_done
        lda gc_tmp
        beq +
        inx
        inx
        inx
+       lda gr_bit,x
        eor gr_hidden
        sta gr_hidden
        jsr audio_click
        jsr gr_legend
        jmp gr_draw
_gbc_done:
        rts

;---------------------------------------------------------------------------------------
; Data
;---------------------------------------------------------------------------------------

str_title:      .text "History"
STR_TITLE_LEN = * - str_title
str_nodata:     .text "Collecting data..."
STR_NODATA_LEN = * - str_nodata
                .byte 0
leg_res:        .text "Residential", 0
leg_com:        .text "Commercial", 0
leg_ind:        .text "Industrial", 0
leg_crime:      .text "Crime", 0
leg_poll:       .text "Pollution", 0
leg_cash:       .text "Cash", 0
        .cerror 3 + len("Residential") > LEG_STEP * 2, "graph legend label overlaps the next swatch"
leg_lo:         .byte <leg_res, <leg_com, <leg_ind, <leg_crime, <leg_poll, <leg_cash
leg_hi:         .byte >leg_res, >leg_com, >leg_ind, >leg_crime, >leg_poll, >leg_cash
leg_col:        .byte LEG_COL0, LEG_COL0 + LEG_STEP, LEG_COL0 + 2 * LEG_STEP
                .byte LEG_COL0, LEG_COL0 + LEG_STEP, LEG_COL0 + 2 * LEG_STEP
ser_col:        .byte $07, $0E, $06, $0D, $09, $0F     ; green, cyan, yellow, red, orange, white
gr_bit:         .byte $01, $02, $04, $08, $10, $20
grid_y:         .byte 1, (GR_PH - 1) / 3, (GR_PH - 1) * 2 / 3, GR_PH - 1
row_lo:
        .for _r = 0, _r < GRAPH_ROWS, _r += 1
        .byte <(GR_PHYS + _r * GRAPH_COLS * 128)
        .next
row_hi:
        .for _r = 0, _r < GRAPH_ROWS, _r += 1
        .byte >(GR_PHYS + _r * GRAPH_COLS * 128)
        .next
        .cerror (GR_PHYS >> 16) != ((GR_PHYS + GRAPH_COLS * GRAPH_ROWS * 128 - 1) >> 16), "graph plot chars must sit in one 64 KB bank"
ser_lo:
        .for _s = 0, _s < HIST_SERIES, _s += 1
        .byte <(hist_data + _s * HIST_LEN * 2)
        .next
ser_hi:
        .for _s = 0, _s < HIST_SERIES, _s += 1
        .byte >(hist_data + _s * HIST_LEN * 2)
        .next

gr_hidden:      .byte 0
gc_id:          .word 0
gc_r:           .byte 0
gc_c:           .byte 0
gc_s:           .byte 0
gc_k:           .byte 0
gc_i:           .byte 0
gc_tmp:         .byte 0
gc_pix:         .byte 0
gc_z:           .byte 0
gc_start:       .byte 0
gc_prev:        .byte 0
gc_y:           .byte 0
gc_max:         .word 0
gc_f:           .byte 0, 0, 0
gc_r16:         .byte 0, 0, 0
gp_x:           .byte 0
gp_y:           .byte 0
gp_col:         .byte 0

gr_hist:
hist_count:     .byte 0
hist_head:      .byte 0
hist_data:      .fill HIST_LEN * HIST_SERIES * 2, 0

        .cerror * > OVR_WINDOW_ADDR + OVR_WINDOW_SIZE, "ovr-graph overflows the overlay window"
