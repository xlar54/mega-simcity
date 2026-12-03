;=======================================================================================
; Low-RAM resident segment ($1700-$1EFF, section "lowram").
;
; The main program ($2001-$9FFF) is full, so stage-4 resident glue lives in a
; second segment of the same PRG. mega-simcity.prg now loads from $1700: the
; loader's trampoline sits in the $1600 page (untouched) and the palette shadow
; at $1700-$19FF is only used by the loader before this file is loaded.
; Any module can add code or data here with
;         .section lowram
;         ...
;         .send
;
; This file holds the generic overlay stubs used by the stage-4 overlays
; (ovr-sim2 / ovr-graph / ovr-newcity), the deferred UI-request hook and the
; shared state flags those overlays and the older ones exchange.
;=======================================================================================

OVL_SIM2                = 0         ; ovl_* slot ids (index into the tables below)
OVL_GRAPH               = 1
OVL_NEWCITY             = 2
OVL_SCEN                = 3

SAVE_VERSION            = 10        ; ovr-disk writes this; load_fixup below it converts
                                    ; old airports (< 7: 3x4, 7..8: 6x6, 9: 8x8) to 16x16
SIM2_FN_MONTHLY         = 0         ; ovr-sim2 entry points
SIM2_FN_FIXUP           = 1

UI_REQ_GRAPH            = OVL_GRAPH + 1     ; ui_request values (slot + 1)
UI_REQ_NEWCITY          = OVL_NEWCITY + 1
UI_REQ_SCEN             = OVL_SCEN + 1      ; scenario picker, or the result screen
UI_REQ_DISKLOAD         = $80               ; ovr-disk loads current_city_filename

SCN_GOAL_POP            = 1         ; scenario goals (scn_goal)
SCN_GOAL_CRIME          = 2
SCN_GOAL_TRAFFIC        = 3

; Scenarios (ovr-scenario lists them, ovr-sim2 runs them): disaster, months
; until it strikes, months until the verdict, goal, target (POP: at least;
; CRIME / TRAFFIC: at most). Months count from the date in the city's file.
SCN_COUNT               = 6
SCN1_DIS = DISASTER_FIRE      ; FIRE: rebuild and grow
SCN1_DELAY = 2
SCN1_LIMIT = 24
SCN1_GOAL = SCN_GOAL_POP
SCN1_TARGET = 20000
SCN2_DIS = DISASTER_FLOOD     ; FLOOD
SCN2_DELAY = 1
SCN2_LIMIT = 24
SCN2_GOAL = SCN_GOAL_POP
SCN2_TARGET = 30000
SCN3_DIS = DISASTER_MELTDOWN  ; MELTDOWN: the nuclear plant goes
SCN3_DELAY = 3
SCN3_LIMIT = 36
SCN3_GOAL = SCN_GOAL_POP
SCN3_TARGET = 24000
SCN4_DIS = DISASTER_MONSTER   ; MONSTER
SCN4_DELAY = 2
SCN4_LIMIT = 24
SCN4_GOAL = SCN_GOAL_POP
SCN4_TARGET = 24000
SCN5_DIS = DISASTER_RIOT      ; CRIME: bring the average crime down
SCN5_DELAY = 6
SCN5_LIMIT = 36
SCN5_GOAL = SCN_GOAL_CRIME
SCN5_TARGET = 49
SCN6_DIS = DISASTER_NONE      ; TRAFFIC: fewer roads at full traffic
SCN6_DELAY = 0
SCN6_LIMIT = 24
SCN6_GOAL = SCN_GOAL_TRAFFIC
SCN6_TARGET = 59

SIM_RESET_SIM           = $01       ; sim_reset_req bits: ovr-sim clears its lists
SIM_RESET_SIM2          = $02       ; ovr-sim2 clears the graph history

DIFF_EASY               = 0
DIFF_MEDIUM             = 1
DIFF_HARD               = 2

        .section lowram

ovl_mb:         .byte ATTIC_OVR_SIM2_MB, ATTIC_OVR_GRAPH_MB, ATTIC_OVR_NEWCITY_MB, ATTIC_OVR_SCEN_MB
ovl_hi:         .byte >ATTIC_OVR_SIM2_ADDR, >ATTIC_OVR_GRAPH_ADDR, >ATTIC_OVR_NEWCITY_ADDR, >ATTIC_OVR_SCEN_ADDR

; X = slot: copy the overlay from its Attic slot into the $A000 window.
ovl_load:
        lda ovl_mb,x
        sta _olj_mb
        lda ovl_hi,x
        sta _olj_hi
        lda #$00
        sta $D707
        .byte $80
_olj_mb: .byte 0
        .byte $81, $00
        .byte $00
        .byte $00                   ; copy
        .word OVR_WINDOW_SIZE
        .byte $00                   ; src addr lo
