;=======================================================================================
; TILE-EDIT: the tileset document (MCTS format, docs/TILESET_FORMAT.md).
;
; The editor always holds one tileset:
;   * its characters, tile after tile, at char ids 0 .. te_ts_total-1 in CHAR_DATA
;     (the browser shows them; a tile is first + row * width + column),
;   * its tile table in bank 1 at TE_TBL_ADDR (16 bytes a tile, exactly as in the
;     file: ID, width, height, flags, category, name),
;   * its palette in te_palette_red / green / blue (VIC-IV byte order, as in the
;     file), and its name in te_ts_name.
; te_tf_lo / te_tf_hi[i] is tile i's first character (te_reindex); entry
; te_ts_ntiles holds the total, so tile i's characters end at entry i+1.
;
; Everything outside bank 0 is reached by DMA (te_dma / te_dma_fill), never by a
; zero-page pointer, so nothing here cares what the KERNAL does with zero page
; between CHROUTs while saving.
;=======================================================================================

TE_TBL_ADDR             = $12000        ; bank 1: TE_MAX_TILES * 16 bytes
TE_MAX_TILES            = 255           ; tile indexes fit in X
TE_DOC_CHARS            = TE_EDITOR_CHAR_BASE   ; document characters 0 .. this-1
TE_VIEW_MAX             = 3             ; the grid shows 3x3 chars of a tile, 1:1 (scroll for more)
TE_TILE_MAX             = 32            ; widest / tallest tile the editor makes
TE_SCRATCH_A            = $8000000      ; Attic scratch for resizing a tile
TE_SCRATCH_B            = $8010000
TE_ENT_NAME             = 6             ; tile entry: name offset, 10 bytes
TE_NAME_LEN             = 10

;---------------------------------------------------------------------------------------
; DMA helpers. te_dm_src / te_dm_dst are 28-bit addresses (4 bytes, low first),
; te_dm_cnt the byte count. te_dma copies, te_dma_fill fills te_dm_dst with
; te_dm_fill. Bank-0 buffers are just their 16-bit address.
;---------------------------------------------------------------------------------------
te_dma:
        lda #$00
        sta te_dmal_cmd
        bra te_dmal_go
te_dma_fill:
        lda #$03
        sta te_dmal_cmd
        lda te_dm_fill
        sta te_dm_src
        lda #0
        sta te_dm_src+1
        sta te_dm_src+2
        sta te_dm_src+3
te_dmal_go:
        lda te_dm_cnt
        ora te_dm_cnt+1
        beq te_dmal_none                ; a count of 0 means 64 KB to the DMA
        lda te_dm_cnt
        sta te_dmal_cnt
        lda te_dm_cnt+1
        sta te_dmal_cnt+1
        lda te_dm_src
        sta te_dmal_src
        lda te_dm_src+1
        sta te_dmal_src+1
        lda te_dm_src+2
        and #$0F
        sta te_dmal_sbk
        lda te_dm_src+2
        lsr
        lsr
        lsr
        lsr
        sta te_dmal_smb
        lda te_dm_src+3
        asl
        asl
        asl
        asl
        ora te_dmal_smb
        sta te_dmal_smb
        lda te_dm_dst
        sta te_dmal_dst
        lda te_dm_dst+1
        sta te_dmal_dst+1
        lda te_dm_dst+2
        and #$0F
        sta te_dmal_dbk
        lda te_dm_dst+2
        lsr
        lsr
        lsr
        lsr
        sta te_dmal_dmb
        lda te_dm_dst+3
        asl
        asl
        asl
        asl
        ora te_dmal_dmb
        sta te_dmal_dmb
        lda #$00
        sta $D707
        .byte $80
te_dmal_smb:
        .byte 0
        .byte $81
te_dmal_dmb:
        .byte 0
        .byte $00
te_dmal_cmd:
        .byte 0
te_dmal_cnt:
        .word 0
te_dmal_src:
        .word 0
te_dmal_sbk:
        .byte 0
te_dmal_dst:
        .word 0
te_dmal_dbk:
        .byte 0
        .byte $00
        .word $0000
te_dmal_none:
        rts

; te_set_src_char / te_set_dst_char: CHAR_DATA + (A low, X high) * 64.
te_set_src_char:
        jsr te_char_addr
        ldx #3
-       lda te_addr,x
        sta te_dm_src,x
        dex
        bpl -
        rts
te_set_dst_char:
        jsr te_char_addr
        ldx #3
-       lda te_addr,x
        sta te_dm_dst,x
        dex
        bpl -
        rts

; te_addr = CHAR_DATA + (A low, X high) * 64
te_char_addr:
        sta te_addr
        stx te_addr+1
        lda #0
        sta te_addr+2
        sta te_addr+3
        ldx #6
-       asl te_addr
        rol te_addr+1
        rol te_addr+2
        dex
        bne -
        clc
        lda te_addr+2
        adc #`CHAR_DATA
        sta te_addr+2
        rts

; te_dm_cnt = (A low, X high) * 64
te_cnt_chars:
        sta te_dm_cnt
        stx te_dm_cnt+1
        ldx #6
-       asl te_dm_cnt
        rol te_dm_cnt+1
        dex
        bne -
        rts

; te_ent <-> tile X's table entry
te_ent_get:
        jsr te_ent_addr
        ldx #3
-       lda te_addr,x
        sta te_dm_src,x
        dex
        bpl -
        lda #<te_ent
        sta te_dm_dst
        lda #>te_ent
        sta te_dm_dst+1
        lda #0
        sta te_dm_dst+2
        sta te_dm_dst+3
        bra te_ent_copy
