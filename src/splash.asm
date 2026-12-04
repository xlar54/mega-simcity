;=======================================================================================
; Boot splash (loader only).
;
; The picture is tools/art -> src/assets/splash.iff (an Amiga IFF ILBM, 640x200,
; 16 colours), turned into the disk asset "splash" by tools/iff2m65.py at build
; time: 1000 NCM chars (64000 bytes) + a 16-colour palette (48 bytes). Replace
; the IFF and rebuild to change the picture.
;
; DISPLAY MODE: VIC-IV 16-bit text mode (CHR16) in H640 with nybble-colour (NCM)
; chars. An NCM char is 16 pixels x 8 rows at 4 bits a pixel (64 bytes), so 40 x
; 25 of them cover 640x200 with a unique char per cell: 64000 bytes, the same
; packed pixels a 4-bitplane screen holds, but each char can live at any 64-byte
; address in chip RAM (the 16-bit screen code is the address / 64). That is what
; makes it fit (see below). Nybble n is palette entry SPLASH_PAL_BASE + n: the
; colour RAM byte is SPLASH_PAL_BASE + 15 with attributes off ($D031 bit 5), so
; 1..14 map to $11..$1E, 15 to $1F, and 0 shows the background register $D021
; (= SPLASH_PAL_BASE). C65 bitplanes would need 4 x 16000 bytes in fixed 8 KB-
; aligned slots of banks 0/1, which this boot layout cannot give.
;
; MEMORY (all of it free from the first load until boot_expand_chars):
;   SPLASH_STAGE   $40000  the KERNAL LOAD target (bank 4 is char RAM, written
;                          only from tiles_load on, after this has been copied out)
;   SPLASH_HI_ADDR $12000-$1F7FF  chars 0..863 (bank 1: airport cursor, thin font,
;                          doubled airport chars are written there by
;                          boot_expand_chars; $1F800 is the colour-RAM mirror)
;   SPLASH_SCREEN  $0A000-$0A7CF  40x25 16-bit screen codes (bank 0 above the
;                          loader; mega-simcity.prg is only copied in at the very
;                          end and stops below $A000)
;   SPLASH_LO_ADDR $0A800-$0C9FF  chars 864..999
;   colour RAM     $FF81000-$FF817CF  (offset $1000: clear of the 80x25 text
;                          colours the KERNAL uses at offset 0)
;   palette        entries $10..$1F of the palette bank the VIC shows ($D070);
;                          the game palette is applied only after splash_off.
;
; The VIC registers changed here are saved first. splash_off (after the last
; KERNAL call) restores them, blanks the display and leaves the border black
; until main's set_screen_mode; splash_restore (fatal disk error) restores the
; BASIC text screen exactly so the error message is visible.
;=======================================================================================

SPLASH_HOLD_FRAMES  = 150                               ; ~3 s (PAL) after the last load
        .cerror SPLASH_HOLD_FRAMES > 255, "splash hold counts in X"
SPLASH_STAGE        = $40000
SPLASH_CHARS        = 1000
SPLASH_PIX_BYTES    = SPLASH_CHARS * 64
SPLASH_FILE_BYTES   = 2 + SPLASH_PIX_BYTES + 48         ; header + chars + palette
SPLASH_HI_ADDR      = $12000
SPLASH_HI_END       = $1F800
SPLASH_HI_CHARS     = (SPLASH_HI_END - SPLASH_HI_ADDR) / 64
SPLASH_SCREEN       = $0A000
SPLASH_LO_ADDR      = $0A800
SPLASH_LO_CHARS     = SPLASH_CHARS - SPLASH_HI_CHARS
SPLASH_LO_END       = SPLASH_LO_ADDR + SPLASH_LO_CHARS * 64
SPLASH_COLOUR_PHYS  = $FF81000
SPLASH_PAL_BASE     = $10
SPL_PTR             = $FB                               ; 32-bit pointer, $FB-$FE (free for programs)

        .cerror SPLASH_STAGE + SPLASH_FILE_BYTES > $50000, "splash file overflows bank 4"
        .cerror SPLASH_HI_END > DBL_AP_ADDR_END, "splash chars run into the colour-RAM mirror at $1F800"
        .cerror SPLASH_HI_ADDR < $12000, "splash chars in the reserved KERNAL/DOS bank-1 workspace"
        .cerror SPLASH_SCREEN + SPLASH_CHARS * 2 > SPLASH_LO_ADDR, "splash screen runs into its chars"
        .cerror SPLASH_LO_END > $F700, "splash chars run past BASIC's bank-0 area ($F6FF)"
        .cerror SPLASH_SCREEN < OVR_WINDOW_ADDR, "splash screen inside mega-simcity.prg's load range"
        .cerror (SPLASH_HI_ADDR | SPLASH_LO_ADDR) & 63, "splash chars must be 64-byte aligned"

