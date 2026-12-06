;=======================================================================================
; Disk-options overlay (PRG, compiles to $A000).
;
; Single overlay behind one folder button. The overlay drives its own modal loop, walking
; the player through a small state machine:
;
;   STATE_MENU            -- "Disk Options" panel: New City / Load / Save /
;                            Cancel (Load and New City close and ask the main
;                            loop for ovr-loaddlg / ovr-newcity via ui_request)
;   STATE_SAVE_FILENAME   -- "Save City" panel, filename input (prefilled from
;                            current_city_filename) + OK/Cancel
;   STATE_SAVE_CONFIRM    -- "File exists. Replace?" + OK/Cancel
;   STATE_RESULT          -- "City Saved." / "Loaded." / "Load Error." + OK
;
; Save flow:
;   menu Save -> SAVE_FILENAME -> [check_file_exists]
;                                 +--exists--> SAVE_CONFIRM (OK: scratch+save;
;                                 |                          Cancel: back to filename)
;                                 +--missing-> save immediately
;                                 +-> RESULT(saved) -> close
;
; Load flow:
;   menu Load -> close, ovr-loaddlg lists the *.SIM files -> its Load asks for
;   a DAL_PLAYER auto-load (odv_auto_load) -> [open + read] -> RESULT(loaded /
;   error) -> close
;
; Player cities are SEQ files "<NAME>.SIM": odv_copy_filename appends ".SIM"
; to the typed / listed NAME (max ODV_FILENAME_MAX = 12, so 16 with the
; suffix, the CBM limit). Scenario loads (DAL_SCENARIO) use the exact name.
;
; Save / load file format, version 2 (SAVE_VERSION, lowram.asm). Only this
; version loads; any other version byte is a Load Error:
;   16  header (magic "MEGASIM\0" + version + industrial tax rate +
;       road / police / fire funding % + difficulty + random
;       disasters on/off + 1 reserved)
;    4  funds
;    3  clock (sim_month, sim_year_lo, sim_year_hi)
;    1  plant_origin_count
;   32  plant_origin_x[32]
;   32  plant_origin_y[32]
;   32  plant_origin_struct[32]
;   32  plant_origin_years_left[32]
;    1  sim_speed
;    1+255*5  residential registry (count + org_x/y, pop_lo/hi, rand)
;    1+255*5  commercial registry  (count + org_x/y, dev_lo/hi, rand)
;    1+255*5  industrial registry  (count + org_x/y, dev_lo/hi, rand)
;    1+128*2  police registry      (count + org_x/y)
;    1+128*2  firestation registry (count + org_x/y)
;    2  finance tax rates          (residential, commercial)
;    4  finance_ytd_res_base
;    4  finance_ytd_com_base
;    4  finance_ytd_transport_expense
;    4  finance_ytd_police_expense
;    4  finance_ytd_fire_expense
;    4  finance_ytd_park_expense
;48000  map (CELL_COLS * CELL_ROWS bytes via chunked DMA <-> CHROUT/CHRIN);
;       building cells hold origin / body values (platform.asm BUILDING
;       LAYER); the side plane is not saved, ovr-sim2's fixup rebuilds it
;    9  scenario state (SCN_STATE_BYTES)
; 1346  graph history (HIST_BYTES)
;    7  eval_pop_year (3) + eval_score_last (2) + disaster_active +
;       disaster_pending
;  448  ovr-sim state (SIM_STATE_LEN: running fires, floods, tornado / monster)
;
; Existence check uses OPEN-for-read, one CHRIN, then reads KERNAL status
; byte $90. Non-zero ST after the first read = file not found (or some other
; read error, which we treat the same way for the purposes of "should I prompt
; to overwrite?").
;=======================================================================================

        .cpu "45gs02"

        .include "../../target/mega-simcity.lbl"

        * = OVR_WINDOW_ADDR

;---------------------------------------------------------------------------------------
; Constants
;---------------------------------------------------------------------------------------
ODV_FILENAME_MAX = CITY_FILENAME_MAX        ; 12, same as the main-game scratch
MAP_IO_SIZE      = CELL_COLS * CELL_ROWS    ; 48000

; Save/load helper macros so the long array-serialisation blocks stay readable.
; All operate on 8-bit-indexed arrays (length <= 256) and use X as the cursor.
; Channel 1 must already be the active CHROUT/CHRIN target.
SAVE_ARRAY .macro arr, len
        ldx #0
-       lda \arr, x
        jsr KERNAL_CHROUT
        inx
        cpx #\len
        bne -
.endmacro

LOAD_ARRAY .macro arr, len
        ldx #0
-       jsr KERNAL_CHRIN
        sta \arr, x
        inx
        cpx #\len
        bne -
.endmacro

; State machine codes (stored in odv_state).
STATE_MENU          = 0
                                ; 1 was the typed-name Load (now ovr-loaddlg)
STATE_SAVE_FILENAME = 2
STATE_SAVE_CONFIRM  = 3
STATE_RESULT        = 4

; RESULT message indices (stored in odv_result_msg). Each one picks a string
; that gets stamped on the result panel.
RESULT_SAVED      = 0
RESULT_LOADED     = 1
RESULT_LOAD_ERROR = 2
RESULT_SAVE_ERROR = 3

; STATE_RESULT secondary disposition (stored in odv_result_kind), determines
; which title the result panel uses ("LOAD CITY" vs "SAVE CITY").
RESULT_KIND_LOAD = 0
RESULT_KIND_SAVE = 1

; Menu: four navy buttons (ui_bar), two rows each, stacked from popup-local
; row ODV_MENU_ROW0: Start A New City, Load City, Save City, Cancel.
ODV_MENU_ROW0     = 3
ODV_MENU_COL      = 3        ; logical cells
ODV_MENU_W        = 14

; Filename / confirm states: two buttons on rows ODV_FN_BTN_ROW..+1 (cells,
; popup-local, logical).
ODV_FN_OK_COL     = 3        ; "Save" / "Replace"
ODV_FN_OK_W       = 6
ODV_FN_CANCEL_COL = 11       ; "Cancel"
ODV_FN_CANCEL_W   = 6
ODV_FN_BTN_ROW    = 8
ODV_FN_FIELD_COL  = 4        ; physical: the filename field
ODV_FN_FIELD_ROW  = 5

;=======================================================================================
; Entry point
;=======================================================================================
ovr_disk_main:
        ; Start in MENU state. odv_enter_state sets up the popup geometry,
        ; opens the panel, and draws state-specific content.
        lda #STATE_MENU
        sta odv_state
        lda disk_auto_load                ; scenario picker: load, no menu
        beq +
        jsr odv_auto_load
        bcc +                             ; failed: show the error result
        rts
+       lda #0
        sta odv_exit_flag
        jsr odv_enter_state

        ; Drain a stale keystroke from the toolbar click so the first frame
        ; of our modal loop doesn't see it.
        lda #0
        sta MEGA_KEYQUEUE

_odv_loop:
        jsr wait_frame
        jsr mouse_poll
        jsr mouse_position_pointer_sprite

        ; Process input by state. The dispatch may transition state (set
        ; odv_state_changed) or request exit (set odv_exit_flag).
        jsr odv_dispatch_input

        lda odv_state_changed
        beq _odv_check_exit
        lda #0
        sta odv_state_changed
        jsr odv_enter_state
_odv_check_exit:
        lda odv_exit_flag
        beq _odv_loop

        jsr overlay_close
        rts

;=======================================================================================
; State enter -- runs once per state transition. Closes the current popup,
; sets new geometry, opens it, and stamps the state-specific content.
;=======================================================================================
odv_enter_state:
        jsr overlay_close                 ; close any prior popup (no-op if first)
        lda odv_state
        cmp #STATE_MENU
        beq odv_menu_enter
        cmp #STATE_SAVE_FILENAME
        beq odv_save_fn_enter
        cmp #STATE_SAVE_CONFIRM
        beq odv_save_confirm_enter
        ; STATE_RESULT (fall through)
        jmp odv_result_enter

;---------------------------------------------------------------------------------------
; MENU state: four buttons (Start A New City / Load City / Save City / Cancel).
;---------------------------------------------------------------------------------------
odv_menu_enter:
        jsr odv_set_uniform_geometry
        lda #<odv_title_disk
        ldx #>odv_title_disk
        ldy #odv_title_disk_len
        jsr overlay_open
        ; This state has its own buttons: paint the panel over the framework's OK.
        jsr odv_blank_ok
        ldx #0
-       stx odv_draw_idx
        lda odv_menu_lo,x
        ldy odv_menu_hi,x
        pha
        lda odv_menu_len,x
        tax
        pla
        jsr odv_set_label
        lda odv_draw_idx
        asl
        adc #ODV_MENU_ROW0
        tay
        ldx #ODV_MENU_COL
        lda #ODV_MENU_W
        jsr odv_button
        ldx odv_draw_idx
        inx
        cpx #4
        bne -
        rts

;---------------------------------------------------------------------------------------
; SAVE_FILENAME state.
;---------------------------------------------------------------------------------------
odv_save_fn_enter:
        ; Pre-populate from current_city_filename if non-empty.
        lda current_city_filename_len
        sta odv_filename_len
        beq _odv_save_fn_no_copy
        ldx #0
_odv_save_fn_copy:
        lda current_city_filename,x
        sta odv_filename_buf,x
        inx
        cpx current_city_filename_len
        bne _odv_save_fn_copy
_odv_save_fn_no_copy:
        jsr odv_set_uniform_geometry
        lda #<odv_title_save
        ldx #>odv_title_save
        ldy #odv_title_save_len
        jsr overlay_open
        jsr odv_blank_ok
        lda #<odv_msg_file
        ldx #>odv_msg_file
        ldy #odv_msg_file_len
        jsr odv_set_msg
        lda #ST_PANEL_NAVY
        sta text_style
        lda #3
        ldx #ODV_FN_FIELD_COL
        jsr odv_print_at
        jsr odv_draw_filename
        lda #<odv_label_save
        ldy #>odv_label_save
        ldx #odv_label_save_len
        jmp odv_draw_ok_cancel

;---------------------------------------------------------------------------------------
; SAVE_CONFIRM state: prompt to replace an existing file.
;---------------------------------------------------------------------------------------
odv_save_confirm_enter:
        jsr odv_set_uniform_geometry
        lda #<odv_title_save
        ldx #>odv_title_save
        ldy #odv_title_save_len
        jsr overlay_open
        jsr odv_blank_ok
        lda #<odv_msg_exists
        ldx #>odv_msg_exists
        ldy #odv_msg_exists_len
        jsr odv_set_msg
        lda #3
        jsr odv_draw_centered_label
        lda #ST_PANEL_AMBER
        sta text_style
        lda #<odv_msg_replace
        ldx #>odv_msg_replace
        ldy #odv_msg_replace_len
        jsr odv_set_msg
        lda #5
        jsr odv_draw_centered_label
        lda #<odv_label_replace
        ldy #>odv_label_replace
        ldx #odv_label_replace_len
        jmp odv_draw_ok_cancel

;---------------------------------------------------------------------------------------
; RESULT state: one of "City saved.", "City loaded.", "Load error.", "Save
; error." + OK only (green for success, red for an error).
;---------------------------------------------------------------------------------------
odv_result_enter:
        jsr odv_set_uniform_geometry
        ; Pick title based on whether this was a load or save action.
        lda odv_result_kind
        bne _odv_res_save_title
        lda #<odv_title_load
        ldx #>odv_title_load
        ldy #odv_title_load_len
        bra _odv_res_open
_odv_res_save_title:
        lda #<odv_title_save
        ldx #>odv_title_save
        ldy #odv_title_save_len
_odv_res_open:
        jsr overlay_open
        ldx odv_result_msg              ; RESULT_SAVED / LOADED / LOAD_ERROR / SAVE_ERROR
        lda odv_res_style,x
        sta text_style
        lda odv_res_lo,x
        ldy odv_res_len,x
        pha
        lda odv_res_hi,x
        tax
        pla
        jsr odv_set_msg
        lda #4
        jmp odv_draw_centered_label
        ; The framework's OK button stays; that's the single click target.
odv_res_style:  .byte ST_PANEL_GREEN, ST_PANEL_GREEN, ST_PANEL_RED, ST_PANEL_RED
odv_res_lo:     .byte <odv_msg_saved, <odv_msg_loaded, <odv_msg_load_err, <odv_msg_save_err
odv_res_hi:     .byte >odv_msg_saved, >odv_msg_loaded, >odv_msg_load_err, >odv_msg_save_err
odv_res_len:    .byte odv_msg_saved_len, odv_msg_loaded_len, odv_msg_load_err_len, odv_msg_save_err_len
        .cerror RESULT_SAVED != 0 || RESULT_LOADED != 1 || RESULT_LOAD_ERROR != 2 || RESULT_SAVE_ERROR != 3, "odv_res_* order"
odv_menu_lo:    .byte <odv_label_new_city, <odv_label_load_city, <odv_label_save_city, <odv_label_cancel
odv_menu_hi:    .byte >odv_label_new_city, >odv_label_load_city, >odv_label_save_city, >odv_label_cancel
odv_menu_len:   .byte odv_label_new_city_len, odv_label_load_city_len, odv_label_save_city_len, odv_label_cancel_len

;=======================================================================================
; State input dispatch
;=======================================================================================
odv_dispatch_input:
        lda odv_state
        cmp #STATE_MENU
        beq odv_menu_input
        cmp #STATE_SAVE_FILENAME
        beq odv_fn_input
        cmp #STATE_SAVE_CONFIRM
        beq odv_confirm_input
        ; STATE_RESULT
        jmp odv_result_input

;---------------------------------------------------------------------------------------
; MENU input: the four buttons, top to bottom: New City, Load, Save, Cancel.
;---------------------------------------------------------------------------------------
odv_menu_input:
        lda mouse_left_click
        beq _odv_mi_done
        ; Convert mouse coords to popup-local cell coords.
        jsr odv_mouse_to_popup_cell      ; out: odv_click_col, odv_click_row, carry
        bcc _odv_mi_done
        ; Button = (row - ODV_MENU_ROW0) / 2: 0 New City, 1 Load, 2 Save, 3 Cancel.
        lda odv_click_col
        sec
        sbc #ODV_MENU_COL
        cmp #ODV_MENU_W
        bcs _odv_mi_done
        lda odv_click_row
        sec
        sbc #ODV_MENU_ROW0
        lsr
        beq _odv_mi_new
        cmp #1
        beq _odv_mi_load
        cmp #2
        beq _odv_mi_save
        cmp #3
        beq _odv_mi_cancel
_odv_mi_done:
        rts
_odv_mi_new:
        lda #UI_REQ_NEWCITY               ; lowram sim_tick_hook opens it
        sta ui_request
        bra _odv_mi_cancel
_odv_mi_load:
        lda #UI_REQ_LOADDLG               ; lowram sim_tick_hook opens the list
        sta ui_request
        bra _odv_mi_cancel
_odv_mi_save:
        jsr audio_click
        lda #STATE_SAVE_FILENAME
        sta odv_state
        lda #1
        sta odv_state_changed
        rts
_odv_mi_cancel:
        jsr audio_click
        lda #1
        sta odv_exit_flag
        rts

; Load current_city_filename with no menu. disk_auto_load = DAL_SCENARIO
; (ovr-scenario also set scn_pending): the exact name; carry set = loaded (no
; popup). DAL_PLAYER (ovr-loaddlg): NAME.SIM, keeps the name for the next save.
; Carry clear = RESULT state set ("Loaded" for a player city, or the error).
odv_auto_load:
        ldx disk_auto_load
        lda #0
        sta disk_auto_load
        cpx #DAL_PLAYER
        beq +
        sta odv_ext                       ; scenario files have no .SIM suffix
+       ldx current_city_filename_len
        stx odv_filename_len
        beq _odv_al_fail
        dex
-       lda current_city_filename,x
        sta odv_filename_buf,x
        dex
        bpl -
        jsr odv_do_load
        bne _odv_al_fail
        lda odv_ext
        bne _odv_al_player
        sta current_city_filename_len     ; a scenario file is not "your" city:
        sec                               ; SAVE asks for a new name
        rts
_odv_al_player:
        lda #RESULT_LOADED
        bra _odv_al_result
_odv_al_fail:
        lda #0
        sta scn_pending
        lda #RESULT_LOAD_ERROR
_odv_al_result:
        sta odv_result_msg
        lda #RESULT_KIND_LOAD
        sta odv_result_kind
        lda #STATE_RESULT
        sta odv_state
        clc
        rts

;---------------------------------------------------------------------------------------
; FILENAME input (SAVE): keyboard for filename edit, click OK/Cancel.
;---------------------------------------------------------------------------------------
odv_fn_input:
        ; Keyboard
        lda MEGA_KEYQUEUE
        beq _odv_fi_no_key
        sta odv_key
        lda #0
        sta MEGA_KEYQUEUE
        lda odv_key
        cmp #$0D                          ; CR -> OK
        beq _odv_fi_ok
        cmp #$1B                          ; ESC -> cancel
        beq _odv_fi_cancel
        cmp #$14                          ; CBM DEL
        beq _odv_fi_backspace
        cmp #$08                          ; ASCII BS
        beq _odv_fi_backspace
        jsr odv_try_append_key
_odv_fi_no_key:
        ; Mouse
        lda mouse_left_click
        beq _odv_fi_done
        jsr odv_mouse_to_popup_cell
        bcc _odv_fi_done
        lda odv_click_row
        sec
        sbc #ODV_FN_BTN_ROW
        cmp #2
        bcs _odv_fi_done
        ; Row matches. Column?
        lda odv_click_col
        cmp #ODV_FN_OK_COL
        bcc _odv_fi_done
        cmp #(ODV_FN_OK_COL + ODV_FN_OK_W)
        bcc _odv_fi_ok
        cmp #ODV_FN_CANCEL_COL
        bcc _odv_fi_done
        cmp #(ODV_FN_CANCEL_COL + ODV_FN_CANCEL_W)
        bcs _odv_fi_done
        ; fall through -> cancel
_odv_fi_cancel:
        jsr audio_click
        lda #STATE_MENU
        sta odv_state
        lda #1
        sta odv_state_changed
_odv_fi_done:
        rts
_odv_fi_backspace:
        ldx odv_filename_len
        beq _odv_fi_no_key
        dex
        stx odv_filename_len
        jsr odv_draw_filename
        bra _odv_fi_no_key
_odv_fi_ok:
        jsr audio_click
        lda odv_filename_len
        beq _odv_fi_done                  ; empty -> ignore
        ; Check for an existing file first.
        jsr odv_check_file_exists
        bcs _odv_fi_save_exists
        ; Doesn't exist -> save immediately.
        jsr odv_do_save
        bra _odv_fi_finish_save
_odv_fi_save_exists:
        lda #STATE_SAVE_CONFIRM
        sta odv_state
        lda #1
        sta odv_state_changed
        rts
_odv_fi_finish_save:
        cmp #0                            ; A from odv_do_save: 0 = ok
        bne odv_save_failed_result
        jsr odv_store_current_filename
        lda #RESULT_SAVED
        sta odv_result_msg
        lda #RESULT_KIND_SAVE
        sta odv_result_kind
        lda #STATE_RESULT
        sta odv_state
        lda #1
        sta odv_state_changed
        rts
odv_save_failed_result:
        ; Save failed (OPEN / CHKOUT error or the drive reported an error):
        ; say so instead of "City Saved", and keep the old current filename.
        lda #RESULT_SAVE_ERROR
        sta odv_result_msg
        lda #RESULT_KIND_SAVE
        sta odv_result_kind
        lda #STATE_RESULT
        sta odv_state
        lda #1
        sta odv_state_changed
        rts
;---------------------------------------------------------------------------------------
; CONFIRM input: OK -> scratch + save; Cancel -> back to filename input.
;---------------------------------------------------------------------------------------
odv_confirm_input:
        lda mouse_left_click
        beq _odv_ci_done
        jsr odv_mouse_to_popup_cell
        bcc _odv_ci_done
        lda odv_click_row
        sec
        sbc #ODV_FN_BTN_ROW
        cmp #2
        bcs _odv_ci_done
        lda odv_click_col
        cmp #ODV_FN_OK_COL
        bcc _odv_ci_done
        cmp #(ODV_FN_OK_COL + ODV_FN_OK_W)
        bcc _odv_ci_ok
        cmp #ODV_FN_CANCEL_COL
        bcc _odv_ci_done
        cmp #(ODV_FN_CANCEL_COL + ODV_FN_CANCEL_W)
        bcs _odv_ci_done
        ; -> CANCEL
        jsr audio_click
        lda #STATE_SAVE_FILENAME
        sta odv_state
        lda #1
        sta odv_state_changed
_odv_ci_done:
        rts
_odv_ci_ok:
        jsr audio_click
        jsr odv_scratch_file
        jsr odv_do_save
        cmp #0                            ; 0 = ok
        bne odv_save_failed_result
        jsr odv_store_current_filename
        lda #RESULT_SAVED
        sta odv_result_msg
        lda #RESULT_KIND_SAVE
        sta odv_result_kind
        lda #STATE_RESULT
        sta odv_state
        lda #1
        sta odv_state_changed
        rts

;---------------------------------------------------------------------------------------
; RESULT input: OK only. Use the framework's OK rectangle.
;---------------------------------------------------------------------------------------
odv_result_input:
        ; Enter key or click on the framework OK button = close.
        lda MEGA_KEYQUEUE
        cmp #$0D
        bne _odv_ri_check_mouse
        lda #0
        sta MEGA_KEYQUEUE
        bra _odv_ri_close
_odv_ri_check_mouse:
        lda mouse_left_click
        beq _odv_ri_done
        lda mouse_x+1
        bne _odv_ri_done
        lda mouse_x
        cmp popup_ok_x_pixel
        bcc _odv_ri_done
        cmp popup_ok_x_pixel_end
        bcs _odv_ri_done
        lda mouse_y
        cmp popup_ok_y_pixel
        bcc _odv_ri_done
        cmp popup_ok_y_pixel_end
        bcs _odv_ri_done
_odv_ri_close:
        jsr audio_click
        lda #1
        sta odv_exit_flag
_odv_ri_done:
        rts

;=======================================================================================
; KERNAL operations
;=======================================================================================

;---------------------------------------------------------------------------------------
; KERNAL disk entry points. Each opens the kio window (lowram.asm: boot $01 / $D030,
; KERNAL DDRs, IRQs on) around the real routine; kio_leave preserves A and C/Z/N, so
; callers see the same result registers as before.
;---------------------------------------------------------------------------------------
odv_check_file_exists:
        jsr kio_enter
        jsr odv_check_file_exists_io
        jmp kio_leave
odv_scratch_file:
        jsr kio_enter
        jsr odv_scratch_file_io
        jmp kio_leave
odv_do_save:
        jsr kio_enter
        jsr odv_do_save_io
        jmp kio_leave
odv_do_load:
        jsr kio_enter
        jsr odv_do_load_io
        jmp kio_leave
;---------------------------------------------------------------------------------------
; odv_check_file_exists: try to OPEN-for-read; check status byte $90 after a
; single CHRIN. Returns carry SET if file exists (and is readable), CLEAR if
; not. Always closes the channel before returning.
;---------------------------------------------------------------------------------------
odv_check_file_exists_io:
        jsr odv_build_read_name
        ; SETLFS 2, 8, 2
        lda #2
        ldx #8
        ldy #2
        jsr KERNAL_SETLFS
        ; SETBNK 0, 0
        lda #$00
        ldx #$00
        jsr KERNAL_SETBNK
        ; SETNAM
        lda odv_full_name_len
        ldx #<odv_full_name_buf
        ldy #>odv_full_name_buf
        jsr KERNAL_SETNAM
        jsr KERNAL_OPEN
        bcs _odv_cfe_not_exists
        ldx #2
        jsr KERNAL_CHKIN
        bcs _odv_cfe_close_not_exists
        jsr KERNAL_CHRIN                  ; read one byte to surface DOS error
        ; Status byte: $00 = clean read, anything else (especially the file-
        ; not-found pattern) = treat as missing.
        lda $90
        bne _odv_cfe_close_not_exists
        ; File exists.
        jsr KERNAL_CLRCHN
        lda #2
        jsr KERNAL_CLOSE
        sec
        rts
_odv_cfe_close_not_exists:
        jsr KERNAL_CLRCHN
        lda #2
        jsr KERNAL_CLOSE
_odv_cfe_not_exists:
        clc
        rts

;---------------------------------------------------------------------------------------
; odv_scratch_file: delete the file by sending "S0:<name>" over the DOS
; command channel (15). Silently ignores any error.
;---------------------------------------------------------------------------------------
odv_scratch_file_io:
        jsr odv_build_scratch_cmd
        lda #15
        ldx #8
        ldy #15
        jsr KERNAL_SETLFS
        lda #$00
        ldx #$00
        jsr KERNAL_SETBNK
        lda odv_scratch_len
        ldx #<odv_scratch_buf
        ldy #>odv_scratch_buf
        jsr KERNAL_SETNAM
        jsr KERNAL_OPEN
        lda #15
        jsr KERNAL_CLOSE
        rts

;---------------------------------------------------------------------------------------
; odv_do_save: write the current save file format.
; Returns A = 0 on success, non-zero on error: OPEN or CHKOUT failed, or the
; drive's error channel reports an error (code 20+, e.g. disk full / write
; protect) after the file is closed. Callers show "Save Error" on non-zero.
;---------------------------------------------------------------------------------------
odv_do_save_io:
        jsr odv_build_write_name
        lda #1
        ldx #8
        ldy #1
        jsr KERNAL_SETLFS
        lda #$00
        ldx #$00
        jsr KERNAL_SETBNK
        lda odv_full_name_len
        ldx #<odv_full_name_buf
        ldy #>odv_full_name_buf
        jsr KERNAL_SETNAM
        jsr KERNAL_OPEN
        bcs _odv_save_open_err
        ldx #1
        jsr KERNAL_CHKOUT
        bcs _odv_save_chkout_err
        ; --- 16-byte header (byte 9 = industrial tax rate, 10..12 = funding) ---
        lda #ODV_SAVE_VERSION
        sta odv_save_header+8
        lda finance_ind_tax_rate
        sta odv_save_header+9
        ldx #2
