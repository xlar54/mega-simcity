;=======================================================================================
; Inspect overlay (PRG, compiles to $A000 -- shared CPU window with the other
; modal overlays).
;
; Loaded from disk at boot into Attic ($87.0000) by boot_load_ovr_inspect; on
; INSPECT click the main game DMAs this overlay from Attic to $A000 and enters
; via jsr ovr_inspect_main with MAP_PTR already pointing at the inspected
; cell (city.asm sets that up before invoke). The overlay reads the cell
; value, looks up its short uppercase label, sets the default popup geometry
; (16x8 centred), and opens the popup. Control returns immediately -- the
; main game's mouse_dispatch / overlay_handle_click take over once the popup
; is up. The popup closes on the next OK click via the resident overlay_*
; helpers in popup.asm.
;
; This used to be three pieces of resident code (popup.asm's caller in
; city.asm + the str_* tables + tile_name_for_cell). Moving the lookup table
; and the orchestration into a disk-loaded overlay frees ~500 bytes of
; resident memory; the cell range dispatch matches cell_to_char's intervals
; so adding a new tile category is one new `cmp / bcc / label` line.
;=======================================================================================

        .cpu "45gs02"

        ; Main game labels: every global symbol from mega-simcity, including
        ; the resident popup helpers (overlay_open, overlay_set_default_
        ; geometry), screen-write helper (set_fcm_char), and every UI_TEXT_*
        ; glyph id + cell-range constant referenced below.
        .include "../../target/mega-simcity.lbl"

        * = OVR_WINDOW_ADDR

