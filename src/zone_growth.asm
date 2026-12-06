;=======================================================================================
; Monthly zone passes: residential / industrial / commercial growth and the
; traffic recompute. Assembled into the ovr-zones overlay (overlays/ovr-zones.asm),
; not into the main program: they run only from the month-end phases
; (clock.asm, through lowram zones_call) and from the after-load fix-up, so the
; ~3 KB they take is free for the zone registries in resident RAM.
;
; The registries, the gate helpers other overlays call by address
; (is_zone_powered_at_tmp, compute_road_side_mask), traffic_ptr_into_map /
; traffic_init, offset_to_dx/dy and the tuning constants stay in
; population.asm; this file reads them through the main label file.
;=======================================================================================

; Saturating +1 on a news.asm problem counter (zones failing a growth gate).
NEWS_GATE_COUNT .macro counter
        lda \counter
        cmp #$FF
        beq +
        inc \counter
+
.endmacro

; ---- monthly zone passes (from population.asm) ----
; Called from clock_tick on month rollover. For each registered zone, if
; powered + has-jobs + road-adjacent, add POP_GROWTH_PER_MONTH (clamped).
; Re-sum the total at the end and mark display dirty.
; Residential pass of the month end (clock.asm runs traffic, land value and
; demand as earlier steps; pop_has_jobs_cache is set with the traffic step).
; The three passes are sliced (clock.asm): each starts at ct_resume, and once
; frame_time_left says the frame is used up it hands the next index back
; through ct_slice_again and carries on next frame. A finished pass leaves
; ct_resume at 0 for the next one.
population_res_tick:
        ldx ct_resume
_pmt_loop:
        jsr mouse_latch
        cpx zone_org_count
        bcs _pmt_sum
        stx pop_tmp_idx
        lda zone_org_x_arr,x
        sta pop_tmp_cx
        lda zone_org_y_arr,x
        sta pop_tmp_cy

        jsr is_zone_powered_at_tmp
        bcc _pmt_unpowered
        lda pop_has_jobs_cache
        beq _pmt_next
        ; compute_road_side_mask both gates ("no road -> no growth", via carry)
        ; AND leaves the 4-bit mask in zad_road_mask for the per-cell evolution
        ; in zone_apply_development_state to read.
        jsr compute_road_side_mask
        bcc _pmt_noroad
        ; Distance to nearest workplace. Closer R zones develop faster (lower
        ; threshold contribution) AND more (high-threshold cells like the
        ; center stay below the density cap). Far zones effectively never grow
        ; their inner cells.
        jsr compute_zone_distance_to_workplace
        ; Count police+fire HQs within EMERGENCY_RADIUS; the per-cell apply
        ; subtracts a bonus from each cell's effective threshold so a zone
        ; near emergency services develops faster.
        jsr count_nearby_emergency_at_tmp
        ; Sample traffic on roads adjacent to the zone footprint. High
        ; level slows growth via a per-cell threshold penalty AND, above
        ; TRAFFIC_DECAY_LEVEL, flips zone_grow_x to subtract instead of
        ; add (people leaving). Same shape for C and I in their own ticks.
        jsr count_zone_traffic_at_tmp

        ldx pop_tmp_idx
        jsr zone_grow_x
        bra _pmt_next
_pmt_unpowered:
        #NEWS_GATE_COUNT news_unpowered
        bra _pmt_next
_pmt_noroad:
        #NEWS_GATE_COUNT news_noroad
_pmt_next:
        ldx pop_tmp_idx
        inx
        cpx zone_org_count
        bcs _pmt_sum
        jsr frame_time_left
        bcs _pmt_loop
        txa
        jmp ct_slice_again          ; more next frame
_pmt_sum:
        lda #0
        sta ct_resume
        jsr population_recompute_total
        lda #1
        sta pop_display_dirty
        ; The industrial pass is the next month-end step. I zones grow on the
        ; same gate (powered + road) but with no distance / pollution checks.
        rts

industrial_monthly_tick:
        ldx ct_resume
_imt_loop:
        jsr mouse_latch
        cpx industrial_count
        bcs _imt_done
        stx pop_tmp_idx
        lda industrial_org_x_arr,x
        sta pop_tmp_cx
        lda industrial_org_y_arr,x
        sta pop_tmp_cy

        jsr is_zone_powered_at_tmp
        bcc _imt_unpowered
        jsr compute_road_side_mask     ; gates AND populates zad_road_mask
        bcc _imt_noroad
        ; Emergency-services bonus applies to industrial zones too -- a fire
        ; HQ near a factory district speeds factory build-out.
        jsr count_nearby_emergency_at_tmp
        jsr count_zone_traffic_at_tmp

        ldx pop_tmp_idx
        jsr industrial_grow_x
        bra _imt_next
_imt_unpowered:
        #NEWS_GATE_COUNT news_unpowered
        bra _imt_next
_imt_noroad:
        #NEWS_GATE_COUNT news_noroad
_imt_next:
        ldx pop_tmp_idx
        inx
        cpx industrial_count
        bcs _imt_done
        jsr frame_time_left
        bcs _imt_loop
        txa
        jmp ct_slice_again          ; more next frame
_imt_done:
        lda #0
        sta ct_resume
        rts                             ; commercial is the next month-end step

; Grow industrial zone X by IND_GROWTH_PER_MONTH (held to the density cap),
; then apply the per-cell development pass against the new dev level.
; X must be preserved; zad_road_mask must already be set by the caller.
; Decays by IND_DECAY_PER_MONTH (clamped at 0) when zad_zone_traffic exceeds
; TRAFFIC_DECAY_LEVEL -- factories with truck routes jammed solid stop
; expanding and gradually wind down.
industrial_grow_x:
        lda zad_zone_traffic
        cmp #TRAFFIC_DECAY_LEVEL+1
        bcs _ig_decay
        lda #IND_GROWTH_PER_MONTH
        ldy #ZONE_KIND_IND
        jsr lv_growth_scale         ; crime / demand (landvalue.asm); industry pays no tax yet
        bcs _ig_decay
        ldy industrial_dev_lo_arr,x
        sty zcc_old
        ldy industrial_dev_hi_arr,x
        sty zcc_old+1
        jsr zone_grow_capped
        bra _ig_store
_ig_decay:
        sec
        lda industrial_dev_lo_arr,x
        sbc #<IND_DECAY_PER_MONTH
        sta pop_tmp
        lda industrial_dev_hi_arr,x
        sbc #>IND_DECAY_PER_MONTH
        sta pop_tmp+1
        bcs _ig_store
        lda #0
        sta pop_tmp
        sta pop_tmp+1
        bra _ig_store
_ig_store:
        lda pop_tmp
        sta industrial_dev_lo_arr,x
        lda pop_tmp+1
        sta industrial_dev_hi_arr,x
        jmp industrial_apply_development_state


; Compute the Manhattan distance from the R zone at (pop_tmp_cx, pop_tmp_cy)
; to the nearest C or I origin. Result in zad_distance (capped at 255). If
; no workplaces exist the result is left at 255 -- but the monthly tick's
; has-jobs gate skips growth entirely in that case.
;
; Cost: ~20 cycles per workplace * (commercial_count + industrial_count) per
; R zone. At full caps (128 R x 128 C + 128 I) this is ~80,000 cycles per
; monthly tick = ~2 ms at 40 MHz. Comfortably cheap.
compute_zone_distance_to_workplace:
        lda #$FF
        sta zad_distance
        lda #0
        sta zad_nearby_ind
        ; --- scan commercial origins ---
        ldy commercial_count
        beq _cdtw_check_ind
_cdtw_c_loop:
        dey
        lda commercial_org_x_arr,y
        sta cdw_dx
        lda commercial_org_y_arr,y
        sta cdw_dy
        jsr cdw_distance_then_min
        cpy #0
        bne _cdtw_c_loop
_cdtw_check_ind:
        ldy industrial_count
        beq _cdtw_done
_cdtw_i_loop:
        dey
        lda industrial_org_x_arr,y
        sta cdw_dx
        lda industrial_org_y_arr,y
        sta cdw_dy
        jsr cdw_distance_then_min
        ; Pollution: cdw_d holds the Manhattan distance just computed; bump
        ; the nearby counter if this I zone sits within POLLUTION_RADIUS.
        lda cdw_d
        cmp #POLLUTION_RADIUS+1
        bcs _cdtw_i_far
        inc zad_nearby_ind
_cdtw_i_far:
        cpy #0
        bne _cdtw_i_loop
_cdtw_done:
        rts

; cdw_dx, cdw_dy hold a workplace origin. Compute Manhattan distance from
; the R zone at (pop_tmp_cx, pop_tmp_cy), clamp to 255, store min into
; zad_distance. Preserves Y (the workplace-loop counter).
cdw_distance_then_min:
        sty cdw_y_save              ; dedicated slot -- pop_tmp_idx belongs to
                                    ; population_monthly_tick as the R-zone index
                                    ; and must NOT be clobbered here.
        ; |dx| = abs(pop_tmp_cx - cdw_dx)
        lda pop_tmp_cx
        sec
        sbc cdw_dx
        bcs _cdwm_dx_pos
        eor #$FF
        clc
        adc #1
