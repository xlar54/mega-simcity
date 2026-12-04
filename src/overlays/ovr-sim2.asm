;=======================================================================================
; Simulation overlay 2 (PRG, compiles to $A000): history, random disasters,
; plant failure, and the post-load / New City fixup pass.
;
; Called through ovl_call (lowram.asm), which DMAs the whole window back to its
; Attic slot afterwards, so the graph history below (SIM2_HIST_ADDR) and the
; random state persist. Entry: A = SIM2_FN_*.
;
;   SIM2_FN_MONTHLY (after ovr-sim's monthly pass)
;     * appends this month's samples to the graph history: residential
;       population, commercial and industrial development (all /16, as the
;       demand valves use them), average crime, average pollution, cash/16;
;     * plant failure: a coal plant at the end of its service life
;       (plant_origin_years_left = 0) shuts down and is wrecked to rubble;
;       a worn-out nuclear plant melts down (handed to ovr-sim as
;       DISASTER_MELTDOWN);
;     * random disasters while disaster_auto is on: a small chance per month
;       (by difficulty) to start one of the seven picker disasters.
;   SIM2_FN_FIXUP (the frame after a load or a New City)
;     * clears the history (sim_reset_req bit SIM_RESET_SIM2);
;     * rebuilds the building side plane (ATTIC_BLDG, not saved): footprint
;       positions from every building origin, the airport's art indices;
;     * files older than v12 stored one map value per building position;
;       each becomes origin / body + its side-plane position (bldg_fixup);
;     * files older than v10 stored a smaller airport (3x4 before v7, 6x6 in
;       v7 / v8, 8x8 in v9); each one is rebuilt as the 16x16 airport where
;       the ground allows (also tried up to 8 cells left / up), else rubble;
;     * a scenario city just loaded (scn_pending): its disaster month,
;       deadline and goal are set from scn_tab, counted from the file's date.
;   Scenarios (MONTHLY, while scn_id != 0): the disaster strikes in its month
;   (or the first quiet month after); at the deadline the goal is measured and
;   ovr-scenario is asked to show the WIN / LOSE screen (scn_result).
;=======================================================================================

        .cpu "45gs02"
        .include "../../target/mega-simcity.lbl"

        * = OVR_WINDOW_ADDR

OLD_AIRPORT_COLS        = 3
OLD_AIRPORT_ROWS        = 4

sim2_entry:
        pha
        jsr s2_seed
        lda sim_reset_req
        and #SIM_RESET_SIM2
        beq +
        trb sim_reset_req
        lda #0
        sta hist_count
        sta hist_head
+       pla
        bne s2_fixup
        jsr hist_record
        jsr plant_fail
        jsr random_disaster
        jmp scn_check

;---------------------------------------------------------------------------------------
; FIXUP (after every load / New City). The building side plane (ATTIC_BLDG) is
; not saved, so it is cleared and rebuilt from each building / airport origin
; (bldg_fixup also converts pre-v12 building cells). Files
; older than v10 hold a smaller airport (v4..v6 3x4, v7 / v8 6x6, v9 8x8):
; each is cleared and rebuilt as the 16x16 airport where the ground allows
; (old origin, or shifted up to 8 cells left / up), else rubble.
;---------------------------------------------------------------------------------------
s2_fixup:
        lda scn_pending
        beq +
        jsr scn_apply
+       lda #$00                    ; side plane := 0 (plain grass) everywhere
        sta $D707
        .byte $80, $00
        .byte $81, ATTIC_BLDG_MB
        .byte $00
        .byte $03                   ; FILL
        .word CELL_MAP_SIZE
        .byte $00, $00              ; fill byte
        .byte $00
        .word $0000
        .byte ATTIC_BLDG_BANK
        .byte $00
        .word $0000
        lda load_fixup
        ldx #0
        stx load_fixup
        sta fx_ver
        ldx #AIRPORT_COLS           ; current files: rebuild the side plane
        ldy #AIRPORT_ROWS
        cmp #AIRPORT16_SAVE_VERSION
        bcs +
        ldx #OLD_AIRPORT_COLS
        ldy #OLD_AIRPORT_ROWS
        cmp #7
        bcc +
        ldx #6                      ; v7 / v8: the 6x6 airport
        ldy #6
        cmp #9
        bcc +
        ldx #8                      ; v9: the 8x8 airport
        ldy #8
+       stx fx_ow
        sty fx_oh
        lda #0
        sta fx_y
_fx_row:
        lda #0
        sta fx_x
_fx_cell:
        lda fx_x
        sta city_ptr_x
        lda fx_y
        sta city_ptr_y
        jsr city_cell_ptr
        ldz #0
        lda [MAP_PTR],z
        cmp #AIRPORT_CELL_FIRST
        bne +
        jsr fx_convert
        bra ++
+       jsr bldg_fixup              ; (after the history buffer)
+       inc fx_x
        lda fx_x
        cmp #CELL_COLS
        bne _fx_cell
        inc fx_y
        lda fx_y
        cmp #CELL_ROWS
        bne _fx_row
        jsr power_mark_dirty
        lda fx_ver                  ; converted an old file: ovr-disk flushed the
        cmp #BLDG_SAVE_VERSION      ; power and built the land-value layers
        bcs +                       ; (police coverage needs power) from the
        jsr power_flush_if_dirty    ; unconverted cells before we ran -- redo both
        jsr landvalue_recompute
+       jsr demand_compute
        jmp render_mark_view_dirty

; Airport origin at (fx_x, fx_y). Current file: write the side plane over its
; footprint. Old file: clear its fx_ow x fx_oh cells, then stamp the 16x16
; airport at the first candidate origin whose 256 cells are bare ground,
; else rubble.
fx_convert:
        lda fx_ver
        cmp #AIRPORT16_SAVE_VERSION
        bcc +
        lda #$FF                    ; side-plane mode
        jmp fx_fill_old
+       lda #TILE_GROUND
        jsr fx_fill_old
        ldy #0
_fxc_try:
        sty fx_k
        lda fx_x
        sec
        sbc fx_cdx,y
        cmp #CELL_COLS - AIRPORT_COLS + 1   ; (also catches an underflow)
        bcs _fxc_next
        sta zone_org_x
        lda fx_y
        sec
        sbc fx_cdy,y
        cmp #CELL_ROWS - AIRPORT_ROWS + 1
        bcs _fxc_next
        sta zone_org_y
        ldx #STRUCT_ROW_AIRPORT
        stx struct_idx
        jsr structure_can_place
        bcs _fxc_stamp
_fxc_next:
        ldy fx_k
        iny
        cpy #9
        bne _fxc_try
        lda #DEBRIS_CELL
        jmp fx_fill_old
_fxc_stamp:
        ldx #STRUCT_ROW_AIRPORT
        jsr structure_stamp
        lda #AIRPORT_COLS + 2
        sta zrb_w
        lda #AIRPORT_ROWS + 2
        sta zrb_h
        jmp city_zone_refresh_border
fx_cdx: .byte 0, 4, 0, 4, 8, 0, 8, 4, 8
fx_cdy: .byte 0, 0, 4, 4, 0, 8, 4, 8, 8

; Write A over the old fx_ow x fx_oh footprint at (fx_x, fx_y) where it still
; holds airport cells (or our own rubble / ground from the first pass).
fx_fill_old:
        sta fx_val
        lda #0
        sta fx_dy
_ffo_row:
        lda #0
        sta fx_dx
_ffo_col:
        lda fx_x
        clc
        adc fx_dx
        sta city_ptr_x
        lda fx_y
        clc
        adc fx_dy
        sta city_ptr_y
        cmp #CELL_ROWS
        bcs _ffo_next
        lda city_ptr_x
        cmp #CELL_COLS
        bcs _ffo_next
        jsr city_cell_ptr
        ldz #0
        lda [MAP_PTR],z
        cmp #TILE_GROUND
        beq _ffo_w
        cmp #AIRPORT_CELL_FIRST
        bcc _ffo_next
        cmp #AIRPORT_CELL_LAST + 1
        bcs _ffo_next
_ffo_w:
        lda fx_val
        cmp #$FF
        bne +
        lda fx_dy                   ; side-plane mode: index dy*16+dx
        asl
        asl
        asl
        asl
        ora fx_dx
        ldx #STRUCT_ROW_AIRPORT
        jsr struct_layout_offset    ; writes the side plane (ground cells too: harmless)
        bra _ffo_next
+       sta [MAP_PTR],z
_ffo_next:
        inc fx_dx
        lda fx_dx
        cmp fx_ow
        bne _ffo_col
        inc fx_dy
        lda fx_dy
        cmp fx_oh
        bne _ffo_row
        rts

;---------------------------------------------------------------------------------------
; Scenarios
;---------------------------------------------------------------------------------------
scn_apply:
        ldx scn_pending
        lda #0
        sta scn_pending
        cpx #SCN_COUNT+1
        bcs _sa_done
        stx scn_id
        dex
        lda scn_t_goal,x
        sta scn_goal
        lda scn_t_tlo,x
        sta scn_target
        lda scn_t_thi,x
        sta scn_target+1
        lda scn_t_dis,x
        sta scn_dis
        jsr scn_now
        clc
        lda s2_now
        adc scn_t_delay,x
        sta scn_dis_at
        lda s2_now+1
        adc #0
        sta scn_dis_at+1
        clc
        lda s2_now
        adc scn_t_limit,x
        sta scn_deadline
        lda s2_now+1
        adc #0
        sta scn_deadline+1
        lda #0                      ; the scenario plays its own disaster
        sta disaster_auto
_sa_done:
        rts

; s2_now = sim_year * 12 + sim_month (keeps X)
scn_now:
        lda sim_year
        sta MULTINA
        lda sim_year+1
        sta MULTINA+1
        lda #0
        sta MULTINA+2
        sta MULTINA+3
        sta MULTINB+1
        sta MULTINB+2
        sta MULTINB+3
        lda #12
        sta MULTINB
        clc
        lda MULTOUT
        adc sim_month
        sta s2_now
        lda MULTOUT+1
        adc #0
        sta s2_now+1
        rts

; C set if s2_now >= the word at (A = lo of a lowram word, Y = its hi)
scn_reached:
        sta PTR2
        sty PTR2+1
        ldy #0
        lda s2_now
        cmp (PTR2),y
        iny
        lda s2_now+1
        sbc (PTR2),y
        rts

scn_check:
        lda scn_id
        beq _sc_done
        jsr scn_now
        lda scn_dis
        beq _sc_deadline
        lda disaster_pending
        ora disaster_active
        bne _sc_deadline            ; busy: strike next month
        lda #<scn_dis_at
        ldy #>scn_dis_at
        jsr scn_reached
        bcc _sc_deadline
        lda scn_dis
        sta disaster_pending
        lda #0
        sta scn_dis
_sc_deadline:
        lda #<scn_deadline
        ldy #>scn_deadline
        jsr scn_reached
        bcc _sc_done
        ; verdict
        lda scn_goal
        cmp #SCN_GOAL_CRIME
        beq _sc_crime
        cmp #SCN_GOAL_TRAFFIC
        beq _sc_traffic
        lda population+2            ; population, clamped to 16 bits
        beq +
        lda #$FF
        sta population_clamp
        sta population_clamp+1
        bra ++
+       lda population
        sta population_clamp
        lda population+1
        sta population_clamp+1
+       lda population_clamp
        ldx population_clamp+1
        sta scn_value
        stx scn_value+1
        cmp scn_target              ; win: value >= target
        txa
        sbc scn_target+1
        bcs _sc_win
        bra _sc_lose
_sc_crime:
        lda lv_avg_crime
        ldx #0
        bra _sc_le
_sc_traffic:
        jsr scn_jam_pct
_sc_le:
        sta scn_value               ; win: value <= target
        stx scn_value+1
        lda scn_target
        cmp scn_value
        lda scn_target+1
        sbc scn_value+1
        bcc _sc_lose
_sc_win:
        lda #1
        bra +
_sc_lose:
        lda #2
+       sta scn_result
        lda scn_id
        sta scn_last
        lda #0
        sta scn_id
        sta scn_dis
        lda #UI_REQ_SCEN
        sta ui_request
_sc_done:
        rts

; Share of busy road cells (traffic level > 0) that are at full traffic
; (TRAFFIC_LEVEL_MAX), 0..100 -> A (X = 0). Empty roads don't count, so
; laying unused road can't dilute it. Walks the map and the traffic array
; side by side.
scn_jam_pct:
        lda #0
        sta sj_roads
        sta sj_roads+1
        sta sj_jam
        sta sj_jam+1
        sta city_ptr_x
        sta city_ptr_y
        jsr city_cell_ptr
        lda #<(CELL_COLS * CELL_ROWS)
        sta sj_left
        lda #>(CELL_COLS * CELL_ROWS)
        sta sj_left+1
        ldz #0
_sj_cell:
        lda [MAP_PTR],z
        cmp #ROAD_CELL_FIRST
        bcc _sj_next
        cmp #ROAD_CELL_LAST+1
        bcs _sj_next
        ldx #`ATTIC_TRAFFIC_PHYS
        stx MAP_PTR+2
        lda [MAP_PTR],z
        ldx #`ATTIC_MAP_PHYS
        stx MAP_PTR+2
        cmp #0
        beq _sj_next                ; empty roads don't count
        inc sj_roads
        bne +
        inc sj_roads+1
+       cmp #TRAFFIC_LEVEL_MAX
        bcc _sj_next
        inc sj_jam
        bne +
        inc sj_jam+1
+
_sj_next:
        inw MAP_PTR
        lda sj_left
        bne +
        dec sj_left+1
+       dec sj_left
        lda sj_left
        ora sj_left+1
        bne _sj_cell
        ; pct = jam * 100 / roads (repeated subtraction, at most 100 steps)
        lda sj_roads
        ora sj_roads+1
        beq _sj_zero
        lda sj_jam
        sta MULTINA
        lda sj_jam+1
        sta MULTINA+1
        lda #0
        sta MULTINA+2
        sta MULTINA+3
        sta MULTINB+1
        sta MULTINB+2
        sta MULTINB+3
        lda #100
        sta MULTINB
        lda MULTOUT
        sta sj_prod
        lda MULTOUT+1
        sta sj_prod+1
        lda MULTOUT+2
        sta sj_prod+2
        ldx #0
-       sec
        lda sj_prod
        sbc sj_roads
        sta sj_prod
        lda sj_prod+1
        sbc sj_roads+1
        sta sj_prod+1
        lda sj_prod+2
        sbc #0
        sta sj_prod+2
        bcc +
        inx
        bra -
+       txa
        ldx #0
        rts
_sj_zero:
        lda #0
        tax
        rts

; Per scenario (scn_id - 1): disaster, months until it strikes, months until
; the verdict, goal and target. Keep in step with ovr-scenario's text.
scn_t_dis:      .byte SCN1_DIS, SCN2_DIS, SCN3_DIS, SCN4_DIS, SCN5_DIS, SCN6_DIS
scn_t_delay:    .byte SCN1_DELAY, SCN2_DELAY, SCN3_DELAY, SCN4_DELAY, SCN5_DELAY, SCN6_DELAY
scn_t_limit:    .byte SCN1_LIMIT, SCN2_LIMIT, SCN3_LIMIT, SCN4_LIMIT, SCN5_LIMIT, SCN6_LIMIT
scn_t_goal:     .byte SCN1_GOAL, SCN2_GOAL, SCN3_GOAL, SCN4_GOAL, SCN5_GOAL, SCN6_GOAL
scn_t_tlo:      .byte <SCN1_TARGET, <SCN2_TARGET, <SCN3_TARGET, <SCN4_TARGET, <SCN5_TARGET, <SCN6_TARGET
scn_t_thi:      .byte >SCN1_TARGET, >SCN2_TARGET, >SCN3_TARGET, >SCN4_TARGET, >SCN5_TARGET, >SCN6_TARGET

;---------------------------------------------------------------------------------------
; History
;---------------------------------------------------------------------------------------
hist_record:
        lda dm_r
        ldx dm_r+1
        ldy #0
        jsr hist_put
        lda dm_c
        ldx dm_c+1
        ldy #1
        jsr hist_put
        lda dm_i
        ldx dm_i+1
        ldy #2
        jsr hist_put
        lda lv_avg_crime
        ldx #0
        ldy #3
        jsr hist_put
        lda lv_avg_poll
        ldx #0
        ldy #4
        jsr hist_put
        ; cash / 16, clamped to 16 bits (negative funds record 0)
        lda funds+3
        bmi _hr_zero
        lda funds+2
        cmp #$10
        bcs _hr_max
        sta hr_t+2
        lda funds+1
        sta hr_t+1
        lda funds
        sta hr_t
        ldx #4
-       lsr hr_t+2
        ror hr_t+1
        ror hr_t
        dex
        bne -
        lda hr_t
        ldx hr_t+1
        bra _hr_cash
_hr_zero:
        lda #0
        tax
        bra _hr_cash
_hr_max:
        lda #$FF
        tax
_hr_cash:
        ldy #5
        jsr hist_put
        ; advance the ring
        inc hist_head
        lda hist_head
        cmp #HIST_LEN
        bcc +
        lda #0
        sta hist_head
+       lda hist_count
        cmp #HIST_LEN
        bcs +
        inc hist_count
+       rts

; A/X = 16-bit sample, Y = series: store at hist_head.
hist_put:
        pha
        lda hist_series_lo,y
        sta hp_ptr
        lda hist_series_hi,y
        sta hp_ptr+1
        lda hist_head
        asl
        php
        clc
        adc hp_ptr
        sta hp_ptr
        lda hp_ptr+1
        adc #0
        plp
        adc #0
        sta hp_ptr+1
        lda hp_ptr
        sta _hp_lo+1
        sta _hp_hi+1
        lda hp_ptr+1
        sta _hp_lo+2
        sta _hp_hi+2
        pla
_hp_lo: sta $FFFF
        inc _hp_hi+1
        bne +
        inc _hp_hi+2
+       txa
_hp_hi: sta $FFFF
        rts

;---------------------------------------------------------------------------------------
; Plant failure (one per month)
;---------------------------------------------------------------------------------------
plant_fail:
        ldx #0
_pf_loop:
        cpx plant_origin_count
        bcs _pf_done
        stx pf_i
        lda plant_origin_years_left,x
        bne _pf_next
        lda plant_origin_struct,x
        cmp #STRUCT_ROW_NUCLEAR
        beq _pf_nuke
        cmp #STRUCT_ROW_COAL
        bne _pf_next
        ; coal: shut down and wrecked (free), the news says why
        lda plant_origin_x,x
        sta city_ptr_x
        lda plant_origin_y,x
        sta city_ptr_y
        jsr city_cell_ptr
        ldz #0
        lda [MAP_PTR],z
        jsr is_structure_cell
        bcc _pf_next2               ; already gone (registry prunes it)
        sta pf_v
        ldx #3
-       lda funds,x
        sta pf_funds,x
        dex
        bpl -
        lda #$7F
        sta funds+3
        lda pf_v
        jsr structure_demolish_at_cell
        ldx #3
-       lda pf_funds,x
        sta funds,x
        dex
        bpl -
        lda #1
        sta funds_dirty
        jsr power_flush_if_dirty    ; prune the dead origin now
        lda #NEWS_PLANT
        sta news_msg
        lda #1
        sta news_dirty
        rts
_pf_nuke:
        lda disaster_pending
        bne _pf_done
        lda #DISASTER_MELTDOWN      ; ovr-sim picks the worn-out plant
        sta disaster_pending
        rts
_pf_next2:
_pf_next:
        ldx pf_i
        inx
        bra _pf_loop
_pf_done:
        rts

;---------------------------------------------------------------------------------------
; Random disasters
;---------------------------------------------------------------------------------------
random_disaster:
        lda disaster_auto
        beq _rd_done
        lda disaster_pending
        ora disaster_active
        bne _rd_done
        lda zone_org_count          ; nothing to wreck yet
        ora commercial_count
        ora industrial_count
        beq _rd_done
        jsr s2_rnd
        ldx game_difficulty
        cmp rd_chance,x
        bcs _rd_done
        jsr s2_rnd
        and #7
        beq _rd_done                ; 0: lucky month
        sta disaster_pending        ; 1..7 = DISASTER_FIRE .. DISASTER_MELTDOWN
_rd_done:
        rts
rd_chance:      .byte 3, 5, 10      ; per-month chance /256 by difficulty

;---------------------------------------------------------------------------------------
; Random numbers (16-bit xorshift, seeded once)
;---------------------------------------------------------------------------------------
s2_seed:
        lda s2_seeded
        bne +
        inc s2_seeded
        lda worldgen_rng
        eor clock_frames
        eor #$5A
        sta s2_rng
        lda worldgen_rng+1
        ora #1
        sta s2_rng+1
+       rts

s2_rnd:
        lda s2_rng+1
        lsr
        lda s2_rng
        ror
        eor s2_rng+1
        sta s2_rng+1
        ror
        eor s2_rng
        sta s2_rng
        eor s2_rng+1
        sta s2_rng+1
        rts

hist_series_lo:
        .for _s = 0, _s < HIST_SERIES, _s += 1
        .byte <(hist_data + _s * HIST_LEN * 2)
        .next
hist_series_hi:
        .for _s = 0, _s < HIST_SERIES, _s += 1
        .byte >(hist_data + _s * HIST_LEN * 2)
        .next

s2_seeded:      .byte 0
s2_rng:         .word $1D2B
fx_x:           .byte 0
fx_y:           .byte 0
fx_dx:          .byte 0
fx_dy:          .byte 0
fx_val:         .byte 0
fx_ow:          .byte 0
fx_oh:          .byte 0
fx_k:           .byte 0
fx_ver:         .byte 0
hr_t:           .byte 0, 0, 0
hp_ptr:         .word 0
pf_i:           .byte 0
pf_v:           .byte 0
pf_funds:       .dword 0
s2_now:         .word 0
population_clamp: .word 0
sj_roads:       .word 0
sj_jam:         .word 0
sj_left:        .word 0
sj_prod:        .byte 0, 0, 0

        .cerror * > SIM2_HIST_ADDR, "ovr-sim2 code runs into its history buffer"
        .fill SIM2_HIST_ADDR - *, 0
hist_count:     .byte 0             ; samples stored (0..HIST_LEN)
hist_head:      .byte 0             ; next slot to write
hist_data:      .fill HIST_LEN * HIST_SERIES * 2, 0
        .cerror * - hist_count != HIST_BYTES, "history layout"

;---------------------------------------------------------------------------------------
; Building layer fix-up, one map cell (platform.asm BUILDING LAYER). Lives after
; the history buffer: the code below SIM2_HIST_ADDR is full. Called by the
; FIXUP scan with A = the value at (fx_x, fx_y) = city_ptr_x/y, MAP_PTR on it.
;   v12+ file: at a building origin, write each footprint position into the
;     side plane (cells still holding that building's origin / body).
;   older file: a per-position value V of row R (fx_v11_base[R] + position)
;     becomes origin / body with the position in the side plane. Each cell is
;     read once and only written in place, so the old ranges overlapping the
;     new values (stadium 28..43 vs the seaport's new 30..31) cannot clash.
; Buildings never overlap and are only placed / demolished whole, so the
; origin's footprint rebuilds the plane unambiguously.
;---------------------------------------------------------------------------------------
bldg_fixup:
        sta fx_val
        ldx #STRUCT_ROW_AIRPORT - 1         ; the building-layer rows
_bf_row:
        lda fx_val
        ldy fx_ver
        cpy #BLDG_SAVE_VERSION
        bcc _bf_old
        cmp struct_cell_base,x
        beq _bf_stamp                       ; origin of row X
        bra _bf_next
_bf_old:
        sec
        sbc fx_v11_base,x
        bcc _bf_next
        cmp fx_ncell,x
        bcc _bf_conv
_bf_next:
        dex
        bpl _bf_row
        rts
_bf_conv:                                   ; A = position, X = row
        jsr struct_layout_offset            ; plane := position; A = 0 / 1
        clc
        adc struct_cell_base,x
        ldz #0
        sta [MAP_PTR],z
        rts

; Origin of row X at (fx_x, fx_y): plane positions over its footprint.
_bf_stamp:
        stx fx_k
        lda #0
        sta fx_dy
        sta fx_pos
_bfs_row:
        lda #0
        sta fx_dx
_bfs_col:
        lda fx_x
        clc
        adc fx_dx
        sta city_ptr_x
        lda fx_y
        clc
        adc fx_dy
        sta city_ptr_y
        jsr city_cell_ptr                   ; keeps X
        ldz #0
        lda [MAP_PTR],z
        sec
        sbc struct_cell_base,x
        cmp #BLDG_CELL_VALUES
        bcs +                               ; not this building's cell
        lda fx_pos
        jsr struct_layout_offset            ; keeps X
+       inc fx_pos
        inc fx_dx
        lda fx_dx
        cmp struct_cols,x
        bne _bfs_col
        inc fx_dy
        lda fx_dy
        cmp struct_rows,x
        bne _bfs_row
        rts

; Per building-layer row (STRUCT_ROW_* order, structures.asm): the v11 value of
; the origin and the number of positions (one value each in v11 files).
fx_v11_base:    .byte COALPP_CELL_FIRST, NUCLEARPP_CELL_FIRST, PARK_CELL_FIRST, POLICE_CELL_FIRST
                .byte FIRESTATION_CELL_FIRST, STADIUM_CELL_FIRST, SEAPORT_V11_CELL_FIRST
fx_ncell:       .byte COALPP_CELL_COUNT, NUCLEARPP_CELL_COUNT, PARK_CELL_COUNT, POLICE_CELL_COUNT
                .byte FIRESTATION_CELL_COUNT, STADIUM_CELL_COUNT, SEAPORT_CELL_COUNT
        .cerror fx_ncell - fx_v11_base != STRUCT_ROW_AIRPORT, "one entry per building-layer row"
        .cerror STRUCT_ROW_COAL != 0 || STRUCT_ROW_NUCLEAR != 1 || STRUCT_ROW_PARK != 2 || STRUCT_ROW_POLICE != 3, "fx_v11_base row order"
        .cerror STRUCT_ROW_FIRE != 4 || STRUCT_ROW_STADIUM != 5 || STRUCT_ROW_SEAPORT != 6, "fx_v11_base row order"
fx_pos:         .byte 0
        .cerror * > OVR_WINDOW_ADDR + OVR_WINDOW_SIZE, "ovr-sim2 overflows the overlay window"
