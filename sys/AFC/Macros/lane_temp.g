; lane_temp.g - the nozzle temperature a tool should load and unload at (K6-01, Klipper _get_default_material_temps / _check_extruder_temp)
; param.A RRF tool number (resolved to its lane through AFC_tool_map)
; Result in global.AFC_temp_target (degrees C). Order:
;   1. the lane's own temperature AFC_extruder_temp[u][l] (the slicer's, set by start_print.g / set_temp_global.g, or the user's)
;   2. while a print runs: the tool's active target, if one is set (only the slicer's temperature is used during a print)
;   3. the lane's filament type in Machine_material_temps (substring match, see material_lookup.g), then its "default" entry
;   4. heat.coldExtrudeTemperature + 5
; With Machine_lower_temp_on_change false the target is never lower than the tool's current target (Klipper
; lower_extruder_temp_on_change): a hotter nozzle is left alone instead of being cooled for the change.
if !exists(param.A) || param.A < 0 || param.A >= #global.AFC_tool_map
    set global.AFC_temp_target = 220
    M99

var unit_number = global.AFC_tool_map[param.A][0]
var lane_number = global.AFC_tool_map[param.A][1]
var target = 0

if global.AFC_extruder_temp[var.unit_number][var.lane_number] != 0
    set var.target = global.AFC_extruder_temp[var.unit_number][var.lane_number]
elif job.file.fileName != null && tools[param.A].active[0] > 0
    set var.target = tools[param.A].active[0]
else
    M98 P"0:/sys/AFC/Macros/material_lookup.g" A{global.AFC_lanes[var.unit_number][var.lane_number][4][0]} B0
    set var.target = global.AFC_material_value
    if var.target <= 0
        set var.target = heat.coldExtrudeTemperature + 5

if !global.Machine_lower_temp_on_change && tools[param.A].active[0] > var.target
    set var.target = tools[param.A].active[0]

set global.AFC_temp_target = var.target
