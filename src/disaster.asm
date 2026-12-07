;=======================================================================================
; Resident disaster state + overlay invokes.
;
; The selector UI lives in overlays/ovr-disaster.asm and is streamed into the
; shared $A000 overlay window on demand. Its OK button copies the pick into
; disaster_pending; the simulation overlay (overlays/ovr-sim.asm) starts and
; runs the disaster from there.
;
; ovr-sim is called through sim_ovr_call whenever no popup owns the $A000
; window (clock_tick runs only then): every SIM_TICK_MASK+1 frames while a
; disaster is pending or active, once a month (road wear, fire coverage) and
; on a news-bar click (goto). After each call the 4 KB window is DMA'd back to
; its Attic slot, so the overlay's own variables (fire lists, tornado
; position, random state) persist between calls without costing resident RAM.
; ovr-mmap (minimap data overlays) is read-only and uses mmap_ovr_call.
;=======================================================================================

SIM_FN_TICK             = 0         ; ovr-sim entry points (A on entry)
SIM_FN_MONTHLY          = 1
SIM_FN_GOTO             = 2
SIM_TICK_MASK           = $0F       ; disaster tick every 16 frames
DIS_ACTIVE_FIRE         = $01       ; disaster_active bits (set by ovr-sim)
DIS_ACTIVE_FLOOD        = $02
DIS_ACTIVE_TORNADO      = $04

DISASTER_NONE           = 0
DISASTER_FIRE           = 1
DISASTER_TORNADO        = 2
DISASTER_EARTHQUAKE     = 3
DISASTER_FLOOD          = 4
DISASTER_RIOT           = 5
DISASTER_MONSTER        = 6
DISASTER_MELTDOWN       = 7
DIS_ACTIVE_MONSTER      = $08
DIS_ACTIVE_RIOT         = $10       ; set by ovr-sim2 riot_tick (not a monthly news bit)

; The speed popup lives in ovr-disaster too (overlays/speed_popup.asm): it is
; entered at OVR_WINDOW_ADDR + 3 instead of + 0.
speed_invoke:
        ldy #3
        .byte $2C                   ; bit abs: skips the ldy #0
disaster_invoke:
        ldy #0
        lda #$00
        sta $D707
        .byte $80, ATTIC_OVR_DISASTER_MB
        .byte $81, $00
        .byte $00
        .byte $00
        .word OVR_WINDOW_SIZE
        .word ATTIC_OVR_DISASTER_ADDR
        .byte ATTIC_OVR_DISASTER_BANK
        .word OVR_WINDOW_ADDR
        .byte $00
        .byte $00
        .word $0000

        cpy #0
        bne +
        jmp OVR_WINDOW_ADDR
+       jmp OVR_WINDOW_ADDR + 3

disaster_selected:
        .byte DISASTER_NONE
; disaster_pending (picked in the popup, not started yet) and disaster_active
; (DIS_ACTIVE_* bits: news bar, tick gate) are in news.asm's save_block.
sim_open_budget:    .byte 0             ; ovr-sim goto asks for the budget window

; The riot (ovr-sim2 riot_tick walks it along the roads, one cell per disaster
; tick; actors.asm big_frame draws it as BIG_RIOT). ovr-sim sets riot_req when
; the riot is picked, resets these on New City / load, and lights the cell
; ovr-sim2 queues in riot_tx / riot_ty (riot_tq = 1) on its next tick.
riot_req:           .byte 0             ; non-zero: ovr-sim2 starts a riot
riot_steps:         .byte 0             ; ticks left, 0 = no riot
riot_x:             .byte 0             ; the cell it is on (a road)
riot_y:             .byte 0
riot_tq:            .byte 0             ; 1: light riot_tx / riot_ty
riot_tx:            .byte 0
riot_ty:            .byte 0

; Earthquake screen shake. ovr-sim quake_start sets shake_n = SHAKE_FRAMES;
; app_loop calls shake_frame once a frame, right after wait_frame, whatever
; else is going on (popup, minimap, pause). The first frame captures the text
; position ($D04C TEXTXPOS low byte, $D04E TEXTYPOS low byte); every frame then
; writes captured + offset: x swings +/- (n / 8) units (half a 320 pixel each),
; flipping every 2 frames, y drops 2 lines on the "-" half. n = 0 gives offset
; 0 on both, i.e. exactly the captured values, and ends it.
SHAKE_FRAMES            = 80
shake_frame:
        ldx shake_n
        beq _sk_rts
        bit shake_live
        bmi +
        lda VIC4_TEXTXPOS
        sta shake_x0
        lda VIC4_TEXTYPOS
        sta shake_y0
        dec shake_live              ; $FF: captured
        phx
        ldx #0                      ; the rumble starts with the shake
        jsr rumble_regs
        plx
+       dex
        stx shake_n
        txa
        and #2
        tay                         ; Y = 0 or 2: the side of the swing
        txa
        lsr
        lsr
        lsr                         ; amplitude, decaying
        cpy #0
        beq +
        neg
