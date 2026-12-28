; === AFC Filament Cutting Macro (RepRapFirmware G-Code) ===
; Purpose: Executes a high-force filament cutting routine against a fixed pin/blade
;          by moving the X or Y axis, manages safety features, and restores settings.
; The configuration is validated before anything moves; a problem calls afc_error.g (pause + message), never abort.

; --- Machine_cut_* settings used ---
; Machine_cut_location   {x, y}  toolhead position where the cutter arm just touches the depressor pin
; Machine_cut_direction  "left"|"right"|"front"|"back"  direction of the cutting move
; Machine_cut_dist       {park, move}  run-up distance before the pin, distance to compress the cutter arm (mm)
; Machine_cut_move       {fast, slow, evacuate speed (mm/s), dwell (ms), fast fraction, extruder speed (mm/s), cut count}
; K5-01 (Klipper Cut.cfg): Machine_cut_location[2] (optional Z of the pin), Machine_cut_safe_margin {x, y} + Machine_cut_safe_move_first
; (approach / exit through a clear point, _CLEAR_PIN), Machine_cut_servo (servo that extends the pin), Machine_cut_restore_pos (go back to
; where the head was, restore point 3), Machine_cut_accel (acceleration during the cut), skew compensation is switched off during the cut.

; --- Validate the configuration (before any state is changed) ---
var user_macro = "0:/sys/AFC/user/cut.g"
if fileexists(var.user_macro)                                   ; K6-02: the user's own macro replaces this one
    M98 P{var.user_macro}
    M99

var axis = 0                                                                                                                        ; 0 = cut along X, 1 = cut along Y
var sign = 1                                                                                                                        ; +1 = cut towards the axis maximum, -1 = towards the minimum
if global.Machine_cut_direction == "left"
    set var.axis = 0
    set var.sign = -1
elif global.Machine_cut_direction == "right"
    set var.axis = 0
    set var.sign = 1
elif global.Machine_cut_direction == "front"
    set var.axis = 1
    set var.sign = -1
elif global.Machine_cut_direction == "back"
    set var.axis = 1
    set var.sign = 1
else
    M98 P"0:/sys/AFC/Macros/afc_error.g" S"Invalid cut direction. Check Machine_cut_direction in your Machine_user_vars.g file" Q1 F1
    M99

var other = 1 - var.axis                                                                                                            ; the axis we do not move along
var axis_idx = global.Machine_axis_number[var.axis]
var other_idx = global.Machine_axis_number[var.other]
var cut_dist = global.Machine_cut_dist[0] + global.Machine_cut_dist[1]                                                              ; Total cut travel distance.
var park_pos = global.Machine_cut_location[var.axis] - var.sign * global.Machine_cut_dist[0]                                         ; Run-up position on the cut axis (away from the pin).
var full_pos = var.park_pos + var.sign * var.cut_dist                                                                               ; End of the cut move.
var trans_pos = var.park_pos + var.sign * var.cut_dist * global.Machine_cut_move[4]                                                 ; Fast-to-slow transition.
var axis_name = "X"
if var.axis == 1
    set var.axis_name = "Y"

var out_of_bounds = var.park_pos < move.axes[var.axis_idx].min || var.park_pos > move.axes[var.axis_idx].max
set var.out_of_bounds = var.out_of_bounds || var.full_pos < move.axes[var.axis_idx].min || var.full_pos > move.axes[var.axis_idx].max
set var.out_of_bounds = var.out_of_bounds || global.Machine_cut_location[var.other] < move.axes[var.other_idx].min || global.Machine_cut_location[var.other] > move.axes[var.other_idx].max
if var.out_of_bounds
    M98 P"0:/sys/AFC/Macros/afc_error.g" S{"The "^var.axis_name^" cut move is outside your printer bounds. Check Machine_cut_location and Machine_cut_dist in your Machine_user_vars.g file"} Q1 F1
    M99

var xi = global.Machine_axis_number[0]
var yi = global.Machine_axis_number[1]
var zi = global.Machine_axis_number[2]
var pin_z = -1                                                                                                                      ; optional Z of the cutter pin (Klipper pin_loc_z)
if #global.Machine_cut_location > 2 && global.Machine_cut_location[2] != -1
    set var.pin_z = global.Machine_cut_location[2]
    if var.pin_z < move.axes[var.zi].min || var.pin_z > move.axes[var.zi].max
        M98 P"0:/sys/AFC/Macros/afc_error.g" S"Machine_cut_location[2] (the pin Z) is outside the Z limits" Q1 F1
        M99
