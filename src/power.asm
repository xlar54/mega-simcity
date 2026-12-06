;=======================================================================================
; Power propagation.
;
; A zone is powered if it is connected to the coal power plant -- directly along
; power lines, or by touching (orthogonally) the plant, a powered line, or another
; powered zone. This is a flood-fill from the plant over all "power node" cells
; (plant / power line / road-power-crossing / zone), 4-connected.
;
; Result lives in a 1-byte-per-cell "powered" array in Attic (ATTIC_POWER_PHYS):
; 0 = unpowered, 1 = powered. It doubles as the flood's visited marker. The work
; stack of (cx,cy) pairs lives in Attic (ATTIC_PSTACK_PHYS), addressed by the
; zero-page POWER_STACK_PTR. blink_update (render.asm) reads this array to
; flash the "no power" bolt only over unpowered zones and buildings.
;
; Recompute is on-demand: city.asm sets power_dirty whenever the network changes
; (a power line, zone, or plant is placed or bulldozed); power_update runs the
; flood once per frame when dirty. The plant is found by scanning the map, so a
; recompute is O(map) plus O(connected network) -- fine as a per-edit cost.
;=======================================================================================

; Carry SET if map cell value A conducts/holds power: a power line, a road
; carrying power across it, any of the 27 zone cells, or any structure tagged
; as a power source (currently coal / nuclear plants). Plant cells go through
; the structure table so adding a new power source is just a table-row flag.
is_power_node:
        cmp #POWERLINE_CELL_FIRST
        bcc _ipn_cross
        cmp #POWERLINE_CELL_LAST+1
        bcc _ipn_yes                ; power line
_ipn_cross:
        cmp #ROAD_CELL_H_POWER
        beq _ipn_yes
        cmp #ROAD_CELL_V_POWER
        beq _ipn_yes                ; road with a power crossing
        cmp #RAIL_CELL_H_POWER
        beq _ipn_yes
        cmp #RAIL_CELL_V_POWER
        beq _ipn_yes                ; rail with a power crossing (same conductivity)
        cmp #POWER_BRIDGE_CELL_FIRST
        bcc _ipn_zone               ; below power bridges -> check zones
        cmp #POWER_BRIDGE_CELL_LAST+1
        bcc _ipn_yes                ; power bridge over water -- conductive
_ipn_zone:
        jsr is_zone_value           ; any zone cell counts as a power node
        bcs _ipn_yes
        ; Police cells consume power: any cell in the police range is a node
        ; so the flood reaches the building and the powered marker gets set
        ; (render.asm blink_update reads that marker to decide whether
        ; to flash the bolt over an unpowered police origin).
        cmp #POLICE_CELL_FIRST
        bcc _ipn_check_firestation
        cmp #POLICE_CELL_LAST+1
        bcc _ipn_yes
_ipn_check_firestation:
        ; Fire-station cells consume power too -- same flood-fill conductivity
        ; as police so the bolt shows over an unpowered fire HQ origin.
        ; The airport range sits directly above the fire station's, so one
        ; range test covers both (and the free values 236..242 between them:
        ; split this test before giving those to anything that is not a
        ; power consumer; linear_net.asm has the same test).
        cmp #FIRESTATION_CELL_FIRST
        bcc _ipn_check_special
        cmp #AIRPORT_CELL_LAST+1
        bcc _ipn_yes
_ipn_check_special:
        ; Stadium + seaport (one contiguous range) consume power as well.
        cmp #SPECIAL_CELL_FIRST
        bcc _ipn_check_source
        cmp #SPECIAL_CELL_LAST+1
        bcc _ipn_yes
_ipn_check_source:
        jmp is_power_source_cell    ; structure table: any power-source row
_ipn_yes:
        sec
        rts

; MAP_PTR = ATTIC_POWER_PHYS + (city_ptr_lo/hi). Reuses the cell offset computed
; by the most recent city_cell_ptr, so call this right after one. Overwrites the
; map pointer in MAP_PTR with a pointer into the power array.
power_ptr_into_map:
        clc
        lda #<ATTIC_POWER_PHYS
        adc city_ptr_lo
        sta MAP_PTR
        lda #>ATTIC_POWER_PHYS
        adc city_ptr_hi
        sta MAP_PTR+1
        lda #`ATTIC_POWER_PHYS
        adc #0
        sta MAP_PTR+2
        lda #(ATTIC_POWER_PHYS >> 24)
        adc #0
        sta MAP_PTR+3
        rts

