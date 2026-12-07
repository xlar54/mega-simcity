;=======================================================================================
; Audio: MEGA65 SID register constants.
;
; The MEGA65 has four SIDs (each the standard 6581/8580 25-register layout,
; repeated every $20 bytes). Stereo routing is set by the MEGA65 audio mixer and
; is configurable, but the conventional default pairs them L/R as noted below;
; verify against the mixer config if precise panning matters.
;
; This file currently defines constants only. Audio code (init, music/SFX
; players) will live here later; wire an audio_init into app_init when added.
;=======================================================================================

; --- SID base addresses (add the register offsets below to one of these) ------
SID1_BASE               = $D400   ; left
SID2_BASE               = $D420   ; right
SID3_BASE               = $D440   ; left
SID4_BASE               = $D460   ; right

; --- Per-voice register offsets -----------------------------------------------
; Voices 1-3 repeat every SID_VOICE_STRIDE bytes from the SID base:
;   voice N register = base + SID_VOICEn + SID_<reg>
SID_VOICE_STRIDE        = $07
SID_VOICE1              = $00
SID_VOICE2              = $07
SID_VOICE3              = $0E

SID_FREQ_LO             = $00     ; voice frequency, low byte
SID_FREQ_HI             = $01     ; voice frequency, high byte
SID_PW_LO               = $02     ; pulse width, low byte
SID_PW_HI               = $03     ; pulse width, high nibble (bits 0-3)
SID_CTRL                = $04     ; control register (waveform + gate, see bits)
SID_AD                  = $05     ; attack (hi nibble) / decay (lo nibble)
SID_SR                  = $06     ; sustain (hi nibble) / release (lo nibble)

; --- Global / filter registers (offsets from a SID base) ----------------------
SID_FC_LO               = $15     ; filter cutoff, low 3 bits
SID_FC_HI               = $16     ; filter cutoff, high 8 bits
SID_RES_FILT            = $17     ; resonance (hi nibble) + filter routing (lo)
SID_MODE_VOL            = $18     ; filter mode (hi nibble) + volume (lo nibble)
SID_POTX                = $19     ; paddle X (read)
SID_POTY                = $1A     ; paddle Y (read)
SID_OSC3                = $1B     ; voice 3 oscillator / noise (read)
SID_ENV3                = $1C     ; voice 3 envelope (read)

; --- Control register bits ($04/$0B/$12) --------------------------------------
SID_CTRL_GATE           = %00000001   ; 1 = start attack, 0 = start release
SID_CTRL_SYNC           = %00000010   ; hard-sync this voice to voice N-1
SID_CTRL_RING           = %00000100   ; ring-modulate with voice N-1
SID_CTRL_TEST           = %00001000   ; reset/hold the oscillator
SID_CTRL_TRIANGLE       = %00010000
SID_CTRL_SAWTOOTH       = %00100000
SID_CTRL_PULSE          = %01000000
SID_CTRL_NOISE          = %10000000

; --- Resonance / filter routing bits ($17) ------------------------------------
SID_FILT_VOICE1         = %00000001   ; route voice 1 through the filter
SID_FILT_VOICE2         = %00000010
SID_FILT_VOICE3         = %00000100
SID_FILT_EXT            = %00001000   ; route external input through the filter
; resonance is the high nibble: value << 4

; --- Filter mode / volume bits ($18) ------------------------------------------
SID_MODE_LP             = %00010000   ; low-pass
SID_MODE_BP             = %00100000   ; band-pass
SID_MODE_HP             = %01000000   ; high-pass
SID_MODE_3OFF           = %10000000   ; disconnect voice 3 from the output
; master volume is the low nibble (0-15)

;=======================================================================================
; Sound effects
;=======================================================================================

; Explosion burst parameters (tweak to taste).
EXPLO_FREQ      = $0600   ; noise pitch: low -> a deep rumble
EXPLO_AD        = $09     ; attack 0 (instant hit), decay 9 (~0.75s fade)
EXPLO_SR        = $00     ; sustain 0, release 0 -> decays to silence on its own

