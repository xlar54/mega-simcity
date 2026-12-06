;=======================================================================================
; Start New City overlay (PRG, compiles to $A000).
;
; Opened from the disk menu's NEW CITY row (ovr-disk sets ui_request; the
; lowram sim_tick_hook streams us in once the disk popup has closed). Three
; difficulty rows; clicking one throws the current city away and builds a new
; one: fresh terrain (world_gen with a new seed), empty registries, default
; taxes and funding, the clock back to the start, and starting funds by
; difficulty. A fourth row, SCENARIO..., opens the scenario picker
; (ovr-scenario) instead. OK closes the window without changing anything.
;
; After a difficulty is picked a second popup asks the mayor's name (a text
; field: letters, digits, space, - . '; Enter or OK accepts). The name goes to
; mayor_name (news.asm) and the welcome message becomes "Hello, Mayor <name>!".
; The hourglass pointer shows while the terrain is generated.
;
; Difficulty (game_difficulty, saved in the save header):
;   EASY    $40000, demand reacts as if taxes were 2 points lower, fewer
;           random disasters
;   MEDIUM  $20000 (the boot city), neutral
;   HARD    $10000, demand reacts as if taxes were 2 points higher, more
;           random disasters
;=======================================================================================

        .cpu "45gs02"
        .include "../../target/mega-simcity.lbl"

        * = OVR_WINDOW_ADDR
        jmp newcity_main            ; ovl_open enters here
        .cerror * != WORLDGEN_VECTOR, "city.asm's WORLDGEN_VECTOR must point at the next jmp"
        jmp world_gen_run           ; city_init's terrain step (city.asm city_seed_terrain)

NC_W                    = 16
NC_H                    = 15
NC_L                    = (VIEW_COLS - NC_W) / 2
NC_T                    = (VIEW_ROWS - NC_H) / 2
NC_ROW0                 = 3         ; popup-local row of EASY (then +2, +4; +6 SCENARIO)
NC_BTN_COL              = 2         ; the choice buttons: popup-local logical column,
NC_BTN_W                = 12        ; width in logical cells (2 rows tall)
NN_W                    = 20        ; the name popup
NN_H                    = 14
NN_L                    = (VIEW_COLS - NN_W) / 2
NN_T                    = (VIEW_ROWS - NN_H) / 2
NN_MSG_ROW              = 3         ; popup-local row of the question
NN_FIELD_ROW            = 5         ; ... and of the name field
NN_CITY_MSG_ROW         = 7         ; the city's name: question, field
NN_CITY_ROW             = 9
NN_MAX                  = MAYOR_NAME_MAX    ; both fields
NN_FIELD_COL            = (NN_W * 2 - (NN_MAX + 2)) / 2  ; physical, popup-local
        .cerror CITY_FILENAME_MAX != NN_MAX, "the city field is the save filename"

        .include "../shared/thin_enc.asm"
        .enc "thin"

newcity_main:
        lda #NC_W
        sta popup_w
        lda #NC_H
        sta popup_h
        lda #NC_L
        sta popup_l
        lda #NC_T
        sta popup_t
        lda #<nc_body_click
        sta popup_body_click_hook
        lda #>nc_body_click
        sta popup_body_click_hook+1
        lda #<nc_cancel
        sta popup_ok_click_hook
        lda #>nc_cancel
        sta popup_ok_click_hook+1
        lda #<str_title
        ldx #>str_title
        ldy #STR_TITLE_LEN
        jsr overlay_open
        ldx #0                      ; four navy choice buttons
-       stx nc_i
        lda nc_text_lo,x
        sta ub_src
        lda nc_text_hi,x
        sta ub_src+1
        lda nc_text_len,x
        sta ub_len
        lda nc_text_ink,x
        sta ub_ink
        txa
        asl
        clc
        adc #NC_ROW0
        adc popup_t
        tay
        lda popup_l
        clc
        adc #NC_BTN_COL
        asl
        tax
        lda #NC_BTN_W * 2
        jsr ui_bar
        ldx nc_i
        inx
        cpx #4
        bne -
        rts
nc_cancel:
        jsr audio_click
        jmp overlay_close

