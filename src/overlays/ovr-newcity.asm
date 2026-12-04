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

NC_W                    = 16
NC_H                    = 13
NC_L                    = (VIEW_COLS - NC_W) / 2
NC_T                    = (VIEW_ROWS - NC_H) / 2
NC_ROW0                 = 2         ; popup-local row of EASY (then +2, +4; +6 SCENARIO)
NC_X                    = 4         ; popup-local physical column (thin text)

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
        ldx #0
-       stx nc_i
        lda nc_text_lo,x
        sta PTR2
        lda nc_text_hi,x
        sta PTR2+1
        txa
        asl
        clc
        adc #NC_ROW0
        adc popup_t
        sta nc_row
        ldy #0
-       sty nc_k
        lda popup_l
        asl
        adc #NC_X                   ; (carry clear: popup_l < 128)
        adc nc_k
        tax
        lda (PTR2),y
        beq +
        ldy nc_row
        jsr text_put
        ldy nc_k
        iny
        bra -
+       ldx nc_i
        inx
        cpx #4
        bne --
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
        lsr
        bcs _nbc_done           ; the blank rows between the choices
        cmp #3
        beq _nbc_scen
        bcs _nbc_done
        sta game_difficulty
        jsr audio_click
        jsr overlay_close
        jmp newcity_build
_nbc_done:
        rts
_nbc_scen:
        lda #UI_REQ_SCEN            ; lowram sim_tick_hook opens the picker
        sta ui_request
        jsr audio_click
        jmp overlay_close

; Throw the city away and generate a new one (same order as boot + a load).
newcity_build:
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
        jmp render_mark_view_dirty

nc_funds_lo:    .byte <40000, <20000, <10000
nc_funds_hi:    .byte >40000, >20000, >10000
nc_funds_bank:  .byte `40000, `20000, `10000

str_title:      .text "New City"
STR_TITLE_LEN = * - str_title
str_easy:       .text "Easy        $40,000", 0
str_medium:     .text "Medium      $20,000", 0
str_hard:       .text "Hard        $10,000", 0
str_scen:       .text "Scenarios...", 0
        .cerror NC_X + len("Easy        $40,000") > (NC_W - 1) * 2, "new-city text too wide"
nc_text_lo:     .byte <str_easy, <str_medium, <str_hard, <str_scen
nc_text_hi:     .byte >str_easy, >str_medium, >str_hard, >str_scen

nc_i:           .byte 0
nc_k:           .byte 0
nc_row:         .byte 0

        .cerror * > OVR_WINDOW_ADDR + OVR_WINDOW_SIZE, "ovr-newcity overflows the overlay window"
