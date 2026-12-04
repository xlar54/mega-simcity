;=======================================================================================
; Load City dialog (PRG, compiles to $A000).
;
; Opened from the Disk menu's "Load City" button: ovr-disk sets ui_request =
; UI_REQ_LOADDLG and closes; lowram sim_tick_hook then streams us in (slot
; OVL_LOADDLG). We
;   1. read the disk directory through the KERNAL (OPEN 2,8,0,"$" inside the
;      kio window) and keep every "<NAME>.SIM" file, NAME up to
;      CITY_FILENAME_MAX characters (scenario files and everything else are
;      skipped), sorted by name;
;   2. show them in a scrolling list (DL_ROWS rows, scroll bar when there are
;      more), the current city pre-selected, with Load / Cancel buttons;
;   3. on Load (button, Return, or a second click on the selected row) put the
;      bare NAME in current_city_filename and ask for a player disk load:
;      disk_auto_load = DAL_PLAYER - 1, ui_request = UI_REQ_DISKLOAD. lowram
;      bumps disk_auto_load to DAL_PLAYER and enters ovr-disk, which loads
;      NAME.SIM and shows its usual "Loaded" / "Load Error" result.
;
; Keys: cursor up / down move the selection, Return loads, Esc cancels.
;
; All text is thin hi-res (one ROM glyph per physical cell). The list, its
; frame, the scroll bar and the two buttons are FCM chars this overlay builds at
; open time in the graph window's char block (GRAPH_CHAR_BASE, free whenever
; the graph popup is closed; ovr-graph rebuilds it on every open):
;   DL_K_WHITE  glyphs 0..95, black on white      (list rows)
;   DL_K_SEL    glyphs 32..95, white on blue      (the selected row)
;   DL_K_FRAME  8 list-frame edge cells
;   DL_K_SCROLL arrow buttons, track and thumb
;   DL_K_BTN    Load / Cancel: 2 rows x DL_BTN_W cells each, text drawn in
;               (a bevelled box 13 lines tall, text centred across the rows)
; Coordinates below are popup-local; columns are PHYSICAL (640-mode) cells,
; i.e. logical column * 2.
;=======================================================================================

        .cpu "45gs02"
        .include "../../target/mega-simcity.lbl"

        * = OVR_WINDOW_ADDR

;---------------------------------------------------------------------------------------
; Layout
;---------------------------------------------------------------------------------------
DL_POP_W            = 16                        ; popup size (logical cells)
DL_POP_H            = 16
DL_POP_L            = (VIEW_COLS - DL_POP_W) / 2
DL_POP_T            = (VIEW_ROWS - DL_POP_H) / 2
DL_ROWS         = 8                         ; visible list rows
DL_LIST_ROW     = 3                         ; first list row
DL_FRAME_COL    = 4                         ; list frame, left edge cell
DL_TEXT_COL     = DL_FRAME_COL + 1          ; first white cell
DL_LIST_W       = 20                        ; white cells: 1 pad + name + rest
DL_SB_COL       = DL_TEXT_COL + DL_LIST_W   ; 2-cell scroll bar
DL_FRAME_R      = DL_SB_COL + 2             ; list frame, right edge cell
DL_BTN_ROW      = 13                        ; buttons: rows 13..14
DL_BTN_W        = 10
DL_LOAD_COL     = DL_FRAME_COL
DL_CANCEL_COL   = DL_FRAME_R + 1 - DL_BTN_W
DL_TITLE_COL    = 2                         ; = POPUP_TITLE_COL_LOCAL * 2
DL_MSG_ROW      = DL_LIST_ROW + 3           ; "No saved cities"

DL_MAX          = 64                        ; files kept
DL_NAME_MAX     = CITY_FILENAME_MAX         ; 12: NAME + ".SIM" = 16 (CBM limit)
DL_REC          = 16                        ; name record: bytes 0..14 name (0-padded), 15 length
DL_REC_LEN      = 15
DL_DBL_FRAMES   = 30                        ; second click on the selection within this = Load

        .cerror DL_TEXT_COL + 1 + DL_NAME_MAX > DL_SB_COL, "list too narrow for a file name"
        .cerror DL_FRAME_R + 2 > DL_POP_W * 2 - 2, "list frame does not fit the popup"

; Colours (palette.asm)
C_PANEL         = THIN_BG                   ; $0C light grey
C_TEXT          = THIN_FG                   ; $00 black
C_WHITE         = $0F
C_SEL           = $08                       ; blue selection bar
C_FRAME         = $0B                       ; dark grey
C_TRACK         = $29                       ; mid grey (scroll track, disabled text)

; Char pool (offsets from DL_PHYS, 64 bytes each)
DL_K_WHITE      = 0                         ; + glyph 0..95
DL_K_SEL        = 96 - 32                   ; + glyph 32..95  (96..159)
DL_K_FRAME      = 160                       ; TL T TR L R BL B BR
DL_K_UPL        = 168
DL_K_UPR        = 169
DL_K_DNL        = 170
DL_K_DNR        = 171
DL_K_TRK        = 172
DL_K_THL        = 173
DL_K_THR        = 174
DL_K_BTN        = 175                       ; button b, cell c, half h: + b*20 + c*2 + h
DL_POOL         = DL_K_BTN + 2 * DL_BTN_W * 2
DL_PHYS         = DBL_CHAR_ADDR + GRAPH_CHAR_BASE * 128
DL_CODE         = DL_PHYS / 64
        .cerror DL_POOL > 256, "dl_put takes an 8-bit char index"
        .cerror DL_POOL * 64 > GRAPH_COLS * GRAPH_ROWS * 128, "dialog chars overflow the graph char block"
        .cerror (DL_PHYS & 63) != 0, "char block must be 64-byte aligned"

