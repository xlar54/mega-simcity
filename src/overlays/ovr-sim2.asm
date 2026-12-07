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
;     * a scenario city just loaded (scn_pending): its disaster month,
;       deadline and goal are set from scn_tab, counted from the file's date.
;   SIM2_FN_RIOT (every disaster tick while riot_req / riot_steps): the riot,
;     see riot_tick (after the history buffer).
;   Scenarios (MONTHLY, while scn_id != 0): the disaster strikes in its month
;   (or the first quiet month after); at the deadline the goal is measured and
;   ovr-scenario is asked to show the WIN / LOSE screen (scn_result).
;=======================================================================================

        .cpu "45gs02"
        .include "../../target/mega-simcity.lbl"

        * = OVR_WINDOW_ADDR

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
        cmp #SIM2_FN_RIOT
        bne +
        jmp riot_tick
+       cmp #SIM2_FN_FIXUP
        beq s2_fixup
        jsr hist_record
        jsr plant_fail
        jsr random_disaster
        jmp scn_check

;---------------------------------------------------------------------------------------
; FIXUP (after every load / New City). The building side plane (ATTIC_BLDG,
; platform.asm BUILDING LAYER) is not saved: clear it, then at every structure
; origin write each footprint cell's plane byte through struct_layout_offset
; (the position dy*cols+dx; for the airport its art char from the layout
; table). Structures never overlap and are only placed / demolished whole, so
; the origins rebuild the plane unambiguously.
;---------------------------------------------------------------------------------------
s2_fixup:
        lda #0                      ; a new city has no riot
        sta riot_req
        sta riot_steps
        sta riot_tq
        lda scn_pending
        beq +
        jsr scn_apply
+       lda #$00                    ; side plane := 0 everywhere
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
        lda #0
        sta load_fixup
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
        ldx #struct_count - 1
