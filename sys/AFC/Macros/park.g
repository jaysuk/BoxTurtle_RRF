; param.A - If 1 its called from tpost and its 0 when called from tfree

; === AFC Toolhead Park Macro (RepRapFirmware G-Code) ===
; Purpose: Safely moves the toolhead to a specified park position (X/Y) at a calculated safe Z height.

; --- State Capture and Variable Initialization ---
var user_macro = "0:/sys/AFC/user/park.g"
if fileexists(var.user_macro)                                   ; K6-02: the user's own macro replaces this one
    M98 P{var.user_macro} A{param.A}
    M99

var max_z = move.axes[global.Machine_axis_number[2]].max                  ; Capture Z axis maximum machine limit. (Not used below, but useful for context/debugging)
var cur_z = move.axes[global.Machine_axis_number[2]].machinePosition      ; Capture current Z position.
var z_safe = 0                                                            ; Initialize safe Z height variable.
var travel_speed_xy = global.Machine_travel_speed[0] * 60
var travel_speed_z = global.Machine_travel_speed[1] * 60

M98 P"0:/sys/AFC/Macros/debug.g" A"AFC_Park: Park Toolhead"                      ; Log the start of the park routine.

if param.A = 1
    if global.Machine_brush[15] && fileexists("0:/sys/AFC/Macros/brush_safe_deploy.g")
        M98 P"0:/sys/AFC/Macros/brush_safe_deploy.g"

; --- Homing Safety Check ---
; Ensures the coordinate system is valid before attempting absolute moves.
                                                                          ; Check if X (axis 0), Y (axis 1), or Z (axis 2) are not homed.
var home_errors = global.AFC_error_count
M98 P"0:/sys/AFC/Macros/home_if_needed.g"                                 ; K6-06: G28 (and the level macro) or "home first"
if global.AFC_error_count != var.home_errors
    M99

; --- Calculate Safe Z Height ---
; This logic finds the highest of two values: the configured park Z height or the current Z height.
set var.z_safe = min(max(global.Machine_park[2], move.axes[global.Machine_axis_number[2]].machinePosition) + global.Machine_park_zhop, var.max_z)   ; K5-02: optional hop on top, never above the Z maximum

; --- Execute Park Sequence (Moves to Absolute Position) ---
; Moves Z first for vertical safety, then moves X/Y horizontally.
G1 Z{var.z_safe} F{var.travel_speed_z}                                    ; Move Z to the calculated safe height (mm/min speed).
G1 X{global.Machine_park[0]} Y{global.Machine_park[1]} F{var.travel_speed_xy} ; Move X/Y to the configured park coordinates (mm/min speed).
if global.Machine_park_z_low > 0 && global.Machine_park_z_low < var.z_safe
    G1 Z{global.Machine_park_z_low} F{var.travel_speed_z}                     ; K5-02: lower again once parked (reduces ooze)
