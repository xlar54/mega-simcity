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

disaster_invoke:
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

        jmp OVR_WINDOW_ADDR

disaster_selected:
        .byte DISASTER_NONE
disaster_pending:   .byte DISASTER_NONE ; picked in the popup, not started yet
disaster_active:    .byte 0             ; DIS_ACTIVE_* bits (news bar, tick gate)
sim_open_budget:    .byte 0             ; ovr-sim goto asks for the budget window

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
