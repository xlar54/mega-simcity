;=======================================================================================
; Annual budget overlay (PRG, compiles to $A000).
;
; Loaded from Attic by finance_invoke_annual_budget at the December rollover,
; or by finance_invoke_budget_adjust from the top-strip budget button.
; The overlay opens a large modal popup, installs body/OK click hooks that
; remain valid in the shared $A000 window while the popup is active, and then
; returns to the main loop.
;
; Service funding: ROADS / POLICE / FIRE each get a 10-step slider (click a
; bar cell for 10..100%, the cell left of the bar for 0%). The year-end bill
; pays that share of what the service asked for (finance_fund_* in
; finance.asm); underfunded police and fire cover less ground and roads and
; rails wear out (landvalue.asm, ovr-sim.asm).
;=======================================================================================

        .cpu "45gs02"
        .include "../../target/mega-simcity.lbl"

        * = OVR_WINDOW_ADDR

ANNUAL_POPUP_W                 = 29
ANNUAL_POPUP_H                 = 22
ANNUAL_POPUP_L                 = 5
ANNUAL_POPUP_T                 = 2

; Layout. Rows are popup-local. AB_X_* are popup-local PHYSICAL columns (thin
; 640-mode text: two per logical cell); *_COL are logical cells (click
; targets and the doubled slider glyphs).
AB_X_HEAD                      = 3         ; section headers
AB_X_LABEL                     = 5         ; line items
AB_X_MONEY                     = 44        ; "$1,234,567"
AB_X_RATE                      = 28        ; "07%"
AB_X_PCT                       = 37        ; "100%"
AB_RATE_DOWN_COL               = 13        ; "-" (logical col 13 = phys 26)
AB_RATE_UP_COL                 = 16        ; "+" (phys 32)
; The body is a ledger page (TXS_PAPER: cream, ruled, a red margin) on rows
; AB_PAPER_ROW0..AB_PAPER_ROW1 between the title bar and the OK strip.
AB_PAPER_ROW0                  = 2
AB_PAPER_ROW1                  = 18
AB_X_MARGIN                    = 2         ; the margin line's cell
AB_ROW_HEAD                    = 2         ; "Item ... Amount"
AB_ROW_INCOME                  = 3
AB_RES_RATE_ROW                = 4
AB_COM_RATE_ROW                = 5
AB_IND_RATE_ROW                = 6
AB_ROW_RULE1                   = 7         ; single rule above the total
AB_ROW_TOTAL_IN                = 8
AB_ROW_EXP                     = 9
AB_FUND_ROW0                   = 10        ; roads, police, fire on rows 10..12
AB_ROW_PARKS                   = 13
AB_ROW_RULE2                   = 14
AB_ROW_TOTAL_EXP               = 15
AB_ROW_NET                     = 17
AB_ROW_RULE3                   = 18        ; double rule under the net figure
AB_X_RATE_HEAD                 = 26        ; "Tax rate" over the -/+ controls
AB_X_FUND_HEAD                 = 16        ; "Funding" over the sliders
AB_X_AMOUNT_HEAD               = AB_X_MONEY + 10 - 6
        .cerror AB_ROW_RULE3 > AB_PAPER_ROW1 || AB_PAPER_ROW1 >= ANNUAL_POPUP_H - 3, "ledger rows run into the OK strip"
AB_FUND_ZERO_COL               = 7         ; click here for 0%
AB_FUND_BAR_COL                = 8         ; 10 cells, 10% each
AB_FUND_BAR_LEN                = 10
        .cerror (AB_FUND_BAR_COL + AB_FUND_BAR_LEN) * 2 > AB_X_PCT, "budget slider runs into the percent column"
        .cerror AB_X_MONEY + 10 > (ANNUAL_POPUP_W - 1) * 2, "budget money column runs into the border"

; Thin glyph bytes (text_put: $80 | ROM screen code).
TH_SPACE                       = $A0
TH_DOLLAR                      = $A4
TH_PCT                         = $A5
TH_PLUS                        = $AB
TH_COMMA                       = $AC
TH_MINUS                       = $AD
TH_0                           = $B0
SLIDER_ON_CHAR                 = SLIDER_GLYPH_BASE
SLIDER_OFF_CHAR                = SLIDER_GLYPH_BASE + 1

