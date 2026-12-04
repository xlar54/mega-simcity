;=======================================================================================
; Scenario overlay (PRG, compiles to $A000). Two popups:
;
;   PICKER  (NEW CITY -> SCENARIO...; scn_result = 0): one row per scenario
;           with its time limit and goal. Clicking a row sets scn_pending,
;           puts the scenario's file name in current_city_filename and asks
;           for a disk auto-load (ui_request = UI_REQ_DISKLOAD): ovr-disk
;           loads the city without its menu, then ovr-sim2's fixup pass starts
;           the clock on the disaster and the deadline (scn_tab in ovr-sim2).
;           OK closes without changing anything.
;   RESULT  (ovr-sim2 at the deadline; scn_result = 1 won / 2 lost): the
;           scenario line, the measured value and a verdict. OK closes; the
;           city carries on in free play.
;
; The scenario cities are ordinary save files (format 1) (SEQ "scn-*" on the disk,
; built from src/assets/scenarios/ by build.sh / build.bat).
;=======================================================================================

        .cpu "45gs02"
        .include "../../target/mega-simcity.lbl"

        * = OVR_WINDOW_ADDR

SC_W                    = 26
SC_H                    = 19
SC_L                    = (VIEW_COLS - SC_W) / 2
SC_T                    = (VIEW_ROWS - SC_H) / 2
SC_ROW0                 = 3         ; popup-local row of scenario 1 (then +2 ...)
SC_X                    = 4         ; popup-local physical column (thin text)
SC_VALUE_X              = 13
SC_LEGEND_ROW           = 15
SC_COL_LIMIT            = 10        ; scenario line: name | limit | goal columns
SC_COL_GOAL             = 20

RS_W                    = 26
RS_H                    = 12
RS_L                    = (VIEW_COLS - RS_W) / 2
RS_T                    = (VIEW_ROWS - RS_H) / 2

        .include "../shared/thin_enc.asm"
        .enc "thin"

scen_main:
        lda #<sc_close
        sta popup_ok_click_hook
        lda #>sc_close
        sta popup_ok_click_hook+1
        lda scn_result
        beq sc_picker
        jmp sc_result

;---------------------------------------------------------------------------------------
; Picker
;---------------------------------------------------------------------------------------
sc_picker:
        lda #SC_W
        sta popup_w
        lda #SC_H
        sta popup_h
        lda #SC_L
        sta popup_l
        lda #SC_T
        sta popup_t
        lda #<sc_body_click
        sta popup_body_click_hook
        lda #>sc_body_click
        sta popup_body_click_hook+1
        lda #<str_title
        ldx #>str_title
        ldy #STR_TITLE_LEN
        jsr overlay_open
        lda #1                      ; scenario lines: name navy, limit grey, goal black
        sta sp_cols
        ldx #0
-       stx sc_i
        txa
        asl
        clc
        adc #SC_ROW0
        tay
        lda sc_line_lo,x
        pha
        lda sc_line_hi,x
        tax
        pla
        jsr sc_print
        ldx sc_i
        inx
        cpx #SCN_COUNT
        bne -
        lda #0
        sta sp_cols
        lda #ST_PANEL_GREY
        sta text_style
        ldy #SC_LEGEND_ROW
        lda #<str_legend
        ldx #>str_legend
        jsr sc_print
        lda #ST_PANEL
        sta text_style
        rts

; Rows SC_ROW0, +2, ... -> scenario 1..SCN_COUNT
sc_body_click:
        lda mouse_y
        lsr
        lsr
        lsr
        sec
        sbc popup_t
        sec
        sbc #SC_ROW0
        bcc _sbc_done
        lsr
        bcs _sbc_done               ; the blank rows between the choices
        cmp #SCN_COUNT
        bcs _sbc_done
        tax
        inx
        stx scn_pending
        dex
        lda sc_file_lo,x
        sta PTR2
        lda sc_file_hi,x
        sta PTR2+1
        ldy #0
-       lda (PTR2),y
        beq +
        sta current_city_filename,y
        iny
        bra -
+       sty current_city_filename_len
        lda #UI_REQ_DISKLOAD
        sta ui_request
        jsr audio_click
        jmp overlay_close
_sbc_done:
        rts

sc_close:
        lda #0
        sta scn_result
        jsr audio_click
        jmp overlay_close

;---------------------------------------------------------------------------------------
; Result (WIN / LOSE)
;---------------------------------------------------------------------------------------
sc_result:
        lda #RS_W
        sta popup_w
        lda #RS_H
        sta popup_h
        lda #RS_L
        sta popup_l
        lda #RS_T
        sta popup_t
        lda #0
        sta popup_body_click_hook
        sta popup_body_click_hook+1
        lda scn_result
        cmp #1
        bne +
        lda #<str_won
        ldx #>str_won
        ldy #STR_WON_LEN
        bra ++
+       lda #<str_lost
        ldx #>str_lost
        ldy #STR_LOST_LEN
+       jsr overlay_open
        ldx scn_last                ; the scenario's line
        dex
        cpx #SCN_COUNT
        bcs +
        lda #1
        sta sp_cols
        lda sc_line_lo,x
        pha
        lda sc_line_hi,x
        tax
        pla
        ldy #3
        jsr sc_print
+       lda #0
        sta sp_cols
        lda #ST_PANEL_NAVY          ; "Result:" + the measured value
        sta text_style
        ldy #5
        lda #<str_result
        ldx #>str_result
        jsr sc_print
        lda #ST_PANEL
        sta text_style
        jsr sc_value_digits
        ldy #5
        lda #<sc_digits
        ldx #>sc_digits
        jsr sc_print_at12
        lda scn_result
        cmp #1
        bne +
        lda #ST_PANEL_GREEN
        sta text_style
        lda #<str_win_msg
        ldx #>str_win_msg
        bra ++
