;=======================================================================================
; "thin" text encoding for the 640-mode hi-res font (text_put, fcm_core.asm).
;
; Each character becomes $80 | its ROM screen code in the mixed-case set, so a
; string can be passed to text_put (and to overlay_open as a popup title) next
; to the older UI_TEXT_* id strings: text_put treats bytes >= $80 as glyphs.
;
; Usage:   .include "../shared/thin_enc.asm"   (once per source file)
;          .enc "thin"
;          str: .text "Annual Budget"
;          .enc "none"
;=======================================================================================
        .enc "thin"
        .cdef " ?", $A0             ; space, punctuation, digits: screen codes 32..63
        .cdef "@@", $80
        .cdef "AZ", $C1             ; upper case: 65..90
        .cdef "az", $81             ; lower case: 1..26
        .cdef "[[", $9B
        .cdef "]]", $9D
        .enc "none"
