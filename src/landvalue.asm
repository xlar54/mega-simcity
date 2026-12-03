;=======================================================================================
; Land value, pollution and crime layers (coarse, monthly).
;
; The city is summarised on a 60x50 grid of "blocks", one block = 4x4 map cells
; (2x2 tiles), the same coarse resolution the 1989 simulation used for these
; maps. Every layer is one byte per block, 0..255, stored in Attic at
; $0825L000 (L = layer id below), right after world_gen's boot-only scratch
; buffers. Each layer has a one-block zero border (padded 62x52, row stride 64)
; so 3x3 neighbourhood reads never need edge tests:
;
;     address = $08250000 + L*$1000 + (by+1)*64 + (bx+1)
;
; landvalue_recompute runs at the start of every monthly tick (before the zone
; passes) and rebuilds, in order:
;
;   1. Sample pass  -- 4 map cells per block (every other cell on both axes, so
;                      every 3x3 zone / structure is seen at least once) feed
;                      three raw layers through lv_class_tab:
;                        terrain : water/shore, trees, parks   (scenery)
;                        density : houses, apartments, shops    (people)
;                        pollution source: heavy industry, coal plants,
;                                          and road traffic (the same 4
;                                          cells' levels from the Attic
;                                          traffic array, * LV_TRAFFIC_POLL)
;   2. Blur         -- 1-2-1 x 1-2-1 kernel spreads each raw layer one block,
;                      so a park helps its neighbours and smoke drifts.
;   3. Police       -- every POWERED police station stamps a diamond of coverage
;                      (radius LV_POLICE_RADIUS blocks, strength falling off).
;   4. Land value   -- LV_BASE + scenery + downtown bonus (closer to the centre
;                      of the developed area is worth more)
;                      - pollution/2 - last month's crime/4.
;   5. Crime        -- only where people live: density*3/4
;                      + (LV_CRIME_POOR-LV)/2 when land is cheap - police.
;
; lv_growth_scale is the hook population.asm calls from every zone_grow_x /
; commercial_grow_x / industrial_grow_x: it folds the zone's land value, crime,
; pollution and the R/C/I demand valve (demand.asm) into the month's growth
; amount, or asks for decay when a block is too dangerous / dirty / unwanted.
;
; Zero page: LYR_P0..LYR_P5 ($D0-$EB) are 32-bit layer row pointers. The game
; runs with interrupts masked and only calls the KERNAL inside the kio window
; (lowram.asm, disk save / load), which never runs while these passes hold
; pointers, so the BASIC / KERNAL zero page is free (same as MAP_PTR at $F6).
;=======================================================================================

LYR_P0                  = $D0       ; 32-bit [lo, hi, bank, mb] layer row pointers
LYR_P1                  = $D4
LYR_P2                  = $D8
LYR_P3                  = $DC
LYR_P4                  = $E0
LYR_P5                  = $E4
LYR_SLOT0               = 0         ; Y offsets for lyr_row_ptr
LYR_SLOT1               = 4
LYR_SLOT2               = 8
LYR_SLOT3               = 12
LYR_SLOT4               = 16
LYR_SLOT5               = 20

LAYER_MB                = $08
LAYER_BANK              = $25       ; $0825xxxx: free after world_gen (its buffers end at $0824FFFF)
LAYER_PHYS              = $8250000
LAYER_STRIDE            = 64
LAYER_COLS              = CELL_COLS / 4     ; 60 blocks
LAYER_ROWS              = CELL_ROWS / 4     ; 50 blocks
LAYER_PAD_ROWS          = LAYER_ROWS + 2    ; 52 (zero border top and bottom)
LAYER_BYTES             = LAYER_PAD_ROWS * LAYER_STRIDE   ; 3328 (< $1000 slot)
        .cerror LAYER_COLS + 2 > LAYER_STRIDE, "layer row (with border) must fit the 64-byte stride"
        .cerror LAYER_BYTES > $1000, "layer must fit its 4 KB Attic slot"
        .cerror LAYER_COLS * 4 != CELL_COLS, "block grid must tile the cell map"