if global.Machine_cut_safe_move_first != "x" && global.Machine_cut_safe_move_first != "y" && global.Machine_cut_safe_move_first != "xy"
    M98 P"0:/sys/AFC/Macros/afc_error.g" S"Machine_cut_safe_move_first must be x, y or xy" Q1 F1
    M99

; --- Local Variable Initialization and State Capture ---
var park_x = global.Machine_cut_location[0]                                                                                         ; XY position of the run-up (only the cut axis differs from the pin location).
var park_y = global.Machine_cut_location[1]
if var.axis == 0
    set var.park_x = var.park_pos
else
    set var.park_y = var.park_pos
var x_current = move.axes[global.Machine_axis_number[0]].current                                                                    ; Capture current motor currents so they can be restored.
var y_current = move.axes[global.Machine_axis_number[1]].current
var z_current = move.axes[global.Machine_axis_number[2]].current
var ext = tools[move.motionSystems[0].currentTool].extruders[0]                                                                     ; Printer extruder of the tool that is being unloaded.
var pa_k0 = move.extruders[var.ext].pressAdv.k0                                                                                     ; Capture pressure advance (3.7 two-slope) to restore it afterwards.
var pa_k1 = move.extruders[var.ext].pressAdv.k1
var pa_d = move.extruders[var.ext].pressAdv.d
var passes = max(global.Machine_cut_move[6], 1)
var acc_print = move.motionSystems[0].printingAcceleration                                                                          ; restored after the cut
var acc_travel = move.motionSystems[0].travelAcceleration
var tan_xy = move.compensation.skew.tanXY                                                                                           ; skew compensation is switched off during the cut and restored
var tan_xz = move.compensation.skew.tanXZ
var tan_yz = move.compensation.skew.tanYZ
var skew_on = abs(var.tan_xy) + abs(var.tan_xz) + abs(var.tan_yz) > 0
var yx_order = !move.compensation.skew.compensateXY                                                                                 ; M556 P1 = YX compensation order
var margin_x = global.Machine_cut_safe_margin[0]
var margin_y = global.Machine_cut_safe_margin[1]
var safe_x = var.park_x                                                                                                             ; clear point next to the pin (Klipper _CLEAR_PIN), inward from the pin by the margin
var safe_y = var.park_y
var have_safe = false
if var.margin_x > 0 || var.margin_y > 0
    set var.safe_x = var.park_x + (var.park_x < move.axes[var.xi].max / 2 ? var.margin_x : -var.margin_x)
    set var.safe_y = var.park_y + (var.park_y < move.axes[var.yi].max / 2 ? var.margin_y : -var.margin_y)
    set var.have_safe = var.safe_x >= move.axes[var.xi].min && var.safe_x <= move.axes[var.xi].max && var.safe_y >= move.axes[var.yi].min && var.safe_y <= move.axes[var.yi].max

M98 P"0:/sys/AFC/Macros/debug.g" A"AFC_Cut: Cut Filament"                                                                           ; Log start of cut macro.

; --- Safety Setup and Initial Retract/Lift ---
if global.Machine_cut_restore_pos
    G60 S3                                                                                                                          ; remember where the head is (restore point 3; 1 = pause, 2 = tool change)
M572 D{var.ext} S0                                                                                                                  ; Temporarily disable Pressure Advance (PA).
if global.Machine_cut_accel > 0
    M204 P{global.Machine_cut_accel} T{global.Machine_cut_accel}                                                                     ; cut acceleration (restored at the end)
if var.skew_on
    M556 S100 X0 Y0 Z0                                                                                                              ; no skew compensation while cutting
G90                                                                                                                                 ; Switch to Absolute Positioning mode.
M83                                                                                                                                 ; Switch to Relative Extrusion mode (M83).
G92 E0                                                                                                                              ; Reset the extruder position to 0.

M98 P"0:/sys/AFC/Macros/debug.g" A"AFC_Cut: Lift Z"                                                                                 ; Log Z lift.
G91                                                                                                                                 ; Switch to Relative Positioning mode.
G1 Z5 E-1 F{global.Machine_travel_speed[1] * 60}                                                                                    ; Lift Z by 5mm and retract E by 1mm.
G90                                                                                                                                 ; Switch back to Absolute Positioning mode.