; Load the picture and show it. Never fatal: if the file is missing or short,
; the boot carries on with the BASIC screen.
splash_show:
        lda #BOOT_LOAD_TRIES
        sta spl_tries
_ss_try:
        lda #`SPLASH_STAGE                  ; data bank 4; filename bank 0
        ldx #$00
        jsr KERNAL_SETBNK                   ; before every SETLFS/SETNAM/LOAD
        lda #0
        ldx #8
        ldy #0
        jsr KERNAL_SETLFS
        lda #splash_name_end - splash_name
        ldx #<splash_name
        ldy #>splash_name
        jsr KERNAL_SETNAM
        lda #$40                            ; load raw to X/Y (header lands at +0)
        ldx #<SPLASH_STAGE
        ldy #>SPLASH_STAGE
        jsr KERNAL_LOAD
        bcc _ss_loaded
        dec spl_tries
        bne _ss_try
        rts
_ss_loaded:
        cpy #>(SPLASH_STAGE + SPLASH_FILE_BYTES - 1)    ; X/Y = end address: whole file?
        bcc _ss_short
        bne +
        cpx #<(SPLASH_STAGE + SPLASH_FILE_BYTES - 1)
        bcc _ss_short
+
        ; chars 0..863 -> bank 1, 864..999 -> bank 0, palette -> spl_pal
        lda #$00
        sta $D707
        .byte $80, $00, $81, $00, $00
        .byte $00                           ; copy
        .word SPLASH_HI_CHARS * 64
        .word <>(SPLASH_STAGE + 2)
        .byte `SPLASH_STAGE
        .word <>SPLASH_HI_ADDR
        .byte `SPLASH_HI_ADDR
        .byte $00
        .word $0000
        lda #$00
        sta $D707
        .byte $80, $00, $81, $00, $00
        .byte $00
        .word SPLASH_LO_CHARS * 64
        .word <>(SPLASH_STAGE + 2 + SPLASH_HI_CHARS * 64)
        .byte `SPLASH_STAGE
        .word <>SPLASH_LO_ADDR
        .byte `SPLASH_LO_ADDR
        .byte $00
        .word $0000
        lda #$00
        sta $D707
        .byte $80, $00, $81, $00, $00
        .byte $00
        .word 48
        .word <>(SPLASH_STAGE + 2 + SPLASH_PIX_BYTES)
        .byte `SPLASH_STAGE
        .word spl_pal
        .byte $00
        .byte $00
        .word $0000

        ; screen codes: SPLASH_SCREEN is above $A000, which the CPU sees as ROM
        ; in the boot MAP, so write it (and colour RAM) through a 32-bit pointer
        lda #<SPLASH_SCREEN
        sta SPL_PTR
        lda #>SPLASH_SCREEN
        sta SPL_PTR+1
        lda #`SPLASH_SCREEN
        sta SPL_PTR+2
        lda #0
        sta SPL_PTR+3
        lda #<(SPLASH_HI_ADDR / 64)
        ldx #>(SPLASH_HI_ADDR / 64)
        ldy #<SPLASH_HI_CHARS
        ldz #>SPLASH_HI_CHARS
        jsr spl_codes
        lda #<(SPLASH_LO_ADDR / 64)
        ldx #>(SPLASH_LO_ADDR / 64)
        ldy #<SPLASH_LO_CHARS
        ldz #>SPLASH_LO_CHARS
        jsr spl_codes

        ; colour RAM: NCM flag, colour SPLASH_PAL_BASE + 15, for every cell
        lda #<SPLASH_COLOUR_PHYS
        sta SPL_PTR
        lda #>SPLASH_COLOUR_PHYS
        sta SPL_PTR+1
        lda #(SPLASH_COLOUR_PHYS >> 16) & $FF
        sta SPL_PTR+2
        lda #SPLASH_COLOUR_PHYS >> 24
        sta SPL_PTR+3
        ldx #>(SPLASH_CHARS * 2 + 255)      ; whole pages (the tail past 2000 is unused)
        ldz #0
