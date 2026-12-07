;=======================================================================================
; MEGA-SimCity loader.
;
; Built as its own PRG. BASIC SYS bootstraps INTO HERE, not into mega-simcity.prg
; directly. Job:
;   0. KERNAL_LOAD the splash picture and show it (splash.asm). It stays up for
;      every load below.
;   1. KERNAL_LOAD mega-simcity.prg's body into Attic (ATTIC_MAINIMG_PHYS) and
;      every disk asset (tileset, uitiles, overlays, ...) into its Attic slot.
;   2. Load the palette, DMA every char bitmap into char RAM, load the building /
;      airport art. That is the last KERNAL call: splash_off blanks the display
;      and puts the VIC registers back, then the palette is applied and
;      boot_expand_chars builds the 640-mode char layout (over the picture).
;   3. Hop to a tail trampoline parked at TRAMP_DEST ($1600) that DMAs
;      mega-simcity.prg from Attic over us at $1700.. and JMPs to main_entry,
;      whose set_screen_mode turns the display back on.
;
; The whole loader runs in pristine BASIC65 env: no SEI, no 40 MHz, no custom
; MAP, no $01 / $D030 changes. That's what HYPPO LOAD requires, so the loader is
; the one place every KERNAL call lives at boot. The splash only touches VIC-IV
; display registers (saved and restored), colour RAM and palette entries, which
; the KERNAL does not depend on. Note: this is about BOOT asset loading. The
; in-game SAVE/LOAD overlays still use KERNAL disk I/O at gameplay time.
;=======================================================================================

        .cpu "45gs02"
        .include "platform.asm"
        .include "shared/ui_tile_layout.asm"
        .include "shared/zonevar_art.asm"   ; zone building variants (gen_zonevar.py)

        ; main_entry is the BASIC SYS target in main.asm ($2012, after the
        ; BASIC stub at $2001..$2011). We don't .include the main .lbl here
        ; because the loader's own `.include "assets.asm"` defines every
        ; fcm_*/tiles_load_* label that main also defines, and 64tass treats
        ; the duplicate (same-value) definitions as errors. main_entry is the
        ; only main symbol the loader needs; pin it explicitly. Phase 2 will
        ; revisit if main_entry's address moves (e.g. BASIC stub removal).
main_entry              = $2012

;=======================================================================================
; BASIC stub - BANK 0 : SYS 8210 ($2012)
; Same convention as main today, so RUN from BASIC lands in loader_entry.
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