-       lda finance_fund_road,x
        sta odv_save_header+10,x
        dex
        bpl -
        lda game_difficulty
        sta odv_save_header+13
        lda disaster_auto
        sta odv_save_header+14
        ldx #0
_odv_save_hdr:
        lda odv_save_header,x
        jsr KERNAL_CHROUT
        inx
        cpx #16
        bne _odv_save_hdr
        ; --- body: registries, finance, clock (table-driven, odv_io_tab) ---
        lda #0
        jsr odv_io_body
        ; --- map (48000 bytes via chunked DMA -> CHROUT) ---
        lda #<MAP_IO_SIZE
        sta odv_remaining
        lda #>MAP_IO_SIZE
        sta odv_remaining+1
        lda #0
        sta odv_chunk_off
        sta odv_chunk_off+1
_odv_save_map_loop:
        lda odv_remaining
        ora odv_remaining+1
        beq _odv_save_trailer
        lda odv_remaining+1
        beq _odv_save_partial
        lda #0
        sta odv_chunk_size_lo
        lda #1
        sta odv_chunk_size_hi
        bra _odv_save_set_dma
_odv_save_partial:
        lda odv_remaining
        sta odv_chunk_size_lo
        lda #0
        sta odv_chunk_size_hi
_odv_save_set_dma:
        ; DMA Attic -> chunk_buf
        lda odv_chunk_size_lo
        sta odv_dma_size
        lda odv_chunk_size_hi
        sta odv_dma_size+1
        lda odv_chunk_off
        sta odv_dma_src
        lda odv_chunk_off+1
        sta odv_dma_src+1
        lda #ATTIC_MAP_BANK
        sta odv_dma_src_bank
        lda #ATTIC_MAP_MB
        sta odv_dma_src_mb
        lda #<odv_chunk_buf
        sta odv_dma_dst
        lda #>odv_chunk_buf
        sta odv_dma_dst+1
        lda #$00
        sta odv_dma_dst_bank
        sta odv_dma_dst_mb
        jsr odv_dma_run
        ; CHROUT the chunk
        ldx #0
        lda odv_chunk_size_hi
        bne _odv_save_chrout_full