_olj_hi: .byte 0
        .byte $00                   ; src bank
        .word OVR_WINDOW_ADDR
        .byte $00
        .byte $00
        .word $0000
        rts

; X = slot: write the $A000 window back to its Attic slot (persistent state).
ovl_save:
        lda ovl_mb,x
        sta _osj_mb
        lda ovl_hi,x
        sta _osj_hi
        lda #$00
        sta $D707
        .byte $80, $00
        .byte $81
_osj_mb: .byte 0
        .byte $00
        .byte $00
        .word OVR_WINDOW_SIZE
        .word OVR_WINDOW_ADDR
        .byte $00
        .byte $00                   ; dst addr lo
_osj_hi: .byte 0
        .byte $00
        .byte $00
        .word $0000
        rts

; X = slot, A = entry function: load, run, write back (background overlays).
ovl_call:
        stx ovl_cur
        pha
        jsr ovl_load
        pla
        jsr OVR_WINDOW_ADDR
        ldx ovl_cur
        jmp ovl_save

; X = slot: load and jump in (popup overlays; they rts to our caller).
ovl_open:
        jsr ovl_load
        jmp OVR_WINDOW_ADDR

; Every frame from clock_tick (so never while a popup owns the window).
; A pending UI request (graph window from the evaluation popup, New City from
; the disk menu) opens its overlay now; the clock tick is abandoned for this
; frame so nothing else streams into $A000 under the new popup.
sim_tick_hook:
        lda ui_request
        beq _sth_dis
        bmi _sth_diskload
        tax
        lda #0
        sta ui_request
        phx
        jsr render_frame            ; repaint the map over the popup that just closed
        plx
        dex
        pla                         ; drop clock_tick's return address:
        pla                         ; the popup's rts goes to the main loop
        jmp ovl_open
_sth_diskload:                      ; scenario picker -> load its city file
        lda #0
        sta ui_request
        lda #1
        sta disk_auto_load
        jsr render_frame
        pla
        pla
        jmp ovr_disk_invoke
_sth_dis:
        lda load_fixup              ; a city was just loaded / created
        beq +
        ldx #OVL_SIM2
        lda #SIM2_FN_FIXUP
        jmp ovl_call
+       lda clock_frames
        and #SIM_TICK_MASK
        bne +
        lda disaster_active
        ora disaster_pending
        beq +
        lda #SIM_FN_TICK
        jmp sim_ovr_call
+       rts

; Month end (clock.asm): disasters / wear / coverage, then history, random
; disasters and plant ageing.
sim_monthly_all:
        lda #SIM_FN_MONTHLY
        jsr sim_ovr_call
        jsr news_monthly            ; before sim2, so a plant-failure message
                                    ; it posts stays up for the month
        lda overlay_active          ; sim goto opened the budget window: skip
        bne +
        ldx #OVL_SIM2
        lda #SIM2_FN_MONTHLY
        jmp ovl_call
+       rts

ovl_cur:        .byte 0
disk_auto_load: .byte 0             ; 1: ovr-disk loads current_city_filename, no menu
; Scenario state (saved in the v8 trailer, SCN_STATE_BYTES in this order).
scn_state:
scn_id:         .byte 0             ; 0 = free play, else scenario 1..SCN_COUNT
scn_goal:       .byte 0             ; SCN_GOAL_*
scn_target:     .word 0             ; goal threshold
scn_dis:        .byte 0             ; disaster still to come (DISASTER_*), 0 = none
scn_dis_at:     .word 0             ; month index (year * 12 + month) it strikes
scn_deadline:   .word 0             ; month index of the verdict
SCN_STATE_BYTES = * - scn_state
scn_pending:    .byte 0             ; scenario picked, applied after its file loads
scn_result:     .byte 0             ; 1 = won, 2 = lost (shown by ovr-scenario)
scn_last:       .byte 0             ; scenario the result is about
scn_value:      .word 0             ; measured value for the result screen
ui_request:     .byte 0             ; UI_REQ_* (0 = none)
sim_reset_req:  .byte 0             ; SIM_RESET_* bits, consumed by the overlays
load_fixup:     .byte 0             ; non-zero: run ovr-sim2's fixup pass next frame;
                                    ; value = save version (< SAVE_VERSION: convert old airports)
game_difficulty: .byte DIFF_MEDIUM
disaster_auto:  .byte 1             ; random disasters on/off (disaster picker)

        .send

;---------------------------------------------------------------------------------------
; 16x16 airport: side-plane art + origin search (see platform.asm AIRPORT_*).
;---------------------------------------------------------------------------------------
        .section lowram

