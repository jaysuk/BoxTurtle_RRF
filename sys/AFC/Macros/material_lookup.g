; material_lookup.g - look a filament material up in one of the material tables (K6-01, Klipper default_material_temps / common_density_values)
; param.A material text of the lane (AFC_lanes[u][l][4][0], e.g. "PLA", "PETG+")
; param.B 0 = Machine_material_temps (nozzle temperature), 1 = Machine_material_density (g/cm3)
; Result in global.AFC_material_value: the value of the first table entry whose key occurs in the text (find() is a case-sensitive
; substring search, so "PLA+" matches "PLA" - keep the keys in capitals like the lane types), else the "default" entry,
; else -1 (no table entry at all).
if !exists(param.A) || !exists(param.B)
    set global.AFC_material_value = -1
    M99

var default_value = -1
set global.AFC_material_value = -1

if param.B == 0
    while iterations < #global.Machine_material_temps
        if global.Machine_material_temps[iterations][0] == "default"
            set var.default_value = global.Machine_material_temps[iterations][1]
        elif find(param.A, global.Machine_material_temps[iterations][0]) != -1 && global.AFC_material_value == -1
            set global.AFC_material_value = global.Machine_material_temps[iterations][1]
else
    while iterations < #global.Machine_material_density
        if global.Machine_material_density[iterations][0] == "default"
            set var.default_value = global.Machine_material_density[iterations][1]
        elif find(param.A, global.Machine_material_density[iterations][0]) != -1 && global.AFC_material_value == -1
            set global.AFC_material_value = global.Machine_material_density[iterations][1]

if global.AFC_material_value == -1
    set global.AFC_material_value = var.default_value