; Push (city_ptr_x, city_ptr_y) and its map offset (city_ptr_lo/hi, as the
; last city_cell_ptr left it) onto the Attic flood stack, 4 bytes per entry.
; Carrying the offset lets the flood step to a neighbour with one add instead
; of a city_cell_ptr multiply.
power_push:
        lda city_ptr_x
        ldz #0
        sta [POWER_STACK_PTR],z
        lda city_ptr_y
        inz
        sta [POWER_STACK_PTR],z
        lda city_ptr_lo
        inz
        sta [POWER_STACK_PTR],z
        lda city_ptr_hi
        inz
        sta [POWER_STACK_PTR],z
        clc
        lda POWER_STACK_PTR
        adc #4
        sta POWER_STACK_PTR
        lda POWER_STACK_PTR+1
        adc #0
        sta POWER_STACK_PTR+1
        lda POWER_STACK_PTR+2
        adc #0
        sta POWER_STACK_PTR+2
        inc pstack_count
        bne +
        inc pstack_count+1
+       rts

; Pop the top entry into (flood_cx, flood_cy) and flood_off. Caller guarantees
; non-empty.
power_pop:
        sec
        lda POWER_STACK_PTR
        sbc #4
        sta POWER_STACK_PTR
        lda POWER_STACK_PTR+1
        sbc #0
        sta POWER_STACK_PTR+1
        lda POWER_STACK_PTR+2
        sbc #0
        sta POWER_STACK_PTR+2
        ldz #0
        lda [POWER_STACK_PTR],z
        sta flood_cx
        inz
        lda [POWER_STACK_PTR],z
        sta flood_cy
        inz
        lda [POWER_STACK_PTR],z
        sta flood_off
        inz
        lda [POWER_STACK_PTR],z
        sta flood_off+1
        lda pstack_count
        bne +
        dec pstack_count+1
+       dec pstack_count
        rts

; Clear the whole power array to 0 (one DMA fill).
power_clear:
        lda #$00
        sta $D707
        .byte $80, $00              ; src MB (unused by fill)
        .byte $81, ATTIC_POWER_MB   ; dst MB
        .byte $00
        .byte $03                   ; FILL
        .word CELL_MAP_SIZE
        .byte $00, $00              ; fill byte = 0 (src addr lo = fill value)
        .byte $00
        .word ATTIC_POWER_ADDR
        .byte ATTIC_POWER_BANK
        .byte $00
        .word $0000
        rts

; Seed the flood from the recorded plant origins. For each origin, walk its 12
; cells (3 wide x 4 tall) and push any that are still a plant value. This is
; tolerant of partial bulldozing (only the remaining plant cells seed) and of
; stale list entries (a fully-demolished plant just contributes no seeds).
power_seed:
        lda #0
        sta ps_idx
_psd_loop:
        ldx ps_idx
        cpx plant_origin_count
        bcs _psd_done
        ; Pick up the structure row this origin was registered against. Footprint
        ; dimensions and the cell-value range vary per plant type (coal vs nuclear
        ; today; possibly more later) and live in the structure table.
        lda plant_origin_struct,x
        sta ps_struct
        lda #0
        sta ps_seeds                ; live plant cells pushed for this origin
        sta ps_dy
_psd_row:
        lda #0
        sta ps_dx
_psd_col:
        ldx ps_idx
        clc
        lda plant_origin_x,x
        adc ps_dx
        sta city_ptr_x
        clc
        lda plant_origin_y,x
        adc ps_dy
        sta city_ptr_y
        jsr city_cell_ptr
        ldz #0
        lda [MAP_PTR],z
        ldy ps_struct
        cmp struct_cell_base,y
        bcc _psd_next_col
        sec
        sbc struct_cell_base,y
        cmp struct_val_count,y
        bcs _psd_next_col
        ; plant cell still in range -> mark powered and push as a seed
        jsr power_ptr_into_map
        lda #1
        ldz #0
        sta [MAP_PTR],z
        jsr power_push
        inc ps_seeds
