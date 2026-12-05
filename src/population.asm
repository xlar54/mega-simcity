;=======================================================================================
; Population counter and growth simulation.
;
; Each residential zone is registered on placement (zone_register_residential)
; with its TL origin cell coords. Per-zone population starts at 0 and grows
; once per in-game month, contingent on three checks:
;
;   1. Powered    -- the origin cell is marked in the Attic power-flood result.
;   2. Has jobs   -- commercial_count + industrial_count > 0 anywhere on the
;                    map (any C or I zone exists). V1: a global flag, not a
;                    per-zone reachability search through the road network.
;   3. Road-adjacent -- at least one of the 12 perimeter cells around the 3x3
;                       footprint is a ROAD_CELL_* or a rail+road crossing.
;
; If all three pass, zone_pop[X] += POP_GROWTH_PER_MONTH (clamped at
; ZONE_POP_MAX). The total `population` (the 24-bit chrome readout) is the
; sum of zone_pop[*], recomputed after each monthly tick / bulldoze.
;
; Bulldozing the origin cell of a residential zone removes it from the
; registry (swap-and-pop), drops zone_pop to 0, and triggers a re-sum.
; Partial demolitions (bulldozing a non-origin cell of a 3x3 zone) leave the
; zone in the registry -- the zone is then "broken" but its population stays
; counted. Acceptable for v1; the proper fix is to also re-check power
; flooding after any zone-cell demo, which already happens via the existing
; power_mark_dirty path on bulldoze.
;
; All resident: each zone registry has ZONE_POP_MAX_COUNT = 255 slots (5 bytes
; each: 1,275 bytes per kind), the most an 8-bit index reaches; police and fire
; have SERVICE_MAX_COUNT. Placing a zone past the cap leaves it unregistered.
;=======================================================================================

ZONE_POP_MAX_COUNT      = 255   ; max registered zones of each kind, R / C / I (8-bit index)
SERVICE_MAX_COUNT       = 128   ; max police / fire stations
POP_GROWTH_PER_MONTH    = 40    ; people added per residential zone per growing month
ZONE_POP_MAX            = 1000  ; per-residential-zone ceiling

; --- Industrial growth ---
; Industrial zones grow a bit faster than residential (the user's design rule
; "lots of people work here"). Per-cell evolution mirrors the residential
; system: corners develop first via low base thresholds + per-zone jitter +
; the same road-adjacency bonus.
IND_GROWTH_PER_MONTH    = 40    ; dev added per industrial zone per growing month
IND_DEV_MAX             = 1000  ; per-industrial-zone ceiling

; --- Commercial growth ---
; C zones grow slower than residential (supply trails demand: there have to
; be people in town before shops bother showing up). Two gates:
;   * Total city population must be at least MIN_POP_FOR_COMMERCIAL before
;     any C zone grows at all -- "shops don't open without customers".
;   * Growth rate per month is below residential, so even after the gate
;     opens commercial trails the residential build-out.
; Bonuses still applied per cell:
;   * Closer to residential -> faster (people shop near home).
;   * Nearby police         -> faster (commercial likes feeling safe).
COM_GROWTH_PER_MONTH    = 20    ; dev added per commercial zone per growing month
COM_DEV_MAX             = 1000
MIN_POP_FOR_COMMERCIAL  = 50    ; total city pop required before C zones grow

; --- Tax-rate growth pressure ---
; Classic SimCity's easy/neutral baseline is 7%. Rates below that should pull
; more R/C growth into the city; rates above it should slow growth. Keep the
; per-point effect modest so 9% slows without flatlining a healthy town.
TAX_NEUTRAL_RATE        = 7
TAX_GROWTH_STEP         = 2

