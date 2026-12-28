; === AFC Load Method 0: Turtleneck/Switch Based ===
; param.A = tool number
; Called by tpre.g between lane_motion_begin.g and lane_motion_end.g ('f is visible and mapped to the lane).

if !exists(param.A)
    M98 P"0:/sys/AFC/Macros/afc_error.g" S"load_with_turtleneck.g: missing the tool number (A)" Q1
    set global.Machine_tpre_failed = true
    M99

var tool_number = param.A
var unit_number = global.AFC_tool_map[var.tool_number][0]
var lane_number = global.AFC_tool_map[var.tool_number][1]
var lane_tool = global.AFC_lane_to_tool[var.unit_number][var.lane_number]                  ; native tool number of that lane (lane identity for the lane helpers and afc_error)
var search_distance = global.AFC_max_min_axes[var.unit_number][1]                ; fallback when the lane has not been measured

if global.AFC_lanes[var.unit_number][var.lane_number][2] > 0
    set var.search_distance = global.AFC_lanes[var.unit_number][var.lane_number][2] + 100   ; expected length + margin

; --- Filament Load to Sensor (Homing Move) ---
; 'f2 = max endstop; the TN advance switch stops the search move.
M574 'f2 P{global.AFC_TN_switches[var.unit_number][0]} S1
M400
G4 S1
; --- Two-stage load (G23): a measured lane moves fast to [2] - undershoot, then homes the rest at the load speed ---
; The fast stage is an H4 move on the same endstop, so a stored length longer than the real path still stops at the switch;
; the second H4 then starts on a triggered switch, does not move, and the check below passes.
var fast_target = global.AFC_lanes[var.unit_number][var.lane_number][2] - global.AFC_load_undershoot[var.unit_number]
if global.AFC_lanes[var.unit_number][var.lane_number][2] > 0 && global.AFC_long_move_speed[var.unit_number] > 0 && var.fast_target > move.axes[global.AFC_f_axis].machinePosition
    G90
    G1 H4 'f{var.fast_target} F{global.AFC_long_move_speed[var.unit_number] * 60}
    M400
G1 H4 'f{var.search_distance} F{global.AFC_load_retract_speed[var.unit_number][0] * 60}
M400
if !sensors.endstops[global.AFC_f_axis].triggered && global.AFC_lanes[var.unit_number][var.lane_number][2] > 0
    ; Stopped short of a measured lane's switch (Klipper load_then_home retry): back off 100 mm and home once more over 200 mm
    M118 S{"AFC: Unit "^var.unit_number^" Lane "^var.lane_number^" stopped short of the switch, backing up and retrying"}
    G90
    G1 H2 'f{var.search_distance - 100} F{global.AFC_load_retract_speed[var.unit_number][1] * 60}
    M400
    G1 H4 'f{var.search_distance + 100} F{global.AFC_load_retract_speed[var.unit_number][0] * 60}
    M400
if !sensors.endstops[global.AFC_f_axis].triggered
    M98 P"0:/sys/AFC/Macros/afc_error.g" S{"The TN advance switch was not reached by Unit "^var.unit_number^" Lane "^var.lane_number^" within "^var.search_distance^"mm"} T{var.lane_tool} Q1
    set global.Machine_tpre_failed = true
    M99

; --- Retract to Park Position (Relative Move) ---
G91
G4 P500
; G1 H2: relative move that ignores limits - backs the filament off the switch so it touches neither switch.
G1 H2 'f{-global.AFC_tn_retract_distance[var.unit_number]} F{global.AFC_load_retract_speed[var.unit_number][1] * 60}
M400
G90

; --- Cleanup and Setup Extruder ---
G4 P500
M574 'f2 P"nil" S1                                                                ; free the switch pin
G4 P500
M400
M98 P"0:/sys/AFC/Macros/extruder_setup.g" A{var.tool_number} B1
M400
