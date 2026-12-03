;=======================================================================================
; Sim messages: one-line news bar on status row 2, right of the top buttons.
;
; Once a month news_monthly (clock.asm, after the growth/finance passes) lists
; every message whose condition holds -- power, roads, R/C/I demand, taxes,
; crime, pollution, funds -- and shows the next one in rotation, so a city
; with several problems cycles through them month by month. With nothing to
; report it says so. Strings use the chrome font (UI_TEXT_*) through the
; "news" text encoding below; a space draws the status-row background tile.
;
; Kept deliberately cheap: the condition inputs are counters / averages the
; monthly passes already produce (population.asm counts unpowered and
; road-less zones, landvalue.asm averages crime and pollution, demand.asm owns
; the valves). A "Goto" jump to the event location is a follow-up (TODO.md).
;=======================================================================================

NEWS_ROW                = 2
NEWS_COL                = TOP_BTN_COUNT * TOP_BTN_W + 1     ; one cell right of the last top button
NEWS_WIDTH              = VIEW_COLS - NEWS_COL - 1          ; 28 cells
NEWS_SPACE              = $FF       ; encoded space (drawn as UI_TILE_STATUS_LIGHT)
NEWS_DEMAND_SHOW        = 24        ; valve at/above which "build more X" is reported
NEWS_TAX_HIGH           = 10        ; R, C or I tax rate at/above which taxes are a problem
NEWS_CRIME_HIGH         = 100       ; average crime at homes
NEWS_POLL_HIGH          = 90        ; average pollution at homes
NEWS_FUNDS_LOW          = 2000
NEWS_MAX_CANDIDATES     = 22
NEWS_SRC                = $E8       ; 16-bit string pointer (free BASIC zero page, see landvalue.asm)

        .enc "news"
        .cdef "AZ", UI_TEXT_A
        .cdef "09", UI_TEXT_0
        .cdef "  ", NEWS_SPACE
        .cdef ",,", UI_TEXT_COMMA
        .cdef "..", UI_TEXT_DOT
        .cdef "$$", UI_TEXT_DOLLAR
        .cdef "::", UI_TEXT_COLON

NEWS_TEXT .macro text
        .text \text
        .byte 0
        .cerror len(\text) > NEWS_WIDTH, "news message longer than the news bar"
.endmacro

        .section lowram             ; message text + tables live in low RAM
news_text_welcome:      #NEWS_TEXT "WELCOME, MAYOR. ZONE LAND"
news_text_power:        #NEWS_TEXT "SOME ZONES HAVE NO POWER"
news_text_road:         #NEWS_TEXT "ZONES NEED ROAD ACCESS"
news_text_res:          #NEWS_TEXT "CITIZENS WANT MORE HOUSING"
news_text_com:          #NEWS_TEXT "SHOPS WANTED: ZONE STORES"
news_text_ind:          #NEWS_TEXT "JOBS WANTED: ZONE INDUSTRY"
news_text_tax:          #NEWS_TEXT "TAXES ARE TOO HIGH"
news_text_crime:        #NEWS_TEXT "CRIME IS UP. ADD POLICE"
news_text_poll:         #NEWS_TEXT "POLLUTION IS HURTING HOMES"
news_text_funds:        #NEWS_TEXT "CITY FUNDS ARE RUNNING LOW"
news_text_ok:           #NEWS_TEXT "CITY IS RUNNING SMOOTHLY"
news_text_stadium:      #NEWS_TEXT "CITIZENS DEMAND A STADIUM"
news_text_seaport:      #NEWS_TEXT "INDUSTRY NEEDS A SEAPORT"
news_text_airport:      #NEWS_TEXT "COMMERCE NEEDS AN AIRPORT"
news_text_fire:         #NEWS_TEXT "FIRE: CLICK HERE TO SEE IT"
news_text_flood:        #NEWS_TEXT "FLOODING: CLICK TO SEE IT"
news_text_tornado:      #NEWS_TEXT "TORNADO: CLICK TO SEE IT"
news_text_monster:      #NEWS_TEXT "MONSTER: CLICK TO SEE IT"
news_text_quake:        #NEWS_TEXT "EARTHQUAKE: CLICK TO SEE"
news_text_wear:         #NEWS_TEXT "ROADS CRUMBLE: FUND THEM"
news_text_riot:         #NEWS_TEXT "RIOTS: CLICK TO SEE THEM"
news_text_meltdown:     #NEWS_TEXT "MELTDOWN: CLICK TO SEE IT"
news_text_plant:        #NEWS_TEXT "A WORN OUT PLANT SHUT DOWN"
        .enc "none"