if global.Machine_cut_retract_length > 0                                                                                            ; Check if pre-cut retract is configured.
    M98 P"0:/sys/AFC/Macros/debug.g" A"Machine_Cut: Retract Filament for Cut"
    G1 E{-global.Machine_cut_retract_length} F{global.Machine_cut_move[5] * 60}                                                     ; Retract filament by configured length.
    if global.Machine_cut_quick_tip_forming                                                                                         ; Perform quick tip forming (small push/pull).
        M98 P"0:/sys/AFC/Macros/debug.g" A"Machine_Cut: Performing Quick Tip Form"
        G1 E{global.Machine_cut_retract_length/2} F{global.Machine_cut_move[5] * 60}                                                ; Push E forward half retract length.
        G1 E{-global.Machine_cut_retract_length/2} F{global.Machine_cut_move[5] * 60}                                               ; Pull E back half retract length.

M98 P"0:/sys/AFC/Macros/debug.g" A"Machine_Cut: Move to Cut Pin Location"
; Head on the pin's side of the safe point (between the pin and the bed edge)? Then go to the clear point first, so the approach
; does not drag the toolhead across the pin housing (Klipper _CLEAR_PIN)
if var.have_safe
    var do_safe = false
    if var.axis == 1
        set var.do_safe = (var.park_y < move.axes[var.yi].max / 2 && move.axes[var.yi].machinePosition <= var.safe_y) || (var.park_y > move.axes[var.yi].max / 2 && move.axes[var.yi].machinePosition >= var.safe_y)
    else
        set var.do_safe = (var.park_x < move.axes[var.xi].max / 2 && move.axes[var.xi].machinePosition <= var.safe_x) || (var.park_x > move.axes[var.xi].max / 2 && move.axes[var.xi].machinePosition >= var.safe_x)
    if var.do_safe
        G1 X{var.safe_x} Y{var.safe_y} F{global.Machine_travel_speed[0] * 60}
if var.pin_z >= 0
    G1 X{var.park_x} Y{var.park_y} Z{var.pin_z} F{global.Machine_travel_speed[0] * 60}                                              ; run-up position near the cut pin (and the pin Z)
else
    G1 X{var.park_x} Y{var.park_y} F{global.Machine_travel_speed[0] * 60}                                                           ; run-up position near the cut pin
if global.Machine_cut_servo[0]
    M950 S{global.Machine_cut_servo[1]} C{global.Machine_cut_servo[2]}                                                              ; extend the cutter pin (servo)
    M280 P{global.Machine_cut_servo[1]} S{global.Machine_cut_servo[4]}
    G4 P{global.Machine_cut_servo[5]}

M98 P"0:/sys/AFC/Macros/debug.g" A"AFC_Cut: Cut Move..."

; --- Increase Motor Current for Cutting Force (M906) ---
if global.Machine_cut_current_stepper[0] > 0
    M906 X{global.Machine_cut_current_stepper[0]}                                                                                   ; Temporarily increase X motor current.
if global.Machine_cut_current_stepper[1] > 0
    M906 Y{global.Machine_cut_current_stepper[1]}                                                                                   ; Temporarily increase Y motor current.
if global.Machine_cut_current_stepper[2] > 0
    M906 Z{global.Machine_cut_current_stepper[2]}                                                                                   ; Temporarily increase Z motor current.

; --- Cutting passes: all but the last are plain cuts, the last one also rips the filament free ---
while iterations < var.passes
    var final_pass = (iterations == var.passes - 1)
    if var.axis == 0
        G1 X{var.trans_pos} F{global.Machine_cut_move[0] * 60}                                                                      ; Fast approach to the transition point.
        G1 X{var.full_pos} F{global.Machine_cut_move[1] * 60}                                                                       ; Slow, high-force cut move.
    else
        G1 Y{var.trans_pos} F{global.Machine_cut_move[0] * 60}
        G1 Y{var.full_pos} F{global.Machine_cut_move[1] * 60}
    G4 P{global.Machine_cut_move[3]}                                                                                                ; Dwell after cut.
    if var.final_pass && global.Machine_cut_rip[0] > 0                                                                              ; Rip: E-retract to tear the filament free.
        G1 E{-global.Machine_cut_rip[0]} F{global.Machine_cut_rip[1] * 60}
    G4 P200
    if var.axis == 0
        G1 X{var.park_pos} F{global.Machine_cut_move[2] * 60}                                                                       ; Fast return to the run-up position.
    else
        G1 Y{var.park_pos} F{global.Machine_cut_move[2] * 60}