; Layer ids = address nibble: layer L lives at LAYER_PHYS + L*$1000.
LYR_LV                  = $00       ; land value (0..255)
LYR_CRIME               = $10       ; crime (0..255)
LYR_POLL                = $20       ; pollution, blurred (0..255)
LYR_POLL_RAW            = $30       ; pollution sources per block
LYR_TERR_RAW            = $40       ; scenery per block
LYR_TERR                = $50       ; scenery, blurred
LYR_DENS_RAW            = $60       ; people per block
LYR_DENS                = $70       ; people, blurred
LYR_POLICE              = $80       ; police coverage
LYR_COUNT               = 9

; --- tuning ---
LV_BASE                 = 40        ; land value of plain ground far from town
LV_TRAFFIC_POLL         = 3         ; pollution per traffic level per sampled road cell
                                    ; (4 cells * level 4 * 3 = 48, about one coal-plant cell)
LV_TRAFFIC_DELTA        = ATTIC_TRAFFIC_PHYS - ATTIC_MAP_PHYS
        .cerror (LV_TRAFFIC_DELTA & $FFFF) != 0, "traffic array must sit a whole number of banks from the map"
        .cerror ATTIC_TRAFFIC_PHYS < ATTIC_MAP_PHYS, "traffic array below the map: fix the LV_TRAFFIC_DELTA add"
LV_DOWNTOWN_RADIUS      = 40        ; blocks; bonus = radius - distance (Manhattan)
LV_POLICE_RADIUS        = 3         ; blocks (12 cells) -- a bit wider than the 10-cell growth bonus
LV_POLICE_STRENGTH      = 120
LV_POLICE_FALLOFF       = 30        ; per block of distance
LV_BLUR_SHIFT           = 3         ; blurred = (kernel sum of 16 weights) >> 3 = 2x raw average
LV_CRIME_POOR           = 128       ; below this land value, poverty adds crime
LV_CRIME_DECAY          = 200       ; R/C zones in a block at/above this crime lose people
LV_POLL_DECAY           = 200       ; R zones in a block at/above this pollution lose people
LV_NEUTRAL              = 64        ; land value with no growth effect

; Zone kinds for lv_growth_scale (Y).
ZONE_KIND_RES           = 0
ZONE_KIND_COM           = 1
ZONE_KIND_IND           = 2

;---------------------------------------------------------------------------------------
; Public API
;---------------------------------------------------------------------------------------

; Zero every layer (including the borders). Boot / new city.
landvalue_init:
        ldx #0
_lvi_layer:
        stx lv_tmp_layer
        lda #0
        sta lv_row
_lvi_row:
        lda lv_row
        ldx lv_tmp_layer
        ldy #LYR_SLOT0
        jsr lyr_row_ptr
        ldz #LAYER_STRIDE-1
        lda #0
_lvi_col:
        sta [LYR_P0],z
        dez
        bpl _lvi_col
        inc lv_row
        lda lv_row
        cmp #LAYER_PAD_ROWS
        bne _lvi_row
        lda lv_tmp_layer
        clc
        adc #$10
        tax
        cmp #LYR_COUNT * $10
        bne _lvi_layer
        lda #0
        sta lv_avg_crime
        sta lv_avg_poll
        sta lv_avg_lv
        rts

; Rebuild every layer. Called from population_monthly_tick before the zone
; passes so growth sees this month's values.
landvalue_recompute:
        jsr lv_sample_pass
        lda #LYR_POLL_RAW
        ldx #LYR_POLL
        jsr lv_blur
        lda #LYR_TERR_RAW
        ldx #LYR_TERR
        jsr lv_blur
        lda #LYR_DENS_RAW
        ldx #LYR_DENS
        jsr lv_blur
        jsr lv_police_pass
        jsr lv_find_downtown
        jsr lv_value_crime_pass
        jmp lv_city_averages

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

;---------------------------------------------------------------------------------------
; Internals
;---------------------------------------------------------------------------------------

; Point a layer row pointer at padded row A of layer X.
; In: A = padded row (0..51), X = layer id (LYR_*), Y = LYR_SLOTn.
; Clobbers A. Preserves X, Y.
lyr_row_ptr:
        sta lv_ptr_row
        and #3
        asl
        asl
        asl
        asl
        asl
        asl
        sta LYR_P0,y
        stx lv_ptr_tmp
        lda lv_ptr_row
        lsr
        lsr
        ora lv_ptr_tmp
        sta LYR_P0+1,y
        lda #LAYER_BANK
        sta LYR_P0+2,y
        lda #LAYER_MB
        sta LYR_P0+3,y
        rts