; Play a brief explosion on SID 1, voice 1: a noise burst with an instant attack
; that decays to silence. Fire-and-forget -- the SID plays the envelope out in
; hardware, so this returns immediately (no blocking). Call it on the event you
; want the sound for (e.g. a bulldoze).
audio_explosion:
        lda #$0F
        sta SID1_BASE + SID_MODE_VOL                ; master volume up
        lda #<EXPLO_FREQ
        sta SID1_BASE + SID_VOICE1 + SID_FREQ_LO
        lda #>EXPLO_FREQ
        sta SID1_BASE + SID_VOICE1 + SID_FREQ_HI
        lda #EXPLO_AD
        sta SID1_BASE + SID_VOICE1 + SID_AD
        lda #EXPLO_SR
        sta SID1_BASE + SID_VOICE1 + SID_SR
        ; Retrigger the envelope: drop the gate (noise still selected), then raise
        ; it so the attack restarts from zero.
        lda #SID_CTRL_NOISE
        sta SID1_BASE + SID_VOICE1 + SID_CTRL
        lda #(SID_CTRL_NOISE | SID_CTRL_GATE)
        sta SID1_BASE + SID_VOICE1 + SID_CTRL
        rts

; Road-build blip parameters (tweak to taste).
ROAD_FREQ       = $1800   ; pulse pitch
ROAD_PW         = $0800   ; pulse width ~50% (12-bit; needed or pulse is silent)
ROAD_AD         = $07     ; attack 0 (instant), decay 7 (short tick)
ROAD_SR         = $00     ; sustain 0, release 0 -> decays to silence on its own

; Short blip for placing a road, on SID 1 voice 2 -- a different voice from the
; explosion (voice 1) so the two never cut each other off. Pulse waveform.
; Fire-and-forget (hardware envelope), returns immediately.
audio_road_build:
        lda #$0F
        sta SID1_BASE + SID_MODE_VOL                ; master volume up
        lda #<ROAD_FREQ
        sta SID1_BASE + SID_VOICE2 + SID_FREQ_LO
        lda #>ROAD_FREQ
        sta SID1_BASE + SID_VOICE2 + SID_FREQ_HI
        lda #<ROAD_PW
        sta SID1_BASE + SID_VOICE2 + SID_PW_LO
        lda #>ROAD_PW
        sta SID1_BASE + SID_VOICE2 + SID_PW_HI
        lda #ROAD_AD
        sta SID1_BASE + SID_VOICE2 + SID_AD
        lda #ROAD_SR
        sta SID1_BASE + SID_VOICE2 + SID_SR
        ; Retrigger: drop the gate (pulse still selected), then raise it.
        lda #SID_CTRL_PULSE
        sta SID1_BASE + SID_VOICE2 + SID_CTRL
        lda #(SID_CTRL_PULSE | SID_CTRL_GATE)
        sta SID1_BASE + SID_VOICE2 + SID_CTRL
        rts

; UI click parameters (tweak to taste).
CLICK_FREQ      = $2800   ; pulse pitch: high -> a crisp tick
CLICK_PW        = $0800   ; pulse width ~50% (must be non-zero or pulse is silent)
CLICK_AD        = $04     ; attack 0 (instant), decay 4 (very short)
CLICK_SR        = $00     ; sustain 0, release 0 -> decays to silence on its own

; Short UI click for selecting a toolbar button, on SID 1 voice 3 -- its own
; voice so it never cuts off the explosion (1) or road blip (2). Pulse waveform.
; Fire-and-forget (hardware envelope), returns immediately.
audio_click:
        lda #$0F
        sta SID1_BASE + SID_MODE_VOL                ; master volume up
        lda #<CLICK_FREQ
        sta SID1_BASE + SID_VOICE3 + SID_FREQ_LO
        lda #>CLICK_FREQ
        sta SID1_BASE + SID_VOICE3 + SID_FREQ_HI
        lda #<CLICK_PW
        sta SID1_BASE + SID_VOICE3 + SID_PW_LO
        lda #>CLICK_PW
        sta SID1_BASE + SID_VOICE3 + SID_PW_HI
        lda #CLICK_AD
        sta SID1_BASE + SID_VOICE3 + SID_AD
        lda #CLICK_SR
        sta SID1_BASE + SID_VOICE3 + SID_SR
        ; Retrigger: drop the gate (pulse still selected), then raise it.
        lda #SID_CTRL_PULSE
        sta SID1_BASE + SID_VOICE3 + SID_CTRL
        lda #(SID_CTRL_PULSE | SID_CTRL_GATE)
        sta SID1_BASE + SID_VOICE3 + SID_CTRL
        rts