_odv_save_chrout_short:
        lda odv_chunk_buf,x
        jsr KERNAL_CHROUT
        inx
        cpx odv_chunk_size_lo
        bne _odv_save_chrout_short
        bra _odv_save_advance
_odv_save_chrout_full:
        lda odv_chunk_buf,x
        jsr KERNAL_CHROUT
        inx
        bne _odv_save_chrout_full
_odv_save_advance:
        clc
        lda odv_chunk_off
        adc odv_chunk_size_lo
        sta odv_chunk_off
        lda odv_chunk_off+1
        adc odv_chunk_size_hi
        sta odv_chunk_off+1
        sec
        lda odv_remaining
        sbc odv_chunk_size_lo
        sta odv_remaining
        lda odv_remaining+1
        sbc odv_chunk_size_hi
        sta odv_remaining+1
        bra _odv_save_map_loop
_odv_save_trailer:
        lda #0                            ; scenario state + graph history
        jsr odv_trailer_io
        lda #0                            ; evaluation + disaster state
        jsr odv_trailer2_io
        lda #1
        jsr KERNAL_CLOSE
        jsr KERNAL_CLRCHN
        jmp odv_read_drive_status         ; A = 0 ok / 1 drive error
_odv_save_chkout_err:
        lda #1
        jsr KERNAL_CLOSE
        jsr KERNAL_CLRCHN