; Pass 1: sample 4 cells per block into the three raw layers.
lv_sample_pass:
        lda #0
        sta lv_by
_lsp_row:
        ; MAP_PTR -> cell (0, 4*by); LYR_P3 -> cell (0, 4*by + 2)
        lda #0
        sta city_ptr_x
        lda lv_by
        asl
        asl
        sta city_ptr_y
        jsr city_cell_ptr
        clc
        lda MAP_PTR
        adc #<(CELL_COLS*2)
        sta LYR_P3
        lda MAP_PTR+1
        adc #>(CELL_COLS*2)
        sta LYR_P3+1
        lda MAP_PTR+2
        adc #0
        sta LYR_P3+2
        lda MAP_PTR+3
        adc #0
        sta LYR_P3+3
        ; LYR_P4 / LYR_P5: the same two rows in the traffic array
        ldx #3
-       lda MAP_PTR,x
        sta LYR_P4,x
        lda LYR_P3,x
        sta LYR_P5,x
        dex
        bpl -
        clc
        lda LYR_P4+2
        adc #<(LV_TRAFFIC_DELTA >> 16)
        sta LYR_P4+2
        lda LYR_P4+3
        adc #>(LV_TRAFFIC_DELTA >> 16)
        sta LYR_P4+3
        clc
        lda LYR_P5+2
        adc #<(LV_TRAFFIC_DELTA >> 16)
        sta LYR_P5+2
        lda LYR_P5+3
        adc #>(LV_TRAFFIC_DELTA >> 16)
        sta LYR_P5+3
        ; raw output rows (padded row = by+1)
        lda lv_by
        inc a
        ldx #LYR_POLL_RAW
        ldy #LYR_SLOT0
        jsr lyr_row_ptr
        ldx #LYR_TERR_RAW
        ldy #LYR_SLOT1
        lda lv_by
        inc a
        jsr lyr_row_ptr
        ldx #LYR_DENS_RAW
        ldy #LYR_SLOT2
        lda lv_by
        inc a
        jsr lyr_row_ptr

        lda #0
        sta lv_bx
_lsp_col:
        lda #0
        sta lv_acc_poll
        sta lv_acc_terr
        sta lv_acc_dens
        lda lv_bx
        asl
        asl
        taz                         ; z = 4*bx
        lda [MAP_PTR],z
        jsr lv_sample_add
        inz
        inz
        lda [MAP_PTR],z
        jsr lv_sample_add
        dez
        dez
        lda [LYR_P3],z
        jsr lv_sample_add
        inz
        inz
        lda [LYR_P3],z
        jsr lv_sample_add
        ; traffic pollution: sum the 4 cells' levels (0..16), * 3, saturate
        dez
        dez
        lda [LYR_P4],z
        inz
        inz
        clc
        adc [LYR_P4],z
        adc [LYR_P5],z
        dez
        dez
        adc [LYR_P5],z
        sta lv_tr_sum
        asl
        adc lv_tr_sum               ; * LV_TRAFFIC_POLL (3); no carry: <= 48
        .cerror LV_TRAFFIC_POLL != 3, "traffic pollution multiply is hard-coded as x3"
        clc
        adc lv_acc_poll
        bcc +
        lda #255
+       sta lv_acc_poll
        ldz lv_bx
        inz                         ; padded column
        lda lv_acc_poll
        sta [LYR_P0],z
        lda lv_acc_terr
        sta [LYR_P1],z
        lda lv_acc_dens
        sta [LYR_P2],z
        inc lv_bx
        lda lv_bx
        cmp #LAYER_COLS
        bne _lsp_col
        inc lv_by
        lda lv_by
        cmp #LAYER_ROWS
        bne _lsp_row
        rts

; Add one sampled cell value (A) to the block accumulators. Preserves Z.
lv_sample_add:
        tax
        lda lv_class_tab,x
        beq _lsa_done
        tax
        clc
        lda lv_acc_poll
        adc lv_class_poll,x
        sta lv_acc_poll
        clc
        lda lv_acc_terr
        adc lv_class_terr,x
        sta lv_acc_terr
        clc
        lda lv_acc_dens
        adc lv_class_dens,x
        sta lv_acc_dens
_lsa_done:
        rts

; Pass 2: dst = min(255, (1-2-1 x 1-2-1 kernel over src) >> LV_BLUR_SHIFT).
; In: A = source layer id, X = destination layer id.
lv_blur:
        sta lv_blur_src
        stx lv_blur_dst
        lda #0
        sta lv_by
_lbl_row:
        jsr mouse_latch
        ; LYR_P0 -> source padded row by (the row ABOVE the centre); the centre
        ; and the row below are +64 / +128 from there, reached through Z.
        lda lv_by
        ldx lv_blur_src
        ldy #LYR_SLOT0
        jsr lyr_row_ptr
        lda lv_by
        inc a
        ldx lv_blur_dst
        ldy #LYR_SLOT1
        jsr lyr_row_ptr
        lda #0
        sta lv_bx
_lbl_col:
        ; corners (weight 1): taps 0, 2, 128, 130
        ldz lv_bx
        lda [LYR_P0],z
        sta lv_sum
        lda #0
        sta lv_sum+1
        inz
        inz
        lda [LYR_P0],z
        jsr lv_sum_add
        tza
        clc
        adc #126
        taz
        lda [LYR_P0],z
        jsr lv_sum_add
        inz
        inz
        lda [LYR_P0],z
        jsr lv_sum_add
        ; edges (weight 2): taps 1, 64, 66, 129 -- summed then added twice
        lda lv_sum
        sta lv_sum2
        lda lv_sum+1
        sta lv_sum2+1
        ldz lv_bx
        inz
        lda [LYR_P0],z
        sta lv_sum
        lda #0
        sta lv_sum+1
        tza
        clc
        adc #63
        taz
        lda [LYR_P0],z
        jsr lv_sum_add
        inz
        inz
        lda [LYR_P0],z
        jsr lv_sum_add
        tza
        clc
        adc #63
        taz
        lda [LYR_P0],z
        jsr lv_sum_add
        asl lv_sum
        rol lv_sum+1
        ; centre (weight 4): tap 65
        tza
        sec
        sbc #64
        taz
        lda [LYR_P0],z
        sta lv_tmp16
        lda #0
        sta lv_tmp16+1
        asl lv_tmp16
        rol lv_tmp16+1
        asl lv_tmp16
        rol lv_tmp16+1
        clc
        lda lv_sum
        adc lv_tmp16
        sta lv_sum
        lda lv_sum+1
        adc lv_tmp16+1
        sta lv_sum+1
        clc
        lda lv_sum
        adc lv_sum2
        sta lv_sum
        lda lv_sum+1
        adc lv_sum2+1
        sta lv_sum+1
        ldx #LV_BLUR_SHIFT
_lbl_shr:
        lsr lv_sum+1
        ror lv_sum
        dex
        bne _lbl_shr
        lda lv_sum+1
        beq _lbl_store
        lda #$FF
        sta lv_sum
_lbl_store:
        ldz lv_bx
        inz
        lda lv_sum
        sta [LYR_P1],z
        inc lv_bx
        lda lv_bx
        cmp #LAYER_COLS
        bne _lbl_col
        inc lv_by
        lda lv_by
        cmp #LAYER_ROWS
        bne _lbl_row
        rts

; lv_sum += A (16-bit). Preserves Z.
lv_sum_add:
        clc
        adc lv_sum
        sta lv_sum
        bcc +
        inc lv_sum+1
+       rts

; Pass 3: police coverage. Clear the layer, then stamp a diamond per station.
lv_police_pass:
        ; strength = LV_POLICE_STRENGTH * police funding / 100 (budget slider)
        lda finance_fund_police
        ldx #LV_POLICE_STRENGTH
        jsr lv_scale_pct
        sta lv_police_power
        lda #0
        sta lv_row
_lpp_clear:
        lda lv_row
        ldx #LYR_POLICE
        ldy #LYR_SLOT0
        jsr lyr_row_ptr
        ldz #LAYER_STRIDE-1
        lda #0
_lpp_clear_col:
        sta [LYR_P0],z
        dez
        bpl _lpp_clear_col
        inc lv_row
        lda lv_row
        cmp #LAYER_PAD_ROWS
        bne _lpp_clear

        ldx #0
_lpp_station:
        cpx police_count
        bcc +
        rts
+       stx lv_idx
        ; An unpowered station covers nothing (power.asm marks the origin).
        lda police_org_x_arr,x
        sta city_ptr_x
        lda police_org_y_arr,x
        sta city_ptr_y
        jsr city_cell_ptr
        jsr power_ptr_into_map
        ldz #0
        lda [MAP_PTR],z
        bne +
        jmp _lpp_next_station
+       ldx lv_idx
        ; station centre block (police HQ is 3x3 cells; origin + 1 = centre)
        lda police_org_x_arr,x
        clc
        adc #1
        lsr
        lsr
        sta lv_cx
        lda police_org_y_arr,x
        clc
        adc #1
        lsr
        lsr
        sta lv_cy
        lda #(-LV_POLICE_RADIUS) & $FF
        sta lv_dy
_lpp_dy:
        ; row = cy + dy, must be 0..LAYER_ROWS-1
        lda lv_cy
        clc
        adc lv_dy
        cmp #LAYER_ROWS             ; also rejects negatives (wrapped >= $FD)
        bcs _lpp_next_dy
        inc a
        ldx #LYR_POLICE
        ldy #LYR_SLOT0
        jsr lyr_row_ptr
        lda #(-LV_POLICE_RADIUS) & $FF
        sta lv_dx
_lpp_dx:
        ; Manhattan distance d = |dx| + |dy|
        lda lv_dx
        bpl +
        eor #$FF
        inc a
+       sta lv_tmp
        lda lv_dy
        bpl +
        eor #$FF
        inc a
+       clc
        adc lv_tmp
        cmp #LV_POLICE_RADIUS+1
        bcs _lpp_next_dx
        ; strength = STRENGTH - d * FALLOFF
        tax
        lda lv_police_power
_lpp_fall:
        cpx #0
        beq _lpp_have_strength
        sec
        sbc #LV_POLICE_FALLOFF
        bcs _lpp_fall_next
        lda #0                      ; underfunded: coverage runs out sooner
_lpp_fall_next:
        dex
        bra _lpp_fall
_lpp_have_strength:
        sta lv_tmp
        lda lv_cx
        clc
        adc lv_dx
        cmp #LAYER_COLS
        bcs _lpp_next_dx
        inc a
        taz
        clc
        lda [LYR_P0],z
        adc lv_tmp
        bcc +
        lda #$FF
+       sta [LYR_P0],z
_lpp_next_dx:
        inc lv_dx
        lda lv_dx
        cmp #LV_POLICE_RADIUS+1
        bne _lpp_dx
_lpp_next_dy:
        inc lv_dy
        lda lv_dy
        cmp #LV_POLICE_RADIUS+1
        bne _lpp_dy
_lpp_next_station:
        ldx lv_idx
        inx
        jmp _lpp_station

; A = percent (0..100), X = full value -> A = X * A / 100 (hardware multiply,
; then * 656 / 65536 ~= / 100). Also used by ovr-sim for fire coverage.
lv_scale_pct:
        sta MULTINA
        stx MULTINB
        lda #0
        sta MULTINA+1
        sta MULTINA+2
        sta MULTINA+3
        sta MULTINB+1
        sta MULTINB+2
        sta MULTINB+3
        ; product <= 25500. The multiplier is combinational: writing MULTINA
        ; changes MULTOUT at once, so read both bytes before feeding them back.
        ldx MULTOUT+1
        lda MULTOUT
        sta MULTINA
        stx MULTINA+1
        lda #<656                   ; * 656 / 65536 ~= / 100
        sta MULTINB
        lda #>656
        sta MULTINB+1
        lda MULTOUT+2
        rts

; Downtown = average block of every R and C zone origin (map centre if none).
lv_find_downtown:
        lda #LAYER_COLS/2
        sta lv_dt_x
        lda #LAYER_ROWS/2
        sta lv_dt_y
        lda #0
        sta lv_sum
        sta lv_sum+1
        sta lv_sum2
        sta lv_sum2+1
        sta lv_cnt
        ldx #0
_lfd_res:
        cpx zone_org_count
        bcs _lfd_res_done
        lda zone_org_x_arr,x
        ldy zone_org_y_arr,x
        jsr lv_fd_add
        inx
        bra _lfd_res
_lfd_res_done:
        ldx #0
_lfd_com:
        cpx commercial_count
        bcs _lfd_com_done
        lda commercial_org_x_arr,x
        ldy commercial_org_y_arr,x
        jsr lv_fd_add
        inx
        bra _lfd_com
_lfd_com_done:
        lda lv_cnt
        beq _lfd_done
        lda lv_sum
        sta div_num
        lda lv_sum+1
        sta div_num+1
        lda lv_cnt
        sta div_den
        lda #0
        sta div_den+1
        jsr div16
        lda div_num
        sta lv_dt_x
        lda lv_sum2
        sta div_num
        lda lv_sum2+1
        sta div_num+1
        lda lv_cnt
        sta div_den
        lda #0
        sta div_den+1
        jsr div16
        lda div_num
        sta lv_dt_y
_lfd_done:
        rts

; Add origin (A = cell x, Y = cell y) as a block coordinate to the sums.
lv_fd_add:
        clc
        adc #1
        lsr
        lsr
        clc
        adc lv_sum
        sta lv_sum
        bcc +
        inc lv_sum+1
+       tya
        clc
        adc #1
        lsr
        lsr
        clc
        adc lv_sum2
        sta lv_sum2
        bcc +
        inc lv_sum2+1
+       inc lv_cnt
        rts

; Pass 4+5: land value, then crime, per block.
lv_value_crime_pass:
        lda #0
        sta lv_by
_lvc_row:
        lda lv_by
        inc a
        sta lv_row
        ldx #LYR_TERR
        ldy #LYR_SLOT0
        jsr lyr_row_ptr
        lda lv_row
        ldx #LYR_POLL
        ldy #LYR_SLOT1
        jsr lyr_row_ptr
        lda lv_row
        ldx #LYR_CRIME
        ldy #LYR_SLOT2
        jsr lyr_row_ptr
        lda lv_row
        ldx #LYR_LV
        ldy #LYR_SLOT3
        jsr lyr_row_ptr
        lda lv_row
        ldx #LYR_DENS
        ldy #LYR_SLOT4
        jsr lyr_row_ptr
        lda lv_row
        ldx #LYR_POLICE
        ldy #LYR_SLOT5
        jsr lyr_row_ptr
        ; |by - dt_y|
        lda lv_by
        sec
        sbc lv_dt_y
        bcs +
        eor #$FF
        inc a
+       sta lv_dist_y

        lda #0
        sta lv_bx
_lvc_col:
        ldz lv_bx
        inz
        ; --- land value (signed 16 in lv_sum) ---
        lda [LYR_P0],z              ; scenery
        clc
        adc #LV_BASE
        sta lv_sum
        lda #0
        adc #0
        sta lv_sum+1
        ; downtown bonus = max(0, RADIUS - (|bx-dt_x| + |by-dt_y|))
        lda lv_bx
        sec
        sbc lv_dt_x
        bcs +
        eor #$FF
        inc a
+       clc
        adc lv_dist_y
        bcs _lvc_no_dt
        cmp #LV_DOWNTOWN_RADIUS
        bcs _lvc_no_dt
        sta lv_tmp
        lda #LV_DOWNTOWN_RADIUS
        sec
        sbc lv_tmp
        clc
        adc lv_sum
        sta lv_sum
        bcc _lvc_no_dt
        inc lv_sum+1
