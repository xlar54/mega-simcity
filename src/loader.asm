;=======================================================================================
; MEGA-SimCity loader -- Phase 1: prove the trampoline before stripping main.
;
; Built as its own PRG. BASIC SYS bootstraps INTO HERE, not into mega-simcity.prg
; directly. Job:
;   1. KERNAL_LOAD every disk asset (tileset, uitiles, ovr-disk, ovr-inspect,
;      ovr-budget, ovr-disaster, ovr-eval) into its Attic slot.
;   2. Init the palette and DMA every char bitmap into char RAM. Display mode
;      is left at the C65 BASIC default; main owns display-state changes.
;   3. Hop to a tail trampoline parked at TRAMP_DEST ($1600) that KERNAL_LOADs
;      mega-simcity.prg over us at $2001 and JMPs to main_entry.
;
; The whole loader runs in pristine BASIC65 env: no SEI, no 40 MHz, no custom
; MAP, no $01 / $D030 / VIC-mode changes. That's what HYPPO LOAD requires, so
; the loader is the one place every KERNAL call lives at boot. Note: this is
; about BOOT asset loading. The in-game SAVE/LOAD overlays still use KERNAL
; disk I/O at gameplay time -- isolating BOOT loads is the point of this PRG,
; not eliminating KERNAL from the game.
;
; PHASING (see PR discussion):
;   Phase 1 (this commit): build the loader as a real PRG, leave main unchanged.
;     The loader stages assets, trampoline-loads mega-simcity.prg, and main
;     redundantly re-loads the same assets via its own app_init. That's
;     deliberate -- it proves the trampoline and second KERNAL_LOAD round-trip
;     on real hardware before we delete anything resident.
;   Phase 2 (follow-up): strip main of boot_load_*, assets.asm, tiles_load,
;     ui_load; main_entry assumes graphics assets are already resident. This
;     is where the ~9 KB resident savings actually land.
;=======================================================================================

        .cpu "45gs02"
        .include "platform.asm"
        .include "shared/ui_tile_layout.asm"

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

        ; --- Stage 1: disk -> Attic ---------------------------------------------------
        ; Each of these is a KERNAL_LOAD into a chip-RAM staging buffer plus a
        ; DMA up to the matching Attic slot. Same code as today's
        ; boot_load_overlays sequence, lifted verbatim from assets.asm.
        jsr boot_load_tileset                ; -> ATTIC_TILE_*
        jsr boot_load_ui_tiles               ; -> ATTIC_UI_TILE_*
        jsr boot_load_ovr_disk               ; -> ATTIC_OVR_DISK_*
        jsr boot_load_ovr_inspect            ; -> ATTIC_OVR_INSPECTOR_*
        jsr boot_load_ovr_budget             ; -> ATTIC_OVR_BUDGET_*
        jsr boot_load_ovr_disaster           ; -> ATTIC_OVR_DISASTER_*
        jsr boot_load_ovr_eval               ; -> ATTIC_OVR_EVAL_*
        jsr boot_load_ovr_sim                ; -> ATTIC_OVR_SIM_* + ATTIC_OVR_MMAP_*
        jsr boot_load_ovr_stage4             ; -> ovr-sim2 / -graph / -newcity / -scenario / -loaddlg

        ; --- Stage 2: char RAM ---------------------------------------------------------
        ; Display mode stays at the C65 BASIC default (text). Palette writes
        ; and char-RAM DMAs work in any VIC mode, so there's no reason to flip
        ; into FCM40 here -- main_entry will do that as its first display step.
        ; Keeping the loader in BASIC text mode means the final KERNAL_LOAD in
        ; the trampoline runs in the same VIC state that the boot_load_* calls
        ; above run in. The map and UI charsets DMA from Attic; only the small
        ; runtime/control chars still STAMP_CHAR-DMA from bitmap tables baked
        ; into THIS PRG (cursor, top-strip buttons, OK button, population icon).
        jsr tiles_init_palette
        jsr tiles_load
        jsr ui_load
        jsr boot_load_buildings              ; stadium/seaport art -> char RAM
        jsr boot_load_airport                ; 16x16 airport art + cursor -> bank 5
        jsr boot_load_actor_shapes           ; monster / truck / plane / ship sprites -> bank 5
        jsr boot_expand_chars                ; 640 mode: double every char's pixels (see below)

        ; --- Stage 3: hand off to the tail trampoline ---------------------------------
        ; The next step KERNAL_LOADs mega-simcity.prg over us, which means the
        ; running instruction stream cannot be inside the loader anymore. Copy
        ; a tiny trampoline (KERNAL_SETBNK/SETLFS/SETNAM/LOAD + JMP) into
        ; TRAMP_DEST ($1600, reserved in platform.asm) and jump to it.
        ; mega-simcity.prg's load range starts at LOWRAM_ADDR ($1700: the
        ; lowram segment, then the BASIC stub at $2001 and resident code), so
        ; the $1600 page is untouched by the second LOAD. The trampoline must
        ; stay inside $1600-$16FF (asserted below).
        ;
        ; LOAD convention: secondary=1 (use the PRG header, $1700). main.asm
        ; still puts its BASIC stub at $2001..$2011 and main_entry at $2012,
        ; which is pinned above. The LOAD gets BOOT_LOAD_TRIES attempts; after
        ; that the border goes red and a message is printed (the loader body is
        ; partly overwritten by then, so the trampoline carries its own text).
        ldx #tramp_size