_odv_save_open_err:
        lda #1
        rts

;---------------------------------------------------------------------------------------
; odv_read_drive_status: read the first two digits of the drive's error channel
; (15). Codes 00-19 are not errors. Returns A = 0 ok, 1 error (or channel
; failure). Must run inside the kio window.
;---------------------------------------------------------------------------------------
odv_read_drive_status:
        lda #15
        ldx #8
        ldy #15
        jsr KERNAL_SETLFS
        lda #$00
        ldx #$00
        jsr KERNAL_SETBNK
        lda #0                            ; no command, just open the channel
        ldx #<odv_scratch_buf
        ldy #>odv_scratch_buf
        jsr KERNAL_SETNAM
        jsr KERNAL_OPEN
        bcs _odv_rds_fail_noclose
        ldx #15
        jsr KERNAL_CHKIN
        bcs _odv_rds_fail
        jsr KERNAL_READST                 ; no device: CHRIN would wait on the
        bmi _odv_rds_fail                 ; keyboard for ever (lib/kstream_tramp)
        jsr KERNAL_CHRIN                  ; tens digit, ASCII
        sta odv_tmp
        jsr KERNAL_CHRIN                  ; units digit (drain it)
        jsr KERNAL_CLRCHN
        lda #15
        jsr KERNAL_CLOSE
        lda odv_tmp
        cmp #'2'                          ; "00".."19" = ok
        bcs _odv_rds_err
        lda #0
        rts
_odv_rds_fail:
        jsr KERNAL_CLRCHN
        lda #15
        jsr KERNAL_CLOSE
_odv_rds_fail_noclose:
_odv_rds_err:
        lda #1
        rts

;---------------------------------------------------------------------------------------
; odv_do_load: read the save file. Returns A = 0 on success, non-zero on error.
;---------------------------------------------------------------------------------------
odv_do_load_io:
        jsr odv_build_read_name
        lda #1
        ldx #8
        ldy #2                            ; secondary 2 = read mode (CBM convention)
        jsr KERNAL_SETLFS
        lda #$00
        ldx #$00
        jsr KERNAL_SETBNK
        lda odv_full_name_len
        ldx #<odv_full_name_buf
        ldy #>odv_full_name_buf
        jsr KERNAL_SETNAM
        jsr KERNAL_OPEN
        bcs _odv_load_err_open
        ldx #1
        jsr KERNAL_CHKIN
        bcs _odv_load_err_close
        ; --- 16-byte header ---
        ldx #0