_cdwm_dx_pos:
        sta cdw_dx                 ; reuse slot for |dx|
        ; |dy| = abs(pop_tmp_cy - cdw_dy)
        lda pop_tmp_cy
        sec
        sbc cdw_dy
        bcs _cdwm_dy_pos
        eor #$FF
        clc
        adc #1
_cdwm_dy_pos:
        sta cdw_dy                 ; reuse slot for |dy|
        ; d = |dx| + |dy|, clamp 8-bit
        clc
        lda cdw_dx
        adc cdw_dy
        bcc _cdwm_no_clamp
        lda #$FF
_cdwm_no_clamp:
        sta cdw_d
        ; zad_distance = min(zad_distance, d)
        cmp zad_distance
        bcs _cdwm_done
        sta zad_distance
_cdwm_done:
        ldy cdw_y_save
        rts

; Pre-compute zad_emergency_total_lo/hi = zad_nearby_emergency *
; EMERGENCY_BONUS_STEP. Called once per zone at the top of each
; *_apply_development_state so the per-cell threshold loop can subtract a
; single 16-bit value instead of running its own counter loop. Clobbers A, X.
precompute_emergency_total:
        lda #0
        sta zad_emergency_total_lo
        sta zad_emergency_total_hi
        ldx zad_nearby_emergency
        beq _pet_done
_pet_loop:
        clc
        lda zad_emergency_total_lo
        adc #EMERGENCY_BONUS_STEP
        sta zad_emergency_total_lo
        lda zad_emergency_total_hi
        adc #0
        sta zad_emergency_total_hi
        dex
        bne _pet_loop
_pet_done:
        rts

; Subtract the precomputed emergency bonus (zad_emergency_total_lo/hi) from
; a 16-bit threshold pair (lo, hi) in scratch, clamping the result at zero.
; Used per-cell so a zone near a police/fire HQ crosses each cell's threshold
; sooner. Macro form so the target address is resolved at assemble time --
; the callers want zad_eff_h_lo/hi and zad_eff_a_lo/hi, both known up-front.
; Anonymous labels (+/-) are unique per macro expansion, so calling this
; multiple times in the same scope is safe.
EMERGENCY_BONUS_SUB .macro lo_addr, hi_addr
        sec
        lda \lo_addr
        sbc zad_emergency_total_lo
        sta pop_tmp
        lda \hi_addr
        sbc zad_emergency_total_hi
        bcc +
        sta \hi_addr
        lda pop_tmp
        sta \lo_addr
        bra ++
+
        lda #0
        sta \lo_addr
        sta \hi_addr
+
.endmacro

; Grow zone X by POP_GROWTH_PER_MONTH adjusted by the residential tax rate
; (clamped at the density cap), then run the per-cell development pass. X must be
; preserved by caller. zad_road_mask is expected to be set (the monthly tick
; calls compute_road_side_mask first).
; Above TRAFFIC_DECAY_LEVEL the zone DECAYS instead -- POP_DECAY_PER_MONTH
; subtracted (clamped at 0) so people gradually leave the over-trafficked
; block. The display dirty flag is set in either case so the readout
; refreshes for changed totals.
zone_grow_x:
        lda zad_zone_traffic
        cmp #TRAFFIC_DECAY_LEVEL+1
        bcs _zg_decay
        lda #POP_GROWTH_PER_MONTH
        ldy finance_res_tax_rate
        jsr tax_adjust_growth_amount
        ldy #ZONE_KIND_RES
        jsr lv_growth_scale         ; land value / crime / pollution / demand (landvalue.asm)
        bcs _zg_decay
        ldy zone_pop_lo_arr,x
        sty zcc_old
        ldy zone_pop_hi_arr,x
        sty zcc_old+1
        jsr zone_grow_capped        ; + growth, held to the zone's density cap
        bra _zg_store
_zg_decay:
        ; Subtract POP_DECAY_PER_MONTH; clamp at 0 on borrow-out so a zone
        ; that's already empty doesn't wrap around into a huge value.
        sec
        lda zone_pop_lo_arr,x
        sbc #<POP_DECAY_PER_MONTH
        sta pop_tmp
        lda zone_pop_hi_arr,x
        sbc #>POP_DECAY_PER_MONTH
        sta pop_tmp+1
        bcs _zg_store               ; no borrow -> result valid
        lda #0                       ; clamp to zero
        sta pop_tmp
        sta pop_tmp+1
        bra _zg_store
_zg_store:
        lda pop_tmp
        sta zone_pop_lo_arr,x
        lda pop_tmp+1
        sta zone_pop_hi_arr,x
        jmp zone_apply_development_state

; Return a tax-adjusted monthly growth amount.
;
; In:  A = neutral/base growth amount, Y = tax rate.
; Out: A = adjusted growth amount, clamped at 0..255.
; Clobbers Y and pop_tax_growth_amount; preserves X.
tax_adjust_growth_amount:
        sta pop_tax_growth_amount
        cpy #TAX_NEUTRAL_RATE
        beq _tag_done
        bcc _tag_boost
_tag_slow:
        lda pop_tax_growth_amount
        beq _tag_done
        cmp #TAX_GROWTH_STEP
        bcs _tag_sub_step
        lda #0
        sta pop_tax_growth_amount
        bra _tag_done
_tag_sub_step:
        sec
        sbc #TAX_GROWTH_STEP
        sta pop_tax_growth_amount
        dey
        cpy #TAX_NEUTRAL_RATE
        bne _tag_slow
        bra _tag_done
_tag_boost:
        clc
        lda pop_tax_growth_amount
        adc #TAX_GROWTH_STEP
        bcc _tag_boost_store
        lda #$FF
_tag_boost_store:
        sta pop_tax_growth_amount
        iny
        cpy #TAX_NEUTRAL_RATE
        bne _tag_boost
_tag_done:
        lda pop_tax_growth_amount
        rts

;---------------------------------------------------------------------------------------
; Per-cell development pass for zone X.
;
; For each of the 9 cells in the 3x3 zone, compute the target cell value
; (empty plot / house / apartment) from:
;   * the base threshold for that cell offset (perimeter cells are easier than
;     the center, so the zone develops outward),
;   * a per-zone, per-cell jitter (zone_rand[X] XOR offset_jitter[offset]) so
;     no two zones develop in the same fixed pattern,
;   * a 1/2 threshold halving when the cell's side touches a road
;     (zad_road_mask).
;
; If the target differs from the current cell value, write it. After scanning
; all 9 cells, redraw the 4 covering tiles iff anything changed.
;
; In:  X = zone index, zad_road_mask = side-mask for this zone.
; Out: per-cell map cells updated, tiles redrawn if needed. X preserved.
;---------------------------------------------------------------------------------------
zone_apply_development_state:
        stx pop_tmp_idx
        lda zone_pop_lo_arr,x
        sta zad_pop_lo
        lda zone_pop_hi_arr,x
        sta zad_pop_hi
        lda zone_rand_arr,x
        sta zad_rand
        lda #0
        sta zad_changed
        sta zad_built
        jsr precompute_emergency_total
        jsr precompute_traffic_penalty

        ; Pre-compute distance bonus (zad_distance << 3) as 16-bit so we can
        ; add it to each cell's base threshold below. zad_distance is 0..255,
        ; so the bonus is 0..2040 -- enough to push far cells well past
        ; the density cap, naturally gating their development without a hard cap.
        lda #0
        sta zad_dist_hi
        lda zad_distance
        asl
        rol zad_dist_hi
        asl
        rol zad_dist_hi
        asl
        rol zad_dist_hi
        sta zad_dist_lo

        ; Pollution bonus: zad_nearby_ind tells how many industrial origins are
        ; within POLLUTION_RADIUS of this R zone. The first POLLUTION_GRACE
        ; sources are free; each one above the grace adds
        ; POLLUTION_PENALTY_STEP to every cell's threshold, on top of the
        ; distance bonus. Adds to zad_dist_lo/hi so the existing per-cell
        ; threshold math doesn't change.
        lda zad_nearby_ind
        cmp #POLLUTION_GRACE+1
        bcc _zad_no_pollution
        sec
        sbc #POLLUTION_GRACE       ; surplus = nearby - GRACE (>= 1 here)
_zad_pollute_loop:
        pha
        clc
        lda zad_dist_lo
        adc #POLLUTION_PENALTY_STEP
        sta zad_dist_lo
        lda zad_dist_hi
        adc #0
        sta zad_dist_hi
        pla
        sec
        sbc #1
        bne _zad_pollute_loop
_zad_no_pollution:

        ldy #0