; Keys ($D610 queue)
DL_KEY_STOP     = $03                       ; RUN/STOP also cancels
DL_KEY_ESC      = $1B                       ; (KEY_RETURN, KEY_CRSR_DOWN,
                                            ;  KEY_CRSR_UP(_ALT): platform.asm)

; Thin text: ROM screen codes (1-26 a-z, 32-63 space / punctuation / digits,
; 65-90 A-Z).
        .enc "thin"
        .cdef "az", 1
        .cdef "AZ", 65
        .cdef " ?", 32

;=======================================================================================
; Entry
;=======================================================================================
loaddlg_main:
        lda #0
        sta dl_count
        sta dl_top
        sta dl_sel
        sta dl_err
        sta dl_exit
        jsr dl_read_dir                   ; KERNAL, inside the kio window
        jsr dl_sort
        jsr dl_find_current
        jsr dl_build_chars

        lda #DL_POP_W
        sta popup_w
        lda #DL_POP_H
        sta popup_h
        lda #DL_POP_L
        sta popup_l
        lda #DL_POP_T
        sta popup_t
        lda #<dl_str_title                ; no framework title (Y = 0): ours is
        ldx #>dl_str_title                ; mixed case, drawn below
        ldy #0
        jsr overlay_open
        jsr dl_blank_ok
        ldx #DL_TITLE_COL
        ldy #1
        lda #<dl_str_title
        sta PTR2
        lda #>dl_str_title
        sta PTR2+1
        lda #DL_STR_TITLE_LEN
        jsr dl_print
        jsr dl_draw_frame
        jsr dl_draw_list
        jsr dl_draw_buttons

        lda #0                            ; drop the key / click that opened us
        sta MEGA_KEYQUEUE
_dl_loop:
        jsr wait_frame
        inc dl_frame
        jsr mouse_poll
        jsr mouse_position_pointer_sprite
        jsr dl_keys
        jsr dl_mouse
        lda dl_exit
        beq _dl_loop
        rts

;=======================================================================================
; Input
;=======================================================================================
dl_keys:
        lda MEGA_KEYQUEUE
        beq _dk_done
        ldx #0
        stx MEGA_KEYQUEUE
        cmp #KEY_RETURN
        beq dl_load
        cmp #DL_KEY_ESC
        beq dl_cancel
        cmp #DL_KEY_STOP
        beq dl_cancel
        ldx dl_count
        beq _dk_done
        cmp #KEY_CRSR_DOWN
        beq _dk_down
        cmp #KEY_CRSR_UP_ALT
        beq +
        cmp #KEY_CRSR_UP
        bne _dk_done
+
        lda dl_sel
        beq _dk_done
        dec dl_sel
        bra dl_sel_changed
_dk_down:
        ldx dl_sel
        inx
        cpx dl_count
        bcs _dk_done
        stx dl_sel
        bra dl_sel_changed
_dk_done:
        rts

; Scroll so the selection is visible, then redraw the list.
dl_sel_changed:
        jsr dl_show_sel
        jmp dl_draw_list

dl_mouse:
        lda mouse_left_click
        beq _dm_done
        lda mouse_x+1                     ; physical column = mouse_x / 4
        cmp #2
        bcs _dm_done
        lsr
        lda mouse_x
        ror
        lsr
        sec
        sbc dl_pl
        bcc _dm_done
        sta dl_pc
        lda mouse_y
        lsr
        lsr
        lsr
        sec
        sbc popup_t
        bcc _dm_done
        sta dl_pr
        ; buttons
        cmp #DL_BTN_ROW
        bcc _dm_list
        cmp #DL_BTN_ROW + 2
        bcs _dm_done
        lda dl_pc
        cmp #DL_LOAD_COL
        bcc _dm_done
        cmp #DL_LOAD_COL + DL_BTN_W
        bcc dl_load
        cmp #DL_CANCEL_COL
        bcc _dm_done
        cmp #DL_CANCEL_COL + DL_BTN_W
        bcc dl_cancel
_dm_done:
        rts
_dm_list:
        sec
        sbc #DL_LIST_ROW
        bcc _dm_done
        cmp #DL_ROWS
        bcs _dm_done
        sta dl_pr                         ; list row 0..DL_ROWS-1
        lda dl_pc
        cmp #DL_TEXT_COL
        bcc _dm_done
        cmp #DL_SB_COL
        bcs _dm_scroll
        lda dl_top
        clc
        adc dl_pr
        cmp dl_count
        bcs _dm_done
        cmp dl_sel                        ; second click on the selection = Load
        bne _dm_pick
        lda dl_frame
        sec
        sbc dl_last_click
        cmp #DL_DBL_FRAMES
        bcc dl_load
        lda dl_sel
_dm_pick:
        sta dl_sel
        lda dl_frame
        sta dl_last_click
        jmp dl_draw_list

        ; Scroll bar: arrows step one row, the track pages.
_dm_scroll:
        cmp #DL_FRAME_R
        bcs _dm_done
        jsr dl_max_top
        beq _dm_done                      ; no scroll bar
        lda dl_pr
        beq _dsc_up
        cmp #DL_ROWS - 1
        beq _dsc_down
        dec a                             ; track row 0..DL_ROWS-3
        cmp dl_thumb
        beq _dm_done
        bcs _dsc_pgdn
        lda dl_top                        ; page up
        sec
        sbc #DL_ROWS
        bcs +
        lda #0
