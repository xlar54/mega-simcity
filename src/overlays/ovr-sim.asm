;=======================================================================================
; Simulation overlay (PRG, compiles to $A000): disasters, fire coverage, road
; wear and the news-bar goto.
;
; Streamed in by sim_ovr_call (disaster.asm) only while no popup owns the
; $A000 window, and DMA'd back to its Attic slot after every call, so the
; variables at the bottom of this file (fire / flood lists, tornado, random
; state) persist between calls. Entry: A = SIM_FN_*.
;
;   SIM_FN_TICK     every 16 frames while a disaster is pending or running:
;                   starts disaster_pending (picked in ovr-disaster), then
;                   advances fire, flood and tornado one step.
;   SIM_FN_MONTHLY  rebuilds the fire-coverage layer, wears roads and rails
;                   when road funding is under 100%, and adopts stray disaster
;                   cells (a city saved mid-fire).
;   SIM_FN_GOTO     news-bar click: centre the view on what the current
;                   message is about (or ask for the budget window).
;
; Disasters
;   Fire       burns zones, buildings, parks and trees (roads, rails, water
;              and bare ground are fire breaks). A burning building or zone
;              catches as a whole footprint (registries updated, like the
;              bulldozer). Every tick each burning cell may burn out (1/16),
;              be put out by fire-station coverage (coverage/256) or spread
;              to one neighbour (1/4). Burnt cells become rubble (DEBRIS).
;   Flood      starts on a shoreline near the city (within 16 cells of a
;              zone if it can), creeps over land (3/4 per cell per tick) for
;              FLOOD_GROW_TICKS (buildings it reaches are wrecked to
;              rubble), then recedes to bare ground.
;   Tornado    TORNADO_STEPS cells along a wobbling path from near a zone;
;              flattens zones and buildings to rubble, trees to ground. Drawn
;              as the big actor sprite (actors.asm big_frame), not in the map.
;   Earthquake around downtown: EQ_HITS random cells, buildings become
;              rubble, some catch fire, plain roads crack. The screen shakes
;              (shake_n, disaster.asm shake_frame).
;   Riot       the worst crime block: RIOT_TRIES random cells within 8 of
;              it; zones and buildings hit catch fire.
;   Monster    shares the tornado path code (tor_kind = 1): rises in a zone,
;              picks the nearest water along the 8 compass lines (else a map
;              edge) and walks there (3/4 of the steps steer, 1/4 wobble),
;              trampling roads, rails and lines too, until it reaches the
;              water / its target or MONSTER_STEPS run out. A big sprite too.
;              1/8 of its steps it stops and breathes fire (mon_breathe):
;              whatever burnable is under the flame catches fire.
;   Meltdown   a nuclear plant (a worn-out one first) catches fire and
;              MELT_HITS fallout cells (RADIATION_CELL) land within 8 of it.
;              Radiation decays monthly with a 1/64 chance per cell.
;   After any footprint or cell is wrecked, `reorient` / `reorient_cell`
;   re-joins the roads, rails and power lines around it.
;=======================================================================================

        .cpu "45gs02"
        .include "../../target/mega-simcity.lbl"

        * = OVR_WINDOW_ADDR

FIRE_MAX                = 112       ; burning cells tracked (list entries)
FLOOD_MAX               = 80
FLOOD_GROW_TICKS        = 32        ; ~10 s of spreading, then it recedes
TORNADO_STEPS           = 48
EQ_HITS                 = 48
EQ_SPAN                 = 32        ; hits land within +-16 cells of downtown
WEAR_PER_PCT            = 8         ; per road cell per month: (100-fund)*8/65536
DEAD                    = $FF       ; list x of a removed entry (CELL_COLS < 255)
MONSTER_STEPS           = 255       ; upper bound on the monster's walk to the sea
RIOT_TRIES              = 24        ; random cells tried around the crime peak
RIOT_SPAN               = 16        ; within +-8 cells
MELT_HITS               = 40        ; fallout cells tried
MELT_SPAN               = 16        ; within +-8 cells of the plant

; classify results
CL_NONE                 = 0
CL_WATER                = 1
CL_GROUND               = 2         ; bare ground or rubble
CL_NET                  = 3         ; road / rail / power line / bridge
CL_TREE                 = 4
CL_ZONE                 = 5
CL_STRUCT               = 6
CL_FIRE                 = 7

FP_SINGLE               = 0
FP_ZONE                 = 1
FP_STRUCT               = 2

sim_entry:
        pha
        lda sim_reset_req           ; New City / load: forget running disasters
        and #SIM_RESET_SIM
        beq +
        trb sim_reset_req
        lda #0
        sta fire_n
        sta flood_n
        sta tor_steps
        sta disaster_active
+       pla
        asl
        tax
        jmp (sim_fn_tab,x)
sim_fn_tab:
        .word sv_tick, sim_monthly, sim_goto

;---------------------------------------------------------------------------------------
; TICK
;---------------------------------------------------------------------------------------
sv_tick:
        jsr sim_seed
        lda disaster_pending
        beq _st_run
        ldx #DISASTER_NONE
        stx disaster_pending
        cmp #DISASTER_FIRE
        bne +
        jsr fire_start
        bra _st_run
+       cmp #DISASTER_TORNADO
        bne +
        jsr tor_start
        bra _st_run
+       cmp #DISASTER_EARTHQUAKE
        bne +
        jsr quake_start
        bra _st_run
+       cmp #DISASTER_FLOOD
        bne +
        jsr flood_start
        bra _st_run
+       cmp #DISASTER_MONSTER
        bne +
        jsr monster_start
        bra _st_run
+       cmp #DISASTER_RIOT
        bne +
        jsr riot_start
        bra _st_run
+       cmp #DISASTER_MELTDOWN
        bne _st_run
        jsr melt_start
_st_run:
        lda fire_n
        beq +
        jsr fire_tick
+       lda flood_n
        beq +
        jsr flood_tick
+       lda tor_steps
        beq +
        jsr tor_tick
+       jsr truck_step              ; fire truck sprite (actors.asm)
        jsr big_export
        ; fall through
sim_update_active:
        lda #0
        ldx fire_n
        beq +
        ora #DIS_ACTIVE_FIRE
+       ldx flood_n
        beq +
        ora #DIS_ACTIVE_FLOOD
+       ldx tor_steps
        beq +
        ora #DIS_ACTIVE_TORNADO
        ldx tor_kind
        beq +
        eor #DIS_ACTIVE_TORNADO | DIS_ACTIVE_MONSTER
+       jmp set_disaster_active     ; (audio.asm: a new fire sounds the siren)

; A = NEWS_* -> show it now.
sim_news:
        sta news_msg
        lda #1
        sta news_dirty
        rts

