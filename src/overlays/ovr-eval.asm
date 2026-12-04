;=======================================================================================
; City evaluation overlay (PRG, compiles to $A000).
;
; Loaded from Attic by eval_invoke (evaluation.asm) when the player presses E.
; Opens a modal popup in the budget-window style:
;
;   IS THE MAYOR DOING A GOOD JOB?
;     YES: 62%          NO: 38%
;   WORST PROBLEMS:
;     CRIME             41%
;     TRAFFIC           30%
;     TAXES             12%
;   ------------------------------
;   POPULATION:         $   12345   (no $; plain number)
;   NET MIGRATION:      +    1234
;   ASSESSED VALUE:     $ 1234567
;   CATEGORY:           TOWN
;   OVERALL SCORE:            620
;
;   SINCE LAST YEAR:    +      15   (score now - score at the last year end;
;                                    hidden until a year end has passed)
;
; Everything is computed on open from live state; the only resident inputs are
; eval_pop_year and eval_score_last (evaluation.asm).
;
; Entry points (jump table at $A000): +0 open the window (eval_invoke),
; +3 quiet year-end pass (eval_year_score): compute the score into
; eval_score_last and return, no popup.
;
; Problems (severity 0..255 each, shown as % of citizens = sev * 100 / 255;
; all zero while the city has no residents):
;   CRIME          lv_avg_crime * 2            (crime at homes, landvalue.asm)
;   POLLUTION      lv_avg_poll * 2
;   HOUSING COSTS  (lv_avg_lv - 64) * 2        (expensive land at homes)
;   TAXES          (R + C + I rate - 15) * 6   (some grumbling at the default 7%)
;   UNEMPLOYMENT   (max(C,0) + max(I,0)) * 2   (unfilled job demand = no work)
;   TRAFFIC        average traffic level (0..4) on road cells * 32
;   POWER OUTAGES  unpowered zones last month * 16
;
; Score = 1000 - sum(sev) / 2 - 50 per missing stadium / seaport / airport the
; city wants (demand.asm), clamped 0..1000; 500 with no residents. The poll is
; YES = score / 10. City class follows population: VILLAGE < 2000 <= TOWN <
; 10000 <= CITY < 50000 <= CAPITAL < 100000 <= METROPOLIS < 500000 <=
; MEGALOPOLIS. Net migration = population - population at the last year end.
; Assessed value = roads $10, power lines $5, rails $20 per cell, every
; structure at its build cost, $100 per zone, + population * 5 +
; (commercial + industrial development) * 10, capped at $9,999,999.
;=======================================================================================

        .cpu "45gs02"
        .include "../../target/mega-simcity.lbl"

        * = OVR_WINDOW_ADDR

EVAL_POPUP_W            = 34
EVAL_POPUP_H            = 20
EVAL_POPUP_L            = 5
EVAL_POPUP_T            = 3

EV_LABEL_COL            = 2
EV_INDENT_COL           = 4
EV_VALUE_COL            = 21        ; prefix ($ / + / -) column; 7 digits follow
EV_PCT_COL              = 22        ; 3 digits then %
EV_NO_LABEL_COL         = 16
EV_NO_PCT_COL           = 20
EV_YES_PCT_COL          = 9
EV_PROBLEM_ROW          = 7
EV_PROBLEMS             = 7
EV_SHOWN                = 3

EV_GLYPH_PCT            = EVAL_GLYPH_BASE + 0
EV_GLYPH_PLUS           = EVAL_GLYPH_BASE + 1
EV_GLYPH_MINUS          = EVAL_GLYPH_BASE + 2
EV_GLYPH_QUESTION       = EVAL_GLYPH_BASE + 3

; In-string codes for chars outside the 8-bit text range (drawn via
; set_fcm_char16) and for blank panel cells.
EV_CODE_GLYPH           = $F0       ; $F0..$F3 -> EVAL_GLYPH_BASE + n
EV_CODE_SPACE           = $FE

        .enc "eval"
        .cdef "AZ", UI_TEXT_A
        .cdef "09", UI_TEXT_0
        .cdef "  ", EV_CODE_SPACE
        .cdef "::", UI_TEXT_COLON
        .cdef "..", UI_TEXT_DOT
        .cdef ",,", UI_TEXT_COMMA
        .cdef "$$", UI_TEXT_DOLLAR
        .cdef "%%", EV_CODE_GLYPH + 0
        .cdef "++", EV_CODE_GLYPH + 1
        .cdef "--", EV_CODE_GLYPH + 2
        .cdef "??", EV_CODE_GLYPH + 3