+       bra _dsc_set
_dsc_pgdn:
        lda dl_top
        clc
        adc #DL_ROWS
        bra _dsc_clamp
_dsc_up:
        lda dl_top
        beq _dm_done
        dec a
        bra _dsc_set
_dsc_down:
        lda dl_top
        inc a
_dsc_clamp:
        cmp dl_maxtop
        bcc _dsc_set
        lda dl_maxtop
_dsc_set:
        sta dl_top
        jmp dl_draw_list

;---------------------------------------------------------------------------------------
; Load / Cancel
;---------------------------------------------------------------------------------------
dl_load:
        lda dl_count
        bne +
        rts
+       jsr audio_click
        ldx dl_sel
        lda dl_ord,x
        jsr dl_rec_ptr2
        ldy #DL_REC_LEN
        lda (PTR2),y
        sta current_city_filename_len
        ldy #0
-       lda (PTR2),y
        sta current_city_filename,y
        iny
        cpy current_city_filename_len
        bcc -
        lda #DAL_PLAYER - 1               ; lowram's _sth_diskload adds 1
        sta disk_auto_load
        lda #UI_REQ_DISKLOAD
        sta ui_request
        bra dl_close
dl_cancel:
        jsr audio_click
dl_close:
        jsr overlay_close
        lda #1
        sta dl_exit
        rts

;=======================================================================================
; Directory
;=======================================================================================
dl_read_dir:
        jsr kio_enter
        jsr dl_read_dir_io
        jmp kio_leave

; Runs in the kio window: the KERNAL IRQ owns zero page $90-$FA, so only PTR
; ($FC-$FD) is used here. The listing is a BASIC program: load address, then
; per line a link word (0 = end), the block count and the text up to a 0. The
; first line is the disk header; file lines hold the name in quotes.
dl_read_dir_io:
        lda #0
        sta dl_eof
        lda #2
        ldx #8
        ldy #0                            ; secondary 0: the "$" listing
        jsr KERNAL_SETLFS
        lda #0
        ldx #0
        jsr KERNAL_SETBNK
        lda #DL_DOLLAR_LEN
        ldx #<dl_dollar
        ldy #>dl_dollar
        jsr KERNAL_SETNAM
        jsr KERNAL_OPEN
        bcs _drd_err
        ldx #2
        jsr KERNAL_CHKIN
        bcs _drd_err
        jsr KERNAL_READST                 ; no device: CHRIN would wait for ever
        bmi _drd_err
        jsr dl_rd2                        ; load address
        bcs _drd_close
        lda #1
        sta dl_hdr
        lda #0
        sta dl_lines
_drd_line:
        dec dl_lines                      ; at most 255 lines
        beq _drd_close
        jsr dl_rd2                        ; link
        bcs _drd_close
        lda dl_b0
        ora dl_b1
        beq _drd_close
        jsr dl_rd2                        ; block count
        bcs _drd_close
        lda #0
        sta dl_q
        sta dl_nlen
_drd_ch:
        jsr dl_rd1
        bcs _drd_close
        cmp #0
        beq _drd_eol
        cmp #$22                          ; quote
        bne +
        inc dl_q
        bra _drd_ch
+       ldx dl_q
        cpx #1
        bne _drd_ch
        ldx dl_nlen
        cpx #16
        bcs _drd_ch
        sta dl_nbuf,x
        inc dl_nlen
        bra _drd_ch
_drd_eol:
        lda dl_hdr                        ; skip the disk name line
        beq +
        lda #0
        sta dl_hdr
        bra _drd_line
+       lda dl_q
        cmp #2
        bcc _drd_line                     ; "blocks free" and the like
        jsr dl_add_name
        bra _drd_line
_drd_err:
        lda #1
        sta dl_err
_drd_close:
        jsr KERNAL_CLRCHN
        lda #2
        jmp KERNAL_CLOSE

; One byte -> A, carry clear; carry set once the stream has ended or failed.
dl_rd1:
        lda dl_eof
        bne _dr1_end
        jsr KERNAL_CHRIN
        sta dl_byte
        jsr KERNAL_READST
        beq _dr1_ok
        inc dl_eof                        ; EOF: this byte is the last one
        and #$BF
        bne _dr1_end                      ; any other status bit: drop it
_dr1_ok:
        lda dl_byte
        clc
        rts
_dr1_end:
        sec
        rts

; Two bytes -> dl_b0, dl_b1 (carry as dl_rd1).
dl_rd2:
        jsr dl_rd1
        bcs +
        sta dl_b0
        jsr dl_rd1
        sta dl_b1
+       rts

; dl_nbuf / dl_nlen = a quoted name. Keep it if it is "<1..12 chars>.SIM".
dl_add_name:
        lda dl_count
        cmp #DL_MAX
        bcs _dan_no
        lda dl_nlen
        sec
        sbc #4
        beq _dan_no
        bcc _dan_no
        cmp #DL_NAME_MAX + 1
        bcs _dan_no
        sta dl_t                          ; bare length
        tax
        ldy #0
-       lda dl_nbuf,x
        cmp dl_sim_ext,y
        bne _dan_no
        inx
        iny
        cpy #4
        bne -
        lda dl_count
        jsr dl_rec_addr
        lda dl_ra
        sta PTR
        lda dl_ra+1
        sta PTR+1
        ldy #0
-       lda #0
        cpy dl_t
        bcs +
        lda dl_nbuf,y
+       sta (PTR),y
        iny
        cpy #DL_REC_LEN
        bne -
        lda dl_t
        sta (PTR),y
        ldx dl_count
        txa
        sta dl_ord,x
        inc dl_count
_dan_no:
        rts