NEWS_WELCOME            = 0
NEWS_POWER              = 1
NEWS_ROAD               = 2
NEWS_RES                = 3
NEWS_COM                = 4
NEWS_IND                = 5
NEWS_TAX                = 6
NEWS_CRIME              = 7
NEWS_POLL               = 8
NEWS_FUNDS              = 9
NEWS_OK                 = 10
NEWS_STADIUM            = 11        ; NEWS_STADIUM + SPECIAL_* (demand.asm)
NEWS_SEAPORT            = 12
NEWS_AIRPORT            = 13
NEWS_FIRE               = 14        ; NEWS_FIRE + bit n of disaster_active
NEWS_FLOOD              = 15
NEWS_TORNADO            = 16
NEWS_MONSTER            = 17
NEWS_QUAKE              = 18        ; one-shot disasters (ovr-sim shows them at once)
NEWS_WEAR               = 19        ; road funding below 100%
NEWS_RIOT               = 20
NEWS_MELTDOWN           = 21
NEWS_PLANT              = 22        ; ovr-sim2: a plant reached the end of its life
NEWS_ACTIVE_BITS        = 4         ; disaster_active bits reported monthly

news_text_lo:
        .byte <news_text_welcome, <news_text_power, <news_text_road, <news_text_res
        .byte <news_text_com, <news_text_ind, <news_text_tax, <news_text_crime
        .byte <news_text_poll, <news_text_funds, <news_text_ok
        .byte <news_text_stadium, <news_text_seaport, <news_text_airport
        .byte <news_text_fire, <news_text_flood, <news_text_tornado, <news_text_monster, <news_text_quake, <news_text_wear
        .byte <news_text_riot, <news_text_meltdown, <news_text_plant
news_text_hi:
        .byte >news_text_welcome, >news_text_power, >news_text_road, >news_text_res
        .byte >news_text_com, >news_text_ind, >news_text_tax, >news_text_crime
        .byte >news_text_poll, >news_text_funds, >news_text_ok
        .byte >news_text_stadium, >news_text_seaport, >news_text_airport
        .byte >news_text_fire, >news_text_flood, >news_text_tornado, >news_text_monster, >news_text_quake, >news_text_wear
        .byte >news_text_riot, >news_text_meltdown, >news_text_plant
        .send

;---------------------------------------------------------------------------------------
; Public API
;---------------------------------------------------------------------------------------

news_init:
        lda #NEWS_WELCOME
        sta news_msg
        lda #0
        sta news_rot
        sta news_unpowered
        sta news_noroad
        lda #1
        sta news_dirty
        rts

; Monthly: pick this month's message.
news_monthly:
        ldx #0
        ; no zones at all yet -> welcome only
        lda zone_org_count
        ora commercial_count
        ora industrial_count
        bne +
        lda #NEWS_WELCOME
        jmp _nm_set
+       lda news_unpowered
        beq +
        lda #NEWS_POWER
        jsr _nm_add
+       lda news_noroad
        beq +
        lda #NEWS_ROAD
        jsr _nm_add
+       lda demand_res
        bmi +
        cmp #NEWS_DEMAND_SHOW
        bcc +
        lda #NEWS_RES
        jsr _nm_add
+       lda demand_com
        bmi +
        cmp #NEWS_DEMAND_SHOW
        bcc +
        lda #NEWS_COM
        jsr _nm_add
+       lda demand_ind
        bmi +
        cmp #NEWS_DEMAND_SHOW
        bcc +
        lda #NEWS_IND
        jsr _nm_add
+       lda finance_res_tax_rate
        cmp #NEWS_TAX_HIGH
        bcs _nm_tax
        lda finance_com_tax_rate
        cmp #NEWS_TAX_HIGH
        bcs _nm_tax
        lda finance_ind_tax_rate
        cmp #NEWS_TAX_HIGH
        bcc _nm_tax_ok
