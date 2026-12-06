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
NEWS_X                  = NEWS_COL * 2                      ; thin text: physical columns
NEWS_W                  = NEWS_WIDTH * 2
NEWS_DEMAND_SHOW        = 24        ; valve at/above which "build more X" is reported
NEWS_TAX_HIGH           = 10        ; R, C or I tax rate at/above which taxes are a problem
NEWS_CRIME_HIGH         = 100       ; average crime at homes
NEWS_POLL_HIGH          = 90        ; average pollution at homes
NEWS_FUNDS_LOW          = 2000
NEWS_MAX_CANDIDATES     = 22
NEWS_SRC                = $E8       ; 16-bit string pointer (free BASIC zero page, see landvalue.asm)

        .enc "thin"

NEWS_TEXT .macro text
        .text \text
        .byte 0
        .cerror len(\text) > NEWS_WIDTH, "news message longer than the news bar"
.endmacro

        .section lowram             ; message text + tables live in low RAM
news_text_welcome:      #NEWS_TEXT "Welcome, Mayor. Zone land"
news_text_power:        #NEWS_TEXT "Some zones have no power"
news_text_road:         #NEWS_TEXT "Zones need road access"
news_text_res:          #NEWS_TEXT "Citizens want more housing"
news_text_com:          #NEWS_TEXT "Shops wanted: zone stores"
news_text_ind:          #NEWS_TEXT "Jobs wanted: zone industry"
news_text_tax:          #NEWS_TEXT "Taxes are too high"
news_text_crime:        #NEWS_TEXT "Crime is up. Add police"
news_text_poll:         #NEWS_TEXT "Pollution is hurting homes"
news_text_funds:        #NEWS_TEXT "City funds are running low"
news_text_ok:           #NEWS_TEXT "City is running smoothly"
news_text_stadium:      #NEWS_TEXT "Citizens demand a stadium"
news_text_seaport:      #NEWS_TEXT "Industry needs a seaport"
news_text_airport:      #NEWS_TEXT "Commerce needs an airport"
news_text_fire:         #NEWS_TEXT "Fire: click here to see it"
news_text_flood:        #NEWS_TEXT "Flooding: click to see it"
news_text_tornado:      #NEWS_TEXT "Tornado: click to see it"
news_text_monster:      #NEWS_TEXT "Monster: click to see it"
news_text_quake:        #NEWS_TEXT "Earthquake: click to see"
news_text_wear:         #NEWS_TEXT "Roads crumble: fund them"
news_text_riot:         #NEWS_TEXT "Riots: click to see them"
news_text_meltdown:     #NEWS_TEXT "Meltdown: click to see it"
news_text_plant:        #NEWS_TEXT "A worn out plant shut down"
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

; Draw the current message in thin text, padded with blanks.
news_render:
        ldx news_msg
        lda news_ink,x              ; ink by kind of message
        sta text_style
        lda news_text_lo,x
        sta _nr_get+1
        lda news_text_hi,x
        sta _nr_get+2
        cpx #NEWS_WELCOME           ; welcome + a mayor's name: "Hello, Mayor
        bne +                       ; <name>!"
        lda mayor_name_len
        beq +
        jsr news_build_welcome
        lda #<news_welcome_buf
        sta _nr_get+1
        lda #>news_welcome_buf
        sta _nr_get+2
+       ldx #NEWS_X
        ldy #0
_nr_get:
        lda $FFFF,y
        beq +                       ; past the end: stay on the 0, draw blanks
        iny
        bra ++
+       lda #$A0
+       phy
        ldy #NEWS_ROW
        jsr text_put
        ply
        inx
        cpx #NEWS_X + NEWS_W
        bne _nr_get
        lda #ST_PANEL
        sta text_style
        rts

; Ink per message: green = all well, navy = advice, amber = a problem, red =
; a disaster in progress.
news_ink:
        .byte ST_PANEL_GREEN                                        ; welcome
        .byte ST_PANEL_AMBER, ST_PANEL_AMBER                        ; power, road
        .byte ST_PANEL_NAVY, ST_PANEL_NAVY, ST_PANEL_NAVY           ; R, C, I demand
        .byte ST_PANEL_AMBER, ST_PANEL_AMBER, ST_PANEL_AMBER        ; tax, crime, pollution
        .byte ST_PANEL_RED                                          ; funds low
        .byte ST_PANEL_GREEN                                        ; ok
        .byte ST_PANEL_NAVY, ST_PANEL_NAVY, ST_PANEL_NAVY           ; stadium, seaport, airport
        .byte ST_PANEL_RED, ST_PANEL_RED, ST_PANEL_RED, ST_PANEL_RED ; fire, flood, tornado, monster
        .byte ST_PANEL_RED, ST_PANEL_AMBER, ST_PANEL_RED, ST_PANEL_RED ; quake, road wear, riot, meltdown
        .byte ST_PANEL_AMBER                                        ; plant shut down
        .cerror * - news_ink != NEWS_PLANT + 1, "news_ink does not match the NEWS_* list"

;---------------------------------------------------------------------------------------
; State
;---------------------------------------------------------------------------------------
; news_welcome_buf = "Hello, Mayor " + mayor_name + "!", 0-terminated.
news_build_welcome:
        ldx #0
-       lda news_str_hello,x
        sta news_welcome_buf,x
        inx
        cpx #NEWS_HELLO_LEN
        bne -
        ldy #0
-       cpy mayor_name_len
        beq +
        lda mayor_name,y
        sta news_welcome_buf,x
        inx
        iny
        bra -
+       lda #$A1                    ; thin "!"
        sta news_welcome_buf,x
        lda #0
        sta news_welcome_buf+1,x
        rts
        .enc "thin"
news_str_hello: .text "Hello, Mayor "
NEWS_HELLO_LEN = * - news_str_hello
        .enc "none"
news_welcome_buf: .fill NEWS_WIDTH + 1
        .cerror NEWS_HELLO_LEN + MAYOR_NAME_MAX + 1 > NEWS_WIDTH, "mayor name too long for the news bar"

;---------------------------------------------------------------------------------------
; save_block: resident state saved with a city as one run of bytes (ovr-disk
; odv_trailer2_io, save format 3), in file order. Keep it contiguous.
;---------------------------------------------------------------------------------------
MAYOR_NAME_MAX  = 12
CITY_NAME_MAX   = 12
save_block:
eval_pop_year:   .byte 0, 0, 0      ; population at the last year end (evaluation.asm)
eval_score_last: .word $FFFF        ; score at the last year end; $FFFF = none yet
disaster_active: .byte 0            ; DIS_ACTIVE_* bits (disaster.asm)
disaster_pending: .byte DISASTER_NONE
mayor_name_len: .byte 0             ; the mayor's name, thin text (ovr-newcity)
mayor_name:     .fill MAYOR_NAME_MAX
city_name_len:  .byte 0             ; the city's name, ASCII upper case like a
city_name:      .fill CITY_NAME_MAX ; filename (the top bar shows it, render.asm)
SAVE_BLOCK_LEN = * - save_block
news_msg:       .byte NEWS_WELCOME
news_rot:       .byte 0
news_count:     .byte 0
news_dirty:     .byte 1
news_unpowered: .byte 0     ; zones that failed the power gate this month (population.asm)
news_noroad:    .byte 0     ; zones that failed the road gate this month
news_last_unpowered: .byte 0 ; last month's news_unpowered (ovr-eval.asm)
news_cand:      .fill NEWS_MAX_CANDIDATES, 0