loader_entry:
        cld
        cli                                  ; keep KERNAL IRQ alive for boot LOADs

        ; --- Stage 0: splash ---------------------------------------------------------
        ; First, so it is up for the whole boot (bank 4 stage, bank 0/1 display; see
        ; splash.asm). A missing / short splash file is not fatal.
        jsr splash_show

        ; --- Stage 1: disk -> Attic ---------------------------------------------------
        ; Each of these is a KERNAL_LOAD into a chip-RAM staging buffer plus a
        ; DMA up to the matching Attic slot.
        jsr boot_load_main                   ; mega-simcity.prg -> ATTIC_MAINIMG_PHYS
        jsr boot_load_tileset                ; map tiles + palette (MCTS) -> ATTIC_TSET_PHYS
        jsr boot_load_ui_tiles               ; -> ATTIC_UI_TILE_*
        jsr boot_load_ovr_disk               ; -> ATTIC_OVR_DISK_*
        jsr boot_load_ovr_inspect            ; -> ATTIC_OVR_INSPECTOR_*
        jsr boot_load_ovr_budget             ; -> ATTIC_OVR_BUDGET_*
        jsr boot_load_ovr_disaster           ; -> ATTIC_OVR_DISASTER_*
        jsr boot_load_ovr_eval               ; -> ATTIC_OVR_EVAL_*
        jsr boot_load_ovr_sim                ; -> ATTIC_OVR_SIM_* + ATTIC_OVR_MMAP_*
        jsr boot_load_ovr_stage4             ; -> ovr-sim2 / -graph / -newcity / -scenario / -loaddlg

        ; --- Stage 2: char RAM ---------------------------------------------------------
        ; The palette is LOADed into its shadow here but applied only after
        ; splash_off: the splash uses entries $10-$1F of the same palette bank.
        ; Palette writes and char-RAM DMAs work in any VIC mode; main_entry flips
        ; into the game's FCM mode as its first display step. The map and UI
        ; charsets DMA from Attic; only the small runtime/control chars still
        ; STAMP_CHAR-DMA from bitmap tables baked into THIS PRG (cursor, top-strip
        ; buttons, OK button, population icon).
        jsr tset_open                        ; check + index the tileset; palette ->
                                             ; PALETTE_SHADOW_ADDR (no VIC writes)
        jsr tiles_load
        jsr ui_load
        jsr boot_load_airport                ; airport cursor + layout -> bank 5 (last KERNAL call)
        jsr boot_load_actor_shapes           ; truck / plane / ship sprites + bolt char -> bank 5
        jsr splash_off                       ; blank + VIC registers back: the picture's
                                             ; memory is about to be reused
        jsr tiles_apply_palette
        jsr boot_expand_chars                ; 640 mode: double every char's pixels (see below)
        jsr boot_big_sprites                 ; tornado / monster frames + sprite palette bank
        jsr boot_wait_screen                 ; "Building your city..." for main's init

        ; --- Stage 3: hand off to the tail trampoline ---------------------------------
        ; The next step copies mega-simcity.prg over us, which means the running
        ; instruction stream cannot be inside the loader anymore. Copy a tiny
        ; trampoline (one DMA + JMP) into TRAMP_DEST ($1600, reserved in
        ; platform.asm) and jump to it. mega-simcity.prg's range starts at
        ; LOWRAM_ADDR ($1700: the lowram segment, then the BASIC stub at $2001 and
        ; resident code up to $A000), so the $1600 page is untouched. The
        ; trampoline must stay inside $1600-$16FF (asserted below). The program
        ; itself was KERNAL-loaded in stage 1 (boot_load_main, bounded retries and
        ; the DISK ERROR message like every other boot file), so no disk I/O and
        ; no failure path remain here.
        ldx #tramp_size
_lcp:   lda tramp_src-1,x
        sta TRAMP_DEST-1,x
        dex
        bne _lcp
        jmp TRAMP_DEST

tramp_src:
.logical TRAMP_DEST
        lda #$00
        sta $D707
        .byte $80, ATTIC_MAINIMG_PHYS >> 20
        .byte $81, $00
        .byte $00
        .byte $00                            ; copy
tr_count:
        .word 0                              ; set by boot_load_main
        .word <>ATTIC_MAINIMG_PHYS
        .byte (ATTIC_MAINIMG_PHYS >> 16) & $0F
        .word LOWRAM_ADDR                    ; main.asm's first byte (its PRG header address)
        .byte $00
        .byte $00
        .word $0000
        ; mega-simcity is now resident from $1700. JMP to its entry point.
        jmp main_entry
.endlogical
tramp_size = * - tramp_src
        .cerror tramp_size > 255, "loader trampoline > 255 bytes; X-indexed copy loop overflows"
        .cerror TRAMP_DEST + tramp_size > LOWRAM_ADDR, "loader trampoline runs into LOWRAM_ADDR; the main program copy would overwrite it"

;---------------------------------------------------------------------------------------
; boot_load_main: KERNAL_LOAD mega-simcity.prg raw into the bank-5 stage (its
; 2-byte header lands at +0, the body from LOWRAM_ADDR on at +2), DMA the body up
; to ATTIC_MAINIMG_PHYS and put its length in the trampoline's DMA job. Runs
; first in stage 1: the body is ~35 KB and may reach past AIRPORT_ASSET_ADDR,
; which is only loaded in stage 2.
;---------------------------------------------------------------------------------------
MAIN_MAX_BYTES = OVR_WINDOW_ADDR - LOWRAM_ADDR      ; main.asm asserts it ends below $A000

boot_load_main:
        #BOOT_LOAD_FILE main_prg_name, main_prg_name_end - main_prg_name, TILESET_STAGE_BANK, TILESET_STAGE_ADDR
        ; X/Y = end address of the load in bank 5. Length = end - (stage + 1): one
        ; byte more than the body if X/Y points past the last byte (that extra
        ; byte lands below $A000, unused), exact if it points at the last byte.
        sec
        txa
        sbc #<(TILESET_STAGE_ADDR + 1)
        sta tr_count - TRAMP_DEST + tramp_src
        tya
        sbc #>(TILESET_STAGE_ADDR + 1)
        sta tr_count - TRAMP_DEST + tramp_src + 1
        bcc _blm_clamp                       ; nonsense end address: copy the maximum
        cmp #>MAIN_MAX_BYTES
        bcc _blm_dma
        bne _blm_clamp
        lda tr_count - TRAMP_DEST + tramp_src
        cmp #<MAIN_MAX_BYTES
        bcc _blm_dma
        beq _blm_dma