; A = record index -> dl_ra = dl_names + A * DL_REC.
dl_rec_addr:
        sta dl_ra
        lda #0
        sta dl_ra+1
        ldx #4
-       asl dl_ra
        rol dl_ra+1
        dex
        bne -
        clc
        lda dl_ra
        adc #<dl_names
        sta dl_ra
        lda dl_ra+1
        adc #>dl_names
        sta dl_ra+1
        rts

; A = record index -> PTR2 = its record (not inside the kio window).
dl_rec_ptr2:
        jsr dl_rec_addr
        lda dl_ra
        sta PTR2
        lda dl_ra+1
        sta PTR2+1
        rts

;---------------------------------------------------------------------------------------
; Sort dl_ord by name (bubble sort; names are 0-padded so shorter sorts first).
;---------------------------------------------------------------------------------------
dl_sort:
        lda dl_count
        cmp #2
        bcc _ds_done
_ds_pass:
        lda #0
        sta dl_swapped
        ldx #0
_ds_pair:
        stx dl_i
        inx
        cpx dl_count
        bcs _ds_end_pass
        lda dl_ord,x
        jsr dl_rec_addr
        lda dl_ra
        sta PTR
        lda dl_ra+1
        sta PTR+1
        ldx dl_i
        lda dl_ord,x
        jsr dl_rec_ptr2
        ldy #0
-       lda (PTR2),y                      ; ord[i] vs ord[i+1]
        cmp (PTR),y
        bcc _ds_next                      ; already in order
        bne _ds_swap
        iny
        cpy #DL_NAME_MAX
        bne -
        bra _ds_next
_ds_swap:
        ldx dl_i
        lda dl_ord,x
        ldy dl_ord+1,x
        sta dl_ord+1,x
        tya
        sta dl_ord,x
        lda #1
        sta dl_swapped
_ds_next:
        ldx dl_i
        inx
        bra _ds_pair
_ds_end_pass:
        lda dl_swapped
        bne _ds_pass
_ds_done:
        rts

; Pre-select the city that is loaded now (current_city_filename), if listed.
dl_find_current:
        lda current_city_filename_len
        beq _dfc_done
        ldx #0
_dfc_next:
        cpx dl_count
        bcs _dfc_done
        stx dl_i
        lda dl_ord,x
        jsr dl_rec_ptr2
        ldy #DL_REC_LEN
        lda (PTR2),y
        cmp current_city_filename_len
        bne _dfc_skip
        ldy #0
-       lda (PTR2),y
        cmp current_city_filename,y
        bne _dfc_skip
        iny
        cpy current_city_filename_len
        bne -
        lda dl_i
        sta dl_sel
        jmp dl_show_sel
_dfc_skip:
        ldx dl_i
        inx
        bra _dfc_next
_dfc_done:
        rts

; Keep dl_sel inside the visible rows.
dl_show_sel:
        lda dl_sel
        cmp dl_top
        bcs +
        sta dl_top
        rts
+       sec
        sbc #DL_ROWS - 1
        bcc +
        cmp dl_top
        bcc +
        sta dl_top
+       rts

; A = dl_maxtop = max(0, count - DL_ROWS); Z set when everything fits.
dl_max_top:
        lda dl_count
        sec
        sbc #DL_ROWS
        bcs +
        lda #0
+       sta dl_maxtop
        rts

;=======================================================================================
; Drawing
;=======================================================================================

; A = pool char, X = popup-local physical column, Y = popup-local row.
; Preserves A, X and Y.
dl_put:
        sta dl_k
        phx
        phy
        tya
        clc
        adc popup_t
        sta snc_row
        txa
        clc
        adc dl_pl
        jsr fcm_scr_ptr
        ldz #0
        clc
        lda #<DL_CODE
        adc dl_k
        sta [PTR],z
        inz
        lda #>DL_CODE
        adc #0
        sta [PTR],z
        lda dl_k
        ply
        plx
        rts

; Thin text on the panel: PTR2 = glyphs, A = length, X / Y = popup-local
; physical column / row.
dl_print:
        sta dl_t
        txa
        clc
        adc dl_pl
        tax
        tya
        clc
        adc popup_t
        tay
        ldz #0
-       cpz dl_t
        bcs +
        phz
        tza
        phy
        tay
        lda (PTR2),y
        ply
        jsr text_put_glyph
        plz
        inx
        inz
        bra -
+       rts

; overlay_open drew its OK button; paint the panel back over it.
dl_blank_ok:
        ldy popup_ok_row
-       ldx popup_ok_col
        lda #POPUP_OK_W
        sta dl_t
-       lda #UI_TILE_PANEL
        jsr set_fcm_char
        inx
        dec dl_t
        bne -
        iny
        tya
        sec
        sbc popup_ok_row
        cmp #POPUP_OK_H
        bcc --
        rts

dl_draw_frame:
        ; top and bottom edges
        ldx #DL_FRAME_COL
        ldy #DL_LIST_ROW - 1
        lda #DL_K_FRAME + 0
        jsr dl_put
        ldy #DL_LIST_ROW + DL_ROWS
        lda #DL_K_FRAME + 5
        jsr dl_put
-       inx
        cpx #DL_FRAME_R
        beq +
        ldy #DL_LIST_ROW - 1
        lda #DL_K_FRAME + 1
        jsr dl_put
        ldy #DL_LIST_ROW + DL_ROWS
        lda #DL_K_FRAME + 6
        jsr dl_put
        bra -
+       ldy #DL_LIST_ROW - 1
        lda #DL_K_FRAME + 2
        jsr dl_put
        ldy #DL_LIST_ROW + DL_ROWS
        lda #DL_K_FRAME + 7
        jsr dl_put
        ; sides
        ldy #DL_LIST_ROW