AB_ZERO_4 .macro target
        lda #0
        sta \target
        sta \target+1
        sta \target+2
        sta \target+3
.endmacro

AB_COPY_4 .macro dest, src
        lda \src
        sta \dest
        lda \src+1
        sta \dest+1
        lda \src+2
        sta \dest+2
        lda \src+3
        sta \dest+3
.endmacro

AB_ADD_32 .macro target, src
        clc
        lda \target
        adc \src
        sta \target
        lda \target+1
        adc \src+1
        sta \target+1
        lda \target+2
        adc \src+2
        sta \target+2
        lda \target+3
        adc \src+3
        sta \target+3
.endmacro

AB_STYLE .macro st
        lda #\st
        sta text_style
.endmacro

BUDGET_STRING .macro str, x, row
        lda #<\str
        sta ab_str_ptr
        lda #>\str
        sta ab_str_ptr+1
        lda #\x
        sta ab_str_col
        lda #\row
        sta ab_str_row
        jsr ab_draw_string
.endmacro

BUDGET_MONEY .macro amount, row
        lda #<\amount
        sta ab_amount_ptr
        lda #>\amount
        sta ab_amount_ptr+1
        lda #AB_X_MONEY
        sta ab_money_col
        lda #\row
        sta ab_money_row
        jsr ab_draw_money
.endmacro

;---------------------------------------------------------------------------------------
; Entry
;---------------------------------------------------------------------------------------

ovr_budget_main:
        lda #ANNUAL_POPUP_W
        sta popup_w
        lda #ANNUAL_POPUP_H
        sta popup_h
        lda #ANNUAL_POPUP_L
        sta popup_l
        lda #ANNUAL_POPUP_T
        sta popup_t

        lda #<budget_body_click
        sta popup_body_click_hook
        lda #>budget_body_click
        sta popup_body_click_hook+1
        lda #<budget_ok_click
        sta popup_ok_click_hook
        lda #>budget_ok_click
        sta popup_ok_click_hook+1

        jsr ab_build_slider_glyphs
        jsr budget_recompute_review
        lda #<str_annual_budget_title
        ldx #>str_annual_budget_title
        ldy #STR_ANNUAL_BUDGET_TITLE_LEN
        jsr overlay_open
        jsr ab_draw_paper
        jmp budget_render_body

; The ledger page: blank ruled paper with the margin line, the column heads and
; the total rules. Drawn once; budget_render_body only rewrites the entries.
ab_draw_paper:
        #AB_STYLE ST_PAPER
        lda #AB_PAPER_ROW0
        sta ab_str_y
_adp_row:
        ldx #1
_adp_cell:
        lda #$A0
        cpx #AB_X_MARGIN
        bne +
        lda #$80 | TG_MARGIN
+       ldy ab_str_y
        jsr ab_text
        inx
        cpx #ANNUAL_POPUP_W * 2 - 1
        bne _adp_cell
        inc ab_str_y
        lda ab_str_y
        cmp #AB_PAPER_ROW1 + 1
        bne _adp_row
        lda #TG_RULE1
        ldy #AB_ROW_RULE1
        jsr ab_rule
        lda #TG_RULE1
        ldy #AB_ROW_RULE2
        jsr ab_rule
        lda #TG_RULE2
        ldy #AB_ROW_RULE3
        jsr ab_rule
        #AB_STYLE ST_PAPER_NAVY
        BUDGET_STRING str_item, AB_X_HEAD, AB_ROW_HEAD
        BUDGET_STRING str_amount, AB_X_AMOUNT_HEAD, AB_ROW_HEAD
        BUDGET_STRING str_income, AB_X_HEAD, AB_ROW_INCOME
        BUDGET_STRING str_expenditures, AB_X_HEAD, AB_ROW_EXP
        #AB_STYLE ST_PAPER_GREY
        BUDGET_STRING str_rate_head, AB_X_RATE_HEAD, AB_ROW_INCOME
        BUDGET_STRING str_fund_head, AB_X_FUND_HEAD, AB_ROW_EXP
        rts

; A = rule glyph, Y = local row: the rule under the money column.
ab_rule:
        ora #$80
        sta ab_tmp
        ldx #AB_X_MONEY - 1
