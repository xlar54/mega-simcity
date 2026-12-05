;=======================================================================================
; World generation.
;
; Builds the initial 240x200-cell map at city_init time:
;
;   1. Water. Coarse (60x50) random noise is smoothed with a 3x3 majority-rule
;      cellular automaton, blown up 4x, and smoothed again at cell resolution.
;      That rounds the blocky noise into lakes and bays of mixed sizes.
;   2. Rivers. One or two meandering 3-cell-wide channels are carved from edge
;      to edge (the second runs across the first), over the lakes.
;   3. Forest. The water mask is dilated a few cells to get a "near water" mask;
;      coarse noise is seeded denser near water than away from it, smoothed
;      with the same majority-rule automaton, blown up 4x and smoothed again, so
;      groves cluster along shores and rivers.
;   4. The starting viewport is cleared of water and trees.
;   5. The binary water / tree masks are written into the Attic map as
;      TILE_WATER / TREE_CELL_FIRST / TILE_GROUND, then the existing autotile
;      passes (water_shore.asm / trees.asm) rewrite shorelines and tree masks.
;
; The masks live in four 202x256-byte scratch buffers (one pad row/column
; around the 240x200 area, stride 256) in Attic MB $82 banks 1-4, just past the
; world map's own bank. Nothing else uses those banks, and they are free again
; as soon as generation finishes. The automaton reads a buffer through
; [WG_SRC],z and writes another through [WG_DST],z; the pad of zeros means map
; edges behave like "no water / no trees" without any bounds checks.
;
; Randomness: a 32-bit Galois LFSR (poly $80200003, period 2^32-1), 8 steps per
; byte. The seed is mixed at boot from the MEGA65 RTC, both CIAs' time-of-day
; clocks and running timers, and the raster, so every boot builds a new map.
; Set WORLDGEN_FIXED_SEED = 1 to build with the constant WORLDGEN_DEV_SEED
; instead, for reproducible test maps.
;
; Tunables are constants so density can be balanced without touching code.
;=======================================================================================

WORLDGEN_FIXED_SEED = 0             ; 1 = always use WORLDGEN_DEV_SEED (repro builds)
WORLDGEN_DEV_SEED   = $5EEDACE1     ; 32-bit, must be nonzero

WG_WATER_P      = 106               ; /256 chance a coarse (4x4-cell) block starts as water
WG_COARSE_ITERS = 2                 ; majority-rule passes at coarse resolution
WG_FINE_ITERS   = 3                 ; majority-rule passes after the 4x blow-up
WG_TREE_FAR_P   = 85                ; /256 chance a coarse block far from water starts as forest
WG_TREE_NEAR_P  = 150               ; ... and near water (denser groves along shores)
WG_NEAR_DILATE  = 6                 ; "near water" = within this many cells of water
WG_RIVER_TURN   = 48                ; /256 chance per river step to pick a new drift direction
WG_MAJORITY     = 5                 ; 3x3 neighbors (of 9) needed for a cell to be set

WG_COARSE_COLS  = CELL_COLS / 4     ; 60
WG_COARSE_ROWS  = CELL_ROWS / 4     ; 50

; Scratch buffers (CPU 32-bit address = [lo, hi, bank, $08]).
WG_BUF_MB       = $08
WG_BUF_A        = $21               ; $08210000
WG_BUF_B        = $22               ; $08220000
WG_BUF_C        = $23               ; $08230000
WG_BUF_D        = $24               ; $08240000
WG_BUF_SIZE     = 202 * 256         ; (rows + 2 pad) * stride

; Zero-page pointers. Interrupts are masked for the whole run, so the
; KERNAL's use of the $F0+ block cannot interfere. WG_DST shares POWER_STACK_PTR
; (idle until the first power recompute); WG_SRC shares PTR.
WG_SRC          = PTR
WG_DST          = POWER_STACK_PTR