EV_TEXT .macro text
        .byte len(\text)
        .text \text
.endmacro

; Draw a length-prefixed string at popup-relative (col, row).
EV_STRING .macro str, col, row
        lda #<\str
        ldx #>\str
        ldy #\col
        sty ev_col
        ldy #\row
        jsr ev_draw_string
.endmacro

;---------------------------------------------------------------------------------------
; Entry
;---------------------------------------------------------------------------------------

        jmp ovr_eval_main               ; +0
        jmp ovr_eval_year_end           ; +3

ovr_eval_year_end:
        jsr ev_compute
        lda ev_score
        sta eval_score_last
        lda ev_score+1
        sta eval_score_last+1
        rts

ovr_eval_main:
        jsr ev_build_glyphs
        jsr ev_compute

        lda #EVAL_POPUP_W
        sta popup_w
        lda #EVAL_POPUP_H
        sta popup_h
        lda #EVAL_POPUP_L
        sta popup_l
        lda #EVAL_POPUP_T
        sta popup_t

        lda #<eval_body_click
        sta popup_body_click_hook
        lda #>eval_body_click
        sta popup_body_click_hook+1
        lda #<eval_ok_click
        sta popup_ok_click_hook
        lda #>eval_ok_click
        sta popup_ok_click_hook+1

        lda #<str_title
        ldx #>str_title
        ldy #STR_TITLE_LEN
        jsr overlay_open
        jmp ev_render

eval_ok_click:
        jsr audio_click
        jmp overlay_close

; GRAPHS (popup-local cols EV_GRAPHS_COL.., rows 17-18): close and ask the
; main loop for the history graph overlay (ovr-graph).
EV_GRAPHS_COL           = 3
EV_GRAPHS_ROW           = EVAL_POPUP_H - 3
eval_body_click:
        lda mouse_y
        lsr
        lsr
        lsr
        sec
        sbc popup_t
        sec
        sbc #EV_GRAPHS_ROW
        cmp #2
        bcs +
        lda mouse_x+1
        bne +
        lda mouse_x
        lsr
        lsr
        lsr
        sec
        sbc popup_l
        sec
        sbc #EV_GRAPHS_COL - 1
        cmp #9
        bcs +
        lda #UI_REQ_GRAPH
        sta ui_request
        bra eval_ok_click
+       rts

;---------------------------------------------------------------------------------------
; Glyphs: %, +, -, ? stamped into EVAL_GLYPH_BASE.. in the text style (black on
; the $0C panel), so the window can print percentages, signed migration and
; the poll question. Rebuilt on every open (cheap; char RAM is never saved).
;---------------------------------------------------------------------------------------

ev_build_glyphs:
        ; Written straight into the 640-mode doubled layout (fcm_char_addr /
        ; fcm_dbl_off, resident): every pixel twice.
        lda #0
        sta ev_g
_ebg_glyph:
        lda ev_g
        clc
        adc #<EVAL_GLYPH_BASE
        ldx #>EVAL_GLYPH_BASE
        jsr fcm_char_addr           ; PTR = the glyph's doubled bitmap
        ldy #0                      ; byte index b = row*8 + x
_ebg_row:
        tya
        lsr
        lsr
        lsr
        sta ev_tmp+1
        lda ev_g
        asl
        asl
        asl
        ora ev_tmp+1
        tax
        lda ev_glyph_bits,x
        sta ev_tmp
_ebg_px:
        lda #$0C                    ; UI_TEXT_BG
        asl ev_tmp
        bcc +
        lda #$00                    ; UI_TEXT_FG
+       sta ev_pix
        tya
        jsr fcm_dbl_off
        taz
        lda ev_pix
        sta [PTR],z
        inz
        sta [PTR],z
        iny
        tya
        and #7
        bne _ebg_px
        cpy #64
        bne _ebg_row
        inc ev_g
        lda ev_g
        cmp #EVAL_GLYPH_COUNT
        bne _ebg_glyph
        rts
        .cerror (EVAL_GLYPH_BASE & $FF) + EVAL_GLYPH_COUNT > 256, "eval glyph ids must not cross a 256 boundary"

        .cerror EVAL_GLYPH_COUNT != 4, "ovr-eval stamps exactly four glyphs"

; C64 character ROM bitmaps.
ev_glyph_bits:
        .byte $62, $66, $0C, $18, $30, $66, $46, $00    ; %
        .byte $00, $18, $18, $7E, $18, $18, $00, $00    ; +
        .byte $00, $00, $00, $7E, $00, $00, $00, $00    ; -
        .byte $3C, $66, $06, $0C, $18, $00, $18, $00    ; ?