te_ent_put:
        jsr te_ent_addr
        ldx #3
-       lda te_addr,x
        sta te_dm_dst,x
        dex
        bpl -
        lda #<te_ent
        sta te_dm_src
        lda #>te_ent
        sta te_dm_src+1
        lda #0
        sta te_dm_src+2
        sta te_dm_src+3
te_ent_copy:
        lda #16
        sta te_dm_cnt
        lda #0
        sta te_dm_cnt+1
        jmp te_dma

; te_addr = TE_TBL_ADDR + X * 16
te_ent_addr:
        txa
        asl
        asl
        asl
        asl
        sta te_addr
        txa
        lsr
        lsr
        lsr
        lsr
        clc
        adc #>TE_TBL_ADDR
        sta te_addr+1
        lda #`TE_TBL_ADDR
        sta te_addr+2
        lda #0
        sta te_addr+3
        rts

; A * te_mul_b -> te_mul (16 bits), via the hardware multiplier.
te_mul8:
        sta MULTINA
        lda te_mul_b
        sta MULTINB
        lda #0
        sta MULTINA+1
        sta MULTINA+2
        sta MULTINA+3
        sta MULTINB+1
        sta MULTINB+2
        sta MULTINB+3
        lda MULTOUT
        sta te_mul
        lda MULTOUT+1
        sta te_mul+1
        rts

;---------------------------------------------------------------------------------------
; te_reindex: each tile's first character, and the total. Carry set if the
; characters no longer fit (te_ts_total > TE_DOC_CHARS).
;---------------------------------------------------------------------------------------
te_reindex:
        lda #0
        sta te_ts_total
        sta te_ts_total+1
        ldx #0
_te_ri_loop:
        lda te_ts_total
        sta te_tf_lo,x
        lda te_ts_total+1
        sta te_tf_hi,x
        cpx te_ts_ntiles
        beq _te_ri_done
        phx
        jsr te_ent_get
        lda te_ent+3
        sta te_mul_b
        lda te_ent+2
        jsr te_mul8
        plx
        clc
        lda te_ts_total
        adc te_mul
        sta te_ts_total
        lda te_ts_total+1
        adc te_mul+1
        sta te_ts_total+1
        inx
        bra _te_ri_loop
_te_ri_done:
        lda te_ts_total+1
        cmp #>(TE_DOC_CHARS + 1)
        bne +
        lda te_ts_total
        cmp #<(TE_DOC_CHARS + 1)
+       rts                             ; carry set: total >= TE_DOC_CHARS + 1

; te_find_char (word) -> X = its tile, carry clear; carry set if no tile has it.
te_tile_of_char:
        ldx #0
-       cpx te_ts_ntiles
        beq _te_toc_no
        lda te_find_char+1
        cmp te_tf_hi+1,x
        bcc _te_toc_yes
        bne +
        lda te_find_char
        cmp te_tf_lo+1,x
        bcc _te_toc_yes
+       inx
        bra -
_te_toc_yes:
        clc
        rts
_te_toc_no:
        sec
        rts

;---------------------------------------------------------------------------------------
; te_select_tile: X = tile index. Its first char becomes te_selected_char, its
; size te_tile_w / te_tile_h; the grid shows its top-left corner (up to
; TE_VIEW_MAX chars square). Redraw with te_load_selected_char_to_grid.
;---------------------------------------------------------------------------------------
te_select_tile:
        stx te_cur_tile
        lda te_tf_lo,x
        sta te_selected_char
        lda te_tf_hi,x
        sta te_selected_char+1
        jsr te_ent_get
        lda te_ent
        sta te_tile_id
        lda te_ent+1
        sta te_tile_id+1
        lda te_ent+2
        sta te_tile_w
        lda te_ent+3
        sta te_tile_h
        lda #0
        sta te_view_cx
        sta te_view_cy
        ; fall through
; Grid size from the tile and the view offset (clamped).
te_fit_view:
        lda te_tile_w
        cmp #TE_VIEW_MAX + 1
        bcc +
        lda #TE_VIEW_MAX
+       sta te_view_w
        lda te_tile_h
        cmp #TE_VIEW_MAX + 1
        bcc +
        lda #TE_VIEW_MAX
+       sta te_view_h
        sec                             ; view_cx <= w - view_w
        lda te_tile_w
        sbc te_view_w
        cmp te_view_cx
        bcs +
        sta te_view_cx
+       sec
        lda te_tile_h
        sbc te_view_h
        cmp te_view_cy
        bcs +
        sta te_view_cy
+       lda te_view_w
        asl
        asl
        asl
        sta te_grid_w
        lda te_view_h
        asl
        asl
        asl
        sta te_grid_h
        rts

;---------------------------------------------------------------------------------------
; te_new_document: one blank 2x2 tile, ID 1, and the default palette.
;---------------------------------------------------------------------------------------
te_new_document:
        jsr te_clear_editable_charset
        ldx #11
-       lda te_new_ts_name,x
        sta te_ts_name,x
        dex
        bpl -
        lda #0
        sta te_ts_ncol                  ; 256 colours
        ldx #15
-       lda te_new_entry,x
        sta te_ent,x
        dex
        bpl -
        ldx #0
        jsr te_ent_put
        lda #1
        sta te_ts_ntiles
        jsr te_reindex
        lda #0
        sta te_palette_loaded
        rts

