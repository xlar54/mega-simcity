;=======================================================================================
; MEGA-City Tile Editor - edits an MCTS tileset (docs/TILESET_FORMAT.md): tiles of
; any size with IDs and names, and the palette, in one file. Not tied to this game.
;
; Standalone program. It uses the same FCM screen and 1351-style mouse reader as
; the main game, but keeps its own screen layout and sprite setup.
;
;   * left palette strip (click a swatch; the button under it edits the colour)
;   * title: "#<tile ID>  <name>  <width>x<height>", and the pixel-width switch
;   * right: every char of the tileset; clicking one selects the tile it is in
;   * grid: the selected tile, one cell per pixel; cursor keys move over a big one
;   * < > - + resize the tile, N adds a tile, R renames it, S saves (te_mcts.asm)
;
; Screen: 640x200 (H640, 80 physical columns) so all text is the thin ROM font.
; The layout is still planned on a 40x25 grid of "logical" cells, two physical
; cells each; the mouse and the sprites stay 320-based. The art shows two ways
; (te_wide, the W key or start-menu option 4); the file is the same either way:
;   wide  every pixel doubled, as this game shows its 320-style art (default):
;         the browser has 8 chars a row, the grid 3x3 chars
;   thin  one pixel per hi-res pixel, as a 640 game would show it: the browser
;         has 16 chars a row, the grid 6x3 chars
; M (or a click on the title's tile ID) steps through three layouts
; (te_layout): the browser; a wide grid (4x3 chars wide, 8x3 thin) with only
; the tile ID on the right; and a preview of the whole tile as built on the
; right, the grid taking the room left. The up/down view buttons sit just
; right of the grid.
; Display memory (bank 5, see TE_THIN_ADDR..): the editor's own chars, their
; doubled copies, the thin font and the doubled browser page. The tileset's
; chars keep all of bank 4 (CHAR_DATA, 1024 chars). Loading a file stages it in
; bank 5, so te_build_chars runs again every time the editor screen comes back.
;=======================================================================================

        .cpu "45gs02"
HIRES   = 0                     ; fcm_core's 320 code paths; the editor sets up 640 itself
        .include "platform.asm"

;=======================================================================================
; BASIC stub - BANK 0 : SYS 8210 ($2012)
;=======================================================================================

        * = $2001

        .word (+), 2026
        .byte $fe, $02, $30
        .byte ':'
        .byte $9e
        .text "8210"
        .byte 0
+       .word 0

        * = $2012

;=======================================================================================
; Editor constants.
;=======================================================================================

TE_GRID_X               = 4
TE_GRID_Y               = 1
TE_GRID_MIN_W           = 8
TE_GRID_MIN_H           = 8
TE_GRID_MAX_W           = 32
TE_GRID_MAX_H           = 32
TE_GRID_SCREEN_W        = 24
TE_GRID_SCREEN_H        = 24
TE_GRID_START_W         = 8
TE_GRID_START_H         = 8

TE_PALETTE_X            = 1
TE_PALETTE_BUTTON_Y     = 1
TE_PALETTE_Y            = 2
TE_PALETTE_H            = 16
TE_PALETTE_PAGE_STEP    = 16
TE_PALETTE_MAX_BASE     = 240
TE_PALETTE_FILE_SIZE    = 768
TE_PALETTE_EDIT_Y       = 23

TE_PAL_SLIDER_X         = 4
TE_PAL_SLIDER_W         = 16
TE_PAL_R_ROW            = 4
TE_PAL_G_ROW            = 7
TE_PAL_B_ROW            = 10
TE_PAL_VALUE_X          = 22
TE_PAL_PREVIEW_X        = 28
TE_PAL_PREVIEW_Y        = 4
TE_PAL_PREVIEW_SIZE     = 4
TE_PAL_EXIT_Y           = 23

TE_BROWSER_CTRL_X       = 30
TE_BROWSER_CTRL_Y       = 0
TE_BROWSER_X            = 32
TE_BROWSER_Y            = 1
TE_BROWSER_W            = 8            ; logical cells (8 chars wide, 16 thin)
TE_BROWSER_H            = 24
TE_BROWSER_PAGE_WIDE    = 8 * TE_BROWSER_H
TE_BROWSER_PAGE_THIN    = 16 * TE_BROWSER_H

; The tileset owns all of CHAR_DATA (bank 4): chars 0..1023.
TE_TILESET_LOAD_SIZE    = 1024 * 64
TE_EXPORT_MAX_CHAR      = 1023

; The editor's own chars are "slots" in bank 5, never tileset chars: each is
; stored once as drawn (TE_ECH_ADDR, for the thin grid) and once doubled
; (TE_EDBL_ADDR, everything else). te_set_editor_char draws a doubled one.
TE_GRID_SLOTS           = 41          ; distinct colours the grid can show at once (fills 64 slots)
TE_CHAR_SOLID_BASE      = 0           ; 16 palette swatches
TE_CHAR_GRID_BASE       = 16          ; TE_GRID_SLOTS grid colours
TE_UI                   = TE_CHAR_GRID_BASE + TE_GRID_SLOTS
TE_CHAR_PANEL           = TE_UI + 0
TE_CHAR_FRAME           = TE_UI + 1
TE_CHAR_TEXT_BG         = TE_UI + 2
TE_CHAR_PAGE_UP         = TE_UI + 3
TE_CHAR_PAGE_DOWN       = TE_UI + 4
TE_CHAR_VIEW_LEFT       = TE_UI + 5   ; grid view scroll buttons (up/down reuse PAGE_UP/DOWN)
TE_CHAR_VIEW_RIGHT      = TE_UI + 6
TE_ECH_COUNT            = TE_UI + 7

; Bank 5 display memory. Screen code = address / 64.
TE_THIN_ADDR            = $50000      ; 128 ROM glyphs, black on white (text bars)
TE_THIN_CODE            = TE_THIN_ADDR / 64             ; $1400
TE_ECH_ADDR             = $52000      ; editor chars as drawn, 64 bytes each
TE_ECH_CODE             = TE_ECH_ADDR / 64              ; $1480
TE_EDBL_ADDR            = $54000      ; editor chars doubled, 128 bytes each
TE_EDBL_CODE            = TE_EDBL_ADDR / 64             ; $1500
TE_THINP_ADDR           = $56000      ; 128 ROM glyphs, black on the panel grey
TE_THINP_CODE           = TE_THINP_ADDR / 64            ; $1580
TE_BDBL_ADDR            = $58000      ; the browser page doubled (wide), 128 bytes each
TE_BDBL_CODE            = TE_BDBL_ADDR / 64             ; $1600
TE_INK                  = $00         ; text colours (palette entries)
TE_PAPER                = $0F
TE_PANEL_GREY           = $0C
        .cerror TE_ECH_COUNT > 64, "editor chars overflow their bank-5 blocks"
        .cerror TE_ECH_ADDR + TE_ECH_COUNT * 64 > TE_EDBL_ADDR || TE_EDBL_ADDR + TE_ECH_COUNT * 128 > TE_THINP_ADDR, "editor char blocks overlap"
        .cerror TE_BDBL_ADDR + 256 * 128 > $60000, "doubled browser page / preview runs past bank 5"
        .cerror (TE_THIN_CODE & $FF) != 0 || (TE_EDBL_CODE & $FF) != 0 || (TE_BDBL_CODE & $FF) != 0 || (TE_ECH_CODE & $FF) != $80 || (TE_THINP_CODE & $FF) != $80, "code bases must sit where te_thin_put / te_set_editor_char expect"

; Grid view scroll buttons, shown only when the tile is bigger than the view:
; left/right on the title bar above the widest grid's right end (te_vlr_x),
; up/down just right of the grid as drawn (te_ud_x).
TE_VIEW_LR_Y            = 0
TE_VIEW_UD_Y            = TE_GRID_Y

; Layouts (te_layout; M or a click on the title's tile ID moves to the next):
;   browser   every char of the tileset on the right (te_draw_browser)
;   wide      the right panel shrinks to the tile ID at logical 37..39 and the
;             grid may run to 35
;   preview   the whole tile, as built, on the right (te_draw_preview); the
;             grid gets what room is left
TE_LAYOUT_BROWSER       = 0
TE_LAYOUT_WIDE          = 1
TE_LAYOUT_PREVIEW       = 2
TE_LAYOUT_COUNT         = 3
TE_GRID_SCREEN_W_C      = 32
TE_PANEL_X              = TE_GRID_X + TE_GRID_SCREEN_W_C + 1
        .cerror TE_PANEL_X != 37, "the side panel's 6 physical cells must fit #<id>"

; Title bar, in physical columns (thin text), and the pixel-width switch.
TE_TITLE_ID_X           = 1
TE_TITLE_NAME_X         = 9
TE_TITLE_SIZE_X         = 21
TE_PIX_X                = 15          ; logical cells 15..20: "Pixels: wide"
TE_PIX_W                = 6

TE_FILENAME_MAX         = 32

;=======================================================================================
; Small local macros.
;=======================================================================================

LOAD_CHAR .macro slot, src
        ldx #<\src
        stx PTR2
        ldx #>\src
        stx PTR2+1
        lda #\slot
        jsr te_load_echar
.endmacro

SET_COLOR .macro index, red, green, blue
        lda #\index
        ldx #((((\red) & $0F) << 4) | (((\red) >> 4) & $0F))
        ldy #((((\green) & $0F) << 4) | (((\green) >> 4) & $0F))
        ldz #((((\blue) & $0F) << 4) | (((\blue) >> 4) & $0F))
        jsr set_palette_color
        lda #((((\red) & $0F) << 4) | (((\red) >> 4) & $0F))
        sta te_palette_red+\index
        lda #((((\green) & $0F) << 4) | (((\green) >> 4) & $0F))
        sta te_palette_green+\index
        lda #((((\blue) & $0F) << 4) | (((\blue) >> 4) & $0F))
        sta te_palette_blue+\index
.endmacro

TEXT_AT .macro row, col, line
        lda #\row
        ldx #\col
        jsr te_set_text_cursor_direct
        ldx #<\line
        ldy #>\line
        jsr te_print_direct_string
.endmacro

;=======================================================================================
; Text-mode startup menu.
;=======================================================================================

te_text_menu:
        jsr te_prepare_text_screen
        jsr te_draw_start_menu

_te_tm_wait:
        jsr te_get_key
        cmp #'1'
        beq _te_tm_new
        cmp #'2'
        beq _te_tm_load
        cmp #'3'
        beq _te_tm_enter_editor
        cmp #'4'
        bne _te_tm_wait
        lda te_wide
        eor #1
        sta te_wide
        jsr te_apply_wide
        jsr te_draw_pixels_option
        bra _te_tm_wait

_te_tm_new:
        jsr te_new_document
        jsr te_set_default_filename
        jmp te_enter_editor

_te_tm_load:
        jsr te_prepare_text_screen
        ldx #<te_msg_load_tiles_title
        ldy #>te_msg_load_tiles_title
        jsr te_print_string
        jsr te_prompt_filename
        lda te_filename_len
        beq te_text_menu
        jsr te_mcts_load
        bcc _te_tm_enter_editor
        jsr te_print_string             ; X/Y = what went wrong
        ldx #<te_msg_press_key
        ldy #>te_msg_press_key
        jsr te_print_string
        jsr te_get_key
        jsr te_new_document             ; a half-read file is no document
        jmp te_text_menu

_te_tm_enter_editor:
        jmp te_enter_editor

te_resume_editor:
        jsr te_enable_40mhz
        jsr te_detect_platform

        jsr te_screen_640
        jsr te_apply_palette_shadow
        jsr te_build_chars
        jsr te_init_sprites
        jsr te_apply_wide
        jsr te_draw_static_ui
        jsr te_draw_palette
        jsr te_draw_browser_controls
        jsr te_draw_browser
        jsr te_resize_grid              ; (te_build_chars reset the grid colours)
        jsr te_position_browser_cursor
        jsr te_position_pointer_sprite
        jmp te_loop

te_apply_editor_palette:
        lda te_palette_loaded
        beq _te_aep_default
        jmp te_apply_palette_shadow
_te_aep_default:
        jmp te_init_palette

te_print_string:
        stx PTR2
        sty PTR2+1
        ldy #0
_te_ps_loop:
        lda (PTR2),y
        beq _te_ps_done
        jsr KERNAL_CHROUT
        iny
        bne _te_ps_loop
_te_ps_done:
        rts

te_get_key:
        jsr KERNAL_GETIN
        beq te_get_key
        rts

te_input_cursor_show:
        lda #$A4                    ; PETSCII underscore in upper/lower mode.
        jmp KERNAL_CHROUT

te_input_cursor_hide:
        lda #$14
        jmp KERNAL_CHROUT

te_is_cursor_key:
        cmp #KEY_CRSR_UP
        beq _te_ick_yes
        cmp #KEY_CRSR_UP_ALT
        beq _te_ick_yes
        cmp #KEY_CRSR_DOWN
        beq _te_ick_yes
        cmp #KEY_CRSR_RIGHT
        beq _te_ick_yes
        cmp #KEY_CRSR_LEFT
        beq _te_ick_yes
        cmp #KEY_CRSR_LEFT_ALT
        beq _te_ick_yes
        clc
        rts
_te_ick_yes:
        sec
        rts

te_prompt_filename:
        ldx #<te_msg_filename
        ldy #>te_msg_filename
        jsr te_print_string
        lda #0
        sta te_filename_len
        jmp te_prompt_filename_loop

te_prompt_save_filename:
        ldx #<te_msg_save_filename
        ldy #>te_msg_save_filename
        jsr te_print_string
        lda te_filename_len
        beq _te_psf_input
        lda #'['
        jsr KERNAL_CHROUT
        ldx #0
_te_psf_show_current:
        cpx te_filename_len
        bcs _te_psf_show_done
        lda te_filename_buf,x
        jsr KERNAL_CHROUT
        inx
        bra _te_psf_show_current
_te_psf_show_done:
        lda #']'
        jsr KERNAL_CHROUT
        lda #' '
        jsr KERNAL_CHROUT
_te_psf_input:
        lda #0
        sta te_filename_new_len
        lda #1
        sta te_prompt_keep_existing
        bra te_prompt_filename_read_loop

te_prompt_save_export_filename:
        ldx #<te_msg_save_export_filename
        ldy #>te_msg_save_export_filename
        jsr te_print_string
        lda te_export_filename_len
        beq _te_psef_input
        lda #'['
        jsr KERNAL_CHROUT
        ldx #0
_te_psef_show_current:
        cpx te_export_filename_len
        bcs _te_psef_show_done
        lda te_export_filename_buf,x
        jsr KERNAL_CHROUT
        inx
        bra _te_psef_show_current
_te_psef_show_done:
        lda #']'
        jsr KERNAL_CHROUT
        lda #' '
        jsr KERNAL_CHROUT
_te_psef_input:
        lda #0
        sta te_filename_new_len
        lda #1
        sta te_prompt_keep_existing
        bra te_prompt_export_filename_read_loop

te_prompt_export_filename_loop:
        lda #0
        sta te_filename_new_len
        sta te_prompt_keep_existing
        jsr te_input_cursor_show
te_prompt_export_filename_read_loop:
        jsr te_get_key
        cmp #$0D
        beq _te_pef_done
        cmp #$14
        beq _te_pef_backspace
        cmp #$08
        beq _te_pef_backspace
        jsr te_is_cursor_key
        bcs te_prompt_export_filename_read_loop
        cmp #$20
        bcc te_prompt_export_filename_read_loop
        ldx te_filename_new_len
        cpx #TE_FILENAME_MAX
        bcs te_prompt_export_filename_read_loop
        sta te_filename_new_buf,x
        pha
        inc te_filename_new_len
        jsr te_input_cursor_hide
        pla
        jsr KERNAL_CHROUT
        jsr te_input_cursor_show
        bra te_prompt_export_filename_read_loop
_te_pef_backspace:
        lda te_filename_new_len
        beq te_prompt_export_filename_read_loop
        jsr te_input_cursor_hide
        dec te_filename_new_len
        lda #$14
        jsr KERNAL_CHROUT
        jsr te_input_cursor_show
        bra te_prompt_export_filename_read_loop
_te_pef_done:
        jsr te_input_cursor_hide
        lda #$0D
        jsr KERNAL_CHROUT
        lda te_filename_new_len
        bne _te_pef_commit
        lda te_prompt_keep_existing
        bne _te_pef_keep
_te_pef_commit:
        lda te_filename_new_len
        sta te_export_filename_len
        ldx #0
_te_pef_commit_loop:
        cpx te_export_filename_len
        bcs _te_pef_keep
        lda te_filename_new_buf,x
        sta te_export_filename_buf,x
        inx
        bra _te_pef_commit_loop
_te_pef_keep:
        rts

te_prompt_filename_loop:
        lda #0
        sta te_filename_new_len
        sta te_prompt_keep_existing
        jsr te_input_cursor_show
te_prompt_filename_read_loop:
        jsr te_get_key
        cmp #$0D
        beq _te_pf_done
        cmp #$14
        beq _te_pf_backspace
        cmp #$08
        beq _te_pf_backspace
        jsr te_is_cursor_key
        bcs te_prompt_filename_read_loop
        cmp #$20
        bcc te_prompt_filename_read_loop
        ldx te_filename_new_len
        cpx #TE_FILENAME_MAX
        bcs te_prompt_filename_read_loop
        sta te_filename_new_buf,x
        pha
        inc te_filename_new_len
        jsr te_input_cursor_hide
        pla
        jsr KERNAL_CHROUT
        jsr te_input_cursor_show
        bra te_prompt_filename_read_loop
_te_pf_backspace:
        lda te_filename_new_len
        beq te_prompt_filename_read_loop
        jsr te_input_cursor_hide
        dec te_filename_new_len
        lda #$14
        jsr KERNAL_CHROUT
        jsr te_input_cursor_show
        bra te_prompt_filename_read_loop
_te_pf_done:
        jsr te_input_cursor_hide
        lda #$0D
        jsr KERNAL_CHROUT
        lda te_filename_new_len
        bne _te_pf_commit
        lda te_prompt_keep_existing
        bne _te_pf_keep
_te_pf_commit:
        lda te_filename_new_len
        sta te_filename_len
        ldx #0
_te_pf_commit_loop:
        cpx te_filename_len
        bcs _te_pf_keep
        lda te_filename_new_buf,x
        sta te_filename_buf,x
        inx
        bra _te_pf_commit_loop
_te_pf_keep:
        rts

te_save_from_text_screen:
        lda #0
        sta SPRITE_ENABLE
        sta te_editor_mode
        sta te_mouse_left_latch
        lda #MODE_BASIC
        jsr set_screen_mode
        jsr te_prepare_text_screen
        ldx #<te_msg_save_menu_title
        ldy #>te_msg_save_menu_title
        jsr te_print_string
        ldx #<te_msg_save_menu
        ldy #>te_msg_save_menu
        jsr te_print_string
_te_sfts_menu_wait:
        jsr te_get_key
        cmp #'1'
        beq te_save_tiles_from_text_screen
        cmp #'2'
        beq te_export_asm_from_text_screen
        cmp #'3'
        beq te_export_palette_asm_from_text_screen
        cmp #'4'
        beq _te_sfts_return_editor
        cmp #'5'
        beq _te_sfts_exit_basic
        bra _te_sfts_menu_wait
_te_sfts_return_editor:
        jmp te_resume_editor
_te_sfts_exit_basic:
        lda #1
        sta te_quit
        lda #0
        sta SPRITE_ENABLE
        rts

te_save_tiles_from_text_screen:
        jsr te_prepare_text_screen
        ldx #<te_msg_save_title
        ldy #>te_msg_save_title
        jsr te_print_string
_te_sfts_prompt:
        jsr te_prompt_save_filename
        lda te_filename_len
        bne +
        jsr te_set_default_filename
+       jsr te_file_exists_tileset
        bcs _te_sfts_save
        jsr te_confirm_replace
        bcc _te_sfts_save
        ldx #<te_msg_choose_new_filename
        ldy #>te_msg_choose_new_filename
        jsr te_print_string
        bra _te_sfts_prompt
_te_sfts_save:
        jsr te_mcts_save
        bcs _te_sfts_fail
        ldx #<te_msg_saved
        ldy #>te_msg_saved
        jsr te_print_string
        bra _te_sfts_wait
_te_sfts_fail:
        ldx #<te_msg_save_fail
        ldy #>te_msg_save_fail
        jsr te_print_string
_te_sfts_wait:
        jsr te_get_key
        jmp te_resume_editor

te_export_asm_from_text_screen:
        jsr te_prepare_text_screen
        ldx #<te_msg_export_title
        ldy #>te_msg_export_title
        jsr te_print_string
_te_eafts_prompt:
        jsr te_prompt_save_export_filename
        lda te_export_filename_len
        bne +
        jsr te_set_default_export_filename
+       jsr te_prompt_char_range
        jsr te_file_exists_export
        bcs _te_eafts_save
        jsr te_confirm_replace
        bcc _te_eafts_save
        ldx #<te_msg_choose_new_filename
        ldy #>te_msg_choose_new_filename
        jsr te_print_string
        bra _te_eafts_prompt
_te_eafts_save:
        jsr te_save_asm_to_disk
        bcs _te_eafts_fail
        ldx #<te_msg_export_saved
        ldy #>te_msg_export_saved
        jsr te_print_string
        bra _te_eafts_wait
_te_eafts_fail:
        ldx #<te_msg_export_save_fail
        ldy #>te_msg_export_save_fail
        jsr te_print_string
_te_eafts_wait:
        jsr te_get_key
        jmp te_resume_editor

te_export_palette_asm_from_text_screen:
        jsr te_prepare_text_screen
        ldx #<te_msg_export_palette_title
        ldy #>te_msg_export_palette_title
        jsr te_print_string
_te_epafts_prompt:
        jsr te_prompt_save_export_filename
        lda te_export_filename_len
        bne +
        jsr te_set_default_export_filename
+       jsr te_prompt_palette_range
        jsr te_file_exists_export
        bcs _te_epafts_save
        jsr te_confirm_replace
        bcc _te_epafts_save
        ldx #<te_msg_choose_new_filename
        ldy #>te_msg_choose_new_filename
        jsr te_print_string
        bra _te_epafts_prompt
_te_epafts_save:
        jsr te_save_palette_asm_to_disk
        bcs _te_epafts_fail
        ldx #<te_msg_palette_export_saved
        ldy #>te_msg_palette_export_saved
        jsr te_print_string
        bra _te_epafts_wait
_te_epafts_fail:
        ldx #<te_msg_palette_export_save_fail
        ldy #>te_msg_palette_export_save_fail
        jsr te_print_string
_te_epafts_wait:
        jsr te_get_key
        jmp te_resume_editor

te_prepare_text_screen:
        jsr restore_default_screen
        lda #$0E                    ; CHR$(14): PETSCII upper/lower text charset.
        jsr KERNAL_CHROUT
        lda #$93                    ; Clear screen after charset switch.
        jsr KERNAL_CHROUT
        jsr te_read_text_screen_base
        jsr te_clear_text_screen_direct
        rts

te_draw_start_menu:
        #TEXT_AT 1, 8, te_start_title
        #TEXT_AT 2, 8, te_start_rule

        #TEXT_AT 4, 4, te_start_new
        #TEXT_AT 5, 7, te_start_new_help
        #TEXT_AT 7, 4, te_start_load_tiles
        #TEXT_AT 8, 7, te_start_load_tiles_help
        #TEXT_AT 10, 4, te_start_enter
        #TEXT_AT 11, 7, te_start_enter_help
        #TEXT_AT 14, 7, te_start_pixels_help
        jsr te_draw_pixels_option

        #TEXT_AT 16, 4, te_start_controls
        #TEXT_AT 17, 7, te_start_mouse
        #TEXT_AT 18, 7, te_start_cursor
        #TEXT_AT 19, 7, te_start_resize
        #TEXT_AT 20, 7, te_start_tilekeys
        #TEXT_AT 21, 7, te_start_shift_s
        #TEXT_AT 23, 4, te_start_select
        rts

; "4) PIXELS: WIDE" / "THIN" (redrawn when 4 flips it).
te_draw_pixels_option:
        #TEXT_AT 13, 4, te_start_pixels
        lda te_wide
        beq +
        #TEXT_AT 13, 15, te_start_wide
        rts
+       #TEXT_AT 13, 15, te_start_thin
        rts

te_clear_text_screen_direct:
        lda te_text_screen_lo
        sta PTR
        lda te_text_screen_hi
        sta PTR+1
        ldx #7
_te_ctsd_page:
        ldy #0
        lda #$20
_te_ctsd_page_loop:
        sta (PTR),y
        iny
        bne _te_ctsd_page_loop
        inc PTR+1
        dex
        bne _te_ctsd_page

        ldy #0
        lda #$20
_te_ctsd_tail:
        cpy #$D0
        bcs _te_ctsd_done
        sta (PTR),y
        iny
        bra _te_ctsd_tail
_te_ctsd_done:
        rts

te_read_text_screen_base:
        lda VIC4_SCRNPTRLSB
        sta te_text_screen_lo
        lda VIC4_SCRNPTRMSB
        sta te_text_screen_hi
        lda VIC4_SCRBPTRBNK
        sta te_text_screen_bank
        lda VIC4_SCRNPTRMB
        and #$0F
        sta te_text_screen_mb
        rts

te_set_text_cursor_direct:
        sta te_text_row
        stx te_text_col
        lda te_text_screen_lo
        sta PTR
        lda te_text_screen_hi
        sta PTR+1
        lda te_text_row
        beq _te_stcd_add_col
        tax
_te_stcd_row_loop:
        clc
        lda PTR
        adc #80
        sta PTR
        lda PTR+1
        adc #0
        sta PTR+1
        dex
        bne _te_stcd_row_loop
_te_stcd_add_col:
        clc
        lda PTR
        adc te_text_col
        sta PTR
        lda PTR+1
        adc #0
        sta PTR+1
        rts

te_print_direct_string:
        stx PTR2
        sty PTR2+1
        ldy #0
_te_pds_loop:
        lda (PTR2),y
        beq _te_pds_done
        jsr te_screen_code_from_petscii
        sta (PTR),y
        iny
        bne _te_pds_loop
_te_pds_done:
        rts

te_screen_code_from_petscii:
        cmp #$C1
        bcc _te_scfp_ascii
        cmp #$DB
        bcs _te_scfp_ascii
        sec
        sbc #$C0
        rts
_te_scfp_ascii:
        cmp #$41
        bcc _te_scfp_done
        cmp #$5B
        bcs _te_scfp_done
        sec
        sbc #$40
_te_scfp_done:
        rts

te_save_asm_to_disk:
        jsr te_scratch_export

        lda #1
        ldx #8
        ldy #2
        jsr KERNAL_SETLFS

        lda #$00
        ldx #$00
        jsr KERNAL_SETBNK

        jsr te_build_export_save_name
        lda te_save_len
        ldx #<te_save_buf
        ldy #>te_save_buf
        jsr KERNAL_SETNAM

        jsr KERNAL_OPEN
        bcs _te_satd_fail

        ldx #1
        jsr KERNAL_CHKOUT
        bcs _te_satd_close_fail

        lda te_export_start
        sta te_export_current
        lda te_export_start+1
        sta te_export_current+1
_te_satd_char_loop:
        lda te_export_current
        ldx te_export_current+1
        jsr te_prepare_char_ptr16

        lda #0
        sta te_export_offset
        sta te_export_row
_te_satd_row_loop:
        ldx #<te_msg_asm_byte
        ldy #>te_msg_asm_byte
        jsr te_print_string

        lda #0
        sta te_export_col
_te_satd_col_loop:
        lda te_export_offset
        taz
        lda [PTR],z
        jsr te_output_hex_byte

        inc te_export_offset
        inc te_export_col
        lda te_export_col
        cmp #8
        beq _te_satd_row_done
        ldx #<te_msg_comma_space
        ldy #>te_msg_comma_space
        jsr te_print_string
        bra _te_satd_col_loop

_te_satd_row_done:
        jsr te_output_cr
        inc te_export_row
        lda te_export_row
        cmp #8
        bne _te_satd_row_loop
        jsr te_output_cr

        lda te_export_current
        cmp te_export_end
        bne _te_satd_next_char
        lda te_export_current+1
        cmp te_export_end+1
        beq _te_satd_close_ok
_te_satd_next_char:
        inc te_export_current
        bne _te_satd_char_loop
        inc te_export_current+1
        bra _te_satd_char_loop

_te_satd_close_ok:
        lda #1
        jsr KERNAL_CLOSE
        jsr KERNAL_CLRCHN
        clc
        rts

_te_satd_close_fail:
        lda #1
        jsr KERNAL_CLOSE
        jsr KERNAL_CLRCHN
_te_satd_fail:
        sec
        rts

te_save_palette_asm_to_disk:
        jsr te_scratch_export

        lda #1
        ldx #8
        ldy #2
        jsr KERNAL_SETLFS

        lda #$00
        ldx #$00
        jsr KERNAL_SETBNK

        jsr te_build_export_save_name
        lda te_save_len
        ldx #<te_save_buf
        ldy #>te_save_buf
        jsr KERNAL_SETNAM

        jsr KERNAL_OPEN
        bcs _te_spatd_fail

        ldx #1
        jsr KERNAL_CHKOUT
        bcs _te_spatd_close_fail

        lda te_palette_range_start
        sta te_palette_current
_te_spatd_loop:
        ldx #<te_msg_asm_byte
        ldy #>te_msg_asm_byte
        jsr te_print_string

        ldx te_palette_current
        lda te_palette_red,x
        jsr te_output_hex_byte
        ldx #<te_msg_comma_space
        ldy #>te_msg_comma_space
        jsr te_print_string

        ldx te_palette_current
        lda te_palette_green,x
        jsr te_output_hex_byte
        ldx #<te_msg_comma_space
        ldy #>te_msg_comma_space
        jsr te_print_string

        ldx te_palette_current
        lda te_palette_blue,x
        jsr te_output_hex_byte
        jsr te_output_cr

        lda te_palette_current
        cmp te_palette_range_end
        beq _te_spatd_close_ok
        inc te_palette_current
        bra _te_spatd_loop

_te_spatd_close_ok:
        lda #1
        jsr KERNAL_CLOSE
        jsr KERNAL_CLRCHN
        clc
        rts

_te_spatd_close_fail:
        lda #1
        jsr KERNAL_CLOSE
        jsr KERNAL_CLRCHN
_te_spatd_fail:
        sec
        rts

te_output_hex_byte:
        pha
        lda #'$'
        jsr KERNAL_CHROUT
        pla
        pha
        lsr
        lsr
        lsr
        lsr
        jsr te_output_hex_nibble
        pla
        and #$0F
        jmp te_output_hex_nibble

te_output_hex_nibble:
        tax
        lda te_hex_ascii_chars,x
        jmp KERNAL_CHROUT

te_output_cr:
        lda #$0D
        jmp KERNAL_CHROUT

te_scratch_tileset:
        jsr te_build_scratch_name

        lda #15
        ldx #8
        ldy #15
        jsr KERNAL_SETLFS

        lda #$00
        ldx #$00
        jsr KERNAL_SETBNK

        lda te_scratch_len
        ldx #<te_scratch_buf
        ldy #>te_scratch_buf
        jsr KERNAL_SETNAM

        jsr KERNAL_OPEN
        lda #15
        jsr KERNAL_CLOSE
        jsr KERNAL_CLRCHN
        rts

te_build_scratch_name:
        lda #$53
        sta te_scratch_buf
        lda #':'
        sta te_scratch_buf+1
        ldx #0
_te_bsn_copy:
        cpx te_filename_len
        bcs _te_bsn_done
        lda te_filename_buf,x
        sta te_scratch_buf+2,x
        inx
        bra _te_bsn_copy
_te_bsn_done:
        txa
        clc
        adc #2
        sta te_scratch_len
        rts

te_scratch_export:
        jsr te_build_export_scratch_name

        lda #15
        ldx #8
        ldy #15
        jsr KERNAL_SETLFS

        lda #$00
        ldx #$00
        jsr KERNAL_SETBNK

        lda te_scratch_len
        ldx #<te_scratch_buf
        ldy #>te_scratch_buf
        jsr KERNAL_SETNAM

        jsr KERNAL_OPEN
        lda #15
        jsr KERNAL_CLOSE
        jsr KERNAL_CLRCHN
        rts

te_file_exists_tileset:
        jsr te_build_exists_command_tileset
        jmp te_file_exists_from_command

te_file_exists_export:
        jsr te_build_exists_command_export
        jmp te_file_exists_from_command

te_file_exists_from_command:
        lda #15
        ldx #8
        ldy #15
        jsr KERNAL_SETLFS

        lda #$00
        ldx #$00
        jsr KERNAL_SETBNK

        lda te_command_len
        ldx #<te_command_buf
        ldy #>te_command_buf
        jsr KERNAL_SETNAM

        jsr KERNAL_OPEN
        bcs _te_fefc_missing

        lda #15
        jsr KERNAL_CHKIN
        bcs _te_fefc_close_missing
        jsr KERNAL_CHRIN
        sta te_disk_status_0
        jsr KERNAL_CHRIN
        sta te_disk_status_1
        jsr KERNAL_CLRCHN

        lda #15
        jsr KERNAL_CLOSE
        jsr KERNAL_CLRCHN

        lda te_disk_status_0
        cmp #'0'
        bne _te_fefc_check_file_exists
        lda te_disk_status_1
        cmp #'0'
        bne _te_fefc_missing_done
        clc
        rts
_te_fefc_check_file_exists:
        lda te_disk_status_0
        cmp #'6'
        bne _te_fefc_missing_done
        lda te_disk_status_1
        cmp #'3'
        bne _te_fefc_missing_done
        clc
        rts

_te_fefc_close_missing:
        jsr KERNAL_CLRCHN
        lda #15
        jsr KERNAL_CLOSE
        jsr KERNAL_CLRCHN
        bra _te_fefc_missing_done
_te_fefc_missing:
        lda #15
        jsr KERNAL_CLOSE
        jsr KERNAL_CLRCHN
_te_fefc_missing_done:
        sec
        rts

te_build_exists_command_tileset:
        lda #$52
        sta te_command_buf
        lda #':'
        sta te_command_buf+1
        ldx #0
_te_bect_copy_old:
        cpx te_filename_len
        bcs _te_bect_equals
        lda te_filename_buf,x
        sta te_command_buf+2,x
        inx
        bra _te_bect_copy_old
_te_bect_equals:
        lda #'='
        sta te_command_buf+2,x
        inx
        ldy #0
_te_bect_copy_new:
        cpy te_filename_len
        bcs _te_bect_done
        lda te_filename_buf,y
        sta te_command_buf+2,x
        inx
        iny
        bra _te_bect_copy_new
_te_bect_done:
        txa
        clc
        adc #2
        sta te_command_len
        rts

te_build_exists_command_export:
        lda #$52
        sta te_command_buf
        lda #':'
        sta te_command_buf+1
        ldx #0
_te_bece_copy_old:
        cpx te_export_filename_len
        bcs _te_bece_equals
        lda te_export_filename_buf,x
        sta te_command_buf+2,x
        inx
        bra _te_bece_copy_old
_te_bece_equals:
        lda #'='
        sta te_command_buf+2,x
        inx
        ldy #0
_te_bece_copy_new:
        cpy te_export_filename_len
        bcs _te_bece_done
        lda te_export_filename_buf,y
        sta te_command_buf+2,x
        inx
        iny
        bra _te_bece_copy_new
_te_bece_done:
        txa
        clc
        adc #2
        sta te_command_len
        rts

te_confirm_replace:
        ldx #<te_msg_replace_prompt
        ldy #>te_msg_replace_prompt
        jsr te_print_string
te_cr_wait:
        jsr te_get_key
        cmp #'Y'
        beq _te_cr_yes
        cmp #'y'
        beq _te_cr_yes
        cmp #'N'
        beq _te_cr_no
        cmp #'n'
        beq _te_cr_no
        bra te_cr_wait
_te_cr_yes:
        lda #$0D
        jsr KERNAL_CHROUT
        clc
        rts
_te_cr_no:
        lda #$0D
        jsr KERNAL_CHROUT
        sec
        rts

te_confirm_delete:
        ldx #<te_msg_delete_ask
        ldy #>te_msg_delete_ask
        jsr te_print_string
        bra te_cr_wait

te_prompt_char_range:
        ldx #<te_msg_char_start
        ldy #>te_msg_char_start
        jsr te_print_string
        jsr te_prompt_hex_word
        lda te_range_value
        sta te_export_start
        lda te_range_value+1
        sta te_export_start+1

        ldx #<te_msg_char_end
        ldy #>te_msg_char_end
        jsr te_print_string
        jsr te_prompt_hex_word
        lda te_range_value
        sta te_export_end
        lda te_range_value+1
        sta te_export_end+1
        jmp te_clamp_export_range

te_prompt_export_range:
        jmp te_prompt_char_range

te_prompt_palette_range:
        ldx #<te_msg_palette_start
        ldy #>te_msg_palette_start
        jsr te_print_string
        jsr te_prompt_hex_word
        jsr te_clamp_range_value_to_palette
        lda te_range_value
        sta te_palette_range_start

        ldx #<te_msg_palette_end
        ldy #>te_msg_palette_end
        jsr te_print_string
        jsr te_prompt_hex_word
        jsr te_clamp_range_value_to_palette
        lda te_range_value
        sta te_palette_range_end
        jmp te_clamp_palette_range

te_prompt_hex_word:
        lda #0
        sta te_range_input_len
        jsr te_input_cursor_show
_te_phw_read:
        jsr te_get_key
        cmp #$0D
        beq _te_phw_done
        cmp #$14
        beq _te_phw_backspace
        cmp #$08
        beq _te_phw_backspace
        jsr te_is_cursor_key
        bcs _te_phw_read
        jsr te_hex_ascii_to_nibble
        bcs _te_phw_read
        ldx te_range_input_len
        cpx #4
        bcs _te_phw_read
        lda te_key
        sta te_range_input_buf,x
        inc te_range_input_len
        jsr te_input_cursor_hide
        lda te_key
        jsr KERNAL_CHROUT
        jsr te_input_cursor_show
        bra _te_phw_read
_te_phw_backspace:
        lda te_range_input_len
        beq _te_phw_read
        jsr te_input_cursor_hide
        dec te_range_input_len
        lda #$14
        jsr KERNAL_CHROUT
        jsr te_input_cursor_show
        bra _te_phw_read
_te_phw_done:
        jsr te_input_cursor_hide
        lda #$0D
        jsr KERNAL_CHROUT
        lda #0
        sta te_range_value
        sta te_range_value+1
        ldx #0
_te_phw_parse:
        cpx te_range_input_len
        bcs _te_phw_parsed
        lda te_range_input_buf,x
        jsr te_hex_ascii_to_nibble
        asl te_range_value
        rol te_range_value+1
        asl te_range_value
        rol te_range_value+1
        asl te_range_value
        rol te_range_value+1
        asl te_range_value
        rol te_range_value+1
        lda te_range_value
        ora te_hex_nibble
        sta te_range_value
        inx
        bra _te_phw_parse
_te_phw_parsed:
        rts

te_hex_ascii_to_nibble:
        sta te_key
        cmp #'0'
        bcc _te_hatn_bad
        cmp #'9' + 1
        bcc _te_hatn_digit
        cmp #'A'
        bcc _te_hatn_check_lower
        cmp #'F' + 1
        bcc _te_hatn_upper
_te_hatn_check_lower:
        cmp #'a'
        bcc _te_hatn_bad
        cmp #'f' + 1
        bcs _te_hatn_bad
        sec
        sbc #'a' - 10
        sta te_hex_nibble
        clc
        rts
_te_hatn_upper:
        sec
        sbc #'A' - 10
        sta te_hex_nibble
        clc
        rts
_te_hatn_digit:
        sec
        sbc #'0'
        sta te_hex_nibble
        clc
        rts
_te_hatn_bad:
        sec
        rts

te_clamp_export_range:
        lda te_export_start+1
        cmp #>TE_EXPORT_MAX_CHAR
        bcc _te_cer_start_ok
        bne _te_cer_start_max
        lda te_export_start
        cmp #<TE_EXPORT_MAX_CHAR
        bcc _te_cer_start_ok
        beq _te_cer_start_ok
_te_cer_start_max:
        lda #<TE_EXPORT_MAX_CHAR
        sta te_export_start
        lda #>TE_EXPORT_MAX_CHAR
        sta te_export_start+1
_te_cer_start_ok:
        lda te_export_end+1
        cmp #>TE_EXPORT_MAX_CHAR
        bcc _te_cer_end_max_ok
        bne _te_cer_end_max
        lda te_export_end
        cmp #<TE_EXPORT_MAX_CHAR
        bcc _te_cer_end_max_ok
        beq _te_cer_end_max_ok
_te_cer_end_max:
        lda #<TE_EXPORT_MAX_CHAR
        sta te_export_end
        lda #>TE_EXPORT_MAX_CHAR
        sta te_export_end+1
_te_cer_end_max_ok:
        lda te_export_end+1
        cmp te_export_start+1
        bcc _te_cer_end_to_start
        bne _te_cer_done
        lda te_export_end
        cmp te_export_start
        bcs _te_cer_done
_te_cer_end_to_start:
        lda te_export_start
        sta te_export_end
        lda te_export_start+1
        sta te_export_end+1
_te_cer_done:
        rts

te_clamp_palette_range:
        lda te_palette_range_end
        cmp te_palette_range_start
        bcs _te_cpr_done
        lda te_palette_range_start
        sta te_palette_range_end
_te_cpr_done:
        rts

te_clamp_range_value_to_palette:
        lda te_range_value+1
        beq _te_crvtp_done
        lda #$FF
        sta te_range_value
        lda #0
        sta te_range_value+1
_te_crvtp_done:
        rts

te_build_export_scratch_name:
        lda #$53
        sta te_scratch_buf
        lda #'0'
        sta te_scratch_buf+1
        lda #':'
        sta te_scratch_buf+2
        ldx #0
_te_besn_copy:
        cpx te_export_filename_len
        bcs _te_besn_done
        lda te_export_filename_buf,x
        sta te_scratch_buf+3,x
        inx
        bra _te_besn_copy
_te_besn_done:
        txa
        clc
        adc #3
        sta te_scratch_len
        rts

te_build_save_name:
        ldx #0
_te_bsv_copy:
        cpx te_filename_len
        bcs _te_bsv_suffix
        lda te_filename_buf,x
        sta te_save_buf,x
        inx
        bra _te_bsv_copy
_te_bsv_suffix:
        lda #','
        sta te_save_buf,x
        inx
        lda #$50
        sta te_save_buf,x
        inx
        lda #','
        sta te_save_buf,x
        inx
        lda #$57
        sta te_save_buf,x
        inx
        stx te_save_len
        rts

te_build_export_save_name:
        lda #'0'
        sta te_save_buf
        lda #':'
        sta te_save_buf+1
        ldx #0
_te_besv_copy:
        cpx te_export_filename_len
        bcs _te_besv_suffix
        lda te_export_filename_buf,x
        sta te_save_buf+2,x
        inx
        bra _te_besv_copy
_te_besv_suffix:
        lda #','
        sta te_save_buf+2,x
        inx
        lda #$53
        sta te_save_buf+2,x
        inx
        lda #','
        sta te_save_buf+2,x
        inx
        lda #$57
        sta te_save_buf+2,x
        inx
        txa
        clc
        adc #2
        sta te_save_len
        rts

te_set_default_filename:
        ldx #0
_te_sdf_loop:
        lda te_default_filename,x
        beq _te_sdf_done
        sta te_filename_buf,x
        inx
        bra _te_sdf_loop
_te_sdf_done:
        stx te_filename_len
        rts

te_set_default_export_filename:
        ldx #0
_te_sdef_loop:
        lda te_default_export_filename,x
        beq _te_sdef_done
        sta te_export_filename_buf,x
        inx
        bra _te_sdef_loop
_te_sdef_done:
        stx te_export_filename_len
        rts

te_clear_editable_charset:
        lda #$00
        sta $D707
        .byte $80, $00
        .byte $81, $00
        .byte $00
        .byte $03
        .word TE_TILESET_LOAD_SIZE & $FFFF      ; 0: the DMA clears 64 KB
        .byte $00, $00
        .byte $00
        .word $0000
        .byte `CHAR_DATA
        .byte $00
        .word $0000
        rts

te_msg_title:
        .byte $0D
        .text "        MEGACITY TILE EDITOR"
        .byte $0D
        .text "        --------------------"
        .byte $0D, $0D, 0
te_start_title:
        .text "MEGACITY TILE EDITOR"
        .byte 0
te_start_rule:
        .text "--------------------"
        .byte 0
te_start_new:
        .text "1) NEW TILESET"
        .byte 0
te_start_new_help:
        .text "ONE BLANK 2X2 TILE, DEFAULT PALETTE."
        .byte 0
te_start_load_tiles:
        .text "2) LOAD TILESET"
        .byte 0
te_start_load_tiles_help:
        .text "AN MCTS FILE: TILES, NAMES, PALETTE."
        .byte 0
te_start_enter:
        .text "3) ENTER EDITOR"
        .byte 0
te_start_enter_help:
        .text "KEEP EDITING THE CURRENT TILESET."
        .byte 0
te_start_pixels:
        .text "4) PIXELS:"
        .byte 0
te_start_wide:
        .text "WIDE"
        .byte 0
te_start_thin:
        .text "THIN"
        .byte 0
te_start_pixels_help:
        .text "WIDE: DOUBLED, AS THIS GAME SHOWS ART. THIN: 640 ART."
        .byte 0
te_start_controls:
        .text "IN EDITOR CONTROLS:"
        .byte 0
te_start_mouse:
        .text "MOUSE PORT 1"
        .byte 0
te_start_cursor:
        .text "CURSOR KEYS SCROLL A BIG TILE"
        .byte 0
te_start_resize:
        .text "< > NARROWER/WIDER  - + SHORTER/TALLER"
        .byte 0
te_start_tilekeys:
        .text "N NEW TILE  R RENAME  DEL DELETE  M CHARS/BIG GRID/PREVIEW"
        .byte 0
te_start_shift_s:
        .text "W WIDE/THIN PIXELS  S SAVE OPTIONS  Q QUIT"
        .byte 0
te_start_select:
        .text "SELECT 1-4:"
        .byte 0
te_msg_new_title:
        .text "New Tile Set"
        .byte $0D
        .text "------------"
        .byte $0D, $0D, 0
te_msg_load_tiles_title:
        .text "Load Tileset"
        .byte $0D
        .text "------------"
        .byte $0D, $0D, 0
te_msg_new:
        .text "New tile set ready."
        .byte $0D
        .text "Press any key."
        .byte $0D, 0
te_msg_filename:
        .text "Filename: "
        .byte 0
te_msg_save_title:
        .text "Save Tileset"
        .byte $0D
        .text "------------"
        .byte $0D, $0D, 0
te_msg_save_menu_title:
        .text "Save Options:"
        .byte $0D
        .byte $0D, $0D, 0
te_msg_save_menu:
        .text "1) Save Tileset (tiles + palette)"
        .byte $0D
        .text "2) Export Char Data as ASM"
        .byte $0D
        .text "3) Export Palette Data as ASM"
        .byte $0D
        .text "4) Return to Editor"
        .byte $0D
        .text "5) Exit to BASIC"
        .byte $0D, $0D
        .text "Select 1-5: "
        .byte 0
te_msg_save_filename:
        .text "Filename: "
        .byte 0
te_msg_save_export_filename:
        .text "Filename: "
        .byte 0
te_msg_export_title:
        .text "Export Tile Data as ASM"
        .byte $0D
        .text "-----------------------"
        .byte $0D, $0D, 0
te_msg_export_palette_title:
        .text "Export Palette Data as ASM"
        .byte $0D
        .text "--------------------------"
        .byte $0D, $0D, 0
te_msg_char_start:
        .text "Start Char Hex: "
        .byte 0
te_msg_char_end:
        .text "End Char Hex: "
        .byte 0
te_msg_export_start:
        .text "Start Char Hex: "
        .byte 0
te_msg_export_end:
        .text "End Char Hex: "
        .byte 0
te_msg_palette_start:
        .text "Start Palette Hex: "
        .byte 0
te_msg_palette_end:
        .text "End Palette Hex: "
        .byte 0
te_msg_replace_prompt:
        .byte $0D
        .text "File exists. Replace (Y/N)? "
        .byte 0
te_msg_choose_new_filename:
        .byte $0D
        .text "Enter a different filename."
        .byte $0D
        .byte 0
te_msg_saved:
        .byte $0D
        .text "Tileset saved. Press any key."
        .byte $0D, 0
te_msg_export_saved:
        .byte $0D
        .text "Tile ASM export saved. Press any key."
        .byte $0D, 0
te_msg_palette_export_saved:
        .byte $0D
        .text "Palette ASM export saved. Press any key."
        .byte $0D, 0
te_msg_save_fail:
        .byte $0D
        .text "Save failed. Press any key."
        .byte $0D, 0
te_msg_export_save_fail:
        .byte $0D
        .text "Tile ASM export failed. Press any key."
        .byte $0D, 0
te_msg_palette_export_save_fail:
        .byte $0D
        .text "Palette ASM export failed. Press any key."
        .byte $0D, 0
te_msg_asm_byte:
        .text ".byte "
        .byte 0
te_msg_comma_space:
        .text ", "
        .byte 0
te_msg_loaded:
        .byte $0D
        .text "Tiles loaded."
        .byte $0D
        .text "Press any key."
        .byte $0D, 0
te_msg_load_fail:
        .byte $0D
        .text "Load failed (no such file?)."
        .byte 0
te_msg_not_mcts:
        .byte $0D
        .text "Not an MCTS tileset (version 1, 256-colour chars)."
        .byte 0
te_msg_too_many:
        .byte $0D
        .text "Too many tiles (the editor holds 255)."
        .byte 0
te_msg_too_big:
        .byte $0D
        .text "Too many chars for the editor."
        .byte 0
te_msg_short:
        .byte $0D
        .text "The file ends early: it is damaged."
        .byte 0
te_msg_press_key:
        .byte $0D
        .text "Press any key."
        .byte $0D, 0
te_msg_delete:
        .text "Delete Tile"
        .byte $0D
        .text "-----------"
        .byte $0D, $0D
        .text "Tile: "
        .byte 0
te_msg_delete_ask:
        .byte $0D, $0D
        .text "Delete it and its chars (Y/N)? "
        .byte 0
te_msg_delete_last:
        .text "The tileset must keep at least one tile."
        .byte $0D
        .text "Press any key."
        .byte $0D, 0
te_msg_rename:
        .text "Rename Tile"
        .byte $0D
        .text "-----------"
        .byte $0D, $0D
        .text "Now: "
        .byte 0
te_msg_rename_new:
        .byte $0D
        .text "New name (up to 10, RETURN keeps it): "
        .byte 0

;=======================================================================================
; Entry and loop.
;=======================================================================================

tile_edit_entry:
        cld
        cli
        jsr te_set_default_filename
        jsr te_set_default_export_filename
        jsr te_new_document
        jmp te_text_menu

te_enter_editor:
        jsr te_enable_40mhz
        jsr te_detect_platform

        jsr te_screen_640

        jsr te_apply_editor_palette
        jsr te_build_chars
        jsr te_init_sprites
        jsr te_apply_wide
        jsr mouse_init
        jsr te_center_pointer
        jsr te_init_document
        jsr te_draw_static_ui
        jsr te_draw_palette
        jsr te_draw_browser_controls
        jsr te_draw_browser
        jsr te_load_selected_char_to_grid
        jsr te_draw_grid
        jsr te_select_base_char_as_active
        jsr te_draw_title
        jsr te_position_browser_cursor
        jsr te_position_pointer_sprite

te_loop:
        jsr te_wait_frame
        jsr mouse_poll
        jsr te_handle_mouse
        jsr te_position_pointer_sprite
        jsr te_shimmer
        jsr te_check_keyboard
        lda te_quit
        beq te_loop

        lda #0
        sta SPRITE_ENABLE
        lda te_boot_palsel              ; sprites back on BASIC's palette bank
        sta TE_PALSEL
        lda #MODE_BASIC
        jsr set_screen_mode
        rts

te_enable_40mhz:
        lda #65
        sta $00
        lda #$47
        sta VIC4_KEY
        lda #$53
        sta VIC4_KEY
        lda #CPU_40MHZ_BIT
        tsb VIC3_CTRL
        lda #$80
        tsb VIC4_HOTREGS
        rts

te_detect_platform:
        lda #0
        sta te_sprite_x_fix
        lda PLATFORM_FLAGS
        and #PLATFORM_REAL_HW_BIT
        beq +
        lda #SPRITE_X_HW_FIX
        sta te_sprite_x_fix
+       rts

; The FCM screen at 640x200: 80 physical columns (H640), sprites still 320-based.
te_screen_640:
        lda #MODE_FCM40
        jsr set_screen_mode             ; (hot registers are off from here)
        lda #PHYS_COLS                  ; fcm_scr_ptr's row stride: screen_mode * 2 cells
        sta screen_mode
        lda #%10000000                  ; H640
        tsb VIC3_CTRL
        lda #<(PHYS_COLS * 2 * 2)
        sta VIC4_LINESTPLSB
        lda #>(PHYS_COLS * 2 * 2)
        sta VIC4_LINESTPMSB
        lda #PHYS_COLS * 2
        sta VIC4_CHRCOUNT
        lda #0
        jsr clear_color_ram_fcm         ; all 80 x 25 cells now
        jmp init_fcm
        .cerror PHYS_COLS != 40, "te_screen_640 assumes platform.asm's 320 geometry (HIRES = 0)"

; Wide or thin art: the browser's row width and page and the browser cursor's
; shape follow te_wide. (te_layout_view, run by te_fit_view, does the rest.)
te_apply_wide:
        lda te_wide
        beq _te_aw_thin
        lda #8
        sta te_bw
        lda #<TE_BROWSER_PAGE_WIDE
        sta te_page
        lda #>TE_BROWSER_PAGE_WIDE
        sta te_page+1
        lda #<(te_browser_cursor_sprite / 64)
        ldx #>(te_browser_cursor_sprite / 64)
        bra _te_aw_common
_te_aw_thin:
        lda #16
        sta te_bw
        lda #<TE_BROWSER_PAGE_THIN
        sta te_page
        lda #>TE_BROWSER_PAGE_THIN
        sta te_page+1
        lda #<(te_browser_cursor_thin_sprite / 64)
        ldx #>(te_browser_cursor_thin_sprite / 64)
_te_aw_common:
        sta te_sprite_ptrs+2
        stx te_sprite_ptrs+3
        sec                             ; the last page starts at 1024 - page
        lda #<1024
        sbc te_page
        sta te_bmax
        lda #>1024
        sbc te_page+1
        sta te_bmax+1
        rts

; W: flip wide / thin and redraw everything.
te_toggle_wide:
        lda te_wide
        eor #1
        sta te_wide
        jsr te_apply_wide
        jsr te_fit_view
        lda #0                          ; page again from the tile's first char
        sta te_browser_scroll
        sta te_browser_scroll+1
        jsr te_draw_static_ui
        jsr te_draw_palette
        jmp te_show_tile

; M, or a click on the tile ID: the next layout (browser, wide grid, preview).
te_next_layout:
        inc te_layout
        lda te_layout
        cmp #TE_LAYOUT_COUNT
        bcc +
        lda #TE_LAYOUT_BROWSER
        sta te_layout
+       jsr te_fit_view
        jsr te_draw_static_ui
        jsr te_draw_palette
        jmp te_show_tile

;---------------------------------------------------------------------------------------
; te_layout_view (te_fit_view runs it first): from te_layout, te_wide and the
; tile's size, the grid's widest view (te_view_max_w), the title width, the
; left view button's column, the grid area cleared on a redraw, and for the
; preview its place and how much of the tile it shows.
; Preview, in physical cells: the grid from 8, its up/down buttons (2), a gap
; (2), the preview (te_pv_pw), a margin (2) at the right: grid + preview <= 66.
; A preview char is 2 physical cells wide (a doubled copy, TE_BDBL_ADDR: at
; most 256 of them, so up to 25 across) or 1 thin (the tileset char itself).
;---------------------------------------------------------------------------------------
TE_PV_ROOM              = VIEW_COLS * 2 - TE_GRID_X * 2 - 6     ; 66
TE_PV_MAX_COLS_WIDE     = (TE_PV_ROOM - 16) / 2                 ; 25: grid >= 1 char
TE_PV_MAX_ROWS          = TE_BROWSER_H
TE_PV_SLOTS             = 256
TE_LR_MIN_X             = TE_PIX_X + TE_PIX_W + 1               ; clear of the title text

te_layout_view:
        lda #VIEW_COLS
        sta te_title_w
        lda te_layout
        cmp #TE_LAYOUT_PREVIEW
        beq _te_lv_preview
        asl                             ; browser / wide grid: from the table
        ldx te_wide
        bne +
        ora #1
+       tax
        lda te_lv_max_w,x
        sta te_view_max_w
        lda te_layout
        bne _te_lv_common
        lda #TE_BROWSER_CTRL_X - 1
        sta te_title_w
        bra _te_lv_common

_te_lv_preview:
        lda te_tile_w
        ldx te_wide
        beq +
        cmp #TE_PV_MAX_COLS_WIDE + 1
        bcc +
        lda #TE_PV_MAX_COLS_WIDE
+       sta te_pv_cols
        ldx te_wide
        beq +
        asl
+       sta te_pv_pw
        sec                             ; right-aligned, a logical cell's margin
        lda #VIEW_COLS * 2 - 2
        sbc te_pv_pw
        sta te_pv_x
        sec                             ; grid chars: (66 - preview) / 16 or 8
        lda #TE_PV_ROOM
        sbc te_pv_pw
        lsr
        lsr
        lsr
        ldx te_wide
        beq +
        lsr
+       sta te_view_max_w
        lda te_tile_h
        cmp #TE_PV_MAX_ROWS + 1
        bcc +
        lda #TE_PV_MAX_ROWS
+       sta te_pv_rows
        lda te_wide                     ; doubled: no more than TE_PV_SLOTS chars
        beq _te_lv_common
        lda #0
        sta MULTINA+1
        sta MULTINA+2
        sta MULTINA+3
        sta MULTINB+1
        sta MULTINB+2
        sta MULTINB+3
        lda te_pv_cols
        sta MULTINB
-       lda te_pv_rows
        sta MULTINA
        lda MULTOUT+1                   ; rows * cols <= 256
        beq _te_lv_common
        cmp #1
        bne +
        lda MULTOUT
        beq _te_lv_common
+       dec te_pv_rows
        bra -

_te_lv_common:
        lda te_view_max_w               ; the widest grid, logical cells
        asl
        asl
        ldx te_wide
        beq +
        asl
+       pha
        inc a                           ; and the up/down button column
        sta te_grid_area_w
        pla
        clc
        adc #TE_GRID_X - 2
        cmp #TE_LR_MIN_X
        bcs +
        lda #TE_LR_MIN_X
+       sta te_vlr_x
        rts

te_lv_max_w:    .byte 3, 6, 4, 8        ; browser wide / thin, wide grid wide / thin

; Wide grid layout: "#<id>" on the side panel (grey, physical cells 75..79).
te_draw_side_id:
        lda te_layout
        cmp #TE_LAYOUT_WIDE
        bne _te_dsi_done
        lda #1
        sta te_thin_style
        ldx #TE_PANEL_X * 2
        ldy #1
-       lda #' '
        jsr te_thin_put
        inx
        cpx #VIEW_COLS * 2
        bne -
        lda #'#'                        ; a cell clear of the up/down buttons
        ldx #TE_PANEL_X * 2 + 1
        jsr te_thin_put
        lda te_tile_id
        sta te_dec_value
        lda te_tile_id+1
        sta te_dec_value+1
        ldx #TE_PANEL_X * 2 + 2
        jsr te_draw_decimal
        lda #0
        sta te_thin_style
_te_dsi_done:
        rts

; A = the logical column of the up/down view buttons: just right of the grid.
te_ud_x:
        lda te_grid_w                   ; pixels across
        ldx te_wide
        bne +
        lsr                             ; thin: two pixels a logical cell
+       clc
        adc #TE_GRID_X
        rts

te_wait_frame:
        lda VIC_RASTER
_te_wf_wait_bottom:
        cmp #$F0
        bcs _te_wf_wait_top
        lda VIC_RASTER
        jmp _te_wf_wait_bottom
_te_wf_wait_top:
        lda VIC_RASTER
        cmp #$20
        bcs _te_wf_wait_top
        rts

te_check_keyboard:
        lda MEGA_KEYQUEUE
        bne _te_ck_have_key
        jsr KERNAL_GETIN
        beq _te_ck_done
        bra _te_ck_store_key
_te_ck_have_key:
        sta te_key
        lda #0
        sta MEGA_KEYQUEUE
        bra _te_ck_process_key
_te_ck_store_key:
        sta te_key
_te_ck_process_key:
        lda te_editor_mode
        bne _te_ck_palette_mode

        ; MEGA_KEYQUEUE gives ASCII, GETIN PETSCII: letters are matched as both
        ; upper ($4x/$5x) and lower ($6x/$7x) byte values.
        lda te_key
        cmp #$51                        ; Q
        beq _te_ck_quit
        cmp #$71
        beq _te_ck_quit
        cmp #KEY_CRSR_UP
        beq _te_ck_view_up
        cmp #KEY_CRSR_UP_ALT
        beq _te_ck_view_up
        cmp #KEY_CRSR_DOWN
        beq _te_ck_view_down
        cmp #KEY_CRSR_RIGHT
        beq _te_ck_view_right
        cmp #KEY_CRSR_LEFT
        beq _te_ck_view_left
        cmp #KEY_CRSR_LEFT_ALT
        beq _te_ck_view_left
        cmp #'>'
        beq _te_ck_wider
        cmp #'<'
        beq _te_ck_narrower
        cmp #'+'
        beq _te_ck_taller
        cmp #'-'
        beq _te_ck_shorter
        cmp #$53                        ; S
        beq _te_ck_save
        cmp #$73
        beq _te_ck_save
        cmp #$4E                        ; N
        beq _te_ck_new_tile
        cmp #$6E
        beq _te_ck_new_tile
        cmp #$52                        ; R
        beq _te_ck_rename
        cmp #$72
        beq _te_ck_rename
        cmp #$14                        ; INST/DEL (PETSCII), backspace (ASCII)
        beq _te_ck_delete
        cmp #$08
        beq _te_ck_delete
        cmp #$57                        ; W
        beq _te_ck_wide
        cmp #$77
        beq _te_ck_wide
        cmp #$4D                        ; M
        beq _te_ck_panel
        cmp #$6D
        beq _te_ck_panel
_te_ck_done:
        rts
_te_ck_palette_mode:
        lda te_key
        cmp #$51
        beq _te_ck_quit
        cmp #$71
        beq _te_ck_quit
        rts
_te_ck_quit:
        lda #1
        sta te_quit
        rts

; Cursor keys move the 3x3 view over a bigger tile (as the view buttons do).
_te_ck_view_right:
        jmp te_view_right
_te_ck_view_down:
        jmp te_view_down
_te_ck_view_left:
        jmp te_view_left
_te_ck_view_up:
        jmp te_view_up

; < > - + resize the tile itself (what is at a column/row stays there).
_te_ck_wider:
        lda te_tile_w
        cmp #TE_TILE_MAX
        bcs _te_ck_done
        inc a
        ldx te_tile_h
        bra _te_ck_resize
_te_ck_narrower:
        lda te_tile_w
        cmp #2
        bcc _te_ck_done
        dec a
        ldx te_tile_h
        bra _te_ck_resize
_te_ck_taller:
        ldx te_tile_h
        cpx #TE_TILE_MAX
        bcs _te_ck_done
        inx
        lda te_tile_w
        bra _te_ck_resize
_te_ck_shorter:
        ldx te_tile_h
        cpx #2
        bcc _te_ck_done
        dex
        lda te_tile_w
_te_ck_resize:
        sta te_new_w
        stx te_new_h
        jsr te_resize_tile
        bcs _te_ck_full
        jmp te_show_tile
_te_ck_full:
        jmp te_flash_border

_te_ck_new_tile:
        jsr te_add_tile
        bcs _te_ck_full
        jmp te_show_tile

_te_ck_rename:
        jmp te_rename_tile

_te_ck_delete:
        jmp te_delete_prompt

_te_ck_wide:
        jmp te_toggle_wide

_te_ck_panel:
        jmp te_next_layout

_te_ck_save:
        jmp te_save_from_text_screen

; Move the grid's view over the tile one char (clamped: a no-op at the edge).
te_view_right:
        inc te_view_cx
        bra te_view_moved
te_view_down:
        inc te_view_cy
        bra te_view_moved
te_view_left:
        lda te_view_cx
        beq te_view_none
        dec te_view_cx
        bra te_view_moved
te_view_up:
        lda te_view_cy
        beq te_view_none
        dec te_view_cy
te_view_moved:
        jsr te_fit_view                 ; clamps to the tile
        jmp te_resize_grid
te_view_none:
        rts

; The view buttons, each pair only when the tile is bigger than the view that
; way; otherwise plain background. (te_draw_title ends here.)
te_draw_view_buttons:
        lda #<TE_CHAR_TEXT_BG
        sta te_vb_a
        sta te_vb_b
        lda te_view_max_w
        cmp te_tile_w
        bcs +
        lda #<TE_CHAR_VIEW_LEFT
        sta te_vb_a
        lda #<TE_CHAR_VIEW_RIGHT
        sta te_vb_b
+       lda te_vb_a
        ldx te_vlr_x
        ldy #TE_VIEW_LR_Y
        jsr te_set_editor_char
        lda te_vb_b
        inx
        jsr te_set_editor_char
        lda #<TE_CHAR_PANEL
        sta te_vb_a
        sta te_vb_b
        lda te_tile_h
        cmp #TE_VIEW_MAX + 1
        bcc +
        lda #<TE_CHAR_PAGE_UP
        sta te_vb_a
        lda #<TE_CHAR_PAGE_DOWN
        sta te_vb_b
+       jsr te_ud_x
        tax
        lda te_vb_a
        ldy #TE_VIEW_UD_Y
        jsr te_set_editor_char
        lda te_vb_b
        iny
        jmp te_set_editor_char

; Carry set if the click was on a shown view button (and the view moved).
te_try_view_click:
        lda te_mouse_cell_y
        cmp #TE_VIEW_LR_Y
        bne _te_tvc_ud
        lda te_view_max_w
        cmp te_tile_w
        bcs _te_tvc_no
        lda te_mouse_cell_x
        sec
        sbc te_vlr_x
        bne +
        jsr te_view_left
        sec
        rts
+       cmp #1
        bne _te_tvc_no
        jsr te_view_right
        sec
        rts
_te_tvc_ud:
        jsr te_ud_x
        cmp te_mouse_cell_x
        bne _te_tvc_no
        lda te_tile_h
        cmp #TE_VIEW_MAX + 1
        bcc _te_tvc_no
        lda te_mouse_cell_y
        cmp #TE_VIEW_UD_Y
        bne +
        jsr te_view_up
        sec
        rts
+       cmp #TE_VIEW_UD_Y + 1
        bne _te_tvc_no
        jsr te_view_down
        sec
        rts
_te_tvc_no:
        clc
        rts

te_vb_a:        .byte 0
te_vb_b:        .byte 0


;=======================================================================================
; Screen drawing.
;=======================================================================================

te_draw_static_ui:
        lda #<TE_CHAR_PANEL
        sta te_rect_char
        lda #0
        sta te_rect_x
        sta te_rect_y
        lda #VIEW_COLS
        sta te_rect_w
        lda #VIEW_ROWS
        sta te_rect_h
        jsr te_fill_rect

        lda #<TE_CHAR_TEXT_BG
        sta te_rect_char
        lda #0
        sta te_rect_x
        sta te_rect_y
        lda #VIEW_COLS
        sta te_rect_w
        lda #1
        sta te_rect_h
        jsr te_fill_rect

        jmp te_draw_title

;---------------------------------------------------------------------------------------
; Thin text: one ROM glyph per PHYSICAL cell (half a logical cell).
;   te_thin_put   A = ROM screen code (0..127), X = physical column, Y = row
;   te_thin_text  X = physical column, Y = row, PTR2 = a 0-ended "thin"-encoded
;                 string (thin_enc.asm); returns X just past it
; te_thin_style picks the paper: 0 = white (text bars, buttons), 1 = panel grey.
; Both preserve Y; te_thin_put preserves X.
;---------------------------------------------------------------------------------------
THIN_AT .macro col, row, text
        lda #<\text
        sta PTR2
        lda #>\text
        sta PTR2+1
        ldx #\col
        ldy #\row
        jsr te_thin_text
.endmacro

te_thin_put:
        and #$7F
        ldz te_thin_style
        beq +
        ora #$80                        ; TE_THINP_CODE = $1580
        sta te_code
        lda #>TE_THINP_CODE
        bra ++
+       sta te_code                     ; TE_THIN_CODE = $1400
        lda #>TE_THIN_CODE
+       sta te_code+1
        txa
; te_put_code: A = physical column, Y = row: the screen word there = te_code.
te_put_code:
        sty snc_row
        jsr fcm_scr_ptr
        ldz #0
        lda te_code
        sta [PTR],z
        inz
        lda te_code+1
        sta [PTR],z
        rts

te_thin_text:
        sty te_tt_row
        ldy #0
-       lda (PTR2),y
        beq +
        phy
        ldy te_tt_row
        jsr te_thin_put
        ply
        inx
        iny
        bra -
+       ldy te_tt_row
        rts

te_code:        .word 0
te_tt_row:      .byte 0
te_thin_style:  .byte 0

        .include "shared/thin_enc.asm"
        .enc "thin"
te_s_edit:      .text "Edit", 0
te_s_exit:      .text "Exit", 0
te_s_edit_col:  .text "Edit colour", 0
te_s_red:       .text "Red", 0
te_s_green:     .text "Green", 0
te_s_blue:      .text "Blue", 0
te_s_pixels:    .text "Pixels: ", 0
te_s_wide:      .text "wide", 0
te_s_thin:      .text "thin", 0
        .enc "none"

te_draw_edit_word:
        #THIN_AT 1, 0, te_s_edit_col
        rts

te_draw_browser_controls:
        lda te_layout                   ; (the browser layout only)
        beq +
        rts
+       lda #<TE_CHAR_TEXT_BG
        sta te_rect_char
        lda #TE_BROWSER_CTRL_X
        sta te_rect_x
        lda #TE_BROWSER_CTRL_Y
        sta te_rect_y
        lda #10
        sta te_rect_w
        lda #1
        sta te_rect_h
        jsr te_fill_rect

        clc
        lda te_browser_scroll
        adc #1
        sta te_dec_value
        lda te_browser_scroll+1
        adc #0
        sta te_dec_value+1
        ldx #TE_BROWSER_CTRL_X * 2 + 1
        ldy #TE_BROWSER_CTRL_Y
        jsr te_draw_decimal

        lda #'-'
        ldx te_num_x
        ldy #TE_BROWSER_CTRL_Y
        jsr te_thin_put
        inc te_num_x

        clc
        lda te_browser_scroll
        adc te_page
        sta te_dec_value
        lda te_browser_scroll+1
        adc te_page+1
        sta te_dec_value+1
        ldx te_num_x
        ldy #TE_BROWSER_CTRL_Y
        jsr te_draw_decimal

        lda #<TE_CHAR_PAGE_UP
        ldx #(TE_BROWSER_CTRL_X + 8)
        ldy #TE_BROWSER_CTRL_Y
        jsr te_set_editor_char
        lda #<TE_CHAR_PAGE_DOWN
        ldx #(TE_BROWSER_CTRL_X + 9)
        ldy #TE_BROWSER_CTRL_Y
        jmp te_set_editor_char

te_draw_decimal:
        stx te_num_x
        sty te_num_y
        lda #0
        sta te_dec_started

        jsr te_dec_digit_1000
        lda te_dec_digit
        beq _te_dd_hundreds
        jsr te_draw_digit
        lda #1
        sta te_dec_started

_te_dd_hundreds:
        jsr te_dec_digit_100
        lda te_dec_digit
        bne _te_dd_draw_hundreds
        lda te_dec_started
        beq _te_dd_tens
        lda #0
_te_dd_draw_hundreds:
        jsr te_draw_digit
        lda #1
        sta te_dec_started

_te_dd_tens:
        jsr te_dec_digit_10
        lda te_dec_digit
        bne _te_dd_draw_tens
        lda te_dec_started
        beq _te_dd_ones
        lda #0
_te_dd_draw_tens:
        jsr te_draw_digit

_te_dd_ones:
        lda te_dec_value
        jmp te_draw_digit

te_dec_digit_1000:
        lda #0
        sta te_dec_digit
_te_dd1000_loop:
        lda te_dec_value+1
        cmp #>1000
        bcc _te_dd1000_done
        bne _te_dd1000_sub
        lda te_dec_value
        cmp #<1000
        bcc _te_dd1000_done
_te_dd1000_sub:
        sec
        lda te_dec_value
        sbc #<1000
        sta te_dec_value
        lda te_dec_value+1
        sbc #>1000
        sta te_dec_value+1
        inc te_dec_digit
        bra _te_dd1000_loop
_te_dd1000_done:
        rts

te_dec_digit_100:
        lda #0
        sta te_dec_digit
_te_dd100_loop:
        lda te_dec_value+1
        bne _te_dd100_sub
        lda te_dec_value
        cmp #100
        bcc _te_dd100_done
_te_dd100_sub:
        sec
        lda te_dec_value
        sbc #100
        sta te_dec_value
        lda te_dec_value+1
        sbc #0
        sta te_dec_value+1
        inc te_dec_digit
        bra _te_dd100_loop
_te_dd100_done:
        rts

te_dec_digit_10:
        lda #0
        sta te_dec_digit
_te_dd10_loop:
        lda te_dec_value+1
        bne _te_dd10_sub
        lda te_dec_value
        cmp #10
        bcc _te_dd10_done
_te_dd10_sub:
        sec
        lda te_dec_value
        sbc #10
        sta te_dec_value
        lda te_dec_value+1
        sbc #0
        sta te_dec_value+1
        inc te_dec_digit
        bra _te_dd10_loop
_te_dd10_done:
        rts

; One thin digit (A = 0..9) at physical column te_num_x, row te_num_y.
te_draw_digit:
        ora #$30
        ldx te_num_x
        ldy te_num_y
        jsr te_thin_put
        inc te_num_x
        rts

te_draw_palette:
        jsr te_rebuild_palette_chars

        lda #<TE_CHAR_PANEL
        sta te_rect_char
        lda #0
        sta te_rect_x
        lda #TE_PALETTE_BUTTON_Y
        sta te_rect_y
        lda #4
        sta te_rect_w
        lda #(TE_PALETTE_H + 1)
        sta te_rect_h
        jsr te_fill_rect

        lda #<TE_CHAR_PAGE_UP
        ldx #TE_PALETTE_X
        ldy #TE_PALETTE_BUTTON_Y
        jsr te_set_editor_char
        lda #<TE_CHAR_PAGE_DOWN
        ldx #(TE_PALETTE_X + 1)
        ldy #TE_PALETTE_BUTTON_Y
        jsr te_set_editor_char
        jsr te_draw_palette_edit_button

        lda #0
        sta te_i
_te_dp_loop:
        clc
        lda #TE_PALETTE_Y
        adc te_i
        tay

        clc
        lda #<TE_CHAR_SOLID_BASE
        adc te_i
        ldx #TE_PALETTE_X
        jsr te_set_editor_char
        clc
        lda #<TE_CHAR_SOLID_BASE
        adc te_i
        ldx #(TE_PALETTE_X + 1)
        jsr te_set_editor_char

        inc te_i
        lda te_i
        cmp #16
        bne _te_dp_loop
        jmp te_position_swatch_box

te_draw_palette_edit_button:
        lda te_selected_color
        bne _te_dpeb_visible
        lda #<TE_CHAR_PANEL
        sta te_rect_char
        lda #0
        sta te_rect_x
        lda #TE_PALETTE_EDIT_Y
        sta te_rect_y
        lda #4
        sta te_rect_w
        lda #1
        sta te_rect_h
        jmp te_fill_rect

_te_dpeb_visible:
        lda #<TE_CHAR_TEXT_BG
        sta te_rect_char
        lda #0
        sta te_rect_x
        lda #TE_PALETTE_EDIT_Y
        sta te_rect_y
        lda #4
        sta te_rect_w
        lda #1
        sta te_rect_h
        jsr te_fill_rect
        #THIN_AT 2, TE_PALETTE_EDIT_Y, te_s_edit
        rts

te_rebuild_palette_chars:
        lda #0
        sta te_i
_te_rpc_loop:
        clc
        lda te_palette_base
        adc te_i
        sta te_fill_color

        clc
        lda #<TE_CHAR_SOLID_BASE
        adc te_i
        pha
        lda #>TE_CHAR_SOLID_BASE
        adc #0
        tax
        pla
        jsr te_fill_solid_char16

        inc te_i
        lda te_i
        cmp #16
        bne _te_rpc_loop
        rts

te_build_grid_color_cache:
        lda #0
        sta te_grid_color_count
        sta te_edit_y
_te_bgcc_row:
        lda #0
        sta te_edit_x
_te_bgcc_col:
        jsr te_read_grid_pixel
        jsr te_add_grid_color

        inc te_edit_x
        lda te_edit_x
        cmp te_grid_w
        bne _te_bgcc_col

        inc te_edit_y
        lda te_edit_y
        cmp te_grid_h
        bne _te_bgcc_row

        jmp te_rebuild_grid_chars

te_add_grid_color:
        sta te_grid_color_value
        ldx #0
_te_agc_find:
        cpx te_grid_color_count
        beq _te_agc_add
        lda te_grid_color_cache,x
        cmp te_grid_color_value
        beq _te_agc_done
        inx
        bra _te_agc_find
_te_agc_add:
        lda te_grid_color_count
        cmp #TE_GRID_SLOTS
        bcs _te_agc_done
        tax
        lda te_grid_color_value
        sta te_grid_color_cache,x
        inc te_grid_color_count
_te_agc_done:
        rts

te_rebuild_grid_chars:
        lda #0
        sta te_i
_te_rgc_loop:
        lda te_i
        cmp te_grid_color_count
        bcs _te_rgc_empty
        tax
        lda te_grid_color_cache,x
        bra _te_rgc_have_color
_te_rgc_empty:
        lda #0
_te_rgc_have_color:
        sta te_fill_color

        clc
        lda #<TE_CHAR_GRID_BASE
        adc te_i
        pha
        lda #>TE_CHAR_GRID_BASE
        adc #0
        tax
        pla
        jsr te_fill_grid_char16

        inc te_i
        lda te_i
        cmp #TE_GRID_SLOTS
        bne _te_rgc_loop
        rts

te_color_to_palette_slot:
        cmp te_palette_base
        bcc _te_ctps_low_nibble
        sec
        sbc te_palette_base
        cmp #16
        bcc _te_ctps_done
_te_ctps_low_nibble:
        and #$0F
_te_ctps_done:
        rts

te_color_to_grid_slot:
        sta te_grid_color_value
        ldx #0
_te_ctgs_find:
        cpx te_grid_color_count
        beq _te_ctgs_add
        lda te_grid_color_cache,x
        cmp te_grid_color_value
        beq _te_ctgs_found
        inx
        bra _te_ctgs_find
_te_ctgs_found:
        txa
        rts

_te_ctgs_add:
        lda te_grid_color_count
        cmp #TE_GRID_SLOTS
        bcs _te_ctgs_fallback
        tax
        stx te_grid_color_slot
        lda te_grid_color_value
        sta te_grid_color_cache,x
        inc te_grid_color_count
        sta te_fill_color

        txa
        clc
        adc #<TE_CHAR_GRID_BASE
        pha
        lda #>TE_CHAR_GRID_BASE
        adc #0
        tax
        pla
        jsr te_fill_grid_char16

        lda te_grid_color_slot
        rts

_te_ctgs_fallback:
        lda te_grid_color_value
        and #$0F
        rts

; The browser page: te_page chars from te_browser_scroll, te_bw to a row. Wide:
; char k of the page is doubled into TE_BDBL_ADDR slot k and drawn on two
; physical cells. Thin: the tileset char itself, one physical cell.
te_draw_browser:
        lda te_layout
        beq ++
        cmp #TE_LAYOUT_PREVIEW
        bne +
        jmp te_draw_preview
+       rts
+       lda te_browser_scroll
        sta te_bchar
        lda te_browser_scroll+1
        sta te_bchar+1
        lda #0
        sta te_browser_index
        lda #TE_BROWSER_Y
        sta te_browser_row
_te_db_row:
        lda #0
        sta te_browser_col
_te_db_col:
        lda te_wide
        beq _te_db_thin
        lda te_bchar
        ldx te_bchar+1
        ldy te_browser_index
        jsr te_dbl_doc_char
        lda te_browser_index            ; code = TE_BDBL_CODE + 2k
        asl
        sta te_code
        lda #>TE_BDBL_CODE
        adc #0
        sta te_code+1
        lda te_browser_col
        asl
        adc #TE_BROWSER_X * 2
        ldy te_browser_row
        pha
        jsr te_put_code
        inc te_code                     ; even: never carries
        pla
        inc a
        jsr te_put_code
        inc te_browser_index
        bra _te_db_next
_te_db_thin:
        clc                             ; code = CHAR_CODE_BASE + char
        lda te_bchar
        adc #<CHAR_CODE_BASE
        sta te_code
        lda te_bchar+1
        adc #>CHAR_CODE_BASE
        sta te_code+1
        clc
        lda te_browser_col
        adc #TE_BROWSER_X * 2
        ldy te_browser_row
        jsr te_put_code
_te_db_next:
        inc te_bchar
        bne +
        inc te_bchar+1
+       inc te_browser_col
        lda te_browser_col
        cmp te_bw
        bne _te_db_col

        inc te_browser_row
        lda te_browser_row
        cmp #(TE_BROWSER_Y + TE_BROWSER_H)
        bne _te_db_row
        rts

; The preview: the tile's chars as built, te_pv_cols x te_pv_rows of them from
; physical column te_pv_x, row TE_BROWSER_Y. Wide, char k (row-major) is
; doubled into TE_BDBL_ADDR slot k, which the browser isn't using.
te_draw_preview:
        lda #<TE_CHAR_PANEL             ; clear right of the grid area
        sta te_rect_char
        clc
        lda #TE_GRID_X
        adc te_grid_area_w
        sta te_rect_x
        sec
        lda #VIEW_COLS
        sbc te_rect_x
        sta te_rect_w
        lda #TE_BROWSER_Y
        sta te_rect_y
        lda #TE_BROWSER_H
        sta te_rect_h
        jsr te_fill_rect

        lda te_selected_char
        sta te_pv_row_char
        lda te_selected_char+1
        sta te_pv_row_char+1
        lda #0
        sta te_pv_r
        sta te_pv_k
_te_dp_row:
        lda te_pv_row_char
        sta te_bchar
        lda te_pv_row_char+1
        sta te_bchar+1
        lda #0
        sta te_pv_c
_te_dp_col:
        clc                             ; Y = the screen row
        lda te_pv_r
        adc #TE_BROWSER_Y
        sta te_browser_row
        lda te_wide
        beq _te_dp_thin
        lda te_bchar
        ldx te_bchar+1
        ldy te_pv_k
        jsr te_dbl_doc_char
        lda te_pv_k                     ; code = TE_BDBL_CODE + 2k
        asl
        sta te_code
        lda #>TE_BDBL_CODE
        adc #0
        sta te_code+1
        lda te_pv_c
        asl
        clc
        adc te_pv_x
        ldy te_browser_row
        pha
        jsr te_put_code
        inc te_code                     ; even: never carries
        pla
        inc a
        jsr te_put_code
        inc te_pv_k
        bra _te_dp_next
_te_dp_thin:
        clc                             ; code = CHAR_CODE_BASE + char
        lda te_bchar
        adc #<CHAR_CODE_BASE
        sta te_code
        lda te_bchar+1
        adc #>CHAR_CODE_BASE
        sta te_code+1
        clc
        lda te_pv_c
        adc te_pv_x
        ldy te_browser_row
        jsr te_put_code
_te_dp_next:
        inc te_bchar
        bne +
        inc te_bchar+1
+       inc te_pv_c
        lda te_pv_c
        cmp te_pv_cols
        bne _te_dp_col

        clc                             ; next row of the tile
        lda te_pv_row_char
        adc te_tile_w
        sta te_pv_row_char
        bcc +
        inc te_pv_row_char+1
+       inc te_pv_r
        lda te_pv_r
        cmp te_pv_rows
        bne _te_dp_row
        rts

; Carry clear if the active char shows in the preview: A = its column,
; Y = its row there, te_pv_k = its doubled slot (wide).
te_preview_spot:
        sec                             ; offset in the tile
        lda te_active_char
        sbc te_selected_char
        sta te_off
        lda te_active_char+1
        sbc te_selected_char+1
        sta te_off+1
        bcc _te_ps_no                   ; (not this tile)
        ldy #0                          ; row = offset / w, column the rest
_te_ps_div:
        lda te_off+1
        bne _te_ps_sub
        lda te_off
        cmp te_tile_w
        bcc _te_ps_divided
_te_ps_sub:
        sec
        lda te_off
        sbc te_tile_w
        sta te_off
        lda te_off+1
        sbc #0
        sta te_off+1
        iny
        bra _te_ps_div
_te_ps_divided:
        cmp te_pv_cols
        bcs _te_ps_no
        cpy te_pv_rows
        bcs _te_ps_no
        pha                             ; slot = row * cols + column
        sty MULTINA
        lda te_pv_cols
        sta MULTINB
        lda #0
        sta MULTINA+1
        sta MULTINA+2
        sta MULTINA+3
        sta MULTINB+1
        sta MULTINB+2
        sta MULTINB+3
        pla
        pha
        clc
        adc MULTOUT
        sta te_pv_k
        pla
        clc
        rts
_te_ps_no:
        sec
        rts

; Double tileset char A (low) / X (high) into doubled-browser slot Y.
te_dbl_doc_char:
        sty te_dk
        jsr te_set_src_char
        lda #<te_dbl_in
        ldx #>te_dbl_in
        ldy #0
        jsr te_set_dst
        lda #64
        sta te_dm_cnt
        lda #0
        sta te_dm_cnt+1
        jsr te_dma
        jsr te_double_buf
        lda te_dk                       ; TE_BDBL_ADDR + k * 128
        lsr
        tax
        lda #0
        ror
        pha
        txa
        clc
        adc #>TE_BDBL_ADDR
        tax
        pla
        ldy #`TE_BDBL_ADDR
        jmp te_put_dbl_out

; te_dbl_out (128 bytes) -> A low / X high / Y bank.
te_put_dbl_out:
        jsr te_set_dst
        lda #<te_dbl_out
        ldx #>te_dbl_out
        ldy #0
        jsr te_set_src
        lda #128
        sta te_dm_cnt
        lda #0
        sta te_dm_cnt+1
        jmp te_dma

; te_dbl_in (an 8x8 char) -> te_dbl_out, every pixel twice: the left 4 pixels
; of each row as one 8x8 char, then the right 4 (the game's doubled layout).
te_double_buf:
        ldx #0
-       lda te_dbl_in+0,x
        sta te_dbl_out+0,x
        sta te_dbl_out+1,x
        lda te_dbl_in+1,x
        sta te_dbl_out+2,x
        sta te_dbl_out+3,x
        lda te_dbl_in+2,x
        sta te_dbl_out+4,x
        sta te_dbl_out+5,x
        lda te_dbl_in+3,x
        sta te_dbl_out+6,x
        sta te_dbl_out+7,x
        lda te_dbl_in+4,x
        sta te_dbl_out+64,x
        sta te_dbl_out+65,x
        lda te_dbl_in+5,x
        sta te_dbl_out+66,x
        sta te_dbl_out+67,x
        lda te_dbl_in+6,x
        sta te_dbl_out+68,x
        sta te_dbl_out+69,x
        lda te_dbl_in+7,x
        sta te_dbl_out+70,x
        sta te_dbl_out+71,x
        txa
        clc
        adc #8
        tax
        cpx #64
        bne -
        rts

; Wide: after a pixel is painted, refresh the active char's doubled copy if
; the browser shows it.
te_refresh_browser_char:
        lda te_wide
        beq ++
        lda te_layout
        beq +
        cmp #TE_LAYOUT_PREVIEW          ; (the preview's copy, if it shows)
        bne ++
        jsr te_preview_spot
        bcs ++
        lda te_active_char
        ldx te_active_char+1
        ldy te_pv_k
        jmp te_dbl_doc_char
+       sec
        lda te_active_char
        sbc te_browser_scroll
        tay
        lda te_active_char+1
        sbc te_browser_scroll+1
        bne +
        cpy #TE_BROWSER_PAGE_WIDE
        bcs +
        lda te_active_char
        ldx te_active_char+1
        jmp te_dbl_doc_char
+       rts

; Editor char A = slot from te_dbl_in: stored as drawn and doubled.
te_store_echar:
        sta te_dk
        lsr                             ; TE_ECH_ADDR + slot * 64
        lsr
        clc
        adc #>TE_ECH_ADDR
        tax
        lda te_dk
        asl
        asl
        asl
        asl
        asl
        asl
        ldy #`TE_ECH_ADDR
        jsr te_set_dst
        lda #<te_dbl_in
        ldx #>te_dbl_in
        ldy #0
        jsr te_set_src
        lda #64
        sta te_dm_cnt
        lda #0
        sta te_dm_cnt+1
        jsr te_dma
        jsr te_double_buf
        lda te_dk                       ; TE_EDBL_ADDR + slot * 128
        lsr
        tax
        lda #0
        ror
        pha
        txa
        clc
        adc #>TE_EDBL_ADDR
        tax
        pla
        ldy #`TE_EDBL_ADDR
        jmp te_put_dbl_out

; LOAD_CHAR slot, src: a bitmap in this program -> editor char slot.
te_load_echar:
        pha
        ldy #63
-       lda (PTR2),y
        sta te_dbl_in,y
        dey
        bpl -
        pla
        jmp te_store_echar

; The thin font: ROM glyphs 0..127 (THIN_ROM_CHARSET, mixed case), black on
; white at TE_THIN_ADDR and black on the panel grey at TE_THINP_ADDR.
te_build_thin_font:
        lda #TE_PAPER
        sta te_tf_paper
        lda #`TE_THIN_ADDR
        sta te_tf_bank
        lda #>TE_THIN_ADDR
        jsr _te_btf_set
        lda #TE_PANEL_GREY
        sta te_tf_paper
        lda #>TE_THINP_ADDR
_te_btf_set:
        sta te_tf_dst+1
        lda #0
        sta te_tf_dst
        sta te_tf_code
_te_btf_glyph:
        lda te_tf_code                  ; THIN_ROM_CHARSET + code * 8
        sta te_dm_src
        lda #0
        sta te_dm_src+1
        asl te_dm_src
        rol te_dm_src+1
        asl te_dm_src
        rol te_dm_src+1
        asl te_dm_src
        rol te_dm_src+1
        clc
        lda te_dm_src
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
        ldy #0                          ; 8 rows of bits -> 64 pixels
        ldx #0
_te_btf_row:
        lda te_glyph_rows,y
        sta te_glyph_bits
        lda #8
        sta te_glyph_n
-       asl te_glyph_bits
        lda te_tf_paper
        bcc +
        lda #TE_INK
+       sta te_dbl_in,x
        inx
        dec te_glyph_n
        bne -
        iny
        cpy #8
        bne _te_btf_row
        lda te_tf_dst
        ldx te_tf_dst+1
        ldy te_tf_bank
        jsr te_set_dst
        lda #<te_dbl_in
        ldx #>te_dbl_in
        ldy #0
        jsr te_set_src
        lda #64
        sta te_dm_cnt
        lda #0
        sta te_dm_cnt+1
        jsr te_dma
        clc
        lda te_tf_dst
        adc #64
        sta te_tf_dst
        bcc +
        inc te_tf_dst+1
+       inc te_tf_code
        bpl _te_btf_glyph               ; 128 glyphs
        rts

te_tf_paper:    .byte 0
te_tf_bank:     .byte 0
te_tf_dst:      .word 0
te_tf_code:     .byte 0
te_bchar:       .word 0
te_dk:          .byte 0
te_dbl_in:      .fill 64
te_dbl_out:     .fill 128

te_draw_grid:
        lda te_active_char
        sta te_saved_active_char
        lda te_active_char+1
        sta te_saved_active_char+1
        lda #0
        sta te_grid_display_y
_te_dg_row:
        lda #0
        sta te_grid_display_x
_te_dg_col:
        jsr te_display_to_edit_origin
        jsr te_read_grid_pixel
        jsr te_color_to_grid_slot
        clc
        adc #<TE_CHAR_GRID_BASE
        jsr te_put_grid_cell

        inc te_grid_display_x
        lda te_grid_display_x
        cmp te_grid_display_w
        bne _te_dg_col

        inc te_grid_display_y
        lda te_grid_display_y
        cmp te_grid_display_h
        bne _te_dg_row
        lda te_saved_active_char
        sta te_active_char
        lda te_saved_active_char+1
        sta te_active_char+1
        rts

te_clear_grid_area:
        lda #<TE_CHAR_PANEL
        sta te_rect_char
        lda #TE_GRID_X
        sta te_rect_x
        lda #TE_GRID_Y
        sta te_rect_y
        lda te_grid_area_w              ; (the up/down buttons' column too)
        sta te_rect_w
        lda #TE_GRID_SCREEN_H
        sta te_rect_h
        jmp te_fill_rect

te_display_to_edit_origin:
        lda te_grid_display_x
        ldx te_grid_scale_shift
        beq +
        asl
+       sta te_edit_x
        lda te_grid_display_y
        ldx te_grid_scale_shift
        beq +
        asl
+       sta te_edit_y
        rts

te_resize_grid:
        jsr te_recalc_tile_cells
        jsr te_build_grid_color_cache
        jsr te_clear_grid_area
        jsr te_draw_grid
        jsr te_select_base_char_as_active
        jmp te_draw_title

te_fill_rect:
        lda te_rect_y
        sta te_rect_cur_y
        lda te_rect_h
        sta te_rect_rows_left
_te_fr_row:
        lda te_rect_x
        sta te_rect_cur_x
        lda te_rect_w
        sta te_rect_cols_left
_te_fr_col:
        lda te_rect_char
        ldx te_rect_cur_x
        ldy te_rect_cur_y
        jsr te_set_editor_char
        inc te_rect_cur_x
        dec te_rect_cols_left
        bne _te_fr_col
        inc te_rect_cur_y
        dec te_rect_rows_left
        bne _te_fr_row
        rts

;=======================================================================================
; Mouse hit testing / editing.
;=======================================================================================

te_handle_mouse:
        jsr te_mouse_to_cell
        lda te_editor_mode
        beq _te_hm_tile_mode
        jmp te_handle_palette_editor_mouse

_te_hm_tile_mode:
        jsr te_update_grid_hover_char
        lda mouse_buttons
        and #MOUSE_BUTTON_LEFT
        bne _te_hm_pressed
        lda #0
        sta te_mouse_left_latch
        rts

_te_hm_pressed:
        lda te_mouse_left_latch
        bne _te_hm_drag_paint
        lda #1
        sta te_mouse_left_latch

        jsr te_try_palette_click
        bcs _te_hm_done
        jsr te_try_view_click
        bcs _te_hm_done
        lda te_mouse_cell_y             ; the title: "#<id>" the next layout,
        bne ++                          ; "Pixels: wide / thin" the pixels
        lda te_mouse_cell_x
        cmp #TE_TITLE_ID_X + 2          ; (logical 0..2: "#" and 4 digits)
        bcs +
        jmp te_next_layout
+       sec
        sbc #TE_PIX_X
        cmp #TE_PIX_W
        bcs +
        jmp te_toggle_wide
+       jsr te_try_browser_click
        bcs _te_hm_done
_te_hm_drag_paint:
        jsr te_try_grid_paint
_te_hm_done:
        rts

te_try_palette_click:
        lda te_mouse_cell_y
        cmp #TE_PALETTE_EDIT_Y
        bne _te_tpc_page_buttons
        lda te_mouse_cell_x
        cmp #4
        bcs _te_tpc_no
        lda te_selected_color
        beq _te_tpc_no
        jsr te_enter_palette_editor
        sec
        rts

_te_tpc_page_buttons:
        lda te_mouse_cell_y
        cmp #TE_PALETTE_BUTTON_Y
        bne _te_tpc_swatch
        lda te_mouse_cell_x
        cmp #TE_PALETTE_X
        bne _te_tpc_check_down_button
        jsr te_palette_page_up
        sec
        rts
_te_tpc_check_down_button:
        cmp #(TE_PALETTE_X + 1)
        bne _te_tpc_no
        jsr te_palette_page_down
        sec
        rts

_te_tpc_swatch:
        lda te_mouse_cell_x
        cmp #TE_PALETTE_X
        bcc _te_tpc_no
        cmp #(TE_PALETTE_X + 2)
        bcs _te_tpc_no
        lda te_mouse_cell_y
        cmp #TE_PALETTE_Y
        bcc _te_tpc_no
        cmp #(TE_PALETTE_Y + TE_PALETTE_H)
        bcs _te_tpc_no
        sec
        sbc #TE_PALETTE_Y
        clc
        adc te_palette_base
        sta te_selected_color
        jsr te_draw_palette
        sec
        rts
_te_tpc_no:
        clc
        rts

te_palette_page_up:
        lda te_palette_base
        bne _te_ppu_do
        rts
_te_ppu_do:
        sec
        sbc #TE_PALETTE_PAGE_STEP
        sta te_palette_base
        sta te_selected_color
        jsr te_draw_palette
        jmp te_draw_grid

te_palette_page_down:
        lda te_palette_base
        cmp #TE_PALETTE_MAX_BASE
        bcc _te_ppd_do
        rts
_te_ppd_do:
        clc
        adc #TE_PALETTE_PAGE_STEP
        sta te_palette_base
        sta te_selected_color
        jsr te_draw_palette
        jmp te_draw_grid

te_try_browser_click:
        lda te_layout
        beq _te_tbc_full
        cmp #TE_LAYOUT_PREVIEW
        beq _te_tbc_preview
        lda te_mouse_cell_y             ; wide grid: a click on the side panel
        beq _te_tbc_side_no             ; moves on to the preview
        lda te_mouse_cell_x
        cmp #TE_PANEL_X
        bcc _te_tbc_side_no
        jsr te_next_layout
        sec
        rts
_te_tbc_side_no:
        clc
        rts

; Preview: a click on a char shows that corner of the tile on the grid.
_te_tbc_preview:
        sec
        lda te_mouse_cell_y
        sbc #TE_BROWSER_Y
        bcc _te_tbc_side_no
        cmp te_pv_rows
        bcs _te_tbc_side_no
        sta MULTINA                     ; char = first + row * w + col
        sec
        lda te_mouse_phys_x
        sbc te_pv_x
        bcc _te_tbc_side_no
        ldx te_wide
        beq +
        lsr
+       cmp te_pv_cols
        bcs _te_tbc_side_no
        sta te_browser_pick_col
        lda te_tile_w
        sta MULTINB
        lda #0
        sta MULTINA+1
        sta MULTINA+2
        sta MULTINA+3
        sta MULTINB+1
        sta MULTINB+2
        sta MULTINB+3
        clc
        lda MULTOUT
        adc te_browser_pick_col
        sta te_find_char
        lda MULTOUT+1
        adc #0
        sta te_find_char+1
        clc
        lda te_find_char
        adc te_selected_char
        sta te_find_char
        lda te_find_char+1
        adc te_selected_char+1
        sta te_find_char+1
        ldx te_cur_tile
        jmp _te_tbc_tile
_te_tbc_full:
        lda te_mouse_cell_y
        cmp #TE_BROWSER_CTRL_Y
        bne _te_tbc_grid
        lda te_mouse_cell_x
        cmp #(TE_BROWSER_CTRL_X + 8)
        bne _te_tbc_check_down_button
        jsr te_browser_scroll_up
        sec
        rts
_te_tbc_check_down_button:
        cmp #(TE_BROWSER_CTRL_X + 9)
        bne _te_tbc_no
        jsr te_browser_scroll_down
        sec
        rts

_te_tbc_grid:
        lda te_mouse_cell_x
        cmp #TE_BROWSER_X
        bcc _te_tbc_no
        cmp #(TE_BROWSER_X + TE_BROWSER_W)
        bcs _te_tbc_no

        lda te_mouse_cell_y
        cmp #TE_BROWSER_Y
        bcc _te_tbc_no
        cmp #(TE_BROWSER_Y + TE_BROWSER_H)
        bcs _te_tbc_no

        sec
        lda te_mouse_cell_y
        sbc #TE_BROWSER_Y
        sta te_browser_pick_row
        sec                             ; column: a logical cell wide, a
        lda te_mouse_cell_x             ; physical cell thin
        sbc #TE_BROWSER_X
        ldx te_wide
        bne +
        sec
        lda te_mouse_phys_x
        sbc #TE_BROWSER_X * 2
+       sta te_browser_pick_col

        lda te_browser_pick_row         ; char = scroll + row * te_bw + col
        sta MULTINA
        lda te_bw
        sta MULTINB
        lda #0
        sta MULTINA+1
        sta MULTINA+2
        sta MULTINA+3
        sta MULTINB+1
        sta MULTINB+2
        sta MULTINB+3
        clc
        lda MULTOUT
        adc te_browser_pick_col
        sta te_find_char
        lda MULTOUT+1
        adc #0
        sta te_find_char+1
        clc
        lda te_find_char
        adc te_browser_scroll
        sta te_find_char
        lda te_find_char+1
        adc te_browser_scroll+1
        sta te_find_char+1
        jsr te_tile_of_char
        bcc _te_tbc_tile
        lda te_find_char+1              ; past the last tile: an empty slot makes
        cmp #>TE_DOC_CHARS              ; a new tile (the editor's own chars at
        bcc _te_tbc_new                 ; the end make nothing)
        bne _te_tbc_eat
        lda te_find_char
        cmp #<TE_DOC_CHARS
        bcs _te_tbc_eat
_te_tbc_new:
        jsr te_add_tile
        bcc +
        jsr te_flash_border
        bra _te_tbc_eat
+       jsr te_show_tile
        bra _te_tbc_eat
_te_tbc_tile:
        jsr te_select_tile
        ; show the clicked char's corner of the tile: offset = row * w + col
        sec
        lda te_find_char
        sbc te_selected_char
        sta te_off
        lda te_find_char+1
        sbc te_selected_char+1
        sta te_off+1
        ldy #0
_te_tbc_div:
        lda te_off+1
        bne _te_tbc_sub
        lda te_off
        cmp te_tile_w
        bcc _te_tbc_divided
_te_tbc_sub:
        sec
        lda te_off
        sbc te_tile_w
        sta te_off
        lda te_off+1
        sbc #0
        sta te_off+1
        iny
        bra _te_tbc_div
_te_tbc_divided:
        sta te_view_cx
        sty te_view_cy
        jsr te_fit_view
        jsr te_show_tile
        lda te_find_char                ; the yellow box stays on the char clicked,
        sta te_active_char              ; not the tile's first one
        lda te_find_char+1
        sta te_active_char+1
        jsr te_position_browser_cursor
_te_tbc_eat:
        sec
        rts

_te_tbc_no:
        clc
        rts

te_try_grid_paint:
        jsr te_mouse_on_grid
        bcs _te_tgp_no

        jsr te_display_to_edit_origin
        jsr te_draw_one_grid_cell
        jsr te_write_selected_grid_cell
        jsr te_refresh_browser_char
        jsr te_position_browser_cursor
        sec
        rts

_te_tgp_no:
        clc
        rts

; Carry clear, and te_grid_display_x / _y = the grid pixel, if the mouse is on
; the grid (a pixel is a logical cell wide, or a physical cell thin).
te_mouse_on_grid:
        lda te_wide
        beq +
        sec
        lda te_mouse_cell_x
        sbc #TE_GRID_X
        bra ++
+       sec
        lda te_mouse_phys_x
        sbc #TE_GRID_X * 2
+       bcc _te_mog_no
        cmp te_grid_display_w
        bcs _te_mog_no
        sta te_grid_display_x
        sec
        lda te_mouse_cell_y
        sbc #TE_GRID_Y
        bcc _te_mog_no
        cmp te_grid_display_h
        bcs _te_mog_no
        sta te_grid_display_y
        clc
        rts
_te_mog_no:
        sec
        rts

te_update_grid_hover_char:
        jsr te_mouse_on_grid
        bcs _te_ughc_done

        jsr te_display_to_edit_origin
        jsr te_select_active_char_from_grid
        jmp te_position_browser_cursor
_te_ughc_done:
        rts

;=======================================================================================
; Palette editor.
;=======================================================================================

te_enter_palette_editor:
        lda te_selected_color
        bne _te_epe_ok
        rts
_te_epe_ok:
        lda #1
        sta te_editor_mode
        ; Treat the click that opened this screen as already consumed until release.
        lda #1
        sta te_mouse_left_latch
        jsr te_load_palette_rgb
        jsr te_draw_palette_editor_screen
        lda SPRITE_ENABLE
        and #%11111001                 ; (no browser box, no swatch box)
        sta SPRITE_ENABLE
        rts

te_exit_palette_editor:
        lda #0
        sta te_editor_mode
        ; Treat the click that closed this screen as already consumed until release.
        lda #1
        sta te_mouse_left_latch
        jsr te_draw_static_ui
        jsr te_draw_palette
        jsr te_draw_browser_controls
        jsr te_draw_browser
        jsr te_draw_grid
        jsr te_position_browser_cursor
        rts

te_handle_palette_editor_mouse:
        lda mouse_buttons
        and #MOUSE_BUTTON_LEFT
        bne _te_hpem_pressed
        lda #0
        sta te_mouse_left_latch
        rts

_te_hpem_pressed:
        lda te_mouse_left_latch
        bne _te_hpem_drag
        lda #1
        sta te_mouse_left_latch

        jsr te_try_palette_editor_button
        bcs _te_hpem_done
_te_hpem_drag:
        jsr te_try_palette_editor_slider
_te_hpem_done:
        rts

te_try_palette_editor_button:
        lda te_mouse_cell_y
        cmp #TE_PAL_EXIT_Y
        bne _te_tpeb_no
        lda te_mouse_cell_x
        cmp #4
        bcs _te_tpeb_no
        jsr te_exit_palette_editor
        sec
        rts
_te_tpeb_no:
        clc
        rts

te_try_palette_editor_slider:
        lda te_mouse_cell_x
        cmp #TE_PAL_SLIDER_X
        bcc _te_tpes_no
        sec
        sbc #TE_PAL_SLIDER_X
        cmp #TE_PAL_SLIDER_W
        bcs _te_tpes_no
        sta te_palette_slider_value

        lda te_mouse_cell_y
        cmp #TE_PAL_R_ROW
        bne _te_tpes_check_g
        lda te_palette_slider_value
        sta te_palette_r
        bra _te_tpes_apply
_te_tpes_check_g:
        cmp #TE_PAL_G_ROW
        bne _te_tpes_check_b
        lda te_palette_slider_value
        sta te_palette_g
        bra _te_tpes_apply
_te_tpes_check_b:
        cmp #TE_PAL_B_ROW
        bne _te_tpes_no
        lda te_palette_slider_value
        sta te_palette_b
_te_tpes_apply:
        jsr te_apply_palette_rgb
        jsr te_draw_palette_editor_screen
        sec
        rts
_te_tpes_no:
        clc
        rts

te_draw_palette_editor_screen:
        jsr te_rebuild_palette_chars

        lda #<TE_CHAR_PANEL
        sta te_rect_char
        lda #0
        sta te_rect_x
        sta te_rect_y
        lda #VIEW_COLS
        sta te_rect_w
        lda #VIEW_ROWS
        sta te_rect_h
        jsr te_fill_rect

        lda #<TE_CHAR_TEXT_BG
        sta te_rect_char
        lda #0
        sta te_rect_x
        sta te_rect_y
        lda #VIEW_COLS
        sta te_rect_w
        lda #1
        sta te_rect_h
        jsr te_fill_rect

        jsr te_draw_edit_word
        jsr te_draw_palette_editor_header
        jsr te_draw_palette_editor_sliders
        jsr te_draw_palette_editor_preview
        jmp te_draw_palette_editor_exit

te_draw_palette_editor_header:
        inx                             ; after "Edit colour " (te_draw_edit_word)
        lda te_selected_color
        sta te_dec_value
        lda #0
        sta te_dec_value+1
        ldy #0
        jmp te_draw_decimal

; Each slider: its name right-aligned before the bar (thin, on the panel).
te_draw_palette_editor_sliders:
        lda te_palette_r
        sta te_palette_slider_value
        lda #<te_s_red
        ldx #>te_s_red
        ldy #TE_PAL_R_ROW
        jsr te_draw_palette_slider

        lda te_palette_g
        sta te_palette_slider_value
        lda #<te_s_green
        ldx #>te_s_green
        ldy #TE_PAL_G_ROW
        jsr te_draw_palette_slider

        lda te_palette_b
        sta te_palette_slider_value
        lda #<te_s_blue
        ldx #>te_s_blue
        ldy #TE_PAL_B_ROW
        jmp te_draw_palette_slider

te_draw_palette_slider:
        sta PTR2
        stx PTR2+1
        sty te_palette_slider_row
        ldy #0                          ; its length -> start column
-       lda (PTR2),y
        beq +
        iny
        bra -
+       sty te_palette_slider_label
        sec
        lda #TE_PAL_SLIDER_X * 2 - 1
        sbc te_palette_slider_label
        tax
        ldy te_palette_slider_row
        lda #1
        sta te_thin_style
        jsr te_thin_text
        lda #0
        sta te_thin_style

        lda #0
        sta te_i
_te_dps_loop:
        lda te_i
        cmp te_palette_slider_value
        bne _te_dps_bg
        lda #<TE_CHAR_FRAME
        bra _te_dps_have_char
_te_dps_bg:
        lda #<TE_CHAR_TEXT_BG
_te_dps_have_char:
        pha
        clc
        lda #TE_PAL_SLIDER_X
        adc te_i
        tax
        ldy te_palette_slider_row
        pla
        jsr te_set_editor_char

        inc te_i
        lda te_i
        cmp #TE_PAL_SLIDER_W
        bne _te_dps_loop

        lda te_palette_slider_value
        sta te_dec_value
        lda #0
        sta te_dec_value+1
        lda #TE_CHAR_PANEL              ; (a shorter number leaves no old digit)
        ldx #TE_PAL_VALUE_X
        ldy te_palette_slider_row
        jsr te_set_editor_char
        lda #1
        sta te_thin_style
        ldx #TE_PAL_VALUE_X * 2
        ldy te_palette_slider_row
        jsr te_draw_decimal
        lda #0
        sta te_thin_style
        rts

te_draw_palette_editor_preview:
        lda te_selected_color
        jsr te_color_to_palette_slot
        clc
        adc #<TE_CHAR_SOLID_BASE
        sta te_rect_char
        lda #TE_PAL_PREVIEW_X
        sta te_rect_x
        lda #TE_PAL_PREVIEW_Y
        sta te_rect_y
        lda #TE_PAL_PREVIEW_SIZE
        sta te_rect_w
        sta te_rect_h
        jmp te_fill_rect

te_draw_palette_editor_exit:
        lda #<TE_CHAR_TEXT_BG
        sta te_rect_char
        lda #0
        sta te_rect_x
        lda #TE_PAL_EXIT_Y
        sta te_rect_y
        lda #4
        sta te_rect_w
        lda #1
        sta te_rect_h
        jsr te_fill_rect
        #THIN_AT 2, TE_PAL_EXIT_Y, te_s_exit
        rts

te_load_palette_rgb:
        ldx te_selected_color
        lda te_palette_red,x
        and #$0F
        sta te_palette_r
        lda te_palette_green,x
        and #$0F
        sta te_palette_g
        lda te_palette_blue,x
        and #$0F
        sta te_palette_b
        rts

te_apply_palette_rgb:
        lda te_selected_color
        bne _te_apr_not_zero
        jmp te_lock_palette_zero
_te_apr_not_zero:
        ldx te_selected_color
        lda te_palette_r
        jsr te_nibble_to_palette_byte
        sta $D100,x
        sta te_palette_red,x
        lda te_palette_g
        jsr te_nibble_to_palette_byte
        sta $D200,x
        sta te_palette_green,x
        lda te_palette_b
        jsr te_nibble_to_palette_byte
        sta $D300,x
        sta te_palette_blue,x
        rts

te_apply_palette_shadow:
        jsr te_lock_palette_zero
        lda #0
        sta te_i
_te_aps_loop:
        ldx te_i
        lda te_palette_red,x
        sta $D100,x
        lda te_palette_green,x
        sta $D200,x
        lda te_palette_blue,x
        sta $D300,x
        inc te_i
        bne _te_aps_loop
        rts

te_lock_palette_zero:
        lda #0
        sta te_palette_red
        sta te_palette_green
        sta te_palette_blue
        sta $D100
        sta $D200
        sta $D300
        rts

te_nibble_to_palette_byte:
        and #$0F
        sta te_palette_channel_tmp
        asl
        asl
        asl
        asl
        ora te_palette_channel_tmp
        rts

te_draw_one_grid_cell:
        lda te_selected_color
        jsr te_color_to_grid_slot
        clc
        adc #<TE_CHAR_GRID_BASE
        ; fall through
; Grid colour char A (an editor slot) at grid pixel te_grid_display_x / _y:
; wide, one logical cell (the doubled char); thin, one physical cell (as drawn).
te_put_grid_cell:
        pha
        clc
        lda #TE_GRID_Y
        adc te_grid_display_y
        tay
        lda te_wide
        beq +
        clc
        lda #TE_GRID_X
        adc te_grid_display_x
        tax
        pla
        jmp te_set_editor_char
+       pla
        ora #<TE_ECH_CODE               ; $1480 + slot
        sta te_code
        lda #>TE_ECH_CODE
        sta te_code+1
        clc
        lda #TE_GRID_X * 2
        adc te_grid_display_x
        jmp te_put_code

; Editor char A (slot) on logical cell X, row Y: its doubled halves on the two
; physical cells. Preserves X and Y (callers loop on them).
te_set_editor_char:
        sta te_dk
        sty snc_row
        txa
        asl
        jsr fcm_scr_ptr
        lda te_dk                       ; TE_EDBL_CODE + 2 * slot
        asl
        ldz #0
        sta [PTR],z
        inz
        lda #>TE_EDBL_CODE
        sta [PTR],z
        inz
        lda te_dk
        asl
        ora #1
        sta [PTR],z
        inz
        lda #>TE_EDBL_CODE
        sta [PTR],z
        rts

; PTR = tileset char A (low) / X (high) in CHAR_DATA (the export reads it).
te_prepare_char_ptr16:
        sta te_active_char_tmp
        stx te_active_char_tmp+1
        lda te_active_char
        pha
        lda te_active_char+1
        pha
        lda te_active_char_tmp
        sta te_active_char
        lda te_active_char_tmp+1
        sta te_active_char+1
        jsr te_active_char_ptr
        pla
        sta te_active_char+1
        pla
        sta te_active_char
        rts
te_active_char_tmp: .word 0

; Editor char A (slot; X ignored) filled with te_fill_color.
te_fill_solid_char16:
        pha
        ldx #63
        lda te_fill_color
-       sta te_dbl_in,x
        dex
        bpl -
        pla
        jmp te_store_echar

; A grid colour char: te_fill_color with a dark line on the top and left.
te_fill_grid_char16:
        pha
        ldx #63
        lda te_fill_color
-       sta te_dbl_in,x
        dex
        bpl -
        lda #$0B
        ldx #7
-       sta te_dbl_in,x
        dex
        bpl -
        ldx #56
-       sta te_dbl_in,x
        txa
        sec
        sbc #8
        tax
        lda #$0B
        bcs -
        pla
        jmp te_store_echar

te_mouse_to_cell:
        lda mouse_x+1
        beq _te_mtc_x_low
        cmp #1
        beq _te_mtc_x_high1
        bmi _te_mtc_x_min
        lda #(VIEW_COLS - 1)
        bra _te_mtc_x_store
_te_mtc_x_min:
        lda #0
        bra _te_mtc_x_store
_te_mtc_x_low:
        lda mouse_x
        lsr
        lsr
        lsr
        bra _te_mtc_x_store
_te_mtc_x_high1:
        lda mouse_x
        lsr
        lsr
        lsr
        clc
        adc #32
        cmp #VIEW_COLS
        bcc _te_mtc_x_store
        lda #(VIEW_COLS - 1)
_te_mtc_x_store:
        sta te_mouse_cell_x
        asl                             ; physical column: x / 4 (cell * 2, +1
        sta te_mouse_phys_x             ; in the cell's right half)
        lda mouse_x+1
        bmi _te_mtc_px_done             ; (off the left: column 0)
        lda mouse_x
        and #4
        beq _te_mtc_px_done
        lda mouse_x+1                   ; past x = 319 the cell was clamped:
        beq _te_mtc_px_right            ; stay on the last column
        lda mouse_x
        cmp #<320
        bcs _te_mtc_px_done
_te_mtc_px_right:
        inc te_mouse_phys_x
_te_mtc_px_done:
        lda mouse_y
        lsr
        lsr
        lsr
        cmp #VIEW_ROWS
        bcc +
        lda #(VIEW_ROWS - 1)
+       sta te_mouse_cell_y
        rts

te_browser_scroll_up:
        lda te_browser_scroll+1
        bne _te_bsu_do
        lda te_browser_scroll
        bne _te_bsu_do
        rts
_te_bsu_do:
        sec
        lda te_browser_scroll
        sbc te_page
        sta te_browser_scroll
        lda te_browser_scroll+1
        sbc te_page+1
        sta te_browser_scroll+1
        bpl _te_bsu_redraw
        lda #0
        sta te_browser_scroll
        sta te_browser_scroll+1
_te_bsu_redraw:
        jsr te_draw_browser_controls
        jsr te_draw_browser
        jmp te_position_browser_cursor

te_browser_scroll_down:
        lda te_browser_scroll+1
        cmp te_bmax+1
        bcc _te_bsd_do
        bne _te_bsd_done
        lda te_browser_scroll
        cmp te_bmax
        bcs _te_bsd_done
_te_bsd_do:
        clc
        lda te_browser_scroll
        adc te_page
        sta te_browser_scroll
        lda te_browser_scroll+1
        adc te_page+1
        sta te_browser_scroll+1
        jsr te_clamp_browser_scroll
_te_bsd_redraw:
        jsr te_draw_browser_controls
        jsr te_draw_browser
        jmp te_position_browser_cursor
_te_bsd_done:
        rts

;=======================================================================================
; Character RAM import/export for selected multi-cell tile.
;=======================================================================================

te_load_selected_char_to_grid:
        jmp te_resize_grid

te_read_grid_pixel:
        jsr te_select_active_char_from_grid
        jsr te_active_char_ptr
        lda te_char_pixel_offset
        taz
        lda [PTR],z
        rts

te_write_selected_grid_cell:
        lda te_grid_scale_shift
        bne _te_wsg_compact
        jmp te_write_selected_char_pixel

_te_wsg_compact:
        jsr te_write_selected_char_pixel
        inc te_edit_x
        jsr te_write_selected_char_pixel
        dec te_edit_x
        inc te_edit_y
        jsr te_write_selected_char_pixel
        inc te_edit_x
        jsr te_write_selected_char_pixel
        dec te_edit_x
        dec te_edit_y
        rts

te_write_selected_char_pixel:
        jsr te_select_active_char_from_grid
        jsr te_active_char_ptr
        lda te_char_pixel_offset
        taz
        lda te_selected_color
        sta [PTR],z
        rts

te_select_base_char_as_active:
        lda te_selected_char
        sta te_active_char
        lda te_selected_char+1
        sta te_active_char+1
        rts

te_select_active_char_from_grid:
        lda te_edit_y
        lsr
        lsr
        lsr
        clc
        adc te_view_cy
        sta MULTINA
        lda te_tile_w
        sta MULTINB
        lda #0
        sta MULTINA+1
        sta MULTINA+2
        sta MULTINA+3
        sta MULTINB+1
        sta MULTINB+2
        sta MULTINB+3
        lda te_edit_x
        lsr
        lsr
        lsr
        clc
        adc te_view_cx
        clc
        adc MULTOUT
        sta te_active_char
        lda MULTOUT+1
        adc #0
        sta te_active_char+1
        clc
        lda te_active_char
        adc te_selected_char
        sta te_active_char
        lda te_active_char+1
        adc te_selected_char+1
        sta te_active_char+1

_te_sac_pixel_offset:
        lda te_edit_y
        and #$07
        asl
        asl
        asl
        sta te_char_pixel_offset
        lda te_edit_x
        and #$07
        clc
        adc te_char_pixel_offset
        sta te_char_pixel_offset
        rts

te_active_char_ptr:
        lda te_active_char
        sta MULTINA
        lda te_active_char+1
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
        rts

te_recalc_tile_cells:
        lda te_grid_w
        lsr
        lsr
        lsr
        sta te_tile_cell_cols
        lda te_grid_h
        lsr
        lsr
        lsr
        sta te_tile_cell_rows

        lda #0                          ; the view always fits the grid at one
        sta te_grid_scale_shift         ; cell per pixel (te_fit_view)

        lda te_grid_w
        ldx te_grid_scale_shift
        beq +
        lsr
+       sta te_grid_display_w
        lda te_grid_h
        ldx te_grid_scale_shift
        beq +
        lsr
+       sta te_grid_display_h
        rts

te_grid_index_from_xy:
        lda te_edit_y
        asl
        asl
        asl
        asl
        clc
        adc te_edit_x
        rts

;=======================================================================================
; Mouse/sprite setup.
;=======================================================================================

te_center_pointer:
        lda #160
        sta mouse_x
        lda #0
        sta mouse_x+1
        lda #100
        sta mouse_y
        lda #0
        sta mouse_y+1
        sta mouse_over_main
        rts

te_init_sprites:
        lda #%00000111                  ; sprites 0-2: pointer, browser box, swatch box
        trb SPRITE_X_MSB
        trb VIC4_SPRXMSB9
        trb VIC4_SPRYMSB8
        trb VIC4_SPRYMSB9
        trb SPRITE_MULTICOLOR
        trb SPRITE_X_EXPAND
        trb SPRITE_Y_EXPAND
        trb SPRITE_PRIORITY
        trb $D06B

        lda #<te_sprite_ptrs
        sta VIC4_SPRPTRADRLSB
        lda #>te_sprite_ptrs
        sta VIC4_SPRPTRADRMSB
        lda #$80
        sta VIC4_SPRPTRBNK

        lda #<(te_pointer_sprite / 64)
        sta te_sprite_ptrs
        lda #>(te_pointer_sprite / 64)
        sta te_sprite_ptrs+1
        lda #<(te_browser_cursor_sprite / 64)
        sta te_sprite_ptrs+2
        lda #>(te_browser_cursor_sprite / 64)
        sta te_sprite_ptrs+3
        lda #<(te_swatch_box_sprite / 64)
        sta te_sprite_ptrs+4
        lda #>(te_swatch_box_sprite / 64)
        sta te_sprite_ptrs+5

        jsr te_sprite_palette
        lda #1                          ; white pointer, yellow box (C64 colours)
        sta SPRITE0_COLOR
        lda #7
        sta SPRITE1_COLOR

        lda SPRITE_ENABLE
        and #%11111100
        ora #%00000011
        sta SPRITE_ENABLE
        rts

; Sprites take their colours from their own palette bank, loaded with the 16
; standard C64 colours, so they look the same whatever palette the tileset
; brings. The text and art keep the bank they had at start-up (not always 0:
; it is whatever the boot left), and palette writes keep going to it.
TE_PALSEL               = $D070         ; 7-6 written bank, 5-4 chars, 3-2 sprites, 1-0 alt
te_sprite_palette:
        lda te_palsel_taken             ; the boot value, read once in VIC-IV
        bne +                           ; mode (at the program's start it read
        lda TE_PALSEL                   ; back wrong in the emulator)
        sta te_boot_palsel
        inc te_palsel_taken
+       lda te_boot_palsel
        and #%00110000                  ; the char bank, in place
        sta te_pal_c
        lsr                             ; sprite bank = the next one
        lsr
        lsr
        lsr
        inc a
        and #3
        asl
        asl
        sta te_pal_s                    ; (bits 3-2)
        asl                             ; written bank = the sprite bank
        asl
        asl
        asl
        ora te_pal_c
        ora te_pal_s
        sta TE_PALSEL
        jsr restore_default_palette     ; (C64 colours 0-15 into the written bank)
        lda te_pal_c                    ; written bank = the char bank again
        asl
        asl
        ora te_pal_c
        ora te_pal_s
        sta te_pal_sel
        lda te_boot_palsel
        and #%00000011
        ora te_pal_sel
        sta TE_PALSEL
        rts
te_pal_c:       .byte 0
te_pal_s:       .byte 0
te_pal_sel:     .byte 0

; The selected colour's swatch gets a box (sprite 2) when the strip shows it.
te_position_swatch_box:
        lda te_editor_mode
        bne _te_psb_hide
        lda te_selected_color
        sec
        sbc te_palette_base
        bcc _te_psb_hide
        cmp #16
        bcs _te_psb_hide
        clc                             ; row TE_PALETTE_Y + i
        adc #TE_PALETTE_Y
        asl
        asl
        asl
        clc
        adc #SPRITE_SCREEN_Y
        sta SPRITE2_Y
        lda #%00000100
        trb SPRITE_X_MSB
        clc                             ; on the swatch (logical col 1)
        lda #<(SPRITE_SCREEN_X + TE_PALETTE_X * 8)
        adc te_sprite_x_fix
        sta SPRITE2_X
        lda #%00000100
        tsb SPRITE_ENABLE
        rts
_te_psb_hide:
        lda #%00000100
        trb SPRITE_ENABLE
        rts
        .cerror SPRITE_SCREEN_X + TE_PALETTE_X * 8 + SPRITE_X_HW_FIX > 255, "swatch box X needs the MSB"

; Every few frames the box takes the next of a run of bright C64 colours.
te_shimmer:
        inc te_shim_tick
        lda te_shim_tick
        and #3
        bne _te_sh_done
        ldx te_shim_i
        inx
        cpx #te_shim_colours_end - te_shim_colours
        bcc +
        ldx #0
+       stx te_shim_i
        lda te_shim_colours,x
        sta SPRITE2_COLOR
_te_sh_done:
        rts
te_boot_palsel: .byte 0
te_palsel_taken: .byte 0
te_shim_tick:   .byte 0
te_shim_i:      .byte 0
te_shim_colours:
        .byte 1, 15, 7, 13, 3, 14, 4, 10, 8, 7, 15
te_shim_colours_end:
te_position_pointer_sprite:
        clc
        lda mouse_x
        adc #<SPRITE_SCREEN_X
        sta te_mouse_sprite_x
        lda mouse_x+1
        adc #>SPRITE_SCREEN_X
        sta te_mouse_sprite_x+1
        clc
        lda te_mouse_sprite_x
        adc te_sprite_x_fix
        sta te_mouse_sprite_x
        lda te_mouse_sprite_x+1
        adc #0
        sta te_mouse_sprite_x+1

        lda SPRITE_X_MSB
        and #%11111110
        sta SPRITE_X_MSB
        lda te_mouse_sprite_x+1
        beq +
        lda SPRITE_X_MSB
        ora #%00000001
        sta SPRITE_X_MSB
+       lda te_mouse_sprite_x
        sta SPRITE0_X

        clc
        lda mouse_y
        adc #SPRITE_SCREEN_Y
        sta SPRITE0_Y
        rts

; The yellow box on the active char, if the browser page shows it. Sprites are
; 320-based: a physical column is 4 sprite pixels.
te_position_browser_cursor:
        lda te_layout
        beq _te_pbc_browser
        cmp #TE_LAYOUT_PREVIEW
        bne _te_pbc_hide
        jsr te_preview_spot             ; preview: on the char there, if shown
        bcs _te_pbc_hide
        ldx te_wide
        beq +
        asl
+       sta te_browser_sprite_x         ; (scratch)
        tya
        clc
        adc #TE_BROWSER_Y
        sta te_browser_cursor_cell_y
        clc
        lda te_browser_sprite_x
        adc te_pv_x
        bra _te_pbc_place
_te_pbc_browser:
        sec
        lda te_active_char
        sbc te_browser_scroll
        sta te_browser_cursor_index
        lda te_active_char+1
        sbc te_browser_scroll+1
        sta te_browser_cursor_index+1
        bcc _te_pbc_hide                ; before the page
        cmp te_page+1
        bcc _te_pbc_on
        bne _te_pbc_hide
        lda te_browser_cursor_index
        cmp te_page
        bcs _te_pbc_hide
_te_pbc_on:
        ldx #3                          ; row = index / te_bw (8 or 16)
        lda te_wide
        bne +
        inx
+       lda te_browser_cursor_index
        sta te_browser_sprite_x         ; (scratch)
        lda te_browser_cursor_index+1
-       lsr
        ror te_browser_sprite_x
        dex
        bne -
        clc
        lda te_browser_sprite_x
        adc #TE_BROWSER_Y
        sta te_browser_cursor_cell_y

        lda te_bw                       ; physical column = 64 + col * (2 or 1)
        dec a
        and te_browser_cursor_index
        ldx te_wide
        beq +
        asl
+       clc
        adc #TE_BROWSER_X * 2
_te_pbc_place:                          ; A = physical column, cell_y = row
        sta te_browser_sprite_x
        lda #0
        sta te_browser_sprite_x+1
        asl te_browser_sprite_x
        rol te_browser_sprite_x+1
        asl te_browser_sprite_x
        rol te_browser_sprite_x+1

        clc
        lda te_browser_sprite_x
        adc #<SPRITE_SCREEN_X
        sta te_browser_sprite_x
        lda te_browser_sprite_x+1
        adc #>SPRITE_SCREEN_X
        sta te_browser_sprite_x+1

        clc
        lda te_browser_sprite_x
        adc te_sprite_x_fix
        sta te_browser_sprite_x
        lda te_browser_sprite_x+1
        adc #0
        sta te_browser_sprite_x+1

        lda SPRITE_X_MSB
        and #%11111101
        sta SPRITE_X_MSB
        lda te_browser_sprite_x+1
        beq +
        lda SPRITE_X_MSB
        ora #%00000010
        sta SPRITE_X_MSB
+       lda te_browser_sprite_x
        sta SPRITE1_X

        lda te_browser_cursor_cell_y
        asl
        asl
        asl
        clc
        adc #SPRITE_SCREEN_Y
        sta SPRITE1_Y

        lda SPRITE_ENABLE
        ora #%00000010
        sta SPRITE_ENABLE
        rts

_te_pbc_hide:
        lda SPRITE_ENABLE
        and #%11111101
        sta SPRITE_ENABLE
        rts

; mouse.asm expects this hook from viewport.asm in the main game. The editor
; does not maintain city cursor coordinates, so it is intentionally empty.
mouse_update_city_cursor:
        rts

;=======================================================================================
; Data init.
;=======================================================================================

te_init_document:
        lda #0
        sta te_browser_scroll
        sta te_browser_scroll+1
        sta te_selected_color
        sta te_palette_base
        sta te_editor_mode
        sta te_quit
        sta te_mouse_left_latch
        ldx #0
        jsr te_select_tile              ; sets the grid size from tile 0
        jsr te_select_base_char_as_active
        jmp te_recalc_tile_cells

; After a tile is picked, made or resized: browser page, grid, title, cursor.
te_show_tile:
        jsr te_scroll_browser_to_tile
        jsr te_draw_browser_controls
        jsr te_draw_browser
        jsr te_resize_grid              ; grid + title
        jmp te_position_browser_cursor

; Page the browser so the tile's first char shows (rows of te_bw, clamped).
te_scroll_browser_to_tile:
        sec
        lda te_selected_char
        sbc te_browser_scroll
        sta te_off
        lda te_selected_char+1
        sbc te_browser_scroll+1
        sta te_off+1
        bcc te_sbt_move                ; before the page
        cmp te_page+1
        bcc te_sbt_done
        bne te_sbt_move
        lda te_off
        cmp te_page
        bcc te_sbt_done
te_sbt_move:
        lda te_bw                       ; start of the char's row
        dec a
        eor #$FF
        and te_selected_char
        sta te_browser_scroll
        lda te_selected_char+1
        sta te_browser_scroll+1
        ; fall through
; te_browser_scroll = at most te_bmax (the last full page).
te_clamp_browser_scroll:
        lda te_browser_scroll+1
        cmp te_bmax+1
        bcc te_sbt_done
        bne te_sbt_clamp
        lda te_browser_scroll
        cmp te_bmax
        bcc te_sbt_done
        beq te_sbt_done
te_sbt_clamp:
        lda te_bmax
        sta te_browser_scroll
        lda te_bmax+1
        sta te_browser_scroll+1
te_sbt_done:
        rts

; No room for that: a short red border flash.
te_flash_border:
        lda BORDERCOL
        pha
        lda #2
        sta BORDERCOL
        ldx #8
-       phx
        jsr te_wait_frame
        plx
        dex
        bne -
        pla
        sta BORDERCOL
        rts

te_init_palette:
        #SET_COLOR 0,    0,   0,   0
        #SET_COLOR 1,    0,  48, 160
        #SET_COLOR 2,   32, 160,  32
        #SET_COLOR 3,    0,  96,  16
        #SET_COLOR 4,  160, 112,  64
        #SET_COLOR 5,   96,  96,  96
        #SET_COLOR 6,  240, 208,  16
        #SET_COLOR 7,   96, 208,  64
        #SET_COLOR 8,   32,  96, 224
        #SET_COLOR 9,  192,  96,  16
        #SET_COLOR 10, 240, 224,  32
        #SET_COLOR 11,  48,  48,  48
        #SET_COLOR 12, 208, 208, 208
        #SET_COLOR 13, 224,  32,  32
        #SET_COLOR 14,  32, 224, 240
        #SET_COLOR 15, 240, 240, 240
        #SET_COLOR 16, 116,  86,  46
        #SET_COLOR 17, 105,  75,  34
        #SET_COLOR 18, 114,  85,  55
        #SET_COLOR 19, 109,  83,  57
        #SET_COLOR 20, 115,  81,  43
        #SET_COLOR 21, 112,  80,  59
        #SET_COLOR 22,  89,  70,  59
        #SET_COLOR 23, 107,  74,  35
        #SET_COLOR 24,  52, 104, 180
        #SET_COLOR 25,  44,  92, 165
        #SET_COLOR 26,  64, 118, 196
        #SET_COLOR 27,  80, 134, 208
        #SET_COLOR 28, 232, 148, 112
        #SET_COLOR 29, 124,  68,  66
        #SET_COLOR 30,  44,  44,  60
        #SET_COLOR 31, 113,  86,  66
        #SET_COLOR 32, 102, 103,  99
        #SET_COLOR 33, 156, 155, 155
        #SET_COLOR 34,  63,  56,  49
        #SET_COLOR 35, 117,  85,  56
        #SET_COLOR 36, 156, 100,  52
        rts

te_build_chars:
        #LOAD_CHAR TE_CHAR_SOLID_BASE + 0, te_solid_0
        #LOAD_CHAR TE_CHAR_SOLID_BASE + 1, te_solid_1
        #LOAD_CHAR TE_CHAR_SOLID_BASE + 2, te_solid_2
        #LOAD_CHAR TE_CHAR_SOLID_BASE + 3, te_solid_3
        #LOAD_CHAR TE_CHAR_SOLID_BASE + 4, te_solid_4
        #LOAD_CHAR TE_CHAR_SOLID_BASE + 5, te_solid_5
        #LOAD_CHAR TE_CHAR_SOLID_BASE + 6, te_solid_6
        #LOAD_CHAR TE_CHAR_SOLID_BASE + 7, te_solid_7
        #LOAD_CHAR TE_CHAR_SOLID_BASE + 8, te_solid_8
        #LOAD_CHAR TE_CHAR_SOLID_BASE + 9, te_solid_9
        #LOAD_CHAR TE_CHAR_SOLID_BASE + 10, te_solid_10
        #LOAD_CHAR TE_CHAR_SOLID_BASE + 11, te_solid_11
        #LOAD_CHAR TE_CHAR_SOLID_BASE + 12, te_solid_12
        #LOAD_CHAR TE_CHAR_SOLID_BASE + 13, te_solid_13
        #LOAD_CHAR TE_CHAR_SOLID_BASE + 14, te_solid_14
        #LOAD_CHAR TE_CHAR_SOLID_BASE + 15, te_solid_15

        #LOAD_CHAR TE_CHAR_GRID_BASE + 0, te_grid_0
        #LOAD_CHAR TE_CHAR_GRID_BASE + 1, te_grid_1
        #LOAD_CHAR TE_CHAR_GRID_BASE + 2, te_grid_2
        #LOAD_CHAR TE_CHAR_GRID_BASE + 3, te_grid_3
        #LOAD_CHAR TE_CHAR_GRID_BASE + 4, te_grid_4
        #LOAD_CHAR TE_CHAR_GRID_BASE + 5, te_grid_5
        #LOAD_CHAR TE_CHAR_GRID_BASE + 6, te_grid_6
        #LOAD_CHAR TE_CHAR_GRID_BASE + 7, te_grid_7
        #LOAD_CHAR TE_CHAR_GRID_BASE + 8, te_grid_8
        #LOAD_CHAR TE_CHAR_GRID_BASE + 9, te_grid_9
        #LOAD_CHAR TE_CHAR_GRID_BASE + 10, te_grid_10
        #LOAD_CHAR TE_CHAR_GRID_BASE + 11, te_grid_11
        #LOAD_CHAR TE_CHAR_GRID_BASE + 12, te_grid_12
        #LOAD_CHAR TE_CHAR_GRID_BASE + 13, te_grid_13
        #LOAD_CHAR TE_CHAR_GRID_BASE + 14, te_grid_14
        #LOAD_CHAR TE_CHAR_GRID_BASE + 15, te_grid_15

        #LOAD_CHAR TE_CHAR_PANEL, te_solid_12
        #LOAD_CHAR TE_CHAR_FRAME, te_solid_11
        #LOAD_CHAR TE_CHAR_TEXT_BG, te_solid_15
        #LOAD_CHAR TE_CHAR_PAGE_UP, te_button_up
        #LOAD_CHAR TE_CHAR_PAGE_DOWN, te_button_down
        #LOAD_CHAR TE_CHAR_VIEW_LEFT, te_button_left
        #LOAD_CHAR TE_CHAR_VIEW_RIGHT, te_button_right
        jmp te_build_thin_font

;=======================================================================================
; Variables.
;=======================================================================================

te_quit:
        .byte 0
te_key:
        .byte 0
te_filename_len:
        .byte 0
te_palette_filename_len:
        .byte 0
te_export_filename_len:
        .byte 0
te_scratch_len:
        .byte 0
te_save_len:
        .byte 0
te_command_len:
        .byte 0
te_filename_new_len:
        .byte 0
te_prompt_keep_existing:
        .byte 0
te_disk_status_0:
        .byte 0
te_disk_status_1:
        .byte 0
te_palette_loaded:
        .byte 0
te_load_end:
        .word 0
te_load_size:
        .word 0
te_selected_color:
        .byte 0
te_palette_base:
        .byte 0
te_editor_mode:
        .byte 0
te_palette_r:
        .byte 0
te_palette_g:
        .byte 0
te_palette_b:
        .byte 0
te_palette_slider_value:
        .byte 0
te_palette_slider_label:
        .byte 0
te_palette_slider_row:
        .byte 0
te_palette_channel_tmp:
        .byte 0
te_palette_range_start:
        .byte 0
te_palette_range_end:
        .byte 0
te_palette_current:
        .byte 0
te_selected_char:
        .word 0
te_active_char:
        .word 0
te_saved_active_char:
        .word 0
te_browser_scroll:
        .word 0
te_mouse_cell_x:
        .byte 0
te_mouse_cell_y:
        .byte 0
te_mouse_phys_x:                ; physical column under the mouse (0..79)
        .byte 0
te_wide:                        ; 1 = art doubled (as this game shows it), 0 = thin
        .byte 1
te_bw:                          ; browser chars per row (8 wide, 16 thin)
        .byte 8
te_page:                        ; browser chars per page
        .word TE_BROWSER_PAGE_WIDE
te_bmax:                        ; last page's first char (1024 - te_page)
        .word 1024 - TE_BROWSER_PAGE_WIDE
te_view_max_w:                  ; grid view width in chars (3 wide, 6 thin; compact 4, 8)
        .byte 3
te_layout:                      ; TE_LAYOUT_BROWSER / _WIDE / _PREVIEW
        .byte TE_LAYOUT_BROWSER
te_pv_x:                        ; preview: first physical column,
        .byte 0
te_pv_pw:                       ; width in physical cells,
        .byte 0
te_pv_cols:                     ; and the tile chars it shows across and down
        .byte 0
te_pv_rows:
        .byte 0
te_pv_r:                        ; (te_draw_preview's counters)
        .byte 0
te_pv_c:
        .byte 0
te_pv_k:
        .byte 0
te_pv_row_char:
        .word 0
te_vlr_x:                       ; logical column of the left view button
        .byte TE_GRID_X + TE_GRID_SCREEN_W - 2
te_grid_area_w:                 ; grid area cleared on a redraw, logical cells
        .byte TE_GRID_SCREEN_W + 1
te_title_w:                     ; title bar width, logical cells
        .byte TE_BROWSER_CTRL_X - 1
te_mouse_left_latch:
        .byte 0
te_edit_x:
        .byte 0
te_edit_y:
        .byte 0
te_grid_w:
        .byte TE_GRID_START_W
te_grid_h:
        .byte TE_GRID_START_H
te_grid_display_w:
        .byte TE_GRID_START_W
te_grid_display_h:
        .byte TE_GRID_START_H
te_grid_display_x:
        .byte 0
te_grid_display_y:
        .byte 0
te_grid_scale_shift:
        .byte 0
te_tile_cell_cols:
        .byte 1
te_tile_cell_rows:
        .byte 1
te_char_cell_x:
        .byte 0
te_char_cell_y:
        .byte 0
te_char_cell_offset:
        .byte 0
te_num_x:
        .byte 0
te_num_y:
        .byte 0
te_num_tens:
        .byte 0
te_num_ones:
        .byte 0
te_dec_value:
        .word 0
te_dec_digit:
        .byte 0
te_dec_started:
        .byte 0
te_save_remaining:
        .word 0
te_save_chunk_src:
        .word 0
te_save_chunk_size_lo:
        .byte 0
te_save_chunk_size_hi:
        .byte 0
te_i:
        .byte 0
te_char_lo:
        .byte 0
te_browser_index:
        .byte 0
te_browser_col:
        .byte 0
te_browser_row:
        .byte 0
te_browser_pick_col:
        .byte 0
te_browser_pick_row:
        .byte 0
te_char_pixel_offset:
        .byte 0
te_fill_char_lo:
        .byte 0
te_fill_char_hi:
        .byte 0
te_fill_color:
        .byte 0
te_grid_color_count:
        .byte 0
te_grid_color_value:
        .byte 0
te_grid_color_slot:
        .byte 0
te_hex_nibble:
        .byte 0
te_range_input_len:
        .byte 0
te_range_value:
        .word 0
te_export_start:
        .word 0
te_export_end:
        .word 0
te_export_current:
        .word 0
te_export_offset:
        .byte 0
te_export_row:
        .byte 0
te_export_col:
        .byte 0
te_rect_char:
        .byte 0
te_rect_x:
        .byte 0
te_rect_y:
        .byte 0
te_rect_w:
        .byte 0
te_rect_h:
        .byte 0
te_rect_cur_x:
        .byte 0
te_rect_cur_y:
        .byte 0
te_rect_cols_left:
        .byte 0
te_rect_rows_left:
        .byte 0
te_mouse_sprite_x:
        .word 0
te_browser_sprite_x:
        .word 0
te_browser_cursor_index:
        .word 0
te_browser_cursor_cell_y:
        .byte 0
te_sprite_x_fix:
        .byte 0
te_text_row:
        .byte 0
te_text_col:
        .byte 0
te_text_screen_lo:
        .byte 0
te_text_screen_hi:
        .byte 0
te_text_screen_bank:
        .byte 0
te_text_screen_mb:
        .byte 0
te_default_filename:
        .text "NEWTILES"
        .byte 0
te_default_palette_filename:
        .text "PALETTE"
        .byte 0
te_default_export_filename:
        .text "TILEASM"
        .byte 0
te_scratch_buf:
        .fill TE_FILENAME_MAX + 3, 0
te_save_buf:
        .fill TE_FILENAME_MAX + 6, 0
te_command_buf:
        .fill (TE_FILENAME_MAX * 2) + 4, 0
te_filename_new_buf:
        .fill TE_FILENAME_MAX, 0
te_filename_buf:
        .fill TE_FILENAME_MAX, 0
te_palette_filename_buf:
        .fill TE_FILENAME_MAX, 0
te_export_filename_buf:
        .fill TE_FILENAME_MAX, 0
te_range_input_buf:
        .fill 4, 0

te_save_chunk_buf:
        .fill 256, 0
te_palette_red:
        .fill 256, 0
te_palette_green:
        .fill 256, 0
te_palette_blue:
        .fill 256, 0
te_grid_color_cache:
        .fill TE_GRID_SLOTS, 0

te_hex_ascii_chars:
        .byte $30,$31,$32,$33,$34,$35,$36,$37
        .byte $38,$39,$41,$42,$43,$44,$45,$46

        .align 16
te_sprite_ptrs:
        .fill 16, 0

        .align 64
te_pointer_sprite:
        .byte %10000000,%00000000,%00000000
        .byte %11000000,%00000000,%00000000
        .byte %11100000,%00000000,%00000000
        .byte %11110000,%00000000,%00000000
        .byte %11111000,%00000000,%00000000
        .byte %11111100,%00000000,%00000000
        .byte %11111110,%00000000,%00000000
        .byte %11111111,%00000000,%00000000
        .byte %11111111,%10000000,%00000000
        .byte %11111000,%00000000,%00000000
        .byte %11011000,%00000000,%00000000
        .byte %10001100,%00000000,%00000000
        .byte %00001100,%00000000,%00000000
        .byte %00000110,%00000000,%00000000
        .byte %00000110,%00000000,%00000000
        .byte %00000000,%00000000,%00000000
        .byte %00000000,%00000000,%00000000
        .byte %00000000,%00000000,%00000000
        .byte %00000000,%00000000,%00000000
        .byte %00000000,%00000000,%00000000
        .byte %00000000,%00000000,%00000000
        .byte $00

        .align 64
te_browser_cursor_sprite:
        .byte %11111111,%00000000,%00000000
        .byte %10000001,%00000000,%00000000
        .byte %10000001,%00000000,%00000000
        .byte %10000001,%00000000,%00000000
        .byte %10000001,%00000000,%00000000
        .byte %10000001,%00000000,%00000000
        .byte %10000001,%00000000,%00000000
        .byte %11111111,%00000000,%00000000
        .fill 13 * 3, 0
        .byte $00

        .align 64
te_swatch_box_sprite:           ; 17 x 8: a 1-pixel frame along a swatch's inside
        .byte %11111111,%11111111,%10000000
        .byte %10000000,%00000000,%10000000
        .byte %10000000,%00000000,%10000000
        .byte %10000000,%00000000,%10000000
        .byte %10000000,%00000000,%10000000
        .byte %10000000,%00000000,%10000000
        .byte %10000000,%00000000,%10000000
        .byte %11111111,%11111111,%10000000
        .fill 13 * 3, 0
        .byte $00

        .align 64
te_browser_cursor_thin_sprite:  ; half as wide: one physical cell (thin browser)
        .byte %11110000,%00000000,%00000000
        .byte %10010000,%00000000,%00000000
        .byte %10010000,%00000000,%00000000
        .byte %10010000,%00000000,%00000000
        .byte %10010000,%00000000,%00000000
        .byte %10010000,%00000000,%00000000
        .byte %10010000,%00000000,%00000000
        .byte %11110000,%00000000,%00000000
        .fill 13 * 3, 0
        .byte $00

;=======================================================================================
; Character source data.
;=======================================================================================

SOLID .macro c
        .fill 64, \c
.endmacro

GRID .macro c
        .byte $0B,$0B,$0B,$0B,$0B,$0B,$0B,$0B
        .byte $0B,\c,\c,\c,\c,\c,\c,\c
        .byte $0B,\c,\c,\c,\c,\c,\c,\c
        .byte $0B,\c,\c,\c,\c,\c,\c,\c
        .byte $0B,\c,\c,\c,\c,\c,\c,\c
        .byte $0B,\c,\c,\c,\c,\c,\c,\c
        .byte $0B,\c,\c,\c,\c,\c,\c,\c
        .byte $0B,\c,\c,\c,\c,\c,\c,\c
.endmacro

te_solid_0:  #SOLID $00
te_solid_1:  #SOLID $01
te_solid_2:  #SOLID $02
te_solid_3:  #SOLID $03
te_solid_4:  #SOLID $04
te_solid_5:  #SOLID $05
te_solid_6:  #SOLID $06
te_solid_7:  #SOLID $07
te_solid_8:  #SOLID $08
te_solid_9:  #SOLID $09
te_solid_10: #SOLID $0A
te_solid_11: #SOLID $0B
te_solid_12: #SOLID $0C
te_solid_13: #SOLID $0D
te_solid_14: #SOLID $0E
te_solid_15: #SOLID $0F
te_grid_0:  #GRID $00
te_grid_1:  #GRID $01
te_grid_2:  #GRID $02
te_grid_3:  #GRID $03
te_grid_4:  #GRID $04
te_grid_5:  #GRID $05
te_grid_6:  #GRID $06
te_grid_7:  #GRID $07
te_grid_8:  #GRID $08
te_grid_9:  #GRID $09
te_grid_10: #GRID $0A
te_grid_11: #GRID $0B
te_grid_12: #GRID $0C
te_grid_13: #GRID $0D
te_grid_14: #GRID $0E
te_grid_15: #GRID $0F

te_button_up:
        .byte $00,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$0C,$0C,$0C,$0C,$0C,$0C,$0F
        .byte $00,$0C,$0C,$00,$00,$0C,$0C,$0F
        .byte $00,$0C,$00,$00,$00,$00,$0C,$0F
        .byte $00,$00,$00,$00,$00,$00,$00,$0F
        .byte $00,$0C,$0C,$0C,$0C,$0C,$0C,$0F
        .byte $00,$0C,$0C,$0C,$0C,$0C,$0C,$0F
        .byte $0F,$0F,$0F,$0F,$0F,$0F,$0F,$0F
te_button_down:
        .byte $00,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$0C,$0C,$0C,$0C,$0C,$0C,$0F
        .byte $00,$0C,$0C,$0C,$0C,$0C,$0C,$0F
        .byte $00,$00,$00,$00,$00,$00,$00,$0F
        .byte $00,$0C,$00,$00,$00,$00,$0C,$0F
        .byte $00,$0C,$0C,$00,$00,$0C,$0C,$0F
        .byte $00,$0C,$0C,$0C,$0C,$0C,$0C,$0F
        .byte $0F,$0F,$0F,$0F,$0F,$0F,$0F,$0F
te_button_left:
        .byte $00,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$0C,$0C,$0C,$00,$0C,$0C,$0F
        .byte $00,$0C,$0C,$00,$00,$0C,$0C,$0F
        .byte $00,$0C,$00,$00,$00,$0C,$0C,$0F
        .byte $00,$0C,$00,$00,$00,$0C,$0C,$0F
        .byte $00,$0C,$0C,$00,$00,$0C,$0C,$0F
        .byte $00,$0C,$0C,$0C,$00,$0C,$0C,$0F
        .byte $0F,$0F,$0F,$0F,$0F,$0F,$0F,$0F
te_button_right:
        .byte $00,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$0C,$0C,$00,$0C,$0C,$0C,$0F
        .byte $00,$0C,$0C,$00,$00,$0C,$0C,$0F
        .byte $00,$0C,$0C,$00,$00,$00,$0C,$0F
        .byte $00,$0C,$0C,$00,$00,$00,$0C,$0F
        .byte $00,$0C,$0C,$00,$00,$0C,$0C,$0F
        .byte $00,$0C,$0C,$00,$0C,$0C,$0C,$0F
        .byte $0F,$0F,$0F,$0F,$0F,$0F,$0F,$0F

;=======================================================================================
; Reused low-level modules.
;=======================================================================================

        .include "te_mcts.asm"
        .include "graphics/fcm_screen.asm"
        .include "graphics/fcm_core.asm"
        .include "mouse.asm"

        .cerror * > $8000, "TILE-EDIT must end below $8000 (ROM shows there under the SYS MAP)"