; --- Emergency-services bonus (police + fire) ---
; Each police HQ or fire-department HQ within EMERGENCY_RADIUS Manhattan
; cells of a zone subtracts EMERGENCY_BONUS_STEP from that cell's effective
; house threshold (clamped to >= 0), so growth crosses the threshold sooner.
; Applies to R, C, and I zones uniformly -- a neighborhood with emergency
; services nearby develops faster regardless of type.
;
; Radius is 10 cells (Manhattan), matching the displayed 10-cell rule in the
; manual. Bonus step is calibrated so 1 nearby HQ is a modest speedup and 2
; stacked services (police AND fire within range) is noticeable.
EMERGENCY_RADIUS        = 10
EMERGENCY_BONUS_STEP    = 60
; Legacy aliases kept so any existing comments / debug code still resolves.
POLICE_RADIUS           = EMERGENCY_RADIUS
POLICE_BONUS_STEP       = EMERGENCY_BONUS_STEP

; --- Traffic ---
; Per road-cell traffic level (0..TRAFFIC_LEVEL_MAX), recomputed at the
; monthly tick by traffic_recompute (counts R + C + I origins within
; TRAFFIC_RADIUS Manhattan cells of each road cell, clamped). The render
; path reads it from Attic to vary the animated-car phase threshold so
; busy corridors animate cars more often than rural roads.
;
; Zones perceive their local traffic by sampling the road cells immediately
; adjacent to their footprint -- a 3x3 zone with all 4 cardinal road sides
; busy "feels" max traffic. zad_zone_traffic in [0..TRAFFIC_LEVEL_MAX]
; folds into a per-cell threshold penalty (slower zone development). Active
; population/dev decay is left disabled for now by setting the decay threshold
; equal to the visual max; compact starter cities saturate level 4 too easily.
TRAFFIC_RADIUS          = 8     ; Manhattan; each in-range origin adds 1 to level
TRAFFIC_LEVEL_MAX       = 4     ; matches TRAFFIC_ROAD_PHASE_COUNT in the renderer
TRAFFIC_PENALTY_STEP    = 15    ; threshold add per zone-traffic level
TRAFFIC_DECAY_LEVEL     = TRAFFIC_LEVEL_MAX ; decay only above current max (disabled)
POP_DECAY_PER_MONTH     = 25    ; pop lost per month for an over-trafficked R zone
COM_DECAY_PER_MONTH     = 30    ; dev lost per month for an over-trafficked C zone
IND_DECAY_PER_MONTH     = 30    ; dev lost per month for an over-trafficked I zone

; --- Pollution ---
; Each industrial zone within POLLUTION_RADIUS Manhattan cells of a residential
; zone counts as a pollution source for that R zone. Beyond
; POLLUTION_GRACE such sources, the residential zone's per-cell thresholds
; receive POLLUTION_PENALTY_STEP added per extra source -- so a few I zones
; nearby is fine ("light industrial neighborhood"), but a wall of them across
; the street pushes the high-threshold cells (edges / center) past
; ZONE_POP_MAX, leaving the R zone permanently sparse.
POLLUTION_RADIUS         = 20
POLLUTION_GRACE          = 1
POLLUTION_PENALTY_STEP   = 50
; Per-cell development thresholds live in thresh_house_*/thresh_apt_* below.
; Each of the 9 cells in a zone has its own pair of (house, apartment)
; thresholds, so the zone develops gradually -- one cell at a time -- as
; pop grows, instead of flipping all 9 cells at a single zone-wide threshold.

POP_ROW       = 1               ; first status-strip row, under FUNDS row 0
POP_COL_ICON  = 33              ; logical col of the doubled icon (phys 66-67)
POP_X         = 68              ; thin "1,234,567", physical 68..77 (as the funds)


;---------------------------------------------------------------------------------------
; Public API
;---------------------------------------------------------------------------------------

population_init:
        lda #0
        sta population
        sta population+1
        sta population+2
        sta zone_org_count
        sta commercial_count
        sta industrial_count
        sta police_count
        sta firestation_count
        lda #1
        sta pop_display_dirty
        rts

