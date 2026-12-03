        .cpu "45gs02"
; KERNAL slot ($E000-$FFFF = ROM image offset $E000). TEST ONLY.
v_flag = $0340
v_bank = $0341
v_nlen = $0342
v_nptr = $0343     ; 2 bytes
v_sa   = $0345
v_dst  = $0346     ; 2 bytes
v_tmp  = $0348
job    = $0353   ; $0350: sta $d707 / job(14 bytes) / rts  (copied to RAM at reset)
        * = $E000
reset:  sei
        cld
        ldx #$ff
        txs
        lda #$47
        sta $d02f
        lda #$53
        sta $d02f
        lda #$7f
        sta $dc0d
        sta $dd0d
        lda $dc0d
        lda $dd0d
        lda #0
        sta $d01a
        lda #$ff
        sta $d019
        lda #0
        tab
        ldx #0
_cp:    lda dmaroutine,x
        sta $0350,x
        inx
        cpx #18
        bne _cp
        ; copy the loader file (ROM bank 2 offset 0) to $2001
        lda #<table
        sta $d0
        lda #>table
        sta $d1
        ; first entry is "loader": use generic lookup
        lda #6
        sta v_nlen
        lda #<n_loader
        sta v_nptr
        lda #>n_loader
        sta v_nptr+1
        lda #1
        sta v_sa
        lda #0
        sta v_bank
        lda #$40
        jsr k_load
        ; Bank the C64 BASIC ROM out of $A000-$BFFF ($01 = %00110110: LORAM=0,
        ; KERNAL stub + I/O stay in). The game DMAs its overlays into the shared
        ; $A000 window; with the BASIC ROM still mapped the CPU would run ROM
        ; bytes there instead (real BASIC65 boots with that window as RAM).
        lda #$36
        sta $01
        jmp $2012
n_loader: .text "loader"

k_setbnk:  sta v_bank
        rts
k_setlfs:  sty v_sa
        rts

; ---- One in-memory "disk file" for save/load tests (TEST ONLY) -------------
; Every name maps to the same file, kept in Attic at FILE_PHYS. OPEN with
; secondary 15 (DOS command, e.g. scratch) deletes it; secondary 1 creates /
; truncates it for CHROUT; anything else opens it for CHRIN. Status byte $90
; reads $42 (EOF + not found) past the end or when no file exists.
FILE_PHYS = $8760000
f_len  = $0370     ; 3 bytes
f_pos  = $0373     ; 3 bytes
f_mode = $0376     ; 0 = read, 1 = write
f_ex   = $0377     ; 1 = file exists
f_save = $0378     ; 4 bytes: saved $d0-$d3
k_open:
        lda #0
        sta $90
        sta f_pos
        sta f_pos+1
        sta f_pos+2
        lda v_sa
        cmp #15
        bne +
        lda #0
        sta f_ex
        clc
        rts
+       cmp #1
        bne +
        lda #1
        sta f_mode
        sta f_ex
        lda #0
        sta f_len
        sta f_len+1
        sta f_len+2
        clc
        rts
+       lda #0
        sta f_mode
        clc
        rts
k_ok:   lda #0
        sta $90
        clc
        rts
k_ptr:  ; $d0-$d3 = FILE_PHYS + f_pos (caller saved $d0-$d3)
        lda f_pos
        sta $d0
        lda f_pos+1
        sta $d1
        lda f_pos+2
        clc
        adc #`FILE_PHYS
        sta $d2
        lda #FILE_PHYS >> 24
        sta $d3
        rts
k_save: ldx #3
-       lda $d0,x
        sta f_save,x
        dex
        bpl -
        rts
k_rest: ldx #3
-       lda f_save,x
        sta $d0,x
        dex
        bpl -
        rts
k_inc:  inc f_pos
        bne +
        inc f_pos+1
        bne +
        inc f_pos+2
+       rts
k_chrout:
        pha
        lda f_mode
        bne +
        pla
        clc
        rts