-       cmp struct_cell_base,x      ; an origin (each row's base value)?
        beq _fx_found
        dex
        bpl -
_fx_next:
        inc fx_x
        lda fx_x
        cmp #CELL_COLS
        bne _fx_cell
        inc fx_y
        lda fx_y
        cmp #CELL_ROWS
        bne _fx_row
        jsr power_mark_dirty
        jsr demand_compute
        jmp render_mark_view_dirty
_fx_found:
        jsr fx_stamp
        bra _fx_next

; Origin of struct row X at (fx_x, fx_y): plane bytes over its footprint,
; for the cells that still hold one of that row's values.
fx_stamp:
        lda #0
        sta fx_dy
        sta fx_pos
_fxs_row:
        lda #0
        sta fx_dx
_fxs_col:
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
        cmp struct_val_count,x
        bcs +                               ; not this structure's cell
        lda fx_pos
        jsr struct_layout_offset            ; keeps X
+       inc fx_pos
        inc fx_dx
        lda fx_dx
        cmp struct_cols,x
        bne _fxs_col
        inc fx_dy
        lda fx_dy
        cmp struct_rows,x
        bne _fxs_row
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
fx_pos:         .byte 0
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
; Riot. Picked in the disaster window (ovr-sim sets riot_req) or by a random
; disaster / the CRIME scenario. The mob gathers on the road cell nearest the
; worst crime block (within RIOT_REACH cells; no road there, no riot) and walks
; the roads one cell per disaster tick: on, mostly, but it takes a side road at
; random now and then and turns back only at a dead end. About one tick in
; three it throws fire at one of the 8 cells around it; ovr-sim lights it on
; its next tick (riot_tq) if it burns (zones, buildings, parks, trees).
; It lasts RIOT_MIN ticks plus the distance (|dx| + |dy| cells) from where it
; starts to the nearest police station's centre, at most RIOT_MAX; with no
; police station, RIOT_MAX (a tick is 16 frames, ~1/3 s). While it runs the
; big actor shows it (BIG_RIOT) unless the tornado / monster has the sprites.
; This code sits above the history buffer: ovl_call writes the whole window
; back, so riot_dir persists between ticks.
;---------------------------------------------------------------------------------------
RIOT_REACH              = 16
RIOT_MIN                = 6
RIOT_MAX                = 80
RIOT_THROW_ODDS             = $55       ; rnd below this: throw (1/3)

riot_tick:
        lda riot_req
        beq _rt_run
        lda #0
        sta riot_req
        lda riot_steps
        bne _rt_run                 ; one riot at a time
        jsr riot_begin
_rt_run:
        lda riot_steps
        beq _rt_rts
        dec riot_steps
        beq _rt_rts                 ; over: ovr-sim's next tick drops the bit
        jsr riot_walk
        jsr s2_rnd
        cmp #RIOT_THROW_ODDS
        bcs +
        jsr riot_throw
+       lda big_kind                ; the sprite, unless a tornado / monster has it
        beq +
        cmp #BIG_RIOT
        bne ++
+       lda #BIG_RIOT
        sta big_kind
        lda riot_x
        sta big_cx
        lda riot_y
        sta big_cy
+       lda #DIS_ACTIVE_RIOT
        tsb disaster_active
_rt_rts:
        rts

riot_begin:
        jsr riot_crime_peak         ; rb_cx / rb_cy
        lda #$FF
        sta rb_best
        lda #0
        sta rb_j
_rb_row:
        lda rb_cy
        sec
        sbc #RIOT_REACH
        clc
        adc rb_j
        cmp #CELL_ROWS              ; (above the map wraps past CELL_ROWS)
        bcs _rb_nrow
        sta city_ptr_y
        lda #0
        sta rb_i
_rb_col:
        lda rb_cx
        sec
        sbc #RIOT_REACH
        clc
        adc rb_i
        cmp #CELL_COLS
        bcs _rb_ncol
        sta city_ptr_x
        jsr rt_cell_road
        bcc _rb_ncol
        lda rb_i                    ; distance |i - R| + |j - R|
        jsr rt_abs_r
        sta rb_d
        lda rb_j
        jsr rt_abs_r
        clc
        adc rb_d
        cmp rb_best
        bcs _rb_ncol
        sta rb_best
        lda city_ptr_x
        sta riot_x
        lda city_ptr_y
        sta riot_y
_rb_ncol:
        inc rb_i
        lda rb_i
        cmp #RIOT_REACH * 2 + 1
        bne _rb_col
_rb_nrow:
        inc rb_j
        lda rb_j
        cmp #RIOT_REACH * 2 + 1
        bne _rb_row
        lda rb_best
        cmp #$FF
        beq _rb_rts                 ; no road near the trouble: no riot
        ; how long: RIOT_MIN + the distance to the nearest police station
        lda #RIOT_MAX - RIOT_MIN
        sta rb_best
        ldx #0
_rb_pol:
        cpx police_count
        bcs _rb_len
        lda police_org_x_arr,x      ; the station's centre (3x3)
        inc a
        sec
        sbc riot_x
        bcs +
        eor #$FF
        inc a
+       sta rb_d
        lda police_org_y_arr,x
        inc a
        sec
        sbc riot_y
        bcs +
        eor #$FF
        inc a
+       clc
        adc rb_d
        bcs +                       ; > 255: far
        cmp rb_best
        bcs +
        sta rb_best
+       inx
        bra _rb_pol
_rb_len:
        lda rb_best
        clc
        adc #RIOT_MIN
        sta riot_steps
        jsr s2_rnd
        and #3
        sta riot_dir
        lda #NEWS_RIOT
        sta news_msg
        lda #1
        sta news_dirty
_rb_rts:
        rts

; A = 0 .. 2R -> A = |A - R|.
rt_abs_r:
        sec
        sbc #RIOT_REACH
        bcs +
        eor #$FF
        inc a
+       rts

; city_ptr_x / y -> carry set if the cell is a road (bridges too).
rt_cell_road:
        jsr city_cell_ptr
        ldz #0
        lda [MAP_PTR],z
        cmp #ROAD_CELL_FIRST
        bcc +
        cmp #ROAD_CELL_LAST + 1
        bcs ++
        sec
        rts
+       clc
+       rts
        .cerror ROAD_CELL_LAST + 1 - ROAD_CELL_FIRST != 15, "rt_cell_road: road cells are one run"

; One step along the road: candidates in one of four orders (straight first
; or a side road first), relative to riot_dir; the first road cell wins.
riot_walk:
        jsr s2_rnd
        and #3
        asl
        asl
        sta rw_k
        lda #4
        sta rw_n
_rw_try:
        ldx rw_k
        lda rw_order,x
        clc
        adc riot_dir
        and #3
        sta rw_d
        tax
        lda riot_x
        clc
        adc rw_dx,x
        cmp #CELL_COLS
        bcs _rw_next
        sta city_ptr_x
        lda riot_y
        clc
        adc rw_dy,x
        cmp #CELL_ROWS
        bcs _rw_next
        sta city_ptr_y
        jsr rt_cell_road
        bcc _rw_next
        lda city_ptr_x
        sta riot_x
        lda city_ptr_y
        sta riot_y
        lda rw_d
        sta riot_dir
        rts
_rw_next:
        inc rw_k
        dec rw_n
        bne _rw_try
        rts                         ; nowhere to go: stay

; Queue one of the 8 cells around the mob for ovr-sim to light.
riot_throw:
        jsr s2_rnd
        and #7
        tax
        lda riot_x
        clc
        adc rt8_dx,x
        cmp #CELL_COLS
        bcs +
        sta riot_tx
        lda riot_y
        clc
        adc rt8_dy,x
        cmp #CELL_ROWS
        bcs +
        sta riot_ty
        lda #1
        sta riot_tq
+       rts

; The worst crime block's centre cell (rb_cx / rb_cy); downtown if there is
; no crime yet.
riot_crime_peak:
        lda #0
        sta rb_max
        lda lv_dt_x                 ; the fallback: downtown
        asl
        asl
        ora #2
        sta rb_cx
        lda lv_dt_y
        asl
        asl
        ora #2
        sta rb_cy
        lda #1
        sta rb_j
_rcp_row:
        lda rb_j
        ldx #LYR_CRIME
        ldy #LYR_SLOT0
        jsr lyr_row_ptr
        ldz #1
-       lda [LYR_P0],z
        cmp rb_max
        bcc +
        beq +
        sta rb_max
        tza                         ; padded block -> cell (b - 1) * 4 + 2
        dec a
        asl
        asl
        ora #2
        sta rb_cx
        lda rb_j
        dec a
        asl
        asl
        ora #2
        sta rb_cy
+       inz
        cpz #LAYER_COLS + 1
        bne -
        inc rb_j
        lda rb_j
        cmp #LAYER_ROWS + 1
        bne _rcp_row
        rts

rw_order:       .byte 0, 1, 3, 2,  0, 3, 1, 2,  1, 0, 3, 2,  3, 0, 1, 2
rw_dx:          .char 1, 0, -1, 0               ; riot_dir: east, south, west, north
rw_dy:          .char 0, 1, 0, -1
rt8_dx:         .char -1, 0, 1, -1, 1, -1, 0, 1
rt8_dy:         .char -1, -1, -1, 0, 0, 1, 1, 1
riot_dir:       .byte 0
rw_k:           .byte 0
rw_n:           .byte 0
rw_d:           .byte 0
rb_cx:          .byte 0
rb_cy:          .byte 0
rb_i:           .byte 0
rb_j:           .byte 0
rb_d:           .byte 0
rb_best:        .byte 0
rb_max:         .byte 0

        .cerror * > OVR_WINDOW_ADDR + OVR_WINDOW_SIZE, "ovr-sim2 overflows the overlay window"