-       lda ab_tmp
        jsr ab_text
        inx
        cpx #AB_X_MONEY + 10
        bne -
        rts

budget_ok_click:
        jsr audio_click
        jsr budget_recompute_review
        lda finance_budget_apply_on_ok
        beq _boc_close
        jsr finance_accept_annual_review
_boc_close:
        jsr overlay_close
        rts

;---------------------------------------------------------------------------------------
; Click handling
;---------------------------------------------------------------------------------------

budget_body_click:
        lda mouse_x+1
        bne _bbc_done
        lda mouse_x
        lsr
        lsr
        lsr
        cmp popup_l
        bcc _bbc_done
        sec
        sbc popup_l
        sta ab_click_col

        lda mouse_y
        lsr
        lsr
        lsr
        cmp popup_t
        bcc _bbc_done
        sec
        sbc popup_t
        sta ab_click_row

        lda ab_click_row
        cmp #AB_RES_RATE_ROW
        beq _bbc_res
        cmp #AB_COM_RATE_ROW
        beq _bbc_com
        cmp #AB_IND_RATE_ROW
        beq _bbc_ind
        sec
        sbc #AB_FUND_ROW0
        cmp #3
        bcc _bbc_fund
        rts

_bbc_fund:
        tax                         ; 0 roads, 1 police, 2 fire
        lda ab_click_col
        sec
        sbc #AB_FUND_ZERO_COL
        bcc _bbc_done
        cmp #AB_FUND_BAR_LEN + 1
        bcs _bbc_done
        sta ab_tmp                  ; 0..10 -> 0..100%
        asl
        asl
        adc ab_tmp
        asl
        cmp finance_fund_road,x
        beq _bbc_done
        sta finance_fund_road,x
        bra _bbc_changed

_bbc_ind:
        lda ab_click_col
        cmp #AB_RATE_UP_COL
        beq _bbc_ind_up
        cmp #AB_RATE_DOWN_COL
        beq _bbc_ind_down
        rts
_bbc_ind_up:
        lda finance_ind_tax_rate
        cmp #FINANCE_TAX_RATE_MAX
        bcs _bbc_done
        inc finance_ind_tax_rate
        bra _bbc_changed
_bbc_ind_down:
        lda finance_ind_tax_rate
        beq _bbc_done
        dec finance_ind_tax_rate
        bra _bbc_changed

_bbc_res:
        lda ab_click_col
        cmp #AB_RATE_UP_COL
        beq _bbc_res_up
        cmp #AB_RATE_DOWN_COL
        beq _bbc_res_down
        rts
_bbc_res_up:
        lda finance_res_tax_rate
        cmp #FINANCE_TAX_RATE_MAX
        bcs _bbc_done
        inc finance_res_tax_rate
        bra _bbc_changed
_bbc_res_down:
        lda finance_res_tax_rate
        beq _bbc_done
        dec finance_res_tax_rate
        bra _bbc_changed

_bbc_com:
        lda ab_click_col
        cmp #AB_RATE_UP_COL
        beq _bbc_com_up
        cmp #AB_RATE_DOWN_COL
        beq _bbc_com_down
        rts
_bbc_com_up:
        lda finance_com_tax_rate
        cmp #FINANCE_TAX_RATE_MAX
        bcs _bbc_done
        inc finance_com_tax_rate
        bra _bbc_changed
_bbc_com_down:
        lda finance_com_tax_rate
        beq _bbc_done
        dec finance_com_tax_rate

_bbc_changed:
        jsr audio_click
        jsr budget_recompute_review
        jsr budget_render_body
_bbc_done:
        rts

;---------------------------------------------------------------------------------------
; Review math
;---------------------------------------------------------------------------------------