; Add the residential zone at (zone_org_x, zone_org_y) to the registry, with
; initial pop 0. No-op silently if the registry is full. Caller is cps_zone
; right after a successful residential placement.
population_register_residential:
        ldx zone_org_count
        cpx #ZONE_POP_MAX_COUNT
        bcs _prr_full
        lda zone_org_x
        sta zone_org_x_arr,x
        lda zone_org_y
        sta zone_org_y_arr,x
        lda #0
        sta zone_pop_lo_arr,x
        sta zone_pop_hi_arr,x
        ; Per-zone random seed: XOR a few uncorrelated runtime values. This is
        ; the only "randomness" source in the development model -- it varies
        ; with when (clock_frames) and where (zone_org_*) the player drops the
        ; zone, so no two zones get identical per-cell jitter patterns.
        lda clock_frames
        eor clock_frames+1
        eor zone_org_x
        eor zone_org_y
        sta zone_rand_arr,x
        inc zone_org_count
        ; New zone starts at pop 0, so the total is unchanged -- no display
        ; refresh needed. Growth will mark dirty at the next monthly tick.
_prr_full:
        rts

; Remove the zone whose origin matches (road_cx, road_cy). Caller is the
; bulldoze single-cell path right after deciding the cell is a residential
; origin. Swap-and-pop the entry, then re-sum the total.
population_unregister_residential:
        ldx #0
_pur_loop:
        cpx zone_org_count
        bcs _pur_done                  ; not found -> defensive no-op
        lda zone_org_x_arr,x
        cmp road_cx
        bne _pur_next
        lda zone_org_y_arr,x
        cmp road_cy
        bne _pur_next
        ; Match at X. Swap-and-pop: if X isn't already the last slot, copy
        ; the (old) last entry over X, then drop the count.
        stx pop_tmp_idx                ; save match slot for the copy
        ldy zone_org_count
        dey                            ; Y = old last index (= count - 1)
        cpy pop_tmp_idx
        beq _pur_just_drop             ; match was last -> nothing to move
        ; Copy entry[Y] -> entry[X]. X still holds the match index.
        lda zone_org_x_arr,y
        sta zone_org_x_arr,x
        lda zone_org_y_arr,y
        sta zone_org_y_arr,x
        lda zone_pop_lo_arr,y
        sta zone_pop_lo_arr,x
        lda zone_pop_hi_arr,y
        sta zone_pop_hi_arr,x
        lda zone_rand_arr,y
        sta zone_rand_arr,x
_pur_just_drop:
        dec zone_org_count
        jsr population_recompute_total
        lda #1
        sta pop_display_dirty
_pur_done:
        rts
_pur_next:
        inx
        bra _pur_loop

; --- Commercial / industrial workplace registries -------------------------------
; Parallel position arrays so the monthly tick can compute, for each R zone,
; the Manhattan distance to the nearest workplace. Same swap-and-pop pattern
; as the residential registry; no per-zone state beyond position.

; Caller (cps_zone after a successful C placement) has zone_org_x/y set to the
; C zone's TL origin. Push it onto the array, bump the count.
population_register_commercial:
        ldx commercial_count
        cpx #ZONE_POP_MAX_COUNT
        bcs _prc_full
        lda zone_org_x
        sta commercial_org_x_arr,x
        lda zone_org_y
        sta commercial_org_y_arr,x
        lda #0
        sta commercial_dev_lo_arr,x
        sta commercial_dev_hi_arr,x
        lda clock_frames
        eor clock_frames+1
        eor zone_org_x
        eor zone_org_y
        sta commercial_rand_arr,x
        inc commercial_count
_prc_full:
        rts

; Caller (single-cell bulldoze of a C origin) leaves the origin coords in
; (road_cx, road_cy). Find the match by coords, swap-and-pop.
population_unregister_commercial:
        ldx #0