-       ldx #DL_FRAME_COL
        lda #DL_K_FRAME + 3
        jsr dl_put
        ldx #DL_FRAME_R
        lda #DL_K_FRAME + 4
        jsr dl_put
        iny
        cpy #DL_LIST_ROW + DL_ROWS
        bne -
        rts

; List rows, the scroll bar and (empty list) the message.
dl_draw_list:
        jsr dl_max_top
        jsr dl_calc_thumb
        lda #0
        sta dl_r
_ddl_row:
        lda dl_top
        clc
        adc dl_r
        sta dl_i                          ; list index of this row
        ldx #DL_K_WHITE                   ; char set: white, or the selection
        cmp dl_sel
        bne +
        ldx #DL_K_SEL
+       stx dl_set
        cmp dl_count
        bcs _ddl_blank_row
        tax
        lda dl_ord,x
        jsr dl_rec_ptr2
        ldy #DL_REC_LEN
        lda (PTR2),y
        sta dl_t                          ; name length
        bra +
_ddl_blank_row:
        lda #DL_K_WHITE
        sta dl_set
        lda #0
        sta dl_t
+       lda #0
        sta dl_c
_ddl_cell:
        lda #' '                          ; cell c shows name[c - 1]
        ldy dl_c
        beq _ddl_put
        dey
        cpy dl_t
        bcs _ddl_put
        lda (PTR2),y
        jsr dl_glyph
_ddl_put:
        clc
        adc dl_set
        ldx dl_c
        pha
        txa
        clc
        adc #DL_TEXT_COL
        tax
        lda dl_r
        clc
        adc #DL_LIST_ROW
        tay
        pla
        jsr dl_put
        inc dl_c
        lda dl_c
        cmp #DL_LIST_W
        bne _ddl_cell
        ; scroll bar cells for this row
        lda dl_maxtop
        bne _ddl_sb
        lda #DL_K_WHITE + ' '
        tax
        bra _ddl_sb_put
_ddl_sb:
        lda dl_r
        bne +
        lda #DL_K_UPL
        ldx #DL_K_UPR
        bra _ddl_sb_put
+       cmp #DL_ROWS - 1
        bne +
        lda #DL_K_DNL
        ldx #DL_K_DNR
        bra _ddl_sb_put
+       dec a
        cmp dl_thumb
        bne +
        lda #DL_K_THL
        ldx #DL_K_THR
        bra _ddl_sb_put
+       lda #DL_K_TRK
        tax
_ddl_sb_put:
        stx dl_k2
        pha
        lda dl_r
        clc
        adc #DL_LIST_ROW
        tay
        pla
        ldx #DL_SB_COL
        jsr dl_put
        lda dl_k2
        inx
        jsr dl_put
        inc dl_r
        lda dl_r
        cmp #DL_ROWS
        beq +
        jmp _ddl_row
+       lda dl_count                      ; empty: say why
        bne _ddl_done
        ldx dl_err
        lda dl_msg_lo,x
        sta PTR2
        lda dl_msg_hi,x
        sta PTR2+1
        lda dl_msg_len,x
        sta dl_t
        lda #DL_LIST_W                    ; centred in the white area
        sec
        sbc dl_t
        lsr
        clc
        adc #DL_TEXT_COL
        tax
        ldy #DL_MSG_ROW
        ldz #0
-       phz
        phy
        tza
        tay
        lda (PTR2),y
        ply
        clc
        adc #DL_K_WHITE
        jsr dl_put
        plz
        inx
        inz
        cpz dl_t
        bne -
_ddl_done:
        rts

; Directory byte -> glyph (0..95): upper case and digits keep their value.
dl_glyph:
        and #$7F
        cmp #96
        bcs +
        cmp #32
        bcs ++
+       lda #' '
+       rts

; dl_thumb = dl_top * (DL_ROWS - 3) / dl_maxtop  (track rows 0..DL_ROWS-3).
dl_calc_thumb:
        lda #0
        sta dl_thumb
        lda dl_maxtop
        beq _dct_done
        lda dl_top
        sta dl_acc
        lda #0
        sta dl_acc+1
        ldx #DL_ROWS - 4                  ; acc = top * (DL_ROWS - 3)
-       clc
        lda dl_acc
        adc dl_top
        sta dl_acc
        bcc +
        inc dl_acc+1
+       dex
        bne -
-       lda dl_acc                        ; repeated subtraction
        sec
        sbc dl_maxtop
        tay
        lda dl_acc+1
        sbc #0
        bcc _dct_done
        sta dl_acc+1
        sty dl_acc
        inc dl_thumb
        bra -
_dct_done:
        rts

dl_draw_buttons:
        ldx #0
_ddb_btn:
        stx dl_b
        lda dl_btn_col,x
        sta dl_c
        lda dl_btn_k,x
        sta dl_k2
        ldx #0
-       phx
        txa
        clc
        adc dl_c
        tax
        ldy #DL_BTN_ROW
        lda dl_k2
        jsr dl_put
        iny
        inc a
        jsr dl_put
        inc a
        sta dl_k2
        plx
        inx
        cpx #DL_BTN_W
        bne -
        ldx dl_b
        inx
        cpx #2
        bne _ddb_btn
        rts

;=======================================================================================
; Char building: compose each char in cb_buf (8x8 FCM bytes), then DMA it to
; DL_PHYS + k * 64.
;=======================================================================================
dl_build_chars:
        ; list glyphs, black on white
        lda #0
        sta dl_g