_psd_next_col:
        ldy ps_struct
        inc ps_dx
        lda ps_dx
        cmp struct_cols,y
        bne _psd_col
        inc ps_dy
        lda ps_dy
        cmp struct_rows,y
        bne _psd_row
        ; Finished this origin's footprint. If none were still a plant (fully
        ; bulldozed) drop the entry: swap the last origin into this slot and
        ; decrement the count; the swapped-in entry is processed at the same
        ; ps_idx on the next iteration. Self-swap on the last entry is a harmless
        ; no-op; the cpx check at the top terminates.
        lda ps_seeds
        beq _psd_prune
        inc ps_idx
        jmp _psd_loop
_psd_prune:
        dec plant_origin_count
        ldx plant_origin_count
        ldy ps_idx
        lda plant_origin_x,x
        sta plant_origin_x,y
        lda plant_origin_y,x
        sta plant_origin_y,y
        lda plant_origin_struct,x
        sta plant_origin_struct,y
        lda plant_origin_years_left,x
        sta plant_origin_years_left,y
        jmp _psd_loop
_psd_done:
        rts

; Flood from the seeded cells: pop, then for each in-bounds 4-neighbour that is a
; power node and not yet powered, mark it powered and push it.
;
; The map and the power array both start on a 64 KB boundary and differ only in
; MAP_PTR+2, so a neighbour is reached by putting its cell offset in MAP_PTR
; (lo/hi) and flipping byte 2 between the two arrays. No multiply per cell, and
; the power-node test is one lookup in power_cell_class.
; With pf_budget set (power_update), it checks the frame deadline every
; PF_POPS_PER_CHECK pops and returns carry clear when out of time, the stack keeping its
; place; carry set = the flood is done.
PF_POPS_PER_CHECK = 16
power_flood:
        lda #(ATTIC_MAP_PHYS >> 24)
        sta MAP_PTR+3
_pf_loop:
        lda pstack_count
        ora pstack_count+1
        beq _pf_done
        lda pf_budget
        beq _pf_pop
        dec pf_tick
        bne _pf_pop
        lda #PF_POPS_PER_CHECK
        sta pf_tick
        jsr frame_time_left
        bcs _pf_pop
        rts                         ; carry clear: more next frame
_pf_pop:
        jsr power_pop
        lda flood_cy                ; N
        beq _pf_s
        sta city_ptr_y
        dec city_ptr_y
        lda flood_cx
        sta city_ptr_x
        sec
        lda flood_off
        sbc #CELL_COLS
        sta city_ptr_lo
        lda flood_off+1
        sbc #0
        sta city_ptr_hi
        jsr power_try_cell
_pf_s:
        lda flood_cy                ; S
        cmp #CELL_ROWS-1
        bcs _pf_e
        sta city_ptr_y
        inc city_ptr_y
        lda flood_cx
        sta city_ptr_x
        clc
        lda flood_off
        adc #CELL_COLS
        sta city_ptr_lo
        lda flood_off+1
        adc #0
        sta city_ptr_hi
        jsr power_try_cell
_pf_e:
        lda flood_cy
        sta city_ptr_y
        lda flood_cx                ; E
        cmp #CELL_COLS-1
        bcs _pf_w
        sta city_ptr_x
        inc city_ptr_x
        clc
        lda flood_off
        adc #1
        sta city_ptr_lo
        lda flood_off+1
        adc #0
        sta city_ptr_hi
        jsr power_try_cell
_pf_w:
        lda flood_cx                ; W
        beq _pf_loop
        sta city_ptr_x
        dec city_ptr_x
        sec
        lda flood_off
        sbc #1
        sta city_ptr_lo
        lda flood_off+1
        sbc #0
        sta city_ptr_hi
        jsr power_try_cell
        jmp _pf_loop
_pf_done:
        sec
        rts
        .cerror CELL_COLS > 255, "power_flood steps a row with an 8-bit add"
        .cerror (ATTIC_MAP_PHYS & $FFFF) != 0 || (ATTIC_POWER_PHYS & $FFFF) != 0, "map / power arrays must start on a 64 KB boundary"
        .cerror (ATTIC_POWER_PHYS ^ ATTIC_MAP_PHYS) & $FF00FFFF != 0, "power / map arrays must differ only in byte 2"
        .cerror CELL_MAP_SIZE > $10000, "cell offsets must fit 16 bits"