; Construction burst parameters (tweak to taste). All three SID 1 voices fire at
; once for a "busy work-site" sound: a hammer thunk + a saw buzz + a drill whine,
; each decaying to silence (sustain 0). NOTE: this is a one-shot burst, not a
; looping hammer/saw -- a repeating version would need a per-frame ticked player.
CONSTR_HAMMER_FREQ = $0800   ; voice 1: noise thunk (low)
CONSTR_HAMMER_AD   = $08     ; short hit
CONSTR_SAW_FREQ    = $1000   ; voice 2: sawtooth saw buzz (mid)
CONSTR_SAW_AD      = $0A     ; longer buzz (~1.5s fade)
CONSTR_DRILL_FREQ  = $2800   ; voice 3: pulse drill whine (high)
CONSTR_DRILL_PW    = $0400   ; narrow pulse -> reedy
CONSTR_DRILL_AD    = $0A

; Construction sound for placing a residential/commercial/industrial zone: hammer
; (voice 1 noise), saw (voice 2 sawtooth) and drill (voice 3 pulse) together on
; SID 1. Fire-and-forget. Uses all three voices, so it overrides any explosion /
; road / click still ringing -- fine, since these effects don't truly overlap.
audio_construct:
        lda #$0F
        sta SID1_BASE + SID_MODE_VOL
        ; voice 1 -- hammer (noise)
        lda #<CONSTR_HAMMER_FREQ
        sta SID1_BASE + SID_VOICE1 + SID_FREQ_LO
        lda #>CONSTR_HAMMER_FREQ
        sta SID1_BASE + SID_VOICE1 + SID_FREQ_HI
        lda #CONSTR_HAMMER_AD
        sta SID1_BASE + SID_VOICE1 + SID_AD
        lda #$00
        sta SID1_BASE + SID_VOICE1 + SID_SR
        ; voice 2 -- saw (sawtooth)
        lda #<CONSTR_SAW_FREQ
        sta SID1_BASE + SID_VOICE2 + SID_FREQ_LO
        lda #>CONSTR_SAW_FREQ
        sta SID1_BASE + SID_VOICE2 + SID_FREQ_HI
        lda #CONSTR_SAW_AD
        sta SID1_BASE + SID_VOICE2 + SID_AD
        lda #$00
        sta SID1_BASE + SID_VOICE2 + SID_SR
        ; voice 3 -- drill (pulse)
        lda #<CONSTR_DRILL_FREQ
        sta SID1_BASE + SID_VOICE3 + SID_FREQ_LO
        lda #>CONSTR_DRILL_FREQ
        sta SID1_BASE + SID_VOICE3 + SID_FREQ_HI
        lda #<CONSTR_DRILL_PW
        sta SID1_BASE + SID_VOICE3 + SID_PW_LO
        lda #>CONSTR_DRILL_PW
        sta SID1_BASE + SID_VOICE3 + SID_PW_HI
        lda #CONSTR_DRILL_AD
        sta SID1_BASE + SID_VOICE3 + SID_AD
        lda #$00
        sta SID1_BASE + SID_VOICE3 + SID_SR
        ; gate all three off (keeping each waveform), then on together
        lda #SID_CTRL_NOISE
        sta SID1_BASE + SID_VOICE1 + SID_CTRL
        lda #SID_CTRL_SAWTOOTH
        sta SID1_BASE + SID_VOICE2 + SID_CTRL
        lda #SID_CTRL_PULSE
        sta SID1_BASE + SID_VOICE3 + SID_CTRL
        lda #(SID_CTRL_NOISE | SID_CTRL_GATE)
        sta SID1_BASE + SID_VOICE1 + SID_CTRL
        lda #(SID_CTRL_SAWTOOTH | SID_CTRL_GATE)
        sta SID1_BASE + SID_VOICE2 + SID_CTRL
        lda #(SID_CTRL_PULSE | SID_CTRL_GATE)
        sta SID1_BASE + SID_VOICE3 + SID_CTRL
        rts