;---------------------------------------------------------------------------------------
; te_mcts_load: KERNAL-LOAD te_filename_buf into the bank-5 stage and take it
; apart. Carry clear on success; carry set with X/Y = a message to print.
;---------------------------------------------------------------------------------------
TE_STAGE                = (TILESET_STAGE_BANK << 16) + TILESET_STAGE_ADDR + 2   ; the file body

te_mcts_load:
        lda #TILESET_STAGE_BANK
        ldx #$00
        jsr KERNAL_SETBNK
        lda #0
        ldx #8
        ldy #0
        jsr KERNAL_SETLFS
        lda te_filename_len
        ldx #<te_filename_buf
        ldy #>te_filename_buf
        jsr KERNAL_SETNAM
        lda #$40
        ldx #<TILESET_STAGE_ADDR
        ldy #>TILESET_STAGE_ADDR
        jsr KERNAL_LOAD
        bcc +
        ldx #<te_msg_load_fail
        ldy #>te_msg_load_fail
        rts
+       stx te_load_end
        sty te_load_end+1

        ; header -> te_hdr
        lda #<TE_STAGE
        ldx #>TE_STAGE
        ldy #`TE_STAGE
        jsr te_set_src
        lda #<te_hdr
        ldx #>te_hdr
        ldy #0
        jsr te_set_dst
        lda #64
        sta te_dm_cnt
        lda #0
        sta te_dm_cnt+1
        jsr te_dma
        ldx #3