_zad_loop:
        cpy #9
        bcs _zad_loop_done
        sty zad_offset

        ; --- compute effective house threshold for this offset ---
        ; jitter = (zad_rand XOR offset_jitter[offset]) AND $1F   (0..31)
        lda zad_rand
        eor offset_jitter,y
        and #$1F
        sta zad_jitter
        ; eff_h = base_h[offset] + jitter + (distance << 2)
        ;   - jitter (0..31): per-cell variation so two zones don't match
        ;   - distance bonus: closer-to-work zones develop earlier; far zones
        ;     can push their high-threshold cells (center, edges) past
        ;     the density cap so they never develop
        clc
        lda thresh_house_lo,y
        adc zad_jitter
        sta zad_eff_h_lo
        lda thresh_house_hi,y
        adc #0
        sta zad_eff_h_hi
        clc
        lda zad_eff_h_lo
        adc zad_dist_lo
        sta zad_eff_h_lo
        lda zad_eff_h_hi
        adc zad_dist_hi
        sta zad_eff_h_hi
        ; eff_a: same shape for the apartment threshold
        clc
        lda thresh_apt_lo,y
        adc zad_jitter
        sta zad_eff_a_lo
        lda thresh_apt_hi,y
        adc #0
        sta zad_eff_a_hi
        clc
        lda zad_eff_a_lo
        adc zad_dist_lo
        sta zad_eff_a_lo
        lda zad_eff_a_hi
        adc zad_dist_hi
        sta zad_eff_a_hi

        ; --- road bonus: if this cell touches a roaded side, halve both
        ; thresholds (one right-shift). side_mask_for_offset[offset] tells
        ; which sides this cell belongs to (corner = 2, edge = 1, center = 0
        ; sides), zad_road_mask tells which sides have roads.
        lda side_mask_for_offset,y
        and zad_road_mask
        beq _zad_no_road_bonus
        lsr zad_eff_h_hi
        ror zad_eff_h_lo
        lsr zad_eff_a_hi
        ror zad_eff_a_lo
_zad_no_road_bonus:
        ; --- emergency-services bonus: each nearby police+fire HQ subtracts
        ; EMERGENCY_BONUS_STEP from both thresholds (clamped at 0), so a zone
        ; in coverage develops past house AND apartment tiers sooner.
        #EMERGENCY_BONUS_SUB zad_eff_h_lo, zad_eff_h_hi
        #EMERGENCY_BONUS_SUB zad_eff_a_lo, zad_eff_a_hi
        ; --- traffic penalty: each level of perceived traffic adds
        ; TRAFFIC_PENALTY_STEP to both thresholds. High traffic raises the
        ; bar for "people want to live here" faster than the road / police
        ; bonuses can compensate, so cells gradually downgrade even before
        ; pop decay kicks in at TRAFFIC_DECAY_LEVEL.
        #TRAFFIC_PENALTY_ADD zad_eff_h_lo, zad_eff_h_hi
        #TRAFFIC_PENALTY_ADD zad_eff_a_lo, zad_eff_a_hi

        ; --- pick target stage from zone_pop vs effective thresholds ---
        ; Compare pop >= eff_a ?
        lda zad_pop_hi
        cmp zad_eff_a_hi
        bcc _zad_pick_house
        bne _zad_pick_apt
        lda zad_pop_lo
        cmp zad_eff_a_lo
        bcs _zad_pick_apt
_zad_pick_house:
        ; pop >= eff_h ?
        lda zad_pop_hi
        cmp zad_eff_h_hi
        bcc _zad_pick_empty
        bne _zad_pick_house_yes
        lda zad_pop_lo
        cmp zad_eff_h_lo
        bcc _zad_pick_empty
_zad_pick_house_yes:
        inc zad_built                ; at least one cell got a roof this pass
        lda #RES_HOUSE_CELL_FIRST
        bra _zad_have_target
_zad_pick_apt:
        inc zad_built
        lda #APT_CELL_FIRST
        bra _zad_have_target
_zad_pick_empty:
        lda #ZONE_CELL_FIRST
_zad_have_target:
        clc
        adc zad_offset
        sta zad_target

        ; --- read current cell at (zone_org + dx, dy); rewrite if changed ---
        ldy zad_offset
        ldx pop_tmp_idx
        clc
        lda zone_org_x_arr,x
        adc offset_to_dx,y
        sta city_ptr_x
        clc
        lda zone_org_y_arr,x
        adc offset_to_dy,y
        sta city_ptr_y
        jsr city_cell_ptr
        ldz #0
        lda [MAP_PTR],z
        cmp zad_target
        beq _zad_next
        lda zad_target
        sta [MAP_PTR],z
        inc zad_changed
_zad_next:
        ldy zad_offset
        iny
        bra _zad_loop

_zad_loop_done:
        ; Seed-house guarantee: if nobody crossed the house threshold this
        ; pass but the zone has at least one resident, force the NW corner
        ; (offset 0 -- the lowest base threshold) into a starter house. Without
        ; this, a zone far from any C/I origin sits with hundreds of residents
        ; and zero rendered buildings because distance bonus * jitter pushes
        ; every cell's effective threshold past the current zone pop.
        lda zad_built
        bne _zad_seed_done
        lda zad_pop_lo
        ora zad_pop_hi
        beq _zad_seed_done
        ldx pop_tmp_idx
        lda zone_org_x_arr,x
        sta city_ptr_x
        lda zone_org_y_arr,x
        sta city_ptr_y
        jsr city_cell_ptr
        ldz #0
        lda #RES_HOUSE_CELL_FIRST
        sta [MAP_PTR],z
        inc zad_changed
_zad_seed_done:
        lda zad_changed
        beq _zad_render_done
        ; Redraw the 4 tiles covering the 3x3 footprint, by hitting the 4
        ; corner cells. render_redraw_cell_tile clobbers city_ptr_*; re-seed
        ; from the registry each time. (Same pattern as cps_zone.)
        ldx pop_tmp_idx
        lda zone_org_x_arr,x
        sta city_ptr_x
        lda zone_org_y_arr,x
        sta city_ptr_y
        jsr render_redraw_cell_tile
        ldx pop_tmp_idx
        lda zone_org_x_arr,x
        clc
        adc #ZONE_SIZE-1
        sta city_ptr_x
        lda zone_org_y_arr,x
        sta city_ptr_y
        jsr render_redraw_cell_tile
        ldx pop_tmp_idx
        lda zone_org_x_arr,x
        sta city_ptr_x
        lda zone_org_y_arr,x
        clc
        adc #ZONE_SIZE-1
        sta city_ptr_y
        jsr render_redraw_cell_tile
        ldx pop_tmp_idx
        lda zone_org_x_arr,x
        clc
        adc #ZONE_SIZE-1
        sta city_ptr_x
        lda zone_org_y_arr,x
        clc
        adc #ZONE_SIZE-1
        sta city_ptr_y
        jsr render_redraw_cell_tile
_zad_render_done:
        rts

;---------------------------------------------------------------------------------------
; Industrial per-cell development pass. Single tier (empty -> heavy) so the
; threshold math only needs the house thresholds; reuses jitter, road bonus,
; and the offset_to_dx/dy tables. No distance / pollution bonuses -- industry
; doesn't care about being near anything.
;
; In:  X = industrial zone index, zad_road_mask = side-mask for this zone.
;---------------------------------------------------------------------------------------
industrial_apply_development_state:
        stx pop_tmp_idx
        lda industrial_dev_lo_arr,x
        sta zad_pop_lo
        lda industrial_dev_hi_arr,x
        sta zad_pop_hi
        lda industrial_rand_arr,x
        sta zad_rand
        lda #0
        sta zad_changed
        sta zad_built
        jsr precompute_emergency_total
        jsr precompute_traffic_penalty

        ldy #0
_iad_loop:
        cpy #9
        bcs _iad_loop_done
        sty zad_offset

        lda zad_rand
        eor offset_jitter,y
        and #$1F
        sta zad_jitter

        clc
        lda thresh_house_lo,y
        adc zad_jitter
        sta zad_eff_h_lo
        lda thresh_house_hi,y
        adc #0
        sta zad_eff_h_hi

        lda side_mask_for_offset,y
        and zad_road_mask
        beq _iad_no_road_bonus
        lsr zad_eff_h_hi
        ror zad_eff_h_lo
_iad_no_road_bonus:
        ; Emergency-services bonus -- same shape as R: each nearby HQ
        ; subtracts EMERGENCY_BONUS_STEP from the effective threshold so an
        ; industrial zone in coverage develops to heavy industrial sooner.
        #EMERGENCY_BONUS_SUB zad_eff_h_lo, zad_eff_h_hi
        #TRAFFIC_PENALTY_ADD zad_eff_h_lo, zad_eff_h_hi

        ; Pick target: dev >= eff_h -> heavy, else empty.
        lda zad_pop_hi
        cmp zad_eff_h_hi
        bcc _iad_pick_empty
        bne _iad_pick_heavy
        lda zad_pop_lo
        cmp zad_eff_h_lo
        bcc _iad_pick_empty