_odv_load_hdr:
        jsr KERNAL_CHRIN
        sta odv_save_header,x             ; reuse header buf for verify
        inx
        cpx #16
        bne _odv_load_hdr
        ; Magic check ("MEGASIM" in bytes 0..6).
        ldx #0
_odv_load_magic:
        lda odv_save_header,x
        cmp odv_magic_expected,x
        bne _odv_load_err_close
        inx
        cpx #7
        bne _odv_load_magic
        ; Version: only SAVE_VERSION (1) loads; anything else is a Load
        ; Error. The settings bytes are clamped against a damaged file.
        lda odv_save_header+8
        cmp #ODV_SAVE_VERSION
        beq +
        jmp _odv_load_err_close
+       sta load_fixup                    ; ovr-sim2 rebuilds the side plane
        lda odv_save_header+13
        cmp #DIFF_HARD+1
        bcc +
        lda #DIFF_MEDIUM
+       sta game_difficulty
        lda odv_save_header+14
        and #1
        sta disaster_auto
        ldx #2
-       lda odv_save_header+10,x
        cmp #FINANCE_FUND_FULL+1
        bcc +
        lda #FINANCE_FUND_FULL
+       sta finance_fund_road,x
        dex
        bpl -
        lda odv_save_header+9
        cmp #FINANCE_TAX_RATE_MAX+1
        bcc _odv_load_ind_rate
        lda #FINANCE_TAX_RATE_MAX
_odv_load_ind_rate:
        sta finance_ind_tax_rate
        ; --- body (same table as the save) ---
        lda #1
        jsr odv_io_body
        ; --- map (48000 bytes via CHRIN -> chunk_buf -> DMA to Attic) ---
        lda #<MAP_IO_SIZE
        sta odv_remaining
        lda #>MAP_IO_SIZE
        sta odv_remaining+1
        lda #0
        sta odv_chunk_off
        sta odv_chunk_off+1
_odv_load_map_loop:
        lda odv_remaining
        ora odv_remaining+1
        beq _odv_load_trailer
        lda odv_remaining+1
        beq _odv_load_partial
        lda #0
        sta odv_chunk_size_lo
        lda #1
        sta odv_chunk_size_hi
        bra _odv_load_fill
_odv_load_partial:
        lda odv_remaining
        sta odv_chunk_size_lo
        lda #0
        sta odv_chunk_size_hi
_odv_load_fill:
        ldx #0
        lda odv_chunk_size_hi
        bne _odv_load_fill_full
_odv_load_fill_short:
        jsr KERNAL_CHRIN
        sta odv_chunk_buf,x
        inx
        cpx odv_chunk_size_lo
        bne _odv_load_fill_short
        bra _odv_load_dma
_odv_load_fill_full:
        jsr KERNAL_CHRIN
        sta odv_chunk_buf,x
        inx
        bne _odv_load_fill_full
_odv_load_dma:
        ; DMA chunk_buf -> Attic at odv_chunk_off
        lda odv_chunk_size_lo
        sta odv_dma_size
        lda odv_chunk_size_hi
        sta odv_dma_size+1
        lda #<odv_chunk_buf
        sta odv_dma_src
        lda #>odv_chunk_buf
        sta odv_dma_src+1
        lda #$00
        sta odv_dma_src_bank
        sta odv_dma_src_mb
        lda odv_chunk_off
        sta odv_dma_dst
        lda odv_chunk_off+1
        sta odv_dma_dst+1
        lda #ATTIC_MAP_BANK
        sta odv_dma_dst_bank
        lda #ATTIC_MAP_MB
        sta odv_dma_dst_mb
        jsr odv_dma_run
        clc
        lda odv_chunk_off
        adc odv_chunk_size_lo
        sta odv_chunk_off
        lda odv_chunk_off+1
        adc odv_chunk_size_hi
        sta odv_chunk_off+1
        sec
        lda odv_remaining
        sbc odv_chunk_size_lo
        sta odv_remaining
        lda odv_remaining+1
        sbc odv_chunk_size_hi
        sta odv_remaining+1
        bra _odv_load_map_loop
_odv_load_trailer:
        lda #1                            ; scenario state + graph history
        jsr odv_trailer_io
        lda #1                            ; evaluation + running disasters
        jsr odv_trailer2_io
_odv_load_ok_close:
        lda #1
        jsr KERNAL_CLOSE
        jsr KERNAL_CLRCHN
        ; Disk I/O is done: close the kio window now (sei + game state) so the
        ; recompute passes below, which use KERNAL-range zero page such as
        ; POWER_STACK_PTR, never run with the KERNAL IRQ live. The wrapper's
        ; own kio_leave after we return is a harmless repeat.
        jsr kio_leave
        ; Re-sum the total population from the freshly-loaded zone_pop_*
        ; arrays and flag the readout so the next frame redraws it.
        jsr population_recompute_total
        lda #0                            ; ovr-sim keeps the lists just restored
        sta sim_reset_req
        sta month_phase              ; drop any half-done month end
        lda #1
        sta pop_display_dirty
        ; The traffic-level array in Attic still contains the previous
        ; session's data. Zero it so road animation paints plain roads on
        ; the first frame; the fix-up pass (load_fixup, lowram) recomputes it
        ; from the loaded registries through ovr-zones on the next frame.
        jsr traffic_init
        ; Mark display caches dirty so the gameplay screen repaints.
        lda #1
        sta funds_dirty
        sta clock_dirty
        jsr power_mark_dirty
        jsr render_mark_view_dirty
        ; Rebuild power now. The land-value / crime / pollution layers and
        ; the R/C/I meter are rebuilt on the next frame by the fix-up hook
        ; (ovr-zones ZN_AFTER_LOAD), after the traffic they depend on; one
        ; pass only, since land value feeds on last month's crime.
        jsr power_flush_if_dirty
        lda #0                            ; success
        rts
_odv_load_err_close:
        lda #1
        jsr KERNAL_CLOSE
        jsr KERNAL_CLRCHN
_odv_load_err_open:
        lda #1                            ; non-zero = error
        rts

;---------------------------------------------------------------------------------------
; odv_dma_run: enhanced DMA, params patched in the inline list by the caller.
;---------------------------------------------------------------------------------------
odv_dma_run:
        lda #$00
        sta $D707
        .byte $80
odv_dma_src_mb:
        .byte 0
        .byte $81
odv_dma_dst_mb:
        .byte 0
        .byte $00
        .byte $00                         ; job: copy
odv_dma_size:
        .word 0
odv_dma_src:
        .word 0
odv_dma_src_bank:
        .byte 0
odv_dma_dst:
        .word 0
odv_dma_dst_bank:
        .byte 0
        .byte $00
        .word $0000
        rts

;=======================================================================================
; Helpers: build filenames with the various CBM-DOS suffixes; mouse-cell
; conversion; label/filename drawing.
;=======================================================================================

;---------------------------------------------------------------------------------------
; Build "<name>,S,R" into odv_full_name_buf.
;---------------------------------------------------------------------------------------
odv_build_read_name:
        jsr odv_copy_filename
        ldx odv_full_name_len
        lda #$2C
        sta odv_full_name_buf,x
        inx
        lda #$53
        sta odv_full_name_buf,x
        inx
        lda #$2C
        sta odv_full_name_buf,x
        inx
        lda #$52
        sta odv_full_name_buf,x
        inx
        stx odv_full_name_len
        rts

;---------------------------------------------------------------------------------------
; Build "<name>,S,W" into odv_full_name_buf.
;---------------------------------------------------------------------------------------
odv_build_write_name:
        jsr odv_copy_filename
        ldx odv_full_name_len
        lda #$2C
        sta odv_full_name_buf,x
        inx
        lda #$53
        sta odv_full_name_buf,x
        inx
        lda #$2C
        sta odv_full_name_buf,x
        inx
        lda #$57
        sta odv_full_name_buf,x
        inx
        stx odv_full_name_len
        rts