;---------------------------------------------------------------------------------------
; Public entry. Assumes city_fill_ground has already filled every cell with
; TILE_GROUND.
;---------------------------------------------------------------------------------------
world_gen_run:
        php
        sei
        jsr world_gen_seed

        ; Clear all four buffers (pads must be zero).
        lda #WG_BUF_A
        jsr wg_fill_zero
        lda #WG_BUF_B
        jsr wg_fill_zero
        lda #WG_BUF_C
        jsr wg_fill_zero
        lda #WG_BUF_D
        jsr wg_fill_zero

        ; ---- Water: coarse noise (C) -> majority (C->B->C) -> 4x up (C->A)
        ;      -> fine majority (A->B->A->B). Water mask ends in B.
        lda #WG_BUF_C
        ldx #WG_WATER_P
        jsr wg_seed_coarse_flat
        lda #WG_COARSE_COLS
        sta wg_ca_cols
        lda #WG_COARSE_ROWS
        sta wg_ca_rows
        lda #WG_MAJORITY
        sta wg_ca_thr
        lda #WG_BUF_C
        ldx #WG_BUF_B
        jsr wg_ca
        lda #WG_BUF_B
        ldx #WG_BUF_C
        jsr wg_ca
        lda #WG_BUF_C
        ldx #WG_BUF_A
        jsr wg_up4
        lda #CELL_COLS
        sta wg_ca_cols
        lda #CELL_ROWS
        sta wg_ca_rows
        lda #WG_BUF_A
        ldx #WG_BUF_B
        jsr wg_ca
        lda #WG_BUF_B
        ldx #WG_BUF_A
        jsr wg_ca
        lda #WG_BUF_A
        ldx #WG_BUF_B
        jsr wg_ca

        ; ---- Rivers over the lakes, then keep the start area dry.
        jsr wg_rivers
        lda #WG_BUF_B
        ldx #10                 ; rows 10..45
        ldy #46
        stx wg_cr_r0
        sty wg_cr_r1
        ldx #10                 ; cols 10..57
        ldy #58
        stx wg_cr_c0
        sty wg_cr_c1
        jsr wg_clear_rect

        ; ---- Near-water mask: dilate the water mask 6 times (B->A->C->A->C->A->C),
        ;      leaving it in C.
        lda #1
        sta wg_ca_thr
        lda #WG_BUF_B
        ldx #WG_BUF_A
        jsr wg_ca
        lda #WG_BUF_A
        ldx #WG_BUF_C
        jsr wg_ca
        lda #WG_BUF_C
        ldx #WG_BUF_A
        jsr wg_ca
        lda #WG_BUF_A
        ldx #WG_BUF_C
        jsr wg_ca
        lda #WG_BUF_C
        ldx #WG_BUF_A
        jsr wg_ca
        lda #WG_BUF_A
        ldx #WG_BUF_C
        jsr wg_ca

        ; ---- Forest: coarse noise (D, denser where C says near water)
        ;      -> majority (D->A->D) -> 4x up (D->A) -> fine majority (A->D->A).
        ;      A and D are dirty from the water pass, so wipe them first.
        lda #WG_BUF_A
        jsr wg_fill_zero
        lda #WG_BUF_D
        jsr wg_fill_zero
        jsr wg_seed_coarse_trees
        lda #WG_COARSE_COLS
        sta wg_ca_cols
        lda #WG_COARSE_ROWS
        sta wg_ca_rows
        lda #WG_MAJORITY
        sta wg_ca_thr
        lda #WG_BUF_D
        ldx #WG_BUF_A
        jsr wg_ca
        lda #WG_BUF_A
        ldx #WG_BUF_D
        jsr wg_ca
        lda #WG_BUF_D
        ldx #WG_BUF_A
        jsr wg_up4
        lda #CELL_COLS
        sta wg_ca_cols
        lda #CELL_ROWS
        sta wg_ca_rows
        lda #WG_BUF_A
        ldx #WG_BUF_D
        jsr wg_ca
        lda #WG_BUF_D
        ldx #WG_BUF_A
        jsr wg_ca               ; tree mask in A
        ; Fray the forest edges (A->D->A): the majority rule leaves long straight
        ; borders; re-rolling every border cell makes notches, lumps, inlets and
        ; stray trees, so treelines come out in all kinds of shapes.
        lda #WG_BUF_A
        ldx #WG_BUF_D
        jsr wg_fray
        lda #WG_BUF_D
        ldx #WG_BUF_A
        jsr wg_fray

        lda #WG_BUF_A           ; no trees in the starting viewport
        ldx #14                 ; rows 14..41
        ldy #42
        stx wg_cr_r0
        sty wg_cr_r1
        ldx #14                 ; cols 14..53
        ldy #54
        stx wg_cr_c0
        sty wg_cr_c1
        jsr wg_clear_rect

        ; ---- Masks -> map (water mask B, tree mask A), then autotile.
        jsr wg_write_map
        jsr world_gen_autotile_water    ; shoreline tiles for lakes and rivers
        jsr world_gen_autotile_trees
        plp
        rts