+       clc
        adc shake_x0
        sta VIC4_TEXTXPOS
        tya
        clc
        adc shake_y0
        sta VIC4_TEXTYPOS
        jsr rumble_frame
        cpx #0
        bne _sk_rts
        stx shake_live              ; done: the original position is back
        ldx #RUMBLE_STOP            ; and the rumble stops
        jmp rumble_regs
_sk_rts:
        rts

; The quake rumble, on SID 1 (left) and SID 4 (right) so it is centred: voice 1
; low noise and voice 2 a ~50 Hz sawtooth, both through a low-pass filter. Its
; volume follows the shake: full for the first frames, then fading with it, and
; the noise pitch wanders every frame. X = frames left; keeps X.
rumble_frame:
        txa
        lsr
        lsr
        cmp #15
        bcc +
        lda #15
+       ora #SID_MODE_LP
        ldy #SID_MODE_VOL
        jsr rumble_put
        txa
        and #3
        clc
        adc #3
        ldy #SID_VOICE1 + SID_FREQ_HI
rumble_put:
        sta SID1_BASE,y
        sta SID4_BASE,y
        rts

; X = offset into rumble_tab: write its (register, value) pairs up to $FF.
rumble_regs:
-       ldy rumble_tab,x
        bmi _rr_rts
        lda rumble_tab+1,x
        jsr rumble_put
        inx
        inx
        bra -
_rr_rts:
        rts

rumble_tab:
        .byte SID_VOICE1 + SID_FREQ_LO, $00
        .byte SID_VOICE1 + SID_AD, $00, SID_VOICE1 + SID_SR, $F0
        .byte SID_VOICE2 + SID_FREQ_LO, $40, SID_VOICE2 + SID_FREQ_HI, $03
        .byte SID_VOICE2 + SID_AD, $00, SID_VOICE2 + SID_SR, $F0
        .byte SID_FC_LO, $00, SID_FC_HI, $10
        .byte SID_RES_FILT, $A0 | SID_FILT_VOICE1 | SID_FILT_VOICE2
        .byte SID_VOICE1 + SID_CTRL, SID_CTRL_NOISE        ; gate off, then on:
        .byte SID_VOICE2 + SID_CTRL, SID_CTRL_SAWTOOTH     ; the attack restarts
        .byte SID_VOICE1 + SID_CTRL, SID_CTRL_NOISE | SID_CTRL_GATE
        .byte SID_VOICE2 + SID_CTRL, SID_CTRL_SAWTOOTH | SID_CTRL_GATE
        .byte $FF
RUMBLE_STOP = * - rumble_tab
        .byte SID_VOICE1 + SID_CTRL, SID_CTRL_NOISE
        .byte SID_VOICE2 + SID_CTRL, SID_CTRL_SAWTOOTH
        .byte SID_RES_FILT, $00     ; SID 1's effects play unfiltered again
        .byte SID_MODE_VOL, $0F
        .byte $FF
shake_n:            .byte 0
shake_live:         .byte 0
shake_x0:           .byte 0
shake_y0:           .byte 0

; A = SIM_FN_*. Stream ovr-sim into the window, run it, write it back.
sim_ovr_call:
        pha
        lda #$00
        sta $D707
        .byte $80, ATTIC_OVR_SIM_MB
        .byte $81, $00
        .byte $00
        .byte $00
        .word OVR_WINDOW_SIZE
        .word ATTIC_OVR_SIM_ADDR
        .byte ATTIC_OVR_SIM_BANK
        .word OVR_WINDOW_ADDR
        .byte $00
        .byte $00
        .word $0000
        pla
        jsr OVR_WINDOW_ADDR
        lda #$00
        sta $D707
        .byte $80, $00
        .byte $81, ATTIC_OVR_SIM_MB
        .byte $00
        .byte $00
        .word OVR_WINDOW_SIZE
        .word OVR_WINDOW_ADDR
        .byte $00
        .word ATTIC_OVR_SIM_ADDR
        .byte ATTIC_OVR_SIM_BANK
        .byte $00
        .word $0000
        lda sim_open_budget         ; the window is free again: open the budget now
        beq +
        lda #0
        sta sim_open_budget
        jmp finance_invoke_budget_adjust
+       rts

; A = MMAP_FN_*. Stream ovr-mmap into the window and jump in (it returns to
; our caller).
mmap_ovr_call:
        pha
        lda #$00
        sta $D707
        .byte $80, ATTIC_OVR_MMAP_MB
        .byte $81, $00
        .byte $00
        .byte $00
        .word OVR_WINDOW_SIZE
        .word ATTIC_OVR_MMAP_ADDR
        .byte ATTIC_OVR_MMAP_BANK
        .word OVR_WINDOW_ADDR
        .byte $00
        .byte $00
        .word $0000
        pla
        jmp OVR_WINDOW_ADDR

; sim_tick_hook (the per-frame gate) moved to lowram.asm.