_lvc_no_dt:
        ; - pollution / 2
        lda [LYR_P1],z
        lsr
        sta lv_tmp
        sec
        lda lv_sum
        sbc lv_tmp
        sta lv_sum
        lda lv_sum+1
        sbc #0
        sta lv_sum+1
        ; - last month's crime / 4
        lda [LYR_P2],z
        lsr
        lsr
        sta lv_tmp
        sec
        lda lv_sum
        sbc lv_tmp
        sta lv_sum
        lda lv_sum+1
        sbc #0
        sta lv_sum+1
        jsr lv_clamp_sum            ; A = clamp(lv_sum, 0, 255)
        sta [LYR_P3],z
        sta lv_tmp2                 ; land value for the crime step

        ; --- crime: only where people live ---
        ; crime = density*3/4 + max(0, LV_CRIME_POOR - lv)/2 - police
        lda [LYR_P4],z              ; density
        beq _lvc_crime_store        ; A = 0 -> no crime
        sta lv_sum
        lsr
        lsr
        sta lv_tmp
        sec
        lda lv_sum
        sbc lv_tmp
        sta lv_sum
        lda #0
        sta lv_sum+1
        sec
        lda #LV_CRIME_POOR
        sbc lv_tmp2
        bcc +                       ; land value above the slum line -> no extra
        lsr
        clc
        adc lv_sum
        sta lv_sum
        bcc +
        inc lv_sum+1
+       lda [LYR_P5],z              ; police coverage
        sta lv_tmp
        sec
        lda lv_sum
        sbc lv_tmp
        sta lv_sum
        lda lv_sum+1
        sbc #0
        sta lv_sum+1
        jsr lv_clamp_sum
_lvc_crime_store:
        sta [LYR_P2],z
        inc lv_bx
        lda lv_bx
        cmp #LAYER_COLS
        beq +
        jmp _lvc_col
+       inc lv_by
        lda lv_by
        cmp #LAYER_ROWS
        beq +
        jmp _lvc_row
+       rts

; A = clamp(signed 16-bit lv_sum, 0, 255).
lv_clamp_sum:
        lda lv_sum+1
        bmi _lcs_zero
        bne _lcs_max
        lda lv_sum
        rts
_lcs_max:
        lda #$FF
        rts
_lcs_zero:
        lda #0
        rts

; Average land value / crime / pollution over residential zones (for news.asm).
lv_city_averages:
        lda #0
        sta lv_sum
        sta lv_sum+1
        sta lv_sum2
        sta lv_sum2+1
        sta lv_sum3
        sta lv_sum3+1
        sta lv_avg_crime
        sta lv_avg_poll
        sta lv_avg_lv
        ldx #0
_lca_loop:
        cpx zone_org_count
        bcs _lca_done
        stx lv_idx
        lda zone_org_y_arr,x
        clc
        adc #1
        lsr
        lsr
        inc a
        sta lv_row
        lda zone_org_x_arr,x
        clc
        adc #1
        lsr
        lsr
        inc a
        sta lv_tmp
        lda lv_row
        ldx #LYR_CRIME
        ldy #LYR_SLOT0
        jsr lyr_row_ptr
        lda lv_row
        ldx #LYR_POLL
        ldy #LYR_SLOT1
        jsr lyr_row_ptr
        lda lv_row
        ldx #LYR_LV
        ldy #LYR_SLOT2
        jsr lyr_row_ptr
        ldz lv_tmp
        clc
        lda [LYR_P0],z
        adc lv_sum
        sta lv_sum
        bcc +
        inc lv_sum+1
+       clc
        lda [LYR_P1],z
        adc lv_sum2
        sta lv_sum2
        bcc +
        inc lv_sum2+1
+       clc
        lda [LYR_P2],z
        adc lv_sum3
        sta lv_sum3
        bcc +
        inc lv_sum3+1
+       ldx lv_idx
        inx
        bra _lca_loop
_lca_done:
        lda zone_org_count
        beq _lca_exit
        ldx #0
-       lda lv_sum,x
        sta div_num
        lda lv_sum+1,x
        sta div_num+1
        lda zone_org_count
        sta div_den
        lda #0
        sta div_den+1
        phx
        jsr div16
        plx
        lda div_num
        sta lv_avg_crime,x
        inx
        inx
        cpx #6
        bne -
_lca_exit:
        rts

; Unsigned 16 / 16 division: div_num = div_num / div_den, div_rem = remainder.
; div_den must be nonzero.
div16:
        lda #0
        sta div_rem
        sta div_rem+1
        ldx #16
_d16_loop:
        asl div_num
        rol div_num+1
        rol div_rem
        rol div_rem+1
        sec
        lda div_rem
        sbc div_den
        tay
        lda div_rem+1
        sbc div_den+1
        bcc _d16_skip
        sta div_rem+1
        sty div_rem
        inc div_num