;---------------------------------------------------------------------------------------
; Seed. WORLDGEN_FIXED_SEED=1 -> constant. Otherwise start from a constant and fold in
; every clock-ish byte we can reach, stirring the LFSR after each one:
;   $D710-$D715 MEGA65 RTC (BCD sec/min/hr/day/month/year)
;   $DC08-$DC0B / $DD08-$DD0B CIA time-of-day clocks
;   $DC04-$DC07 / $DD04-$DD07 CIA timers (free-running, vary with load timing)
;   $D012       raster line
; A zero state would lock the LFSR, so fall back to the dev seed in that case.
;---------------------------------------------------------------------------------------
world_gen_seed:
        lda #<WORLDGEN_DEV_SEED
        sta worldgen_rng
        lda #>WORLDGEN_DEV_SEED
        sta worldgen_rng+1
        lda #`WORLDGEN_DEV_SEED
        sta worldgen_rng+2
        lda #WORLDGEN_DEV_SEED >> 24
        sta worldgen_rng+3
.if WORLDGEN_FIXED_SEED == 0
        ldx #0
_wgs_loop:
        lda wg_seed_srcs_lo,x
        sta _wgs_read+1
        lda wg_seed_srcs_hi,x
        sta _wgs_read+2
_wgs_read:
        lda $D710               ; operand patched with each source address
        eor worldgen_rng
        sta worldgen_rng
        jsr worldgen_next       ; stir (rotates the state 8 bits)
        inx
        cpx #WG_SEED_SRC_COUNT
        bne _wgs_loop
        lda worldgen_rng        ; all-zero state would lock the LFSR
        ora worldgen_rng+1
        ora worldgen_rng+2
        ora worldgen_rng+3
        bne _wgs_ok
        lda #<WORLDGEN_DEV_SEED
        sta worldgen_rng
_wgs_ok:
.fi
        rts

WG_SEED_SRC_COUNT = 21
wg_seed_srcs_lo:
        .byte <$D710, <$D711, <$D712, <$D713, <$D714, <$D715
        .byte <$DC0B, <$DC0A, <$DC09, <$DC08, <$DC04, <$DC06
        .byte <$DD0B, <$DD0A, <$DD09, <$DD08, <$DD04, <$DD06
        .byte <$D012, <$DC05, <$DD05
wg_seed_srcs_hi:
        .byte >$D710, >$D711, >$D712, >$D713, >$D714, >$D715
        .byte >$DC0B, >$DC0A, >$DC09, >$DC08, >$DC04, >$DC06
        .byte >$DD0B, >$DD0A, >$DD09, >$DD08, >$DD04, >$DD06
        .byte >$D012, >$DC05, >$DD05

;---------------------------------------------------------------------------------------
; 32-bit Galois LFSR, 8 steps per call. Returns a pseudo-random byte in A; X, Y, Z are
; preserved.
;---------------------------------------------------------------------------------------
worldgen_next:
        phx
        ldx #8
_wgn_step:
        lsr worldgen_rng+3
        ror worldgen_rng+2
        ror worldgen_rng+1
        ror worldgen_rng        ; carry out = output bit
        bcc _wgn_skip
        lda worldgen_rng+3      ; poly $80200003
        eor #$80
        sta worldgen_rng+3
        lda worldgen_rng+2
        eor #$20
        sta worldgen_rng+2
        lda worldgen_rng
        eor #$03
        sta worldgen_rng
_wgn_skip:
        dex
        bne _wgn_step
        plx
        lda worldgen_rng+1
        eor worldgen_rng+3
        rts

;---------------------------------------------------------------------------------------
; A = bank byte of a scratch buffer. Point WG_SRC / WG_DST at (lo=Y, hi=X) of it.
;---------------------------------------------------------------------------------------
wg_set_src:
        sta WG_SRC+2
        sty WG_SRC
        stx WG_SRC+1
        lda #WG_BUF_MB
        sta WG_SRC+3
        rts

wg_set_dst:
        sta WG_DST+2
        sty WG_DST
        stx WG_DST+1
        lda #WG_BUF_MB
        sta WG_DST+3
        rts