; A = footprint offset (dy*cols+dx), X = struct row -> A = cell offset to add
; to struct_cell_base. Identity for every row but the airport, where it also
; writes the cell's art char (layout table in the bank-5 airport asset) into
; the Attic side plane at MAP_PTR's offset and returns the cell class: 0 for
; the origin, else 1 grass / 2 tarmac / 3 building. Keeps X; uses PTR.
struct_layout_offset:
        cpx #STRUCT_ROW_AIRPORT
        beq +
        rts
+       sta slo_i
        taz
        lda #<AIRPORT_LAYOUT_ADDR
        sta PTR
        lda #>AIRPORT_LAYOUT_ADDR
        sta PTR+1
        lda #`AIRPORT_LAYOUT_ADDR
        sta PTR+2
        lda #0
        sta PTR+3
        lda [PTR],z
        sta slo_c
        lda MAP_PTR
        sta PTR
        lda MAP_PTR+1
        sta PTR+1
        lda #`ATTIC_APAUX_PHYS
        sta PTR+2
        lda #(ATTIC_APAUX_PHYS >> 24)
        sta PTR+3
        ldz #0
        lda slo_c
        sta [PTR],z
        ldy #0
        lda slo_i
        beq ++
        iny
        lda slo_c
        cmp #AIRPORT_ART_T1
        bcc ++
        iny
        cmp #AIRPORT_ART_T2
        bcc ++
        iny
+
+       tya
        rts
slo_i:          .byte 0
slo_c:          .byte 0

; Y = struct row, A = value - struct_cell_base, city_ptr_x/y = the cell.
; Out: zone_org_x/y = the footprint origin. Keeps city_ptr_x/y (MAP_PTR is
; clobbered on the airport path).
struct_find_origin:
        cpy #STRUCT_ROW_AIRPORT
        beq _sfo_air
        ldz #0
-       cmp struct_cols,y
        bcc +
        sbc struct_cols,y
        inz
        bra -
+       sta sfo_t
        lda city_ptr_x
        sec
        sbc sfo_t
        sta zone_org_x
        tza
        sta sfo_t
        lda city_ptr_y
        sec
        sbc sfo_t
        sta zone_org_y
        rts
_sfo_air:
        ; Only the origin cell holds AIRPORT_CELL_FIRST and airports never
        ; overlap, so the first origin found up to 15 cells up / left is ours.
        lda city_ptr_x
        sta sfo_x
        lda city_ptr_y
        sta sfo_y
        sta zone_org_y
_sfo_row:
        lda sfo_x
        sta zone_org_x
        ldx #AIRPORT_COLS
_sfo_col:
        lda zone_org_x
        sta city_ptr_x
        lda zone_org_y
        sta city_ptr_y
        jsr city_cell_ptr               ; keeps X
        ldz #0
        lda [MAP_PTR],z
        cmp #AIRPORT_CELL_FIRST
        beq _sfo_done
        lda zone_org_x
        beq +
        dec zone_org_x
        dex
        bne _sfo_col
+       lda zone_org_y
        beq _sfo_done                   ; defensive: not found
        dec zone_org_y
        lda sfo_y
        sec
        sbc zone_org_y
        cmp #AIRPORT_ROWS
        bcc _sfo_row
_sfo_done:
        lda sfo_x
        sta city_ptr_x
        lda sfo_y
        sta city_ptr_y
        rts

; Airport build cursor: a 16x16-cell outline, 128x128 = 64x64 sprite pixels,
; X- and Y-expanded: a VIC-IV 64-pixel-wide sprite ($D057 bit 3, 8 bytes per
; row) with the extended height ($D055 bit 3, $D056 = 64). Its 512 bytes live
; in the bank-5 airport asset (16-bit sprite pointers), not in low RAM.
sr_airport:
        jsr mouse_hide_block_sprite
        lda #<(AIRPORT_CURSOR_ADDR / 64)
        sta mouse_sprite_ptrs+6
        lda #>(AIRPORT_CURSOR_ADDR / 64)
        sta mouse_sprite_ptrs+7
        lda #%00001000
        tsb SPRITE_Y_EXPAND
        tsb SPRITE_X_EXPAND
        tsb $D055
        tsb $D057
        lda #64
        sta $D056
        jsr mouse_position_road_cursor
        jmp sr_color_sprite3_h

sfo_t:          .byte 0
sfo_x:          .byte 0
sfo_y:          .byte 0
        .send

        .section lowram
; demand.asm: tax effect on the valves, shifted by difficulty (easy feels 2
; points cheaper, hard 2 points dearer). Y = tax rate, A = valve.
dv_apply_tax_diff:
        pha
        tya
        ldy game_difficulty
        clc
        adc diff_tax_shift,y
        tay
        pla
        jmp dv_apply_tax
diff_tax_shift: .char -2, 0, 2
        .send