;---------------------------------------------------------------------------------------
; Math
;---------------------------------------------------------------------------------------

ev_compute:
        jsr ev_scan_map
        jsr ev_compute_problems
        jsr ev_pick_top
        jsr ev_compute_score
        jsr ev_compute_class
        jmp ev_compute_migration

; A * Y -> A, saturating at 255.
ev_mul_sat:
        sta MULTINA
        sty MULTINB
        lda #0
        sta MULTINA+1
        sta MULTINA+2
        sta MULTINA+3
        sta MULTINB+1
        sta MULTINB+2
        sta MULTINB+3
        lda MULTOUT+1
        bne +
        lda MULTOUT
        rts
+       lda #$FF
        rts

ev_compute_problems:
        ; 0 CRIME
        lda lv_avg_crime
        ldy #2
        jsr ev_mul_sat
        sta ev_sev+0
        ; 1 POLLUTION
        lda lv_avg_poll
        ldy #2
        jsr ev_mul_sat
        sta ev_sev+1
        ; 2 HOUSING COSTS
        lda lv_avg_lv
        sec
        sbc #64
        bcs +
        lda #0
+       ldy #2
        jsr ev_mul_sat
        sta ev_sev+2
        ; 3 TAXES
        lda finance_res_tax_rate
        clc
        adc finance_com_tax_rate
        clc
        adc finance_ind_tax_rate
        sec
        sbc #15
        bcs +
        lda #0
+       ldy #6
        jsr ev_mul_sat
        sta ev_sev+3
        ; 4 UNEMPLOYMENT (unfilled job demand)
        lda #0
        sta ev_tmp
        lda demand_com
        bmi +
        sta ev_tmp
+       lda demand_ind
        bmi +
        clc
        adc ev_tmp
        sta ev_tmp
+       lda ev_tmp
        ldy #2
        jsr ev_mul_sat
        sta ev_sev+4
        ; 5 TRAFFIC: sum(level) * 32 / road cells
        jsr ev_traffic_severity
        sta ev_sev+5
        ; 6 POWER OUTAGES
        lda news_last_unpowered
        ldy #16
        jsr ev_mul_sat
        sta ev_sev+6
        ; nobody to poll yet -> no problems
        lda population
        ora population+1
        ora population+2
        bne +
        ldx #EV_PROBLEMS-1
-       sta ev_sev,x
        dex
        bpl -
+       rts

; ev_tsum (24-bit) * 32 / ev_roads (16-bit), saturating at 255. The quotient is
; found by repeated subtraction (at most 256 rounds).
ev_traffic_severity:
        lda ev_roads
        ora ev_roads+1
        bne +
        lda #0
        rts
+       ldx #5                      ; * 32
-       asl ev_tsum
        rol ev_tsum+1
        rol ev_tsum+2
        rol ev_tsum+3
        dex
        bne -
        ldx #0
_ets_loop:
        sec
        lda ev_tsum
        sbc ev_roads
        sta ev_tmp
        lda ev_tsum+1
        sbc ev_roads+1
        tay
        lda ev_tsum+2
        sbc #0
        sta ev_tmp+1
        lda ev_tsum+3
        sbc #0
        bcc _ets_done
        sta ev_tsum+3
        lda ev_tmp+1
        sta ev_tsum+2
        sty ev_tsum+1
        lda ev_tmp
        sta ev_tsum
        inx
        bne _ets_loop
        dex                         ; 255
_ets_done:
        txa
        rts

; Choose up to EV_SHOWN problems with the highest non-zero severity.
ev_pick_top:
        lda #0
        sta ev_picked
        sta ev_picked+1
        sta ev_picked+2
        sta ev_picked+3
        sta ev_picked+4
        sta ev_picked+5
        sta ev_picked+6
        sta ev_top_count
_ept_round:
        lda #0
        sta ev_tmp                  ; best severity
        lda #$FF
        sta ev_tmp+1                ; best index
        ldx #EV_PROBLEMS-1
-       lda ev_picked,x
        bne +
        lda ev_sev,x
        cmp ev_tmp
        bcc +
        beq +
        sta ev_tmp
        stx ev_tmp+1
+       dex
        bpl -
        ldx ev_tmp+1
        bmi _ept_done               ; nothing left above zero
        inc ev_picked,x
        txa
        ldy ev_top_count
        sta ev_top,y
        inc ev_top_count
        lda ev_top_count
        cmp #EV_SHOWN
        bne _ept_round
_ept_done:
        rts