;---------------------------------------------------------------------------------------
; Zero one scratch buffer with a DMA fill. A = bank byte ($21-$24). The DMA addresses
; Attic MB $82, bank = low nibble of the CPU bank byte.
;---------------------------------------------------------------------------------------
wg_fill_zero:
        and #$0F
        sta _wgfz_bank
        lda #$00
        sta $D707
        .byte $80, $00              ; src MB (unused by fill)
        .byte $81, ATTIC_MAP_MB     ; dst MB = $82
        .byte $00                   ; end of option list
        .byte $03                   ; FILL
        .word WG_BUF_SIZE
        .byte $00, $00              ; fill byte (src addr lo) = 0
        .byte $00                   ; src bank
        .word $0000                 ; dst addr
_wgfz_bank:
        .byte $01                   ; dst bank (patched)
        .byte $00                   ; command high byte
        .word $0000                 ; modulo
        rts

;---------------------------------------------------------------------------------------
; One 3x3 cellular-automaton pass. A = source bank, X = destination bank;
; wg_ca_cols / wg_ca_rows give the area; wg_ca_thr is the neighbor count (0-9, the
; cell itself counts) at which the destination becomes 1. Majority rule is thr 5; thr 1
; dilates the mask by one cell.
;
; Buffer cell (x,y) lives at (lo = x+1, hi = y+1). The source pointer starts at the pad
; (lo 0, hi y), so Z = x..x+2 walks the three columns of the row above, and the row
; pointer steps hi for the other two rows. The destination is written at Z = x with lo 1.
;---------------------------------------------------------------------------------------
wg_ca:
        sta wg_srcbank
        stx wg_dstbank
        lda #0
        sta wg_y
_ca_row:
        lda wg_srcbank
        ldy #0
        ldx wg_y
        jsr wg_set_src
        lda wg_y
        clc
        adc #1
        tax
        lda wg_dstbank
        ldy #1
        jsr wg_set_dst
        ldz #0
_ca_col:
        lda [WG_SRC],z          ; row above: x-1, x, x+1
        inz
        clc
        adc [WG_SRC],z
        inz
        adc [WG_SRC],z
        inc WG_SRC+1            ; this row (walk back x+1, x, x-1)
        adc [WG_SRC],z
        dez
        adc [WG_SRC],z
        dez
        adc [WG_SRC],z
        inc WG_SRC+1            ; row below
        adc [WG_SRC],z
        inz
        adc [WG_SRC],z
        inz
        adc [WG_SRC],z
        dec WG_SRC+1
        dec WG_SRC+1
        dez                     ; Z = x again
        dez
        cmp wg_ca_thr
        lda #0
        bcc _ca_store
        lda #1
_ca_store:
        sta [WG_DST],z
        inz
        cpz wg_ca_cols
        bne _ca_col
        inc wg_y
        lda wg_y
        cmp wg_ca_rows
        bne _ca_row
        rts

;---------------------------------------------------------------------------------------
; Fray a full-size (CELL_COLS x CELL_ROWS) mask. A = source bank, X = destination
; bank. Cells whose 3x3 block is all set or all clear are copied; every other
; (border) cell is set with probability (count of set cells in its 3x3) * 28 / 256,
; so a border cell deep in a forest usually stays and one poking into the open
; usually goes, with the odd lump, notch or lone tree either way.
;---------------------------------------------------------------------------------------
wg_fray:
        sta wg_srcbank
        stx wg_dstbank
        lda #0
        sta wg_y
_fr_row:
        lda wg_srcbank
        ldy #0
        ldx wg_y
        jsr wg_set_src
        lda wg_y
        clc
        adc #1
        tax
        lda wg_dstbank
        ldy #1
        jsr wg_set_dst
        ldz #0
_fr_col:
        lda [WG_SRC],z          ; 3x3 sum, as wg_ca
        inz
        clc
        adc [WG_SRC],z
        inz
        adc [WG_SRC],z
        inc WG_SRC+1
        adc [WG_SRC],z
        dez
        adc [WG_SRC],z
        dez
        adc [WG_SRC],z
        inc WG_SRC+1
        adc [WG_SRC],z
        inz
        adc [WG_SRC],z
        inz
        adc [WG_SRC],z
        dec WG_SRC+1
        dec WG_SRC+1
        dez
        dez
        cmp #9
        beq _fr_set             ; solid inside
        tax
        beq _fr_store           ; open ground (A = 0)
        lda wg_fray_p - 1,x     ; border: chance by neighbour count 1..8
        sta wg_sub
        jsr worldgen_next
        cmp wg_sub
        lda #0
        bcs _fr_store
