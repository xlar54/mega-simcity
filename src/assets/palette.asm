;=======================================================================================
; Palette asset.
;
; Emits a PRG file whose body is 768 bytes laid out as three 256-byte planes:
;   bytes 0..255   = R values (one per palette index 0..255)
;   bytes 256..511 = G values
;   bytes 512..767 = B values
;
; Each byte is in MEGA65 nibble-swapped format (display value $37 stored as
; $73), so the body is a verbatim drop-in for VIC-IV palette registers
; $D100/$D200/$D300. The 2-byte PRG header lets the boot loader and the
; tile editor (src/tile-edit.asm) load+save with the same A=$40 (explicit
; address) convention and skip the header at staging+2.
;
; Indices 0..36 use the colours the game has always used. Indices 37..48 are
; bevel highlight/shade colours added for the 3D tool-rail icons. Indices 49..255
; are zero-filled -- room for the tile/palette editor to populate without
; changing the file format. Exception: 240..247 are the UI chrome colours
; (PAL_NAVY .. PAL_INKRULE, platform.asm). They stay zero here; the loader's
; boot_ui_palette writes them after this file is applied, so art must not use
; those indices.
;=======================================================================================

        .cpu "45gs02"

; Origin $0000 makes the PRG header $00 $00, matching what the tile editor
; emits at te_save_palette_to_disk (tile-edit.asm:817-820) so an editor-saved
; PALETTE round-trips cleanly through the boot loader.
        * = $0000

; Nibble-swap one channel byte (display value -> VIC-IV palette byte).
PB .macro v
        .byte ((\v & $0F) << 4) | ((\v >> 4) & $0F)
.endmacro

palette_body:

;---------------------------------------------------------------------------------------
; R plane (256 bytes)
;---------------------------------------------------------------------------------------
        #PB 0      ; 0  black
        #PB 0      ; 1  water
        #PB 32     ; 2  grass
        #PB 0      ; 3  dark green
        #PB 160    ; 4  ground / dirt
        #PB 96     ; 5  road
        #PB 240    ; 6  yellow text / stripe
        #PB 96     ; 7  residential green
        #PB 32     ; 8  commercial blue
        #PB 192    ; 9  industrial orange
        #PB 240    ; 10 power / prompt
        #PB 48     ; 11 dark gray
        #PB 208    ; 12 light gray UI panel
        #PB 224    ; 13 red
        #PB 32     ; 14 cyan
        #PB 240    ; 15 white
        #PB 116    ; 16 ground brown
        #PB 105    ; 17
        #PB 114    ; 18
        #PB 109    ; 19
        #PB 115    ; 20
        #PB 112    ; 21
        #PB 89     ; 22
        #PB 107    ; 23
        #PB 52     ; 24 water base
        #PB 44     ; 25 water dark band
        #PB 64     ; 26 water light band
        #PB 80     ; 27 water ripple
        #PB 232    ; 28 bulldozer salmon
        #PB 124    ; 29 maroon
        #PB 44     ; 30 navy
        #PB 113    ; 31 road top brown
        #PB 102    ; 32 asphalt
        #PB 156    ; 33 lane marking
        #PB 63     ; 34 road shadow
        #PB 117    ; 35 road bottom brown
        #PB 156    ; 36 power-pole wood
        #PB 120 ; 37 light blue (highlight)
        #PB 176 ; 38 light green (highlight)
        #PB 255 ; 39 coral (red highlight)
        #PB 150 ; 40 dark red (shade)
        #PB 152 ; 41 mid gray
        #PB 255 ; 42 light orange
        #PB 128 ; 43 brown (shade)
        #PB 240 ; 44 cream (R wall)
        #PB 200 ; 45 cream shade
        #PB 255 ; 46 light yellow (highlight)
        #PB 176 ; 47 dark yellow (shade)
        #PB 216 ; 48 tan (wood highlight)
        ; >>> gen_zones: zone art colours 64..151 (tools/art/gen_zones.py)
        ; 64: lawn_hi
        ; 65: lawn
        ; 66: lawn_sh
        ; 67: tree_hi
        ; 68: tree
        ; 69: tree_sh
        ; 70: red_hi
        ; 71: red
        ; 72: red_sh
        ; 73: slate_hi
        ; 74: slate
        ; 75: slate_sh
        ; 76: brn_hi
        ; 77: brn
        ; 78: brn_sh
        ; 79: wall
        ; 80: wall_sh
        ; 81: pave_hi
        ; 82: pave
        ; 83: pave_sh
        ; 84: asph
        ; 85: asph_sh
        ; 86: line
        ; 87: con_hi
        ; 88: con
        ; 89: con_sh
        ; 90: gls_hi
        ; 91: gls
        ; 92: gls_sh
        ; 93: awn_r
        ; 94: awn_w
        ; 95: awn_g
        ; 96: awn_b
        ; 97: met_hi
        ; 98: met
        ; 99: met_sh
        ; 100: rust
        ; 101: brick
        ; 102: brick_sh
        ; 103: tank_hi
        ; 104: tank
        ; 105: tank_sh
        ; 106: dirt
        ; 107: dirt_sh
        ; 108: smoke
        ; 109: pool
        ; 110: hazard
        ; 111: car_r
        ; 112: car_b
        ; 113: lot_r
        ; 114: lot_r_sh
        ; 115: lot_c
        ; 116: lot_c_sh
        ; 117: lot_i
        ; 118: lot_i_sh
        ; 119: edge
        ; 120: edge_sh
        ; 121: ink
        ; 122: badge_r
        ; 123: badge_c
        ; 124: badge_i
        ; 125: win
        ; 126: win_lit
        ; 127: cream_hi
        ; 128: cream
        ; 129: cream_sh
        ; 130: grn_hi
        ; 131: grn
        ; 132: grn_sh
        ; 133: teal_hi
        ; 134: teal
        ; 135: teal_sh
        ; 136: sign_y
        ; 137: orange
        ; 138: purple
        ; 139: sand
        ; 140: sand_sh
        ; 141: white
        ; 142: blk_hi
        ; 143: blk
        ; 144: blk_sh
        ; 145: fol_ol
        ; 146: fol_dk
        ; 147: fol_sh
        ; 148: fol
        ; 149: fol_lt
        ; 150: fol_hi
        ; 151: fol_gnd
        .fill 64 - 49, 0
        #PB 118
        #PB 88
        #PB 58
        #PB 92
        #PB 46
        #PB 26
        #PB 222
        #PB 176
        #PB 112
        #PB 138
        #PB 92
        #PB 56
        #PB 204
        #PB 152
        #PB 96
        #PB 236
        #PB 178
        #PB 196
        #PB 156
        #PB 108
        #PB 74
        #PB 50
        #PB 226
        #PB 218
        #PB 176
        #PB 124
        #PB 156
        #PB 84
        #PB 42
        #PB 212
        #PB 242
        #PB 62
        #PB 64
        #PB 176
        #PB 124
        #PB 78
        #PB 168
        #PB 152
        #PB 100
        #PB 232
        #PB 190
        #PB 128
        #PB 152
        #PB 114
        #PB 206
        #PB 72
        #PB 232
        #PB 200
        #PB 50
        #PB 150
        #PB 124
        #PB 150
        #PB 122
        #PB 178
        #PB 146
        #PB 232
        #PB 96
        #PB 28
        #PB 56
        #PB 48
        #PB 176
        #PB 44
        #PB 238
        #PB 240
        #PB 214
        #PB 156
        #PB 130
        #PB 90
        #PB 58
        #PB 150
        #PB 66
        #PB 34
        #PB 246
        #PB 232
        #PB 142
        #PB 212
        #PB 166
        #PB 250
        #PB 110
        #PB 72
        #PB 44
        #PB 10
        #PB 18
        #PB 28
        #PB 42
        #PB 86
        #PB 150
        #PB 76
        .fill 256 - 152, 0
        ; <<< gen_zones