ev_compute_score:
        ; penalty = sum(sev) / 2 + 50 per wanted-and-missing special building
        lda #0
        sta ev_tmp
        sta ev_tmp+1
        ldx #EV_PROBLEMS-1
-       clc
        lda ev_tmp
        adc ev_sev,x
        sta ev_tmp
        bcc +
        inc ev_tmp+1
+       dex
        bpl -
        lsr ev_tmp+1
        ror ev_tmp
        ldx #2
-       lda demand_need,x
        beq +
        clc
        lda ev_tmp
        adc #50
        sta ev_tmp
        bcc +
        inc ev_tmp+1
+       dex
        bpl -
        ; score = 1000 - penalty, floored at 0; 500 for an empty city
        lda population
        ora population+1
        ora population+2
        bne +
        lda #<500
        sta ev_score
        lda #>500
        sta ev_score+1
        bra _ecs_poll
+       sec
        lda #<1000
        sbc ev_tmp
        sta ev_score
        lda #>1000
        sbc ev_tmp+1
        sta ev_score+1
        bcs _ecs_poll
        lda #0
        sta ev_score
        sta ev_score+1
_ecs_poll:
        ; YES = score / 10, NO = 100 - YES
        lda ev_score
        sta ev_tmp
        lda ev_score+1
        sta ev_tmp+1
        ldx #0
-       sec
        lda ev_tmp
        sbc #10
        tay
        lda ev_tmp+1
        sbc #0
        bcc +
        sta ev_tmp+1
        sty ev_tmp
        inx
        bra -
+       stx ev_yes
        sec
        lda #100
        sbc ev_yes
        sta ev_no
        rts

ev_compute_class:
        ldx #0
-       cpx #EV_CLASS_THRESHOLDS
        beq _ecc_done
        lda population
        cmp ev_class_lo,x
        lda population+1
        sbc ev_class_mid,x
        lda population+2
        sbc ev_class_hi,x
        bcc _ecc_done               ; population < threshold x
        inx
        bra -
_ecc_done:
        stx ev_class
        rts

ev_compute_migration:
        sec
        lda population
        sbc eval_pop_year
        sta ev_mig
        lda population+1
        sbc eval_pop_year+1
        sta ev_mig+1
        lda population+2
        sbc eval_pop_year+2
        sta ev_mig+2
        lda #0
        sta ev_mig+3
        sta ev_mig_neg
        bcs +
        inc ev_mig_neg              ; negate the 24-bit difference
        sec
        lda #0
        sbc ev_mig
        sta ev_mig
        lda #0
        sbc ev_mig+1
        sta ev_mig+1
        lda #0
        sbc ev_mig+2
        sta ev_mig+2
+       rts

;---------------------------------------------------------------------------------------
; Assessed value + traffic: one pass over the map.
;---------------------------------------------------------------------------------------

EV_ADD8 .macro amount
        lda #\amount
        jsr ev_add_val8
.endmacro

ev_add_val8:
        clc
        adc ev_val
        sta ev_val
        bcc +
        inc ev_val+1
        bne +
        inc ev_val+2
        bne +
        inc ev_val+3
+       rts

; ev_val += ev_add (32-bit)
ev_add_val32:
        clc
        lda ev_val
        adc ev_add
        sta ev_val
        lda ev_val+1
        adc ev_add+1
        sta ev_val+1
        lda ev_val+2
        adc ev_add+2
        sta ev_val+2
        lda ev_val+3
        adc ev_add+3
        sta ev_val+3
        rts

ev_scan_map:
        lda #0
        ldx #3
-       sta ev_val,x
        sta ev_tsum,x
        dex
        bpl -
        sta ev_roads
        sta ev_roads+1
        lda #<ATTIC_MAP_PHYS
        sta MAP_PTR
        lda #>ATTIC_MAP_PHYS
        sta MAP_PTR+1
        lda #`ATTIC_MAP_PHYS
        sta MAP_PTR+2
        lda #(ATTIC_MAP_PHYS >> 24)
        sta MAP_PTR+3
        lda #FIN_SCAN_FULL_PAGES+1  ; pages left, the partial last one included
        sta ev_pages
_esm_page:
        ldz #0
_esm_cell:
        lda [MAP_PTR],z
        cmp #ROAD_CELL_FIRST
        bcc _esm_next
        cmp #ROAD_CELL_LAST+1
        bcs _esm_not_road
        ; road: $10 + its traffic level
        #EV_ADD8 10
        inc ev_roads
        bne +
        inc ev_roads+1