-       lda #$08                            ; byte 0: bit 3 = nybble-colour char
        sta [SPL_PTR],z
        inz
        lda #SPLASH_PAL_BASE + 15           ; byte 1: palette block + colour 15
        sta [SPL_PTR],z
        inz
        bne -
        inc SPL_PTR+1
        dex
        bne -

        ; palette: entries SPLASH_PAL_BASE.. of the bank the VIC shows ($D070
        ; BTPALSEL), so edit that bank (MAPEDPAL) for the duration
        lda $D070
        sta spl_d070
        and #$30
        asl
        asl
        sta spl_tmp
        lda spl_d070
        and #$3F
        ora spl_tmp
        sta $D070
        ldx #15
-       lda spl_pal,x
        sta $D100 + SPLASH_PAL_BASE,x
        lda spl_pal+16,x
        sta $D200 + SPLASH_PAL_BASE,x
        lda spl_pal+32,x
        sta $D300 + SPLASH_PAL_BASE,x
        dex
        bpl -
        lda spl_d070
        sta $D070

        ; save the registers we change, then switch the VIC over
        ldx #SPL_NREGS - 1
-       ldy spl_regs,x
        lda $D000,y
        sta spl_save,x
        dex
        bpl -
        lda #$47                            ; VIC-IV personality (BASIC65 has it already)
        sta VIC4_KEY
        lda #$53
        sta VIC4_KEY
        lda #$80                            ; hot registers off: a KERNAL write to $D011 /
        trb VIC4_HOTREGS                    ; $D016 / $D031 can't reset the pointers below
        lda #SPLASH_PAL_BASE                ; nybble 0 / border = colour 0 of the picture
        sta BACKCOL
        sta BORDERCOL
        lda VIC3_CTRL
        and #%01000111                      ; attributes, bitplanes, V400 off
        ora #%10000000                      ; H640
        sta VIC3_CTRL
        lda VIC4_CTRL
        and #%11111000
        ora #%00000101                      ; CHR16 + FCLRHI (full / nybble colour above char 255)
        sta VIC4_CTRL
        lda #80                             ; 40 chars x 2 bytes a row
        sta VIC4_LINESTPLSB
        lda #0
        sta VIC4_LINESTPMSB
        lda #40
        sta VIC4_CHRCOUNT
        lda #25
        sta VIC4_DISPROWS
        lda #<SPLASH_SCREEN
        sta VIC4_SCRNPTRLSB
        lda #>SPLASH_SCREEN
        sta VIC4_SCRNPTRMSB
        lda #`SPLASH_SCREEN
        sta VIC4_SCRBPTRBNK
        lda #0                              ; screen MB 0, CHRCOUNT bits 8-9 = 0
        sta VIC4_SCRNPTRMB
        lda #<(SPLASH_COLOUR_PHYS - $FF80000)
        sta VIC4_COLPTRLSB
        lda #>(SPLASH_COLOUR_PHYS - $FF80000)
        sta VIC4_COLPTRMSB
        lda #1
        sta spl_on
_ss_short:
        rts