_fr_set:
        lda #1
_fr_store:
        sta [WG_DST],z
        inz
        cpz #CELL_COLS
        bne _fr_col
        inc wg_y
        lda wg_y
        cmp #CELL_ROWS
        bne _fr_row
        rts
wg_fray_p:      .byte 28, 56, 84, 112, 140, 168, 196, 224

;---------------------------------------------------------------------------------------
; Blow a 60x50 mask up 4x into a 240x200 mask. A = source bank, X = destination bank.
;---------------------------------------------------------------------------------------
wg_up4:
        sta wg_srcbank
        stx wg_dstbank
        lda #0
        sta wg_y
_u4_row:
        lda wg_y
        clc
        adc #1
        tax
        lda wg_srcbank
        ldy #1
        jsr wg_set_src
        lda #0
        sta wg_sub
_u4_sub:
        lda wg_y                ; destination row = 4*y + sub
        asl
        asl
        clc
        adc wg_sub
        clc
        adc #1
        tax
        lda wg_dstbank
        ldy #1
        jsr wg_set_dst
        lda #0
        sta wg_x
_u4_col:
        ldz wg_x
        lda [WG_SRC],z
        sta wg_v
        lda wg_x
        asl
        asl
        taz
        lda wg_v
        sta [WG_DST],z
        inz
        sta [WG_DST],z
        inz
        sta [WG_DST],z
        inz
        sta [WG_DST],z
        inc wg_x
        lda wg_x
        cmp #WG_COARSE_COLS
        bne _u4_col
        inc wg_sub
        lda wg_sub
        cmp #4
        bne _u4_sub
        inc wg_y
        lda wg_y
        cmp #WG_COARSE_ROWS
        bne _u4_row
        rts

;---------------------------------------------------------------------------------------
; Coarse random mask with a flat probability. A = destination bank, X = probability /256.
;---------------------------------------------------------------------------------------
wg_seed_coarse_flat:
        stx wg_prob
        sta wg_dstbank
        lda #0
        sta wg_y
_scf_row:
        lda wg_y
        clc
        adc #1
        tax
        lda wg_dstbank
        ldy #1
        jsr wg_set_dst
        lda #0
        sta wg_x
_scf_col:
        jsr worldgen_next
        cmp wg_prob
        lda #0
        bcs _scf_store
        lda #1
_scf_store:
        ldz wg_x
        sta [WG_DST],z
        inc wg_x
        lda wg_x
        cmp #WG_COARSE_COLS
        bne _scf_col
        inc wg_y
        lda wg_y
        cmp #WG_COARSE_ROWS
        bne _scf_row
        rts

;---------------------------------------------------------------------------------------
; Coarse forest seed into buffer D: probability WG_TREE_NEAR_P where the near-water mask
; (buffer C) is set at the block's center cell, WG_TREE_FAR_P elsewhere.
;---------------------------------------------------------------------------------------
wg_seed_coarse_trees:
        lda #0
        sta wg_y
_sct_row:
        lda wg_y                ; near mask row = 4*y + 1 -> hi = 4*y + 2
        asl
        asl
        clc
        adc #2
        tax
        lda #WG_BUF_C
        ldy #1
        jsr wg_set_src
        lda wg_y
        clc
        adc #1
        tax
        lda #WG_BUF_D
        ldy #1
        jsr wg_set_dst
        lda #0
        sta wg_x
_sct_col:
        lda wg_x                ; near mask col = 4*x + 1
        asl
        asl
        clc
        adc #1
        taz
        lda [WG_SRC],z
        beq _sct_far
        lda #WG_TREE_NEAR_P
        bra _sct_roll
_sct_far:
        lda #WG_TREE_FAR_P
_sct_roll:
        sta wg_prob
        jsr worldgen_next
        cmp wg_prob
        lda #0
        bcs _sct_store
        lda #1