+       lda #`ATTIC_TRAFFIC_PHYS
        sta MAP_PTR+2
        lda [MAP_PTR],z
        ldy #`ATTIC_MAP_PHYS
        sty MAP_PTR+2
        clc
        adc ev_tsum
        sta ev_tsum
        bcc _esm_next
        inc ev_tsum+1
        bne _esm_next
        inc ev_tsum+2
        bra _esm_next
_esm_not_road:
        cmp #POWERLINE_CELL_FIRST
        bcc _esm_struct
        cmp #POWERLINE_CELL_LAST+1
        bcc _esm_wire
        cmp #POWER_BRIDGE_CELL_FIRST
        bcc _esm_struct
        cmp #POWER_BRIDGE_CELL_LAST+1
        bcc _esm_wire
        cmp #RAIL_CELL_FIRST
        bcc _esm_struct
        cmp #RAIL_CELL_LAST+1
        bcs _esm_struct
        #EV_ADD8 20
        bra _esm_next
_esm_wire:
        #EV_ADD8 5
        bra _esm_next
_esm_struct:
        ldx #struct_count-1
-       cmp struct_cell_base,x
        beq _esm_struct_hit
        dex
        bpl -
_esm_next:
        inz
        beq _esm_page_done
        lda ev_pages
        cmp #1
        bne _esm_cell
        cpz #FIN_SCAN_REMAINDER     ; last, partial page
        bcc _esm_cell
        bra _esm_extras
_esm_page_done:
        inc MAP_PTR+1
        dec ev_pages
        bra _esm_page
_esm_struct_hit:
        lda struct_cost_lo,x
        sta ev_add
        lda struct_cost_hi,x
        sta ev_add+1
        lda #0
        sta ev_add+2
        sta ev_add+3
        jsr ev_add_val32
        bra _esm_next

_esm_extras:
        ; $100 per zone (all three registries)
        lda zone_org_count
        clc
        adc commercial_count
        sta ev_add
        lda #0
        adc #0
        sta ev_add+1
        lda ev_add
        clc
        adc industrial_count
        sta ev_add
        bcc +
        inc ev_add+1
+       ldx #100
-       phx
        lda #0
        sta ev_add+2
        sta ev_add+3
        jsr ev_add_val32
        plx
        dex
        bne -
        ; population * 5
        lda population
        sta ev_add
        lda population+1
        sta ev_add+1
        lda population+2
        sta ev_add+2
        lda #0
        sta ev_add+3
        ldx #5
-       phx
        jsr ev_add_val32
        plx
        dex
        bne -
        ; (commercial + industrial development) * 10
        lda #0
        ldx #3
-       sta ev_add,x
        dex
        bpl -
        ldx #0
-       cpx commercial_count
        bcs +
        clc
        lda ev_add
        adc commercial_dev_lo_arr,x
        sta ev_add
        lda ev_add+1
        adc commercial_dev_hi_arr,x
        sta ev_add+1
        bcc _esm_com_next
        inc ev_add+2
_esm_com_next:
        inx
        bra -
+       ldx #0
-       cpx industrial_count
        bcs +
        clc
        lda ev_add
        adc industrial_dev_lo_arr,x
        sta ev_add
        lda ev_add+1
        adc industrial_dev_hi_arr,x
        sta ev_add+1
        bcc _esm_ind_next
        inc ev_add+2
_esm_ind_next:
        inx
        bra -
+       ldx #10
-       phx
        jsr ev_add_val32
        plx
        dex
        bne -
        ; cap at 9,999,999 (seven display digits)
        lda ev_val
        cmp #<9999999
        lda ev_val+1
        sbc #>9999999
        lda ev_val+2
        sbc #`9999999
        lda ev_val+3
        sbc #0
        bcc +
        lda #<9999999
        sta ev_val
        lda #>9999999
        sta ev_val+1
        lda #`9999999
        sta ev_val+2
        lda #0
        sta ev_val+3
+       rts

        .cerror (ATTIC_TRAFFIC_PHYS ^ ATTIC_MAP_PHYS) & $FF00FFFF != 0, "traffic / map arrays must differ only in byte 2"

;---------------------------------------------------------------------------------------
; Rendering
;---------------------------------------------------------------------------------------

ev_render:
        #EV_STRING str_question, EV_LABEL_COL, 3
        #EV_STRING str_yes, EV_INDENT_COL, 4
        lda ev_yes
        ldx #EV_YES_PCT_COL
        ldy #4
        jsr ev_draw_pct
        #EV_STRING str_no, EV_NO_LABEL_COL, 4
        lda ev_no
        ldx #EV_NO_PCT_COL
        ldy #4
        jsr ev_draw_pct

        #EV_STRING str_worst, EV_LABEL_COL, 6
        lda ev_top_count
        bne +
        #EV_STRING str_none, EV_INDENT_COL, EV_PROBLEM_ROW
        bra _er_stats