; Write Y/Z (count) consecutive 16-bit screen codes from X:A at [SPL_PTR].
spl_codes:
        sta spl_code
        stx spl_code+1
        sty spl_count
        stz spl_count+1                     ; STZ stores the Z register (the count high byte)
_sc_loop:
        ldz #0
        lda spl_code
        sta [SPL_PTR],z
        inz
        lda spl_code+1
        sta [SPL_PTR],z
        clc
        lda SPL_PTR
        adc #2
        sta SPL_PTR
        bcc +
        inc SPL_PTR+1
+       inc spl_code
        bne +
        inc spl_code+1
+       lda spl_count
        bne +
        dec spl_count+1
+       dec spl_count
        lda spl_count
        ora spl_count+1
        bne _sc_loop
        rts

; After the last KERNAL call: put the VIC back as BASIC had it, but blanked with a
; black border, so nothing shows while boot_expand_chars overwrites the picture.
; main's set_screen_mode turns the display back on.
splash_off:
        lda spl_on
        beq spl_off_done
        ; Hold the picture for SPLASH_HOLD_FRAMES after the last load (a fast SD
        ; card loads everything in a blink); any key skips. A frame = $D011 bit 7
        ; (raster bit 8) going high then low again, so PAL and NTSC both work.
        ldx #SPLASH_HOLD_FRAMES
_so_wait:
-       bit $D011
        bpl -
-       bit $D011
        bmi -
        lda $D610                           ; hardware key queue
        bne _so_skip
        dex
        bne _so_wait
        bra _so_go
_so_skip:
        sta $D610                           ; dequeue it: the game must not see it
_so_go:
        ; The picture's chars sit where main's SCREEN_RAM is: zero it, so main's
        ; first FCM frames (before render_init) show char 0, not picture bytes
        ; read as char codes. boot_expand_chars does not write there.
        lda #$00
        sta $D707
        .byte $80, $00, $81, $00, $00
        .byte $03                           ; fill
        .word PHYS_COLS * VIEW_ROWS * 2
        .word $0000                         ; fill value 0
        .byte $00
        .word <>SCREEN_RAM
        .byte `SCREEN_RAM
        .byte $00
        .word $0000
        lda #0
        sta spl_save + SPL_I_D020
        sta spl_save + SPL_I_D021
        lda spl_save + SPL_I_D011
        and #%11101111                      ; DEN off
        sta spl_save + SPL_I_D011
; Restore every saved VIC register (fatal-error path: the text screen comes back).
splash_restore:
        lda spl_on
        beq spl_off_done
        ldx #0
-       ldy spl_regs,x                      ; in table order: hot registers last
        lda spl_save,x
        sta $D000,y
        inx
        cpx #SPL_NREGS
        bne -
        lda #0
        sta spl_on
spl_off_done:
        rts

; VIC registers splash_show changes ($D0xx), restored in this order.
spl_regs:
        .byte <VIC3_CTRL, <VIC4_CTRL, <VIC4_LINESTPLSB, <VIC4_LINESTPMSB
        .byte <VIC4_CHRCOUNT, <VIC4_DISPROWS, <VIC4_SCRNPTRLSB, <VIC4_SCRNPTRMSB
        .byte <VIC4_SCRBPTRBNK, <VIC4_SCRNPTRMB, <VIC4_COLPTRLSB, <VIC4_COLPTRMSB
SPL_I_D020 = * - spl_regs
        .byte <BORDERCOL
SPL_I_D021 = * - spl_regs
        .byte <BACKCOL
SPL_I_D011 = * - spl_regs
        .byte $11
        .byte <VIC4_HOTREGS
SPL_NREGS = * - spl_regs

spl_save:   .fill SPL_NREGS
spl_pal:    .fill 48
spl_on:     .byte 0
spl_tries:  .byte 0
spl_d070:   .byte 0
spl_tmp:    .byte 0
spl_code:   .word 0
spl_count:  .word 0

splash_name:
        .text "splash"
splash_name_end:
