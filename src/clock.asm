;=======================================================================================
; Game clock.
;
; A frame-counted in-game month/year. clock_tick is called per frame; once
; FRAMES_PER_MONTH frames have elapsed (3 wall-clock minutes at PAL 50 Hz) the
; counter resets and sim_month advances, rolling over to January / sim_year+1.
; Start of game = January 2026.
;
; The readout "Mmm YYYY" sits on row 0 alongside the FUNDS field. Redrawn only
; when clock_dirty is set (initial render + each month tick + each UI refresh).
;
; A real-time-clock-driven version is a clean swap-in: replace clock_tick with
; logic that reads the MEGA65 RTC minutes and advances on a 3-minute delta.
;=======================================================================================

; Per-speed frames-per-month, indexed by sim_speed (SPEED_SLOW/NORMAL/FAST).
; Slow uses the previous middle pace, Normal uses the old Fast pace, and Fast is
; roughly twice the old Fast pace.
; The clock_tick rollover threshold is a runtime lookup against these tables.
sim_speed_fpm_lo:           .byte <FPM_SLOW, <FPM_NORMAL, <FPM_FAST
sim_speed_fpm_hi:           .byte >FPM_SLOW, >FPM_NORMAL, >FPM_FAST

; Menu-bar layout, row 0: "Mmm YYYY" centered on the menu line (date starts at
; col 20), then a small gap before the $ funds field.
CLK_ROW      = 0
CLK_X        = 36           ; physical column of "Jan 2026" (thin text, centred)

;---------------------------------------------------------------------------------------
; Public API
;---------------------------------------------------------------------------------------

clock_init:
        lda #1
        sta sim_month
        lda #<2026
        sta sim_year
        lda #>2026
        sta sim_year+1
        lda #0
        sta clock_frames
        sta clock_frames+1
        sta sim_speed                ; default to SPEED_SLOW (= 0) -- the
                                     ; historical pace, so a save predating
                                     ; the speed picker plays the same.
        lda #1
        sta clock_dirty
        rts

; Called every frame. Increments the frame counter; on rollover (>=FRAMES_PER_MONTH)
; advances sim_month/sim_year and marks the readout dirty.
;
; Pause gate: while a popup is open, the clock freezes -- no frame counter
; advance, no month/year rollover, no population/plant ticks. The popup's
; modal feel becomes a true sim pause so the player can read without time
; sliding underneath them.
clock_tick:
        lda overlay_active
.if MINIMAP_PAUSES_SIM
        ora mm_open                 ; optional: an open minimap freezes the clock like a popup
.endif
        bne _ct_paused
        inc clock_frames
        bne +
        inc clock_frames+1
+       jsr sim_tick_hook           ; disasters (disaster.asm / ovr-sim)
        lda month_phase
        bne _ct_phase               ; month-end work in progress
        ; Threshold lookup: sim_speed indexes sim_speed_fpm_lo/hi for the
        ; per-speed frames-per-month value. Slow = 2250, Normal = 1125,
        ; Fast = 563. Compare 16-bit clock_frames against threshold.
        ldx sim_speed
        lda clock_frames
        cmp sim_speed_fpm_lo,x
        lda clock_frames+1
        sbc sim_speed_fpm_hi,x
        bcc _ct_done                ; frames < threshold
        lda #0
        sta clock_frames
        sta clock_frames+1
        lda #0
        sta ct_year_end
        lda sim_month
        cmp #12
        bne +
        sta ct_year_end                 ; December: this month end closes the year
        bra ++                          ; (the year-end review advances the date)
+       inc sim_month
+
        lda #1
        sta month_phase                 ; month-end work runs over the next frames
        sta clock_dirty
        lda #0
        sta ct_resume                   ; every sliced step starts from the top
_ct_done:
_ct_paused:
        rts

; Month-end work, one step per frame (month_phase 1..CT_PHASES) so the
; monthly pass no longer freezes the game in one go. Order is the same as the
; old single-frame pass. Runs from clock_tick (only while no popup is open), so
; a popup opened mid-way simply pauses it.
;
; A long step can be sliced: it does work until frame_time_left says the frame
; is used up (always at least one unit, so it makes progress), keeps its place
; in ct_resume, and sets ct_again; the same step then runs again next frame.
; When it finishes it leaves ct_resume at 0 for the next sliced step.
_ct_phase:
        lda #2
        sta mouse_slow                  ; let the next polls accept a short press
        lda month_phase
        sta ct_cur
        inc month_phase
        cmp #CT_PHASES
        bcc +
        ldx #0
        stx month_phase