; Candidate neighbour (city_ptr_x, city_ptr_y) at map offset city_ptr_lo/hi:
; if it is a power node and not already powered, mark it and push it.
; Expects MAP_PTR+3 = the arrays' top byte (power_flood sets it).
power_try_cell:
        lda city_ptr_lo
        sta MAP_PTR
        lda city_ptr_hi
        sta MAP_PTR+1
        lda #`ATTIC_MAP_PHYS
        sta MAP_PTR+2
        ldz #0
        lda [MAP_PTR],z
        tax
        lda power_cell_class,x
        and #PCC_NODE
        beq _ptc_no
        lda #`ATTIC_POWER_PHYS
        sta MAP_PTR+2
        lda [MAP_PTR],z
        bne _ptc_no                 ; already powered
        lda #1
        sta [MAP_PTR],z
        lda power_cell_class,x      ; X = the cell value still
        and #PCC_SPECIAL
        bne _ptc_special
        jmp power_push              ; push the cell and its offset; tail call
_ptc_no:
        rts
; A powered stadium / seaport / airport origin: count it, and keep the highest
; offset per kind -- the cell a raster scan of the map would have seen last.
; demand_count_special reads these instead of scanning the map.
_ptc_special:
        lsr
        lsr
        lsr
        tax
        dex                         ; SPECIAL_* index 0..2
        inc pwr_special_have,x
        lda city_ptr_lo             ; offset >= stored -> store
        cmp pwr_special_pos_lo,x
        lda city_ptr_hi
        sbc pwr_special_pos_hi,x
        bcc +
        lda city_ptr_lo
        sta pwr_special_pos_lo,x
        lda city_ptr_hi
        sta pwr_special_pos_hi,x
+       jmp power_push

; Fill power_cell_class from the predicates, one entry per cell value. The
; structure table is fixed, so this could run once, but it is only ~256 short
; calls: rebuilding it per recompute keeps it free of any init ordering.
PCC_NODE   = $01                    ; is_power_node
PCC_ORIGIN = $02                    ; is_zone_origin_value (a zone's TL cell)
PCC_BLINK  = $04                    ; blink_middle (an origin that shows the no-power bolt)
PCC_SPECIAL = $18                   ; (SPECIAL_* + 1) << 3: stadium / seaport / airport origin
power_build_class:
        ldx #0
_pbc_loop:
        stx pbc_val
        txa
        jsr is_power_node           ; (clobbers X / Y)
        lda #0
        rol                         ; carry -> bit 0 = PCC_NODE
        sta pbc_bits
        lda pbc_val
        jsr is_zone_origin_value
        lda pbc_bits
        bcc +
        ora #PCC_ORIGIN
        sta pbc_bits
+       lda pbc_val
        jsr blink_middle            ; (clobbers X)
        lda pbc_bits
        bcc +
        ora #PCC_BLINK
+       sta pbc_bits
        ldy #2                      ; special origins (dv_special_origin)
        lda pbc_val
_pbc_sp:
        cmp dv_special_origin,y
        beq _pbc_sp_hit
        dey
        bpl _pbc_sp
        lda pbc_bits
        bra _pbc_store
_pbc_sp_hit:
        iny                         ; (SPECIAL_* + 1) << 3
        tya
        asl
        asl
        asl
        ora pbc_bits
_pbc_store:
        ldx pbc_val
        sta power_cell_class,x
        inx
        bne _pbc_loop
        rts

; Full recompute: clear, reset the stack, seed from the plants, flood, then trim
; the powered set to the pooled output capacity so each plant's zone limit (e.g.
; coal=40, nuclear=120) is enforced.
power_recompute:
        jsr power_begin
        lda #0
        sta pf_budget               ; all of it, now
        sta pwr_busy
        jsr power_flood
        jmp power_apply_capacity

; Everything before the flood: class table, cleared array, empty stack, the
; plant seeds and the pooled capacity.
power_begin:
        jsr power_build_class
        ldx #2
        lda #0
-       sta pwr_special_have,x
        sta pwr_special_pos_lo,x
        sta pwr_special_pos_hi,x
        dex
        bpl -
        jsr power_clear
        lda #<ATTIC_PSTACK_PHYS
        sta POWER_STACK_PTR
        lda #>ATTIC_PSTACK_PHYS
        sta POWER_STACK_PTR+1
        lda #`ATTIC_PSTACK_PHYS
        sta POWER_STACK_PTR+2
        lda #(ATTIC_PSTACK_PHYS >> 24)
        sta POWER_STACK_PTR+3
        lda #0
        sta pstack_count
        sta pstack_count+1
        jsr power_seed
        jmp power_sum_capacity