_blm_clamp:
        lda #<MAIN_MAX_BYTES
        sta tr_count - TRAMP_DEST + tramp_src
        lda #>MAIN_MAX_BYTES
        sta tr_count - TRAMP_DEST + tramp_src + 1
_blm_dma:
        lda #$00                             ; MAIN_MAX_BYTES of stage -> Attic (a few
        sta $D707                            ; stale bytes past the end are harmless:
        .byte $80, $00                       ; only tr_count of them are copied down)
        .byte $81, ATTIC_MAINIMG_PHYS >> 20
        .byte $00
        .byte $00
        .word MAIN_MAX_BYTES
        .word TILESET_STAGE_ADDR + 2
        .byte TILESET_STAGE_BANK
        .word <>ATTIC_MAINIMG_PHYS
        .byte (ATTIC_MAINIMG_PHYS >> 16) & $0F
        .byte $00
        .word $0000
        rts

main_prg_name:
        .text "mega-simcity"
main_prg_name_end:

;=======================================================================================
; Modules pulled in from the existing tree -- ONLY the boot/asset surface.
; Nothing here is needed at gameplay time, which is the whole point: the moment
; megasim.prg loads over us, every byte of this PRG vanishes from RAM with no
; loss to the resident budget.
;=======================================================================================

FCM_LOADER = 1                               ; fcm_core stamps originals here; boot_expand_chars doubles them
        .include "graphics/fcm_screen.asm"   ; set_screen_mode (and only that)
        .include "graphics/fcm_core.asm"     ; STAMP_CHAR macro the tile loaders need
        .include "assets.asm"                ; boot_load_*, tiles_init_palette,
                                             ; tiles_load, ui_load, tiles_load_*,
                                             ; all fcm_* bitmap tables (~10 KB)
        .include "splash.asm"                ; boot splash: splash_show / splash_off
        .include "tileset_load.asm"          ; the TILESET file: boot_load_tileset, tset_open, tset_place


;=======================================================================================
; boot_expand_chars: the 640x200 (HIRES) char layout.
;
; Everything above built the art exactly as the tile editor makes it: 8x8 FCM
; chars, one byte per pixel, char id at CHAR_DATA + id*64, and the airport
; asset raw in bank 5. The game runs the VIC-IV in H640, so each logical char is
; shown as two physical chars with every pixel doubled horizontally (see
; platform.asm DBL_*). This pass:
;   1. copies bank 4 (ids 0..1023) and the airport chars to Attic scratch,
;   2. copies the airport cursor sprite + layout table to AIRPORT_RT_ADDR,
;   3. writes every char back doubled: ids 0..EXP_IDS-1 to DBL_CHAR_ADDR +
;      id*128 (banks 4-5, over the now-finished boot stage) and the airport
;      chars to DBL_AP_ADDR (bank 1).
; Runs with IRQs off because it borrows zero page $F0-$F7 (saved / restored).
;=======================================================================================
EXP_IDS        = GRAPH_SWATCH_BASE + 6      ; highest char id in use + 1
EXP_SRC        = $F0                        ; 32-bit Attic source pointer
EXP_DST        = $F4                        ; 32-bit chip-RAM destination pointer

;---------------------------------------------------------------------------------------
; boot_wait_screen: prepare the game's SCREEN_RAM as a black screen with a small
; "Building your city..." box, so the seconds main spends in city_init (display
; on from set_screen_mode, before render_init paints the UI) look intentional.
; Needs the thin font (boot_expand_chars). Black = a zeroed 64-byte char in the
; gap below the actor sprites; render_init overwrites the whole screen later.
;---------------------------------------------------------------------------------------
WAIT_BLACK_ADDR = ZV_WAIT_BLACK_ADDR                ; bank 0, after zone variant region F
WAIT_BLACK_CODE = WAIT_BLACK_ADDR / 64
        .cerror WAIT_BLACK_ADDR + 64 > $10000 || TXS_PAPER_ADDR + THIN_SET_BYTES > WAIT_BLACK_ADDR, "the wait-screen black char must sit in bank 0 above the text sets"
