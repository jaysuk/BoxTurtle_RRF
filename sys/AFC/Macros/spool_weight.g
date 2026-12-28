; spool_weight.g - grams of filament left on the spool of a lane (K3-03 / K6-05, KD4: derived, the 12-field record is unchanged)
; param.U unit, param.L lane
; Result in global.AFC_spool_weight: remaining mm (spool_active_data[u][l][5]) x pi (d/2)^2 x density / 1000, with d = Machine_filament_diameter
; and the density of the record ([11], g/cm3; 1.24 when it is 0). -1 = the lane has no spool record.
if !exists(param.U) || !exists(param.L)
    set global.AFC_spool_weight = -1
    M99

if global.spool_active_data[param.U][param.L][0] == -1
    set global.AFC_spool_weight = -1
    M99

var density = global.spool_active_data[param.U][param.L][11]
if var.density <= 0
    set var.density = 1.24
set global.AFC_spool_weight = max(global.spool_active_data[param.U][param.L][5], 0) * pi * square(global.Machine_filament_diameter / 2) * var.density / 1000