;=======================================================================================
; Fire truck siren: two low air-horn blasts, then a siren wailing up and down.
; Started on the frame a city goes from no fire to fire (set_disaster_active,
; called by ovr-sim), played by siren_tick once a frame from app_loop. Played on
; SID 3 (left) and SID 2 (right) together, so it is centred and never cuts off
; the SID 1 effects. Frame f counts up from 1 while it plays (0 = silent):
;   1..14    horn blast 1     (voices 1 + 2, sawtooth, a low third apart)
;   20..34   horn blast 2
;   36..     the wail (voice 3, pulse): rises for SIREN_HALF frames, falls for
;            SIREN_HALF, SIREN_CYCLES times, then releases
; Frequencies are SID values (Hz * ~17 on a 1 MHz SID).
;=======================================================================================
SIREN_HORN1     = $0C00         ; ~180 Hz
SIREN_HORN2     = $0F00         ; ~225 Hz
SIREN_LOW       = $2800         ; ~600 Hz
SIREN_STEP      = $0130         ; per frame: ~600 -> ~1300 Hz over SIREN_HALF frames
SIREN_HALF      = 36
SIREN_CYCLES    = 3
SIREN_WAIL      = 36            ; the frame the wail starts
SIREN_END       = SIREN_WAIL + SIREN_HALF * 2 * SIREN_CYCLES

; A = the new disaster_active (ovr-sim sim_update_active). Fire breaking out
; (the fire bit going 0 -> 1) starts the siren.
set_disaster_active:
        tax
        and #DIS_ACTIVE_FIRE
        beq +
        lda disaster_active
        and #DIS_ACTIVE_FIRE
        bne +
        jsr siren_start
+       stx disaster_active
        rts

siren_start:
        lda #1
        sta siren_f
        lda #$0F
        ldy #SID_MODE_VOL
        jsr siren_put
        lda #0                      ; the wind's filter routing off (wind_frame)
        ldy #SID_RES_FILT
        jsr siren_put
        lda #$09                    ; horns: quick attack, full sustain
        ldy #SID_VOICE1 + SID_AD
        jsr siren_put
        ldy #SID_VOICE2 + SID_AD
        jsr siren_put
        lda #$F4
        ldy #SID_VOICE1 + SID_SR
        jsr siren_put
        ldy #SID_VOICE2 + SID_SR
        jsr siren_put
        lda #<SIREN_HORN1
        ldy #SID_VOICE1 + SID_FREQ_LO
        jsr siren_put
        lda #>SIREN_HORN1
        ldy #SID_VOICE1 + SID_FREQ_HI
        jsr siren_put
        lda #<SIREN_HORN2
        ldy #SID_VOICE2 + SID_FREQ_LO
        jsr siren_put
        lda #>SIREN_HORN2
        ldy #SID_VOICE2 + SID_FREQ_HI
        jsr siren_put
        lda #$08                    ; wail: a 50% pulse, soft attack
        ldy #SID_VOICE3 + SID_PW_HI
        jsr siren_put
        lda #$40
        ldy #SID_VOICE3 + SID_AD
        jsr siren_put
        lda #$C8
        ldy #SID_VOICE3 + SID_SR
        jsr siren_put
        rts

; Once a frame.
siren_tick:
        lda siren_f
        beq _sk_done
        inc siren_f
        cmp #1
        beq _sk_horn_on
        cmp #20
        beq _sk_horn_on
        cmp #14
        beq _sk_horn_off
        cmp #34
        beq _sk_horn_off
        cmp #SIREN_WAIL
        bcc _sk_done
        bne _sk_wail
        lda #<SIREN_LOW             ; the wail starts low, rising
        sta siren_freq
        lda #>SIREN_LOW
        sta siren_freq+1
        lda #SIREN_HALF
        sta siren_n
        lda #0
        sta siren_down
        lda #SID_CTRL_PULSE | SID_CTRL_GATE
        ldy #SID_VOICE3 + SID_CTRL
        jsr siren_put