budget_recompute_review:
        jsr budget_compute_res_income
        jsr budget_compute_com_income
        jsr budget_compute_ind_income

        AB_COPY_4 finance_total_income, finance_res_income
        AB_ADD_32 finance_total_income, finance_com_income
        AB_ADD_32 finance_total_income, finance_ind_income

        ; services are paid at their funding level
        AB_COPY_4 ab_tax_base, finance_ytd_transport_expense
        lda finance_fund_road
        jsr ab_compute_tax_percent
        AB_COPY_4 ab_paid_road, ab_tax_quotient
        AB_COPY_4 ab_tax_base, finance_ytd_police_expense
        lda finance_fund_police
        jsr ab_compute_tax_percent
        AB_COPY_4 ab_paid_police, ab_tax_quotient
        AB_COPY_4 ab_tax_base, finance_ytd_fire_expense
        lda finance_fund_fire
        jsr ab_compute_tax_percent
        AB_COPY_4 ab_paid_fire, ab_tax_quotient

        AB_COPY_4 finance_total_expense, ab_paid_road
        AB_ADD_32 finance_total_expense, ab_paid_police
        AB_ADD_32 finance_total_expense, ab_paid_fire
        AB_ADD_32 finance_total_expense, finance_ytd_park_expense

        lda finance_total_income
        cmp finance_total_expense
        lda finance_total_income+1
        sbc finance_total_expense+1
        lda finance_total_income+2
        sbc finance_total_expense+2
        lda finance_total_income+3
        sbc finance_total_expense+3
        bcc _brr_negative

        lda #0
        sta finance_net_negative
        sec
        lda finance_total_income
        sbc finance_total_expense
        sta finance_net_abs
        lda finance_total_income+1
        sbc finance_total_expense+1
        sta finance_net_abs+1
        lda finance_total_income+2
        sbc finance_total_expense+2
        sta finance_net_abs+2
        lda finance_total_income+3
        sbc finance_total_expense+3
        sta finance_net_abs+3
        rts

_brr_negative:
        lda #1
        sta finance_net_negative
        sec
        lda finance_total_expense
        sbc finance_total_income
        sta finance_net_abs
        lda finance_total_expense+1
        sbc finance_total_income+1
        sta finance_net_abs+1
        lda finance_total_expense+2
        sbc finance_total_income+2
        sta finance_net_abs+2
        lda finance_total_expense+3
        sbc finance_total_income+3
        sta finance_net_abs+3
        rts

budget_compute_res_income:
        lda population
        sta ab_tax_base
        lda population+1
        sta ab_tax_base+1
        lda population+2
        sta ab_tax_base+2
        lda #0
        sta ab_tax_base+3
        lda finance_res_tax_rate
        jsr ab_compute_tax_percent
        AB_COPY_4 finance_res_income, ab_tax_quotient
        rts

budget_compute_com_income:
        jsr finance_sum_commercial_month
        AB_COPY_4 ab_tax_base, finance_month_com_base
        lda finance_com_tax_rate
        jsr ab_compute_tax_percent
        AB_COPY_4 finance_com_income, ab_tax_quotient
        rts

; Industry is taxed on its current development, like commerce.
budget_compute_ind_income:
        AB_ZERO_4 ab_tax_base
        ldx #0
_bcii_loop:
        cpx industrial_count
        bcs _bcii_done
        clc
        lda ab_tax_base
        adc industrial_dev_lo_arr,x
        sta ab_tax_base
        lda ab_tax_base+1
        adc industrial_dev_hi_arr,x
        sta ab_tax_base+1
        bcc +
        inc ab_tax_base+2
+       inx
        bra _bcii_loop
_bcii_done:
        lda finance_ind_tax_rate
        jsr ab_compute_tax_percent
        AB_COPY_4 finance_ind_income, ab_tax_quotient
        rts

; Compute floor((ab_tax_base * A) / 100) into ab_tax_quotient.
; Tax rates are UI percentages (7 = 7%), not multipliers.
ab_compute_tax_percent:
        sta ab_tax_rate
        AB_ZERO_4 ab_tax_product
        AB_ZERO_4 ab_tax_quotient
        ldx ab_tax_rate
        beq _actp_done
_actp_mul:
        AB_ADD_32 ab_tax_product, ab_tax_base
        dex
        bne _actp_mul
_actp_div:
        lda ab_tax_product+3
        bne _actp_sub
        lda ab_tax_product+2
        bne _actp_sub
        lda ab_tax_product+1
        bne _actp_sub
        lda ab_tax_product
        cmp #100
        bcc _actp_done
