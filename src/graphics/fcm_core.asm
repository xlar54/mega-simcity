;=======================================================================================
; FCM (Full Colour Mode) helpers for MEGA65: 8x8 chars, one byte per pixel,
; each byte a full 8-bit palette index. This is NOT nibble mode (NCM) despite
; the colour-RAM setup in fcm_screen.asm; the cleared colour RAM leaves the
; per-char NCM bit off, so tile bytes address the full 256-colour palette.
;
; Based on C:\Users\scott\repos\m65-fcm\src\ncm.asm, narrowed to the routines
; the city scaffold needs.
;=======================================================================================

init_fcm:
        lda #<SCREEN_RAM
        sta PTR
        lda #>SCREEN_RAM
        sta PTR+1
        lda #`SCREEN_RAM
        sta PTR+2
        lda #0
        sta PTR+3

        lda #<CHAR_CODE_BASE
        sta _in_code
        lda #>CHAR_CODE_BASE
        sta _in_code+1

        ldx #0
        lda screen_mode
        cmp #40
        bne +
        ldx #2
+       lda _in_counts,x
        sta _in_cnt
        lda _in_counts+1,x
        sta _in_cnt+1
        
_in_loop:
        ldz #0
        lda _in_code
        sta [PTR],z
        inz
        lda _in_code+1
        sta [PTR],z

        inc _in_code
        bne +
        inc _in_code+1
+
        clc
        lda PTR
        adc #2
        sta PTR
        bcc +
        inc PTR+1
        bne +
        inc PTR+2
+
        lda _in_cnt
        bne +
        dec _in_cnt+1
+       dec _in_cnt
        lda _in_cnt
        ora _in_cnt+1
        bne _in_loop
        rts

_in_code:
        .word 0
_in_cnt:
        .word 0
_in_counts:
        .word 1000, 2000

clear_fcm:
        ; A = 8-bit palette index; FCM is one byte per pixel, so fill char data
        ; with A directly (no NCM-style nibble duplication).
        sta _cn_fill

        lda screen_mode
        cmp #40
        beq _cn_80col

        lda _cn_fill
        sta _cn_40_val
        lda #$00
        sta $D707
        .byte $80, $00
        .byte $81, $00
        .byte $00
        .byte $03
        .word 64000
_cn_40_val:
        .byte $00, $00
        .byte $00
        .word $0000
        .byte $04
        .byte $00
        .word $0000
        rts

_cn_80col:
        lda _cn_fill
        sta _cn_80_val1
        lda #$00
        sta $D707
        .byte $80, $00
        .byte $81, $00
        .byte $00
        .byte $03
        .word $0000
_cn_80_val1:
        .byte $00, $00
        .byte $00
        .word $0000
        .byte $04
        .byte $00
        .word $0000

        lda _cn_fill
        sta _cn_80_val2
        lda #$00
        sta $D707
        .byte $80, $00
        .byte $81, $00
        .byte $00
        .byte $03
        .word 62464
_cn_80_val2:
        .byte $00, $00
        .byte $00
        .word $0000
        .byte $05
        .byte $00
        .word $0000
        rts

_cn_fill:
        .byte 0

clear_color_ram_fcm:
        and #$0F
        asl
        asl
        asl
        asl
        ; byte 1 holds the foreground colour only; bit 3 (the NCM-enable bit,
        ; inherited from the m65-fcm/NCM source) is left CLEAR so characters
        ; render as FCM full-byte pixels rather than 16px nibble pairs.
        sta _ccrn_color

        ldx #0
        lda screen_mode
        cmp #40
        bne +
        ldx #2
+       lda _ccrn_byte_counts,x
        sta _ccrn_dma1_cnt
        lda _ccrn_byte_counts+1,x
        sta _ccrn_dma1_cnt+1
        lda _ccrn_pos_counts,x
        sta _ccrn_dma2_cnt
        lda _ccrn_pos_counts+1,x
        sta _ccrn_dma2_cnt+1

        lda #$00
        sta $D707
        .byte $81, $FF
        .byte $00
        .byte $03
_ccrn_dma1_cnt:
        .word 2000
        .byte $00, $00
        .byte $00
        .word $0000
        .byte $08
        .byte $00
        .word $0000

        lda #$00
        sta $D707
        .byte $81, $FF
        .byte $85, $02
        .byte $84, $00
        .byte $00
        .byte $03
_ccrn_dma2_cnt:
        .word 1000
_ccrn_color:
        .byte $08, $00
        .byte $00
        .word $0001
        .byte $08
        .byte $00
        .word $0000
        rts