; Sum every (post-prune) registered plant's struct_output into total_power_capacity.
; All plants on the connected network share one pooled cap; the apply pass below
; trims the powered zone count down to this number.
power_sum_capacity:
        lda #0
        sta total_power_capacity
        sta total_power_capacity+1
        ldx #0
_psc_loop:
        cpx plant_origin_count
        bcs _psc_done
        ldy plant_origin_struct,x
        clc
        lda total_power_capacity
        adc struct_output,y
        sta total_power_capacity
        lda total_power_capacity+1
        adc #0
        sta total_power_capacity+1
        inx
        bra _psc_loop
_psc_done:
        rts

; Raster scan: for each zone TL (residential / commercial / industrial position-0
; cell) check the power array; for each one the flood marked powered, increment a
; running tally and -- once it has exceeded total_power_capacity -- zero the
; zone's 9 power-array cells so the bolt re-appears on it.
;
; Raster order is deterministic but arbitrary (top-left zones keep power, bottom-
; right drop first). See TODO.md "Power plant simulation" for the v2 swap-in:
; record zones in flood order (BFS distance from the plant) and drop the
; farthest-from-plant zones, which feels more SimCity-correct.
;
; Every zone on the map is in one of the three registries (placement refuses a
; zone when its registry is full), so when the registries hold no more zones
; than the plants can power, nothing can be dropped and the scan is skipped.
; Otherwise the scan walks the map a row at a time (Z = column) through the
; power_cell_class table.
power_apply_capacity:
        lda #0
        sta capacity_used
        sta capacity_used+1
        clc
        lda zone_org_count
        adc commercial_count
        sta pac_zones
        lda #0
        adc #0
        sta pac_zones+1
        clc
        lda pac_zones
        adc industrial_count
        sta pac_zones
        bcc +
        inc pac_zones+1
+       lda total_power_capacity
        cmp pac_zones
        lda total_power_capacity+1
        sbc pac_zones+1
        bcc +
        rts                         ; capacity >= every zone: all stay powered
+       lda #0
        sta pac_cy
        sta MAP_PTR
        sta MAP_PTR+1
        lda #(ATTIC_MAP_PHYS >> 24)
        sta MAP_PTR+3
_pac_row:
        lda #`ATTIC_MAP_PHYS
        sta MAP_PTR+2
        ldz #0
_pac_col:
        lda [MAP_PTR],z
        tax
        lda power_cell_class,x
        and #PCC_ORIGIN             ; only TL cells -> each zone counted exactly once
        bne _pac_is_tl
_pac_next_cell:
        inz
        cpz #CELL_COLS
        bne _pac_col
        clc
        lda MAP_PTR
        adc #CELL_COLS
        sta MAP_PTR
        bcc +
        inc MAP_PTR+1
+       inc pac_cy
        lda pac_cy
        cmp #CELL_ROWS
        bne _pac_row
        rts
_pac_is_tl:
        lda #`ATTIC_POWER_PHYS      ; the power marker at the same offset
        sta MAP_PTR+2
        lda [MAP_PTR],z
        tax
        lda #`ATTIC_MAP_PHYS
        sta MAP_PTR+2
        txa
        beq _pac_next_cell          ; not powered -> flood never reached it
        inc capacity_used
        bne +
        inc capacity_used+1
+
        ; if capacity_used > total_power_capacity, drop this zone.
        sec
        lda total_power_capacity
        sbc capacity_used
        lda total_power_capacity+1
        sbc capacity_used+1
        bcs _pac_next_cell          ; cap >= used: keep this zone powered
        ; over capacity: zero the 3x3 power-array cells of this zone. The
        ; zero-out goes through city_cell_ptr, so the scan position is saved.
        stz pac_tl_x                ; Z = column (stz stores Z here, on purpose)
        lda pac_cy
        sta pac_tl_y
        lda MAP_PTR
        sta pac_row_lo
        lda MAP_PTR+1
        sta pac_row_hi
        lda #0
        sta pac_dy
_pac_drop_row:
        lda #0
        sta pac_dx