;---------------------------------------------------------------------------------------
; Fire
;---------------------------------------------------------------------------------------
fire_start:
        jsr firecov_build
        jsr pick_zone_cell          ; city_ptr = centre of a random zone (or map centre)
        jsr cell_read
        jsr classify
        cmp #CL_WATER
        beq _fs_done
        cmp #CL_NET
        beq _fs_done
        lda cl_class
        jsr ignite
        lda #NEWS_FIRE
        jsr sim_news
        jsr audio_explosion
_fs_done:
        rts

fire_tick:
        lda fire_n
        sta f_end
        ldx #0
_ft_loop:
        cpx f_end
        bcc +
        jmp list_compact_fire
+       stx f_i
        lda fire_x,x
        cmp #DEAD
        beq _ft_next
        sta city_ptr_x
        sta f_cx
        lda fire_y,x
        sta city_ptr_y
        sta f_cy
        jsr cell_read
        cmp #FIRE_CELL_NEW
        beq _ft_new
        cmp #FIRE_CELL_A
        beq _ft_live
        cmp #FIRE_CELL_B
        beq _ft_live
        bra _ft_kill                ; bulldozed or overwritten
_ft_new:
        lda #FIRE_CELL_A
        jsr cell_write
        bra _ft_next
_ft_live:
        sta f_v
        jsr rnd
        and #15
        beq _ft_out                 ; burnt out
        jsr fire_cov_here
        sta f_tmp
        jsr rnd
        cmp f_tmp
        bcc _ft_out                 ; fire fighters
        lda actor_kind+1            ; the fire truck puts out everything
        cmp #ACT_TRUCK              ; within one cell of it
        bne +
        lda f_cx
        sec
        sbc actor_cx+1
        clc
        adc #1
        cmp #3
        bcs +
        lda f_cy
        sec
        sbc actor_cy+1
        clc
        adc #1
        cmp #3
        bcc _ft_out
+
        lda f_v
        eor #(FIRE_CELL_A ^ FIRE_CELL_B)
        jsr cell_write              ; flicker
        jsr rnd
        sta f_tmp
        and #$0C
        bne _ft_next
        lda f_tmp                   ; 1/4: try one neighbour
        jsr neighbour
        bcs _ft_next
        jsr cell_read
        jsr classify
        cmp #CL_TREE
        bcc _ft_next                ; NONE / WATER / GROUND / NET don't burn
        cmp #CL_FIRE
        bcs _ft_next
        cmp #CL_TREE
        bne +
        jsr rnd
        and #3
        bne _ft_next                ; woods catch less readily than buildings
+       lda fire_n
        cmp #FIRE_MAX - 12
        bcs _ft_next                ; list nearly full: fire can't grow
        lda cl_class
        jsr ignite
        bra _ft_next
_ft_out:
        lda #DEBRIS_CELL
        jsr cell_write
_ft_kill:
        ldx f_i
        lda #DEAD
        sta fire_x,x
_ft_next:
        ldx f_i
        inx
        jmp _ft_loop

;---------------------------------------------------------------------------------------
; Fire truck (actor slot 1): while fires burn and the city has a fire station,
; it starts at the first station and drives one cell per tick (x first, then y)
; towards the first live fire; fire_tick puts out fires within one cell of it.
; actors.asm removes it when DIS_ACTIVE_FIRE clears.
;---------------------------------------------------------------------------------------
truck_step:
        lda fire_n
        beq _ts_done
        lda actor_kind+1
        cmp #ACT_TRUCK
        beq _ts_move
        lda firestation_count
        beq _ts_done
        lda firestation_org_x_arr   ; station centre (3x3)
        inc a
        sta act_cx
        lda firestation_org_y_arr
        inc a
        sta act_cy
        bra _ts_place
_ts_move:
        lda actor_cx+1
        sta act_cx
        lda actor_cy+1
        sta act_cy
        lda fire_x                  ; list is compact after fire_tick
        cmp act_cx
        beq _ts_y
        bcc +
        inc act_cx
        bra _ts_place
+       dec act_cx
        bra _ts_place
_ts_y:
        lda fire_y
        cmp act_cy
        beq _ts_done                ; on the fire: stay and fight it
        bcc +
        inc act_cy
        bra _ts_place
+       dec act_cy
_ts_place:
        ldx #1
        lda #ACT_TRUCK
        jmp actor_place_cell
_ts_done:
        rts

; Tornado / monster sprite (actors.asm big_frame): its kind and cell.
big_export:
        ldx #BIG_NONE
        lda tor_steps
        beq +
        lda tor_x
        sta big_cx
        lda tor_y
        sta big_cy
        ldx tor_kind
        inx                         ; BIG_TORNADO / BIG_MONSTER
+       stx big_kind
        rts
        .cerror BIG_TORNADO != 1 || BIG_MONSTER != 2, "big_export: tor_kind + 1 is the BIG_* kind"

list_compact_fire:
        ldx #0
        ldy #0
-       cpx fire_n
        bcs +
        lda fire_x,x
        cmp #DEAD
        beq _lcf_skip
        sta fire_x,y
        lda fire_y,x
        sta fire_y,y
        iny
_lcf_skip:
        inx
        bra -
+       sty fire_n
        rts

; Ignite the footprint under city_ptr (value in cl_v, class in A): all of it
; becomes FIRE_CELL_NEW and joins the fire list.
ignite:
        jsr footprint
        lda #1
        sta fp_list
        lda #FIRE_CELL_NEW
        jmp fp_stamp

; A = fire coverage (0..255) of the block under (f_cx, f_cy).
fire_cov_here:
        lda f_cy
        lsr
        lsr
        inc a
        ldx #LYR_FIRE
        ldy #LYR_SLOT0
        jsr lyr_row_ptr
        lda f_cx
        lsr
        lsr
        inc a
        taz
        lda [LYR_P0],z
        rts

;---------------------------------------------------------------------------------------
; Flood
;---------------------------------------------------------------------------------------
flood_start:
        ; Look for a shoreline cell next to land, near a zone first, then anywhere.
        lda #96
        sta fl_try
_fls_try:
        lda fl_try
        cmp #48
        bcc _fls_anywhere
        jsr pick_zone_cell
        jsr rnd
        and #31
        sec
        sbc #16
        clc
        adc city_ptr_x
        sta city_ptr_x
        jsr rnd
        and #31
        sec
        sbc #16
        clc
        adc city_ptr_y
        sta city_ptr_y
        bra _fls_check
_fls_anywhere:
        jsr rnd
        sta city_ptr_x
        jsr rnd
        sta city_ptr_y
_fls_check:
        lda city_ptr_x
        cmp #CELL_COLS
        bcs _fls_next
        lda city_ptr_y
        cmp #CELL_ROWS
        bcs _fls_next
        jsr cell_read
        cmp #WATER_SHORE_CELL_FIRST
        bcc _fls_next
        cmp #WATER_SHORE_CELL_LAST + 1
        bcs _fls_next
        lda city_ptr_x
        sta f_cx
        lda city_ptr_y
        sta f_cy
        lda #0
        sta f_dir
