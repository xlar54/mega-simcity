;=======================================================================================
; Resident city-evaluation state + overlay invoke.
;
; The evaluation window (approval poll, worst problems, statistics, city class
; and score) lives in overlays/ovr-eval.asm and is streamed into the shared
; $A000 overlay window on demand -- the 'E' key opens it (input.asm). This file
; keeps only what must survive while the overlay is unloaded: the population at
; the last year end (for net migration).
;=======================================================================================

eval_invoke:
        lda overlay_active
        bne _ei_busy                ; one popup at a time
        lda #$00
        sta $D707
        .byte $80, ATTIC_OVR_EVAL_MB
        .byte $81, $00
        .byte $00
        .byte $00
        .word OVR_WINDOW_SIZE
        .word ATTIC_OVR_EVAL_ADDR
        .byte ATTIC_OVR_EVAL_BANK
        .word OVR_WINDOW_ADDR
        .byte $00
        .byte $00
        .word $0000

        jmp OVR_WINDOW_ADDR         ; ovr-eval entry 0: open the window
_ei_busy:
        rts

; Year end (clock.asm), before eval_year_end and the budget popup: stream
; ovr-eval in and run its quiet entry (OVR_WINDOW_ADDR + 3), which computes the
; overall score and stores it in eval_score_last. No popup; the window is free
; at this point (month-end phases only run with no popup open).
eval_year_score:
        lda overlay_active
        bne _eys_busy
        lda #$00
        sta $D707
        .byte $80, ATTIC_OVR_EVAL_MB
        .byte $81, $00
        .byte $00
        .byte $00
        .word OVR_WINDOW_SIZE
        .word ATTIC_OVR_EVAL_ADDR
        .byte ATTIC_OVR_EVAL_BANK
        .word OVR_WINDOW_ADDR
        .byte $00
        .byte $00
        .word $0000
        jmp OVR_WINDOW_ADDR + 3
_eys_busy:
        rts

; Called at the December rollover (clock.asm), before the budget popup:
; remember this year's closing population for next year's net migration.
eval_year_end:
        lda population
        sta eval_pop_year
        lda population+1
        sta eval_pop_year+1
        lda population+2
        sta eval_pop_year+2
        rts

eval_pop_year:   .byte 0, 0, 0     ; population at the last year end (net migration)
eval_score_last: .word $FFFF       ; overall score at the last year end; $FFFF = none yet
                                   ; (saved in v11 files with eval_pop_year)