WAIT_ROW        = VIEW_ROWS / 2 - 2                ; window rows WAIT_ROW-1 .. WAIT_ROW+4
WAIT_BOX_W      = 28
WAIT_BOX_X      = (PHYS_COLS - WAIT_BOX_W) / 2

boot_wait_screen:
        lda #$00
        sta $D707                            ; zero the black char
        .byte $80, $00, $81, $00, $00
        .byte $03                            ; fill
        .word 64
        .word $0000
        .byte $00
        .word <>WAIT_BLACK_ADDR
        .byte `WAIT_BLACK_ADDR
        .byte $00
        .word $0000
        lda #FCM_SCREEN_MODE                 ; fcm_scr_ptr's row stride
        sta screen_mode
        ldy #VIEW_ROWS - 1
_bws_row:
        sty snc_row
        ldx #PHYS_COLS - 1
_bws_col:
        txa
        jsr fcm_scr_ptr                      ; PTR = screen word (X/Y kept)
        ldz #0
        lda #<WAIT_BLACK_CODE
        sta [PTR],z
        inz
        lda #>WAIT_BLACK_CODE
        sta [PTR],z
        dex
        bpl _bws_col
        dey
        bpl _bws_row
        ; A small window: a navy title strip (2 rows), a grey row with the
        ; message, the bevelled bottom edge -- the game's popup chrome. Text
        ; is black on grey: main's set_screen_mode clears colour RAM (ink 0)
        ; before this screen is replaced, so no other ink would survive.
        ldx #WAIT_BOX_X
_bws_cell:
        ldy #0                               ; Y = 0 left edge, 1 middle, 2 right
        cpx #WAIT_BOX_X
        beq +
        iny
        cpx #WAIT_BOX_X + WAIT_BOX_W - 1
        bne +
        iny
+       sty bws_edge
        lda #TXS_TOP << 4
        sta text_style
        lda bws_side,y
        ldy #WAIT_ROW - 1
        jsr text_put
        lda #TXS_BOT << 4
        sta text_style
        ldy bws_edge
        lda bws_side,y
        ldy #WAIT_ROW
        jsr text_put
        lda #ST_PANEL
        sta text_style
        ldy #WAIT_ROW + 1                    ; three grey rows
-       phy
        ldy bws_edge
        lda bws_side,y
        ply
        jsr text_put
        iny
        cpy #WAIT_ROW + 4
        bne -
        ldy bws_edge
        lda bws_bottom,y
        ldy #WAIT_ROW + 4
        jsr text_put
        inx
        cpx #WAIT_BOX_X + WAIT_BOX_W
        bne _bws_cell
        lda #<str_wait
        sta text_src
        lda #>str_wait
        sta text_src+1
        ldx #(PHYS_COLS - STR_WAIT_LEN) / 2
        ldy #WAIT_ROW + 2
        jsr text_print
        ldz #0                               ; Z = 0, as the rest of the loader expects
        rts

        .include "shared/thin_enc.asm"
        .enc "thin"
str_wait:
        .text "Building your city..."
STR_WAIT_LEN = * - str_wait
        .byte 0
        .enc "none"
bws_side:       .byte $80 | TG_LCAP, $A0, $80 | TG_RCAP
bws_bottom:     .byte $80 | TG_FRAME_BL, $80 | TG_FRAME_B, $80 | TG_FRAME_BR
bws_edge:       .byte 0

boot_expand_chars:
        sei
        ldx #7
-       lda EXP_SRC,x
        sta exp_zp_save,x
        dex
        bpl -

        lda #$00                            ; bank 4 (64 KB, as two 32 KB jobs:
        sta $D707                           ; a count of 0 is not 64 KB everywhere)
        .byte $80, $00
        .byte $81, ATTIC_EXPAND_PHYS >> 20
        .byte $00
        .byte $00                           ; copy
        .word $8000
        .word <>CHAR_DATA
        .byte `CHAR_DATA
        .word <>ATTIC_EXPAND_PHYS
        .byte (ATTIC_EXPAND_PHYS >> 16) & $0F
        .byte $00
        .word $0000
        lda #$00
        sta $D707
        .byte $80, $00
        .byte $81, ATTIC_EXPAND_PHYS >> 20
        .byte $00
        .byte $00                           ; copy
        .word $8000
        .word <>(CHAR_DATA + $8000)
        .byte `CHAR_DATA
        .word <>(ATTIC_EXPAND_PHYS + $8000)
        .byte (ATTIC_EXPAND_PHYS >> 16) & $0F
        .byte $00
        .word $0000

        lda #$00                            ; airport chars -> Attic scratch + 64 KB
        sta $D707
        .byte $80, $00
        .byte $81, ATTIC_EXPAND_PHYS >> 20
        .byte $00
        .byte $00
        .word AIRPORT_ART_CHARS * 64
        .word <>(AIRPORT_ASSET_ADDR + $300)
        .byte `(AIRPORT_ASSET_ADDR + $300)
        .word <>(ATTIC_EXPAND_PHYS + $10000)
        .byte ((ATTIC_EXPAND_PHYS + $10000) >> 16) & $0F
        .byte $00
        .word $0000

        lda #$00                            ; airport cursor + layout -> bank 1
        sta $D707
        .byte $80, $00
        .byte $81, $00
        .byte $00
        .byte $00
        .word $0300
        .word <>AIRPORT_ASSET_ADDR
        .byte `AIRPORT_ASSET_ADDR
        .word <>AIRPORT_RT_ADDR
        .byte `AIRPORT_RT_ADDR
        .byte $00
        .word $0000

        lda #<ATTIC_EXPAND_PHYS
        ldx #<DBL_CHAR_ADDR
        ldy #`DBL_CHAR_ADDR
        jsr exp_set_ptrs
        lda #<EXP_IDS
        sta exp_count
        lda #>EXP_IDS
        sta exp_count+1
        jsr exp_run

        lda #<ATTIC_EXPAND_PHYS
        ldx #<DBL_AP_ADDR
        ldy #`DBL_AP_ADDR
        jsr exp_set_ptrs
        inc EXP_SRC+2                       ; Attic scratch + $10000
        lda #>DBL_AP_ADDR
        sta EXP_DST+1
        lda #<AIRPORT_ART_CHARS
        sta exp_count
        lda #>AIRPORT_ART_CHARS
        sta exp_count+1
        jsr exp_run

        ; Zone building variants (shared/zonevar_art.asm): the asset is in Attic
        ; at ATTIC_ZONEVAR_PHYS, region after region; double each into place.
        lda #<ATTIC_ZONEVAR_PHYS
        sta EXP_SRC
        lda #>ATTIC_ZONEVAR_PHYS
        sta EXP_SRC+1
        lda #`ATTIC_ZONEVAR_PHYS
        sta EXP_SRC+2
        lda #ATTIC_ZONEVAR_PHYS >> 24
        sta EXP_SRC+3
        ldx #0