-       lda #C_WHITE
        jsr cb_fill
        lda dl_g
        ldx #0
        ldy #C_TEXT
        jsr cb_glyph
        lda dl_g
        clc
        adc #DL_K_WHITE
        jsr cb_store
        inc dl_g
        lda dl_g
        cmp #96
        bne -
        ; selection glyphs, white on blue
        lda #32
        sta dl_g
-       lda #C_SEL
        jsr cb_fill
        lda dl_g
        ldx #0
        ldy #C_WHITE
        jsr cb_glyph
        lda dl_g
        clc
        adc #DL_K_SEL
        jsr cb_store
        inc dl_g
        lda dl_g
        cmp #96
        bne -
        ; list frame: panel outside, a dark line, 2 px of white inside
        ; (dl_frame_tab: white rectangle, then two lines)
        ldx #0
_dbc_frame:
        stx dl_g
        lda #C_PANEL
        jsr cb_fill
        lda dl_g                          ; entry = g * 12
        asl
        asl
        sta dl_t
        asl
        adc dl_t
        sta dl_fi
        tax
        lda dl_frame_tab+2,x              ; white rows wy0..wy1
        sta dl_y
_dbc_white:
        ldx dl_fi
        lda dl_frame_tab+0,x
        sta cb_from
        lda dl_frame_tab+1,x
        sta cb_to
        lda dl_y
        sta cb_at
        ldx #1
        lda #C_WHITE
        jsr cb_line
        ldx dl_fi
        lda dl_y
        cmp dl_frame_tab+3,x
        beq +
        inc dl_y
        bra _dbc_white
+       lda dl_fi                         ; line 1
        clc
        adc #4
        jsr cb_frame_line
        lda dl_fi                         ; line 2
        clc
        adc #8
        jsr cb_frame_line
        lda dl_g
        clc
        adc #DL_K_FRAME
        jsr cb_store
        ldx dl_g
        inx
        cpx #8
        bne _dbc_frame
        ; scroll bar: arrow buttons and thumb are 1-row bevel boxes 2 cells wide
        ldx #0
-       stx dl_g
        txa
        and #1
        jsr cb_bevel1
        ldx dl_g
        lda dl_arrow_pat,x
        tax
        lda #C_TEXT
        jsr cb_pattern
        lda dl_g
        clc
        adc #DL_K_UPL
        jsr cb_store
        ldx dl_g
        inx
        cpx #4
        bne -
        lda #C_TRACK
        jsr cb_fill
        lda #DL_K_TRK
        jsr cb_store
        lda #0
        jsr cb_bevel1
        lda #DL_K_THL
        jsr cb_store
        lda #1
        jsr cb_bevel1
        lda #DL_K_THR
        jsr cb_store
        ; buttons
        lda #<dl_str_load
        sta PTR2
        lda #>dl_str_load
        sta PTR2+1
        lda #DL_STR_LOAD_LEN
        ldx #C_TEXT
        ldy dl_count                      ; nothing to load: greyed out
        bne +
        ldx #C_TRACK
+       ldy #DL_K_BTN
        jsr cb_button
        lda #<dl_str_cancel
        sta PTR2
        lda #>dl_str_cancel
        sta PTR2+1
        lda #DL_STR_CANCEL_LEN
        ldx #C_TEXT
        ldy #DL_K_BTN + DL_BTN_W * 2
        ; fall through

; Button: PTR2 / A = label, X = text colour, Y = first pool char. Cell c,
; half h -> char Y + c*2 + h. The box spans lines 1..13 of the 16, the label
; sits on lines 4..11, i.e. straddles the two rows.
cb_button:
        sta dl_t
        stx cb_tcol
        sty dl_k2
        lda #DL_BTN_W                     ; label start cell
        sec
        sbc dl_t
        lsr
        sta cb_tx
        lda #0
        sta dl_c
_cbb_cell:
        lda #0
        sta cb_half
_cbb_half:
        lda #C_PANEL
        jsr cb_fill
        ldx #0                            ; edge x range of this cell
        lda dl_c
        bne +
        inx
+       stx cb_from
        ldx #7
        lda dl_c
        cmp #DL_BTN_W - 1
        bne +
        dex
+       stx cb_to
        lda cb_half
        bne _cbb_bottom
        lda #1                            ; top half: white top edge (line 1)
        sta cb_at
        ldx #1
        lda #C_WHITE
        jsr cb_line
        lda #1                            ; side edges, lines 1..7
        sta cb_from
        lda #7
        sta cb_to
        bra _cbb_sides
_cbb_bottom:
        lda #5                            ; bottom half: black bottom edge (line 13)
        sta cb_at
        ldx #1
        lda #C_TEXT
        jsr cb_line
        lda #0                            ; side edges, lines 0..5
        sta cb_from
        lda #5
        sta cb_to
_cbb_sides:
        lda dl_c                          ; right edge: black, x = 6
        cmp #DL_BTN_W - 1
        bne +
        lda #6
        sta cb_at
        ldx #0
        lda #C_TEXT
        jsr cb_line
+       lda dl_c                          ; left edge: white, x = 1, stopping
        bne +                             ; above the black bottom edge
        lda cb_half
        beq ++
        dec cb_to
+
+       lda dl_c
        bne +
        lda #1
        sta cb_at
        ldx #0
        lda #C_WHITE
        jsr cb_line
+       ; label glyph for this cell
        lda dl_c
        sec
        sbc cb_tx
        bcc _cbb_store
        cmp dl_t
        bcs _cbb_store
        tay
        lda (PTR2),y
        ldx #4                            ; top half: glyph lines 0..3 at 4..7
        ldy cb_half
        beq +
        ldx #$FC                          ; bottom half: lines 4..7 at 0..3