_iad_pick_heavy:
        lda #IND_HEAVY_CELL_FIRST
        bra _iad_have_target
_iad_pick_empty:
        ; Empty industrial origin = ZONE_CELL_FIRST + 18 (offset 0 within
        ; the I block of the zone-cell range); + zad_offset for the cell.
        lda #ZONE_CELL_FIRST + 18
_iad_have_target:
        clc
        adc zad_offset
        sta zad_target

        ldy zad_offset
        ldx pop_tmp_idx
        clc
        lda industrial_org_x_arr,x
        adc offset_to_dx,y
        sta city_ptr_x
        clc
        lda industrial_org_y_arr,x
        adc offset_to_dy,y
        sta city_ptr_y
        jsr city_cell_ptr
        ldz #0
        lda [MAP_PTR],z
        cmp zad_target
        beq _iad_next
        lda zad_target
        sta [MAP_PTR],z
        inc zad_changed
_iad_next:
        ldy zad_offset
        iny
        bra _iad_loop

_iad_loop_done:
        lda zad_changed
        beq _iad_render_done
        ldx pop_tmp_idx
        lda industrial_org_x_arr,x
        sta city_ptr_x
        lda industrial_org_y_arr,x
        sta city_ptr_y
        jsr render_redraw_cell_tile
        ldx pop_tmp_idx
        lda industrial_org_x_arr,x
        clc
        adc #ZONE_SIZE-1
        sta city_ptr_x
        lda industrial_org_y_arr,x
        sta city_ptr_y
        jsr render_redraw_cell_tile
        ldx pop_tmp_idx
        lda industrial_org_x_arr,x
        sta city_ptr_x
        lda industrial_org_y_arr,x
        clc
        adc #ZONE_SIZE-1
        sta city_ptr_y
        jsr render_redraw_cell_tile
        ldx pop_tmp_idx
        lda industrial_org_x_arr,x
        clc
        adc #ZONE_SIZE-1
        sta city_ptr_x
        lda industrial_org_y_arr,x
        clc
        adc #ZONE_SIZE-1
        sta city_ptr_y
        jsr render_redraw_cell_tile
_iad_render_done:
        rts

;---------------------------------------------------------------------------------------
; Commercial monthly pass: same gates as industrial (powered + road) plus a
; "has residents anywhere?" check -- without people the shops have no
; customers. Bonuses applied per cell:
;   * Distance to nearest R origin       -> further = slower (zad_distance << 3
;                                            added to threshold, same as R<->jobs).
;   * Police HQs within POLICE_RADIUS    -> each subtracts POLICE_BONUS_STEP from
;                                            the distance bonus (clamped at 0).
;---------------------------------------------------------------------------------------
commercial_monthly_tick:
        ; Population gate: don't even start the loop unless the city has at
        ; least MIN_POP_FOR_COMMERCIAL people in residence. population is
        ; 24-bit; any nonzero high byte means we're well past 50, and only
        ; the low byte matters otherwise.
        lda population+2
        bne _cmt_pop_ok
        lda population+1
        bne _cmt_pop_ok
        lda population
        cmp #MIN_POP_FOR_COMMERCIAL
        bcc _cmt_done
_cmt_pop_ok:
        ldx ct_resume
_cmt_loop:
        jsr mouse_latch
        cpx commercial_count
        bcs _cmt_done
        stx pop_tmp_idx
        lda commercial_org_x_arr,x
        sta pop_tmp_cx
        lda commercial_org_y_arr,x
        sta pop_tmp_cy

        jsr is_zone_powered_at_tmp
        bcc _cmt_unpowered
        jsr compute_road_side_mask
        bcc _cmt_noroad

        jsr compute_commercial_distance_and_emergency
        jsr count_zone_traffic_at_tmp
        ldx pop_tmp_idx
        jsr commercial_grow_x
        bra _cmt_next
_cmt_unpowered:
        #NEWS_GATE_COUNT news_unpowered
        bra _cmt_next
_cmt_noroad:
        #NEWS_GATE_COUNT news_noroad
_cmt_next:
        ldx pop_tmp_idx
        inx
        cpx commercial_count
        bcs _cmt_done
        jsr frame_time_left
        bcs _cmt_loop
        txa
        jmp ct_slice_again          ; more next frame
_cmt_done:
        lda #0
        sta ct_resume
        rts

; Grow commercial zone X by COM_GROWTH_PER_MONTH adjusted by the commercial tax
; rate (held to the density cap), then run the per-cell development pass. Decays by COM_DECAY_PER_MONTH
; (clamped at 0) when zad_zone_traffic exceeds TRAFFIC_DECAY_LEVEL --
; shops shutter when their street gets too congested for foot traffic.
commercial_grow_x:
        lda zad_zone_traffic
        cmp #TRAFFIC_DECAY_LEVEL+1
        bcs _cg_decay
        lda #COM_GROWTH_PER_MONTH
        ldy finance_com_tax_rate
        jsr tax_adjust_growth_amount
        ldy #ZONE_KIND_COM
        jsr lv_growth_scale         ; land value / crime / demand (landvalue.asm)
        bcs _cg_decay
        ldy commercial_dev_lo_arr,x
        sty zcc_old
        ldy commercial_dev_hi_arr,x
        sty zcc_old+1
        jsr zone_grow_capped
        bra _cg_store
_cg_decay:
        sec
        lda commercial_dev_lo_arr,x
        sbc #<COM_DECAY_PER_MONTH
        sta pop_tmp
        lda commercial_dev_hi_arr,x
        sbc #>COM_DECAY_PER_MONTH
        sta pop_tmp+1
        bcs _cg_store
        lda #0
        sta pop_tmp
        sta pop_tmp+1
        bra _cg_store
_cg_store:
        lda pop_tmp
        sta commercial_dev_lo_arr,x
        lda pop_tmp+1
        sta commercial_dev_hi_arr,x
        jmp commercial_apply_development_state

; For the current C zone at (pop_tmp_cx, pop_tmp_cy):
;   * zad_distance       = min Manhattan distance to any R origin (clamped 255)
;   * zad_nearby_emergency = count of police+fire origins within EMERGENCY_RADIUS
; Same per-iteration cost as compute_zone_distance_to_workplace but pointed
; at a different pair of arrays.
compute_commercial_distance_and_emergency:
        lda #$FF
        sta zad_distance
        ; --- distance to nearest R ---
        ldy zone_org_count
        beq _ccde_count_emergency
_ccde_r_loop:
        dey
        lda zone_org_x_arr,y
        sta cdw_dx
        lda zone_org_y_arr,y
        sta cdw_dy
        jsr cdw_distance_then_min
        cpy #0
        bne _ccde_r_loop
_ccde_count_emergency:
        jmp count_nearby_emergency_at_tmp

; Count emergency-service HQs (police + fire) within EMERGENCY_RADIUS Manhattan
; cells of the zone at (pop_tmp_cx, pop_tmp_cy). Result in zad_nearby_emergency.
; Shared by the R, C, and I monthly ticks so every zone type sees the same bonus.
count_nearby_emergency_at_tmp:
        lda #0
        sta zad_nearby_emergency
        ; --- police HQs ---
        ldy police_count
        beq _cne_check_fire
_cne_p_loop:
        dey
        lda police_org_x_arr,y
        sta cdw_dx
        lda police_org_y_arr,y
        sta cdw_dy
        jsr cdw_distance_only
        lda cdw_d
        cmp #EMERGENCY_RADIUS+1
        bcs _cne_p_far
        inc zad_nearby_emergency
_cne_p_far:
        cpy #0
        bne _cne_p_loop
_cne_check_fire:
        ; --- fire HQs (same scan, different arrays) ---
        ldy firestation_count
        beq _cne_done
_cne_f_loop:
        dey
        lda firestation_org_x_arr,y
        sta cdw_dx
        lda firestation_org_y_arr,y
        sta cdw_dy
        jsr cdw_distance_only
        lda cdw_d
        cmp #EMERGENCY_RADIUS+1
        bcs _cne_f_far
        inc zad_nearby_emergency
_cne_f_far:
        cpy #0
        bne _cne_f_loop
_cne_done:
        rts

;---------------------------------------------------------------------------------------
; Traffic system.
;
; traffic_init  -- zero the Attic traffic-level array. Called once from
;                  city_init. The array is only meaningful after traffic_
;                  recompute has populated it; zeroing means "no traffic
;                  anywhere yet" so the road animation degrades gracefully
;                  to plain (empty) roads on the very first frame.
;
; traffic_recompute -- walk every cell of the world map. For each road cell
;                  (ROAD_CELL_FIRST..LAST), count the R + C + I zone origins
;                  within TRAFFIC_RADIUS Manhattan cells; clamp at
;                  TRAFFIC_LEVEL_MAX; write to the Attic traffic array.
;                  Non-road cells are written 0 so the renderer can read
;                  the same byte for any cell without a type check.
;
; count_zone_traffic_at_tmp -- sample the perimeter of the 3x3 zone at
;                  (pop_tmp_cx, pop_tmp_cy); take the max traffic_level
;                  found on any adjacent road cell into zad_zone_traffic.
;                  Same role as count_nearby_emergency_at_tmp.
;---------------------------------------------------------------------------------------