_lcp:   lda tramp_src-1,x
        sta TRAMP_DEST-1,x
        dex
        bne _lcp
        jmp TRAMP_DEST

tramp_src:
.logical TRAMP_DEST
        lda #BOOT_LOAD_TRIES
        sta tr_tries
tr_try:
        lda #$00                             ; data bank = 0 (chip RAM)
        ldx #$00                             ; filename bank = 0
        jsr KERNAL_SETBNK
        lda #$00                             ; logical file 0
        ldx #$08                             ; device 8
        ldy #$01                             ; secondary 1 = use PRG header for load addr
        jsr KERNAL_SETLFS
        lda #main_prg_name_end - main_prg_name
        ldx #<main_prg_name
        ldy #>main_prg_name
        jsr KERNAL_SETNAM
        lda #$00                             ; 0 = LOAD (1 = VERIFY)
        ldx #$00                             ; X/Y unused when secondary=1
        ldy #$00
        jsr KERNAL_LOAD
        bcc tr_ok
        dec tr_tries
        bne tr_try
        lda #2                               ; red border = boot failed
        sta $D020
        ldx #0
-       lda tr_msg,x
        beq tr_park
        stx tr_tries
        jsr KERNAL_CHROUT
        ldx tr_tries
        inx
        bne -
tr_park:
        jmp tr_park
tr_ok:
        ; mega-simcity is now resident from $1700. JMP to its entry point.
        jmp main_entry
tr_tries:
        .byte 0
tr_msg:
        .byte $0D
        .text "disk error loading mega-simcity" ; lower case: 64tass -a -> PETSCII upper
        .byte $0D
        .text "check the disk, then reset."
        .byte $0D, 0
main_prg_name:
        .text "mega-simcity"
main_prg_name_end:
.endlogical
tramp_size = * - tramp_src
        .cerror tramp_size > 255, "loader trampoline > 255 bytes; X-indexed copy loop overflows"
        .cerror TRAMP_DEST + tramp_size > LOWRAM_ADDR, "loader trampoline runs into LOWRAM_ADDR; the main PRG LOAD would overwrite it"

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

        ; Thin hi-res font (platform.asm THIN_*): ROM mixed-case set, 1 bit per
        ; pixel -> FCM glyphs, black on the panel grey, at THIN_FONT_ADDR.
        lda #<THIN_ROM_CHARSET
        sta EXP_SRC
        lda #>THIN_ROM_CHARSET
        sta EXP_SRC+1
        lda #`THIN_ROM_CHARSET
        sta EXP_SRC+2
        lda #0
        sta EXP_SRC+3
        sta EXP_DST+3
        lda #<THIN_FONT_ADDR
        sta EXP_DST
        lda #>THIN_FONT_ADDR
        sta EXP_DST+1
        lda #`THIN_FONT_ADDR
        sta EXP_DST+2
        ldx #0
_tf_glyph:
        ldy #0                              ; glyph row
_tf_row:
        tya
        taz
        lda [EXP_SRC],z
        sta exp_pix
        tya
        asl
        asl
        asl
        taz                                 ; row * 8
_tf_px:
        lda #THIN_BG
        asl exp_pix
        bcc +
        lda #THIN_FG
+       sta [EXP_DST],z
        inz
        tza
        and #7
        bne _tf_px
        iny
        cpy #8
        bne _tf_row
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
+       inx
        cpx #THIN_GLYPHS
        bne _tf_glyph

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

exp_zp_save:    .fill 8
exp_count:      .word 0
exp_pix:        .byte 0
exp_z:          .byte 0