;---------------------------------------------------------------------------------------
; Build "S0:<name>.SIM" into odv_scratch_buf.
;---------------------------------------------------------------------------------------
odv_build_scratch_cmd:
        lda #$53                          ; 'S'
        sta odv_scratch_buf+0
        lda #$30                          ; '0'
        sta odv_scratch_buf+1
        lda #$3A                          ; ':'
        sta odv_scratch_buf+2
        jsr odv_copy_filename
        ldx #0
_odv_bsc_copy:
        cpx odv_full_name_len
        bcs _odv_bsc_done
        lda odv_full_name_buf,x
        sta odv_scratch_buf+3,x
        inx
        bra _odv_bsc_copy
_odv_bsc_done:
        txa
        clc
        adc #3                            ; "S0:" prefix length
        sta odv_scratch_len
        rts

;---------------------------------------------------------------------------------------
; Copy odv_filename_buf -> odv_full_name_buf, plus ".SIM" unless this is a
; scenario load (odv_ext = 0); set odv_full_name_len.
;---------------------------------------------------------------------------------------
odv_copy_filename:
        ldx #0
_odv_cf_loop:
        cpx odv_filename_len
        bcs _odv_cf_done
        lda odv_filename_buf,x
        sta odv_full_name_buf,x
        inx
        bra _odv_cf_loop
_odv_cf_done:
        ldy odv_ext
        beq _odv_cf_len
        ldy #0
-       lda odv_sim_ext,y
        sta odv_full_name_buf,x
        inx
        iny
        cpy #4
        bne -
_odv_cf_len:
        stx odv_full_name_len
        rts
odv_sim_ext:    .byte $2E, $53, $49, $4D  ; ".SIM" (PETSCII)
odv_ext:        .byte 1                   ; 0 while loading a scenario file

;---------------------------------------------------------------------------------------
; Remember current filename on successful save / load.
;---------------------------------------------------------------------------------------
odv_store_current_filename:
        lda odv_filename_len
        sta current_city_filename_len
        ldx #0
_odv_scf_loop:
        cpx odv_filename_len
        bcs _odv_scf_done
        lda odv_filename_buf,x
        sta current_city_filename,x
        inx
        bra _odv_scf_loop
_odv_scf_done:
        rts

;---------------------------------------------------------------------------------------
; mouse_x/y -> popup-local cell coords. Returns carry SET if inside the popup,
; with odv_click_col / odv_click_row populated. Carry CLEAR if outside.
;---------------------------------------------------------------------------------------
odv_mouse_to_popup_cell:
        ; Reject off-screen X.
        lda mouse_x+1
        bne _odv_mtpc_no
        lda mouse_x
        lsr
        lsr
        lsr
        sec
        sbc popup_l
        bcc _odv_mtpc_no
        cmp popup_w
        bcs _odv_mtpc_no
        sta odv_click_col
        lda mouse_y
        lsr
        lsr
        lsr
        sec
        sbc popup_t
        bcc _odv_mtpc_no
        cmp popup_h
        bcs _odv_mtpc_no
        sta odv_click_row
        sec
        rts
_odv_mtpc_no:
        clc
        rts

;---------------------------------------------------------------------------------------
; Try to append a key (ASCII) to the filename: filter to A-Z, 0-9, '-',
; uppercase the letters. No '.': the file gets ".SIM" appended.
;---------------------------------------------------------------------------------------
odv_try_append_key:
        cmp #$61                          ; ASCII 'a'
        bcc _odv_tak_upper
        cmp #$7B
        bcs _odv_tak_other
        sec
        sbc #$20
        bra _odv_tak_accept
_odv_tak_upper:
        cmp #$41
        bcc _odv_tak_digit
        cmp #$5B
        bcc _odv_tak_accept
        bra _odv_tak_other
_odv_tak_digit:
        cmp #$30
        bcc _odv_tak_other
        cmp #$3A
        bcc _odv_tak_accept
_odv_tak_other:
        cmp #$2D
        beq _odv_tak_accept
        rts
_odv_tak_accept:
        ldx odv_filename_len
        cpx #ODV_FILENAME_MAX
        bcs _odv_tak_done
        sta odv_filename_buf,x
        inx
        stx odv_filename_len
        jsr odv_draw_filename
_odv_tak_done:
        rts

;---------------------------------------------------------------------------------------
; The filename field: a strip of ledger-paper cells on row ODV_FN_FIELD_ROW,
; the name in black and a caret after it. Filename bytes are A-Z, 0-9 or '-',
; which are their own screen codes: thin byte = ASCII | $80.
;---------------------------------------------------------------------------------------
odv_draw_filename:
        lda #ST_PAPER
        sta text_style
        lda #$FF                          ; cell 0 = a blank lead-in
        sta odv_draw_idx
_odv_df_loop:
        lda #$A0                          ; blank
        ldx odv_draw_idx
        bmi _odv_df_put
        cpx odv_filename_len
        bcc +
        bne _odv_df_put
        lda #$80 | TG_RULE1               ; the caret: a dark underline
        bra _odv_df_put
+       lda odv_filename_buf,x
        ora #$80
_odv_df_put:
        pha
        lda odv_draw_idx
        clc
        adc #ODV_FN_FIELD_COL + 1
        tax
        ldy #ODV_FN_FIELD_ROW
        pla
        jsr odv_text
        inc odv_draw_idx
        lda odv_draw_idx
        cmp #ODV_FILENAME_MAX + 2
        bne _odv_df_loop
        rts

; A = thin byte at popup-local physical column X, row Y (current text_style).
odv_text:
        pha
        txa
        clc
        adc odv_pl
        tax
        tya
        clc
        adc popup_t
        tay
        pla
        jmp text_put

;---------------------------------------------------------------------------------------
; Buttons. odv_set_label: A / Y = label lo / hi, X = length (ui_bar's ub_src /
; ub_len). odv_button: X = popup-local logical column, Y = popup-local row,
; A = width in logical cells: a navy ui_bar with the label in white.
;---------------------------------------------------------------------------------------
odv_set_label:
        sta ub_src
        sty ub_src+1
        stx ub_len
        rts
odv_button:
        asl
        pha
        lda #INK_WHITE
        sta ub_ink
        txa
        clc
        adc popup_l
        asl
        tax
        tya
        clc
        adc popup_t
        tay
        pla
        jmp ui_bar

; The filename / confirm states' two buttons: A / Y / X = the left button's
; label (lo / hi / length), then "Cancel".
odv_draw_ok_cancel:
        jsr odv_set_label
        ldx #ODV_FN_OK_COL
        ldy #ODV_FN_BTN_ROW
        lda #ODV_FN_OK_W
        jsr odv_button
        lda #<odv_label_cancel
        ldy #>odv_label_cancel
        ldx #odv_label_cancel_len
        jsr odv_set_label
        ldx #ODV_FN_CANCEL_COL
        ldy #ODV_FN_BTN_ROW
        lda #ODV_FN_CANCEL_W
        jmp odv_button

;---------------------------------------------------------------------------------------
; Set the unified popup geometry every state uses (20 wide x 12 tall, centred
; horizontally on the 40-col screen, anchored at row 8). Keeps the panel a
; consistent size as the state machine walks the player through menu -> input
; -> confirm -> result so the visible window doesn't jump around.
;---------------------------------------------------------------------------------------
odv_set_uniform_geometry:
        lda #20
        sta popup_w
        lda #12
        sta popup_h
        lda #10
        sta popup_l
        asl
        sta odv_pl
        lda #8
        sta popup_t
        rts

;---------------------------------------------------------------------------------------
; Stamp UI_TILE_PANEL across the popup_ok rectangle (POPUP_OK_W cols x
; POPUP_OK_H rows). Used to erase the framework's OK chrome on states that
; have their own buttons (MENU, FILENAME, CONFIRM).
;---------------------------------------------------------------------------------------
odv_blank_ok:
        lda #0
        sta odv_tmp                       ; row offset
_odv_blank_row:
        lda #0
        sta odv_tmp+1                     ; col offset
_odv_blank_col:
        lda #UI_TILE_PANEL
        pha
        lda odv_tmp+1
        clc
        adc popup_ok_col
        tax
        lda odv_tmp
        clc
        adc popup_ok_row
        tay
        pla
        jsr set_fcm_char
        inc odv_tmp+1
        lda odv_tmp+1
        cmp #POPUP_OK_W
        bne _odv_blank_col
        inc odv_tmp
        lda odv_tmp
        cmp #POPUP_OK_H
        bne _odv_blank_row
        rts