+       ldy cb_tcol
        jsr cb_glyph
_cbb_store:
        lda dl_c
        asl
        ora cb_half
        clc
        adc dl_k2
        jsr cb_store
        inc cb_half
        lda cb_half
        cmp #2
        bne _cbb_half_j
        inc dl_c
        lda dl_c
        cmp #DL_BTN_W
        bne _cbb_cell_j
        rts
_cbb_half_j:
        jmp _cbb_half
_cbb_cell_j:
        jmp _cbb_cell

; A = 0 left / 1 right half of a 1-row bevel box (16x8): panel face, white
; top + left, black bottom + right.
cb_bevel1:
        sta cb_half
        lda #C_PANEL
        jsr cb_fill
        lda #0
        sta cb_at
        sta cb_from
        lda #7
        sta cb_to
        ldx #1
        lda #C_WHITE
        jsr cb_line                       ; top
        lda #7
        sta cb_at
        ldx #1
        lda #C_TEXT
        jsr cb_line                       ; bottom
        lda #6
        sta cb_to
        lda cb_half
        bne +
        lda #0                            ; left: white x = 0
        sta cb_at
        ldx #0
        lda #C_WHITE
        jmp cb_line
+       lda #7                            ; right: black x = 7
        sta cb_at
        lda #0
        sta cb_from
        lda #7
        sta cb_to
        ldx #0
        lda #C_TEXT
        jmp cb_line

; A = offset of a line in dl_frame_tab (horizontal?, at, from, to): draw it
; in C_FRAME.
cb_frame_line:
        tax
        lda dl_frame_tab+1,x
        sta cb_at
        lda dl_frame_tab+2,x
        sta cb_from
        lda dl_frame_tab+3,x
        sta cb_to
        lda dl_frame_tab,x
        tax
        lda #C_FRAME
        jmp cb_line

; A = colour: fill cb_buf.
cb_fill:
        ldx #63
-       sta cb_buf,x
        dex
        bpl -
        rts

; Line in colour A: X = 1 horizontal (y = cb_at, x = cb_from..cb_to),
; X = 0 vertical (x = cb_at, y = cb_from..cb_to).
cb_line:
        sta cb_col
        ldy cb_from
-       cpx #0
        beq +
        lda cb_at                         ; horizontal: index = at*8 + y
        asl
        asl
        asl
        sty dl_t2
        clc
        adc dl_t2
        bra ++
+       tya                               ; vertical: index = y*8 + at
        asl
        asl
        asl
        clc
        adc cb_at
+       phx
        tax
        lda cb_col
        sta cb_buf,x
        plx
        cpy cb_to
        beq +
        iny
        bra -
+       rts

; 1-bit pattern (8 bytes at dl_pats + X) in colour A over cb_buf.
cb_pattern:
        sta cb_col
        ldy #0                            ; cb_buf index
-       lda dl_pats,x
        sta dl_t2
        inx
        lda #8
        sta dl_t
_cbp_bit:
        asl dl_t2
        bcc +
        lda cb_col
        sta cb_buf,y
+       iny
        dec dl_t
        bne _cbp_bit
        cpy #64
        bne -
        rts

; Glyph A (thin font) in colour Y over cb_buf, shifted down X lines (signed:
; 4 or -4; 0 = in place). Fetches the glyph's FCM bytes by DMA and treats
; THIN_FG pixels as ink.
cb_glyph:
        sty cb_col
        stx cb_dy
        sta dl_ra                         ; source = THIN_FONT_ADDR + A * 64
        lda #0
        sta dl_ra+1
        ldx #6
-       asl dl_ra
        rol dl_ra+1
        dex
        bne -
        clc
        lda dl_ra
        adc #<THIN_FONT_ADDR
        sta dl_dma_src
        lda dl_ra+1
        adc #>THIN_FONT_ADDR
        sta dl_dma_src+1
        lda #`THIN_FONT_ADDR
        adc #0
        sta dl_dma_src+2
        lda #<cb_gbuf
        sta dl_dma_dst
        lda #>cb_gbuf
        sta dl_dma_dst+1
        lda #0
        sta dl_dma_dst+2
        jsr dl_dma
        lda cb_dy                         ; byte offset = dy * 8
        asl
        asl
        asl
        sta cb_dy
        ldx #0
_cbg_px:
        lda cb_gbuf,x
        cmp #THIN_FG
        bne _cbg_next
        txa
        clc
        adc cb_dy
        bit cb_dy
        bmi +
        cmp #64                           ; shifted down: off the bottom?
        bcs _cbg_next
        bra ++
+       bcc _cbg_next                     ; shifted up: off the top
+       tay
        lda cb_col
        sta cb_buf,y
_cbg_next:
        inx
        cpx #64
        bne _cbg_px
        rts

; A = pool index: DMA cb_buf to DL_PHYS + A * 64.
cb_store:
        sta dl_ra
        lda #0
        sta dl_ra+1
        ldx #6
-       asl dl_ra
        rol dl_ra+1
        dex
        bne -
        clc
        lda dl_ra
        adc #<DL_PHYS
        sta dl_dma_dst
        lda dl_ra+1
        adc #>DL_PHYS
        sta dl_dma_dst+1
        lda #`DL_PHYS
        adc #0
        sta dl_dma_dst+2
        lda #<cb_buf
        sta dl_dma_src
        lda #>cb_buf
        sta dl_dma_src+1
        lda #0
        sta dl_dma_src+2
        ; fall through

; F018B copy of 64 bytes, chip RAM to chip RAM (both MB 0):
;   $80 src MB, $81 dst MB, $00 end of options, then the job: command (copy),
;   length, source addr + bank, destination addr + bank, sub-command, modulo.
dl_dma:
        lda #$00
        sta $D707
        .byte $80, $00
        .byte $81, $00
        .byte $00
        .byte $00                         ; copy
        .word 64
dl_dma_src:
        .word 0
        .byte 0                           ; source bank
dl_dma_dst:
        .word 0
        .byte 0                           ; destination bank
        .byte $00
        .word $0000
        rts

;=======================================================================================
; Data
;=======================================================================================
dl_str_title:   .text "Load City"
DL_STR_TITLE_LEN = * - dl_str_title
dl_str_load:    .text "Load"
DL_STR_LOAD_LEN = * - dl_str_load
dl_str_cancel:  .text "Cancel"
DL_STR_CANCEL_LEN = * - dl_str_cancel
dl_str_none:    .text "No saved cities"
DL_STR_NONE_LEN = * - dl_str_none
dl_str_err:     .text "Disk error"
DL_STR_ERR_LEN = * - dl_str_err
dl_msg_lo:      .byte <dl_str_none, <dl_str_err      ; by dl_err
dl_msg_hi:      .byte >dl_str_none, >dl_str_err
dl_msg_len:     .byte DL_STR_NONE_LEN, DL_STR_ERR_LEN
        .cerror DL_STR_NONE_LEN > DL_LIST_W || DL_STR_ERR_LEN > DL_LIST_W, "message wider than the list"
        .cerror DL_STR_LOAD_LEN > DL_BTN_W - 2 || DL_STR_CANCEL_LEN > DL_BTN_W - 2, "button label too long"

        .enc "none"
dl_dollar:      .byte $24                 ; "$"
DL_DOLLAR_LEN = * - dl_dollar
dl_sim_ext:     .byte $2E, $53, $49, $4D  ; ".SIM" (PETSCII)

dl_btn_col:     .byte DL_LOAD_COL, DL_CANCEL_COL
dl_btn_k:       .byte DL_K_BTN, DL_K_BTN + DL_BTN_W * 2

; List frame cells TL T TR L R BL B BR. The line runs 2 px outside the white
; area (x / y = 5 on the top / left, 2 on the bottom / right). Per cell: white
; x0, x1, y0, y1; then two lines (horizontal?, at, from, to).
dl_frame_tab:
        .byte 6, 7, 6, 7,   1, 5, 5, 7,   0, 5, 5, 7     ; TL
        .byte 0, 7, 6, 7,   1, 5, 0, 7,   1, 5, 0, 7     ; T
        .byte 0, 1, 6, 7,   1, 5, 0, 2,   0, 2, 5, 7     ; TR
        .byte 6, 7, 0, 7,   0, 5, 0, 7,   0, 5, 0, 7     ; L
        .byte 0, 1, 0, 7,   0, 2, 0, 7,   0, 2, 0, 7     ; R
        .byte 6, 7, 0, 1,   1, 2, 5, 7,   0, 5, 0, 2     ; BL
        .byte 0, 7, 0, 1,   1, 2, 0, 7,   1, 2, 0, 7     ; B
        .byte 0, 1, 0, 1,   1, 2, 0, 2,   0, 2, 0, 2     ; BR

; Arrow triangles, halves of a 16-pixel-wide button (offsets into dl_pats).
dl_arrow_pat:   .byte 0, 8, 16, 24
dl_pats:
        .byte $00, $00, $01, $03, $07, $0F, $00, $00     ; up, left half
        .byte $00, $00, $80, $C0, $E0, $F0, $00, $00     ; up, right half
        .byte $00, $00, $0F, $07, $03, $01, $00, $00     ; down, left half
        .byte $00, $00, $F0, $E0, $C0, $80, $00, $00     ; down, right half

dl_pl:          .byte DL_POP_L * 2            ; popup's first physical column

; State / scratch
dl_count:       .byte 0
dl_top:         .byte 0
dl_sel:         .byte 0
dl_maxtop:      .byte 0
dl_thumb:       .byte 0
dl_err:         .byte 0
dl_exit:        .byte 0
dl_frame:       .byte 0
dl_last_click:  .byte $80
dl_pc:          .byte 0
dl_pr:          .byte 0
dl_r:           .byte 0
dl_c:           .byte 0
dl_b:           .byte 0
dl_g:           .byte 0
dl_i:           .byte 0
dl_k:           .byte 0
dl_k2:          .byte 0
dl_t:           .byte 0
dl_t2:          .byte 0
dl_fi:          .byte 0
dl_y:           .byte 0
dl_set:         .byte 0
dl_swapped:     .byte 0
dl_acc:         .word 0
dl_ra:          .word 0
dl_eof:         .byte 0
dl_byte:        .byte 0
dl_b0:          .byte 0
dl_b1:          .byte 0
dl_hdr:         .byte 0
dl_lines:       .byte 0
dl_q:           .byte 0
dl_nlen:        .byte 0
dl_nbuf:        .fill 16, 0
cb_col:         .byte 0
cb_tcol:        .byte 0
cb_at:          .byte 0
cb_from:        .byte 0
cb_to:          .byte 0
cb_dy:          .byte 0
cb_half:        .byte 0
cb_tx:          .byte 0
cb_buf:         .fill 64, 0
cb_gbuf:        .fill 64, 0
dl_ord:         .fill DL_MAX, 0
dl_names:       .fill DL_MAX * DL_REC, 0

        .cerror * > OVR_WINDOW_ADDR + OVR_WINDOW_SIZE, "ovr-loaddlg overflows the overlay window"