_pac_drop_col:
        clc
        lda pac_tl_x
        adc pac_dx
        sta city_ptr_x
        clc
        lda pac_tl_y
        adc pac_dy
        sta city_ptr_y
        jsr city_cell_ptr
        jsr power_ptr_into_map
        lda #0
        ldz #0
        sta [MAP_PTR],z
        inc pac_dx
        lda pac_dx
        cmp #ZONE_SIZE
        bne _pac_drop_col
        inc pac_dy
        lda pac_dy
        cmp #ZONE_SIZE
        bne _pac_drop_row
        lda pac_row_lo              ; back to the scan position
        sta MAP_PTR
        lda pac_row_hi
        sta MAP_PTR+1
        lda #`ATTIC_MAP_PHYS
        sta MAP_PTR+2
        lda #(ATTIC_MAP_PHYS >> 24)
        sta MAP_PTR+3
        ldz pac_tl_x
        jmp _pac_next_cell

; Called once per frame: recompute the power map if the network changed, but
; debounce -- wait until power_settle frames have elapsed with no further edits.
; Each edit calls power_mark_dirty, which resets the settle countdown, so a
; multi-cell drag (power line / bulldoze) triggers exactly one recompute on
; release instead of one per frame.
; The flood itself is spread over frames: it runs until the frame deadline
; (frame_time_left), its Attic stack keeping its place, and the capacity pass
; follows once it is done. While pwr_busy the power array is half built, so
; blink_update waits and power_flush_if_dirty starts over and finishes at once.
; POWER_STACK_PTR is zero page the KERNAL and world_gen also use, so it is
; parked in pwr_sp_save between frames.
power_update:
        lda pwr_busy
        bne _pu_more
        lda power_dirty
        beq _pu_done
        lda mouse_buttons           ; mid-drag: hold off until the button is up,
        beq +                       ; so a pause on one cell does not stall the
        lda #POWER_SETTLE_FRAMES    ; stroke (the month end still flushes it)
        sta power_settle
        rts
+       lda power_settle
        beq _pu_go                  ; countdown elapsed -> recompute now
        dec power_settle
        rts
_pu_go:
        lda #0
        sta power_dirty
        jsr power_begin
        lda #1
        sta pwr_busy
        bra _pu_flood
_pu_more:
        ldx #3
-       lda pwr_sp_save,x
        sta POWER_STACK_PTR,x
        dex
        bpl -
_pu_flood:
        lda #1
        sta pf_budget
        lda #PF_POPS_PER_CHECK
        sta pf_tick
        jsr power_flood
        bcc _pu_pause
        lda #0
        sta pwr_busy
        sta pf_budget
        jmp power_apply_capacity
_pu_pause:
        ldx #3
-       lda POWER_STACK_PTR,x
        sta pwr_sp_save,x
        dex
        bpl -
_pu_done:
        rts

; Monthly simulation needs a current power map. If an edit is still inside the
; frame debounce window, force the recompute now so growth/finance do not run
; against stale connectivity for a whole month.
power_flush_if_dirty:
        lda power_dirty
        ora pwr_busy                ; a flood in progress: start over, finish now
        beq _pfid_done
        lda #0
        sta power_dirty
        sta power_settle
        jmp power_recompute
_pfid_done:
        rts

; Mark the power network dirty and (re)arm the debounce timer. Called from every
; placement / bulldoze that can affect connectivity (see city.asm, roads.asm).
power_mark_dirty:
        lda #1
        sta power_dirty
        lda #POWER_SETTLE_FRAMES
        sta power_settle
        rts

; Record a newly-placed plant's origin and which structure row it belongs to so
; power_seed can find it without scanning the whole map. Called from cps_structure
; after stamping, with struct_idx already set to the placed row. If the tracking
; list is full (PLANT_MAX entries this session) the new plant is silently dropped
; from the seed list; partial bulldozing is OK because power_seed re-reads each
; footprint cell per recompute and prunes fully-demolished entries.
power_register_plant:
        ldx plant_origin_count
        cpx #PLANT_MAX
        bcs _prp_full
        lda zone_org_x
        sta plant_origin_x,x
        lda zone_org_y
        sta plant_origin_y,x
        lda struct_idx
        sta plant_origin_struct,x
        ; Initial years-left = struct_lifespan_years for this row. Non-plant
        ; rows (park / police / fire) have lifespan 0 -- they'll register
        ; with a 0 here but never read it back; plant_age_year doesn't
        ; decrement zero values, so they stay quiet.
        ldy struct_idx
        lda struct_lifespan_years,y
        sta plant_origin_years_left,x
        inc plant_origin_count