+       asl
        tax
        jsr _ct_go
        lda ct_again
        beq +
        lda #0
        sta ct_again
        lda ct_cur                      ; not finished: same step next frame
        sta month_phase
+       rts
_ct_go:
        lda ct_phase_tab-1,x            ; hi byte of entry n-1
        pha
        lda ct_phase_tab-2,x
        pha
        rts                             ; -> step (its rts returns to _ct_phase)

; Carry set while this frame still has room for month-end work. The frame's
; work starts right after wait_frame (raster ~256, just past the bottom of the
; display); stop once the beam reaches CT_DEADLINE_LINE on its next pass, which
; leaves the rest of the frame for rendering, sprites and the readouts.
CT_DEADLINE_LINE = 160
frame_time_left:
        lda $D011                       ; raster bit 8: lines 256+ = still early
        bmi +
        lda VIC_RASTER
        cmp #CT_DEADLINE_LINE
        bcs ++
+       sec
        rts
+       clc
        rts

; A = where a sliced step would resume. Carry set: the frame has room, carry
; on. Carry clear: out of time, the step is marked to run again from A.
ct_keep_going:
        pha
        jsr frame_time_left
        pla
        bcs +
        jsr ct_slice_again
        clc
+       rts

; A sliced step calls this when it stops early with A = where to resume.
ct_slice_again:
        sta ct_resume
        lda #1
        sta ct_again
        rts

        .section lowram

; Traffic over four steps (zone_growth.asm traffic_step): clear + R, C, I,
; then the commit that swaps the new counts in.
ct_ph_traffic:
        lda commercial_count            ; "any jobs?" for the R pass
        ora industrial_count
        sta pop_has_jobs_cache
        lda #0
        bra ct_ph_tband
ct_ph_traffic2:
        lda #1
        bra ct_ph_tband
ct_ph_traffic3:
        lda #2
        bra ct_ph_tband
ct_ph_traffic4:
        lda #3
ct_ph_tband:
        ldy #ZN_TRAFFIC
        jmp zones_call
ct_ph_lv2:                              ; the three blurs are sliced by row
        lda #LYR_POLL_RAW
        ldx #LYR_POLL
        jmp lv_blur_sliced
ct_ph_lv2b:
        lda #LYR_TERR_RAW
        ldx #LYR_TERR
        jmp lv_blur_sliced
ct_ph_lv3:
        lda #LYR_DENS_RAW
        ldx #LYR_DENS
        jmp lv_blur_sliced
ct_ph_lv4:
        jsr lv_find_downtown
        jsr lv_value_crime_pass
        jmp lv_city_averages
ct_ph_res:
        lda ct_resume                   ; the R pass is sliced: valves on its
        bne +                           ; first slice only
        jsr demand_compute
+       ldy #ZN_RES
        jmp zones_call
ct_ph_ind:
        ldy #ZN_IND
        jmp zones_call
ct_ph_com:
        ldy #ZN_COM
        jmp zones_call
ct_ph_yearend:
        lda ct_year_end
        beq +
        jsr eval_year_score             ; this year's score, for next year's change
        jsr eval_year_end               ; net-migration baseline (evaluation.asm)
        jsr finance_invoke_annual_budget
+       rts

ct_phase_tab:
        .word power_flush_if_dirty-1    ; growth should see the latest grid
        .word ct_ph_traffic-1           ; traffic: clear + R, C, I, commit
        .word ct_ph_traffic2-1
        .word ct_ph_traffic3-1
        .word ct_ph_traffic4-1
        .word lv_sample_pass_sliced-1   ; land value, sliced by block row
        .word ct_ph_lv2-1               ; (same order as landvalue_recompute)
        .word ct_ph_lv2b-1
        .word ct_ph_lv3-1
        .word lv_police_pass-1
        .word ct_ph_lv4-1
        .word ct_ph_res-1               ; demand valves + residential pass
        .word ct_ph_ind-1               ; (the zone passes run in ovr-zones)
        .word ct_ph_com-1
        .word finance_monthly_tick-1
        .word sim_monthly_all-1         ; ovr-sim, news bar, ovr-sim2
        .word ct_ph_yearend-1
CT_PHASES = (* - ct_phase_tab) / 2
; Called inside the slower month-end loops: remember a left press so a
; click that starts and ends within one long step is not lost.
mouse_latch:
        phx
        phy
        jsr mouse_read_buttons
        lda mouse_buttons
        beq +
        sta mouse_latched
+       ply
        plx
        rts
month_phase:    .byte 0                 ; 0 = idle, else next step (1-based)
ct_cur:         .byte 0                 ; step being run (for a repeat)
ct_again:       .byte 0                 ; set by a sliced step that is not done
ct_resume:      .byte 0                 ; a sliced step's place (0 = start)
ct_year_end:    .byte 0                 ; 12 = this month end closes the year
        .send

; Called once per frame. Redraws if clock_dirty.
clock_update:
        lda clock_dirty
        beq _cu_done
        lda #0
        sta clock_dirty
        jmp clock_render
_cu_done:
        rts

;---------------------------------------------------------------------------------------
; Render "Mmm YYYY" on row 0. Idempotent: redraws each call. The space between
; month and year is provided by the menu-bar fill (drawn before us), so we
; don't need to stamp it ourselves.
;---------------------------------------------------------------------------------------

clock_render:
        lda #ST_PANEL               ; (popups change text_style)
        sta text_style
        jsr year_to_digits          ; (clobbers X: done before the drawing)
        lda sim_month               ; "Jan": month_names + (month - 1) * 4
        asl
        asl
        adc #<(month_names - 4)     ; (carry clear: month <= 12)
        sta text_src
        lda #>(month_names - 4)
        adc #0
        sta text_src+1
        ldx #CLK_X
        ldy #CLK_ROW
        jsr text_print
        inx                         ; one blank cell, then the year
        ldy #0
-       lda year_d,y
        ora #$B0                    ; thin '0'
        phy
        ldy #CLK_ROW
        jsr text_put
        ply
        inx
        iny
        cpy #4
        bne -
        rts

;---------------------------------------------------------------------------------------
; Convert sim_year (16-bit) to year_d[0..3] (thousands, hundreds, tens, units) by
; repeated subtraction of each power of ten.
;---------------------------------------------------------------------------------------

year_to_digits:
        lda sim_year
        sta yd_work
        lda sim_year+1
        sta yd_work+1
        ldx #0
_ytd_loop:
        lda #0
        sta yd_count
_ytd_sub:
        lda yd_work
        cmp yd_powers_lo,x
        lda yd_work+1
        sbc yd_powers_hi,x
        bcc _ytd_next
        sec
        lda yd_work
        sbc yd_powers_lo,x
        sta yd_work
        lda yd_work+1
        sbc yd_powers_hi,x
        sta yd_work+1
        inc yd_count
        jmp _ytd_sub
_ytd_next:
        lda yd_count
        sta year_d,x
        inx
        cpx #4
        bne _ytd_loop
        rts

yd_powers_lo:  .byte <1000, <100, <10, <1
yd_powers_hi:  .byte >1000, >100, >10, >1

        .enc "thin"
month_names:                ; 4 bytes per month ("Jan", 0), calendar order
        .text "Jan", 0, "Feb", 0, "Mar", 0, "Apr", 0, "May", 0, "Jun", 0
        .text "Jul", 0, "Aug", 0, "Sep", 0, "Oct", 0, "Nov", 0, "Dec", 0
str_game_title:
        .text "MegaCity", 0
        .enc "none"

; --- state ---
sim_month:                  ; 1..12
        .byte 1
sim_year:                   ; 16-bit
        .word 2026
clock_frames:               ; frames elapsed since the last month tick
        .word 0
clock_dirty:                ; nonzero -> redraw the readout next frame
        .byte 0
sim_speed:                  ; SPEED_SLOW/NORMAL/FAST -- indexes
        .byte 0             ; sim_speed_fpm_lo/hi to pick the month threshold

clk_tmp:                    ; scratch for the month index math
        .byte 0
clk_mon_base:               ; offset into month_chars (= (month-1) * 3)
        .byte 0

yd_work:                    ; year_to_digits: 16-bit working copy of sim_year
        .word 0
yd_count:                   ; current digit accumulator
        .byte 0
year_d:                     ; the 4 decoded digits (thousands..units)
        .fill 4, 0