_bec_zv:
        lda zvr_dst0,x                      ; exp_run leaves EXP_SRC on the next region
        sta EXP_DST
        lda zvr_dst1,x
        sta EXP_DST+1
        lda zvr_dst2,x
        sta EXP_DST+2
        lda #0
        sta EXP_DST+3
        sta exp_count+1
        lda zvr_count,x
        sta exp_count
        phx
        jsr exp_run
        plx
        inx
        cpx #len(ZV_REGIONS)
        bne _bec_zv

        jsr boot_build_text_sets

        ldx #7
-       lda exp_zp_save,x
        sta EXP_SRC,x
        dex
        bpl -
        cli
        rts

; EXP_SRC = Attic scratch base, EXP_DST = Y:X:$00 (bank:lo, page from caller).
exp_set_ptrs:
        lda #<ATTIC_EXPAND_PHYS
        sta EXP_SRC
        lda #>ATTIC_EXPAND_PHYS
        sta EXP_SRC+1
        lda #(ATTIC_EXPAND_PHYS >> 16) & $FF
        sta EXP_SRC+2
        lda #ATTIC_EXPAND_PHYS >> 24
        sta EXP_SRC+3
        stx EXP_DST
        lda #>DBL_CHAR_ADDR
        sta EXP_DST+1
        sty EXP_DST+2
        lda #0
        sta EXP_DST+3
        rts

; Double exp_count chars from [EXP_SRC] (64 B each) to [EXP_DST] (128 B each).
exp_run:
        ldz #0