_nm_tax:
        lda #NEWS_TAX
        jsr _nm_add
_nm_tax_ok:
        ; Active disasters (bit n of disaster_active -> NEWS_FIRE + n).
        ldy #0
        lda disaster_active
-       lsr
        pha
        bcc +
        tya
        clc
        adc #NEWS_FIRE
        jsr _nm_add                 ; preserves Y
+       pla
        iny
        cpy #NEWS_ACTIVE_BITS
        bne -
        lda finance_fund_road
        cmp #FINANCE_FUND_FULL
        bcs +
        lda #NEWS_WEAR
        jsr _nm_add
+       ; A wanted-but-missing stadium / seaport / airport (demand.asm caps).
        ldy #SPECIAL_AIRPORT
-       lda demand_need,y
        beq +
        tya
        clc
        adc #NEWS_STADIUM
        jsr _nm_add                 ; preserves Y
+       dey
        bpl -
        lda lv_avg_crime
        cmp #NEWS_CRIME_HIGH
        bcc +
        lda #NEWS_CRIME
        jsr _nm_add
+       lda lv_avg_poll
        cmp #NEWS_POLL_HIGH
        bcc +
        lda #NEWS_POLL
        jsr _nm_add
+       ; funds (signed 32-bit) < NEWS_FUNDS_LOW ?
        lda funds+3
        bmi _nm_funds
        ora funds+2
        bne _nm_funds_ok
        lda funds
        cmp #<NEWS_FUNDS_LOW
        lda funds+1
        sbc #>NEWS_FUNDS_LOW
        bcs _nm_funds_ok
_nm_funds:
        lda #NEWS_FUNDS
        jsr _nm_add
_nm_funds_ok:
        cpx #0
        bne +
        lda #NEWS_OK
        bra _nm_set
+       ; rotate through the candidates
        stx news_count
        inc news_rot
        lda news_rot
-       cmp news_count
        bcc +
        sec
        sbc news_count
        bra -
+       sta news_rot
        tax
        lda news_cand,x
_nm_set:
        cmp news_msg
        beq +
        sta news_msg
        lda #1
        sta news_dirty
+       lda news_unpowered
        sta news_last_unpowered     ; kept for the evaluation window
        lda #0
        sta news_unpowered
        sta news_noroad
        rts
_nm_add:
        cpx #NEWS_MAX_CANDIDATES
        bcs +
        sta news_cand,x
        inx
+       rts

; Per frame: redraw if the message changed.
news_update:
        lda news_dirty
        beq +
        lda #0
        sta news_dirty
        jmp news_render
+       rts

; Draw the current message, padded with the status-row tile.
news_render:
        ldx news_msg
        lda news_text_lo,x
        sta NEWS_SRC
        lda news_text_hi,x
        sta NEWS_SRC+1
        lda #0
        sta news_i
        sta news_end
_nr_loop:
        lda news_end
        bne _nr_blank
        ldy news_i
        lda (NEWS_SRC),y
        bne +
        lda #1
        sta news_end
        bra _nr_blank
+       cmp #NEWS_SPACE
        bne _nr_draw
_nr_blank:
        lda #UI_TILE_STATUS_LIGHT
_nr_draw:
        pha
        lda news_i
        clc
        adc #NEWS_COL
        tax
        ldy #NEWS_ROW
        pla
        jsr set_fcm_char
        inc news_i
        lda news_i
        cmp #NEWS_WIDTH
        bne _nr_loop
        rts

;---------------------------------------------------------------------------------------
; State
;---------------------------------------------------------------------------------------
news_msg:       .byte NEWS_WELCOME
news_rot:       .byte 0
news_count:     .byte 0
news_dirty:     .byte 1
news_unpowered: .byte 0     ; zones that failed the power gate this month (population.asm)
news_noroad:    .byte 0     ; zones that failed the road gate this month
news_last_unpowered: .byte 0 ; last month's news_unpowered (ovr-eval.asm)
news_i:         .byte 0
news_end:       .byte 0
news_cand:      .fill NEWS_MAX_CANDIDATES, 0
