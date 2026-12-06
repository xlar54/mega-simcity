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
NN_H                    = 10
NN_L                    = (VIEW_COLS - NN_W) / 2
NN_T                    = (VIEW_ROWS - NN_H) / 2
NN_MSG_ROW              = 3         ; popup-local row of the question
NN_FIELD_ROW            = 5         ; ... and of the name field
NN_FIELD_COL            = (NN_W * 2 - (MAYOR_NAME_MAX + 2)) / 2  ; physical, popup-local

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

; The name popup: its own modal loop (like ovr-disk's), then the welcome text.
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
        ldx #0                      ; the question, centred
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
        jsr nn_draw_field
        lda #0
        sta MEGA_KEYQUEUE
_nn_loop:
        jsr wait_frame
        jsr mouse_poll
        jsr mouse_position_pointer_sprite
        lda MEGA_KEYQUEUE
        beq _nn_mouse
        ldx #0
        stx MEGA_KEYQUEUE
        cmp #$0D                    ; Return: done
        beq _nn_done
        cmp #$14                    ; DEL
        beq _nn_bs
        cmp #$08                    ; BS
        beq _nn_bs
        jsr nn_to_thin              ; C set: not a name character
        bcs _nn_mouse
        ldx mayor_name_len
        cpx #MAYOR_NAME_MAX
        bcs _nn_mouse
        sta mayor_name,x
        inc mayor_name_len
        jsr nn_draw_field
        bra _nn_mouse
_nn_bs:
        lda mayor_name_len
        beq _nn_mouse
        dec mayor_name_len
        jsr nn_draw_field
_nn_mouse:
        lda mouse_left_click
        beq _nn_loop
        lda mouse_x+1
        bne _nn_loop
        lda mouse_x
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
        ldx #0                      ; news_welcome_buf = "Hello, Mayor " + name + "!"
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

; ASCII key in A -> thin byte in A, carry clear; carry set if the key is not a
; name character. Lower case +$20 ($61 -> $81), the rest | $80 (A-Z $C1..,
; digits / space / - . ' are their own screen codes). A word's first letter is
; made upper case.
nn_to_thin:
        cmp #$61
        bcc +
        cmp #$7B
        bcs _ntt_no
        ldx mayor_name_len
        beq _ntt_cap                ; first letter of the name
        ldy mayor_name-1,x
        cpy #$A0
        beq _ntt_cap                ; first letter after a space
        clc
        adc #$20
        rts
_ntt_cap:
        and #$DF                    ; a-z -> A-Z
+       cmp #$41
        bcc +
        cmp #$5B
        bcs _ntt_no
        bra _ntt_yes
+       cmp #$30
        bcc +
        cmp #$3A
        bcc _ntt_yes
+       cmp #$20
        beq _ntt_yes
        cmp #$2D
        beq _ntt_yes
        cmp #$2E
        beq _ntt_yes
        cmp #$27
        beq _ntt_yes
_ntt_no:
        sec
        rts
_ntt_yes:
        ora #$80
        clc
        rts

; The field: a lead-in blank, the name, the caret (a dark underline), blanks.
nn_draw_field:
        lda #ST_PAPER
        sta text_style
        ldx #$FF
_ndf_loop:
        stx nc_i
        lda #$A0                    ; blank
        cpx #$FF
        beq _ndf_put
        cpx mayor_name_len
        bcc +
        bne _ndf_put
        lda #$80 | TG_RULE1         ; the caret
        bra _ndf_put
+       lda mayor_name,x
_ndf_put:
        pha
        txa
        clc
        adc #NN_L * 2 + NN_FIELD_COL + 1
        tax
        ldy #NN_T + NN_FIELD_ROW
        pla
        jsr text_put
        ldx nc_i
        inx
        cpx #MAYOR_NAME_MAX + 1
        bne _ndf_loop
        lda #ST_PANEL
        sta text_style
        rts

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