;---------------------------------------------------------------------------------------
; Messages: odv_set_msg (A / X / Y = lo / hi / length), then
; odv_draw_centered_label (A = popup-local row) or odv_print_at (A = row,
; X = popup-local physical column), in the current text_style.
;---------------------------------------------------------------------------------------
odv_set_msg:
        sta odv_dcl_lo
        stx odv_dcl_hi
        sty odv_dcl_len
        rts
odv_draw_centered_label:
        tay
        lda popup_w
        asl
        sec
        sbc odv_dcl_len
        lsr
        tax
        tya
odv_print_at:
        sta odv_dcl_row
        stx odv_dcl_col
        lda #0
        sta odv_dcl_idx
_odv_dcl_loop:
        ldy odv_dcl_idx
        cpy odv_dcl_len
        bcs _odv_dcl_done
        lda odv_dcl_lo
        sta PTR2
        lda odv_dcl_hi
        sta PTR2+1
        lda (PTR2),y
        pha
        tya
        clc
        adc odv_dcl_col
        tax
        ldy odv_dcl_row
        pla
        jsr odv_text
        inc odv_dcl_idx
        bra _odv_dcl_loop
_odv_dcl_done:
        rts

;=======================================================================================
; Strings & data (thin text, src/shared/thin_enc.asm)
;=======================================================================================
        .include "../shared/thin_enc.asm"
        .enc "thin"
odv_title_disk:         .text "Disk"
odv_title_disk_len = * - odv_title_disk
odv_title_load:         .text "Load City"
odv_title_load_len = * - odv_title_load
odv_title_save:         .text "Save City"
odv_title_save_len = * - odv_title_save

odv_label_load_city:    .text "Load City"
odv_label_load_city_len = * - odv_label_load_city
odv_label_save_city:    .text "Save City"
odv_label_save_city_len = * - odv_label_save_city
odv_label_new_city:     .text "Start A New City"
odv_label_new_city_len = * - odv_label_new_city
odv_label_cancel:       .text "Cancel"
odv_label_cancel_len = * - odv_label_cancel
odv_label_save:         .text "Save"
odv_label_save_len = * - odv_label_save
odv_label_replace:      .text "Replace"
odv_label_replace_len = * - odv_label_replace

odv_msg_file:           .text "City name:"
odv_msg_file_len = * - odv_msg_file
odv_msg_exists:         .text "A city with that name exists."
odv_msg_exists_len = * - odv_msg_exists
odv_msg_replace:        .text "Replace it?"
odv_msg_replace_len = * - odv_msg_replace
odv_msg_saved:          .text "City saved."
odv_msg_saved_len = * - odv_msg_saved
odv_msg_loaded:         .text "City loaded."
odv_msg_loaded_len = * - odv_msg_loaded
odv_msg_save_err:       .text "Save error."
odv_msg_save_err_len = * - odv_msg_save_err
odv_msg_load_err:       .text "Load error."
odv_msg_load_err_len = * - odv_msg_load_err
        .enc "none"
odv_pl:                 .byte 0           ; popup_l * 2

; 16-byte save file header. Version byte is at offset 8 ($06 written, $04..$06
; accepted); offset 9 holds the industrial tax rate and 10..12 the road /
; police / fire funding (patched before saving).

;---------------------------------------------------------------------------------------
; Save-file body (between the header and the map), one entry per field:
; .word address, .byte length. Shared by save (A = 0, CHROUT) and load
; (A = 1, CHRIN) so the two can never drift apart.
;---------------------------------------------------------------------------------------
IO .macro addr, len
        .word \addr
        .byte \len
.endmacro
odv_io_tab:
        #IO funds, 4
        #IO sim_month, 1
        #IO sim_year, 2
        #IO plant_origin_count, 1
        #IO plant_origin_x, PLANT_MAX
        #IO plant_origin_y, PLANT_MAX
        #IO plant_origin_struct, PLANT_MAX
        #IO plant_origin_years_left, PLANT_MAX
        #IO sim_speed, 1
        #IO zone_org_count, 1
        #IO zone_org_x_arr, ZONE_POP_MAX_COUNT
        #IO zone_org_y_arr, ZONE_POP_MAX_COUNT
        #IO zone_pop_lo_arr, ZONE_POP_MAX_COUNT
        #IO zone_pop_hi_arr, ZONE_POP_MAX_COUNT
        #IO zone_rand_arr, ZONE_POP_MAX_COUNT
        #IO commercial_count, 1
        #IO commercial_org_x_arr, ZONE_POP_MAX_COUNT
        #IO commercial_org_y_arr, ZONE_POP_MAX_COUNT
        #IO commercial_dev_lo_arr, ZONE_POP_MAX_COUNT
        #IO commercial_dev_hi_arr, ZONE_POP_MAX_COUNT
        #IO commercial_rand_arr, ZONE_POP_MAX_COUNT
        #IO industrial_count, 1
        #IO industrial_org_x_arr, ZONE_POP_MAX_COUNT
        #IO industrial_org_y_arr, ZONE_POP_MAX_COUNT
        #IO industrial_dev_lo_arr, ZONE_POP_MAX_COUNT
        #IO industrial_dev_hi_arr, ZONE_POP_MAX_COUNT
        #IO industrial_rand_arr, ZONE_POP_MAX_COUNT
        #IO police_count, 1
        #IO police_org_x_arr, SERVICE_MAX_COUNT
        #IO police_org_y_arr, SERVICE_MAX_COUNT
        #IO firestation_count, 1
        #IO firestation_org_x_arr, SERVICE_MAX_COUNT
        #IO firestation_org_y_arr, SERVICE_MAX_COUNT
        #IO finance_res_tax_rate, 1
        #IO finance_com_tax_rate, 1
        #IO finance_ytd_res_base, 4
        #IO finance_ytd_com_base, 4
        #IO finance_ytd_transport_expense, 4
        #IO finance_ytd_police_expense, 4
        #IO finance_ytd_fire_expense, 4
        #IO finance_ytd_park_expense, 4
        .byte 0, 0, 0

; A = 0: write every odv_io_tab field with CHROUT; A = 1: read them with CHRIN.
odv_io_body:
        sta odv_io_mode
        lda #0
        sta odv_io_i
_oib_next:
        ldy odv_io_i
        lda odv_io_tab+2,y
        beq _oib_done
        sta odv_io_len
        lda odv_io_tab,y
        sta _oib_ld+1
        sta _oib_st+1
        lda odv_io_tab+1,y
        sta _oib_ld+2
        sta _oib_st+2
        iny
        iny
        iny
        sty odv_io_i
        ldx #0
_oib_byte:
        lda odv_io_mode
        bne _oib_load
_oib_ld:
        lda $FFFF,x
        jsr KERNAL_CHROUT
        bra _oib_adv
_oib_load:
        jsr KERNAL_CHRIN
_oib_st:
        sta $FFFF,x
_oib_adv:
        inx
        cpx odv_io_len
        bne _oib_byte
        bra _oib_next
_oib_done:
        rts
odv_io_mode:    .byte 0
odv_io_i:       .byte 0
odv_io_len:     .byte 0

;---------------------------------------------------------------------------------------
; Trailer after the map: SCN_STATE_BYTES of scenario state, then the graph
; history (HIST_BYTES) straight from/to ovr-sim2's Attic slot. A = 0 save
; (CHROUT), 1 load (CHRIN).
;---------------------------------------------------------------------------------------
ODV_HIST_ATTIC = ATTIC_OVR_SIM2_ADDR + SIM2_HIST_ADDR - OVR_WINDOW_ADDR
odv_trailer_io:
        sta odv_tr_mode
        ldx #0
_odv_tr_scn:
        lda odv_tr_mode
        bne +
        lda scn_state,x
        jsr KERNAL_CHROUT
        bra ++
+       jsr KERNAL_CHRIN
        sta scn_state,x