_puc_loop:
        cpx commercial_count
        bcs _puc_done
        lda commercial_org_x_arr,x
        cmp road_cx
        bne _puc_next
        lda commercial_org_y_arr,x
        cmp road_cy
        bne _puc_next
        ; Match at X. Move the (old) last entry into this slot if it isn't
        ; already the last, then drop the count.
        stx pop_tmp_idx
        ldy commercial_count
        dey
        cpy pop_tmp_idx
        beq _puc_drop
        lda commercial_org_x_arr,y
        sta commercial_org_x_arr,x
        lda commercial_org_y_arr,y
        sta commercial_org_y_arr,x
        lda commercial_dev_lo_arr,y
        sta commercial_dev_lo_arr,x
        lda commercial_dev_hi_arr,y
        sta commercial_dev_hi_arr,x
        lda commercial_rand_arr,y
        sta commercial_rand_arr,x
_puc_drop:
        dec commercial_count
_puc_done:
        rts
_puc_next:
        inx
        bra _puc_loop

; Police HQ registry helpers. Called from structures.asm via the
; STRUCT_FLAG_IS_POLICE flag. zone_org_x/y is set by cps_structure (place)
; and structure_demolish_at_cell (origin compute), so both read from there.
population_register_police:
        ldx police_count
        cpx #SERVICE_MAX_COUNT
        bcs _prp_full
        lda zone_org_x
        sta police_org_x_arr,x
        lda zone_org_y
        sta police_org_y_arr,x
        inc police_count
_prp_full:
        rts

population_unregister_police:
        ldx #0
_pup_loop:
        cpx police_count
        bcs _pup_done
        lda police_org_x_arr,x
        cmp zone_org_x
        bne _pup_next
        lda police_org_y_arr,x
        cmp zone_org_y
        bne _pup_next
        stx pop_tmp_idx
        ldy police_count
        dey
        cpy pop_tmp_idx
        beq _pup_drop
        lda police_org_x_arr,y
        sta police_org_x_arr,x
        lda police_org_y_arr,y
        sta police_org_y_arr,x
_pup_drop:
        dec police_count
_pup_done:
        rts
_pup_next:
        inx
        bra _pup_loop

; Fire-department registry helpers. Mirror image of the police pair; called
; from structures.asm via STRUCT_FLAG_IS_FIRESTATION at place/demolish time.
; zone_org_x/y is set by cps_structure / structure_demolish_at_cell, so both
; read from there.
population_register_firestation:
        ldx firestation_count
        cpx #SERVICE_MAX_COUNT
        bcs _prf_full
        lda zone_org_x
        sta firestation_org_x_arr,x
        lda zone_org_y
        sta firestation_org_y_arr,x
        inc firestation_count
_prf_full:
        rts

population_unregister_firestation:
        ldx #0
_puf_loop:
        cpx firestation_count
        bcs _puf_done
        lda firestation_org_x_arr,x
        cmp zone_org_x
        bne _puf_next
        lda firestation_org_y_arr,x
        cmp zone_org_y
        bne _puf_next
        stx pop_tmp_idx
        ldy firestation_count
        dey
        cpy pop_tmp_idx
        beq _puf_drop
        lda firestation_org_x_arr,y
        sta firestation_org_x_arr,x
        lda firestation_org_y_arr,y
        sta firestation_org_y_arr,x
_puf_drop:
        dec firestation_count
_puf_done:
        rts
_puf_next:
        inx
        bra _puf_loop

population_register_industrial:
        ldx industrial_count
        cpx #ZONE_POP_MAX_COUNT
        bcs _pri_full
        lda zone_org_x
        sta industrial_org_x_arr,x
        lda zone_org_y
        sta industrial_org_y_arr,x
        lda #0
        sta industrial_dev_lo_arr,x
        sta industrial_dev_hi_arr,x
        ; Per-zone random seed -- same source style as residential, so each
        ; placed zone gets a unique-feeling per-cell development pattern.
        lda clock_frames
        eor clock_frames+1
        eor zone_org_x
        eor zone_org_y
        sta industrial_rand_arr,x
        inc industrial_count