-       lda te_hdr,x
        cmp te_magic,x
        bne _te_ml_notmcts
        dex
        bpl -
        lda te_hdr+4                    ; version 1, full-colour characters
        cmp #1
        bne _te_ml_notmcts
        lda te_hdr+7
        bne _te_ml_notmcts
        lda te_hdr+22                   ; 1 .. TE_MAX_TILES tiles
        bne _te_ml_toomany
        lda te_hdr+21                   ; (TE_MAX_TILES is 255: any low byte fits)
        beq _te_ml_notmcts

        ; the tile table -> TE_TBL_ADDR (it is the document's from here on)
        sta te_ts_ntiles
        lda te_hdr+5                    ; te_off = header length
        sta te_off
        lda te_hdr+6
        sta te_off+1
        jsr te_stage_src
        lda #<TE_TBL_ADDR
        ldx #>TE_TBL_ADDR
        ldy #`TE_TBL_ADDR
        jsr te_set_dst
        lda te_ts_ntiles                ; * 16
        sta te_dm_cnt
        lda #0
        sta te_dm_cnt+1
        ldx #4
-       asl te_dm_cnt
        rol te_dm_cnt+1
        dex
        bne -
        jsr te_dma
        jsr te_off_add_cnt              ; te_off = the palette
        ldx #11
-       lda te_hdr+8,x
        sta te_ts_name,x
        dex
        bpl -
        lda te_hdr+20
        sta te_ts_ncol
        jsr te_reindex
        bcc +
        ldx #<te_msg_too_big
        ldy #>te_msg_too_big
        rts
+
        ; the palette: unlisted colours are 0
        lda #0
        sta te_dm_fill
        lda #<te_palette_red
        ldx #>te_palette_red
        ldy #0
        jsr te_set_dst
        lda #<768
        sta te_dm_cnt
        lda #>768
        sta te_dm_cnt+1
        jsr te_dma_fill
        jsr te_ncol_cnt
        lda #<te_palette_red
        sta te_pal_dst
        lda #>te_palette_red
        sta te_pal_dst+1
        ldy #3
-       phy
        jsr te_stage_src
        lda te_pal_dst
        ldx te_pal_dst+1
        ldy #0
        jsr te_set_dst
        jsr te_ncol_cnt
        jsr te_dma
        jsr te_off_add_cnt
        inc te_pal_dst+1                ; red, green, blue are 256 apart
        ply
        dey
        bne -
        lda #1
        sta te_palette_loaded

        ; the characters (te_off) -> CHAR_DATA from char 0; the file must hold them
        lda te_ts_total
        ldx te_ts_total+1
        jsr te_cnt_chars
        clc
        lda te_off
        adc te_dm_cnt
        sta te_end
        lda te_off+1
        adc te_dm_cnt+1
        sta te_end+1
        bcs _te_ml_short
        lda te_load_end                 ; the body ends at load end - 2
        sec
        sbc #2
        sta te_addr
        lda te_load_end+1
        sbc #0
        sta te_addr+1
        ora te_addr                     ; a full 64 KB file wraps to 0: trust it
        beq +
        lda te_addr+1
        cmp te_end+1
        bcc _te_ml_short
        bne +
        lda te_addr
        cmp te_end
        bcc _te_ml_short
+       jsr te_clear_editable_charset
        jsr te_stage_src
        lda #<CHAR_DATA
        ldx #>CHAR_DATA
        ldy #`CHAR_DATA
        jsr te_set_dst
        lda te_ts_total
        ldx te_ts_total+1
        jsr te_cnt_chars
        jsr te_dma
        clc
        rts

_te_ml_notmcts:
        ldx #<te_msg_not_mcts
        ldy #>te_msg_not_mcts
        sec
        rts
_te_ml_toomany:
        ldx #<te_msg_too_many
        ldy #>te_msg_too_many
        sec
        rts
_te_ml_short:
        ldx #<te_msg_short
        ldy #>te_msg_short
        sec
        rts

; te_dm_src = TE_STAGE + te_off
te_stage_src:
        clc
        lda #<TE_STAGE
        adc te_off
        sta te_dm_src
        lda #>TE_STAGE
        adc te_off+1
        sta te_dm_src+1
        lda #`TE_STAGE
        adc #0
        sta te_dm_src+2
        lda #0
        sta te_dm_src+3
        rts

te_off_add_cnt:
        clc
        lda te_off
        adc te_dm_cnt
        sta te_off
        lda te_off+1
        adc te_dm_cnt+1
        sta te_off+1
        rts

; te_dm_cnt = palette colours (te_ts_ncol, 0 = 256)
te_ncol_cnt:
        lda te_ts_ncol
        sta te_dm_cnt
        lda #0
        sta te_dm_cnt+1
        lda te_ts_ncol
        bne +
        inc te_dm_cnt+1
+       rts

; te_dm_src / te_dm_dst = A low, X high, Y bank (MB 0)
te_set_src:
        sta te_dm_src
        stx te_dm_src+1
        sty te_dm_src+2
        lda #0
        sta te_dm_src+3
        rts
te_set_dst:
        sta te_dm_dst
        stx te_dm_dst+1
        sty te_dm_dst+2
        lda #0
        sta te_dm_dst+3
        rts

;---------------------------------------------------------------------------------------
; te_mcts_save: write the document as an MCTS file named te_filename_buf.
; Carry clear on success.
;---------------------------------------------------------------------------------------
te_mcts_save:
        jsr te_scratch_tileset          ; (the caller confirmed replacing it)
        jsr te_save_palette_count       ; te_ts_ncol: enough colours for every one set
        ; the header
        ldx #63
        lda #0
-       sta te_hdr,x
        dex
        bpl -
        ldx #3
-       lda te_magic,x
        sta te_hdr,x
        dex
        bpl -
        lda #1
        sta te_hdr+4
        lda #64
        sta te_hdr+5
        ldx #11
-       lda te_ts_name,x
        sta te_hdr+8,x
        dex
        bpl -
        lda te_ts_ncol
        sta te_hdr+20
        lda te_ts_ntiles
        sta te_hdr+21

        lda #1
        ldx #8
        ldy #1
        jsr KERNAL_SETLFS
        lda #$00
        ldx #$00
        jsr KERNAL_SETBNK
        jsr te_build_save_name
        lda te_save_len
        ldx #<te_save_buf
        ldy #>te_save_buf
        jsr KERNAL_SETNAM
        jsr KERNAL_OPEN
        bcs _te_ms_fail
        ldx #1
        jsr KERNAL_CHKOUT
        bcs _te_ms_close_fail

        lda #$00                        ; PRG load address
        jsr KERNAL_CHROUT
        lda #$00
        jsr KERNAL_CHROUT
        ldx #0
-       lda te_hdr,x
        phx
        jsr KERNAL_CHROUT
        plx
        inx
        cpx #64
        bne -

        lda #<TE_TBL_ADDR               ; the tile table
        ldx #>TE_TBL_ADDR
        ldy #`TE_TBL_ADDR
        jsr te_set_src
        lda te_ts_ntiles
        sta te_st_left
        lda #0
        sta te_st_left+1
        ldx #4
-       asl te_st_left
        rol te_st_left+1
        dex
        bne -
        jsr te_stream

        lda #<te_palette_red            ; the palette: red, green, blue
        sta te_pal_dst
        lda #>te_palette_red
        sta te_pal_dst+1
        ldy #3
-       phy
        lda te_pal_dst
        ldx te_pal_dst+1
        ldy #0
        jsr te_set_src
        jsr te_ncol_cnt
        lda te_dm_cnt
        sta te_st_left
        lda te_dm_cnt+1
        sta te_st_left+1
        jsr te_stream
        inc te_pal_dst+1
        ply
        dey
        bne -

        lda #<CHAR_DATA                 ; the characters
        ldx #>CHAR_DATA
        ldy #`CHAR_DATA
        jsr te_set_src
        lda te_ts_total
        ldx te_ts_total+1
        jsr te_cnt_chars
        lda te_dm_cnt
        sta te_st_left
        lda te_dm_cnt+1
        sta te_st_left+1
        jsr te_stream

        lda #1
        jsr KERNAL_CLOSE
        jsr KERNAL_CLRCHN
        clc
        rts
_te_ms_close_fail:
        lda #1
        jsr KERNAL_CLOSE
        jsr KERNAL_CLRCHN
_te_ms_fail:
        sec
        rts

; CHROUT te_st_left bytes from te_dm_src, 256 at a time through te_save_chunk_buf.
te_stream:
        lda te_st_left
        ora te_st_left+1
        beq _te_st_done
        lda te_st_left+1
        beq +
        lda #0                          ; a whole 256
        sta te_dm_cnt
        lda #1
        sta te_dm_cnt+1
        bra ++
+       lda te_st_left
        sta te_dm_cnt
        lda #0
        sta te_dm_cnt+1
+       lda #<te_save_chunk_buf
        ldx #>te_save_chunk_buf
        ldy #0
        jsr te_set_dst
        jsr te_dma
        ldx #0
-       lda te_save_chunk_buf,x
        phx
        jsr KERNAL_CHROUT
        plx
        inx
        cpx te_dm_cnt                   ; 0 for a whole 256: runs until X wraps
        bne -
        clc                             ; next block
        lda te_dm_src
        adc te_dm_cnt
        sta te_dm_src
        lda te_dm_src+1
        adc te_dm_cnt+1
        sta te_dm_src+1
        lda te_dm_src+2
        adc #0
        sta te_dm_src+2
        sec
        lda te_st_left
        sbc te_dm_cnt
        sta te_st_left
        lda te_st_left+1
        sbc te_dm_cnt+1
        sta te_st_left+1
        bra te_stream
_te_st_done:
        rts

; te_ts_ncol: as loaded, but raised to cover every colour that is not black.
te_save_palette_count:
        lda te_ts_ncol
        beq _te_spc_done                ; 256 already
        ldx #255
-       lda te_palette_red,x
        ora te_palette_green,x
        ora te_palette_blue,x
        bne +
        dex
        cpx te_ts_ncol
        bcs -
        rts
+       inx                             ; colours 0 .. X
        stx te_ts_ncol                  ; (X = 255 -> 0 = 256)
_te_spc_done:
        rts

;---------------------------------------------------------------------------------------
; te_add_tile: a new blank tile at the end, the size of the current one, with
; the next free ID. Carry set if there is no room.
;---------------------------------------------------------------------------------------
te_add_tile:
        lda te_ts_ntiles
        cmp #TE_MAX_TILES
        bcs _te_at_no
        lda te_tile_h                   ; room for w * h more characters?
        sta te_mul_b
        lda te_tile_w
        jsr te_mul8
        clc
        lda te_ts_total
        adc te_mul
        sta te_end
        lda te_ts_total+1
        adc te_mul+1
        sta te_end+1
        cmp #>(TE_DOC_CHARS + 1)
        bne +
        lda te_end
        cmp #<(TE_DOC_CHARS + 1)
+       bcs _te_at_no
        ; next ID: one more than the highest
        lda #0
        sta te_new_id
        sta te_new_id+1
        ldx #0
_te_at_scan:
        cpx te_ts_ntiles
        beq _te_at_scanned
        phx
        jsr te_ent_get
        plx
        lda te_ent+1
        cmp te_new_id+1
        bcc _te_at_next
        bne _te_at_take
        lda te_ent
        cmp te_new_id
        bcc _te_at_next
_te_at_take:
        lda te_ent
        sta te_new_id
        lda te_ent+1
        sta te_new_id+1
_te_at_next:
        inx
        bra _te_at_scan
_te_at_scanned:
        inc te_new_id
        bne +
        inc te_new_id+1
+       ldx #15
-       lda te_new_entry,x
        sta te_ent,x
        dex
        bpl -
        lda te_new_id
        sta te_ent
        lda te_new_id+1
        sta te_ent+1
        lda te_tile_w
        sta te_ent+2
        lda te_tile_h
        sta te_ent+3
        ldx te_ts_ntiles
        jsr te_ent_put
        lda te_ts_total                 ; its characters start blank
        ldx te_ts_total+1
        jsr te_set_dst_char
        lda te_mul
        ldx te_mul+1
        jsr te_cnt_chars
        lda #0
        sta te_dm_fill
        jsr te_dma_fill
        inc te_ts_ntiles
        jsr te_reindex
        ldx te_ts_ntiles
        dex
        jsr te_select_tile
        clc
        rts
_te_at_no:
        sec
        rts

;---------------------------------------------------------------------------------------
; te_resize_tile: the current tile becomes te_new_w x te_new_h characters. What
; was at a (column, row) stays there; new cells are blank; cells outside the
; new size are dropped. Everything after the tile moves. Carry set if it would
; not fit.
;---------------------------------------------------------------------------------------
te_resize_tile:
        lda te_tile_h                   ; old count
        sta te_mul_b
        lda te_tile_w
        jsr te_mul8
        lda te_mul
        sta te_rs_old
        lda te_mul+1
        sta te_rs_old+1
        lda te_new_h                    ; new count
        sta te_mul_b
        lda te_new_w
        jsr te_mul8
        lda te_mul
        sta te_rs_new
        lda te_mul+1
        sta te_rs_new+1
        sec                             ; new total = total - old + new
        lda te_ts_total
        sbc te_rs_old
        sta te_end
        lda te_ts_total+1
        sbc te_rs_old+1
        sta te_end+1
        clc
        lda te_end
        adc te_rs_new
        sta te_end
        lda te_end+1
        adc te_rs_new+1
        sta te_end+1
        cmp #>(TE_DOC_CHARS + 1)
        bne +
        lda te_end
        cmp #<(TE_DOC_CHARS + 1)
+       bcc +
        rts                             ; carry set: no room
+
        ; the tile -> scratch A, everything after it -> scratch B
        lda te_selected_char
        ldx te_selected_char+1
        jsr te_set_src_char
        lda #<TE_SCRATCH_A
        ldx #>TE_SCRATCH_A
        ldy #`TE_SCRATCH_A
        jsr te_set_dst
        lda #TE_SCRATCH_A >> 24
        sta te_dm_dst+3
        lda te_rs_old
        ldx te_rs_old+1
        jsr te_cnt_chars
        jsr te_dma
        clc                             ; tail = first + old .. total
        lda te_selected_char
        adc te_rs_old
        sta te_rs_tail
        lda te_selected_char+1
        adc te_rs_old+1
        sta te_rs_tail+1
        sec
        lda te_ts_total
        sbc te_rs_tail
        sta te_rs_len
        lda te_ts_total+1
        sbc te_rs_tail+1
        sta te_rs_len+1
        lda te_rs_tail
        ldx te_rs_tail+1
        jsr te_set_src_char
        lda #<TE_SCRATCH_B
        ldx #>TE_SCRATCH_B
        ldy #`TE_SCRATCH_B
        jsr te_set_dst
        lda #TE_SCRATCH_B >> 24
        sta te_dm_dst+3
        lda te_rs_len
        ldx te_rs_len+1
        jsr te_cnt_chars
        jsr te_dma

        ; the tile at its new size, cell by cell
        lda #0
        sta te_rs_r
_te_rs_row:
        lda #0
        sta te_rs_c
_te_rs_col:
        lda te_rs_r                     ; destination: first + r * new_w + c
        sta te_mul_b
        lda te_new_w
        jsr te_mul8
        clc
        lda te_mul
        adc te_rs_c
        sta te_end
        lda te_mul+1
        adc #0
        sta te_end+1
        clc
        lda te_end
        adc te_selected_char
        pha
        lda te_end+1
        adc te_selected_char+1
        tax
        pla
        jsr te_set_dst_char
        lda #64
        sta te_dm_cnt
        lda #0
        sta te_dm_cnt+1
        lda te_rs_c                     ; inside the old tile? copy, else blank
        cmp te_tile_w
        bcs _te_rs_blank
        lda te_rs_r
        cmp te_tile_h
        bcs _te_rs_blank
        lda te_rs_r                     ; source: scratch A + (r * old_w + c) * 64
        sta te_mul_b
        lda te_tile_w
        jsr te_mul8
        clc
        lda te_mul
        adc te_rs_c
        sta te_dm_src
        lda te_mul+1
        adc #0
        sta te_dm_src+1
        lda #0
        sta te_dm_src+2
        ldx #6
-       asl te_dm_src
        rol te_dm_src+1
        rol te_dm_src+2
        dex
        bne -
        clc
        lda te_dm_src+2
        adc #`TE_SCRATCH_A
        sta te_dm_src+2
        lda #TE_SCRATCH_A >> 24
        sta te_dm_src+3
        jsr te_dma
        bra _te_rs_next
_te_rs_blank:
        lda #0
        sta te_dm_fill
        jsr te_dma_fill
_te_rs_next:
        inc te_rs_c
        lda te_rs_c
        cmp te_new_w
        bne _te_rs_col
        inc te_rs_r
        lda te_rs_r
        cmp te_new_h
        beq +
        jmp _te_rs_row
+
        ; everything after it, back from scratch B
        lda #<TE_SCRATCH_B
        ldx #>TE_SCRATCH_B
        ldy #`TE_SCRATCH_B
        jsr te_set_src
        lda #TE_SCRATCH_B >> 24
        sta te_dm_src+3
        clc
        lda te_selected_char
        adc te_rs_new
        pha
        lda te_selected_char+1
        adc te_rs_new+1
        tax
        pla
        jsr te_set_dst_char
        lda te_rs_len
        ldx te_rs_len+1
        jsr te_cnt_chars
        jsr te_dma
        ; a shrink leaves old characters past the new end: blank them
        sec                             ; te_end = the new total (reused above)
        lda te_ts_total
        sbc te_rs_old
        sta te_end
        lda te_ts_total+1
        sbc te_rs_old+1
        sta te_end+1
        clc
        lda te_end
        adc te_rs_new
        sta te_end
        lda te_end+1
        adc te_rs_new+1
        sta te_end+1
        sec
        lda te_ts_total
        sbc te_end
        sta te_rs_len
        lda te_ts_total+1
        sbc te_end+1
        sta te_rs_len+1
        bcc +                           ; it grew
        lda te_end
        ldx te_end+1
        jsr te_set_dst_char
        lda te_rs_len
        ldx te_rs_len+1
        jsr te_cnt_chars
        lda #0
        sta te_dm_fill
        jsr te_dma_fill
+
        ; the table entry, then everything recounted
        ldx te_cur_tile
        jsr te_ent_get
        lda te_new_w
        sta te_ent+2
        lda te_new_h
        sta te_ent+3
        ldx te_cur_tile
        jsr te_ent_put
        jsr te_reindex
        lda te_view_cx
        pha
        lda te_view_cy
        pha
        ldx te_cur_tile
        jsr te_select_tile
        pla
        sta te_view_cy
        pla
        sta te_view_cx
        jsr te_fit_view
        clc
        rts

;---------------------------------------------------------------------------------------
; te_delete_tile: the current tile goes; the tiles after it move up a place and
; their characters down. Carry set (nothing done) if it is the only tile.
;---------------------------------------------------------------------------------------
te_delete_tile:
        lda te_ts_ntiles
        cmp #2
        bcs +
        sec                             ; the only tile stays
        rts
+       lda te_tile_h
        sta te_mul_b
        lda te_tile_w
        jsr te_mul8
        lda te_mul
        sta te_rs_old
        lda te_mul+1
        sta te_rs_old+1
        clc                             ; tail = first + count .. total
        lda te_selected_char
        adc te_rs_old
        sta te_rs_tail
        lda te_selected_char+1
        adc te_rs_old+1
        sta te_rs_tail+1
        sec
        lda te_ts_total
        sbc te_rs_tail
        sta te_rs_len
        lda te_ts_total+1
        sbc te_rs_tail+1
        sta te_rs_len+1
        lda te_rs_tail                  ; the tail down over the tile (the DMA
        ldx te_rs_tail+1                ; copies upward, so the overlap is safe)
        jsr te_set_src_char
        lda te_selected_char
        ldx te_selected_char+1
        jsr te_set_dst_char
        lda te_rs_len
        ldx te_rs_len+1
        jsr te_cnt_chars
        jsr te_dma
        sec                             ; blank the freed chars at the end
        lda te_ts_total
        sbc te_rs_old
        pha
        lda te_ts_total+1
        sbc te_rs_old+1
        tax
        pla
        jsr te_set_dst_char
        lda te_rs_old
        ldx te_rs_old+1
        jsr te_cnt_chars
        lda #0
        sta te_dm_fill
        jsr te_dma_fill
        ; the table entries after it, up one place
        ldx te_cur_tile
        inx
        cpx te_ts_ntiles
        beq _te_dt_table_done
        jsr te_ent_addr
        ldx #3
-       lda te_addr,x
        sta te_dm_src,x
        dex
        bpl -
        ldx te_cur_tile
        jsr te_ent_addr
        ldx #3
-       lda te_addr,x
        sta te_dm_dst,x
        dex
        bpl -
        sec                             ; (ntiles - 1 - cur) * 16 bytes
        lda te_ts_ntiles
        sbc te_cur_tile
        sbc #1
        sta te_dm_cnt
        lda #0
        sta te_dm_cnt+1
        ldx #4
-       asl te_dm_cnt
        rol te_dm_cnt+1
        dex
        bne -
        jsr te_dma
_te_dt_table_done:
        dec te_ts_ntiles
        jsr te_reindex
        ldx te_cur_tile                 ; the tile now in its place, or the last
        cpx te_ts_ntiles
        bcc +
        ldx te_ts_ntiles
        dex
+       jsr te_select_tile
        clc
        rts

; Text-screen "delete this tile?" prompt, then back to the editor.
te_delete_prompt:
        lda #0
        sta SPRITE_ENABLE
        lda #MODE_BASIC
        jsr set_screen_mode
        jsr te_prepare_text_screen
        lda te_ts_ntiles
        cmp #2
        bcs +
        ldx #<te_msg_delete_last
        ldy #>te_msg_delete_last
        jsr te_print_string
        jsr te_get_key
        jmp te_resume_editor
+       ldx #<te_msg_delete
        ldy #>te_msg_delete
        jsr te_print_string
        ldx te_cur_tile
        jsr te_ent_get
        ldx #0
-       lda te_ent+TE_ENT_NAME,x
        phx
        jsr KERNAL_CHROUT
        plx
        inx
        cpx #TE_NAME_LEN
        bne -
        jsr te_confirm_delete
        bcs +
        jsr te_delete_tile
+       jmp te_resume_editor

;---------------------------------------------------------------------------------------
; te_rename_tile: text-screen prompt for the current tile's name.
;---------------------------------------------------------------------------------------
te_rename_tile:
        lda #0
        sta SPRITE_ENABLE
        lda #MODE_BASIC
        jsr set_screen_mode
        jsr te_prepare_text_screen
        ldx #<te_msg_rename
        ldy #>te_msg_rename
        jsr te_print_string
        ldx te_cur_tile
        jsr te_ent_get
        ldx #0                          ; show the current name
-       lda te_ent+TE_ENT_NAME,x
        phx
        jsr KERNAL_CHROUT
        plx
        inx
        cpx #TE_NAME_LEN
        bne -
        ldx #<te_msg_rename_new
        ldy #>te_msg_rename_new
        jsr te_print_string
        lda #0
        sta te_line_len
        jsr te_input_cursor_show
_te_rn_key:
        jsr te_get_key
        cmp #$0D
        beq _te_rn_done
        cmp #$14
        beq _te_rn_back
        cmp #$08
        beq _te_rn_back
        cmp #$C1                        ; shifted letters -> plain upper case
        bcc +
        cmp #$DB
        bcs _te_rn_key
        sec
        sbc #$80
+       cmp #$20
        bcc _te_rn_key
        cmp #$60
        bcs _te_rn_key
        ldx te_line_len
        cpx #TE_NAME_LEN
        bcs _te_rn_key
        sta te_line_buf,x
        inc te_line_len
        pha
        jsr te_input_cursor_hide
        pla
        jsr KERNAL_CHROUT
        jsr te_input_cursor_show
        bra _te_rn_key
_te_rn_back:
        lda te_line_len
        beq _te_rn_key
        dec te_line_len
        jsr te_input_cursor_hide
        lda #$14
        jsr KERNAL_CHROUT
        jsr te_input_cursor_show
        bra _te_rn_key
_te_rn_done:
        lda te_line_len                 ; empty: keep the old name
        beq _te_rn_out
        ldx #0
-       lda #' '
        cpx te_line_len
        bcs +
        lda te_line_buf,x
+       sta te_ent+TE_ENT_NAME,x
        inx
        cpx #TE_NAME_LEN
        bne -
        ldx te_cur_tile
        jsr te_ent_put
_te_rn_out:
        jmp te_resume_editor

;---------------------------------------------------------------------------------------
; Title bar: "#<id> <name>" and the tile's size in characters ("3X3").
;---------------------------------------------------------------------------------------
TE_TITLE_NAME_X         = 7
TE_TITLE_SIZE_X         = 19

te_draw_title:
        lda #<TE_CHAR_TEXT_BG
        sta te_rect_char
        lda #0
        sta te_rect_x
        sta te_rect_y
        lda #TE_BROWSER_CTRL_X - 1
        sta te_rect_w
        lda #1
        sta te_rect_h
        jsr te_fill_rect

        lda #<TE_TEXT_HASH
        ldx #0
        ldy #0
        jsr te_set_editor_char
        lda te_tile_id
        sta te_dec_value
        lda te_tile_id+1
        sta te_dec_value+1
        ldx #1
        ldy #0
        jsr te_draw_decimal
        jsr te_draw_tile_name

        lda te_tile_w
        sta te_dec_value
        lda #0
        sta te_dec_value+1
        ldx #TE_TITLE_SIZE_X
        ldy #0
        jsr te_draw_decimal
        lda #<TE_TEXT_X
        ldx te_num_x
        ldy #0
        jsr te_set_editor_char
        inc te_num_x
        lda te_tile_h
        sta te_dec_value
        lda #0
        sta te_dec_value+1
        ldx te_num_x
        ldy #0
        jsr te_draw_decimal
        jmp te_draw_view_buttons

; The name: each letter drawn from the ROM font into its own char
; (TE_CHAR_NAME_BASE + k), ink TFF on TFB like the editor's glyphs.
te_draw_tile_name:
        ldx te_cur_tile
        jsr te_ent_get
        lda #0
        sta te_i
_te_dtn_ch:
        ldx te_i
        lda te_ent+TE_ENT_NAME,x        ; PETSCII -> mixed-case ROM screen code:
        cmp #$40                        ;   $20-$3F and A-Z ($41-$5A) as they are,
        bcc _te_dtn_code                ;   @ [ \ ] ^ _ -> $00, $1B-$1F
        beq _te_dtn_low
        cmp #$5B
        bcc _te_dtn_code
_te_dtn_low:
        and #$1F
_te_dtn_code:
        sta te_mul_b                    ; glyph address = THIN_ROM_CHARSET + code * 8
        lda #0
        sta te_dm_src+1
        lda te_mul_b
        asl
        rol te_dm_src+1
        asl
        rol te_dm_src+1
        asl
        rol te_dm_src+1
        clc
        adc #<THIN_ROM_CHARSET
        sta te_dm_src
        lda te_dm_src+1
        adc #>THIN_ROM_CHARSET
        sta te_dm_src+1
        lda #`THIN_ROM_CHARSET
        adc #0
        sta te_dm_src+2
        lda #0
        sta te_dm_src+3
        lda #<te_glyph_rows
        ldx #>te_glyph_rows
        ldy #0
        jsr te_set_dst
        lda #8
        sta te_dm_cnt
        lda #0
        sta te_dm_cnt+1
        jsr te_dma
        ldy #0                          ; 8 rows x 8 pixels -> te_glyph_buf
_te_dtn_row:
        lda te_glyph_rows,y
        sta te_glyph_bits
        tya
        asl
        asl
        asl
        tax
        lda #8
        sta te_glyph_n
_te_dtn_px:
        asl te_glyph_bits
        lda #TFB
        bcc +
        lda #TFF
+       sta te_glyph_buf,x
        inx
        dec te_glyph_n
        bne _te_dtn_px
        iny
        cpy #8
        bne _te_dtn_row
        lda #<te_glyph_buf
        ldx #>te_glyph_buf
        ldy #0
        jsr te_set_src
        clc
        lda #<TE_CHAR_NAME_BASE
        adc te_i
        pha
        lda #>TE_CHAR_NAME_BASE
        adc #0
        tax
        pla
        jsr te_set_dst_char
        lda #64
        sta te_dm_cnt
        lda #0
        sta te_dm_cnt+1
        jsr te_dma
        clc
        lda #<TE_CHAR_NAME_BASE
        adc te_i
        pha
        clc
        lda #TE_TITLE_NAME_X
        adc te_i
        tax
        ldy #0
        pla
        jsr te_set_editor_char
        inc te_i
        lda te_i
        cmp #TE_NAME_LEN
        beq +
        jmp _te_dtn_ch
+       rts

;---------------------------------------------------------------------------------------
; Data
;---------------------------------------------------------------------------------------
te_magic:       .byte $4D, $43, $54, $53                ; "MCTS" (bytes: -a would shift .text)
te_new_ts_name: .byte $4E, $45, $57, $20, $20, $20, $20, $20, $20, $20, $20, $20   ; "NEW"
te_new_entry:   .byte 1, 0, 2, 2, 0, 0                  ; ID 1, 2x2, flags 0, category 0
                .byte $54, $49, $4C, $45, $20, $20, $20, $20, $20, $20  ; "TILE"

te_dm_src:      .dword 0
te_dm_dst:      .dword 0
te_dm_cnt:      .word 0
te_dm_fill:     .byte 0
te_addr:        .dword 0
te_mul:         .word 0
te_mul_b:       .byte 0
te_ent:         .fill 16
te_hdr:         .fill 64
te_ts_name:     .fill 12
te_ts_ncol:     .byte 0
te_ts_ntiles:   .byte 0
te_ts_total:    .word 0
te_tf_lo:       .fill TE_MAX_TILES + 1
te_tf_hi:       .fill TE_MAX_TILES + 1
te_find_char:   .word 0
te_cur_tile:    .byte 0
te_tile_id:     .word 0
te_tile_w:      .byte 2
te_tile_h:      .byte 2
te_view_cx:     .byte 0
te_view_cy:     .byte 0
te_view_w:      .byte 2
te_view_h:      .byte 2
te_new_w:       .byte 0
te_new_h:       .byte 0
te_new_id:      .word 0
te_off:         .word 0
te_end:         .word 0
te_pal_dst:     .word 0
te_st_left:     .word 0
te_rs_old:      .word 0
te_rs_new:      .word 0
te_rs_tail:     .word 0
te_rs_len:      .word 0
te_rs_r:        .byte 0
te_rs_c:        .byte 0
te_line_len:    .byte 0
te_line_buf:    .fill TE_NAME_LEN
te_glyph_rows:  .fill 8
te_glyph_bits:  .byte 0
te_glyph_n:     .byte 0
te_glyph_buf:   .fill 64