_actp_sub:
        sec
        lda ab_tax_product
        sbc #100
        sta ab_tax_product
        lda ab_tax_product+1
        sbc #0
        sta ab_tax_product+1
        lda ab_tax_product+2
        sbc #0
        sta ab_tax_product+2
        lda ab_tax_product+3
        sbc #0
        sta ab_tax_product+3
        inc ab_tax_quotient
        bne _actp_div
        inc ab_tax_quotient+1
        bne _actp_div
        inc ab_tax_quotient+2
        bne _actp_div
        inc ab_tax_quotient+3
        bra _actp_div
_actp_done:
        rts

;---------------------------------------------------------------------------------------
; Rendering
;---------------------------------------------------------------------------------------

budget_render_body:
        #AB_STYLE ST_PAPER
        BUDGET_STRING str_res_taxes, AB_X_LABEL, AB_RES_RATE_ROW
        BUDGET_MONEY finance_res_income, AB_RES_RATE_ROW
        BUDGET_STRING str_com_taxes, AB_X_LABEL, AB_COM_RATE_ROW
        BUDGET_MONEY finance_com_income, AB_COM_RATE_ROW
        BUDGET_STRING str_ind_taxes, AB_X_LABEL, AB_IND_RATE_ROW
        BUDGET_MONEY finance_ind_income, AB_IND_RATE_ROW
        lda finance_res_tax_rate
        ldx #AB_RES_RATE_ROW
        jsr ab_draw_rate_row
        lda finance_com_tax_rate
        ldx #AB_COM_RATE_ROW
        jsr ab_draw_rate_row
        lda finance_ind_tax_rate
        ldx #AB_IND_RATE_ROW
        jsr ab_draw_rate_row
        #AB_STYLE ST_PAPER
        BUDGET_STRING str_total_income, AB_X_LABEL, AB_ROW_TOTAL_IN
        #AB_STYLE ST_PAPER_GREEN
        BUDGET_MONEY finance_total_income, AB_ROW_TOTAL_IN

        #AB_STYLE ST_PAPER
        BUDGET_STRING str_roads, AB_X_LABEL, AB_FUND_ROW0
        BUDGET_STRING str_police, AB_X_LABEL, AB_FUND_ROW0 + 1
        BUDGET_STRING str_fire, AB_X_LABEL, AB_FUND_ROW0 + 2
        BUDGET_STRING str_parks, AB_X_LABEL, AB_ROW_PARKS
        BUDGET_STRING str_total_expenses, AB_X_LABEL, AB_ROW_TOTAL_EXP
        ldx #0
        jsr ab_draw_fund_row
        ldx #1
        jsr ab_draw_fund_row
        ldx #2
        jsr ab_draw_fund_row
        #AB_STYLE ST_PAPER_RED
        BUDGET_MONEY ab_paid_road, AB_FUND_ROW0
        BUDGET_MONEY ab_paid_police, AB_FUND_ROW0 + 1
        BUDGET_MONEY ab_paid_fire, AB_FUND_ROW0 + 2
        BUDGET_MONEY finance_ytd_park_expense, AB_ROW_PARKS
        BUDGET_MONEY finance_total_expense, AB_ROW_TOTAL_EXP

        #AB_STYLE ST_PAPER          ; the net line: green revenue, red loss
        lda #AB_X_HEAD              ; clear the label (revenue / loss differ)
        sta ab_clear_col
        lda #AB_ROW_NET
        sta ab_clear_row
        lda #11
        sta ab_clear_len
        jsr ab_clear_span
        lda finance_net_negative
        bne _brb_loss
        #AB_STYLE ST_PAPER_GREEN
        BUDGET_STRING str_net_revenue, AB_X_HEAD, AB_ROW_NET
        bra _brb_net_money
_brb_loss:
        #AB_STYLE ST_PAPER_RED
        BUDGET_STRING str_net_loss, AB_X_HEAD, AB_ROW_NET
_brb_net_money:
        BUDGET_MONEY finance_net_abs, AB_ROW_NET
        rts

; X = 0 roads / 1 police / 2 fire: slider bar + percent.
ab_draw_fund_row:
        stx ab_fund_idx
        txa
        clc
        adc #AB_FUND_ROW0
        sta ab_fund_lrow
        clc
        adc popup_t
        sta ab_fund_row
        lda finance_fund_road,x
        sta ab_fund_pct
        ldx #0                      ; filled cells = pct / 10
        lda ab_fund_pct
-       cmp #10
        bcc +
        sbc #10
        inx
        bra -