-       lda f_dir                   ; a land neighbour to flood
        jsr neighbour
        bcs +
        jsr cell_read
        jsr classify
        jsr floodable
        bcs _fls_found
+       inc f_dir
        lda f_dir
        cmp #4
        bne -
_fls_next:
        dec fl_try
        bne _fls_try
        rts                         ; no shore anywhere: nothing happens
_fls_found:
        lda #0
        sta flood_age
        jsr flood_wet
        lda #NEWS_FLOOD
        jmp sim_news

; Carry SET if class A can be flooded (land that isn't a road, rail or line).
floodable:
        cmp #CL_GROUND
        beq _fl_yes
        cmp #CL_TREE
        bcc _fl_no
        cmp #CL_FIRE
        bcs _fl_no
_fl_yes:
        sec
        rts
_fl_no:
        clc
        rts

; Flood city_ptr (class in A, value in cl_v): wreck any building to rubble,
; then the cell itself becomes water and joins the flood list.
flood_wet:
        ldx flood_n
        cpx #FLOOD_MAX
        bcs _fc_done
        ldx city_ptr_x
        stx fl_cx
        ldx city_ptr_y
        stx fl_cy
        cmp #CL_ZONE
        bcc _fc_plain
        jsr footprint
        lda #0
        sta fp_list
        lda #DEBRIS_CELL
        jsr fp_stamp
        lda fl_cx
        sta city_ptr_x
        lda fl_cy
        sta city_ptr_y
        jsr cell_read
_fc_plain:
        lda #FLOOD_CELL
        jsr cell_write
        ldx flood_n
        lda fl_cx
        sta flood_x,x
        lda fl_cy
        sta flood_y,x
        inc flood_n
_fc_done:
        rts

flood_tick:
        inc flood_age
        lda flood_n
        sta f_end
        ldx #0
_flt_loop:
        cpx f_end
        bcc +
        jmp list_compact_flood
+       stx f_i
        lda flood_x,x
        cmp #DEAD
        beq _flt_next
        sta city_ptr_x
        sta f_cx
        lda flood_y,x
        sta city_ptr_y
        sta f_cy
        jsr cell_read
        cmp #FLOOD_CELL
        bne _flt_kill
        lda flood_age
        cmp #FLOOD_GROW_TICKS
        bcs _flt_recede
        jsr rnd
        sta f_tmp
        and #$0C
        beq _flt_next               ; 3/4: creep into one neighbour
        lda f_tmp
        jsr neighbour
        bcs _flt_next
        jsr cell_read
        jsr classify
        jsr floodable
        bcc _flt_next
        lda cl_class
        jsr flood_wet
        bra _flt_next
_flt_recede:
        jsr rnd
        and #3
        bne _flt_next
        lda #TILE_GROUND
        jsr cell_write
_flt_kill:
        ldx f_i
        lda #DEAD
        sta flood_x,x
_flt_next:
        ldx f_i
        inx
        jmp _flt_loop

list_compact_flood:
        ldx #0
        ldy #0
-       cpx flood_n
        bcs +
        lda flood_x,x
        cmp #DEAD
        beq _lcl_skip
        sta flood_x,y
        lda flood_y,x
        sta flood_y,y
        iny
_lcl_skip:
        inx
        bra -
+       sty flood_n
        rts

;---------------------------------------------------------------------------------------
; Tornado
;---------------------------------------------------------------------------------------
monster_start:
        lda #1
        ldx #MONSTER_STEPS
        bra +
tor_start:
        lda #0
        ldx #TORNADO_STEPS
+       ldy tor_steps
        bne _ts_done                ; one tornado / monster at a time
        sta tor_kind
        stx tor_len
        jsr pick_zone_cell
        jsr rnd_dir                 ; heading
        stx tor_dx
        sty tor_dy
        ; the tornado starts 12 cells "behind" the target; the monster rises
        ; in the middle of the zone (on land) and heads for the sea from there
        lda tor_kind
        bne _ts_here
        ldx #12
-       lda city_ptr_x
        sec
        sbc tor_dx
        cmp #CELL_COLS
        bcs +
        sta city_ptr_x
+       lda city_ptr_y
        sec
        sbc tor_dy
        cmp #CELL_ROWS
        bcs +
        sta city_ptr_y
+       dex
        bne -
_ts_here:
        lda city_ptr_x
        sta tor_x
        lda city_ptr_y
        sta tor_y
        lda tor_len
        sta tor_steps
        lda tor_kind
        beq +
        jsr mon_find_sea
+       jsr tor_hit
        lda #NEWS_TORNADO
        ldx tor_kind
        beq +
        lda #NEWS_MONSTER
+       jmp sim_news
_ts_done:
        rts

; The monster heads for the sea: look along the 8 compass lines from it for the
; nearest water cell (mon_tx / mon_ty). With no water on any line it takes the
; nearest map edge instead (scored worse than any water up to 127 cells away).
mon_find_sea:
        lda #$FF
        sta g_max                   ; best score so far
        ldx #7
_mfs_dir:
        stx g_i
        lda tor_x
        sta city_ptr_x
        lda tor_y
        sta city_ptr_y
        lda #0
        sta g_row                   ; cells walked
_mfs_walk:
        ldx g_i
        lda city_ptr_x
        clc
        adc dir_dx,x
        cmp #CELL_COLS
        bcs _mfs_edge
        sta city_ptr_x
        lda city_ptr_y
        clc
        adc dir_dy,x
        cmp #CELL_ROWS
        bcs _mfs_edge
        sta city_ptr_y
        inc g_row
        jsr cell_read
        jsr classify
        cmp #CL_WATER
        bne _mfs_walk
        lda g_row                   ; water: score = distance (max 127)
        bpl _mfs_score
        lda #127
        bra _mfs_score
_mfs_edge:
        lda g_row                   ; edge: 128 + distance / 2
        lsr
        ora #$80
_mfs_score:
        cmp g_max
        bcs +
        sta g_max
        lda city_ptr_x
        sta mon_tx
        lda city_ptr_y
        sta mon_ty
+       ldx g_i
        dex
        bpl _mfs_dir
        rts

tor_tick:
        dec tor_steps
        beq _tt_done
        jsr rnd                     ; wobble: 1/4 of the steps pick a new heading
        tax
        and #3
        beq _tt_rnd
        lda tor_kind
        beq _tt_step                ; the tornado keeps its heading
        txa
        and #$1C
        beq mon_breathe             ; the monster: 1/8 of the steps breathe fire
        ldx #0                      ; the monster steers for mon_tx / mon_ty
        lda mon_tx
        jsr _tt_sign
        stx tor_dx
        ldx #1
        lda mon_ty
        jsr _tt_sign
        stx tor_dy
        bra _tt_step
_tt_rnd:
        jsr rnd_dir
        stx tor_dx
        sty tor_dy
_tt_step:
        lda tor_x
        clc
        adc tor_dx
        cmp #CELL_COLS
        bcs _tt_off
        sta tor_x
        lda tor_y
        clc
        adc tor_dy
        cmp #CELL_ROWS
        bcs _tt_off
        sta tor_y
        jmp tor_hit
_tt_off:
        lda #0
        sta tor_steps
_tt_done:
        rts
; A = target, X = axis (0 x, 1 y) -> X = sign(target - tor_x / tor_y).
_tt_sign:
        cmp tor_x,x
        beq _tts_0
        ldx #1
        bcs +
        ldx #$FF
+       rts
_tts_0:
        ldx #0
        rts

; The monster stops and breathes fire (big_breath: actors.asm shows the frame)
; the way its sprite faces (big_face). The flame is drawn from its head, about
; 3 cells ahead and 3 up from the cell it stands on; whatever burnable thing is
; there (trees, zones, buildings) catches fire like any other fire.
mon_breathe:
        lda #SIM_TICK_MASK + 1      ; frames to show the breath (one tick)
        sta big_breath
        jsr firecov_build           ; the fire fighters' coverage, as fire_start
        lda #3
        ldx big_face
        beq +
        lda #-3
+       clc
        adc tor_x
        cmp #CELL_COLS
        bcs _mb_done
        sta city_ptr_x
        lda tor_y
        sec
        sbc #3
        bcc _mb_done
        sta city_ptr_y
        jsr cell_read
        jsr classify
        cmp #CL_TREE
        bcc _mb_done                ; NONE / WATER / GROUND / NET don't burn
        cmp #CL_FIRE
        bcs _mb_done
        lda fire_n
        cmp #FIRE_MAX - 12
        bcs _mb_done
        lda cl_class
        jmp ignite
_mb_done:
        rts

; Wreck the cell under (tor_x, tor_y). The funnel / monster itself is a sprite
; (big_export); the map only ever holds what is left behind. The monster is
; done once it reaches the sea (or its target, a map edge, if there is none).
tor_hit:
        lda tor_x
        sta city_ptr_x
        lda tor_y
        sta city_ptr_y
        jsr cell_read
        jsr classify
        ldx tor_kind
        beq _th_wreck
        cmp #CL_WATER
        beq _th_gone
        ldy tor_x
        cpy mon_tx
        bne _th_wreck
        ldy tor_y
        cpy mon_ty
        beq _th_gone
_th_wreck:
        cmp #CL_TREE
        bne +
        lda #TILE_GROUND
        jsr cell_write
        bra _th_draw
+       cmp #CL_NET                 ; the monster tramples roads, rails, lines
        bne +
        ldx tor_kind
        beq _th_draw
        lda #DEBRIS_CELL
        jsr cell_write
        jsr reorient_cell
        bra _th_draw
+       cmp #CL_ZONE
        bcc _th_draw
        cmp #CL_FIRE
        bcs _th_draw
        jsr footprint
        lda #0
        sta fp_list
        lda #DEBRIS_CELL
        jsr fp_stamp
        jmp audio_explosion
_th_gone:
        lda #0
        sta tor_steps
_th_draw:
        rts

;---------------------------------------------------------------------------------------
; Earthquake
;---------------------------------------------------------------------------------------
quake_start:
        lda #SHAKE_FRAMES           ; the screen shakes (disaster.asm shake_frame)
        sta shake_n
        jsr firecov_build
        lda lv_dt_x
        asl
        asl
        ora #2
        sta quake_x
        lda lv_dt_y
        asl
        asl
        ora #2
        sta quake_y
        lda #EQ_HITS
        sta eq_n
_qs_hit:
        lda #EQ_SPAN - 1
        jsr rnd_near
        bcs _qs_next
        cmp #ROAD_CELL_FIRST
        bcc +
        cmp #ROAD_CELL_H_POWER
        bcs +
        lda #DEBRIS_CELL            ; cracked road
        jsr cell_write
        jsr reorient_cell
        bra _qs_next
+       jsr classify
        cmp #CL_ZONE
        bcc _qs_next
        cmp #CL_FIRE
        bcs _qs_next
        jsr rnd
        and #3
        bne _qs_rubble
        lda fire_n
        cmp #FIRE_MAX - 12
        bcs _qs_rubble
        lda cl_class
        jsr ignite
        bra _qs_next
_qs_rubble:
        lda cl_class
        jsr footprint
        lda #0
        sta fp_list
        lda #DEBRIS_CELL
        jsr fp_stamp
_qs_next:
        dec eq_n
        bne _qs_hit
        jsr power_mark_dirty
        jsr audio_explosion
        lda #NEWS_QUAKE
        jmp sim_news

;---------------------------------------------------------------------------------------
; Riot: the blocks around the worst crime spot burn.
;---------------------------------------------------------------------------------------
riot_start:
        jsr firecov_build
        ldx #LYR_CRIME
        jsr layer_max
        ldy g_max
        bne +
        jsr pick_zone_cell          ; no crime data yet: any zone
        lda city_ptr_x
        ldx city_ptr_y
+       sta quake_x
        stx quake_y
        lda #RIOT_TRIES
        sta eq_n
_rs_try:
        lda #RIOT_SPAN - 1
        jsr rnd_near
        bcs _rs_next
        jsr classify
        cmp #CL_ZONE                ; rioters torch zones and buildings
        bcc _rs_next
        cmp #CL_FIRE
        bcs _rs_next
        lda fire_n
        cmp #FIRE_MAX - 12
        bcs _rs_next
        lda cl_class
        jsr ignite
_rs_next:
        dec eq_n
        bne _rs_try
        lda #NEWS_RIOT
        jmp sim_news

;---------------------------------------------------------------------------------------
; Nuclear meltdown: an old nuclear plant (ovr-sim2 asks when one reaches the
; end of its life) or, from the picker, the first nuclear plant. The plant
; burns and fallout (RADIATION_CELL) lands around it, wrecking what it hits.
;---------------------------------------------------------------------------------------
melt_start:
        ldx #0
        ldy #$FF
_ms_find:
        cpx plant_origin_count
        bcs _ms_pick
        lda plant_origin_struct,x
        cmp #STRUCT_ROW_NUCLEAR
        bne _ms_next
        cpy #$FF
        bne +
        txa                         ; first nuclear plant
        tay
+       lda plant_origin_years_left,x
        bne _ms_next
        txa                         ; a worn-out one wins
        tay
        bra _ms_pick
_ms_next:
        inx
        bra _ms_find
_ms_pick:
        cpy #$FF
        bne +
        rts                         ; no nuclear plant: nothing to melt
+       lda plant_origin_x,y
        sta city_ptr_x
        clc
        adc #1
        sta quake_x
        lda plant_origin_y,y
        sta city_ptr_y
        clc
        adc #2
        sta quake_y
        jsr firecov_build
        jsr cell_read
        jsr classify
        jsr ignite                  ; the plant itself burns (footprint demolished)
        lda #MELT_HITS
        sta eq_n
_ms_hit:
        lda #MELT_SPAN - 1
        jsr rnd_near
        bcs _ms_hnext
        jsr classify
        cmp #CL_WATER
        beq _ms_hnext
        cmp #CL_FIRE
        beq _ms_hnext
        cmp #CL_NONE
        beq _ms_hnext
        cmp #CL_ZONE
        bcc _ms_fall                ; ground / net / tree: just fallout
        jsr footprint               ; zones and buildings are wrecked first
        lda #0
        sta fp_list
        lda #DEBRIS_CELL
        jsr fp_stamp
        jsr cell_read
_ms_fall:
        lda #RADIATION_CELL
        jsr cell_write
        jsr reorient_cell
_ms_hnext:
        dec eq_n
        bne _ms_hit
        jsr power_mark_dirty
        jsr audio_explosion
        lda #NEWS_MELTDOWN
        jmp sim_news

;---------------------------------------------------------------------------------------
; MONTHLY
;---------------------------------------------------------------------------------------
; A month-end step, sliced (clock.asm): the setup runs on the first slice,
; then the map is walked a row at a time until the frame is used up; the row
; to carry on from goes back through ct_slice_again (wr_thr / wr_fire0 /
; wr_flood0 persist: this overlay is written back after every call).
sim_monthly:
        lda ct_resume
        beq +
        sta wr_y
        bra _sm_row
+       jsr sim_seed
        jsr firecov_build
        ; wear threshold = (100 - road funding) * WEAR_PER_PCT (0 = no wear)
        lda #FINANCE_FUND_FULL
        sec
        sbc finance_fund_road
        bcs +
        lda #0
+       sta wr_thr                  ; * WEAR_PER_PCT (8): three shifts
        lda #0
        sta wr_thr+1
        asl wr_thr
        rol wr_thr+1
        asl wr_thr
        rol wr_thr+1
        asl wr_thr
        rol wr_thr+1
        .cerror WEAR_PER_PCT != 8, "sim_monthly shifts the wear threshold by 3"
        lda fire_n                  ; adopt stray disaster cells only when idle
        sta wr_fire0
        lda flood_n
        sta wr_flood0
        lda #0
        sta wr_y
_sm_row:
        lda #0
        sta city_ptr_x
        lda wr_y
        sta city_ptr_y
        jsr city_cell_ptr
        ldz #0
_sm_cell:
        lda [MAP_PTR],z
        cmp #ROAD_CELL_FIRST
        bcc _sm_other
        cmp #ROAD_CELL_H_POWER
        bcc _sm_wear                ; plain road (not crossings / bridges)
        cmp #RAIL_CELL_FIRST
        bcc _sm_other
        cmp #RAIL_CELL_BRIDGE_H
        bcc _sm_wear                ; plain rail
_sm_next:
        inz
        cpz #CELL_COLS
        bne _sm_cell
        inc wr_y
        lda wr_y
        cmp #CELL_ROWS
        beq +
        jsr ct_keep_going           ; A = the next row
        bcs _sm_row
        rts                         ; the rest next frame
+       jmp sim_update_active       ; (sim_monthly_all clears ct_resume)

_sm_wear:
        lda wr_thr
        ora wr_thr+1
        beq _sm_next
        jsr rnd
        sta wr_r
        jsr rnd
        cmp wr_thr+1
        bcc _sm_wear_hit
        bne _sm_next
        lda wr_r
        cmp wr_thr
        bcs _sm_next
_sm_wear_hit:
        inc wr_reo                  ; roads / rails next to the hole re-orient
        lda #DEBRIS_CELL
        bra _sm_write
_sm_other:
        cmp #FIRE_CELL_A
        bcc _sm_next
        cmp #FIRE_CELL_NEW + 1
        bcc _sm_fire
        cmp #FLOOD_CELL
        beq _sm_flood
        cmp #RADIATION_CELL
        bne _sm_next
_sm_rad:
        jsr rnd                     ; fallout decays: 1/64 per cell per month
        and #63
        bne _sm_next
        lda #TILE_GROUND
        bra _sm_write
_sm_flood:
        ldx wr_flood0
        bne _sm_next
        lda #TILE_GROUND
        bra _sm_write
_sm_fire:
        ldx wr_fire0
        bne _sm_next
        ldx fire_n
        cpx #FIRE_MAX
        bcs _sm_next
        tza
        sta fire_x,x
        lda wr_y
        sta fire_y,x
        inc fire_n
        bra _sm_next
_sm_write:
        ; write A at (z, wr_y), redraw, then rebuild the row pointer
        sta [MAP_PTR],z
        tza                         ; (45GS02 stz stores Z, not zero)
        sta wr_z
        lda wr_z
        sta city_ptr_x
        lda wr_y
        sta city_ptr_y
        jsr render_redraw_cell_tile
        lda wr_reo
        beq +
        lda #0
        sta wr_reo
        jsr reorient_cell
+       lda #0
        sta city_ptr_x
        lda wr_y
        sta city_ptr_y
        jsr city_cell_ptr
        ldz wr_z
        bra _sm_next

;---------------------------------------------------------------------------------------
; GOTO (news-bar click)
;---------------------------------------------------------------------------------------
sim_goto:
        jsr audio_click
        lda news_msg
        cmp #NEWS_FIRE
        bne +
        lda fire_n
        beq sg_downtown
        lda fire_x
        ldx fire_y
        jmp sim_center
+       cmp #NEWS_FLOOD
        bne +
        lda flood_n
        beq sg_downtown
        lda flood_x
        ldx flood_y
        jmp sim_center
+       cmp #NEWS_TORNADO
        bne +
        lda tor_steps
        beq sg_downtown
        lda tor_x
        ldx tor_y
        jmp sim_center
+       cmp #NEWS_MONSTER
        bne +
        lda tor_steps
        beq sg_downtown
        lda tor_x
        ldx tor_y
        jmp sim_center
+       cmp #NEWS_QUAKE             ; quake / riot / meltdown share quake_x/y
        beq +
        cmp #NEWS_RIOT
        beq +
        cmp #NEWS_MELTDOWN
        bne ++
+       lda quake_x
        ldx quake_y
        jmp sim_center
+       cmp #NEWS_POWER
        bne +
        lda #<is_zone_powered_at_tmp
        ldx #>is_zone_powered_at_tmp
        bra sg_scan
+       cmp #NEWS_ROAD
        bne +
        lda #<compute_road_side_mask
        ldx #>compute_road_side_mask
        bra sg_scan
+       cmp #NEWS_CRIME
        bne +
        ldx #LYR_CRIME
        jmp sim_goto_layer_max
+       cmp #NEWS_POLL
        bne +
        ldx #LYR_POLL
        jmp sim_goto_layer_max
+       cmp #NEWS_TAX
        beq sg_budget
        cmp #NEWS_FUNDS
        beq sg_budget
        cmp #NEWS_WEAR
        beq sg_budget
sg_downtown:
        lda lv_dt_x
        asl
        asl
        ora #2
        pha
        lda lv_dt_y
        asl
        asl
        ora #2
        tax
        pla
        jmp sim_center
sg_budget:
        lda #1
        sta sim_open_budget         ; sim_ovr_call opens it once we're paged out
        rts
sg_scan:
        ; first zone (R, then C, then I) whose test returns carry clear
        sta sg_test+1
        stx sg_test+2
        ldx #0
sg_r:
        cpx zone_org_count
        bcs sg_c0
        stx g_i
        lda zone_org_x_arr,x
        ldy zone_org_y_arr,x
        jsr sg_try
        bcc sg_found
        ldx g_i
        inx
        bra sg_r
sg_c0:
        ldx #0
sg_c:
        cpx commercial_count
        bcs sg_i0
        stx g_i
        lda commercial_org_x_arr,x
        ldy commercial_org_y_arr,x
        jsr sg_try
        bcc sg_found
        ldx g_i
        inx
        bra sg_c
sg_i0:
        ldx #0
sg_i:
        cpx industrial_count
        bcs sg_downtown
        stx g_i
        lda industrial_org_x_arr,x
        ldy industrial_org_y_arr,x
        jsr sg_try
        bcc sg_found
        ldx g_i
        inx
        bra sg_i
sg_found:
        lda pop_tmp_cx
        inc a
        ldx pop_tmp_cy
        inx
        jmp sim_center
sg_try:
        sta pop_tmp_cx
        sty pop_tmp_cy
sg_test:
        jmp $FFFF                   ; patched: the test routine (rts -> our caller)

; X = layer id: centre on the block with the highest value.
sim_goto_layer_max:
        jsr layer_max
        ldy g_max
        beq sg_downtown
        jmp sim_center

; X = layer id -> A / X = centre cell of the block with the highest value
; (g_max = that value, 0 if the layer is empty).
layer_max:
        stx g_layer
        lda #0
        sta g_max
        sta g_bx
        sta g_by
        lda #1
        sta g_row
_sgl_row:
        lda g_row
        ldx g_layer
        ldy #LYR_SLOT0
        jsr lyr_row_ptr
        ldz #1
-       lda [LYR_P0],z
        cmp g_max
        bcc +
        beq +
        sta g_max
        tza
        sta g_bx
        lda g_row
        sta g_by
+       inz
        cpz #LAYER_COLS + 1
        bne -
        inc g_row
        lda g_row
        cmp #LAYER_ROWS + 1
        bne _sgl_row
        lda g_bx                    ; padded -> cell = (b - 1) * 4 + 2
        dec a
        asl
        asl
        ora #2
        pha
        lda g_by
        dec a
        asl
        asl
        ora #2
        tax
        pla
        rts

; A = cell x, X = cell y: centre the viewport there.
sim_center:
        lsr                         ; tile x
        sec
        sbc #MAIN_TILE_COLS / 2
        bcs +
        lda #0
+       cmp #CITY_VIEW_MAX_X + 1
        bcc +
        lda #CITY_VIEW_MAX_X
+       sta view_x
        txa
        lsr
        sec
        sbc #MAIN_TILE_ROWS / 2
        bcs +
        lda #0
+       cmp #CITY_VIEW_MAX_Y + 1
        bcc +
        lda #CITY_VIEW_MAX_Y
+       sta view_y
        lda #1
        sta mm_pix_dirty
        jmp render_mark_view_dirty

;---------------------------------------------------------------------------------------
; Helpers
;---------------------------------------------------------------------------------------

; A = value at (city_ptr_x, city_ptr_y); MAP_PTR set, Z = 0.
cell_read:
        jsr city_cell_ptr
        ldz #0
        lda [MAP_PTR],z
        sta cl_v
        rts

; Write A at (city_ptr_x, city_ptr_y) (MAP_PTR from cell_read) and redraw;
; keeps city_ptr_x/y.
cell_write:
        ldz #0
        sta [MAP_PTR],z
        lda city_ptr_x
        pha
        lda city_ptr_y
        pha
        jsr render_redraw_cell_tile
        pla
        sta city_ptr_y
        pla
        sta city_ptr_x
        rts

; A = cell value -> A = CL_* (also cl_class).
classify:
        ldx #0
-       cmp cl_bound,x
        bcc +
        inx
        cpx #CL_RANGES
        bne -
        lda #CL_NONE
        sta cl_class
        rts
+       lda cl_kind,x
        sta cl_class
        rts
; Each bound is the exclusive top of a range; the values freed by the building
; layer (platform.asm) sit in the CL_NONE gaps between the origin + body pairs.
cl_bound:
        .byte 1, 2, ROAD_CELL_FIRST, POWERLINE_CELL_LAST + 1, SPECIAL_CELL_FIRST
        .byte SPECIAL_CELL_LAST + 1, FIRE_CELL_A, FIRE_CELL_NEW + 1, COALPP_CELL_FIRST
        .byte COALPP_CELL_LAST + 1, NUCLEARPP_CELL_FIRST, NUCLEARPP_CELL_LAST + 1
        .byte TREE_CELL_FIRST, TREE_CELL_LAST + 1, WATER_SHORE_CELL_LAST + 1
        .byte ZONE_CELL_LAST + 1, RAIL_CELL_LAST + 1, DEBRIS_CELL + 1, PARK_CELL_LAST + 1
        .byte POLICE_CELL_FIRST, POLICE_CELL_LAST + 1, RES_HOUSE_CELL_FIRST
        .byte COM_HEAVY_CELL_LAST + 1, FIRESTATION_CELL_LAST + 1, AIRPORT_CELL_FIRST
        .byte AIRPORT_CELL_LAST + 1
CL_RANGES = * - cl_bound
cl_kind:
        .byte CL_WATER, CL_GROUND, CL_NONE, CL_NET, CL_NONE
        .byte CL_STRUCT, CL_NONE, CL_FIRE, CL_NONE
        .byte CL_STRUCT, CL_NONE, CL_STRUCT
        .byte CL_NONE, CL_TREE, CL_WATER
        .byte CL_ZONE, CL_NET, CL_GROUND, CL_STRUCT
        .byte CL_NONE, CL_STRUCT, CL_NONE
        .byte CL_ZONE, CL_STRUCT, CL_NONE
        .byte CL_STRUCT
        .cerror * - cl_kind != CL_RANGES, "cl_kind / cl_bound length"
        .cerror ROAD_CELL_LAST >= POWERLINE_CELL_FIRST, "classify: roads must sit below power lines"
        .cerror POWERLINE_CELL_LAST + 1 > SPECIAL_CELL_FIRST, "classify: specials must follow power lines"
        .cerror SPECIAL_CELL_LAST >= FIRE_CELL_A, "classify: fire cells must follow the specials"
        .cerror FIRE_CELL_NEW >= COALPP_CELL_FIRST || NUCLEARPP_CELL_LAST >= TREE_CELL_FIRST, "classify: plants sit between the fires and the trees"
        .cerror POWER_BRIDGE_CELL_FIRST != ZONE_CELL_LAST + 1 || RAIL_CELL_FIRST != POWER_BRIDGE_CELL_LAST + 1, "classify: power bridges / rails follow the zones"
        .cerror DEBRIS_CELL != RAIL_CELL_LAST + 1 || PARK_CELL_FIRST != DEBRIS_CELL + 1, "classify: debris / parks follow the rails"
        .cerror POLICE_CELL_LAST >= RES_HOUSE_CELL_FIRST || FIRESTATION_CELL_FIRST != COM_HEAVY_CELL_LAST + 1, "classify: developed zones sit between police and fire"

; Work out (and unhook) the footprint under city_ptr. A = class of cl_v.
; Zones: whole 3x3, unregistered like the bulldozer. Structures: whole
; footprint demolished to rubble through structure_demolish_at_cell (free).
; Anything else: just this cell.
footprint:
        ldx city_ptr_x
        stx fp_ox
        ldx city_ptr_y
        stx fp_oy
        ldx #1
        stx fp_w
        stx fp_h
        ldx #FP_SINGLE
        stx fp_kind
        cmp #CL_ZONE
        beq _fp_zone
        cmp #CL_STRUCT
        beq _fp_struct
        rts
_fp_zone:
        lda #FP_ZONE
        sta fp_kind
        lda #3
        sta fp_w
        sta fp_h
        lda cl_v
        sec
        sbc #ZONE_CELL_FIRST
        cmp #ZONE_CELL_LAST + 1 - ZONE_CELL_FIRST
        bcc +
        lda cl_v
        sec
        sbc #RES_HOUSE_CELL_FIRST
+
-       cmp #9                      ; offset within the 3x3 (row-major)
        bcc +
        sbc #9
        bra -
+       ldx #0                      ; dy
-       cmp #3
        bcc +
        sbc #3
        inx
        bra -
+       sta fp_tmp                  ; dx
        lda city_ptr_x
        sec
        sbc fp_tmp
        sta fp_ox
        sta road_cx
        stx fp_tmp
        lda city_ptr_y
        sec
        sbc fp_tmp
        sta fp_oy
        sta road_cy
        ; unregister by what the origin cell is
        lda fp_ox
        sta city_ptr_x
        lda fp_oy
        sta city_ptr_y
        jsr cell_read
        cmp #ZONE_CELL_FIRST
        beq _fp_res
        cmp #RES_HOUSE_CELL_FIRST
        beq _fp_res
        cmp #APT_CELL_FIRST
        beq _fp_res
        cmp #ZONE_CELL_FIRST + 9
        beq _fp_com
        cmp #COM_HEAVY_CELL_FIRST
        beq _fp_com
        cmp #ZONE_CELL_FIRST + 18
        beq _fp_ind
        cmp #IND_HEAVY_CELL_FIRST
        bne _fp_zdone
_fp_ind:
        jsr population_unregister_industrial
        bra _fp_zdone
_fp_com:
        jsr population_unregister_commercial
        bra _fp_zdone
_fp_res:
        jsr population_unregister_residential
_fp_zdone:
        jmp power_mark_dirty

_fp_struct:
        lda cl_v
        jsr is_structure_cell       ; Y = struct row
        bcc _fp_sdone
        lda #FP_STRUCT
        sta fp_kind
        lda struct_cols,y
        sta fp_w
        lda struct_rows,y
        sta fp_h
        jsr struct_find_origin      ; resident: side-plane position / airport scan
        lda zone_org_x
        sta fp_ox
        lda zone_org_y
        sta fp_oy
        ; demolish for free: lend the treasury a fortune, then put it back
        ldx #3
-       lda funds,x
        sta fp_funds,x
        dex
        bpl -
        lda #$7F
        sta funds+3
        lda cl_v
        jsr structure_demolish_at_cell
        ldx #3
-       lda fp_funds,x
        sta funds,x
        dex
        bpl -
        lda #1
        sta funds_dirty
_fp_sdone:
        rts

; Write A over the footprint from `footprint` (zones: only cells still zoned;
; structures: only its rubble). fp_list = 1 adds each written cell to the
; fire list.
fp_stamp:
        sta fp_val
        lda #0
        sta fp_dy
_fps_row:
        lda #0
        sta fp_dx
_fps_col:
        lda fp_ox
        clc
        adc fp_dx
        sta city_ptr_x
        lda fp_oy
        clc
        adc fp_dy
        sta city_ptr_y
        cmp #CELL_ROWS
        bcs _fps_next
        lda city_ptr_x
        cmp #CELL_COLS
        bcs _fps_next
        jsr cell_read
        ldx fp_kind
        beq _fps_write              ; single cell
        cpx #FP_STRUCT
        beq _fps_struct
        jsr classify
        cmp #CL_ZONE
        bne _fps_next
        bra _fps_write
_fps_struct:
        cmp #DEBRIS_CELL
        bne _fps_next
_fps_write:
        lda fp_val
        jsr cell_write
        lda fp_list
        beq _fps_next
        ldx fire_n
        cpx #FIRE_MAX
        bcs _fps_next
        lda city_ptr_x
        sta fire_x,x
        lda city_ptr_y
        sta fire_y,x
        inc fire_n
_fps_next:
        inc fp_dx
        lda fp_dx
        cmp fp_w
        bne _fps_col
        inc fp_dy
        lda fp_dy
        cmp fp_h
        bne _fps_row
        ; fall through: roads and power lines around the footprint re-orient

; Re-tile the roads / rails / power lines in the ring around the fp_ox/oy
; fp_w x fp_h rectangle (zones and buildings that vanish stop being line
; targets; a hole in a road splits it). Keeps city_ptr_x/y.
reorient:
        lda fp_ox
        sta zone_org_x
        lda fp_oy
        sta zone_org_y
        lda fp_w
        clc
        adc #2
        sta zrb_w
        lda fp_h
        clc
        adc #2
        sta zrb_h
        lda city_ptr_x
        pha
        lda city_ptr_y
        pha
        jsr city_zone_refresh_border
        pla
        sta city_ptr_y
        pla
        sta city_ptr_x
        rts

; reorient around the single cell at city_ptr_x/y.
reorient_cell:
        lda city_ptr_x
        sta fp_ox
        lda city_ptr_y
        sta fp_oy
        lda #1
        sta fp_w
        sta fp_h
        bra reorient

; city_ptr = neighbour (A & 3: N E S W) of (f_cx, f_cy). Carry SET if off-map.
neighbour:
        and #3
        tax
        lda f_cx
        clc
        adc nb_dx,x
        cmp #CELL_COLS
        bcs +
        sta city_ptr_x
        lda f_cy
        clc
        adc nb_dy,x
        cmp #CELL_ROWS
        bcs +
        sta city_ptr_y
        clc
+       rts
nb_dx:  .byte 0, 1, 0, $FF
nb_dy:  .byte $FF, 0, 1, 0

; A = span - 1 (span a power of two) -> city_ptr = (quake_x, quake_y) plus a
; random offset in -span/2 .. span/2-1 on each axis, A = the cell (cell_read)
; and carry clear; carry set if that is off the map.
rnd_near:
        sta f_tmp
        lsr
        sta f_dir                   ; span/2 - 1
        ldx #1
-       jsr rnd
        and f_tmp
        clc
        sbc f_dir                   ; - span/2
        clc
        adc quake_x,x
        cmp rn_lim,x
        bcs +
        sta city_ptr_x,x
        dex
        bpl -
        jmp cell_read               ; (returns carry clear)
+       rts
rn_lim: .byte CELL_COLS, CELL_ROWS
        .cerror city_ptr_y != city_ptr_x + 1, "rnd_near: city_ptr_x / y must be adjacent"

; X/Y = a random non-zero step (each -1, 0 or +1).
rnd_dir:
        jsr rnd
        and #7
        tax
        lda dir_dx,x
        ldy dir_dy,x
        tax
        rts
dir_dx: .byte $FF, 0, 1, 1, 1, 0, $FF, $FF
dir_dy: .byte $FF, $FF, $FF, 0, 1, 1, 1, 0

; city_ptr = centre cell of a random R / C / I zone, else the map centre.
pick_zone_cell:
        lda zone_org_count
        ora commercial_count
        ora industrial_count
        beq _pzc_centre
        jsr rnd                     ; A mod (R + C + I), without the 8-bit sum
-       cmp zone_org_count          ; (the counts go up to 255 each)
        bcc _pzc_r
        sbc zone_org_count
        cmp commercial_count
        bcc _pzc_c
        sbc commercial_count
        cmp industrial_count
        bcc _pzc_i
        sbc industrial_count
        bra -
_pzc_r:
        tax
        lda zone_org_x_arr,x
        ldy zone_org_y_arr,x
        bra _pzc_set
_pzc_c:
        tax
        lda commercial_org_x_arr,x
        ldy commercial_org_y_arr,x
        bra _pzc_set
_pzc_i:
        tax
        lda industrial_org_x_arr,x
        ldy industrial_org_y_arr,x
_pzc_set:
        inc a
        sta city_ptr_x
        iny
        sty city_ptr_y
        rts
_pzc_centre:
        lda #CELL_COLS / 2
        sta city_ptr_x
        lda #CELL_ROWS / 2
        sta city_ptr_y
        rts

; One-time random seed from the world seed and the frame counter.
sim_seed:
        lda rng_seeded
        bne +
        inc rng_seeded
        lda worldgen_rng
        eor clock_frames
        sta rng
        lda worldgen_rng+1
        eor worldgen_rng+2
        ora #1
        sta rng+1
+       rts

; 16-bit xorshift; A = new low byte.
rnd:
        lda rng+1
        lsr
        lda rng
        ror
        eor rng+1
        sta rng+1
        ror
        eor rng
        sta rng
        eor rng+1
        sta rng+1
        rts

        .include "firecov.asm"

;---------------------------------------------------------------------------------------
; Persistent state (written back to Attic after every call). Pinned at
; SIM_STATE_ADDR so ovr-disk can save / load it from the Attic slot; it
; includes a few scratch bytes, which is harmless.
;---------------------------------------------------------------------------------------
        .cerror * > SIM_STATE_ADDR, "ovr-sim code runs into SIM_STATE_ADDR; move the state block up"
        .fill SIM_STATE_ADDR - *, 0
sim_state:
rng_seeded:     .byte 0
rng:            .word $ACE1
fire_n:         .byte 0
flood_n:        .byte 0
flood_age:      .byte 0
tor_steps:      .byte 0
tor_x:          .byte 0
tor_y:          .byte 0
tor_dx:         .byte 0
tor_dy:         .byte 0
quake_x:        .byte CELL_COLS / 2
quake_y:        .byte CELL_ROWS / 2  ; (follows quake_x: rnd_near)
; scratch
f_end:          .byte 0
f_i:            .byte 0
f_cx:           .byte 0
f_cy:           .byte 0
f_v:            .byte 0
f_tmp:          .byte 0
f_dir:          .byte 0
fl_try:         .byte 0
fl_cx:          .byte 0
fl_cy:          .byte 0
eq_n:           .byte 0
cl_v:           .byte 0
cl_class:       .byte 0
fp_ox:          .byte 0
fp_oy:          .byte 0
fp_w:           .byte 0
fp_h:           .byte 0
fp_dx:          .byte 0
fp_dy:          .byte 0
fp_kind:        .byte 0
fp_val:         .byte 0
fp_list:        .byte 0
fp_tmp:         .byte 0
fp_funds:       .dword 0
wr_thr:         .word 0
wr_r:           .byte 0
wr_y:           .byte 0
wr_z:           .byte 0
wr_fire0:       .byte 0
wr_flood0:      .byte 0
wr_reo:         .byte 0
tor_kind:       .byte 0             ; 0 = tornado, 1 = monster
mon_tx:         .byte 0             ; the monster's goal (water or an edge)
mon_ty:         .byte 0
tor_len:        .byte 0
g_i:            .byte 0
g_layer:        .byte 0
g_max:          .byte 0
g_bx:           .byte 0
g_by:           .byte 0
g_row:          .byte 0
fire_x:         .fill FIRE_MAX, 0
fire_y:         .fill FIRE_MAX, 0
flood_x:        .fill FLOOD_MAX, 0
flood_y:        .fill FLOOD_MAX, 0
        .cerror * - sim_state > SIM_STATE_LEN, "ovr-sim persistent state outgrew SIM_STATE_LEN"

        .cerror * > OVR_WINDOW_ADDR + OVR_WINDOW_SIZE, "ovr-sim overflows the overlay window"