_sk_wail:
        cmp #SIREN_END
        bcc +
        lda #0                      ; done: release the wail
        sta siren_f
        lda #SID_CTRL_PULSE
        ldy #SID_VOICE3 + SID_CTRL
        jmp siren_put
+       lda siren_down
        bne +
        clc                         ; rising
        lda siren_freq
        adc #<SIREN_STEP
        sta siren_freq
        lda siren_freq+1
        adc #>SIREN_STEP
        sta siren_freq+1
        bra ++
+       sec                         ; falling
        lda siren_freq
        sbc #<SIREN_STEP
        sta siren_freq
        lda siren_freq+1
        sbc #>SIREN_STEP
        sta siren_freq+1
+       dec siren_n
        bne +
        lda #SIREN_HALF
        sta siren_n
        lda siren_down
        eor #1
        sta siren_down
+       lda siren_freq
        ldy #SID_VOICE3 + SID_FREQ_LO
        jsr siren_put
        lda siren_freq+1
        ldy #SID_VOICE3 + SID_FREQ_HI
        jmp siren_put
_sk_horn_on:
        lda #SID_CTRL_SAWTOOTH | SID_CTRL_GATE
        bra +
_sk_horn_off:
        lda #SID_CTRL_SAWTOOTH
+       ldy #SID_VOICE1 + SID_CTRL
        jsr siren_put
        ldy #SID_VOICE2 + SID_CTRL
        jmp siren_put
_sk_done:
        rts

;=======================================================================================
; Tornado wind: voice 3 of SID 2 and SID 3 (the siren's pair, so it is centred),
; noise through a resonant band-pass filter. Once a frame from big_frame: while
; the tornado runs (big_kind = BIG_TORNADO) the cutoff sweeps with two
; triangles of act_frame (a slow one, ~5 s, and a quick one, ~1.3 s) for the
; whoooosh, and the volume swells with the slow one. When it ends the voice
; releases (a ~1.5 s fade); the filter stays set until the siren next starts.
;=======================================================================================
wind_frame:
        lda big_kind
        cmp #BIG_TORNADO
        beq _wf_on
        lda wind_on
        beq _wf_rts
        lda #0
        sta wind_on
        lda #SID_CTRL_NOISE         ; release
        ldy #SID_VOICE3 + SID_CTRL
        jmp siren_put
_wf_on:
        lda wind_on
        bne +
        inc wind_on
        ldx #0
-       ldy wind_tab,x
        bmi +
        lda wind_tab+1,x
        jsr siren_put
        inx
        inx
        bra -
+       lda act_frame               ; slow triangle 0..127
        bpl +
        eor #$FF
+       lsr
        lsr
        sta wind_slow               ; 0..31
        lsr
        lsr
        clc
        adc #8
        ora #SID_MODE_BP            ; volume 8..15
        ldy #SID_MODE_VOL
        jsr siren_put
        lda act_frame               ; quick triangle
        asl
        asl
        bpl +
        eor #$FF
+       lsr
        lsr
        clc
        adc wind_slow
        adc #$10                    ; cutoff $10..$50 (high byte)
        ldy #SID_FC_HI
        jsr siren_put
        lda #$C0 | SID_FILT_VOICE3  ; resonance $C, voice 3 filtered
        ldy #SID_RES_FILT
        jmp siren_put
_wf_rts:
        rts

wind_tab:
        .byte SID_VOICE3 + SID_FREQ_LO, $00, SID_VOICE3 + SID_FREQ_HI, $38
        .byte SID_VOICE3 + SID_AD, $A0, SID_VOICE3 + SID_SR, $FA
        .byte SID_VOICE3 + SID_CTRL, SID_CTRL_NOISE         ; gate off, then on
        .byte SID_VOICE3 + SID_CTRL, SID_CTRL_NOISE | SID_CTRL_GATE
        .byte $FF
wind_on:        .byte 0
wind_slow:      .byte 0

; A -> register Y of SID 2 and SID 3. Keeps A.
siren_put:
        sta SID2_BASE,y
        sta SID3_BASE,y
        rts

siren_f:        .byte 0
siren_n:        .byte 0
siren_down:     .byte 0
siren_freq:     .word 0