; traffic_level for every road cell = the number of active R / C / I origins
; within TRAFFIC_RADIUS Manhattan cells, clamped at TRAFFIC_LEVEL_MAX; every
; other cell is 0. Built by scattering instead of gathering: each active origin
; adds 1 to the road cells in its radius diamond (about 145 cells), so the cost
; is zones x 145 rather than road cells x zones (which was ~6M instructions a
; month on METROPOLIS). The counts go into a scratch copy and replace the live
; array in one DMA at the end, so the renderer never sees a half-built month.
; Same values as the gather: a count clamped at the cap equals increments that
; stop at the cap.
;
; Month-end steps (clock.asm, ZN_TRAFFIC with A = step):
;   0 clear the scratch + residential, 1 commercial, 2 industrial, 3 commit.
; Activity gates as before: residents > 0 for R, development > 0 for C / I.
; traffic_recompute runs all four steps to the end (after a load); the
; month end runs them sliced (clock.asm): steps 0..2 stop at the frame
; deadline with the number of origins left in ct_resume.
traffic_recompute:
        lda #0
        sta ct_resume
        sta tsc_step
-       lda tsc_step
        jsr traffic_step
        lda ct_again
        beq +
        lda #0
        sta ct_again
        bra -                       ; not finished: carry on
+       inc tsc_step
        lda tsc_step
        cmp #4
        bne -
        rts

traffic_step:
        cmp #1
        beq _tst_com
        cmp #2
        beq _tst_ind
        cmp #3
        beq _tst_commit
        ; step 0: clear the scratch (first slice only), then residential
        lda ct_resume
        bne _tst_res
        lda #$00
        sta $D707
        .byte $80, $00              ; src MB (unused by fill)
        .byte $81, ATTIC_TRAFFIC_NEW_MB
        .byte $00                   ; end of option list
        .byte $03                   ; FILL
        .word CELL_MAP_SIZE
        .byte $00, $00              ; fill byte 0
        .byte $00
        .word ATTIC_TRAFFIC_NEW_ADDR
        .byte ATTIC_TRAFFIC_NEW_BANK
        .byte $00
        .word $0000
_tst_res:
        ldy ct_resume               ; origins left from the last slice
        bne _tsr_loop
        ldy zone_org_count
        beq _tst_done
_tsr_loop:
        dey
        lda zone_pop_lo_arr,y       ; activity gate: residents
        ora zone_pop_hi_arr,y
        beq _tsr_next
        lda zone_org_x_arr,y
        ldx zone_org_y_arr,y
        jsr traffic_scatter
_tsr_next:
        cpy #0
        beq _tst_done
        jsr frame_time_left
        bcs _tsr_loop
        tya
        jmp ct_slice_again          ; Y origins left, next frame
_tst_done:
        lda #0
        sta ct_resume
        rts
_tst_com:
        ldy ct_resume
        bne _tsc_loop
        ldy commercial_count
        beq _tst_done
_tsc_loop:
        dey
        lda commercial_dev_lo_arr,y ; activity gate: the shop has opened
        ora commercial_dev_hi_arr,y
        beq _tsc_next
        lda commercial_org_x_arr,y
        ldx commercial_org_y_arr,y
        jsr traffic_scatter
_tsc_next:
        cpy #0
        beq _tst_done
        jsr frame_time_left
        bcs _tsc_loop
        tya
        jmp ct_slice_again
_tst_ind:
        ldy ct_resume
        bne _tsi_loop
        ldy industrial_count
        beq _tst_done
_tsi_loop:
        dey
        lda industrial_dev_lo_arr,y ; activity gate: the factory has workers
        ora industrial_dev_hi_arr,y
        beq _tsi_next
        lda industrial_org_x_arr,y
        ldx industrial_org_y_arr,y
        jsr traffic_scatter
_tsi_next:
        cpy #0
        beq _tst_done
        jsr frame_time_left
        bcs _tsi_loop
        tya
        jmp ct_slice_again
_tst_commit:                        ; scratch -> live traffic array
        lda #$00
        sta $D707
        .byte $80, ATTIC_TRAFFIC_NEW_MB
        .byte $81, ATTIC_TRAFFIC_MB
        .byte $00                   ; end of option list
        .byte $00                   ; COPY
        .word CELL_MAP_SIZE
        .word ATTIC_TRAFFIC_NEW_ADDR
        .byte ATTIC_TRAFFIC_NEW_BANK
        .word ATTIC_TRAFFIC_ADDR
        .byte ATTIC_TRAFFIC_BANK
        .byte $00
        .word $0000
        rts

; A = origin x, X = origin y: add 1 (up to TRAFFIC_LEVEL_MAX) to every road
; cell within TRAFFIC_RADIUS Manhattan cells, in the scratch array. Rows are
; oy-R..oy+R clipped to the map; row y covers ox-w..ox+w with w = R - |y-oy|.
; The map and the scratch share 16-bit offsets and differ only in MAP_PTR+2.
; Preserves Y.
traffic_scatter:
        sta tsc_ox
        stx tsc_oy
        sty tsc_ysave
        jsr mouse_latch             ; a press during the step still counts
        lda tsc_oy
        sec
        sbc #TRAFFIC_RADIUS
        bcs +
        lda #0
+       sta tsc_y
        lda tsc_oy
        clc
        adc #TRAFFIC_RADIUS
        cmp #CELL_ROWS
        bcc +
        lda #CELL_ROWS - 1
+       sta tsc_yend
_tsc_row:
        lda tsc_y                   ; w = R - |y - oy|
        sec
        sbc tsc_oy
        bcs +
        eor #$FF                    ; (carry clear here: +1 below negates)
        adc #1
+       sta tsc_w
        lda #TRAFFIC_RADIUS
        sec
        sbc tsc_w
        sta tsc_w
        lda tsc_ox                  ; x0 = max(ox - w, 0)
        sec
        sbc tsc_w
        bcs +
        lda #0
+       sta city_ptr_x
        lda tsc_ox                  ; x1 = min(ox + w, CELL_COLS - 1)
        clc
        adc tsc_w
        cmp #CELL_COLS
        bcc +
        lda #CELL_COLS - 1
+       sec
        sbc city_ptr_x
        sta tsc_zlast               ; Z runs 0 .. x1 - x0
        lda tsc_y
        sta city_ptr_y
        jsr city_cell_ptr           ; MAP_PTR -> the map at (x0, y)
        ldz #0
_tsc_cell:
        lda [MAP_PTR],z
        cmp #ROAD_CELL_FIRST
        bcc _tsc_skip
        cmp #ROAD_CELL_LAST+1
        bcs _tsc_skip
        lda #`ATTIC_TRAFFIC_NEW_PHYS
        sta MAP_PTR+2
        lda [MAP_PTR],z
        cmp #TRAFFIC_LEVEL_MAX
        bcs +
        inc a
        sta [MAP_PTR],z
+       lda #`ATTIC_MAP_PHYS
        sta MAP_PTR+2
_tsc_skip:
        cpz tsc_zlast
        beq _tsc_row_done
        inz
        bra _tsc_cell
_tsc_row_done:
        lda tsc_y
        cmp tsc_yend
        beq _tsc_done
        inc tsc_y
        bra _tsc_row
_tsc_done:
        ldy tsc_ysave
        rts
        .cerror (ATTIC_TRAFFIC_NEW_PHYS ^ ATTIC_MAP_PHYS) & $FF00FFFF != 0, "traffic scratch / map must differ only in byte 2"
        .cerror ATTIC_TRAFFIC_NEW_PHYS != (ATTIC_TRAFFIC_NEW_MB << 20) + (ATTIC_TRAFFIC_NEW_BANK << 16) + ATTIC_TRAFFIC_NEW_ADDR, "traffic scratch address fields disagree"
        .cerror TRAFFIC_RADIUS * 2 + 1 > 255, "traffic_scatter: a row must fit in Z"

; For the zone at (pop_tmp_cx, pop_tmp_cy), scan the cells immediately
; surrounding the 3x3 footprint (an outer 5x5 ring minus the zone itself).
; Take the MAX traffic_level seen on any adjacent cell into zad_zone_traffic.
; "Max" so a single bordering busy road causes the whole zone to feel it --
; matches how a real busy-side-street ruins one block of housing even if
; the others sides are quiet.
count_zone_traffic_at_tmp:
        lda #0
        sta czt_level
        lda #$FF                    ; -1: start one cell northwest of origin
        sta czt_dy
_czt_row:
        lda #$FF
        sta czt_dx
