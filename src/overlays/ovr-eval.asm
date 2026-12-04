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

EVAL_POPUP_W            = 28
EVAL_POPUP_H            = 20
EVAL_POPUP_L            = 6
EVAL_POPUP_T            = 3

; Text columns are popup-local PHYSICAL columns (thin 640-mode text, two per
; logical cell).
EV_LABEL_COL            = 4
EV_INDENT_COL           = 8
EV_VALUE_COL            = 42        ; floating prefix ($ / + / -), 7 digits, commas
EV_VALUE_END            = EV_VALUE_COL + 10
EV_PCT_COL              = EV_VALUE_END - 4  ; 3 digits then %
EV_YES_PCT_COL          = 13
EV_NO_LABEL_COL         = 24
EV_NO_PCT_COL           = 28
EV_PROBLEM_ROW          = 7
EV_PROBLEMS             = 7
EV_SHOWN                = 3
        .cerror EV_VALUE_END > (EVAL_POPUP_W - 1) * 2, "eval values run into the border"

; Thin glyph bytes (text_put: $80 | ROM screen code).
EV_CODE_SPACE           = $A0
EV_CODE_DOLLAR          = $A4
EV_CODE_PCT             = $A5
EV_CODE_PLUS            = $AB
EV_CODE_COMMA           = $AC
EV_CODE_MINUS           = $AD
EV_CODE_0               = $B0

        .include "../shared/thin_enc.asm"
        .enc "thin"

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
EV_GRAPHS_W             = 7         ; logical cells (button at EV_GRAPHS_COL - 1 ..)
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
        cmp #EV_GRAPHS_W
        bcs +
        lda #UI_REQ_GRAPH
        sta ui_request
        bra eval_ok_click
+       rts

; Math;---------------------------------------------------------------------------------------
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

EV_STYLE .macro st
        lda #\st
        sta text_style
.endmacro

ev_render:
        #EV_STYLE ST_PANEL_NAVY
        #EV_STRING str_question, EV_LABEL_COL, 3
        #EV_STYLE ST_PANEL
        #EV_STRING str_yes, EV_INDENT_COL, 4
        #EV_STRING str_no, EV_NO_LABEL_COL, 4
        #EV_STYLE ST_PANEL_GREEN
        lda ev_yes
        ldx #EV_YES_PCT_COL
        ldy #4
        jsr ev_draw_pct
        #EV_STYLE ST_PANEL_RED
        lda ev_no
        ldx #EV_NO_PCT_COL
        ldy #4
        jsr ev_draw_pct

        #EV_STYLE ST_PANEL_NAVY
        #EV_STRING str_worst, EV_LABEL_COL, 6
        #EV_STYLE ST_PANEL
        lda ev_top_count
        bne +
        #EV_STRING str_none, EV_INDENT_COL, EV_PROBLEM_ROW
        bra _er_stats
+       lda #0
        sta ev_i
-       #EV_STYLE ST_PANEL
        ldx ev_i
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
        lda #ST_PANEL_RED           ; the worst one in red, the rest amber
        ldx ev_i
        beq +
        lda #ST_PANEL_AMBER
+       sta text_style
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
        jsr overlay_groove              ; (leaves ST_PANEL)

        #EV_STRING str_population, EV_LABEL_COL, 11
        #EV_STRING str_migration, EV_LABEL_COL, 12
        #EV_STRING str_assessed, EV_LABEL_COL, 13
        #EV_STRING str_category, EV_LABEL_COL, 14
        #EV_STRING str_score, EV_LABEL_COL, 15
        #EV_STYLE ST_PANEL_NAVY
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

        ldx #3
-       lda ev_mig,x
        sta ev_num,x
        dex
        bpl -
        #EV_STYLE ST_PANEL_GREEN
        lda #EV_CODE_PLUS
        ldx ev_mig_neg
        beq +
        ldx #ST_PANEL_RED
        stx text_style
        lda #EV_CODE_MINUS
+       ldy #12
        jsr ev_draw_value

        #EV_STYLE ST_PANEL_NAVY
        ldx #3
-       lda ev_val,x
        sta ev_num,x
        dex
        bpl -
        lda #EV_CODE_DOLLAR
        ldy #13
        jsr ev_draw_value

        ldx ev_class
        lda ev_class_name_lo,x
        pha
        lda ev_class_name_hi,x
        tax
        pla
        sta PTR2                    ; right-align: column = end - length
        stx PTR2+1
        ldy #0
        lda #EV_VALUE_END
        sec
        sbc (PTR2),y
        sta ev_col
        lda PTR2
        ldy #14
        jsr ev_draw_string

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
        lda #<str_graphs                ; the Graphs button
        sta ub_src
        lda #>str_graphs
        sta ub_src+1
        lda #STR_GRAPHS_LEN
        sta ub_len
        lda #INK_WHITE
        sta ub_ink
        lda popup_l
        clc
        adc #EV_GRAPHS_COL - 1
        asl
        tax
        lda popup_t
        clc
        adc #EV_GRAPHS_ROW
        tay
        lda #EV_GRAPHS_W * 2
        jmp ui_bar

