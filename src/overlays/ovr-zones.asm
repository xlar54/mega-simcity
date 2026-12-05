;=======================================================================================
; Zone passes overlay (PRG, compiles to $A000).
;
; The month-end growth passes for R / C / I zones and the traffic recompute
; (src/zone_growth.asm). No persistent state: lowram zones_call streams it in,
; enters at $A000 + ZN_* and does not write it back. Every pass keeps its
; scratch here; the registries and the helpers other code shares stay resident.
;=======================================================================================

        .cpu "45gs02"
        .include "../../target/mega-simcity.lbl"

        * = OVR_WINDOW_ADDR
        .cerror * != OVR_WINDOW_ADDR + ZN_RES
        jmp population_res_tick
        .cerror * != OVR_WINDOW_ADDR + ZN_IND
        jmp industrial_monthly_tick
        .cerror * != OVR_WINDOW_ADDR + ZN_COM
        jmp commercial_monthly_tick
        .cerror * != OVR_WINDOW_ADDR + ZN_TRAFFIC
        jmp traffic_recompute_rows      ; A = first row, X = rows
        .cerror * != OVR_WINDOW_ADDR + ZN_AFTER_LOAD
        jmp zones_after_load

; After a load / New City (lowram fix-up hook, after ovr-sim2's fix-up):
; traffic from the loaded registries, then the layers and the R/C/I valves
; again, because road traffic feeds the pollution layer (ovr-disk had to build
; them before the traffic existed).
zones_after_load:
        jsr traffic_recompute
        jsr landvalue_recompute
        jmp demand_compute

        .include "../zone_growth.asm"
        .cerror * > OVR_WINDOW_ADDR + OVR_WINDOW_SIZE, "ovr-zones overflows the overlay window"