_sct_store:
        ldz wg_x
        sta [WG_DST],z
        inc wg_x
        lda wg_x
        cmp #WG_COARSE_COLS
        bne _sct_col
        inc wg_y
        lda wg_y
        cmp #WG_COARSE_ROWS
        bne _sct_row
        rts

;---------------------------------------------------------------------------------------
; Rivers into the water mask (buffer B): 1 + (random bit) of them. River 0 runs top to
; bottom, river 1 left to right. Each step the river may pick a new drift (-1, 0 or +1),
; and half the time moves one cell that way, so it wanders without doubling back. 3 cells
; wide; autotile turns the banks into shoreline.
;---------------------------------------------------------------------------------------
wg_rivers:
        jsr worldgen_next
        and #1
        clc
        adc #1
        sta wg_count
        lda #0
        sta wg_ridx
_rv_next:
        jsr worldgen_next
        and #$7F
        clc
        adc #60                 ; start position 60..187
        sta wg_pos
        lda #0
        sta wg_dir
        sta wg_t
        lda wg_ridx
        bne _rv_horiz
        lda #CELL_ROWS          ; vertical: runs CELL_ROWS steps, position is x
        sta wg_tmax
        lda #CELL_COLS - 9
        sta wg_pmax
        bra _rv_step
_rv_horiz:
        lda #CELL_COLS          ; horizontal: runs CELL_COLS steps, position is y
        sta wg_tmax
        lda #CELL_ROWS - 9
        sta wg_pmax
_rv_step:
        jsr worldgen_next
        cmp #WG_RIVER_TURN
        bcs _rv_keep
        jsr worldgen_next
        and #3
        tax
        lda wg_dir_tab,x
        sta wg_dir
_rv_keep:
        jsr worldgen_next
        and #1
        beq _rv_draw
        lda wg_pos
        clc
        adc wg_dir
        cmp #8
        bcs _rv_lo_ok
        lda #8
_rv_lo_ok:
        cmp wg_pmax
        bcc _rv_hi_ok
        lda wg_pmax
_rv_hi_ok:
        sta wg_pos
_rv_draw:
        lda wg_ridx
        bne _rv_draw_h
        ; vertical: row t, columns pos-1..pos+1  -> lo 0, Z = pos..pos+2
        lda wg_t
        clc
        adc #1
        tax
        lda #WG_BUF_B
        ldy #0
        jsr wg_set_dst
        ldz wg_pos
        lda #1
        sta [WG_DST],z
        inz
        sta [WG_DST],z
        inz
        sta [WG_DST],z
        bra _rv_advance
_rv_draw_h:
        ; horizontal: column t, rows pos-1..pos+1 -> hi pos..pos+2, Z = t+1
        ldx wg_pos
        lda #WG_BUF_B
        ldy #0
        jsr wg_set_dst
        lda wg_t
        clc
        adc #1
        taz
        lda #1
        sta [WG_DST],z
        inc WG_DST+1
        sta [WG_DST],z
        inc WG_DST+1
        sta [WG_DST],z
_rv_advance:
        inc wg_t
        lda wg_t
        cmp wg_tmax
        bne _rv_step
        inc wg_ridx
        lda wg_ridx
        cmp wg_count
        bne _rv_next
        rts

wg_dir_tab:
        .byte $FF, 0, 1, 0

;---------------------------------------------------------------------------------------
; Clear a rectangle (rows wg_cr_r0..r1-1, cols wg_cr_c0..c1-1) of buffer A.
;---------------------------------------------------------------------------------------
wg_clear_rect:
        sta wg_dstbank
        lda wg_cr_r0
        sta wg_y
_cr_row:
        lda wg_y
        clc
        adc #1
        tax
        lda wg_dstbank
        ldy #1
        jsr wg_set_dst
        ldz wg_cr_c0
        lda #0
_cr_col:
        sta [WG_DST],z
        inz
        cpz wg_cr_c1
        bne _cr_col
        inc wg_y
        lda wg_y
        cmp wg_cr_r1
        bne _cr_row
        rts

;---------------------------------------------------------------------------------------
; Write the masks into the Attic map: water (buffer B) -> TILE_WATER, else tree
; (buffer A) -> TREE_CELL_FIRST, else TILE_GROUND. Water wins where both are set.
;---------------------------------------------------------------------------------------
wg_write_map:
        lda #0
        sta wg_y
        sta wg_rowoff
        sta wg_rowoff+1