; Row 16: change of the overall score since the last year end (score now -
; eval_score_last), with + / -. Skipped while eval_score_last is $FFFF.
ev_draw_score_change:
        lda eval_score_last+1
        cmp #$FF
        beq _edsc_done
        #EV_STYLE ST_PANEL
        #EV_STRING str_score_change, EV_LABEL_COL, 16
        #EV_STYLE ST_PANEL_GREEN
        sec
        lda ev_score
        sbc eval_score_last
        sta ev_num
        lda ev_score+1
        sbc eval_score_last+1
        sta ev_num+1
        lda #EV_CODE_PLUS
        bcs +
        ldx #ST_PANEL_RED
        stx text_style
        sec                         ; negative: negate the 16-bit difference
        lda #0
        sbc ev_num
        sta ev_num
        lda #0
        sbc ev_num+1
        sta ev_num+1
        lda #EV_CODE_MINUS
+       pha
        lda #0
        sta ev_num+2
        sta ev_num+3
        pla
        ldy #16
        jmp ev_draw_value
_edsc_done:
        rts

; Draw one thin glyph byte at popup-local physical column X, row Y.
ev_draw_code:
        pha
        lda popup_l
        asl
        stx ev_tmp
        clc
        adc ev_tmp
        tax
        tya
        clc
        adc popup_t
        tay
        pla
        jmp text_put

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
        lda #EV_CODE_PCT
        jmp ev_draw_code

; ev_num (32-bit, < 10,000,000) -> "+1,234,567" in EV_VALUE_COL..END-1 on
; row Y: seven digits with comma separators, leading zeros blank, and the
; prefix code A ($ / + / - / space) floating just left of the first digit.
ev_draw_value:
        sty ev_row
        sta ev_prefix
        jsr ev_to_digits
        lda #EV_VALUE_COL
        sta ev_x
        lda #EV_CODE_SPACE
        jsr _edv_put
        lda #0
        sta ev_idx
        sta ev_seen
_edv_loop:
        ldx ev_idx
        cpx #1
        beq _edv_sep
        cpx #4
        bne _edv_dig
_edv_sep:
        lda #EV_CODE_SPACE
        ldy ev_seen
        beq +
        lda #EV_CODE_COMMA
+       jsr _edv_put
_edv_dig:
        ldy ev_seen
        ldx ev_idx
        jsr ev_digit_code
        cpy #0                      ; first digit shown: prefix goes left of it
        bne +
        ldy ev_seen
        beq +
        pha
        dec ev_x
        lda ev_prefix
        jsr _edv_put
        pla
+       jsr _edv_put
        inc ev_idx
        lda ev_idx
        cmp #7
        bne _edv_loop
        rts
_edv_put:
        ldx ev_x
        ldy ev_row
        jsr ev_draw_code
        inc ev_x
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
        ora #EV_CODE_0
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

;---------------------------------------------------------------------------------------
; Strings
;---------------------------------------------------------------------------------------

str_title:      .text "City Evaluation"
STR_TITLE_LEN = * - str_title

str_question:   #EV_TEXT "Is the mayor doing a good job?"
str_yes:        #EV_TEXT "Yes:"
str_no:         #EV_TEXT "No:"
str_worst:      #EV_TEXT "Worst problems:"
str_none:       #EV_TEXT "None"
str_population: #EV_TEXT "Population"
str_migration:  #EV_TEXT "Net migration"
str_assessed:   #EV_TEXT "Assessed value"
str_category:   #EV_TEXT "Category"
str_score:      #EV_TEXT "Overall score"
str_score_change: #EV_TEXT "Since last year"
str_graphs:     .text "Graphs"
STR_GRAPHS_LEN = * - str_graphs

str_p_crime:    #EV_TEXT "Crime"
str_p_poll:     #EV_TEXT "Pollution"
str_p_housing:  #EV_TEXT "Housing costs"
str_p_taxes:    #EV_TEXT "Taxes"
str_p_unemp:    #EV_TEXT "Unemployment"
str_p_traffic:  #EV_TEXT "Traffic"
str_p_power:    #EV_TEXT "Power outages"

str_c_village:  #EV_TEXT "Village"
str_c_town:     #EV_TEXT "Town"
str_c_city:     #EV_TEXT "City"
str_c_capital:  #EV_TEXT "Capital"
str_c_metro:    #EV_TEXT "Metropolis"
str_c_mega:     #EV_TEXT "Megalopolis"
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
ev_x:           .byte 0
ev_prefix:      .byte 0
ev_i:           .byte 0
ev_idx:         .byte 0
ev_len:         .byte 0
ev_col:         .byte 0
ev_row:         .byte 0

        .cerror * > OVR_WINDOW_ADDR + OVR_WINDOW_SIZE, "eval overlay exceeds OVR_WINDOW_SIZE"
