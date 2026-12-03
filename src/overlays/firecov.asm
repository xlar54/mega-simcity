;=======================================================================================
; Fire-station coverage layer (shared by ovr-sim and ovr-mmap; .include'd).
;
; Same shape as the police pass in landvalue.asm: a Manhattan diamond of
; LV_POLICE_RADIUS blocks around every POWERED fire station, strength
; LV_POLICE_STRENGTH * fire funding / 100, minus LV_POLICE_FALLOFF per block,
; saturating sums. Lives in the spare layer slot LYR_FIRE ($08259000), outside
; landvalue's LYR_COUNT, so only these two overlays touch it. ovr-sim reads it
; to put fires out; ovr-mmap draws it as the FIRE COVER data overlay.
;=======================================================================================

LYR_FIRE                = $90
        .cerror LYR_FIRE < LYR_COUNT * $10, "LYR_FIRE overlaps a landvalue layer"
        .cerror LAYER_PHYS + LYR_FIRE * $100 + LAYER_BYTES > $8260000, "LYR_FIRE must stay inside the layer bank"

firecov_build:
        lda finance_fund_fire
        ldx #LV_POLICE_STRENGTH
        jsr lv_scale_pct
        sta fc_strength
        lda #0
        sta fc_row
_fcb_clear:
        lda fc_row
        ldx #LYR_FIRE
        ldy #LYR_SLOT0
        jsr lyr_row_ptr
        ldz #LAYER_STRIDE-1
        lda #0
-       sta [LYR_P0],z
        dez
        bpl -
        inc fc_row
        lda fc_row
        cmp #LAYER_PAD_ROWS
        bne _fcb_clear

        ldx #0
_fcb_station:
        cpx firestation_count
        bcc +
        rts
+       stx fc_idx
        lda firestation_org_x_arr,x
        sta city_ptr_x
        lda firestation_org_y_arr,x
        sta city_ptr_y
        jsr city_cell_ptr
        jsr power_ptr_into_map
        ldz #0
        lda [MAP_PTR],z
        bne +
        jmp _fcb_next_station       ; unpowered station: no coverage
+       ldx fc_idx
        lda firestation_org_x_arr,x
        clc
        adc #1
        lsr
        lsr
        sta fc_cx
        lda firestation_org_y_arr,x
        clc
        adc #1
        lsr
        lsr
        sta fc_cy
        lda #(-LV_POLICE_RADIUS) & $FF
        sta fc_dy
_fcb_dy:
        lda fc_cy
        clc
        adc fc_dy
        cmp #LAYER_ROWS
        bcs _fcb_next_dy
        inc a
        ldx #LYR_FIRE
        ldy #LYR_SLOT0
        jsr lyr_row_ptr
        lda #(-LV_POLICE_RADIUS) & $FF
        sta fc_dx
_fcb_dx:
        lda fc_dx
        bpl +
        eor #$FF
        inc a
+       sta fc_tmp
        lda fc_dy
        bpl +
        eor #$FF
        inc a
+       clc
        adc fc_tmp
        cmp #LV_POLICE_RADIUS+1
        bcs _fcb_next_dx
        tax
        lda fc_strength
_fcb_fall:
        cpx #0
        beq _fcb_have
        sec
        sbc #LV_POLICE_FALLOFF
        bcs +
        lda #0
+       dex
        bra _fcb_fall
_fcb_have:
        sta fc_tmp
        lda fc_cx
        clc
        adc fc_dx
        cmp #LAYER_COLS
        bcs _fcb_next_dx
        inc a
        taz
        clc
        lda [LYR_P0],z
        adc fc_tmp
        bcc +
        lda #$FF
+       sta [LYR_P0],z
_fcb_next_dx:
        inc fc_dx
        lda fc_dx
        cmp #LV_POLICE_RADIUS+1
        bne _fcb_dx
_fcb_next_dy:
        inc fc_dy
        lda fc_dy
        cmp #LV_POLICE_RADIUS+1
        bne _fcb_dy
_fcb_next_station:
        ldx fc_idx
        inx
        jmp _fcb_station

fc_strength:    .byte 0
fc_row:         .byte 0
fc_idx:         .byte 0
fc_cx:          .byte 0
fc_cy:          .byte 0
fc_dx:          .byte 0
fc_dy:          .byte 0
fc_tmp:         .byte 0