_pri_full:
        rts

population_unregister_industrial:
        ldx #0
_pui_loop:
        cpx industrial_count
        bcs _pui_done
        lda industrial_org_x_arr,x
        cmp road_cx
        bne _pui_next
        lda industrial_org_y_arr,x
        cmp road_cy
        bne _pui_next
        stx pop_tmp_idx
        ldy industrial_count
        dey
        cpy pop_tmp_idx
        beq _pui_drop
        lda industrial_org_x_arr,y
        sta industrial_org_x_arr,x
        lda industrial_org_y_arr,y
        sta industrial_org_y_arr,x
        lda industrial_dev_lo_arr,y
        sta industrial_dev_lo_arr,x
        lda industrial_dev_hi_arr,y
        sta industrial_dev_hi_arr,x
        lda industrial_rand_arr,y
        sta industrial_rand_arr,x
_pui_drop:
        dec industrial_count
_pui_done:
        rts
_pui_next:
        inx
        bra _pui_loop

; Month-end zone passes (clock.asm phases, the lowram fix-up hook): they run
; from the ovr-zones overlay (zone_growth.asm).
; Y = ZN_* entry, A / X = its arguments: stream ovr-zones in and jump to the
; entry (it returns to our caller). It keeps no state, so no write-back.
        .cerror (OVR_WINDOW_ADDR & $FF) != 0, "zones_call patches only the jump's low byte"
zones_call:
        sty _zc_jmp+1
        sta zc_a
        stx zc_x
        ldx #OVL_ZONES
        jsr ovl_load
        lda zc_a
        ldx zc_x
_zc_jmp:
        jmp OVR_WINDOW_ADDR
zc_a:           .byte 0
zc_x:           .byte 0

; Called once per frame from app_loop. Redraws the readout iff dirty.
population_update:
        lda pop_display_dirty
        beq _pu_done
        lda #0
        sta pop_display_dirty
        jmp population_render
_pu_done:
        rts

;---------------------------------------------------------------------------------------
; Growth helpers
;---------------------------------------------------------------------------------------

; Check whether the cell at (pop_tmp_cx, pop_tmp_cy) is marked powered in the
; Attic power-flood result. Carry SET = powered, CLEAR = not. Clobbers
; city_ptr_x/y, MAP_PTR, A, Z.
;
; power_ptr_into_map reuses city_ptr_lo/hi from the most recent city_cell_ptr
; call (see power.asm), so we have to jsr city_cell_ptr first to seed the
; offset. (Mirrors the blink_update pattern in render.asm.)
is_zone_powered_at_tmp:
        lda pop_tmp_cx
        sta city_ptr_x
        lda pop_tmp_cy
        sta city_ptr_y
        jsr city_cell_ptr
        jsr power_ptr_into_map
        ldz #0
        lda [MAP_PTR],z
        beq _izp_no
        sec
        rts
_izp_no:
        clc
        rts

; Compute a 4-bit road-side mask for the 3x3 zone at (pop_tmp_cx, pop_tmp_cy).
; Each bit is set iff that side has at least one road cell along its 3-cell
; perimeter row/column. Stored in zad_road_mask; carry SET iff any bit is set
; (used by the monthly-tick gate "no road -> no growth").
;
; Bit layout: bit 3 = N, bit 2 = E, bit 1 = S, bit 0 = W.
; Same layout as side_mask_for_offset below; (offset_mask AND zad_road_mask)
; tells you whether a given cell of the zone touches any road side.
compute_road_side_mask:
        lda #0
        sta zad_road_mask
        ; --- North row: y = cy - 1, x in [cx, cx+2] ---
        lda pop_tmp_cy
        beq _crsm_skip_n               ; y == 0 -> no north row
        sec
        sbc #1
        sta ira_y
        lda pop_tmp_cx
        sta ira_x
        ldy #3