_exr_px:
        lda [EXP_SRC],z
        sta exp_pix
        stz exp_z                           ; STZ stores the Z register (intended)
        tza
        jsr fcm_dbl_off
        taz
        lda exp_pix
        sta [EXP_DST],z
        inz
        sta [EXP_DST],z
        ldz exp_z
        inz
        cpz #64
        bne _exr_px
        clc                                 ; next source char (+64)
        lda EXP_SRC
        adc #64
        sta EXP_SRC
        bcc +
        inc EXP_SRC+1
        bne +
        inc EXP_SRC+2
+       clc                                 ; next destination char (+128)
        lda EXP_DST
        adc #128
        sta EXP_DST
        bcc +
        inc EXP_DST+1
        bne +
        inc EXP_DST+2
+       lda exp_count
        bne +
        dec exp_count+1
+       dec exp_count
        lda exp_count
        ora exp_count+1
        bne exp_run
        rts

zvr_count:      .byte ZV_REGIONS[:,0]
zvr_dst0:       .byte <ZV_REGIONS[:,1]
zvr_dst1:       .byte >ZV_REGIONS[:,1]
zvr_dst2:       .byte `ZV_REGIONS[:,1]
exp_zp_save:    .fill 8
exp_count:      .word 0
exp_pix:        .byte 0
exp_z:          .byte 0

;---------------------------------------------------------------------------------------
; boot_build_text_sets: the four UI text sets (platform.asm TXS_*), then their
; custom pieces (TG_*), and the UI palette entries they use (PAL_*).
;
; Each set is the ROM's mixed-case charset (THIN_ROM_CHARSET, 1 bit a pixel,
; screen codes 0..THIN_GLYPHS-1) re-cut through a row map: output row r shows
; ROM row bts_src[r] ($FF = none) with ink $FF (the cell's colour-RAM colour)
; on background colour bts_bg[r]. Runs inside boot_expand_chars (IRQs off,
; EXP_SRC / EXP_DST saved).
;---------------------------------------------------------------------------------------
BTS_DESC_LEN = 3 + 16

boot_build_text_sets:
        jsr boot_ui_palette
        ldx #0
_bts_set:
        lda bts_desc,x
        sta EXP_DST
        lda bts_desc+1,x
        sta EXP_DST+1
        lda bts_desc+2,x
        sta EXP_DST+2
        ldy #0
-       lda bts_desc+3,x
        sta bts_map,y
        inx
        iny
        cpy #16
        bne -
        txa
        clc
        adc #3
        sta bts_d                           ; = the next descriptor
        lda #<THIN_ROM_CHARSET
        sta EXP_SRC
        lda #>THIN_ROM_CHARSET
        sta EXP_SRC+1
        lda #`THIN_ROM_CHARSET
        sta EXP_SRC+2
        lda #0
        sta EXP_SRC+3
        sta EXP_DST+3
        sta bts_g
_bts_glyph:
        ldy #0                              ; output row
_bts_row:
        lda #0
        sta exp_pix
        ldx bts_map,y                       ; ROM row, or $FF for none
        bmi +
        txa
        taz
        lda [EXP_SRC],z
        sta exp_pix
+       tya
        asl
        asl
        asl
        taz
        ldx bts_map+8,y                     ; background colour
_bts_px:
        txa
        asl exp_pix
        bcc +
        lda #$FF                            ; ink: the colour-RAM colour
+       sta [EXP_DST],z
        inz
        tza
        and #7
        bne _bts_px
        iny
        cpy #8
        bne _bts_row
        clc
        lda EXP_SRC
        adc #8
        sta EXP_SRC
        bcc +
        inc EXP_SRC+1
+       clc
        lda EXP_DST
        adc #64
        sta EXP_DST
        bcc +
        inc EXP_DST+1
        bne +
        inc EXP_DST+2
+       inc bts_g
        lda bts_g
        cmp #THIN_GLYPHS
        bne _bts_glyph
        ldx bts_d
        cpx #4 * BTS_DESC_LEN
        bne _bts_set

        ; Custom pieces: (set, code, 64 pixels) records, $FF ends.
        lda #<bts_custom
        sta _bcg_rd+1
        lda #>bts_custom
        sta _bcg_rd+2