+       stx ab_fund_fill
        lda #0
        sta ab_fund_i
_adfr_cell:
        lda #>SLIDER_ON_CHAR
        sta snc_char_hi
        lda ab_fund_i
        cmp ab_fund_fill
        lda #<SLIDER_ON_CHAR
        bcc +
        lda #<SLIDER_OFF_CHAR
+       pha
        lda ab_fund_i
        clc
        adc #AB_FUND_BAR_COL
        clc
        adc popup_l
        tax
        ldy ab_fund_row
        pla
        jsr set_fcm_char16
        inc ab_fund_i
        lda ab_fund_i
        cmp #AB_FUND_BAR_LEN
        bne _adfr_cell
        ; "100%" / " 50%" / "  0%"
        lda ab_fund_pct
        ldx #0
-       cmp #100
        bcc +
        sbc #100
        inx
        bra -
+       stx ab_fund_d100
        ldx #0
-       cmp #10
        bcc +
        sbc #10
        inx
        bra -
+       sta ab_fund_d1
        stx ab_fund_d10
        lda #TH_SPACE
        ldx ab_fund_d100
        beq +
        txa
        ora #TH_0
+       ldx #AB_X_PCT
        jsr _adfr_put
        lda #TH_SPACE
        ldx ab_fund_d100
        bne +
        ldx ab_fund_d10
        beq ++
+       lda ab_fund_d10
        ora #TH_0
+       ldx #AB_X_PCT + 1
        jsr _adfr_put
        lda ab_fund_d1
        ora #TH_0
        ldx #AB_X_PCT + 2
        jsr _adfr_put
        lda #TH_PCT
        ldx #AB_X_PCT + 3
_adfr_put:
        ldy ab_fund_lrow
        jmp ab_text

; Stamp the two slider glyphs (filled step, empty track) into char RAM.
ab_build_slider_glyphs:
        ; Written straight into the 640-mode doubled layout (fcm_char_addr /
        ; fcm_dbl_off, resident): every pixel twice.
        lda #0
        sta ab_g
_absg_glyph:
        lda ab_g
        clc
        adc #<SLIDER_GLYPH_BASE
        ldx #>SLIDER_GLYPH_BASE
        jsr fcm_char_addr           ; PTR = the glyph's doubled bitmap
        ldy #0                      ; byte index b = row*8 + x
_absg_row:
        tya
        lsr
        lsr
        lsr
        sta ab_pix
        lda ab_g
        asl
        asl
        asl
        ora ab_pix
        tax
        lda ab_slider_bits,x
        sta ab_tmp
_absg_px:
        lda #PAL_PAPER              ; ledger paper, ruled on pixel row 7
        cpy #56
        bcc +
        lda #PAL_RULE
+       asl ab_tmp
        bcc +
        lda #$07                    ; filled step: green
        ldx ab_g
        beq +
        lda #$29                    ; empty track: mid grey
+       sta ab_pix
        tya
        jsr fcm_dbl_off
        taz
        lda ab_pix
        sta [PTR],z
        inz
        sta [PTR],z
        iny
        tya
        and #7
        bne _absg_px
        cpy #64
        bne _absg_row
        inc ab_g
        lda ab_g
        cmp #SLIDER_GLYPH_COUNT
        bne _absg_glyph
        rts
        .cerror (SLIDER_GLYPH_BASE & $FF) + SLIDER_GLYPH_COUNT > 256, "slider glyph ids must not cross a 256 boundary"
        .cerror SLIDER_GLYPH_COUNT != 2, "ovr-budget stamps exactly two slider glyphs"
ab_slider_bits:
        .byte $00, $00, $7E, $7E, $7E, $7E, $7E, $00    ; filled
        .byte $00, $00, $00, $00, $FF, $00, $00, $00    ; empty

; A = rate %, X = popup-local row: "-  07%  +" (the - / + are click targets).
ab_draw_rate_row:
        sta ab_rate_value
        stx ab_rate_row
        #AB_STYLE ST_PAPER_RED
        lda #TH_MINUS
        ldx #AB_RATE_DOWN_COL * 2
        ldy ab_rate_row
        jsr ab_text
        #AB_STYLE ST_PAPER_GREEN
        lda #TH_PLUS
        ldx #AB_RATE_UP_COL * 2
        jsr ab_text
        #AB_STYLE ST_PAPER
        lda ab_rate_value
        ldx #0
