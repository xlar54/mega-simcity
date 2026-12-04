;=======================================================================================
; R/C/I demand valves and the on-screen demand meter.
;
; Once a month (demand_compute, called from population_monthly_tick before the
; zone passes) the city's three demand valves are recomputed from what is
; built versus what the city "wants", Micropolis-style but kept small:
;
;     residents  R = population / 16
;     shops      C = sum of commercial dev / 16
;     factories  I = sum of industrial dev / 16
;
;     R wants  C + I + DEMAND_EXT_RES       (people follow jobs)
;     C wants  R / 2                        (shops follow people)
;     I wants  R / 2 + DEMAND_EXT_IND       (factories sell to the outside world)
;
;     valve = (wanted - built) * 64 / max(wanted, built, DEMAND_MIN_DEN)
;
; so each valve is -64..+64 whatever the city size. Each valve then loses
; DEMAND_TAX_STEP per tax point above the neutral 7% of its own tax rate (and
; gains below it).
;
; Special buildings (classic SimCity caps): once the city is big enough, a
; valve is capped at DEMAND_CAP unless the matching building exists and is
; powered -- residents want a stadium (population >= DEMAND_STADIUM_POP),
; industry a seaport (industrial dev >= DEMAND_SEAPORT_DEV), commerce an
; airport (commercial dev >= DEMAND_AIRPORT_DEV). With the building in place
; the valve gets a DEMAND_SPECIAL_BONUS instead. demand_need_* flags drive the
; news bar and the evaluation window.
;
; The valves feed lv_growth_scale (landvalue.asm): growth is scaled by
; (64 + valve/2) / 64, and a valve at or below DEMAND_DECAY_LEVEL makes zones of
; that type shrink. A new city therefore starts with industry wanted, housing
; follows the jobs, and shops follow the people.
;
; The meter is 4x6 chars (32x48 px) of the empty left-rail panel under the
; tool buttons: three bars R (green), C (blue), I (yellow) growing up from a
; centre line for positive demand and down for negative. The pixels are
; written straight into its own FCM chars (DEMAND_METER_CHAR_BASE..+23), so the
; screen codes only need placing when the chrome is redrawn.
;=======================================================================================

DEMAND_EXT_RES          = 12        ; ~200 people the region would send anyway
DEMAND_EXT_IND          = 25        ; ~400 dev of outside market for factories
DEMAND_MIN_DEN          = 16        ; small-city floor so the first zones don't swing +-64
DEMAND_TAX_STEP         = 4         ; valve points per tax point away from 7%
DEMAND_DECAY_LEVEL      = -48       ; at/below this a zone type shrinks
DEMAND_MAX              = 64
DEMAND_CAP              = -24       ; capped valve ceiling (growth slows, no decay)
DEMAND_SPECIAL_BONUS    = 12        ; valve bonus while the special building exists
DEMAND_STADIUM_POP      = 3200      ; residents before a stadium is wanted
DEMAND_SEAPORT_DEV      = 2400      ; industrial dev before a seaport is wanted
DEMAND_AIRPORT_DEV      = 2400      ; commercial dev before an airport is wanted
SPECIAL_STADIUM         = 0         ; demand_have / demand_need index
SPECIAL_SEAPORT         = 1
SPECIAL_AIRPORT         = 2

METER_COL               = 0
METER_ROW               = UI_TOOL_ROW_TOP + 16      ; just under the 8 rows of 2x2 rail buttons
METER_COLS              = 4
METER_ROWS              = 6
METER_W                 = METER_COLS * 8            ; 32 px
METER_H                 = METER_ROWS * 8            ; 48 px
METER_MID               = 19        ; centre line (y)
METER_BAR_MAX           = 15        ; px each way
METER_BAR_W             = 6
METER_LBL_Y             = 38        ; top of the R/C/I letters
METER_C_BG              = $0C       ; rail panel grey
METER_C_DARK            = $0B
METER_C_LIGHT           = $0F
METER_C_FACE            = $0F       ; white meter face
METER_PHYS              = DBL_CHAR_ADDR + DEMAND_METER_CHAR_BASE * 128   ; 640-mode doubled chars
        .cerror METER_ROW + METER_ROWS > VIEW_ROWS, "demand meter runs off the bottom of the screen"

;---------------------------------------------------------------------------------------
; Public API
;---------------------------------------------------------------------------------------

demand_init:
        lda #0
        sta demand_res
        sta demand_com
        sta demand_ind
        jsr demand_compute_valves
        jmp demand_meter_draw

; Monthly (and after a disk load): count the special buildings, recompute the
; valves and repaint the meter pixels.
demand_compute:
        jsr demand_count_special
        jsr demand_compute_valves
        jmp demand_meter_draw

; Put the meter's 24 screen codes on the rail (after the chrome panel fill).
demand_meter_place:
        lda #0
        sta dm_cy
_dmp_row:
        lda #0
        sta dm_cx
_dmp_col:
        ; id = base + cy*4 + cx
        lda dm_cy
        asl
        asl
        clc
        adc dm_cx
        clc
        adc #<DEMAND_METER_CHAR_BASE
        pha
        lda #>DEMAND_METER_CHAR_BASE
        adc #0
        sta snc_char_hi
        lda dm_cx
        clc
        adc #METER_COL
        tax
        lda dm_cy
        clc
        adc #METER_ROW
        tay
        pla
        jsr set_fcm_char16
        inc dm_cx
        lda dm_cx
        cmp #METER_COLS
        bne _dmp_col
        inc dm_cy
        lda dm_cy
        cmp #METER_ROWS
        bne _dmp_row
        rts

;---------------------------------------------------------------------------------------
; Valves
;---------------------------------------------------------------------------------------

demand_compute_valves:
        ; R = population >> 4 (24-bit -> 16-bit)
        lda population
        sta dm_r
        lda population+1
        sta dm_r+1
        lda population+2
        sta dm_tmp
        ldx #4
-       lsr dm_tmp
        ror dm_r+1
        ror dm_r
        dex
        bne -
        ; C = sum(commercial dev) >> 4
        lda #0
        sta dm_c
        sta dm_c+1
        sta dm_tmp
        ldx #0
-       cpx commercial_count
        bcs +
        clc
        lda dm_c
        adc commercial_dev_lo_arr,x
        sta dm_c
        lda dm_c+1
        adc commercial_dev_hi_arr,x
        sta dm_c+1
        bcc ++
        inc dm_tmp
+
+       inx
        cpx commercial_count
        bcc -
        ldx #4
-       lsr dm_tmp
        ror dm_c+1
        ror dm_c
        dex
        bne -
        ; I = sum(industrial dev) >> 4
        lda #0
        sta dm_i
        sta dm_i+1
        sta dm_tmp
        ldx #0
-       cpx industrial_count
        bcs +
        clc
        lda dm_i
        adc industrial_dev_lo_arr,x
        sta dm_i
        lda dm_i+1
        adc industrial_dev_hi_arr,x
        sta dm_i+1
        bcc ++
        inc dm_tmp
+
+       inx
        cpx industrial_count
        bcc -
        ldx #4
-       lsr dm_tmp
        ror dm_i+1
        ror dm_i
        dex
        bne -

        ; --- residential: wants C + I + EXT ---
        clc
        lda dm_c
        adc dm_i
        sta dv_target
        lda dm_c+1
        adc dm_i+1
        sta dv_target+1
        clc
        lda dv_target
        adc #DEMAND_EXT_RES
        sta dv_target
        bcc +
        inc dv_target+1
+       lda dm_r
        sta dv_actual
        lda dm_r+1
        sta dv_actual+1
        jsr dv_valve
        ldy finance_res_tax_rate
        jsr dv_apply_tax_diff       ; difficulty shift (lowram.asm)
        ldx #SPECIAL_STADIUM
        jsr dv_special
        sta demand_res

        ; --- commercial: wants R / 2 ---
        lda dm_r+1
        lsr
        sta dv_target+1
        lda dm_r
        ror
        sta dv_target
        lda dm_c
        sta dv_actual
        lda dm_c+1
        sta dv_actual+1
        jsr dv_valve
        ldy finance_com_tax_rate
        jsr dv_apply_tax_diff       ; difficulty shift (lowram.asm)
        ldx #SPECIAL_AIRPORT
        jsr dv_special
        sta demand_com

        ; --- industrial: wants R / 2 + EXT ---
        lda dm_r+1
        lsr
        sta dv_target+1
        lda dm_r
        ror
        clc
        adc #DEMAND_EXT_IND
        sta dv_target
        bcc +
        inc dv_target+1
+       lda dm_i
        sta dv_actual
        lda dm_i+1
        sta dv_actual+1
        jsr dv_valve
        ldy finance_ind_tax_rate
        jsr dv_apply_tax_diff       ; difficulty shift (lowram.asm)
        ldx #SPECIAL_SEAPORT
        jsr dv_special
        sta demand_ind
        rts

; A = valve, X = SPECIAL_*, dv_actual = what is built (R/C/I, /16 units).
; Returns the valve capped (building wanted but missing) or with the bonus
; (building present); sets demand_need,x.
dv_special:
        sta dv_val
        lda #0
        sta demand_need,x
        lda demand_have,x
        bne _dvs_bonus
        lda dv_actual+1
        bne _dvs_wanted
        lda dv_actual
        cmp dv_special_size,x
        bcc _dvs_keep
_dvs_wanted:
        inc demand_need,x
        lda dv_val                  ; signed min(valve, DEMAND_CAP)
        sec
        sbc #DEMAND_CAP & $FF
        bvc +
        eor #$80
+       bmi _dvs_keep               ; valve < cap
        lda #DEMAND_CAP & $FF
        rts
_dvs_bonus:
        lda dv_val
        clc
        adc #DEMAND_SPECIAL_BONUS
        bmi _dvs_out                ; still negative
        cmp #DEMAND_MAX+1
        bcc _dvs_out
        lda #DEMAND_MAX
_dvs_out:
        rts
_dvs_keep:
        lda dv_val
        rts

; Count powered stadium / seaport / airport origins on the whole map into
; demand_have (saturating at 255 is not needed: < 256 fit in the map). The
; power marker for a cell sits at the same offset in ATTIC_POWER_PHYS, which
; differs from ATTIC_MAP_PHYS only in its third byte, so MAP_PTR+2 is swapped
; for the one read.
demand_count_special:
        lda #0
        sta demand_have
        sta demand_have+1
        sta demand_have+2
        lda #<ATTIC_MAP_PHYS
        sta MAP_PTR
        lda #>ATTIC_MAP_PHYS
        sta MAP_PTR+1
        lda #`ATTIC_MAP_PHYS
        sta MAP_PTR+2
        lda #(ATTIC_MAP_PHYS >> 24)
        sta MAP_PTR+3
        lda #FIN_SCAN_FULL_PAGES+1  ; pages left, the partial last one included
        sta dm_tmp                  ; (same page split as finance_scan_map_monthly_costs)
_dcs_page:
        ldz #0
_dcs_cell:
        lda [MAP_PTR],z
        ldx #2
-       cmp dv_special_origin,x
        beq _dcs_hit
        dex
        bpl -
_dcs_next:
        inz
        beq _dcs_page_done
        lda dm_tmp
        cmp #1
        bne _dcs_cell
        cpz #FIN_SCAN_REMAINDER     ; last, partial page
        bcc _dcs_cell
        rts
_dcs_page_done:
        inc MAP_PTR+1
        dec dm_tmp
        bra _dcs_page
_dcs_hit:
        lda #`ATTIC_POWER_PHYS
        sta MAP_PTR+2
        lda [MAP_PTR],z
        tay
        lda #`ATTIC_MAP_PHYS
        sta MAP_PTR+2
        tya
        beq _dcs_next               ; unpowered building does not count
        inc demand_have,x
        tza                         ; remember where (map offset) for actors.asm
        sta dv_special_pos_lo,x
        lda MAP_PTR+1
        sta dv_special_pos_hi,x
        bra _dcs_next
        .cerror (ATTIC_MAP_PHYS & $FFFF) != 0, "dv_special_pos assumes the map starts on a bank boundary"
        .cerror (ATTIC_POWER_PHYS ^ ATTIC_MAP_PHYS) & $FF00FFFF != 0, "power / map arrays must differ only in byte 2"
        .cerror FIN_SCAN_FULL_PAGES * 256 + FIN_SCAN_REMAINDER != CELL_COLS * CELL_ROWS, "special-building scan must cover the map exactly"
        .cerror FIN_SCAN_REMAINDER == 0, "special-building scan expects a partial last page"

; A = signed valve -64..64 from dv_target / dv_actual (16-bit unsigned).
dv_valve:
        ; den = max(target, actual, DEMAND_MIN_DEN)
        lda dv_target
        sta div_den
        lda dv_target+1
        sta div_den+1
        lda dv_actual
        cmp div_den
        lda dv_actual+1
        sbc div_den+1
        bcc +
        lda dv_actual
        sta div_den
        lda dv_actual+1
        sta div_den+1
+       lda div_den+1
        bne +
        lda div_den
        cmp #DEMAND_MIN_DEN
        bcs +
        lda #DEMAND_MIN_DEN
        sta div_den
+       ; |diff| and its sign
        lda #0
        sta dv_neg
        sec
        lda dv_target
        sbc dv_actual
        sta div_num
        lda dv_target+1
        sbc dv_actual+1
        sta div_num+1
        bcs +
        inc dv_neg
        sec
        lda #0
        sbc div_num
        sta div_num
        lda #0
        sbc div_num+1
        sta div_num+1
+       ; keep den < 1024 so |diff| * 64 fits 16 bits (|diff| <= den)
-       lda div_den+1
        cmp #4
        bcc +
        lsr div_den+1
        ror div_den
        lsr div_num+1
        ror div_num
        bra -
+       ldx #6
-       asl div_num
        rol div_num+1
        dex
        bne -
        jsr div16                   ; div_num = |diff| * 64 / den  (0..64)
        lda div_num
        cmp #DEMAND_MAX+1
        bcc +
        lda #DEMAND_MAX
+       ldx dv_neg
        beq +
        eor #$FF
        inc a
+       rts

; A = clamp(A - (Y - TAX_NEUTRAL_RATE) * DEMAND_TAX_STEP, -64, 64). Signed.
dv_apply_tax:
        sta dv_val
        lda #0
        sta dv_val+1
        lda dv_val
        bpl +
        lda #$FF
        sta dv_val+1
+       tya
        sec
        sbc #TAX_NEUTRAL_RATE       ; signed tax delta
        sta dv_tmp
        ldx #DEMAND_TAX_STEP
-       ; dv_val -= delta (sign-extended), DEMAND_TAX_STEP times
        lda dv_tmp
        bmi _dat_low_tax
        sec
        lda dv_val
        sbc dv_tmp
        sta dv_val
        lda dv_val+1
        sbc #0
        sta dv_val+1
        bra _dat_next
_dat_low_tax:
        sec
        lda dv_val
        sbc dv_tmp
        sta dv_val
        lda dv_val+1
        sbc #$FF
        sta dv_val+1
_dat_next:
        dex
        bne -
        ; clamp
        lda dv_val+1
        bmi _dat_neg
        bne _dat_max
        lda dv_val
        cmp #DEMAND_MAX+1
        bcc _dat_done
_dat_max:
        lda #DEMAND_MAX
        rts
_dat_neg:
        cmp #$FF
        bne _dat_min
        lda dv_val
        cmp #(-DEMAND_MAX) & $FF
        bcs _dat_done
_dat_min:
        lda #(-DEMAND_MAX) & $FF
        rts
_dat_done:
        lda dv_val
        rts

;---------------------------------------------------------------------------------------
; Meter pixels
;---------------------------------------------------------------------------------------

demand_meter_draw:
        ; bar heights = valve / 4, clamped to +-METER_BAR_MAX
        ldx #2
-       lda demand_res,x
        cmp #$80
        ror
        cmp #$80
        ror
        bmi +
        cmp #METER_BAR_MAX+1
        bcc ++
        lda #METER_BAR_MAX
        bra ++
+       cmp #(-METER_BAR_MAX) & $FF
        bcs +
        lda #(-METER_BAR_MAX) & $FF
+       sta dm_bar_h,x
        dex
        bpl -

        ; 640-mode doubled layout: a char row is 4 logical chars = 8 physical
        ; chars = 512 bytes, written as two 256-byte halves (dm_h). For byte z of
        ; half h: x = h*16 + (z>>7)*8 + ((z>>6)&1)*4 + ((z&7)>>1),
        ;         y = cy*8 + ((z>>3)&7); each low-res pixel lands in two bytes.
        lda #0
        sta dm_cy
_dmd_row:
        lda #0
        sta dm_h
_dmd_half:
        lda #<METER_PHYS            ; PTR = METER_PHYS + cy*512 + h*256
        sta PTR
        lda dm_cy
        asl
        clc
        adc dm_h
        clc
        adc #>METER_PHYS
        sta PTR+1
        lda #`METER_PHYS
        adc #0
        sta PTR+2
        lda #0
        sta PTR+3
        ldz #0
_dmd_pix:
        tza
        and #7
        lsr
        sta dm_x
        tza
        and #$C0
        lsr
        lsr
        lsr
        lsr
        ora dm_x
        sta dm_x
        lda dm_h
        asl
        asl
        asl
        asl
        ora dm_x
        sta dm_x
        tza
        lsr
        lsr
        lsr
        and #7
        sta dm_y
        lda dm_cy
        asl
        asl
        asl
        ora dm_y
        sta dm_y
        jsr dm_pixel
        sta [PTR],z
        inz
        bne _dmd_pix
        inc dm_h
        lda dm_h
        cmp #2
        bne _dmd_half
        inc dm_cy
        lda dm_cy
        cmp #METER_ROWS
        bne _dmd_row
        rts

; A = colour of meter pixel (dm_x, dm_y). Preserves Z.
dm_pixel:
        ; outer 1 px margin = panel grey
        lda dm_x
        beq _dpx_bg
        cmp #METER_W-1
        beq _dpx_bg
        lda dm_y
        beq _dpx_bg
        cmp #METER_H-1
        beq _dpx_bg
        ; sunken frame: dark top/left, light bottom/right
        cmp #1
        beq _dpx_dark
        lda dm_x
        cmp #1
        beq _dpx_dark
        cmp #METER_W-2
        beq _dpx_light
        lda dm_y
        cmp #METER_H-2
        beq _dpx_light
        ; R/C/I letters
        cmp #METER_LBL_Y
        bcc _dpx_not_lbl
        cmp #METER_LBL_Y+7
        bcs _dpx_not_lbl
        ldx #2
-       lda dm_x
        sec
        sbc dm_bar_x,x
        bcc +
        cmp #5
        bcs +
        tay                         ; column 0..4 within the glyph
        lda dm_y
        sec
        sbc #METER_LBL_Y
        clc
        adc dm_glyph_off,x
        phx
        tax
        lda dm_glyphs,x
        plx
        and dm_bit,y
        bne _dpx_text
+       dex
        bpl -
        bra _dpx_face
_dpx_not_lbl:
        ; centre line
        cmp #METER_MID
        beq _dpx_dark
        ; bars
        ldx #2
-       lda dm_x
        sec
        sbc dm_bar_x,x
        bcc _dpx_next_bar
        cmp #METER_BAR_W
        bcs _dpx_next_bar
        lda dm_bar_h,x
        beq _dpx_face
        bmi _dpx_down
        ; up: METER_MID - h <= y < METER_MID
        sta dm_tmp
        lda #METER_MID
        sec
        sbc dm_tmp
        sta dm_tmp
        lda dm_y
        cmp #METER_MID
        bcs _dpx_face
        cmp dm_tmp
        bcc _dpx_face
        lda dm_bar_c,x
        rts
_dpx_down:
        ; down: METER_MID < y <= METER_MID - h
        eor #$FF
        inc a
        clc
        adc #METER_MID
        sta dm_tmp
        lda dm_y
        cmp #METER_MID+1
        bcc _dpx_face
        cmp dm_tmp
        beq +
        bcs _dpx_face
+       lda dm_bar_c,x
        rts
_dpx_next_bar:
        dex
        bpl -
_dpx_face:
        lda #METER_C_FACE
        rts
_dpx_bg:
        lda #METER_C_BG
        rts
_dpx_dark:
        lda #METER_C_DARK
        rts
_dpx_light:
        lda #METER_C_LIGHT
        rts
_dpx_text:
        lda dm_lbl_c,x              ; X = the letter's bar
        rts

dm_bar_x:       .byte 4, 13, 22                 ; left edge of the R, C, I bars
dm_bar_c:       .byte $07, $08, $0A             ; residential green, commercial blue, power yellow
dm_lbl_c:       .byte INK_GREEN, PAL_NAVY, INK_AMBER   ; R / C / I letters: deeper bar colours
dm_glyph_off:   .byte 0, 7, 14
dm_bit:         .byte $10, $08, $04, $02, $01
dm_glyphs:      ; 5x7, bit 4 = leftmost column
        .byte %11110, %10001, %10001, %11110, %10100, %10010, %10001     ; R
        .byte %01110, %10001, %10000, %10000, %10000, %10001, %01110     ; C
        .byte %01110, %00100, %00100, %00100, %00100, %00100, %01110     ; I

;---------------------------------------------------------------------------------------
; State
;---------------------------------------------------------------------------------------
demand_res:     .byte 0     ; signed valves -64..64; keep the three adjacent
demand_com:     .byte 0     ; (lv_growth_scale and the meter index them by kind)
demand_ind:     .byte 0
demand_have:    .byte 0, 0, 0   ; powered stadium / seaport / airport count (SPECIAL_*)
demand_need:    .byte 0, 0, 0   ; 1 = city is big enough to want one and has none
dv_special_pos_lo: .byte 0, 0, 0   ; map offset of the last powered origin seen
dv_special_pos_hi: .byte 0, 0, 0   ; per SPECIAL_* (valid while demand_have > 0)
dv_special_size:   .byte DEMAND_STADIUM_POP / 16, DEMAND_SEAPORT_DEV / 16, DEMAND_AIRPORT_DEV / 16
dv_special_origin: .byte STADIUM_CELL_FIRST, SEAPORT_CELL_FIRST, AIRPORT_CELL_FIRST
dm_bar_h:       .byte 0, 0, 0
dm_r:           .word 0
dm_c:           .word 0
dm_i:           .word 0
dm_tmp:         .byte 0
dm_x:           .byte 0
dm_y:           .byte 0
dm_cx:          .byte 0
dm_cy:          .byte 0
dm_h:           .byte 0         ; 640 layout: which 256-byte half of the char row
dv_target:      .word 0
dv_actual:      .word 0
dv_neg:         .byte 0
dv_val:         .word 0
dv_tmp:         .byte 0