_czt_col:
        ; Skip cells INSIDE the zone footprint (dx in 0..2 AND dy in 0..2).
        lda czt_dx
        cmp #3
        bcs _czt_outside            ; dx >= 3 -> outside footprint to the east
        ; dx in $FF (-1), 0, 1, 2: 0/1/2 are inside on x; -1 is outside
        cmp #0
        bcc _czt_outside            ; dx == $FF
        ; dx in 0..2 here -- check dy too
        lda czt_dy
        cmp #3
        bcs _czt_outside
        cmp #0
        bcc _czt_outside
        ; (dx,dy) both 0..2 -> inside the zone, skip.
        bra _czt_next
_czt_outside:
        ; Build absolute cell coords. Skip if off map. czt_dx/dy are -1..3
        ; with -1 encoded as $FF, so the only underflow case is base=0+$FF=$FF;
        ; that lands as A=255, which the bcs CELL_COLS test below already
        ; rejects. Don't gate on the post-ADC carry -- a normal in-bounds add
        ; like base+0 leaves carry clear and that previously skipped the cell.
        clc
        lda pop_tmp_cx
        adc czt_dx
        cmp #CELL_COLS
        bcs _czt_next               ; off east edge (or -1 underflow from x=0)
        sta city_ptr_x
        clc
        lda pop_tmp_cy
        adc czt_dy
        cmp #CELL_ROWS
        bcs _czt_next
        sta city_ptr_y
        ; Read traffic_level at this cell.
        jsr city_cell_ptr
        jsr traffic_ptr_into_map
        ldz #0
        lda [MAP_PTR],z
        cmp czt_level
        bcc _czt_next               ; not higher than current max
        sta czt_level
_czt_next:
        inc czt_dx
        lda czt_dx
        cmp #4                       ; dx range: -1, 0, 1, 2, 3 -- 5 values
        bne _czt_col
        inc czt_dy
        lda czt_dy
        cmp #4
        bne _czt_row
        lda czt_level
        sta zad_zone_traffic
        rts

; Precompute zad_traffic_penalty_lo/hi = zad_zone_traffic *
; TRAFFIC_PENALTY_STEP, so each cell's apply loop can add a single 16-bit
; constant to its effective threshold instead of looping. Mirrors
; precompute_emergency_total.
precompute_traffic_penalty:
        lda #0
        sta zad_traffic_penalty_lo
        sta zad_traffic_penalty_hi
        ldx zad_zone_traffic
        beq _ptp_done
_ptp_loop:
        clc
        lda zad_traffic_penalty_lo
        adc #TRAFFIC_PENALTY_STEP
        sta zad_traffic_penalty_lo
        lda zad_traffic_penalty_hi
        adc #0
        sta zad_traffic_penalty_hi
        dex
        bne _ptp_loop
_ptp_done:
        rts

; Add the precomputed traffic penalty (zad_traffic_penalty_lo/hi) to the 16-
; bit threshold (lo_addr, hi_addr). Symmetric to EMERGENCY_BONUS_SUB but on
; the addition side. No clamp -- the threshold simply grows out of reach,
; preventing the cell from developing while traffic is high.
TRAFFIC_PENALTY_ADD .macro lo_addr, hi_addr
        clc
        lda \lo_addr
        adc zad_traffic_penalty_lo
        sta \lo_addr
        lda \hi_addr
        adc zad_traffic_penalty_hi
        sta \hi_addr
.endmacro

; cdw_dx, cdw_dy -> Manhattan distance from (pop_tmp_cx, pop_tmp_cy), clamped
; at 255, stored in cdw_d. Like cdw_distance_then_min but no min-of-pair tracking.
; Preserves Y. Used by the emergency-services scan in count_nearby_emergency_at_tmp.
cdw_distance_only:
        sty cdw_y_save
        lda pop_tmp_cx
        sec
        sbc cdw_dx
        bcs _cdo_dx_pos
        eor #$FF
        clc
        adc #1
_cdo_dx_pos:
        sta cdw_dx
        lda pop_tmp_cy
        sec
        sbc cdw_dy
        bcs _cdo_dy_pos
        eor #$FF
        clc
        adc #1
_cdo_dy_pos:
        sta cdw_dy
        clc
        lda cdw_dx
        adc cdw_dy
        bcc _cdo_no_clamp
        lda #$FF
_cdo_no_clamp:
        sta cdw_d
        ldy cdw_y_save
        rts

;---------------------------------------------------------------------------------------
; Commercial per-cell development pass. Single tier (empty -> heavy). Mirrors
; industrial_apply_development_state plus a distance-bonus from the C zone's
; distance to the nearest R, and the shared emergency-services bonus that
; subtracts from each cell's effective threshold (clamped at 0).
;---------------------------------------------------------------------------------------
commercial_apply_development_state:
        stx pop_tmp_idx
        lda commercial_dev_lo_arr,x
        sta zad_pop_lo
        lda commercial_dev_hi_arr,x
        sta zad_pop_hi
        lda commercial_rand_arr,x
        sta zad_rand
        lda #0
        sta zad_changed
        sta zad_built
        jsr precompute_emergency_total
        jsr precompute_traffic_penalty

        ; Distance bonus: zad_distance << 3 as 16-bit -- same shape as R.
        lda #0
        sta zad_dist_hi
        lda zad_distance
        asl
        rol zad_dist_hi
        asl
        rol zad_dist_hi
        asl
        rol zad_dist_hi
        sta zad_dist_lo

        ldy #0
_cad_loop:
        cpy #9
        bcs _cad_loop_done
        sty zad_offset

        lda zad_rand
        eor offset_jitter,y
        and #$1F
        sta zad_jitter

        clc
        lda thresh_house_lo,y
        adc zad_jitter
        sta zad_eff_h_lo
        lda thresh_house_hi,y
        adc #0
        sta zad_eff_h_hi
        clc
        lda zad_eff_h_lo
        adc zad_dist_lo
        sta zad_eff_h_lo
        lda zad_eff_h_hi
        adc zad_dist_hi
        sta zad_eff_h_hi

        lda side_mask_for_offset,y
        and zad_road_mask
        beq _cad_no_road_bonus
        lsr zad_eff_h_hi
        ror zad_eff_h_lo
_cad_no_road_bonus:
        ; Emergency-services bonus: each nearby police+fire HQ subtracts
        ; EMERGENCY_BONUS_STEP from the effective threshold (clamped at 0),
        ; applied AFTER the road halving so the bonus is meaningful even when
        ; the road already halved the threshold.
        #EMERGENCY_BONUS_SUB zad_eff_h_lo, zad_eff_h_hi
        #TRAFFIC_PENALTY_ADD zad_eff_h_lo, zad_eff_h_hi

        lda zad_pop_hi
        cmp zad_eff_h_hi
        bcc _cad_pick_empty
        bne _cad_pick_heavy
        lda zad_pop_lo
        cmp zad_eff_h_lo
        bcc _cad_pick_empty
_cad_pick_heavy:
        inc zad_built
        lda #COM_HEAVY_CELL_FIRST
        bra _cad_have_target
_cad_pick_empty:
        ; Empty C origin = ZONE_CELL_FIRST + 9 (offset 0 of the C block within
        ; the zone-cell range); + zad_offset for the cell.
        lda #ZONE_CELL_FIRST + 9
_cad_have_target:
        clc
        adc zad_offset
        sta zad_target

        ldy zad_offset
        ldx pop_tmp_idx
        clc
        lda commercial_org_x_arr,x
        adc offset_to_dx,y
        sta city_ptr_x
        clc
        lda commercial_org_y_arr,x
        adc offset_to_dy,y
        sta city_ptr_y
        jsr city_cell_ptr
        ldz #0
        lda [MAP_PTR],z
        cmp zad_target
        beq _cad_next
        lda zad_target
        sta [MAP_PTR],z
        inc zad_changed
_cad_next:
        ldy zad_offset
        iny
        bra _cad_loop

_cad_loop_done:
        ; Starter-shop guarantee: if a C zone has begun accumulating
        ; development but traffic/distance penalties keep every cell below its
        ; threshold, show the NW corner as a first small shop. This mirrors the
        ; residential starter-house path so low-tax commercial areas don't look
        ; completely inert for months.
        lda zad_built
        bne _cad_seed_done
        lda zad_pop_lo
        ora zad_pop_hi
        beq _cad_seed_done
        ldx pop_tmp_idx
        lda commercial_org_x_arr,x
        sta city_ptr_x
        lda commercial_org_y_arr,x
        sta city_ptr_y
        jsr city_cell_ptr
        ldz #0
        lda #COM_HEAVY_CELL_FIRST
        sta [MAP_PTR],z
        inc zad_changed