+       inx
        cpx #SCN_STATE_BYTES
        bne _odv_tr_scn
        lda #<HIST_BYTES
        sta odv_remaining
        lda #>HIST_BYTES
        sta odv_remaining+1
        lda #<ODV_HIST_ATTIC
        sta odv_chunk_off
        lda #>ODV_HIST_ATTIC
        sta odv_chunk_off+1
        ; fall through
;---------------------------------------------------------------------------------------
; odv_attic_stream: save (odv_tr_mode = 0, CHROUT) or load (1, CHRIN)
; odv_remaining bytes at odv_chunk_off in Attic MB ATTIC_OVR_SIM2_MB bank 0,
; 256 bytes at a time through odv_chunk_buf.
;---------------------------------------------------------------------------------------
odv_attic_stream:
_odv_tr_loop:
        ldy #1                            ; full chunk: 256 (size_lo 0)
        lda #0
        ldx odv_remaining+1
        bne +
        ldy #0
        lda odv_remaining
        bne +
        rts
+       sta odv_chunk_size_lo
        sty odv_chunk_size_hi
        sta odv_dma_size
        sty odv_dma_size+1
        lda odv_tr_mode
        bne _odv_tr_rd
        jsr odv_tr_dma_from_attic
        ldx #0
-       lda odv_chunk_buf,x
        jsr KERNAL_CHROUT
        inx
        cpx odv_chunk_size_lo
        bne -
        bra _odv_tr_adv
_odv_tr_rd:
        ldx #0
-       jsr KERNAL_CHRIN
        sta odv_chunk_buf,x
        inx
        cpx odv_chunk_size_lo
        bne -
        lda #<odv_chunk_buf
        sta odv_dma_src
        lda #>odv_chunk_buf
        sta odv_dma_src+1
        lda #0
        sta odv_dma_src_bank
        sta odv_dma_src_mb
        sta odv_dma_dst_bank
        lda odv_chunk_off
        sta odv_dma_dst
        lda odv_chunk_off+1
        sta odv_dma_dst+1
        lda #ATTIC_OVR_SIM2_MB
        sta odv_dma_dst_mb
        jsr odv_dma_run
_odv_tr_adv:
        clc
        lda odv_chunk_off
        adc odv_chunk_size_lo
        sta odv_chunk_off
        lda odv_chunk_off+1
        adc odv_chunk_size_hi
        sta odv_chunk_off+1
        sec
        lda odv_remaining
        sbc odv_chunk_size_lo
        sta odv_remaining
        lda odv_remaining+1
        sbc odv_chunk_size_hi
        sta odv_remaining+1
        bra _odv_tr_loop
odv_tr_dma_from_attic:
        lda odv_chunk_off
        sta odv_dma_src
        lda odv_chunk_off+1
        sta odv_dma_src+1
        lda #0
        sta odv_dma_src_bank
        sta odv_dma_dst_bank
        sta odv_dma_dst_mb
        lda #ATTIC_OVR_SIM2_MB
        sta odv_dma_src_mb
        lda #<odv_chunk_buf
        sta odv_dma_dst
        lda #>odv_chunk_buf
        sta odv_dma_dst+1
        jmp odv_dma_run
odv_tr_mode:    .byte 0

;---------------------------------------------------------------------------------------
; Second trailer after that one: ODV_T2_BYTES resident bytes (eval_pop_year,
; eval_score_last, disaster_active, disaster_pending), then ovr-sim's
; persistent state block (SIM_STATE_LEN bytes from its Attic slot: fire /
; flood lists, tornado / monster, rng). A = 0 save, 1 load.
;---------------------------------------------------------------------------------------
ODV_SIM_STATE_ATTIC = ATTIC_OVR_SIM_ADDR + SIM_STATE_ADDR - OVR_WINDOW_ADDR
        .cerror ATTIC_OVR_SIM_MB != ATTIC_OVR_SIM2_MB || ATTIC_OVR_SIM_BANK != 0, "odv_attic_stream assumes ovr-sim and ovr-sim2 share MB / bank 0"
ODV_T2_BYTES = 7
odv_trailer2_io:
        sta odv_tr_mode
        bne _odv_t2_load
        ldx #2                            ; save: gather into odv_t2_buf
-       lda eval_pop_year,x
        sta odv_t2_buf,x
        dex
        bpl -
        lda eval_score_last
        sta odv_t2_buf+3
        lda eval_score_last+1
        sta odv_t2_buf+4
        lda disaster_active
        sta odv_t2_buf+5
        lda disaster_pending
        sta odv_t2_buf+6
        ldx #0
-       lda odv_t2_buf,x
        jsr KERNAL_CHROUT
        inx
        cpx #ODV_T2_BYTES
        bne -
        bra _odv_t2_state
_odv_t2_load:
        ldx #0
-       jsr KERNAL_CHRIN
        sta odv_t2_buf,x
        inx
        cpx #ODV_T2_BYTES
        bne -
        ldx #2
-       lda odv_t2_buf,x
        sta eval_pop_year,x
        dex
        bpl -
        lda odv_t2_buf+3
        sta eval_score_last
        lda odv_t2_buf+4
        sta eval_score_last+1
        lda odv_t2_buf+5
        sta disaster_active
        lda odv_t2_buf+6
        sta disaster_pending
_odv_t2_state:
        lda #<SIM_STATE_LEN
        sta odv_remaining
        lda #>SIM_STATE_LEN
        sta odv_remaining+1
        lda #<ODV_SIM_STATE_ATTIC
        sta odv_chunk_off
        lda #>ODV_SIM_STATE_ATTIC
        sta odv_chunk_off+1
        jmp odv_attic_stream
odv_t2_buf:     .fill ODV_T2_BYTES, 0

ODV_SAVE_VERSION = SAVE_VERSION     ; 1 (lowram.asm): the only version that loads
odv_save_header:
        .byte $4D, $45, $47, $41, $53, $49, $4D, $00, ODV_SAVE_VERSION, FINANCE_TAX_RATE_DEFAULT
        .byte FINANCE_FUND_FULL, FINANCE_FUND_FULL, FINANCE_FUND_FULL, DIFF_MEDIUM, $01, $00

odv_magic_expected:
        .byte $4D, $45, $47, $41, $53, $49, $4D

;---------------------------------------------------------------------------------------
; State / scratch
;---------------------------------------------------------------------------------------
odv_state:                  .byte 0
odv_state_changed:          .byte 0
odv_exit_flag:              .byte 0
odv_result_msg:             .byte 0       ; RESULT_* code
odv_result_kind:            .byte 0       ; RESULT_KIND_LOAD or _SAVE

odv_filename_buf:           .fill ODV_FILENAME_MAX, 0
odv_filename_len:           .byte 0

odv_full_name_buf:          .fill ODV_FILENAME_MAX + 8, 0     ; + ".SIM" + ",S,W"
odv_full_name_len:          .byte 0

odv_scratch_buf:            .fill ODV_FILENAME_MAX + 7, 0     ; "S0:" + name + ".SIM"
odv_scratch_len:            .byte 0

odv_key:                    .byte 0
odv_draw_idx:               .byte 0
odv_click_col:              .byte 0
odv_click_row:              .byte 0
odv_remaining:              .word 0
odv_chunk_off:              .word 0
odv_chunk_size_lo:          .byte 0
odv_chunk_size_hi:          .byte 0
odv_title_ptr:              .word 0
odv_title_len_save:         .byte 0
odv_tmp:                    .byte 0, 0
odv_tmp_ptr:                .word 0
odv_tmp_len:                .byte 0

odv_dcl_row:                .byte 0       ; centred-label scratch
odv_dcl_col:                .byte 0
odv_dcl_lo:                 .byte 0
odv_dcl_hi:                 .byte 0
odv_dcl_len:                .byte 0
odv_dcl_idx:                .byte 0

;=======================================================================================
; Chunk buffer at $AF00 -- last 256 bytes of the overlay window. Pad before it
; so the buffer is aligned and the overlay ends at exactly $B000 so the loader
; copies the full window.
;=======================================================================================
        .fill $AF00 - *, 0
odv_chunk_buf:
        .fill 256, 0

        .cerror * != $B000, "ovr-disk overlay must end at exactly $B000"