; --- Retract the cutter pin servo and free its pin ---
if global.Machine_cut_servo[0]
    M280 P{global.Machine_cut_servo[1]} S{global.Machine_cut_servo[3]}
    G4 P{global.Machine_cut_servo[5]}
    M950 S{global.Machine_cut_servo[1]} C"nil"

; --- Restore Motor Current ---
if global.Machine_cut_current_stepper[0] > 0
    M906 X{var.x_current}                                                                                                           ; Restore X motor current to captured value.
if global.Machine_cut_current_stepper[1] > 0
    M906 Y{var.y_current}                                                                                                           ; Restore Y motor current to captured value.
if global.Machine_cut_current_stepper[2] > 0
    M906 Z{var.z_current}                                                                                                           ; Restore Z motor current to captured value.

; --- Tip Pushback (Optional Cleanup) ---
if global.Machine_cut_pushback[0] > 0
    M98 P"0:/sys/AFC/Macros/debug.g" A"Machine_Cut: Push cut tip back into hotend"
    G1 E{global.Machine_cut_pushback[0]} F{global.Machine_cut_move[5] * 60}                                                         ; Push E forward slightly to clear entrance.
    G4 P{global.Machine_cut_pushback[1]}                                                                                            ; Dwell.
    G1 E{-global.Machine_cut_pushback[0]} F{global.Machine_cut_move[5] * 60}                                                        ; Retract E back.

; --- Restore Pressure Advance (single value, or the two-slope pair with its speed threshold) ---
if var.pa_k0 == var.pa_k1
    M572 D{var.ext} S{var.pa_k0}
else
    M572 D{var.ext} S{var.pa_k0, var.pa_k1} L{var.pa_d}

; --- Leave through the clear point, then back to where the head was (Klipper _CLEAR_PIN FORCE, RESTORE_GCODE_STATE MOVE=1) ---
if var.have_safe
    if global.Machine_cut_safe_move_first == "x"
        G1 X{var.safe_x} F{global.Machine_travel_speed[0] * 60}
        G1 Y{var.safe_y} F{global.Machine_travel_speed[0] * 60}
    elif global.Machine_cut_safe_move_first == "y"
        G1 Y{var.safe_y} F{global.Machine_travel_speed[0] * 60}
        G1 X{var.safe_x} F{global.Machine_travel_speed[0] * 60}
    else
        G1 X{var.safe_x} Y{var.safe_y} F{global.Machine_travel_speed[0] * 60}
M400
if global.Machine_cut_accel > 0
    M204 P{var.acc_print} T{var.acc_travel}
if var.skew_on
    if var.yx_order
        M556 S100 X{var.tan_xy * 100} Y{var.tan_xz * 100} Z{var.tan_yz * 100} P1
    else
        M556 S100 X{var.tan_xy * 100} Y{var.tan_xz * 100} Z{var.tan_yz * 100}
if global.Machine_cut_restore_pos
    G1 R3 X0 Y0 F{global.Machine_travel_speed[0] * 60}                                                                              ; back over the saved position (still lifted)
    G1 R3 Z0 F{global.Machine_travel_speed[1] * 60}

; --- Statistics and blade life (K4-04) ---
set global.AFC_stats[6] = global.AFC_stats[6] + 1
set global.AFC_stats[7] = global.AFC_stats[7] + 1
M98 P"0:/sys/AFC/Macros/stats_save.g"
if global.Machine_cut_threshold > 0
    if global.AFC_stats[7] == global.Machine_cut_threshold - 1000 || global.AFC_stats[7] == global.Machine_cut_threshold || (global.AFC_stats[7] > global.Machine_cut_threshold && mod(global.AFC_stats[7], 500) == 0)
        M118 S{"AFC: the cutter blade has made " ^ global.AFC_stats[7] ^ " cuts (limit " ^ global.Machine_cut_threshold ^ "). Replace it, then run AFC - Change Blade"}
        M98 P"0:/sys/AFC/Macros/afc_log.g" S{"Cutter blade at " ^ global.AFC_stats[7] ^ " cuts"}
        M291 P{"The cutter blade has made " ^ global.AFC_stats[7] ^ " cuts (limit " ^ global.Machine_cut_threshold ^ "). Replace it, then run AFC - Change Blade."} R"Cutter blade" S1 T10