_cad_seed_done:
        lda zad_changed
        beq _cad_render_done
        ldx pop_tmp_idx
        lda commercial_org_x_arr,x
        sta city_ptr_x
        lda commercial_org_y_arr,x
        sta city_ptr_y
        jsr render_redraw_cell_tile
        ldx pop_tmp_idx
        lda commercial_org_x_arr,x
        clc
        adc #ZONE_SIZE-1
        sta city_ptr_x
        lda commercial_org_y_arr,x
        sta city_ptr_y
        jsr render_redraw_cell_tile
        ldx pop_tmp_idx
        lda commercial_org_x_arr,x
        sta city_ptr_x
        lda commercial_org_y_arr,x
        clc
        adc #ZONE_SIZE-1
        sta city_ptr_y
        jsr render_redraw_cell_tile
        ldx pop_tmp_idx
        lda commercial_org_x_arr,x
        clc
        adc #ZONE_SIZE-1
        sta city_ptr_x
        lda commercial_org_y_arr,x
        clc
        adc #ZONE_SIZE-1
        sta city_ptr_y
        jsr render_redraw_cell_tile
_cad_render_done:
        rts

;---------------------------------------------------------------------------------------
; Per-offset development tables. Cell offset layout (row-major, dy*3+dx):
;   0  1  2     NW  N   NE
;   3  4  5      W  C    E
;   6  7  8     SW  S   SE
;
; thresh_house: base pop at which this cell becomes a house. Perimeter cells
; have lower thresholds than the center so the zone develops outward; jitter +
; road bonus + the per-zone random seed give variation per zone.
; thresh_apt:   base pop at which this cell evolves further to an apartment.
;---------------------------------------------------------------------------------------
; offset:            0    1    2    3    4    5    6    7    8
;                   NW   N    NE   W    C    E    SW   S    SE
; corners ~30, edges ~100, center ~250: a gap large enough that with the
; distance bonus (zad_distance << 3 added to every cell's threshold) far
; zones push their edge and center thresholds past the density cap while
; corners can still develop.
thresh_house_lo: .byte 30, 100, 30, 100, 250, 100, 30, 100, 30
thresh_house_hi: .byte  0,   0,  0,   0,   0,   0,  0,   0,  0
; 400 = $0190 -> lo=$90 hi=$01;  600 = $0258 -> lo=$58 hi=$02
thresh_apt_lo:   .byte $90, $90, $90, $90, $58, $90, $90, $90, $90
thresh_apt_hi:   .byte   1,   1,   1,   1,   2,   1,   1,   1,   1


; Which of the 4 zone sides a given cell belongs to. Bits match
; compute_road_side_mask: bit3=N, bit2=E, bit1=S, bit0=W.
; Corners belong to 2 sides; edges to 1; center to none.
;                            NW    N    NE    W     C    E    SW   S    SE
side_mask_for_offset: .byte $09, $08, $0C, $01, $00, $04, $03, $02, $06

; Per-offset jitter bytes XOR'd with zone_rand[X] to give each cell its own
; pseudo-random threshold perturbation within its zone. Hand-picked prime-ish
; values so the 9 perturbations don't collide.
offset_jitter:        .byte $37, $5B, $19, $A3, $7D, $C1, $4F, $2D, $E9


;---------------------------------------------------------------------------------------
; Density tiers. A zone's capacity (residents for R, development for C / I)
; depends on how dense its spot is, the same 0..3 band render.asm zv_char
; uses to pick the building pictures: land value for industry; people density
; + land value / 4 for residential and commercial (the dense core is where the
; land value alone is pulled down by crime and pollution). Low density holds
; houses and small shops, the core holds towers and five times the people.
; A zone above its cap (its band fell) shrinks towards it by
; DENSITY_SHRINK a month.
;---------------------------------------------------------------------------------------
DENSITY_SHRINK          = 40        ; per month, while above the cap

; In: A = this month's (scaled) growth, X = zone index, zcc_old = its value
; now; lvg_kind / lvg_lv / lvg_bx / lvg_by from lv_growth_scale.
; Out: pop_tmp = the new value. Keeps X.
zone_grow_capped:
        clc
        adc zcc_old
        sta pop_tmp
        lda zcc_old+1
        adc #0
        sta pop_tmp+1
        jsr zone_band               ; Y = kind * 4 + band
        lda pop_tmp
        cmp zone_cap_lo,y
        lda pop_tmp+1
        sbc zone_cap_hi,y
        bcc _zgc_done               ; below the cap
        sec                         ; at / over: old - shrink, floored at the cap
        lda zcc_old
        sbc #DENSITY_SHRINK
        sta pop_tmp
        lda zcc_old+1
        sbc #0
        sta pop_tmp+1
        bcc _zgc_cap
        lda pop_tmp
        cmp zone_cap_lo,y
        lda pop_tmp+1
        sbc zone_cap_hi,y
        bcs _zgc_done
_zgc_cap:
        lda zone_cap_lo,y
        sta pop_tmp
        lda zone_cap_hi,y
        sta pop_tmp+1
_zgc_done:
        rts

; Out: Y = lvg_kind * 4 + density band (0..3) of the zone lv_growth_scale just
; read. Keeps X. Uses LYR_P3, Z.
zone_band:
        lda lvg_lv
        ldy lvg_kind
        cpy #ZONE_KIND_IND
        beq _zb_have
        lsr                         ; R / C: people density + land value / 4
        lsr
        sta zcc_val
        lda lvg_by
        phx
        ldx #LYR_DENS
        ldy #LYR_SLOT3
        jsr lyr_row_ptr
        plx
        ldz lvg_bx
        lda [LYR_P3],z
        clc
        adc zcc_val
        bcc _zb_have
        lda #255
_zb_have:
        sta zcc_val
        lda lvg_kind                ; Y = kind * 3 (thresholds), count the band
        asl
        adc lvg_kind
        tay
        lda #0
        sta zcc_band
-       lda zcc_val
        cmp zone_band_thr,y
        bcc +
        iny
        inc zcc_band
        lda zcc_band
        cmp #3
        bcc -
+       lda lvg_kind
        asl
        asl
        ora zcc_band
        tay
        rts

; Band thresholds per kind (R, C, I), as render.asm zv_thr (apartments,
; commercial, industrial), so a zone's capacity grows with its pictures.
zone_band_thr:  .byte 40, 66, 92        ; residential: density + land value / 4
                .byte 40, 66, 92        ; commercial: the same
                .byte 64, 82, 98        ; industrial: land value
; Capacity per kind and band 0..3 (the old fixed cap was 1000 for every zone).
; Homes and shops: low density holds less than before, the core twice as much.
; Industry sits on cheap, dirty land by nature, so its cheapest band keeps the
; old 1000 and good land adds a little: factories do not need downtown.
RC_CAPS = [400, 800, 1300, 2000]
I_CAPS  = [1000, 1150, 1300, 1500]
zone_cap_lo:    .byte <RC_CAPS, <RC_CAPS, <I_CAPS
zone_cap_hi:    .byte >RC_CAPS, >RC_CAPS, >I_CAPS
zcc_old:        .word 0
zcc_val:        .byte 0
zcc_band:       .byte 0

; ---- growth scale (from landvalue.asm) ----
; Scale a zone's monthly growth by land value, crime, pollution and demand.
; In:  A = growth amount (already tax-adjusted), X = zone index,
;      Y = ZONE_KIND_RES / _COM / _IND.
; Out: carry CLEAR -> A = scaled growth amount (0..255);
;      carry SET   -> the zone should decay this month instead of growing.
;      X preserved. Clobbers Y, Z, LYR_P0..P2, MULTIN*.
lv_growth_scale:
        sta lvg_amt
        sty lvg_kind
        stx lvg_x
        ; Block of the zone centre: ((origin+1) >> 2) on both axes.
        cpy #ZONE_KIND_COM
        beq _lgs_com
        bcs _lgs_ind
        lda zone_org_x_arr,x
        sta lvg_bx
        lda zone_org_y_arr,x
        bra _lgs_have_org
_lgs_com:
        lda commercial_org_x_arr,x
        sta lvg_bx
        lda commercial_org_y_arr,x
        bra _lgs_have_org
_lgs_ind:
        lda industrial_org_x_arr,x
        sta lvg_bx
        lda industrial_org_y_arr,x
_lgs_have_org:
        clc
        adc #1
        lsr
        lsr
        clc
        adc #1                      ; padded row
        sta lvg_by
        lda lvg_bx
        clc
        adc #1
        lsr
        lsr
        clc
        adc #1                      ; padded column
        sta lvg_bx
        ; Read land value, crime, pollution for the block.
        lda lvg_by
        ldx #LYR_LV
        ldy #LYR_SLOT0
        jsr lyr_row_ptr
        lda lvg_by
        ldx #LYR_CRIME
        ldy #LYR_SLOT1
        jsr lyr_row_ptr
        lda lvg_by
        ldx #LYR_POLL
        ldy #LYR_SLOT2
        jsr lyr_row_ptr
        ldz lvg_bx
        lda [LYR_P0],z
        sta lvg_lv
        lda [LYR_P1],z
        sta lvg_crime
        lda [LYR_P2],z
        sta lvg_poll

        ; Demand valve for this kind (signed -64..64).
        ldy lvg_kind
        lda demand_res,y
        sta lvg_demand
        ; Strongly unwanted zone type: people / businesses leave.
        bpl _lgs_demand_ok
        cmp #(DEMAND_DECAY_LEVEL+1) & $FF   ; signed: demand <= DEMAND_DECAY_LEVEL (negative)
        bcc _lgs_decay
_lgs_demand_ok:
        ; Decay gates: crime for R and C, pollution for R.
        lda lvg_kind
        cmp #ZONE_KIND_IND
        beq _lgs_quality
        lda lvg_crime
        cmp #LV_CRIME_DECAY
        bcs _lgs_decay
        lda lvg_kind
        bne _lgs_quality            ; commercial: crime only
        lda lvg_poll
        cmp #LV_POLL_DECAY
        bcs _lgs_decay

_lgs_quality:
        ; q (signed 16) by kind, then q >>= 2 and clamp to -32..32.
        lda lvg_kind
        cmp #ZONE_KIND_IND
        bne _lgs_q_rc
        ; I: q = -(crime / 2)
        lda lvg_crime
        lsr
        eor #$FF
        clc
        adc #1
        sta lvg_q
        lda #$FF
        sta lvg_q+1
        lda lvg_q
        bne _lgs_q_shift
        lda #0
        sta lvg_q+1                 ; -(0) is 0, not $FF00
        bra _lgs_q_shift
_lgs_q_rc:
        ; q = lv - LV_NEUTRAL - crime/2  (R also - poll/2)
        sec
        lda lvg_lv
        sbc #LV_NEUTRAL
        sta lvg_q
        lda #0
        sbc #0
        sta lvg_q+1
        lda lvg_crime
        lsr
        sta lvg_tmp
        sec
        lda lvg_q
        sbc lvg_tmp
        sta lvg_q
        lda lvg_q+1
        sbc #0
        sta lvg_q+1
        lda lvg_kind
        bne _lgs_q_shift            ; commercial: no pollution term
        lda lvg_poll
        lsr
        sta lvg_tmp
        sec
        lda lvg_q
        sbc lvg_tmp
        sta lvg_q
        lda lvg_q+1
        sbc #0
        sta lvg_q+1
_lgs_q_shift:
        ; arithmetic >> 2
        lda lvg_q+1
        cmp #$80
        ror lvg_q+1
        ror lvg_q
        lda lvg_q+1
        cmp #$80
        ror lvg_q+1
        ror lvg_q
        ; clamp to -32..32 -> fq = 64 + q (32..96)
        lda lvg_q+1
        bmi _lgs_q_neg
        bne _lgs_q_max
        lda lvg_q
        cmp #33
        bcc _lgs_q_pos_ok
_lgs_q_max:
        lda #32
_lgs_q_pos_ok:
        clc
        adc #64
        bra _lgs_have_fq
_lgs_q_neg:
        cmp #$FF
        bne _lgs_q_min
        lda lvg_q
        cmp #$E0                    ; >= -32 ?
        bcs _lgs_q_neg_ok
_lgs_q_min:
        lda #$E0
_lgs_q_neg_ok:
        clc
        adc #64                     ; 64 + (negative) = 32..63
_lgs_have_fq:
        sta lvg_fq

        ; fd = 64 + demand/2 (32..96)
        lda lvg_demand
        cmp #$80
        ror                         ; arithmetic /2
        clc
        adc #64
        sta lvg_fd

        ; out = amt * fd * fq >> 12, clamped to 255
        lda lvg_amt
        sta MULTINA
        lda #0
        sta MULTINA+1
        sta MULTINA+2
        sta MULTINA+3
        lda lvg_fd
        sta MULTINB
        lda #0
        sta MULTINB+1
        sta MULTINB+2
        sta MULTINB+3
        ; Latch both product bytes before writing MULTINA: MULTOUT follows its
        ; inputs immediately, so a byte-by-byte copy would mix two products.
        ldx MULTOUT+1
        lda MULTOUT
        sta MULTINA
        stx MULTINA+1
        lda lvg_fq
        sta MULTINB
        ; MULTOUT = amt*fd*fq (< 2^24). >> 12 = (byte2:byte1) >> 4.
        lda MULTOUT+1
        sta lvg_tmp
        lda MULTOUT+2
        ldx #4
_lgs_shr:
        lsr
        ror lvg_tmp
        dex
        bne _lgs_shr
        cmp #0
        beq _lgs_out
        lda #$FF
        sta lvg_tmp
_lgs_out:
        lda lvg_tmp
        ldx lvg_x
        clc
        rts
_lgs_decay:
        ldx lvg_x
        sec
        rts

; lv_growth_scale state
lvg_amt:        .byte 0
lvg_kind:       .byte 0
lvg_x:          .byte 0
lvg_bx:         .byte 0
lvg_by:         .byte 0
lvg_lv:         .byte 0
lvg_crime:      .byte 0
lvg_poll:       .byte 0
lvg_demand:     .byte 0
lvg_q:          .word 0
lvg_tmp:        .byte 0
lvg_fq:         .byte 0
lvg_fd:         .byte 0

; zone-pass scratch (from population.asm)
pop_tax_growth_amount:          ; tax-adjusted monthly R/C growth amount
        .byte 0
zad_pop_lo:                     ; cached zone_pop for the current zone
        .byte 0
zad_pop_hi:
        .byte 0
zad_rand:                       ; cached zone_rand for the current zone
        .byte 0
zad_changed:                    ; nonzero -> at least one cell changed; redraw
        .byte 0
zad_built:                      ; nonzero -> at least one cell ended up as
        .byte 0                 ; a house/apt this pass; if pop > 0 and this
                                ; stays 0 the apply path force-seeds the NW
                                ; corner so the very first resident has a roof
zad_offset:                     ; current cell offset 0..8 in the 3x3 loop
        .byte 0
zad_jitter:                     ; per-cell threshold perturbation (0..31)
        .byte 0
zad_eff_h_lo:                   ; effective house threshold for current cell
        .byte 0
zad_eff_h_hi:
        .byte 0
zad_eff_a_lo:                   ; effective apartment threshold for current cell
        .byte 0
zad_eff_a_hi:
        .byte 0
zad_target:                     ; cell value to write
        .byte 0
zad_distance:                   ; Manhattan dist (capped 255) from this R zone
        .byte 0                 ; to the nearest C/I origin
zad_dist_lo:                    ; zad_distance << 2, as 16-bit, for threshold
        .byte 0                 ; bonus math (see zone_apply_development_state)
zad_dist_hi:
        .byte 0
cdw_dx:                         ; compute_zone_distance_to_workplace scratch
        .byte 0
cdw_dy:
        .byte 0
cdw_d:                          ; per-pair Manhattan distance
        .byte 0
cdw_y_save:                     ; Y-register save slot inside cdw_distance_then_min
        .byte 0
zad_nearby_ind:                 ; # of industrial origins within POLLUTION_RADIUS
        .byte 0                 ; of the current R zone (populated by
                                ; compute_zone_distance_to_workplace, consumed
                                ; by zone_apply_development_state)
zad_nearby_emergency:           ; # of emergency-service HQs (police + fire)
        .byte 0                 ; within EMERGENCY_RADIUS of the current zone.
                                ; Populated by count_nearby_emergency_at_tmp
                                ; once per zone in each monthly tick; consumed
                                ; by *_apply_development_state to subtract a
                                ; bonus from each cell's effective threshold.
zad_zone_traffic:               ; perceived traffic level (0..TRAFFIC_LEVEL_MAX)
        .byte 0                 ; on roads adjacent to the current zone.
                                ; Populated by count_zone_traffic_at_tmp;
                                ; consumed by *_apply_development_state for
                                ; the threshold penalty + *_grow_x for decay
                                ; when the level exceeds TRAFFIC_DECAY_LEVEL.
zad_traffic_penalty_lo:         ; zad_zone_traffic * TRAFFIC_PENALTY_STEP,
        .byte 0                 ; precomputed once per zone for cheap per-cell
zad_traffic_penalty_hi:         ; adds to eff_h / eff_a thresholds.
        .byte 0
tsc_ox:         .byte 0         ; traffic_scatter: origin
tsc_oy:         .byte 0
tsc_y:          .byte 0         ; row being scattered
tsc_yend:       .byte 0
tsc_w:          .byte 0         ; half-width of the diamond on this row
tsc_zlast:      .byte 0         ; last Z on this row
tsc_ysave:      .byte 0
tsc_step:       .byte 0         ; traffic_recompute: step 0..3
czt_dx:                         ; count_zone_traffic_at_tmp cell-offset scratch
        .byte 0
czt_dy:
        .byte 0
czt_level:                      ; running max over the perimeter scan
        .byte 0
zad_emergency_total_lo:         ; zad_nearby_emergency * EMERGENCY_BONUS_STEP,
        .byte 0                 ; precomputed once per zone so the per-cell
zad_emergency_total_hi:         ; loop subtracts a single 16-bit value
        .byte 0                 ; instead of looping.