+       phx
        phz
        jsr k_save
        jsr k_ptr
        tsx
        lda $0103,x             ; the byte (pushed first)
        ldz #0
        sta [$d0],z
        jsr k_rest
        jsr k_inc
        lda f_pos
        sta f_len
        lda f_pos+1
        sta f_len+1
        lda f_pos+2
        sta f_len+2
        plz
        plx
        pla
        clc
        rts
k_chrin:
        phx
        phz
        lda f_ex
        beq _kc_eof
        lda f_pos               ; pos < len ?
        cmp f_len
        lda f_pos+1
        sbc f_len+1
        lda f_pos+2
        sbc f_len+2
        bcs _kc_eof
        jsr k_save
        jsr k_ptr
        ldz #0
        lda [$d0],z
        pha
        jsr k_rest
        jsr k_inc
        lda #0
        sta $90
        pla
        plz
        plx
        clc
        rts
_kc_eof:
        lda #$42
        sta $90
        lda #0
        plz
        plx
        clc
        rts
k_setnam:  sta v_nlen
        stx v_nptr
        sty v_nptr+1
        rts
k_load:
        sta v_flag
        stx v_dst
        sty v_dst+1
        lda #<table
        sta $d0
        lda #>table
        sta $d1
        lda v_nptr
        sta $d2
        lda v_nptr+1
        sta $d3
_find:  ldy #0
        lda ($d0),y
        beq _fail
        cmp v_nlen
        bne _next
        lda $d0
        clc
        adc #1
        sta $d4
        lda $d1
        adc #0
        sta $d5
        ldy #0
_cmp:   lda ($d4),y
        cmp ($d2),y
        bne _next
        iny
        cpy v_nlen
        bne _cmp
        bra _found
_next:  ldy #0
        lda ($d0),y
        clc
        adc #8
        adc $d0
        sta $d0
        bcc _find
        inc $d1
        bra _find
_fail:  sec
        rts
_found: ldy #0
        lda ($d0),y
        tay
        iny
        lda ($d0),y
        sta job+7               ; src bank
        iny
        lda ($d0),y
        sta job+5               ; src lo
        iny
        lda ($d0),y
        sta job+6               ; src hi
        iny
        lda ($d0),y
        sta job+3               ; len lo
        iny
        lda ($d0),y
        sta job+4               ; len hi
        iny
        lda ($d0),y
        sta v_tmp
        iny
        lda ($d0),y
        sta v_tmp+1
        lda v_sa
        cmp #1
        bne _explicit
        clc
        lda job+5
        adc #2
        sta job+5
        bcc +
        inc job+6
+       sec
        lda job+3
        sbc #2
        sta job+3
        bcs +
        dec job+4
+       lda v_tmp
        sta job+8
        lda v_tmp+1
        sta job+9
        lda #0
        sta job+10
        bra _go
_explicit:
        lda v_dst
        sta job+8
        lda v_dst+1
        sta job+9
        lda v_bank
        sta job+10
_go:    lda #$0b
        sta job
        lda #$00
        sta job+1
        sta job+2               ; copy
        sta job+11
        sta job+12
        sta job+13
        jsr $0350
        clc
        rts
dmaroutine:
        sta $d707
        .fill 14, 0
        rts
table:
;TABLE;
irq:    pha
        lda $dc0d
        lda #$ff
        sta $d019
        pla
        rti
nmi:    rti
        * = $fff9
        .byte 0
        .word nmi, reset, irq
        * = $ff6b
        jmp k_setbnk
        * = $ffba
        jmp k_setlfs
        * = $ffbd
        jmp k_setnam
        * = $ffc0
        jmp k_open
        jmp k_ok                ; CLOSE
        jmp k_ok                ; CHKIN
        jmp k_ok                ; CHKOUT
        jmp k_ok                ; CLRCHN
        jmp k_chrin
        jmp k_chrout
        * = $ffd5
        jmp k_load