+       lda #0
        sta ev_i
-       ldx ev_i
        lda ev_top,x
        tax
        lda ev_problem_lo,x
        pha
        lda ev_problem_hi,x
        tax
        lda #EV_INDENT_COL
        sta ev_col
        clc
        lda ev_i
        adc #EV_PROBLEM_ROW
        tay
        pla
        jsr ev_draw_string
        ; share of citizens = sev * 101 / 256 (0..100)
        ldx ev_i
        lda ev_top,x
        tax
        lda ev_sev,x
        sta MULTINA
        lda #101
        sta MULTINB
        lda #0
        sta MULTINA+1
        sta MULTINA+2
        sta MULTINA+3
        sta MULTINB+1
        sta MULTINB+2
        sta MULTINB+3
        ldx #EV_PCT_COL
        clc
        lda ev_i
        adc #EV_PROBLEM_ROW
        tay
        lda MULTOUT+1
        jsr ev_draw_pct
        inc ev_i
        lda ev_i
        cmp ev_top_count
        bne -

_er_stats:
        lda #10
        jsr ev_draw_divider

        #EV_STRING str_population, EV_LABEL_COL, 11
        lda population
        sta ev_num
        lda population+1
        sta ev_num+1
        lda population+2
        sta ev_num+2
        lda #0
        sta ev_num+3
        lda #EV_CODE_SPACE
        ldy #11
        jsr ev_draw_value

        #EV_STRING str_migration, EV_LABEL_COL, 12
        ldx #3
-       lda ev_mig,x
        sta ev_num,x
        dex
        bpl -
        lda #EV_CODE_GLYPH + 1      ; +
        ldx ev_mig_neg
        beq +
        lda #EV_CODE_GLYPH + 2      ; -
+       ldy #12
        jsr ev_draw_value

        #EV_STRING str_assessed, EV_LABEL_COL, 13
        ldx #3
-       lda ev_val,x
        sta ev_num,x
        dex
        bpl -
        lda #UI_TEXT_DOLLAR
        ldy #13
        jsr ev_draw_value

        #EV_STRING str_category, EV_LABEL_COL, 14
        ldx ev_class
        lda ev_class_name_lo,x
        pha
        lda ev_class_name_hi,x
        tax
        lda #EV_VALUE_COL+1
        sta ev_col
        ldy #14
        pla
        jsr ev_draw_string

        #EV_STRING str_score, EV_LABEL_COL, 15
        lda ev_score
        sta ev_num
        lda ev_score+1
        sta ev_num+1
        lda #0
        sta ev_num+2
        sta ev_num+3
        lda #EV_CODE_SPACE
        ldy #15
        jsr ev_draw_value
        jsr ev_draw_score_change
        #EV_STRING str_graphs, EV_GRAPHS_COL, EV_GRAPHS_ROW
        rts

; Row 16: change of the overall score since the last year end (score now -
; eval_score_last), with + / -. Skipped while eval_score_last is $FFFF.
ev_draw_score_change:
        lda eval_score_last+1
        cmp #$FF
        beq _edsc_done
        #EV_STRING str_score_change, EV_LABEL_COL, 16
        sec
        lda ev_score
        sbc eval_score_last
        sta ev_num
        lda ev_score+1
        sbc eval_score_last+1
        sta ev_num+1
        lda #EV_CODE_GLYPH + 1      ; +
        bcs +
        sec                         ; negative: negate the 16-bit difference
        lda #0
        sbc ev_num
        sta ev_num
        lda #0
        sbc ev_num+1
        sta ev_num+1
        lda #EV_CODE_GLYPH + 2      ; -
+       pha
        lda #0
        sta ev_num+2
        sta ev_num+3
        pla
        ldy #16
        jmp ev_draw_value
_edsc_done:
        rts

; Draw one code (text id, EV_CODE_SPACE or EV_CODE_GLYPH+n) at popup-relative
; X = col, Y = row.
ev_draw_code:
        pha
        txa
        clc
        adc popup_l
        tax
        tya
        clc
        adc popup_t
        tay
        pla
        cmp #EV_CODE_SPACE
        bne +
        lda #UI_TILE_PANEL
        jmp set_fcm_char
