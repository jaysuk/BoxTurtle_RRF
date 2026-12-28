; quiet_apply.g - switch quiet mode on or off (Klipper AFC_QUIET_MODE / quiet_moves_speed, K3-02 B)
; param.B 1 = cap the lane speeds at Machine_quiet[1] mm/s, 0 = restore the normal speeds
; Quiet mode caps every lane move at one speed: AFC_load_retract_speed[u][0..2] (load, unload, extruder-limited) and AFC_long_move_speed[u].
; Instead of changing every G1 that uses them, the arrays are capped in place and the normal values are kept in AFC_quiet_saved[u]
; (= [load, unload, extruder, long]); off puts them back. A speed that is already lower is left alone. Called by AFC.g at boot (after the
; user files) and by AFC - Quiet Mode. Anything that edits these speeds while quiet mode is on must edit AFC_quiet_saved instead (K4-06 does).
if !exists(param.B)
    M99

if param.B == 1 && !global.AFC_quiet_active
    var cap = global.Machine_quiet[1]
    if var.cap > 0
        while iterations < #global.AFC_unit_CAN_ids
            set global.AFC_quiet_saved[iterations] = [global.AFC_load_retract_speed[iterations][0], global.AFC_load_retract_speed[iterations][1], global.AFC_load_retract_speed[iterations][2], global.AFC_long_move_speed[iterations]]
            set global.AFC_load_retract_speed[iterations] = [min(global.AFC_load_retract_speed[iterations][0], var.cap), min(global.AFC_load_retract_speed[iterations][1], var.cap), min(global.AFC_load_retract_speed[iterations][2], var.cap)]
            if global.AFC_long_move_speed[iterations] > 0
                set global.AFC_long_move_speed[iterations] = min(global.AFC_long_move_speed[iterations], var.cap)
        set global.AFC_quiet_active = true
elif param.B == 0 && global.AFC_quiet_active
    while iterations < #global.AFC_unit_CAN_ids
        set global.AFC_load_retract_speed[iterations] = [global.AFC_quiet_saved[iterations][0], global.AFC_quiet_saved[iterations][1], global.AFC_quiet_saved[iterations][2]]
        set global.AFC_long_move_speed[iterations] = global.AFC_quiet_saved[iterations][3]
    set global.AFC_quiet_active = false