; Rows NC_ROW0, +2, +4 -> difficulty 0..2.
nc_body_click:
        lda mouse_y
        lsr
        lsr
        lsr
        sec
        sbc popup_t
        sec
        sbc #NC_ROW0
        bcc _nbc_done
        lsr                         ; button = (row - NC_ROW0) / 2
        sta nc_i
        lda mouse_x+1
        bne _nbc_done
        lda mouse_x
        lsr
        lsr
        lsr
        sec
        sbc popup_l
        sec
        sbc #NC_BTN_COL
        cmp #NC_BTN_W
        bcs _nbc_done
        lda nc_i
        cmp #3
        beq _nbc_scen
        bcs _nbc_done
        sta game_difficulty
        jsr audio_click
        jsr overlay_close
        jsr nc_ask_name
        jmp newcity_build
_nbc_done:
        rts
_nbc_scen:
        lda #UI_REQ_SCEN            ; lowram sim_tick_hook opens the picker
        sta ui_request
        jsr audio_click
        jmp overlay_close

; The name popup: the mayor's name and the city's, its own modal loop (like
; ovr-disk's). Field 0 = mayor (letters, digits, space, - . '; a word's first
; letter upper case), field 1 = city (the save filename's rules: A-Z, 0-9, -).
; Return / Tab or a click picks the field; Return on the city field or OK ends.
nc_ask_name:
        jsr render_frame            ; repaint the map where the choice popup was
        lda #NN_W
        sta popup_w
        lda #NN_H
        sta popup_h
        lda #NN_L
        sta popup_l
        lda #NN_T
        sta popup_t
        lda #<str_title
        ldx #>str_title
        ldy #STR_TITLE_LEN
        jsr overlay_open
        ldx #0                      ; the two questions, centred
-       stx nc_i
        lda str_ask,x
        pha
        txa
        clc
        adc #NN_L * 2 + (NN_W * 2 - STR_ASK_LEN) / 2
        tax
        ldy #NN_T + NN_MSG_ROW
        pla
        jsr text_put
        ldx nc_i
        inx
        cpx #STR_ASK_LEN
        bne -
        ldx #0
-       stx nc_i
        lda str_ask_city,x
        pha
        txa
        clc
        adc #NN_L * 2 + (NN_W * 2 - STR_ASK_CITY_LEN) / 2
        tax
        ldy #NN_T + NN_CITY_MSG_ROW
        pla
        jsr text_put
        ldx nc_i
        inx
        cpx #STR_ASK_CITY_LEN
        bne -
        ldx mayor_name_len          ; field 0 starts with the last name
        stx nn_len
        dex
        bmi +
-       lda mayor_name,x
        sta nn_buf,x
        dex
        bpl -
+       lda #0
        sta nn_len+1                ; a new city: no name yet
        sta nn_f
        sta MEGA_KEYQUEUE
        jsr nn_draw_fields
_nn_loop:
        jsr wait_frame
        jsr mouse_poll
        jsr mouse_position_pointer_sprite
        lda MEGA_KEYQUEUE
        beq _nn_mouse
        ldx #0
        stx MEGA_KEYQUEUE
        cmp #$09                    ; Tab: the other field
        beq _nn_tab
        cmp #$0D                    ; Return: the city field next, then done
        bne +
        lda nn_f
        bne _nn_done
_nn_tab:
        lda nn_f
        eor #1
_nn_focus:
        sta nn_f
        jsr nn_draw_fields
        bra _nn_loop
+       cmp #$14                    ; DEL
        beq _nn_bs
        cmp #$08                    ; BS
        beq _nn_bs
        jsr nn_to_thin              ; C set: not allowed in this field
        bcs _nn_mouse
        ldx nn_f
        ldy nn_len,x
        cpy #NN_MAX
        bcs _nn_mouse
        pha
        tya
        clc
        adc nn_base,x
        tay
        pla
        sta nn_buf,y                ; base + old length
        inc nn_len,x
        bra _nn_redraw
_nn_bs:
        ldx nn_f
        lda nn_len,x
        beq _nn_mouse
        dec nn_len,x
_nn_redraw:
        jsr nn_draw_fields
_nn_mouse:
        lda mouse_left_click
        beq _nn_loop
        lda mouse_x+1
        bne _nn_loop
        lda mouse_y                 ; a field's row: focus it
        lsr
        lsr
        lsr
        sec
        sbc #NN_T
        cmp #NN_FIELD_ROW
        bne +
        lda #0
        bra _nn_focus
+       cmp #NN_CITY_ROW
        bne +
        lda #1
        bra _nn_focus
+       lda mouse_x
        cmp popup_ok_x_pixel
        bcc _nn_loop
        cmp popup_ok_x_pixel_end
        bcs _nn_loop
        lda mouse_y
        cmp popup_ok_y_pixel
        bcc _nn_loop
        cmp popup_ok_y_pixel_end
        bcs _nn_loop
_nn_done:
        jsr audio_click
        jsr overlay_close
        ldx nn_len                  ; field 0 -> mayor_name
        stx mayor_name_len
        dex
        bmi +
-       lda nn_buf,x
        sta mayor_name,x
        dex
        bpl -
+       ldx #0                      ; news_welcome_buf = "Hello, Mayor " + name + "!"
-       lda str_hello,x
        sta news_welcome_buf,x
        inx
        cpx #STR_HELLO_LEN
        bne -
        ldy #0
-       cpy mayor_name_len
        beq +
        lda mayor_name,y
        sta news_welcome_buf,x
        inx
        iny
        bra -
+       lda #"!"
        sta news_welcome_buf,x
        lda #0
        sta news_welcome_buf+1,x
        rts

; ASCII key in A -> thin byte in A, carry clear; carry set if the key is not
; allowed in field nn_f. Lower case +$20 ($61 -> $81), the rest | $80 (A-Z
; $C1.., digits / space / - . ' are their own screen codes).
nn_to_thin:
        ldx nn_f
        beq _ntt_mayor
        cmp #$61                    ; the city: upper case A-Z, 0-9, -
        bcc +
        cmp #$7B
        bcs _ntt_no
        and #$DF
+       cmp #$2D
        beq _ntt_yes
        bra _ntt_az09
_ntt_mayor:
        cmp #$61
        bcc _ntt_other
        cmp #$7B
        bcs _ntt_no
        ldx nn_len
        beq _ntt_cap                ; first letter of the name
        ldy nn_buf-1,x
        cpy #$A0
        beq _ntt_cap                ; first letter after a space
        clc
        adc #$20
        rts
_ntt_cap:
        and #$DF                    ; a-z -> A-Z
        bra _ntt_yes
_ntt_other:
        cmp #$20
        beq _ntt_yes
        cmp #$2D
        beq _ntt_yes
        cmp #$2E
        beq _ntt_yes
        cmp #$27
        beq _ntt_yes
_ntt_az09:
        cmp #$41
        bcc +
        cmp #$5B
        bcc _ntt_yes
        bra _ntt_no
+       cmp #$30
        bcc _ntt_no
        cmp #$3A
        bcc _ntt_yes
_ntt_no:
        sec
        rts
_ntt_yes:
        ora #$80
        clc
        rts

; Both fields: a lead-in blank, the text, the caret (a dark underline, the
; focused field only), blanks.
nn_draw_fields:
        lda #ST_PAPER
        sta text_style
        ldx #1
_ndf_field:
        stx nn_df
        lda nn_row,x
        sta nn_dr
        ldy #$FF
_ndf_loop:
        sty nc_i
        cpy #$FF                    ; the lead-in
        beq _ndf_blank
        tya
        cmp nn_len,x
        bcc +
        bne _ndf_blank
        cpx nn_f
        bne _ndf_blank
        lda #$80 | TG_RULE1         ; the caret
        bra _ndf_put
_ndf_blank:
        lda #$A0
        bra _ndf_put
+       tya
        clc
        adc nn_base,x
        tay
        lda nn_buf,y
_ndf_put:
        pha
        lda nc_i
        clc
        adc #NN_L * 2 + NN_FIELD_COL + 1
        tax
        ldy nn_dr
        pla
        jsr text_put
        ldx nn_df
        ldy nc_i
        iny
        cpy #NN_MAX + 1
        bne _ndf_loop
        dex
        bpl _ndf_field
        lda #ST_PANEL
        sta text_style
        rts

nn_f:           .byte 0             ; the focused field
nn_len:         .byte 0, 0
nn_base:        .byte 0, NN_MAX
nn_row:         .byte NN_T + NN_FIELD_ROW, NN_T + NN_CITY_ROW
nn_buf:         .fill NN_MAX * 2
nn_df:          .byte 0
nn_dr:          .byte 0

; Throw the city away and generate a new one (same order as boot + a load).
newcity_build:
        jsr mouse_busy_on           ; the hourglass while the terrain is made
        lda #0
        sta plant_origin_count
        sta disaster_active
        sta disaster_pending
        sta disaster_selected
        sta scn_id                  ; free play
        sta scn_dis
        sta scn_pending
        jsr city_init               ; terrain, view, clock, registries, funds, taxes
        jsr landvalue_init
        jsr demand_init
        jsr news_init
        ldx nn_len+1                ; the city's name: the save filename (ASCII)
        stx current_city_filename_len   ; (city_init emptied it), shown in the
        dex                         ; top bar
        bmi +
-       lda nn_buf + NN_MAX,x
        and #$7F
        sta current_city_filename,x
        dex
        bpl -
+       jsr render_mark_ui_dirty
        ldx game_difficulty
        lda nc_funds_lo,x
        sta funds
        lda nc_funds_hi,x
        sta funds+1
        lda nc_funds_bank,x
        sta funds+2
        lda #0
        sta funds+3
        lda #SIM_RESET_SIM | SIM_RESET_SIM2
        sta sim_reset_req
        lda #0
        sta month_phase              ; drop any half-done month end
        lda #1                      ; ovr-sim2's fixup pass runs next frame (graph
        sta load_fixup              ; history cleared, side plane cleared)
        lda #1
        sta funds_dirty
        sta clock_dirty
        sta pop_display_dirty
        sta mm_pix_dirty
        jsr power_mark_dirty
        jsr power_flush_if_dirty
        jsr landvalue_recompute
        jsr demand_compute
        jsr eval_year_end
        lda #$FF                    ; no score history for a new city
        sta eval_score_last
        sta eval_score_last+1
        jsr render_mark_view_dirty
        jmp mouse_busy_off

nc_funds_lo:    .byte <40000, <20000, <10000
nc_funds_hi:    .byte >40000, >20000, >10000
nc_funds_bank:  .byte `40000, `20000, `10000

str_title:      .text "New City"
STR_TITLE_LEN = * - str_title
str_easy:       .text "Easy       $40,000"
str_medium:     .text "Medium     $20,000"
str_hard:       .text "Hard       $10,000"
str_scen:       .text "Scenarios..."
str_end:
str_ask:        .text "Welcome Mayor, what is your name?"
STR_ASK_LEN = * - str_ask
str_hello:      .text "Hello, Mayor "
STR_HELLO_LEN = * - str_hello
str_ask_city:   .text "What will you call your city?"
STR_ASK_CITY_LEN = * - str_ask_city
        .cerror STR_ASK_LEN > NN_W * 2 - 2, "name question too wide"
        .cerror len("Easy       $40,000") > NC_BTN_W * 2 - 2, "new-city label too wide"
        .cerror NC_BTN_COL + NC_BTN_W > NC_W - 1, "new-city buttons do not fit"
nc_text_lo:     .byte <str_easy, <str_medium, <str_hard, <str_scen
nc_text_hi:     .byte >str_easy, >str_medium, >str_hard, >str_scen
nc_text_len:    .byte str_medium - str_easy, str_hard - str_medium, str_scen - str_hard, str_end - str_scen
nc_text_ink:    .byte INK_WHITE, INK_WHITE, INK_WHITE, INK_GOLD
nc_i:           .byte 0

        .enc "none"
        .include "../world_gen.asm"     ; boot / New City terrain (was resident)
        .cerror * > OVR_WINDOW_ADDR + OVR_WINDOW_SIZE, "ovr-newcity overflows the overlay window"