+       cmp #EV_CODE_GLYPH
        bcc +
        cmp #EV_CODE_GLYPH + EVAL_GLYPH_COUNT
        bcs +
        sec
        sbc #EV_CODE_GLYPH
        clc
        adc #<EVAL_GLYPH_BASE
        pha
        lda #>EVAL_GLYPH_BASE
        sta snc_char_hi
        pla
        jmp set_fcm_char16
+       jmp set_fcm_char

        .cerror (<EVAL_GLYPH_BASE) + EVAL_GLYPH_COUNT > 256, "eval glyphs must not cross a 256-char page"

; A:X = length-prefixed string, ev_col = column, Y = row.
ev_draw_string:
        sta PTR2
        stx PTR2+1
        sty ev_row
        ldy #0
        lda (PTR2),y
        sta ev_len
        lda #0
        sta ev_idx
-       lda ev_idx
        cmp ev_len
        bcs +
        tay
        iny
        lda (PTR2),y
        pha
        clc
        lda ev_col
        adc ev_idx
        tax
        ldy ev_row
        pla
        jsr ev_draw_code
        inc ev_idx
        bra -
+       rts

; A = 0..100 -> three right-aligned digits at X = col, Y = row, then '%'.
ev_draw_pct:
        stx ev_col
        sty ev_row
        sta ev_num
        lda #0
        sta ev_num+1
        sta ev_num+2
        sta ev_num+3
        jsr ev_to_digits
        ldx #4                      ; digits 4..6 of 7
        stx ev_idx
        lda #0
        sta ev_seen
-       ldx ev_idx
        jsr ev_digit_code
        pha
        sec
        lda ev_idx
        sbc #4
        clc
        adc ev_col
        tax
        ldy ev_row
        pla
        jsr ev_draw_code
        inc ev_idx
        lda ev_idx
        cmp #7
        bne -
        clc
        lda ev_col
        adc #3
        tax
        ldy ev_row
        lda #EV_CODE_GLYPH + 0      ; %
        jmp ev_draw_code

; ev_num (32-bit, < 10,000,000) -> prefix code A at EV_VALUE_COL, then seven
; right-aligned digits, on row Y.
ev_draw_value:
        sty ev_row
        ldx #EV_VALUE_COL
        jsr ev_draw_code
        jsr ev_to_digits
        lda #0
        sta ev_idx
        sta ev_seen
-       ldx ev_idx
        jsr ev_digit_code
        pha
        clc
        lda ev_idx
        adc #EV_VALUE_COL+1
        tax
        ldy ev_row
        pla
        jsr ev_draw_code
        inc ev_idx
        lda ev_idx
        cmp #7
        bne -
        rts

; X = digit index (0..6) -> A = code; leading zeros blank, the last digit
; always shows.
ev_digit_code:
        lda ev_digits,x
        ora ev_seen
        bne +
        cpx #6
        beq +
        lda #EV_CODE_SPACE
        rts
+       lda #1
        sta ev_seen
        lda ev_digits,x
        clc
        adc #UI_TEXT_0
        rts

; ev_num -> ev_digits[7] (decimal, most significant first). ev_num is consumed.
ev_to_digits:
        ldx #0
_etd_loop:
        lda #0
        sta ev_digits,x
_etd_sub:
        lda ev_num
        cmp ev_pow_lo,x
        lda ev_num+1
        sbc ev_pow_mid,x
        lda ev_num+2
        sbc ev_pow_hi,x
        lda ev_num+3
        sbc #0
        bcc _etd_next
        sec
        lda ev_num
        sbc ev_pow_lo,x
        sta ev_num
        lda ev_num+1
        sbc ev_pow_mid,x
        sta ev_num+1
        lda ev_num+2
        sbc ev_pow_hi,x
        sta ev_num+2
        lda ev_num+3
        sbc #0
        sta ev_num+3
        inc ev_digits,x
        bra _etd_sub
_etd_next:
        inx
        cpx #7
        bne _etd_loop
        rts