_prp_full:
        rts

; Decrement every plant's years_left counter by one, clamped at zero. Called
; from clock.asm on each January (sim_month roll-over to 1) so each plant's
; counter tracks its remaining service life in real game years. Skips entries
; already at 0 so dead plants stay dead instead of wrapping. The display in
; ovr-inspect.asm reads this directly.
plant_age_year:
        ldx #0
_pay_loop:
        cpx plant_origin_count
        bcs _pay_done
        lda plant_origin_years_left,x
        beq _pay_next
        dec plant_origin_years_left,x
_pay_next:
        inx
        bra _pay_loop
_pay_done:
        rts

; --- tuning ---
POWER_SETTLE_FRAMES = 4         ; frames of edit-idle before a recompute runs
PLANT_MAX           = 32        ; max distinct plant origins tracked per session

; --- state ---
power_dirty:                    ; nonzero -> recompute pending
        .byte 1                 ; start dirty so the first frame computes it
power_settle:                   ; debounce countdown; reset by power_mark_dirty
        .byte 0
flood_cx:
        .byte 0
flood_cy:
        .byte 0
flood_off:                      ; popped cell's map offset (power_pop)
        .word 0
pbc_val:                        ; power_build_class scratch
        .byte 0
pbc_bits:
        .byte 0
        .cerror PCC_NODE != 1, "power_build_class rolls the carry into bit 0"
pac_zones:                      ; power_apply_capacity: R + C + I registry total
        .word 0
pac_row_lo:                     ; power_apply_capacity: row start saved over a drop
        .byte 0
pac_row_hi:
        .byte 0
pwr_busy:                       ; 1 = a flood is spread over frames (power_update)
        .byte 0
pf_budget:                      ; 1 = power_flood stops at the frame deadline
        .byte 0
pf_tick:                        ; pops until the next deadline check
        .byte 0
pwr_sp_save:                    ; POWER_STACK_PTR parked between frames
        .byte 0, 0, 0, 0
pwr_special_have:               ; powered stadium / seaport / airport origins
        .byte 0, 0, 0           ; found by the last flood (SPECIAL_* index)
pwr_special_pos_lo:             ; highest such origin offset per kind
        .byte 0, 0, 0
pwr_special_pos_hi:
        .byte 0, 0, 0
        .cerror (PCC_NODE | PCC_ORIGIN | PCC_BLINK) & PCC_SPECIAL != 0, "PCC bits overlap"
power_cell_class:               ; PCC_* bits per cell value (power_build_class)
        .fill 256, 0
ps_idx:                         ; power_seed: plant_origin index
        .byte 0
ps_dx:                          ; power_seed: cell-within-plant offsets
        .byte 0
ps_dy:
        .byte 0
ps_seeds:                       ; power_seed: live plant cells found this origin
        .byte 0
pstack_count:
        .word 0
plant_origin_count:
        .byte 0
plant_origin_x:
        .fill PLANT_MAX, 0
plant_origin_y:
        .fill PLANT_MAX, 0
plant_origin_struct:            ; struct table index per origin (coal vs nuclear, ...)
        .fill PLANT_MAX, 0
plant_origin_years_left:        ; remaining service-life years per plant,
        .fill PLANT_MAX, 0      ; initialised from struct_lifespan_years at
                                ; placement and ticked down once per game
                                ; year by plant_age_year. Read by ovr-inspect
                                ; to show "NN YEARS LEFT" in the popup.
ps_struct:                      ; power_seed: structure row for the current origin
        .byte 0
total_power_capacity:           ; summed struct_output across all registered plants
        .word 0
capacity_used:                  ; powered zones tallied so far by power_apply_capacity
        .word 0
pac_cy:                         ; power_apply_capacity: row being scanned
        .byte 0
pac_tl_x:                       ; saved zone-TL coords while zeroing the 3x3 footprint
        .byte 0
pac_tl_y:
        .byte 0
pac_dx:                         ; 3x3 footprint loop counters for zone zero-out
        .byte 0
pac_dy:
        .byte 0