-       cmp #10
        bcc +
        sec
        sbc #10
        inx
        bra -
+       sta ab_rate_units
        txa
        ora #TH_0
        ldx #AB_X_RATE
        ldy ab_rate_row
        jsr ab_text
        lda ab_rate_units
        ora #TH_0
        ldx #AB_X_RATE + 1
        jsr ab_text
        lda #TH_PCT
        ldx #AB_X_RATE + 2
        jmp ab_text

; Draw the 0-terminated thin string ab_str_ptr at popup-local physical column
; ab_str_col, row ab_str_row.
ab_draw_string:
        lda ab_str_ptr
        sta PTR2
        lda ab_str_ptr+1
        sta PTR2+1
        lda popup_l
        asl
        clc
        adc ab_str_col
        sta ab_str_x
        lda popup_t
        clc
        adc ab_str_row
        sta ab_str_y
        ldy #0
-       lda (PTR2),y
        beq +
        phy
        ldx ab_str_x
        ldy ab_str_y
        jsr text_put
        inc ab_str_x
        ply
        iny
        bra -
+       rts

; A = glyph byte (text_put), X = popup-local physical column, Y = local row.
; Preserves X and Y (the local values).
ab_text:
        sta ab_ch
        stx ab_str_x
        sty ab_str_y
        lda popup_l
        asl
        clc
        adc ab_str_x
        tax
        tya
        clc
        adc popup_t
        tay
        lda ab_ch
        jsr text_put
        ldx ab_str_x
        ldy ab_str_y
        rts

; ab_clear_len blank cells (current style) from popup-local physical column
; ab_clear_col on row ab_clear_row.
ab_clear_span:
        ldx ab_clear_col
        ldy ab_clear_row
-       lda #TH_SPACE
        jsr ab_text
        inx
        dec ab_clear_len
        bne -
        rts

; "$1,234,567" at popup-local physical column ab_money_col, row ab_money_row;
; leading zeros (and their commas) are blank.
ab_draw_money:
        lda ab_amount_ptr
        sta PTR2
        lda ab_amount_ptr+1
        sta PTR2+1
        ldy #0
        lda (PTR2),y
        sta ab_amount_work
        iny
        lda (PTR2),y
        sta ab_amount_work+1
        iny
        lda (PTR2),y
        sta ab_amount_work+2
        iny
        lda (PTR2),y
        sta ab_amount_work+3
        jsr ab_amount_to_digits
        lda ab_money_col
        sta ab_mx
        lda #TH_SPACE               ; the "$" floats: drawn left of the first digit
        jsr _adm_put
        lda #0
        sta ab_seen
        sta ab_digit_idx
_adm_loop:
        ldx ab_digit_idx
        cpx #7
        bcs _adm_done
        cpx #1                      ; separators before digits 1 and 4
        beq _adm_sep
        cpx #4
        bne _adm_dig
_adm_sep:
        lda #TH_SPACE
        ldy ab_seen
        beq +
        lda #TH_COMMA
+       jsr _adm_put
_adm_dig:
        ldx ab_digit_idx
        lda ab_digits,x
        cpx #6
        beq _adm_show
        ora ab_seen
        beq _adm_blank
        lda ab_digits,x
_adm_show:
        ldy ab_seen
        bne +
        pha
        dec ab_mx
        lda #TH_DOLLAR
        jsr _adm_put
        pla
+       ldy #1
        sty ab_seen
        ora #TH_0
        bra _adm_out
_adm_blank:
        lda #TH_SPACE
_adm_out:
        jsr _adm_put
        inc ab_digit_idx
        bra _adm_loop
_adm_done:
        rts
_adm_put:
        ldx ab_mx
        ldy ab_money_row
        jsr ab_text
        inc ab_mx
        rts

ab_amount_to_digits:
        ldx #0
_aatd_loop:
        lda #0
        sta ab_digit_count