;---------------------------------------------------------------------------------------
; G plane (256 bytes)
;---------------------------------------------------------------------------------------
        #PB 0
        #PB 48
        #PB 160
        #PB 96
        #PB 112
        #PB 96
        #PB 208
        #PB 208
        #PB 96
        #PB 96
        #PB 224
        #PB 48
        #PB 208
        #PB 32
        #PB 224
        #PB 240
        #PB 86
        #PB 75
        #PB 85
        #PB 83
        #PB 81
        #PB 80
        #PB 70
        #PB 74
        #PB 104
        #PB 92
        #PB 118
        #PB 134
        #PB 148
        #PB 68
        #PB 44
        #PB 86
        #PB 103
        #PB 155
        #PB 56
        #PB 85
        #PB 100
        #PB 176
        #PB 255
        #PB 136
        #PB 16
        #PB 152
        #PB 176
        #PB 56
        #PB 232
        #PB 184
        #PB 240
        #PB 144
        #PB 168
        ; >>> gen_zones: zone art colours 64..151 (tools/art/gen_zones.py)
        .fill 64 - 49, 0
        #PB 170
        #PB 144
        #PB 106
        #PB 168
        #PB 120
        #PB 78
        #PB 118
        #PB 74
        #PB 46
        #PB 156
        #PB 106
        #PB 64
        #PB 156
        #PB 106
        #PB 66
        #PB 226
        #PB 166
        #PB 194
        #PB 154
        #PB 108
        #PB 76
        #PB 52
        #PB 226
        #PB 216
        #PB 174
        #PB 124
        #PB 206
        #PB 144
        #PB 82
        #PB 62
        #PB 240
        #PB 162
        #PB 112
        #PB 186
        #PB 134
        #PB 84
        #PB 88
        #PB 72
        #PB 46
        #PB 234
        #PB 196
        #PB 134
        #PB 126
        #PB 94
        #PB 206
        #PB 176
        #PB 200
        #PB 50
        #PB 90
        #PB 188
        #PB 160
        #PB 164
        #PB 136
        #PB 150
        #PB 120
        #PB 232
        #PB 96
        #PB 30
        #PB 128
        #PB 88
        #PB 104
        #PB 56
        #PB 214
        #PB 226
        #PB 194
        #PB 138
        #PB 178
        #PB 138
        #PB 96
        #PB 228
        #PB 166
        #PB 100
        #PB 198
        #PB 132
        #PB 92
        #PB 194
        #PB 150
        #PB 250
        #PB 114
        #PB 74
        #PB 46
        #PB 50
        #PB 82
        #PB 112
        #PB 146
        #PB 186
        #PB 220
        #PB 54
        .fill 256 - 152, 0
        ; <<< gen_zones

;---------------------------------------------------------------------------------------
; B plane (256 bytes)
;---------------------------------------------------------------------------------------
        #PB 0
        #PB 160
        #PB 32
        #PB 16
        #PB 64
        #PB 96
        #PB 16
        #PB 64
        #PB 224
        #PB 16
        #PB 32
        #PB 48
        #PB 208
        #PB 32
        #PB 240
        #PB 240
        #PB 46
        #PB 34
        #PB 55
        #PB 57
        #PB 43
        #PB 59
        #PB 59
        #PB 35
        #PB 180
        #PB 165
        #PB 196
        #PB 208
        #PB 112
        #PB 66
        #PB 60
        #PB 66
        #PB 99
        #PB 155
        #PB 49
        #PB 56
        #PB 52
        #PB 255
        #PB 128
        #PB 104
        #PB 24
        #PB 152
        #PB 64
        #PB 16
        #PB 200
        #PB 144
        #PB 120
        #PB 0
        #PB 104
        ; >>> gen_zones: zone art colours 64..151 (tools/art/gen_zones.py)
        .fill 64 - 49, 0
        #PB 72
        #PB 58
        #PB 46
        #PB 70
        #PB 52
        #PB 40
        #PB 84
        #PB 58
        #PB 42
        #PB 188
        #PB 142
        #PB 96
        #PB 100
        #PB 66
        #PB 46
        #PB 198
        #PB 140
        #PB 184
        #PB 148
        #PB 106
        #PB 82
        #PB 58
        #PB 214
        #PB 206
        #PB 168
        #PB 122
        #PB 236
        #PB 204
        #PB 142
        #PB 52
        #PB 230
        #PB 92
        #PB 204
        #PB 196
        #PB 148
        #PB 98
        #PB 48
        #PB 52
        #PB 36
        #PB 238
        #PB 204
        #PB 144
        #PB 92
        #PB 70
        #PB 202
        #PB 222
        #PB 64
        #PB 50
        #PB 200
        #PB 102
        #PB 84
        #PB 186
        #PB 160
        #PB 110
        #PB 88
        #PB 224
        #PB 92
        #PB 34
        #PB 56
        #PB 168
        #PB 40
        #PB 78
        #PB 126
        #PB 186
        #PB 150
        #PB 104
        #PB 140
        #PB 104
        #PB 72
        #PB 216
        #PB 168
        #PB 110
        #PB 44
        #PB 44
        #PB 172
        #PB 148
        #PB 112
        #PB 244
        #PB 124
        #PB 84
        #PB 54
        #PB 18
        #PB 26
        #PB 34
        #PB 40
        #PB 50
        #PB 82
        #PB 34
        .fill 256 - 152, 0
        ; <<< gen_zones

palette_body_end:

        .cerror palette_body_end - palette_body != 768, "palette body must be exactly 768 bytes (256 R + 256 G + 256 B)"