_bcg_entry:
        ldy #0
        jsr _bcg_rd
        cmp #$FF
        beq _bcg_done
        tax
        lda bts_set_off,x
        tax
        iny
        jsr _bcg_rd                         ; code -> code * 64
        sta bts_t
        lda #0
        sta bts_t+1
        ldz #6
-       asl bts_t
        rol bts_t+1
        dez
        bne -
        clc
        lda bts_desc,x
        adc bts_t
        sta EXP_DST
        lda bts_desc+1,x
        adc bts_t+1
        sta EXP_DST+1
        lda bts_desc+2,x
        adc #0
        sta EXP_DST+2
-       iny
        jsr _bcg_rd
        sta [EXP_DST],z                     ; (Z = 0 from the shift loop)
        inz
        cpz #64
        bne -
        clc
        lda _bcg_rd+1
        adc #66
        sta _bcg_rd+1
        bcc _bcg_entry
        inc _bcg_rd+2
        bra _bcg_entry
_bcg_done:
        ldz #0
        rts
_bcg_rd:
        lda $FFFF,y
        rts

; The UI colours (platform.asm PAL_*): nibble-swapped bytes for $D100/$D200/$D300.
boot_ui_palette:
        ldx #7
-       lda bup_r,x
        sta $D100 + PAL_NAVY,x
        lda bup_g,x
        sta $D200 + PAL_NAVY,x
        lda bup_b,x
        sta $D300 + PAL_NAVY,x
        dex
        bpl -
        rts
NSW .function v
        .endf ((v & $0F) << 4) | (v >> 4)
;           navy      navy hi   navy lo   paper     rule      margin    shade     ink rule
bup_r:  .byte NSW(30),  NSW(100), NSW(12),  NSW(252), NSW(172), NSW(214), NSW(136), NSW(52)
bup_g:  .byte NSW(58),  NSW(136), NSW(24),  NSW(246), NSW(202), NSW(70),  NSW(136), NSW(62)
bup_b:  .byte NSW(122), NSW(206), NSW(62),  NSW(226), NSW(238), NSW(70),  NSW(136), NSW(104)
        .cerror PAL_INKRULE != PAL_NAVY + 7, "boot_ui_palette writes PAL_NAVY..PAL_NAVY+7"

; Set descriptors: address (3 bytes), ROM row per output row, background per row.
BTS_NONE = $FF
bts_desc:
        .byte <TXS_PANEL_ADDR, >TXS_PANEL_ADDR, `TXS_PANEL_ADDR
        .byte 0, 1, 2, 3, 4, 5, 6, 7
        .fill 8, PAL_PANEL
        .byte <TXS_TOP_ADDR, >TXS_TOP_ADDR, `TXS_TOP_ADDR
        .byte BTS_NONE, BTS_NONE, BTS_NONE, BTS_NONE, 0, 1, 2, 3
        .byte PAL_OUTLINE, PAL_NAVY_HI, PAL_NAVY, PAL_NAVY, PAL_NAVY, PAL_NAVY, PAL_NAVY, PAL_NAVY
        .byte <TXS_BOT_ADDR, >TXS_BOT_ADDR, `TXS_BOT_ADDR
        .byte 4, 5, 6, 7, BTS_NONE, BTS_NONE, BTS_NONE, BTS_NONE
        .byte PAL_NAVY, PAL_NAVY, PAL_NAVY, PAL_NAVY, PAL_NAVY, PAL_NAVY, PAL_NAVY_LO, PAL_OUTLINE
        .byte <TXS_PAPER_ADDR, >TXS_PAPER_ADDR, `TXS_PAPER_ADDR
        .byte 0, 1, 2, 3, 4, 5, 6, 7
        .byte PAL_PAPER, PAL_PAPER, PAL_PAPER, PAL_PAPER, PAL_PAPER, PAL_PAPER, PAL_PAPER, PAL_RULE
        .cerror * - bts_desc != 4 * BTS_DESC_LEN, "bts_desc size"
        .cerror TXS_PANEL != 0 || TXS_TOP != 1 || TXS_BOT != 2 || TXS_PAPER != 3, "bts_desc order follows TXS_*"
bts_set_off:
        .byte 0, BTS_DESC_LEN, 2 * BTS_DESC_LEN, 3 * BTS_DESC_LEN