+       lda #ST_PANEL_RED
        sta text_style
        lda #<str_lose_msg
        ldx #>str_lose_msg
+       ldy #7
        jsr sc_print
        lda #ST_PANEL
        sta text_style
        rts

; scn_value -> sc_digits (no leading zeros, 0-terminated)
sc_value_digits:
        lda scn_value
        sta sp_w
        lda scn_value+1
        sta sp_w+1
        ldy #0                      ; output index
        ldx #0                      ; power index
_svd_pow:
        lda #0
        sta sc_k
_svd_sub:
        sec
        lda sp_w
        sbc sc_pow_lo,x
        pha
        lda sp_w+1
        sbc sc_pow_hi,x
        bcc +
        sta sp_w+1
        pla
        sta sp_w
        inc sc_k
        bra _svd_sub
+       pla
        lda sc_k
        bne +
        cpy #0
        bne +
        cpx #4                      ; always print the units digit
        bne _svd_next
+       ora #$B0                    ; thin '0'
        sta sc_digits,y
        iny
_svd_next:
        inx
        cpx #5
        bne _svd_pow
        lda #0
        sta sc_digits,y
        rts
sc_pow_lo:      .byte <10000, <1000, <100, <10, <1
sc_pow_hi:      .byte >10000, >1000, >100, >10, >1

; A/X = 0-terminated thin text, Y = popup-local row; printed from SC_X.
sc_print:
        sta PTR2
        stx PTR2+1
        lda #SC_X
        bra sc_print_col
; same, from the value column
sc_print_at12:
        sta PTR2
        stx PTR2+1
        lda #SC_VALUE_X
sc_print_col:
        sta sp_col                  ; physical column = popup_l * 2 + local
        lda popup_l
        asl
        clc
        adc sp_col
        sta sp_col
        tya
        clc
        adc popup_t
        sta sp_row
        ldy #0
-       sty sc_k
        tya
        clc
        adc sp_col
        tax
        lda sp_cols                 ; column inks for a scenario line
        beq _sp_put
        ldx #ST_PANEL_NAVY
        cpy #SC_COL_LIMIT
        bcc +
        ldx #ST_PANEL_GREY
        cpy #SC_COL_GOAL
        bcc +
        ldx #ST_PANEL
+       stx text_style
        tya
        clc
        adc sp_col
        tax
_sp_put:
        lda (PTR2),y
        beq +
        ldy sp_row
        jsr text_put
        ldy sc_k
        iny
        bra -
+       lda #ST_PANEL
        sta text_style
        rts

;---------------------------------------------------------------------------------------
; Text and file names (keep the numbers in step with SCN*_ in lowram.asm)
;---------------------------------------------------------------------------------------
str_title:      .text "Scenarios"
STR_TITLE_LEN = * - str_title
str_won:        .text "Scenario Won"
STR_WON_LEN = * - str_won
str_lost:       .text "Scenario Lost"
STR_LOST_LEN = * - str_lost
str_legend:     .text "Jams: percent of busy roads that are full", 0
str_result:     .text "Result:", 0
str_win_msg:    .text "Well done, Mayor.", 0
str_lose_msg:   .text "The city voted you out.", 0

sc_line1:       .text format("Fire      %d years   Grow to %d,%03d people", SCN1_LIMIT / 12, SCN1_TARGET / 1000, SCN1_TARGET % 1000), 0
sc_line2:       .text format("Flood     %d years   Grow to %d,%03d people", SCN2_LIMIT / 12, SCN2_TARGET / 1000, SCN2_TARGET % 1000), 0
sc_line3:       .text format("Meltdown  %d years   Grow to %d,%03d people", SCN3_LIMIT / 12, SCN3_TARGET / 1000, SCN3_TARGET % 1000), 0
sc_line4:       .text format("Monster   %d years   Grow to %d,%03d people", SCN4_LIMIT / 12, SCN4_TARGET / 1000, SCN4_TARGET % 1000), 0
sc_line5:       .text format("Crime     %d years   Crime under %d", SCN5_LIMIT / 12, SCN5_TARGET + 1), 0
sc_line6:       .text format("Traffic   %d years   Jams under %d%%", SCN6_LIMIT / 12, SCN6_TARGET + 1), 0
        .cerror SC_X + len("Monster   2 years   Grow to 24,000 people") > (SC_W - 1) * 2, "scenario line too wide"
sc_line_lo:     .byte <sc_line1, <sc_line2, <sc_line3, <sc_line4, <sc_line5, <sc_line6
sc_line_hi:     .byte >sc_line1, >sc_line2, >sc_line3, >sc_line4, >sc_line5, >sc_line6

        .enc "none"
sc_file1:       .text "scn-fire", 0
sc_file2:       .text "scn-flood", 0
sc_file3:       .text "scn-melt", 0
sc_file4:       .text "scn-monster", 0
sc_file5:       .text "scn-crime", 0
sc_file6:       .text "scn-traffic", 0
sc_file_lo:     .byte <sc_file1, <sc_file2, <sc_file3, <sc_file4, <sc_file5, <sc_file6
sc_file_hi:     .byte >sc_file1, >sc_file2, >sc_file3, >sc_file4, >sc_file5, >sc_file6

sc_i:           .byte 0
sc_k:           .byte 0
sp_col:         .byte 0
sp_row:         .byte 0
sp_cols:        .byte 0           ; 1: sc_print inks by SC_COL_* column
sp_w:           .word 0
sc_digits:      .fill 6, 0

        .cerror * > OVR_WINDOW_ADDR + OVR_WINDOW_SIZE, "ovr-scenario overflows the overlay window"
