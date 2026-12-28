; espooler_calc.g - espooler numbers of a lane (K3-03, port of Klipper Espooler.calculate_cruise_time and AFCLane.calculate_pwm_value)
; param.U unit, param.L lane, param.K mode: 1 = assist cruise time in seconds, 2 = rewind duty 0..1 (needs param.D, the feed speed in mm/s)
; Result in global.AFC_espooler_value, -1 when the lane has no spool record (no weight, so no calculation).
; Settings: AFC_espooler[u] = [assist, assist below g, delta mm, kick s, max rpm, fwd multiplier, rwd multiplier, brake s],
;           AFC_spool_dims[u] = [inner, outer, width mm], AFC_espooler_gear[u] = [spool ratio, espool rot dist, full weight g].
if !exists(param.U) || !exists(param.L) || !exists(param.K)
    set global.AFC_espooler_value = -1
    M99

M98 P"0:/sys/AFC/Macros/spool_weight.g" U{param.U} L{param.L}
var w = global.AFC_spool_weight
if var.w < 0
    set global.AFC_espooler_value = -1
    M99

var max_rpm = global.AFC_espooler[param.U][4]
var inner = global.AFC_spool_dims[param.U][0]
var outer = global.AFC_spool_dims[param.U][1]

if param.K == 1
    ; Klipper: rps = rpm / 60; spool_rot_s = (rot_dist * (rps / ratio)) / outer_circ; w_r = (weight / full_weight + 1) * delta_circ;
    ;          cruise = delta_movement / w_r / spool_rot_s
    var spool_rot_s = (global.AFC_espooler_gear[param.U][1] * (var.max_rpm / 60 / global.AFC_espooler_gear[param.U][0])) / (var.outer * pi)
    var w_r = ((var.w / global.AFC_espooler_gear[param.U][2]) + 1) * (var.outer - var.inner) * pi
    set global.AFC_espooler_value = global.AFC_espooler[param.U][2] / var.w_r / var.spool_rot_s
elif param.K == 2 && exists(param.D)
    ; Klipper calculate_effective_diameter: the spool as filament wound on a core (the empty spool weighs as filament too)
    var density = global.spool_active_data[param.U][param.L][11]
    if var.density <= 0
        set var.density = 1.24
    var volume = (var.w + global.spool_active_data[param.U][param.L][10]) / (var.density / 1000)       ; mm^3
    var area = var.volume / 0.785 / global.AFC_spool_dims[param.U][2]
    var eff_d = sqrt(4 * var.area / 3.14159 + square(var.inner))
    var rpm = min(param.D * 60 / (pi * var.eff_d), var.max_rpm)
    set global.AFC_espooler_value = max(0, min(var.rpm / (var.max_rpm / (15 + 15 * global.AFC_espooler[param.U][6])), 1))
else
    set global.AFC_espooler_value = -1