; Custom pieces, one pixel a character: k black outline, w white, g panel grey,
; s frame shadow, n / h / l navy face / highlight / shadow, p paper, r paper
; rule, m margin red, d total-rule ink.
        .enc "pix"
        .cdef "kk", PAL_OUTLINE
        .cdef "ww", PAL_LIGHT
        .cdef "gg", PAL_PANEL
        .cdef "ss", PAL_SHADE
        .cdef "nn", PAL_NAVY
        .cdef "hh", PAL_NAVY_HI
        .cdef "ll", PAL_NAVY_LO
        .cdef "pp", PAL_PAPER
        .cdef "rr", PAL_RULE
        .cdef "mm", PAL_MARGIN
        .cdef "dd", PAL_INKRULE
bts_custom:
        ; --- panel: the dialog frame below the title bar ---
        .byte TXS_PANEL, TG_LCAP
        .text "kwgggggg", "kwgggggg", "kwgggggg", "kwgggggg", "kwgggggg", "kwgggggg", "kwgggggg", "kwgggggg"
        .byte TXS_PANEL, TG_RCAP
        .text "ggggggsk", "ggggggsk", "ggggggsk", "ggggggsk", "ggggggsk", "ggggggsk", "ggggggsk", "ggggggsk"
        .byte TXS_PANEL, TG_FRAME_B
        .text "gggggggg", "gggggggg", "gggggggg", "gggggggg", "gggggggg", "gggggggg", "ssssssss", "kkkkkkkk"
        .byte TXS_PANEL, TG_FRAME_BL
        .text "kwgggggg", "kwgggggg", "kwgggggg", "kwgggggg", "kwgggggg", "kwgggggg", "kwssssss", "kkkkkkkk"
        .byte TXS_PANEL, TG_FRAME_BR
        .text "ggggggsk", "ggggggsk", "ggggggsk", "ggggggsk", "ggggggsk", "ggggggsk", "sssssssk", "kkkkkkkk"
        .byte TXS_PANEL, TG_GROOVE
        .text "gggggggg", "gggggggg", "gggggggg", "ssssssss", "wwwwwwww", "gggggggg", "gggggggg", "gggggggg"
        ; --- navy bar ends (title bars, buttons) ---
        .byte TXS_TOP, TG_LCAP
        .text "kkkkkkkk", "khhhhhhh", "khnnnnnn", "khnnnnnn", "khnnnnnn", "khnnnnnn", "khnnnnnn", "khnnnnnn"
        .byte TXS_TOP, TG_RCAP
        .text "kkkkkkkk", "hhhhhhlk", "nnnnnnlk", "nnnnnnlk", "nnnnnnlk", "nnnnnnlk", "nnnnnnlk", "nnnnnnlk"
        .byte TXS_BOT, TG_LCAP
        .text "khnnnnnn", "khnnnnnn", "khnnnnnn", "khnnnnnn", "khnnnnnn", "khnnnnnn", "khllllll", "kkkkkkkk"
        .byte TXS_BOT, TG_RCAP
        .text "nnnnnnlk", "nnnnnnlk", "nnnnnnlk", "nnnnnnlk", "nnnnnnlk", "nnnnnnlk", "lllllllk", "kkkkkkkk"
        ; --- ledger paper ---
        .byte TXS_PAPER, TG_MARGIN
        .text "ppppmpmp", "ppppmpmp", "ppppmpmp", "ppppmpmp", "ppppmpmp", "ppppmpmp", "ppppmpmp", "rrrrmrmr"
        .byte TXS_PAPER, TG_RULE1
        .text "pppppppp", "pppppppp", "pppppppp", "pppppppp", "pppppppp", "pppppppp", "pppppppp", "dddddddd"
        .byte TXS_PAPER, TG_RULE2
        .text "pppppppp", "pppppppp", "pppppppp", "pppppppp", "pppppppp", "dddddddd", "pppppppp", "dddddddd"
        .byte $FF
        .enc "none"

bts_map:        .fill 16
bts_d:          .byte 0
bts_g:          .byte 0
bts_t:          .word 0

        .cerror * > SPLASH_SCREEN, "loader runs into the splash screen / chars in bank 0 ($A000)"
        .cerror ATTIC_EXPAND_PHYS + $10000 + AIRPORT_ART_CHARS * 64 > ATTIC_MAINIMG_PHYS, "expand scratch overlaps the staged main program in Attic"