_wm_row:
        lda wg_rowoff
        sta MAP_PTR
        lda wg_rowoff+1
        sta MAP_PTR+1
        lda #`ATTIC_MAP_PHYS
        sta MAP_PTR+2
        lda #ATTIC_MAP_PHYS >> 24
        sta MAP_PTR+3
        lda wg_y
        clc
        adc #1
        tax
        lda #WG_BUF_B
        ldy #1
        jsr wg_set_src          ; water mask
        lda #WG_BUF_A
        ldy #1
        jsr wg_set_dst          ; tree mask
        ldz #0
_wm_col:
        lda [WG_SRC],z
        beq _wm_notwater
        lda #TILE_WATER
        bra _wm_store
_wm_notwater:
        lda [WG_DST],z
        beq _wm_ground
        lda #TREE_CELL_FIRST
        bra _wm_store
_wm_ground:
        lda #TILE_GROUND
_wm_store:
        sta [MAP_PTR],z
        inz
        cpz #CELL_COLS
        bne _wm_col
        lda wg_rowoff           ; next map row
        clc
        adc #CELL_COLS
        sta wg_rowoff
        bcc +
        inc wg_rowoff+1
+       inc wg_y
        lda wg_y
        cmp #CELL_ROWS
        bne _wm_row
        rts

;---------------------------------------------------------------------------------------
; Autotile pass: walk every cell, delegating to water_compute_at
; (water_shore.asm) which skips non-water cells and rewrites edge water with
; the appropriate shoreline value (or keeps it as plain TILE_WATER for
; interior). One pass is enough since the mask is purely local.
;---------------------------------------------------------------------------------------
world_gen_autotile_water:
        lda #0
        sta wg_at_cy
_wgaw_row:
        lda #0
        sta wg_at_cx
_wgaw_col:
        ldx wg_at_cx
        ldy wg_at_cy
        jsr water_compute_at
        inc wg_at_cx
        lda wg_at_cx
        cmp #CELL_COLS
        bne _wgaw_col
        inc wg_at_cy
        lda wg_at_cy
        cmp #CELL_ROWS
        bne _wgaw_row
        rts

;---------------------------------------------------------------------------------------
; Autotile pass: walk every cell, delegating to tree_compute_at (trees.asm)
; which skips non-tree cells and rewrites trees with their 4-neighbor mask.
; One pass over the map is enough since the mask is purely a function of the
; current neighbor state.
;---------------------------------------------------------------------------------------
world_gen_autotile_trees:
        lda #0
        sta wg_at_cy
_wgat_row:
        lda #0
        sta wg_at_cx
_wgat_col:
        ldx wg_at_cx
        ldy wg_at_cy
        jsr tree_compute_at
        inc wg_at_cx
        lda wg_at_cx
        cmp #CELL_COLS
        bne _wgat_col
        inc wg_at_cy
        lda wg_at_cy
        cmp #CELL_ROWS
        bne _wgat_row
        rts


;---------------------------------------------------------------------------------------
; State
;---------------------------------------------------------------------------------------
; worldgen_rng (the LFSR state) is resident in city.asm: ovr-sim / ovr-sim2 seed from it.

wg_ca_cols:             .byte 0     ; automaton area
wg_ca_rows:             .byte 0
wg_ca_thr:              .byte 0     ; neighbor count at which a cell becomes 1
wg_srcbank:             .byte 0
wg_dstbank:             .byte 0
wg_x:                   .byte 0
wg_y:                   .byte 0
wg_sub:                 .byte 0
wg_v:                   .byte 0
wg_prob:                .byte 0
wg_rowoff:              .word 0     ; map row offset (y * CELL_COLS)

wg_count:               .byte 0     ; rivers to carve
wg_ridx:                .byte 0     ; river being carved (0 = vertical, 1 = horizontal)
wg_pos:                 .byte 0     ; river cross-axis position
wg_dir:                 .byte 0     ; river drift (-1, 0, +1)
wg_t:                   .byte 0     ; river step along its axis
wg_tmax:                .byte 0
wg_pmax:                .byte 0

wg_cr_r0:               .byte 0     ; wg_clear_rect bounds
wg_cr_r1:               .byte 0
wg_cr_c0:               .byte 0
wg_cr_c1:               .byte 0

wg_at_cx:               .byte 0     ; autotile pass position
wg_at_cy:               .byte 0