_ccrn_byte_counts:
        .word 2000, 4000
_ccrn_pos_counts:
        .word 1000, 2000

; Macro: stamp a bitmap into char slot \id from src label \src. Always routes
; through the 16-bit entry so the assembled callsite is the same shape whether
; \id is 0..255 or above. The extra preamble (PTR2 setup, ldx #>id) is a one-
; time boot cost. Macro name STAMP_CHAR (not CREATE_FCM_CHAR) avoids the
; case-insensitive collision with the create_fcm_char routine label.
STAMP_CHAR .macro id, src
        ldx #<\src
        stx PTR2
        ldx #>\src
        stx PTR2+1
        ldx #>(\id)
        lda #<(\id)
        jsr create_fcm_char16
.endmacro

; Build a single FCM character bitmap into CHAR_DATA.
;
; Two entry points (matching the set_fcm_char / set_fcm_char16 split):
;   create_fcm_char   (8-bit char id, A=char, X/Y = src ptr) -- existing callers
;                     are unchanged. The high byte is cleared internally and the
;                     routine falls into the 16-bit body.
;   create_fcm_char16 (16-bit char id, A=char_lo, X=char_hi; caller pre-sets PTR2
;                     with the src bitmap pointer). Used for bitmaps that live
;                     above char id 255 in char RAM (bank 4 holds up to 1024
;                     chars; CHAR_DATA + char_idx*64 must stay below the bank-5
;                     stage area).
;
; HIRES (the game): the bitmap is stamped DOUBLED -- every source pixel twice,
; left half then right half (see platform.asm DBL_*), so the art looks the same
; on the 640-wide screen. The loader (FCM_LOADER = 1) stamps originals; its
; boot_expand_chars pass doubles everything at the end of boot.
        .weak
FCM_LOADER = 0
        .endweak
FCM_DOUBLE_STAMP = HIRES && !FCM_LOADER

create_fcm_char16:
        stx cnc_char_hi
        bra cnc_body
create_fcm_char:
        stx PTR2
        sty PTR2+1
        pha
        lda #0
        sta cnc_char_hi
        pla
cnc_body:
.if !FCM_DOUBLE_STAMP
        bra cnc_orig                ; (skip the HIRES helpers assembled below)
.endif
.if FCM_DOUBLE_STAMP
        phx
        ldx cnc_char_hi
        jsr fcm_char_addr           ; PTR = doubled char address
        plx
        ldy #0
_cnc_dbl:
        tya
        jsr fcm_dbl_off             ; A = dest offset of source byte Y
        taz
        lda (PTR2),y
        sta [PTR],z
        inz
        sta [PTR],z
        iny
        cpy #64
        bne _cnc_dbl
        rts

; A = char id low, X = char id high -> PTR = address of its doubled bitmap
; (128 bytes: left half, then right half). Preserves nothing but PTR2.
fcm_char_addr:
        sta MULTINA
        stx MULTINA+1
        cpx #>AIRPORT_CHAR_BASE     ; airport ids (>= 1024) live in bank 1
        bcc +
        sec
        sbc #<AIRPORT_CHAR_BASE
        sta MULTINA
        txa
        sbc #>AIRPORT_CHAR_BASE
        sta MULTINA+1
+       lda #0
        sta MULTINA+2
        sta MULTINA+3
        sta MULTINB+1
        sta MULTINB+2
        sta MULTINB+3
        sta PTR+3
        lda #128
        sta MULTINB
        cpx #>AIRPORT_CHAR_BASE
        bcs +
        lda MULTOUT                 ; banks 4-5: DBL_CHAR_ADDR + id*128
        sta PTR
        clc
        lda MULTOUT+1
        adc #>DBL_CHAR_ADDR
        sta PTR+1
        lda MULTOUT+2
        adc #`DBL_CHAR_ADDR
        sta PTR+2
        rts
+       clc                         ; bank 1: DBL_AP_ADDR + (id - AIRPORT_CHAR_BASE)*128
        lda MULTOUT
        adc #<DBL_AP_ADDR
        sta PTR
        lda MULTOUT+1
        adc #>DBL_AP_ADDR
        sta PTR+1
        lda MULTOUT+2
        adc #`DBL_AP_ADDR
        sta PTR+2
        rts
.endif
.if HIRES
; A = byte index b (0..63) of an 8x8 source char (row b>>3, pixel x = b&7) ->
; A = offset of the first of its two bytes in the doubled 128-byte char:
; (x >= 4) * 64 + row * 8 + (x & 3) * 2. Preserves X, Y.
fcm_dbl_off:
        pha
        and #3
        asl
        sta _fdo_t
        pla
        pha
        and #$38
        ora _fdo_t
        sta _fdo_t
        pla
        and #4
        asl
        asl
        asl
        asl
        ora _fdo_t
        rts
_fdo_t: .byte 0
        .cerror AIRPORT_CHAR_BASE < 1024, "doubled-char layout assumes airport ids start at or above 1024"
        .cerror DBL_CHAR_ADDR + (GRAPH_SWATCH_BASE + 6) * 128 > ACTOR_SPR_ADDR, "doubled chars run into the actor sprites"
        .cerror DBL_AP_ADDR + AIRPORT_ART_CHARS * 128 > DBL_AP_ADDR_END, "doubled airport art runs into the colour-RAM mirror"
        .cerror SCREEN_RAM + PHYS_COLS * VIEW_ROWS * 2 > DBL_AP_ADDR, "640 screen runs into the doubled airport art"
        .cerror AIRPORT_RT_ADDR + $300 > SCREEN_RAM, "airport cursor/layout runs into the screen"
        .cerror AIRPORT_RT_ADDR + $300 > TXS_PANEL_ADDR || TXS_PANEL_ADDR + THIN_SET_BYTES > SCREEN_RAM, "panel text set overlaps the airport block or the screen"
        .cerror TXS_TOP_ADDR < OVR_WINDOW_ADDR + OVR_WINDOW_SIZE || TXS_TOP_ADDR + THIN_SET_BYTES > TXS_BOT_ADDR || TXS_BOT_ADDR + THIN_SET_BYTES > TXS_PAPER_ADDR || TXS_PAPER_ADDR + THIN_SET_BYTES > $F800, "bank-0 text sets overlap each other, the overlay window or $F800+"
        .cerror ((TXS_TOP_ADDR | TXS_BOT_ADDR | TXS_PAPER_ADDR | TXS_PANEL_ADDR) & 63) != 0, "text sets must be 64-byte aligned"
.endif
.if !FCM_DOUBLE_STAMP
cnc_orig:
        sta _cnc_char_idx

        ; offset = char_idx * 64. MULTINA holds the full 16-bit char id so the
        ; result is 24-bit-safe (1023 * 64 = 65472 fits in 17 bits).
        lda _cnc_char_idx
        sta MULTINA
        lda cnc_char_hi
        sta MULTINA+1
        lda #0
        sta MULTINA+2
        sta MULTINA+3

        lda #64
        sta MULTINB
        lda #0
        sta MULTINB+1
        sta MULTINB+2
        sta MULTINB+3

        clc
        lda MULTOUT
        adc #<CHAR_DATA
        sta PTR
        lda MULTOUT+1
        adc #>CHAR_DATA
        sta PTR+1
        lda MULTOUT+2
        adc #`CHAR_DATA
        sta PTR+2
        lda #0
        sta PTR+3

        ldy #0
_cnc_loop:
        tya
        taz
        lda (PTR2),y
        sta [PTR],z
        iny
        cpy #64
        bne _cnc_loop
        rts
.endif

_cnc_char_idx:
        .byte 0
cnc_char_hi:
        .byte 0

; Two entries:
;   set_fcm_char   (8-bit char id, A=char 0..255) -- clears the high byte and
;                  falls into the 16-bit body. Existing callers are unchanged.
;   set_fcm_char16 (16-bit char id) -- caller pre-sets snc_char_hi and passes
;                  the low byte in A. Used for structure tiles whose bitmaps live
;                  above char id 255 in char RAM (bank 4 holds up to 1024 chars).
set_fcm_char:
        pha
        lda #0
        sta snc_char_hi
        pla
set_fcm_char16:
        sta snc_char
        stx snc_col
        sty snc_row
        txa
.if HIRES
        asl                         ; physical column = logical col * 2
.endif
        jsr fcm_scr_ptr

.if HIRES
        ; code = id*2 + base: DBL_CHAR_CODE for ids < 1024, the bank-1 airport
        ; block above. Left half at the even code, right half at code + 1.
        lda snc_char
        asl
        sta snc_pos
        lda snc_char_hi
        rol
        sta snc_pos+1
        lda snc_char_hi             ; (X and Y are preserved: callers loop on them)
        cmp #>AIRPORT_CHAR_BASE
        bcs _sfc_ap
        clc
        lda snc_pos+1
        adc #>DBL_CHAR_CODE         ; <DBL_CHAR_CODE is 0 (asserted below)
        sta snc_pos+1
        bra _sfc_put
_sfc_ap:
        clc
        lda snc_pos
        adc #<(DBL_AP_CODE - AIRPORT_CHAR_BASE * 2)
        sta snc_pos
        lda snc_pos+1
        adc #>(DBL_AP_CODE - AIRPORT_CHAR_BASE * 2)
        sta snc_pos+1
_sfc_put:
        .cerror (DBL_CHAR_CODE & $FF) != 0, "set_fcm_char16 assumes DBL_CHAR_CODE is page aligned"
        ldz #0
        lda snc_pos
        sta [PTR],z
        inz
        lda snc_pos+1
        sta [PTR],z
        inz
        lda snc_pos
        inc a                       ; even code: +1 never carries
        sta [PTR],z
        inz
        lda snc_pos+1
        sta [PTR],z
        rts
.else
        ldz #0
        clc
        lda #<CHAR_CODE_BASE
        adc snc_char
        sta [PTR],z
        inz
        lda #>CHAR_CODE_BASE
        adc snc_char_hi            ; (was: adc #0) supports char ids > 255
        sta [PTR],z
        rts
.endif

;---------------------------------------------------------------------------------------
; fcm_scr_ptr: A = PHYSICAL column, snc_row = row -> PTR = that screen word.
;---------------------------------------------------------------------------------------
fcm_scr_ptr:
        sta snc_pos
        lda snc_row
        sta MULTINA
        lda #0
        sta snc_pos+1
        sta MULTINA+1
        sta MULTINA+2
        sta MULTINA+3
        sta MULTINB+1
        sta MULTINB+2
        sta MULTINB+3
        sta PTR+3
        lda screen_mode
        asl
        sta MULTINB
        clc
        lda MULTOUT
        adc snc_pos
        sta snc_pos
        lda MULTOUT+1
        adc #0
        asl snc_pos
        rol a
        sta snc_pos+1
        clc
        lda #<SCREEN_RAM
        adc snc_pos
        sta PTR
        lda #>SCREEN_RAM
        adc snc_pos+1
        sta PTR+1
        lda #`SCREEN_RAM
        adc #0
        sta PTR+2
        rts

.if HIRES
;---------------------------------------------------------------------------------------
; Thin hi-res text (see platform.asm THIN_*). One glyph = one PHYSICAL cell, so
; a string takes half the width it would with the doubled UI font.
;   text_put       A = $80 | ROM glyph code (the "thin" text encoding,
;                  src/shared/thin_enc.asm: mixed case and punctuation), or a
;                  UI char id below $80 (UI_TEXT_A..Z, 0..9, comma, dot,
;                  dollar, colon; any other id draws a space).
;                  X = physical column (0..PHYS_COLS-1), Y = row.
;   text_put_glyph same, but A = thin glyph index (ROM screen code 0..95, or
;                  a TG_* piece).
; The cell is drawn in the current text_style (set << 4 | ink, platform.asm
; TXS_* / INK_* / ST_*): the screen word gets the set's code for the glyph and
; colour RAM byte 1 the ink. Callers set text_style before drawing (other code
; drawing in between may change it). Both preserve X and Y (callers loop on
; them).
;---------------------------------------------------------------------------------------
text_put:
        jsr text_glyph
text_put_glyph:
        sta snc_char
        sty snc_row
        txa
        jsr fcm_scr_ptr
        phx
        lda text_style
        lsr
        lsr
        lsr
        lsr
        tax                         ; X = set
        clc
        lda snc_char
        adc _txs_code_lo,x
        ldz #0
        sta [PTR],z
        inz
        lda _txs_code_hi,x
        adc #0
        sta [PTR],z
        clc                         ; PTR -> the cell's colour-RAM word
        lda PTR+1
        adc #>COLRAM_DELTA
        sta PTR+1
        lda PTR+2
        adc #`COLRAM_DELTA
        sta PTR+2
        lda #COLRAM_DELTA >> 24
        sta PTR+3
        lda snc_row
        beq +
        lda text_style
        and #$0F
        bra ++
+       lda text_style              ; row 0, the top bar: bold + reverse paint
        and #$0F                    ; from the alternate palette bank (navy bar,
        ora #TOPBAR_ATTR            ; light inks: assets.asm boot_big_sprites)
+       sta [PTR],z                 ; byte 1: ink (+ attributes on row 0)
        lda #0
        sta PTR+3
        plx
        rts
        .cerror (COLRAM_DELTA & $FF) != 0, "text_put assumes the colour-RAM delta is page aligned"
_txs_code_lo:
        .byte <(TXS_PANEL_ADDR / 64), <(TXS_TOP_ADDR / 64), <(TXS_BOT_ADDR / 64), <(TXS_PAPER_ADDR / 64)
_txs_code_hi:
        .byte >(TXS_PANEL_ADDR / 64), >(TXS_TOP_ADDR / 64), >(TXS_BOT_ADDR / 64), >(TXS_PAPER_ADDR / 64)
text_style:
        .byte ST_PANEL

; A = UI char id or $80|glyph -> A = thin glyph index. Preserves X, Y.
text_glyph:
        cmp #$80                    ; (not bmi: N is the caller's last load, e.g. ldy)
        bcs _tg_direct
        cmp #UI_TEXT_A
        bcc _tg_space
        cmp #UI_TEXT_Z + 1
        bcc _tg_letter
        cmp #UI_TEXT_9 + 1
        bcc _tg_digit
        cmp #UI_TEXT_COLON + 1
        bcs _tg_space
        phx
        sbc #UI_TEXT_COMMA - 1      ; (carry clear: subtracts UI_TEXT_COMMA)
        tax
        lda _tg_punct,x
        plx
        rts
_tg_letter:
        sbc #UI_TEXT_A - 65 - 1     ; carry clear: id - (UI_TEXT_A - 65) -> 'A'..'Z' = 65..90
        rts
_tg_digit:
        sbc #UI_TEXT_0 - 48 - 1     ; -> '0'..'9' = 48..57
        rts
_tg_space:
        lda #32
        rts
_tg_direct:
        and #$7F
        rts
_tg_punct:
        .byte 44, 46, 36, 58        ; comma, dot, dollar, colon
        .cerror UI_TEXT_DOT != UI_TEXT_COMMA + 1 || UI_TEXT_DOLLAR != UI_TEXT_COMMA + 2 || UI_TEXT_COLON != UI_TEXT_COMMA + 3, "text_glyph punctuation order"
        .cerror UI_TEXT_COMMA != UI_TEXT_9 + 1, "text_glyph expects punctuation right after the digits"

; text_print: the 0-terminated thin string at text_src (set by the caller) at
; physical column X, row Y. Returns X = the column after the last glyph.
text_print:
        sty tp_row
        ldy #0
-       jsr tp_get
        beq +
        phy
        ldy tp_row
        jsr text_put
        ply
        inx
        iny
        bra -
+       ldy tp_row
        rts
tp_get:
        lda $FFFF,y
        rts
text_src = tp_get + 1
tp_row: .byte 0

; text_num7: seven decimal digits (0..9 each, most significant first) at
; tn_src (set by the caller) as "1,234,567" in the 10 physical cells X..X+9
; on row Y: leading zeros and their commas blank, and the prefix glyph A
; ($A4 "$", or $A0 for none) floating just left of the first digit.
text_num7:
        sta tn_pre
        stx tn_x
        sty tn_y
        lda #0
        sta tn_seen
        sta tn_i
        lda #$A0                    ; the prefix slot when all 7 digits show
        jsr _tn_put
_tn_loop:
        ldx tn_i
        cpx #1                      ; separators before digits 1 and 4
        beq +
        cpx #4
        bne _tn_dig
+       lda #$A0
        ldy tn_seen
        beq +
        lda #$AC                    ; ','
+       jsr _tn_put
_tn_dig:
        ldx tn_i
        jsr tn_get
        bne _tn_show
        cpx #6                      ; the units digit always shows
        beq _tn_show
        ldy tn_seen
        bne _tn_show
        lda #$A0
        bra _tn_out
_tn_show:
        ldy tn_seen
        bne +
        pha
        dec tn_x                    ; the prefix sits left of the first digit
        lda tn_pre
        jsr _tn_put
        pla
+       ldy #1
        sty tn_seen
        ora #$B0                    ; thin '0'
_tn_out:
        jsr _tn_put
        inc tn_i
        lda tn_i
        cmp #7
        bne _tn_loop
        rts
_tn_put:
        ldx tn_x
        ldy tn_y
        jsr text_put
        inc tn_x
        rts
tn_get:
        lda $FFFF,x
        rts
tn_src = tn_get + 1
tn_pre:  .byte 0
tn_x:    .byte 0
tn_y:    .byte 0
tn_i:    .byte 0
tn_seen: .byte 0
.endif

snc_char:                          ; low byte of the char id
        .byte 0
snc_char_hi:                       ; high byte; cleared by set_fcm_char, kept by set_fcm_char16
        .byte 0
snc_col:
        .byte 0
snc_row:
        .byte 0
snc_pos:
        .word 0