_crsm_n_loop:
        jsr ira_check_cell
        bcs _crsm_set_n
        inc ira_x
        dey
        bne _crsm_n_loop
        bra _crsm_skip_n
_crsm_set_n:
        lda zad_road_mask
        ora #$08                       ; bit 3 = N
        sta zad_road_mask
_crsm_skip_n:
        ; --- South row: y = cy + 3, x in [cx, cx+2] ---
        lda pop_tmp_cy
        clc
        adc #3
        cmp #CELL_ROWS
        bcs _crsm_skip_s
        sta ira_y
        lda pop_tmp_cx
        sta ira_x
        ldy #3
_crsm_s_loop:
        jsr ira_check_cell
        bcs _crsm_set_s
        inc ira_x
        dey
        bne _crsm_s_loop
        bra _crsm_skip_s
_crsm_set_s:
        lda zad_road_mask
        ora #$02                       ; bit 1 = S
        sta zad_road_mask
_crsm_skip_s:
        ; --- West column: x = cx - 1, y in [cy, cy+2] ---
        lda pop_tmp_cx
        beq _crsm_skip_w
        sec
        sbc #1
        sta ira_x
        lda pop_tmp_cy
        sta ira_y
        ldy #3
_crsm_w_loop:
        jsr ira_check_cell
        bcs _crsm_set_w
        inc ira_y
        dey
        bne _crsm_w_loop
        bra _crsm_skip_w
_crsm_set_w:
        lda zad_road_mask
        ora #$01                       ; bit 0 = W
        sta zad_road_mask
_crsm_skip_w:
        ; --- East column: x = cx + 3, y in [cy, cy+2] ---
        lda pop_tmp_cx
        clc
        adc #3
        cmp #CELL_COLS
        bcs _crsm_done
        sta ira_x
        lda pop_tmp_cy
        sta ira_y
        ldy #3
_crsm_e_loop:
        jsr ira_check_cell
        bcs _crsm_set_e
        inc ira_y
        dey
        bne _crsm_e_loop
        bra _crsm_done
_crsm_set_e:
        lda zad_road_mask
        ora #$04                       ; bit 2 = E
        sta zad_road_mask
_crsm_done:
        lda zad_road_mask
        beq _crsm_no
        sec
        rts
_crsm_no:
        clc
        rts

; Read the cell at (ira_x, ira_y); carry SET if it's a road cell or a
; rail+road crossing.
ira_check_cell:
        lda ira_x
        sta city_ptr_x
        lda ira_y
        sta city_ptr_y
        jsr city_cell_ptr
        ldz #0
        lda [MAP_PTR],z
        cmp #ROAD_CELL_FIRST
        bcc _icc_check_rail_road
        cmp #ROAD_CELL_LAST+1
        bcc _icc_yes
_icc_check_rail_road:
        cmp #RAIL_CELL_H_ROAD
        beq _icc_yes
        cmp #RAIL_CELL_V_ROAD
        beq _icc_yes
        clc
        rts
_icc_yes:
        sec
        rts

; Set MAP_PTR to point at the Attic traffic-level cell at (city_ptr_x,
; city_ptr_y). Assumes city_ptr_lo/hi are already set (call after
; city_cell_ptr or whenever city_ptr_lo/hi are current). Clobbers A.
traffic_ptr_into_map:
        clc
        lda #<ATTIC_TRAFFIC_PHYS
        adc city_ptr_lo
        sta MAP_PTR
        lda #>ATTIC_TRAFFIC_PHYS
        adc city_ptr_hi
        sta MAP_PTR+1
        lda #`ATTIC_TRAFFIC_PHYS
        adc #0
        sta MAP_PTR+2
        lda #(ATTIC_TRAFFIC_PHYS >> 24)
        adc #0
        sta MAP_PTR+3
        rts