;---------------------------------------------------------------------------------------
; ovr_inspect_main
; Entry point. Caller (city.asm _cps_inspect) has set city_ptr_x/y and called
; city_cell_ptr so MAP_PTR points at the inspected cell. We read the cell,
; look up its label, configure the default-sized popup, open it, and rts.
;---------------------------------------------------------------------------------------
ovr_inspect_main:
        ldz #0
        lda [MAP_PTR],z                  ; A = cell value
        sta inspect_cell_value           ; saved for the post-open age check
        jsr tile_name_for_cell            ; X = ptr lo, Y = ptr hi, A = length
        ; Stash so we can re-load A:X:Y in overlay_open's calling convention
        ; (A = ptr lo, X = ptr hi, Y = length).
        sta inspect_title_len_tmp
        stx inspect_title_lo_tmp
        sty inspect_title_hi_tmp
        ; Gather the readings before the popup goes up (overlay_open does not
        ; touch city_ptr_x/y, but we read everything here while the cell
        ; pointer state is fresh).
        jsr ins_gather
        lda #INS_W
        sta popup_w
        lda #INS_H
        sta popup_h
        lda #INS_L
        sta popup_l
        lda #INS_T
        sta popup_t
        lda #0
        sta popup_body_click_hook
        sta popup_body_click_hook+1
        sta popup_ok_click_hook
        sta popup_ok_click_hook+1
        lda inspect_title_lo_tmp
        ldx inspect_title_hi_tmp
        ldy inspect_title_len_tmp
        jsr overlay_open
        jsr ins_draw_rows

        ; Coal / nuclear plants get an extra body line: "NN YEARS LEFT". The
        ; lookup needs city_ptr_x/y to identify which plant the inspected
        ; cell belongs to; those survived overlay_open (it only touches
        ; screen RAM and popup_*, not the map pointer state).
        lda inspect_cell_value
        cmp #COALPP_CELL_FIRST          ; coal 71..72, nuclear 73..74
        bcc _oim_done
        cmp #NUCLEARPP_CELL_LAST+1
        bcs _oim_done
        jsr find_plant_for_inspected_cell
        bcc _oim_done                     ; not registered (shouldn't happen, defensive)
        jsr draw_years_left
_oim_done:
        rts

;---------------------------------------------------------------------------------------
; Readings: land value, crime, pollution (4x4-block layers, 0..255), power
; (Attic powered array), traffic (Attic traffic array, 0..TRAFFIC_LEVEL_MAX).
; Each row: label, a level word, and the raw number.
;---------------------------------------------------------------------------------------
INS_W                   = 18
INS_H                   = 13
INS_L                   = (VIEW_COLS - INS_W) / 2
INS_T                   = 4
INS_ROW0                = 3         ; popup-local row of VALUE
; Columns are popup-local PHYSICAL columns (thin text, two per logical cell).
INS_LABEL_COL           = 4
INS_WORD_COL            = 16
INS_NUM_COL             = 27
TH_SPACE                = $A0
TH_0                    = $B0
        .cerror INS_NUM_COL + 3 > (INS_W - 1) * 2, "inspect numbers run into the border"
INS_ROWS                = 5

ins_gather:
        ; layers: padded block = (cell / 4) + 1
        lda city_ptr_x
        lsr
        lsr
        inc a
        sta ins_bx
        ldy #0
-       sty ins_i
        lda city_ptr_y
        lsr
        lsr
        inc a
        ldx ins_layer,y
        ldy #LYR_SLOT0
        jsr lyr_row_ptr
        lda ins_bx
        taz
        lda [LYR_P0],z
        ldy ins_i
        sta ins_val,y
        iny
        cpy #3
        bne -
        ; power
        jsr city_cell_ptr
        jsr power_ptr_into_map
        ldz #0
        lda [MAP_PTR],z
        beq +
        lda #1
+       sta ins_val+3
        ; traffic
        jsr city_cell_ptr
        jsr traffic_ptr_into_map
        ldz #0
        lda [MAP_PTR],z
        cmp #TRAFFIC_LEVEL_MAX + 1
        bcc +
        lda #TRAFFIC_LEVEL_MAX
+       sta ins_val+4
        jmp city_cell_ptr               ; leave MAP_PTR on the map cell again

ins_draw_rows:
        ldx #0
_idr_row:
        stx ins_i
        txa
        clc
        adc #INS_ROW0
        adc popup_t
        sta ins_row
        ; label (navy), level word (black), number (grey)
        lda #ST_PANEL_NAVY
        sta text_style
        lda ins_lab_lo,x
        ldy ins_lab_hi,x
        ldx #INS_LABEL_COL
        jsr ins_str
        lda #ST_PANEL
        sta text_style
        ldx ins_i
        lda ins_val,x
        cpx #3
        bcs _idr_direct                 ; power / traffic: value is the index
        ldy #0                          ; layers: 0..15, 16..79, 80..159, 160+
        cmp #16
        bcc +
        iny
        cmp #80
        bcc +
        iny
        cmp #160
        bcc +
        iny
+       tya
_idr_direct:
        clc
        adc ins_word_base,x
        tay
        lda ins_word_lo,y
        pha
        lda ins_word_hi,y
        tay
        pla
        ldx #INS_WORD_COL
        jsr ins_str
        ; number for the layers
        ldx ins_i
        cpx #3
        bcs _idr_next
        lda #ST_PANEL_GREY
        sta text_style
        lda ins_val,x
        jsr ins_num
_idr_next:
        ldx ins_i
        inx
        cpx #INS_ROWS
        bne _idr_row
        lda #ST_PANEL
        sta text_style
        rts

; Draw 0-terminated thin string A/Y at popup-local physical column X, row
; ins_row (absolute).
ins_str:
        sta PTR2
        sty PTR2+1
        lda popup_l
        asl
        stx ins_col
        clc
        adc ins_col
        tax
        ldy #0
-       lda (PTR2),y
        beq +
        phy
        ldy ins_row
        jsr text_put
        inx
        ply
        iny
        bra -
+       rts

; A = 0..255 -> 3 digits at INS_NUM_COL (leading blanks).
ins_num:
        ldx #0
-       cmp #100
        bcc +
        sbc #100
        inx
        bra -
+       stx ins_d
        ldx #0
-       cmp #10
        bcc +
        sbc #10
        inx
        bra -
+       ora #TH_0
        sta ins_digits+2
        txa
        ora ins_d
        beq +
        txa
        ora #TH_0
+       bne +
        lda #TH_SPACE
+       sta ins_digits+1
        lda ins_d
        beq +
        ora #TH_0
        bra ++
+       lda #TH_SPACE
+       sta ins_digits
        lda #<ins_digits
        ldy #>ins_digits
        ldx #INS_NUM_COL
        jmp ins_str

        .include "../shared/thin_enc.asm"
        .enc "thin"

ins_layer:      .byte LYR_LV, LYR_CRIME, LYR_POLL
il_value:       .text "Land value", 0
il_crime:       .text "Crime", 0
il_poll:        .text "Pollution", 0
il_power:       .text "Power", 0
il_traffic:     .text "Traffic", 0
ins_lab_lo:     .byte <il_value, <il_crime, <il_poll, <il_power, <il_traffic
ins_lab_hi:     .byte >il_value, >il_crime, >il_poll, >il_power, >il_traffic
iw_low:         .text "Low", 0
iw_mid:         .text "Mid", 0
iw_high:        .text "High", 0
iw_top:         .text "Top", 0
iw_none:        .text "None", 0
iw_no:          .text "No", 0
iw_yes:         .text "Yes", 0
iw_light:       .text "Light", 0
iw_heavy:       .text "Heavy", 0
iw_jam:         .text "Jam", 0
; word lists: value 0-3, crime 4-7, pollution 8-11, power 12-13, traffic 14-18
ins_word_base:  .byte 0, 4, 8, 12, 14
ins_word_lo:    .byte <iw_low, <iw_mid, <iw_high, <iw_top
                .byte <iw_none, <iw_low, <iw_mid, <iw_high
                .byte <iw_none, <iw_low, <iw_mid, <iw_high
                .byte <iw_no, <iw_yes
                .byte <iw_none, <iw_light, <iw_mid, <iw_heavy, <iw_jam
ins_word_hi:    .byte >iw_low, >iw_mid, >iw_high, >iw_top
                .byte >iw_none, >iw_low, >iw_mid, >iw_high
                .byte >iw_none, >iw_low, >iw_mid, >iw_high
                .byte >iw_no, >iw_yes
                .byte >iw_none, >iw_light, >iw_mid, >iw_heavy, >iw_jam
        .cerror TRAFFIC_LEVEL_MAX != 4, "traffic words assume 5 levels"
ins_digits:     .byte 0, 0, 0, 0
        .enc "none"

ins_bx:         .byte 0
ins_i:          .byte 0
ins_row:        .byte 0
ins_col:        .byte 0
ins_d:          .byte 0
ins_val:        .fill INS_ROWS, 0

;---------------------------------------------------------------------------------------
; find_plant_for_inspected_cell
;   In : city_ptr_x, city_ptr_y = inspected cell coords (from city.asm
;        _cps_inspect; unchanged across overlay_open).
;   Out: carry SET and X = plant_origin index if (city_ptr_x, city_ptr_y) is
;        inside any registered plant's footprint. Carry CLEAR if not.
;   Walks plant_origin_x/y arrays (main.prg state, reached via .lbl-imported
;   labels) and uses struct_cols/struct_rows to know the footprint dimensions
;   for whichever plant variant (coal vs nuclear) sits there.
;---------------------------------------------------------------------------------------
find_plant_for_inspected_cell:
        ldx #0
_fp_loop:
        cpx plant_origin_count
        bcs _fp_no
        ; |dx| = city_ptr_x - origin_x ; reject if < 0 or >= cols
        lda city_ptr_x
        sec
        sbc plant_origin_x,x
        bcc _fp_next
        ldy plant_origin_struct,x
        cmp struct_cols,y
        bcs _fp_next
        ; |dy| same shape against rows
        lda city_ptr_y
        sec
        sbc plant_origin_y,x
        bcc _fp_next
        cmp struct_rows,y
        bcs _fp_next
        sec
        rts
_fp_next:
        inx
        bra _fp_loop
_fp_no:
        clc
        rts

;---------------------------------------------------------------------------------------
; draw_years_left
;   In:  X = plant index (plant_origin_years_left,x = age in years remaining).
;   Patches the 2 leading digits in str_years_full at runtime, then stamps the
;   whole 13-char buffer onto the popup body at (popup_l+1, popup_t+3).
;   Display clamps at 99 since the buffer has 2 digit positions.
;---------------------------------------------------------------------------------------
INSPECT_YEARS_COL_LOCAL = INS_LABEL_COL
INSPECT_YEARS_ROW_LOCAL = INS_ROW0 + INS_ROWS + 1   ; under the readings

draw_years_left:
        lda plant_origin_years_left,x
        ; Hundreds digit (0 or 1 -- lifespan caps at 100). Suppress the
        ; leading zero by patching the slot with UI_TILE_PANEL (visual
        ; space) when hundreds == 0.
        ldy #0
        cmp #100
        bcc _dyl_no_hundreds
        sbc #100
        iny
_dyl_no_hundreds:
        sty dyl_tmp
        ; Tens digit (always 0..9 now; might be 0 if hundreds suppressed
        ; AND value < 10, e.g. "  5 YEARS LEFT").
        ldy #0
_dyl_tens:
        cmp #10
        bcc _dyl_have_tens
        sec
        sbc #10
        iny
        bra _dyl_tens
_dyl_have_tens:
        ; A = units, Y = tens, dyl_tmp = hundreds.
        ; Units always rendered (so "0 years left" stays readable).
        ora #TH_0
        sta str_years_full+2
        ; Tens: blank if hundreds also blank AND tens == 0.
        cpy #0
        bne _dyl_tens_digit
        lda dyl_tmp
        bne _dyl_tens_digit               ; hundreds present -> show tens '0'
        lda #TH_SPACE
        sta str_years_full+1
        bra _dyl_hundreds
_dyl_tens_digit:
        tya
        ora #TH_0
        sta str_years_full+1
_dyl_hundreds:
        ; Hundreds: blank if 0, else '1'.
        lda dyl_tmp
        bne _dyl_h_digit
        lda #TH_SPACE
        sta str_years_full
        bra _dyl_after_digits
_dyl_h_digit:
        ora #TH_0
        sta str_years_full
_dyl_after_digits:

        clc
        lda popup_t
        adc #INSPECT_YEARS_ROW_LOCAL
        sta ins_row
        lda #<str_years_full
        ldy #>str_years_full
        ldx #INSPECT_YEARS_COL_LOCAL
        jmp ins_str

        .enc "thin"
str_years_full: .text "000 years left", 0     ; bytes 0..2 patched: H, T, U
        .cerror len("000 years left") + INSPECT_YEARS_COL_LOCAL > (INS_W - 1) * 2, "years line too wide"

dyl_col_idx:    .byte 0
dyl_tmp:        .byte 0

;---------------------------------------------------------------------------------------
; tile_name_for_cell(A) -> X:Y = string pointer, A = length
;
; Maps a map-cell value to a short uppercase label suitable for the popup
; title bar. Range-dispatch follows the same intervals cell_to_char uses,
; so adding a new cell range is one new `cmp / bcc / label_jmp` line.
;
; Strings live as byte arrays of UI_TEXT_* glyph ids -- overlay_open's title
; renderer stamps them straight onto screen RAM. Lengths are .cerror-guarded
; against POPUP_TITLE_MAX so they fit in the default popup's title bar.
;---------------------------------------------------------------------------------------
tile_name_for_cell:
        cmp #TILE_WATER
        beq _tnfc_water
        cmp #TILE_GROUND
        beq _tnfc_ground
        cmp #ROAD_CELL_FIRST
        bcc _tnfc_unknown
        cmp #ROAD_CELL_BRIDGE_H
        bcc _tnfc_road              ; 8..20
        cmp #ROAD_CELL_BRIDGE_V+1
        bcc _tnfc_bridge            ; 21..22
        cmp #POWERLINE_CELL_FIRST
        bcc _tnfc_unknown
        cmp #POWERLINE_CELL_LAST+1
        bcc _tnfc_power             ; 24..27
        cmp #STADIUM_CELL_FIRST
        bcc _tnfc_unknown
        cmp #STADIUM_CELL_LAST+1
        bcc _tnfc_stadium           ; 28..29 (origin, body)
        cmp #SEAPORT_CELL_LAST+1
        bcc _tnfc_seaport           ; 30..31
        cmp #FIRE_CELL_A
        bcc _tnfc_unknown           ; 32..59 free
        cmp #FLOOD_CELL
        bcc _tnfc_fire              ; 60..62
        beq _tnfc_flood             ; 63
        cmp #MONSTER_CELL
        bcc _tnfc_tornado           ; 64
        beq _tnfc_monster           ; 65
        cmp #RADIATION_CELL
        beq _tnfc_radiation         ; 66
        cmp #COALPP_CELL_FIRST
        bcc _tnfc_unknown
        cmp #COALPP_CELL_LAST+1
        bcc _tnfc_coal              ; 71..72
        cmp #NUCLEARPP_CELL_FIRST
        bcc _tnfc_unknown           ; (empty: nuclear follows coal)
        cmp #NUCLEARPP_CELL_LAST+1
        bcc _tnfc_nuclear           ; 73..74
        cmp #TREE_CELL_FIRST
        bcc _tnfc_unknown           ; 75..94 free
        cmp #TREE_CELL_LAST+1
        bcc _tnfc_forest            ; 95..110
        cmp #WATER_SHORE_CELL_LAST+1
        bcc _tnfc_shore             ; 111..125
        cmp #(ZONE_CELL_FIRST+9)
        bcc _tnfc_res               ; 126..134
        cmp #(ZONE_CELL_FIRST+18)
        bcc _tnfc_com               ; 135..143
        cmp #ZONE_CELL_LAST+1
        bcc _tnfc_ind               ; 144..152
        cmp #POWER_BRIDGE_CELL_LAST+1
        bcc _tnfc_pbridge           ; 153..154
        cmp #RAIL_CELL_FIRST
        bcc _tnfc_unknown
        cmp #(RAIL_CELL_BRIDGE_H)
        bcc _tnfc_rail              ; 155..167 (incl. *_POWER cross)
        cmp #(RAIL_CELL_H_ROAD)
        bcc _tnfc_rbridge           ; 168..169
        cmp #RAIL_CELL_LAST+1
        bcc _tnfc_rroad             ; 170..171
        cmp #DEBRIS_CELL_FIRST
        bcc _tnfc_unknown
        cmp #DEBRIS_CELL_LAST+1
        bcc _tnfc_debris            ; 172
        cmp #PARK_CELL_FIRST
        bcc _tnfc_unknown
        cmp #PARK_CELL_LAST+1
        bcc _tnfc_park              ; 173..174
        cmp #POLICE_CELL_FIRST
        bcc _tnfc_unknown           ; (empty: police follows the park)
        cmp #POLICE_CELL_LAST+1
        bcc _tnfc_police            ; 175..176
        cmp #RES_HOUSE_CELL_FIRST
        bcc _tnfc_unknown           ; 177..197 free
        cmp #APT_CELL_LAST+1
        bcc _tnfc_res               ; 198..215 grown houses / apartments
        cmp #IND_HEAVY_CELL_LAST+1
        bcc _tnfc_ind               ; 216..224 heavy industry
        cmp #COM_HEAVY_CELL_LAST+1
        bcc _tnfc_com               ; 225..233 offices
        cmp #FIRESTATION_CELL_LAST+1
        bcc _tnfc_firestation       ; 234..235
        cmp #AIRPORT_CELL_FIRST
        bcc _tnfc_unknown           ; 236..242 free
        cmp #AIRPORT_CELL_LAST+1
        bcc _tnfc_airport           ; 243..254
        ; fall through to unknown for everything else

_tnfc_unknown:
        ldx #<str_unknown
        ldy #>str_unknown
        lda #str_unknown_len
        rts
_tnfc_fire:
        ldx #<str_fire
        ldy #>str_fire
        lda #str_fire_len
        rts
_tnfc_flood:
        ldx #<str_flood
        ldy #>str_flood
        lda #str_flood_len
        rts
_tnfc_tornado:
        ldx #<str_tornado
        ldy #>str_tornado
        lda #str_tornado_len
        rts
_tnfc_monster:
        ldx #<str_monster
        ldy #>str_monster
        lda #str_monster_len
        rts
_tnfc_radiation:
        ldx #<str_radiation
        ldy #>str_radiation
        lda #str_radiation_len
        rts
_tnfc_water:
        ldx #<str_water
        ldy #>str_water
        lda #str_water_len
        rts
_tnfc_ground:
        ldx #<str_ground
        ldy #>str_ground
        lda #str_ground_len
        rts
_tnfc_road:
        ldx #<str_road
        ldy #>str_road
        lda #str_road_len
        rts
_tnfc_bridge:
        ldx #<str_bridge
        ldy #>str_bridge
        lda #str_bridge_len
        rts
_tnfc_power:
        ldx #<str_power
        ldy #>str_power
        lda #str_power_len
        rts
_tnfc_coal:
        ldx #<str_coal
        ldy #>str_coal
        lda #str_coal_len
        rts
_tnfc_nuclear:
        ldx #<str_nuclear
        ldy #>str_nuclear
        lda #str_nuclear_len
        rts
_tnfc_forest:
        ldx #<str_forest
        ldy #>str_forest
        lda #str_forest_len
        rts
_tnfc_shore:
        ldx #<str_shore
        ldy #>str_shore
        lda #str_shore_len
        rts
_tnfc_res:
        ldx #<str_res
        ldy #>str_res
        lda #str_res_len
        rts
_tnfc_com:
        ldx #<str_com
        ldy #>str_com
        lda #str_com_len
        rts
_tnfc_ind:
        ldx #<str_ind
        ldy #>str_ind
        lda #str_ind_len
        rts
_tnfc_pbridge:
        ldx #<str_pbridge
        ldy #>str_pbridge
        lda #str_pbridge_len
        rts
_tnfc_rail:
        ldx #<str_rail
        ldy #>str_rail
        lda #str_rail_len
        rts
_tnfc_rbridge:
        ldx #<str_rbridge
        ldy #>str_rbridge
        lda #str_rbridge_len
        rts
_tnfc_rroad:
        ldx #<str_rroad
        ldy #>str_rroad
        lda #str_rroad_len
        rts
_tnfc_debris:
        ldx #<str_debris
        ldy #>str_debris
        lda #str_debris_len
        rts
_tnfc_park:
        ldx #<str_park
        ldy #>str_park
        lda #str_park_len
        rts
_tnfc_police:
        ldx #<str_police
        ldy #>str_police
        lda #str_police_len
        rts
_tnfc_stadium:
        ldx #<str_stadium
        ldy #>str_stadium
        lda #str_stadium_len
        rts
_tnfc_seaport:
        ldx #<str_seaport
        ldy #>str_seaport
        lda #str_seaport_len
        rts
_tnfc_airport:
        ldx #<str_airport
        ldy #>str_airport
        lda #str_airport_len
        rts
_tnfc_firestation:
        ldx #<str_firestation
        ldy #>str_firestation
        lda #str_firestation_len
        rts

;---------------------------------------------------------------------------------------
; Strings (thin encoding: mixed case).
;---------------------------------------------------------------------------------------
str_water:       .text "Water"
str_water_len = * - str_water
        .cerror str_water_len > (INS_W - 2) * 2, "inspect title too long: Water"
str_ground:      .text "Open land"
str_ground_len = * - str_ground
        .cerror str_ground_len > (INS_W - 2) * 2, "inspect title too long: Open land"
str_road:        .text "Road"
str_road_len = * - str_road
        .cerror str_road_len > (INS_W - 2) * 2, "inspect title too long: Road"
str_bridge:      .text "Road bridge"
str_bridge_len = * - str_bridge
        .cerror str_bridge_len > (INS_W - 2) * 2, "inspect title too long: Road bridge"
str_power:       .text "Power line"
str_power_len = * - str_power
        .cerror str_power_len > (INS_W - 2) * 2, "inspect title too long: Power line"
str_coal:        .text "Coal power plant"
str_coal_len = * - str_coal
        .cerror str_coal_len > (INS_W - 2) * 2, "inspect title too long: Coal power plant"
str_nuclear:     .text "Nuclear power plant"
str_nuclear_len = * - str_nuclear
        .cerror str_nuclear_len > (INS_W - 2) * 2, "inspect title too long: Nuclear power plant"
str_forest:      .text "Forest"
str_forest_len = * - str_forest
        .cerror str_forest_len > (INS_W - 2) * 2, "inspect title too long: Forest"
str_shore:       .text "Shoreline"
str_shore_len = * - str_shore
        .cerror str_shore_len > (INS_W - 2) * 2, "inspect title too long: Shoreline"
str_res:         .text "Residential"
str_res_len = * - str_res
        .cerror str_res_len > (INS_W - 2) * 2, "inspect title too long: Residential"
str_com:         .text "Commercial"
str_com_len = * - str_com
        .cerror str_com_len > (INS_W - 2) * 2, "inspect title too long: Commercial"
str_ind:         .text "Industrial"
str_ind_len = * - str_ind
        .cerror str_ind_len > (INS_W - 2) * 2, "inspect title too long: Industrial"
str_pbridge:     .text "Power line bridge"
str_pbridge_len = * - str_pbridge
        .cerror str_pbridge_len > (INS_W - 2) * 2, "inspect title too long: Power line bridge"
str_rail:        .text "Railway"
str_rail_len = * - str_rail
        .cerror str_rail_len > (INS_W - 2) * 2, "inspect title too long: Railway"
str_rbridge:     .text "Rail bridge"
str_rbridge_len = * - str_rbridge
        .cerror str_rbridge_len > (INS_W - 2) * 2, "inspect title too long: Rail bridge"
str_rroad:       .text "Rail crossing"
str_rroad_len = * - str_rroad
        .cerror str_rroad_len > (INS_W - 2) * 2, "inspect title too long: Rail crossing"
str_debris:      .text "Rubble"
str_debris_len = * - str_debris
        .cerror str_debris_len > (INS_W - 2) * 2, "inspect title too long: Rubble"
str_park:        .text "Park"
str_park_len = * - str_park
        .cerror str_park_len > (INS_W - 2) * 2, "inspect title too long: Park"
str_police:      .text "Police station"
str_police_len = * - str_police
        .cerror str_police_len > (INS_W - 2) * 2, "inspect title too long: Police station"
str_firestation: .text "Fire station"
str_firestation_len = * - str_firestation
        .cerror str_firestation_len > (INS_W - 2) * 2, "inspect title too long: Fire station"
str_stadium:     .text "Stadium"
str_stadium_len = * - str_stadium
        .cerror str_stadium_len > (INS_W - 2) * 2, "inspect title too long: Stadium"
str_seaport:     .text "Seaport"
str_seaport_len = * - str_seaport
        .cerror str_seaport_len > (INS_W - 2) * 2, "inspect title too long: Seaport"
str_airport:     .text "Airport"
str_airport_len = * - str_airport
        .cerror str_airport_len > (INS_W - 2) * 2, "inspect title too long: Airport"
str_fire:        .text "Fire!"
str_fire_len = * - str_fire
        .cerror str_fire_len > (INS_W - 2) * 2, "inspect title too long: Fire!"
str_flood:       .text "Flood"
str_flood_len = * - str_flood
        .cerror str_flood_len > (INS_W - 2) * 2, "inspect title too long: Flood"
str_tornado:     .text "Tornado"
str_tornado_len = * - str_tornado
        .cerror str_tornado_len > (INS_W - 2) * 2, "inspect title too long: Tornado"
str_monster:     .text "Monster"
str_monster_len = * - str_monster
        .cerror str_monster_len > (INS_W - 2) * 2, "inspect title too long: Monster"
str_radiation:   .text "Radiation"
str_radiation_len = * - str_radiation
        .cerror str_radiation_len > (INS_W - 2) * 2, "inspect title too long: Radiation"
str_unknown:     .text "..."
str_unknown_len = * - str_unknown
        .cerror str_unknown_len > (INS_W - 2) * 2, "inspect title too long: ..."
        .enc "none"

;---------------------------------------------------------------------------------------
; Scratch -- shuffle bytes between tile_name_for_cell's X/Y/A return order
; and overlay_open's A/X/Y calling convention.
;---------------------------------------------------------------------------------------
inspect_title_lo_tmp:   .byte 0
inspect_title_hi_tmp:   .byte 0
inspect_title_len_tmp:  .byte 0
inspect_cell_value:     .byte 0

        ; Sanity: the assembled overlay must end before $B000 (window upper
        ; bound). Inspect doesn't fill the whole 4KB the way save/load do --
        ; just verify we didn't accidentally overflow.
        .cerror * > OVR_WINDOW_ADDR + OVR_WINDOW_SIZE, "inspect overlay overflowed its $1000-byte window"