ev_pow_lo:  .byte <1000000, <100000, <10000, <1000, <100, <10, <1
ev_pow_mid: .byte >1000000, >100000, >10000, >1000, >100, >10, >1
ev_pow_hi:  .byte `1000000, `100000, `10000, `1000, `100, `10, `1

; A = popup-relative row: a horizontal rule across the panel interior.
ev_draw_divider:
        sta ev_row
        lda #1
        sta ev_col
-       lda #>DISK_LINE_CHAR
        sta snc_char_hi
        clc
        lda popup_l
        adc ev_col
        tax
        clc
        lda popup_t
        adc ev_row
        tay
        lda #<DISK_LINE_CHAR
        jsr set_fcm_char16
        inc ev_col
        lda ev_col
        cmp #EVAL_POPUP_W-1
        bne -
        rts

;---------------------------------------------------------------------------------------
; Strings
;---------------------------------------------------------------------------------------

        .enc "none"
str_title:
        .byte UI_TEXT_C, UI_TEXT_I, UI_TEXT_T, UI_TEXT_Y
        .byte UI_TILE_PANEL
        .byte UI_TEXT_E, UI_TEXT_V, UI_TEXT_A, UI_TEXT_L, UI_TEXT_U, UI_TEXT_A, UI_TEXT_T, UI_TEXT_I, UI_TEXT_O, UI_TEXT_N
STR_TITLE_LEN = * - str_title

        .enc "eval"
str_question:   #EV_TEXT "IS THE MAYOR DOING A GOOD JOB?"
str_yes:        #EV_TEXT "YES:"
str_no:         #EV_TEXT "NO:"
str_worst:      #EV_TEXT "WORST PROBLEMS:"
str_none:       #EV_TEXT "NONE"
str_population: #EV_TEXT "POPULATION:"
str_migration:  #EV_TEXT "NET MIGRATION:"
str_assessed:   #EV_TEXT "ASSESSED VALUE:"
str_category:   #EV_TEXT "CATEGORY:"
str_score:      #EV_TEXT "OVERALL SCORE:"
str_score_change: #EV_TEXT "SINCE LAST YEAR:"
str_graphs:     #EV_TEXT "GRAPHS..."

str_p_crime:    #EV_TEXT "CRIME"
str_p_poll:     #EV_TEXT "POLLUTION"
str_p_housing:  #EV_TEXT "HOUSING COSTS"
str_p_taxes:    #EV_TEXT "TAXES"
str_p_unemp:    #EV_TEXT "UNEMPLOYMENT"
str_p_traffic:  #EV_TEXT "TRAFFIC"
str_p_power:    #EV_TEXT "POWER OUTAGES"

str_c_village:  #EV_TEXT "VILLAGE"
str_c_town:     #EV_TEXT "TOWN"
str_c_city:     #EV_TEXT "CITY"
str_c_capital:  #EV_TEXT "CAPITAL"
str_c_metro:    #EV_TEXT "METROPOLIS"
str_c_mega:     #EV_TEXT "MEGALOPOLIS"
        .enc "none"

ev_problem_lo:  .byte <str_p_crime, <str_p_poll, <str_p_housing, <str_p_taxes, <str_p_unemp, <str_p_traffic, <str_p_power
ev_problem_hi:  .byte >str_p_crime, >str_p_poll, >str_p_housing, >str_p_taxes, >str_p_unemp, >str_p_traffic, >str_p_power

ev_class_name_lo: .byte <str_c_village, <str_c_town, <str_c_city, <str_c_capital, <str_c_metro, <str_c_mega
ev_class_name_hi: .byte >str_c_village, >str_c_town, >str_c_city, >str_c_capital, >str_c_metro, >str_c_mega

EV_CLASS_THRESHOLDS = 5
ev_class_lo:    .byte <2000, <10000, <50000, <100000, <500000
ev_class_mid:   .byte >2000, >10000, >50000, >100000, >500000
ev_class_hi:    .byte `2000, `10000, `50000, `100000, `500000

;---------------------------------------------------------------------------------------
; Scratch
;---------------------------------------------------------------------------------------

ev_tmp:         .byte 0, 0
ev_g:           .byte 0
ev_pix:         .byte 0
ev_sev:         .fill EV_PROBLEMS, 0
ev_picked:      .fill EV_PROBLEMS, 0
ev_top:         .fill EV_SHOWN, 0
ev_top_count:   .byte 0
ev_score:       .word 0
ev_yes:         .byte 0
ev_no:          .byte 0
ev_class:       .byte 0
ev_mig:         .byte 0, 0, 0, 0
ev_mig_neg:     .byte 0
ev_val:         .byte 0, 0, 0, 0
ev_add:         .byte 0, 0, 0, 0
ev_tsum:        .byte 0, 0, 0, 0
ev_roads:       .word 0
ev_pages:       .byte 0
ev_num:         .byte 0, 0, 0, 0
ev_digits:      .fill 7, 0
ev_seen:        .byte 0
ev_i:           .byte 0
ev_idx:         .byte 0
ev_len:         .byte 0
ev_col:         .byte 0
ev_row:         .byte 0

        .cerror * > OVR_WINDOW_ADDR + OVR_WINDOW_SIZE, "eval overlay exceeds OVR_WINDOW_SIZE"