; Clear the entire traffic-level array (one DMA fill over the 48,000 bytes,
; which mirror the map's offsets).
traffic_init:
        lda #$00
        sta $D707
        .byte $80, $00              ; src MB (unused by fill)
        .byte $81, ATTIC_TRAFFIC_MB
        .byte $00                   ; end of option list
        .byte $03                   ; FILL
        .word CELL_MAP_SIZE
        .byte $00, $00              ; fill byte 0
        .byte $00
        .word ATTIC_TRAFFIC_ADDR
        .byte ATTIC_TRAFFIC_BANK
        .byte $00
        .word $0000
        rts

; (offset -> dx, dy) for the 3x3 layout above.
offset_to_dx:    .byte 0, 1, 2, 0, 1, 2, 0, 1, 2
offset_to_dy:    .byte 0, 0, 0, 1, 1, 1, 2, 2, 2

; population = sum(zone_pop[0..zone_org_count-1]). 24-bit result.
population_recompute_total:
        lda #0
        sta population
        sta population+1
        sta population+2
        ldx #0
_prt_loop:
        cpx zone_org_count
        bcs _prt_done
        clc
        lda population
        adc zone_pop_lo_arr,x
        sta population
        lda population+1
        adc zone_pop_hi_arr,x
        sta population+1
        lda population+2
        adc #0
        sta population+2
        inx
        bra _prt_loop
_prt_done:
        rts

;---------------------------------------------------------------------------------------
; Render the icon + 7-digit count on row POP_ROW. Idempotent. Status-row tile
; (UI_TILE_STATUS_LIGHT) fills positions blanked by leading-zero suppression.
;---------------------------------------------------------------------------------------

population_render:
        jsr pop_to_digits

        ; Human silhouette icon (col 30). POP_ICON_CHAR > 255, so route through
        ; set_fcm_char16: caller pre-sets snc_char_hi, passes low byte in A.
        lda #>POP_ICON_CHAR
        sta snc_char_hi
        lda #<POP_ICON_CHAR
        ldx #POP_COL_ICON
        ldy #POP_ROW
        jsr set_fcm_char16
        lda #<pop_digits
        sta tn_src
        lda #>pop_digits
        sta tn_src+1
        lda #ST_PANEL_NAVY
        sta text_style
        lda #$A0                    ; no prefix
        ldx #POP_X
        ldy #POP_ROW
        jsr text_num7
        lda #ST_PANEL
        sta text_style
        rts

;---------------------------------------------------------------------------------------
; Internal: convert `population` (24-bit) to pop_digits[0..6] (millions..units).
;---------------------------------------------------------------------------------------

pop_to_digits:
        lda population
        sta pd_work
        lda population+1
        sta pd_work+1
        lda population+2
        sta pd_work+2
        ldx #0
_ptd_loop:
        lda #0
        sta pd_count
_ptd_sub:
        lda pd_work
        cmp pd_powers_lo,x
        lda pd_work+1
        sbc pd_powers_hi,x
        lda pd_work+2
        sbc pd_powers_up,x
        bcc _ptd_next
        sec
        lda pd_work
        sbc pd_powers_lo,x
        sta pd_work
        lda pd_work+1
        sbc pd_powers_hi,x
        sta pd_work+1
        lda pd_work+2
        sbc pd_powers_up,x
        sta pd_work+2
        inc pd_count
        jmp _ptd_sub
_ptd_next:
        lda pd_count
        sta pop_digits,x
        inx
        cpx #7
        bne _ptd_loop
        rts

pd_powers_lo:  .byte $40,$A0,$10,$E8,$64,$0A,$01
pd_powers_hi:  .byte $42,$86,$27,$03,$00,$00,$00
pd_powers_up:  .byte $0F,$01,$00,$00,$00,$00,$00

; --- state ---
population:                     ; 24-bit running total
        .byte 0, 0, 0
pop_display_dirty:              ; nonzero -> redraw next frame
        .byte 0

; Zone registry: parallel arrays. Sized to ZONE_POP_MAX_COUNT (255).
zone_org_count:                 ; 0..ZONE_POP_MAX_COUNT
        .byte 0
zone_org_x_arr:
        .fill ZONE_POP_MAX_COUNT, 0
zone_org_y_arr:
        .fill ZONE_POP_MAX_COUNT, 0
zone_pop_lo_arr:
        .fill ZONE_POP_MAX_COUNT, 0
zone_pop_hi_arr:
        .fill ZONE_POP_MAX_COUNT, 0
zone_rand_arr:                  ; per-zone random seed (drives per-cell jitter)
        .fill ZONE_POP_MAX_COUNT, 0

commercial_count:               ; # placed commercial zones, for has-jobs check
        .byte 0
industrial_count:               ; # placed industrial zones, for has-jobs check
        .byte 0

; Commercial / industrial origin positions, parallel to commercial_count and
; industrial_count. Each capped at ZONE_POP_MAX_COUNT (255 entries).
commercial_org_x_arr:
        .fill ZONE_POP_MAX_COUNT, 0
commercial_org_y_arr:
        .fill ZONE_POP_MAX_COUNT, 0
industrial_org_x_arr:
        .fill ZONE_POP_MAX_COUNT, 0
industrial_org_y_arr:
        .fill ZONE_POP_MAX_COUNT, 0
industrial_dev_lo_arr:          ; 16-bit per-zone industrial dev level
        .fill ZONE_POP_MAX_COUNT, 0
industrial_dev_hi_arr:
        .fill ZONE_POP_MAX_COUNT, 0
industrial_rand_arr:            ; per-zone random seed (jitter source)
        .fill ZONE_POP_MAX_COUNT, 0
commercial_dev_lo_arr:          ; 16-bit per-zone commercial dev level
        .fill ZONE_POP_MAX_COUNT, 0
commercial_dev_hi_arr:
        .fill ZONE_POP_MAX_COUNT, 0
commercial_rand_arr:            ; per-zone random seed (jitter source)
        .fill ZONE_POP_MAX_COUNT, 0

; Police HQ registry: origin positions of every placed police structure.
; Maintained by population_register_police / population_unregister_police,
; which structures.asm calls via the STRUCT_FLAG_IS_POLICE flag at place /
; demolish time. Read by count_nearby_emergency_at_tmp.
police_count:
        .byte 0
police_org_x_arr:
        .fill SERVICE_MAX_COUNT, 0
police_org_y_arr:
        .fill SERVICE_MAX_COUNT, 0

; Fire-department HQ registry: identical shape to police, maintained via the
; STRUCT_FLAG_IS_FIRESTATION flag. count_nearby_emergency_at_tmp scans both.
firestation_count:
        .byte 0
firestation_org_x_arr:
        .fill SERVICE_MAX_COUNT, 0
firestation_org_y_arr:
        .fill SERVICE_MAX_COUNT, 0

; --- scratch ---
pop_tmp:                        ; 16-bit clamp scratch (zone_grow_x)
        .byte 0, 0
pop_tmp_idx:                    ; saved zone index across helper calls
        .byte 0
pop_tmp_cx:                     ; current zone's origin (monthly tick)
        .byte 0
pop_tmp_cy:
        .byte 0
pop_has_jobs_cache:             ; pre-computed once per monthly tick
        .byte 0
ira_x:                          ; perimeter scan position
        .byte 0
ira_y:
        .byte 0
; zone_apply_development_state scratch.
zad_road_mask:                  ; 4 bits: which sides of this zone have roads
        .byte 0
pd_work:                        ; pop_to_digits 24-bit working copy
        .byte 0, 0, 0
pd_count:
        .byte 0
pop_digits:
        .fill 7, 0