_aatd_sub:
        lda ab_amount_work
        cmp ab_powers_lo,x
        lda ab_amount_work+1
        sbc ab_powers_hi,x
        lda ab_amount_work+2
        sbc ab_powers_up,x
        lda ab_amount_work+3
        sbc #0
        bcc _aatd_next
        sec
        lda ab_amount_work
        sbc ab_powers_lo,x
        sta ab_amount_work
        lda ab_amount_work+1
        sbc ab_powers_hi,x
        sta ab_amount_work+1
        lda ab_amount_work+2
        sbc ab_powers_up,x
        sta ab_amount_work+2
        lda ab_amount_work+3
        sbc #0
        sta ab_amount_work+3
        inc ab_digit_count
        bra _aatd_sub
_aatd_next:
        lda ab_digit_count
        sta ab_digits,x
        inx
        cpx #7
        bne _aatd_loop
        rts

ab_powers_lo:  .byte $40,$A0,$10,$E8,$64,$0A,$01
ab_powers_hi:  .byte $42,$86,$27,$03,$00,$00,$00
ab_powers_up:  .byte $0F,$01,$00,$00,$00,$00,$00

;---------------------------------------------------------------------------------------
; Strings
;---------------------------------------------------------------------------------------

        .include "../shared/thin_enc.asm"
        .enc "thin"
str_annual_budget_title:
        .text "Annual Budget"
STR_ANNUAL_BUDGET_TITLE_LEN = * - str_annual_budget_title
str_income:             .text "INCOME", 0
str_res_taxes:          .text "Residential taxes", 0
str_com_taxes:          .text "Commercial taxes", 0
str_ind_taxes:          .text "Industrial taxes", 0
str_total_income:       .text "Total income", 0
str_expenditures:       .text "EXPENSES", 0
str_roads:              .text "Roads", 0
str_police:             .text "Police", 0
str_fire:               .text "Fire", 0
str_parks:              .text "Parks", 0
str_total_expenses:     .text "Total expenses", 0
str_net_revenue:        .text "NET REVENUE", 0
str_net_loss:           .text "NET LOSS", 0
str_item:               .text "Item", 0
str_amount:             .text "Amount", 0
str_rate_head:          .text "Tax rate", 0
str_fund_head:          .text "Funding", 0
        .enc "none"

;---------------------------------------------------------------------------------------
; Scratch
;---------------------------------------------------------------------------------------

ab_click_col:           .byte 0
ab_click_row:           .byte 0
ab_rate_value:          .byte 0
ab_rate_row:            .byte 0
ab_rate_tens:           .byte 0
ab_rate_units:          .byte 0
ab_str_ptr:             .word 0
ab_str_len:             .byte 0
ab_str_col:             .byte 0
ab_str_row:             .byte 0
ab_str_idx:             .byte 0
ab_str_x:               .byte 0
ab_str_y:               .byte 0
ab_ch:                  .byte 0
ab_mx:                  .byte 0
ab_divider_row:         .byte 0
ab_divider_col:         .byte 0
ab_clear_col:           .byte 0
ab_clear_row:           .byte 0
ab_clear_len:           .byte 0
ab_clear_idx:           .byte 0
ab_amount_ptr:          .word 0
ab_money_col:           .byte 0
ab_money_row:           .byte 0
ab_amount_work:         .byte 0, 0, 0, 0
ab_digits:              .fill 7, 0
ab_digit_count:         .byte 0
ab_digit_idx:           .byte 0
ab_seen:                .byte 0
ab_tax_base:            .byte 0, 0, 0, 0
ab_tax_product:         .byte 0, 0, 0, 0
ab_tax_quotient:        .byte 0, 0, 0, 0
ab_tax_rate:            .byte 0
ab_paid_road:           .byte 0, 0, 0, 0    ; YTD request * funding %
ab_paid_police:         .byte 0, 0, 0, 0
ab_paid_fire:           .byte 0, 0, 0, 0
ab_tmp:                 .byte 0
ab_g:                   .byte 0
ab_pix:                 .byte 0
ab_fund_idx:            .byte 0
ab_fund_row:            .byte 0
ab_fund_lrow:           .byte 0
ab_fund_pct:            .byte 0
ab_fund_fill:           .byte 0
ab_fund_i:              .byte 0
ab_fund_d100:           .byte 0
ab_fund_d10:            .byte 0
ab_fund_d1:             .byte 0

        .cerror * > OVR_WINDOW_ADDR + OVR_WINDOW_SIZE, "budget overlay exceeds OVR_WINDOW_SIZE"