_d16_skip:
        dex
        bne _d16_loop
        rts

;---------------------------------------------------------------------------------------
; Sample classes: map cell value -> class, class -> contributions.
;---------------------------------------------------------------------------------------
LVC_NONE        = 0
LVC_WATER       = 1     ; open water and natural shore
LVC_TREE        = 2
LVC_PARK        = 3
LVC_HOUSE       = 4
LVC_APT         = 5
LVC_SHOP        = 6     ; developed commercial
LVC_FACTORY     = 7     ; developed industrial
LVC_COAL        = 8

lv_class_tab:
        .for _v = 0, _v < 256, _v += 1
          .if _v == TILE_WATER || (_v >= WATER_SHORE_CELL_FIRST && _v <= WATER_SHORE_CELL_LAST)
            .byte LVC_WATER
          .elsif _v >= TREE_CELL_FIRST && _v <= TREE_CELL_LAST
            .byte LVC_TREE
          .elsif _v >= PARK_CELL_FIRST && _v <= PARK_CELL_LAST
            .byte LVC_PARK
          .elsif _v >= RES_HOUSE_CELL_FIRST && _v <= RES_HOUSE_CELL_LAST
            .byte LVC_HOUSE
          .elsif _v >= APT_CELL_FIRST && _v <= APT_CELL_LAST
            .byte LVC_APT
          .elsif _v >= COM_HEAVY_CELL_FIRST && _v <= COM_HEAVY_CELL_LAST
            .byte LVC_SHOP
          .elsif _v >= IND_HEAVY_CELL_FIRST && _v <= IND_HEAVY_CELL_LAST
            .byte LVC_FACTORY
          .elsif _v >= COALPP_CELL_FIRST && _v <= COALPP_CELL_LAST
            .byte LVC_COAL
          .elsif (_v >= SEAPORT_CELL_FIRST && _v <= SEAPORT_CELL_LAST) || (_v >= AIRPORT_CELL_FIRST && _v <= AIRPORT_CELL_LAST)
            .byte LVC_FACTORY       ; ships / planes: industrial-strength pollution
          .else
            .byte LVC_NONE
          .endif
        .endfor
;                     none water tree park house apt shop factory coal
lv_class_poll:  .byte    0,    0,   0,   0,    0,  0,   0,     16,  40
lv_class_terr:  .byte    0,    6,   3,  16,    0,  0,   0,      0,   0
lv_class_dens:  .byte    0,    0,   0,   0,    8, 20,  14,      0,   0

;---------------------------------------------------------------------------------------
; State
;---------------------------------------------------------------------------------------
lv_avg_crime:   .byte 0     ; average crime at residential zones (news.asm)
                .byte 0     ; (spacer: lv_city_averages writes every other byte)
lv_avg_poll:    .byte 0     ; average pollution at residential zones
                .byte 0
lv_police_power: .byte LV_POLICE_STRENGTH ; scaled by police funding each month
lv_avg_lv:      .byte 0     ; average land value at residential zones
                .byte 0
lv_dt_x:        .byte LAYER_COLS/2      ; downtown block
lv_dt_y:        .byte LAYER_ROWS/2

lv_tmp_layer:   .byte 0
lv_row:         .byte 0
lv_by:          .byte 0
lv_bx:          .byte 0
lv_idx:         .byte 0
lv_cx:          .byte 0
lv_cy:          .byte 0
lv_dx:          .byte 0
lv_dy:          .byte 0
lv_cnt:         .byte 0
lv_tmp:         .byte 0
lv_tmp2:        .byte 0
lv_dist_y:      .byte 0
lv_tmp16:       .word 0
lv_sum:         .word 0
lv_sum2:        .word 0
lv_sum3:        .word 0
lv_acc_poll:    .byte 0
lv_tr_sum:      .byte 0
lv_acc_terr:    .byte 0
lv_acc_dens:    .byte 0
lv_blur_src:    .byte 0
lv_blur_dst:    .byte 0
lv_ptr_row:     .byte 0
lv_ptr_tmp:     .byte 0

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

div_num:        .word 0
div_den:        .word 0
div_rem:        .word 0
